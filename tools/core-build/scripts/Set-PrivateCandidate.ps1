# 只处理私包的合并副本。保持已构建的 01～04、开发目录与在用播放器不变。
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Stage,
    [string]$Candidate,
    [switch]$UseInstalled,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string]$FFmpegCommit
)

$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$Target = Join-Path $Stage 'runtimes/ffmpeg'
$TempRoot = [IO.Path]::GetFullPath((Join-Path $Root 'tmp/package-build')) + [IO.Path]::DirectorySeparatorChar
$Existing = (Resolve-Path -LiteralPath $Target).Path
if (!$Existing.StartsWith($TempRoot, [StringComparison]::OrdinalIgnoreCase) -or
    $Existing -ne [IO.Path]::GetFullPath($Target)) { throw '私包合并目录越界' }
if ($UseInstalled) {
    if ($Candidate) { throw '不能同时指定在用版本与独立候选' }
    $Player = $Root
    $Active = (Get-Content -LiteralPath (Join-Path $Root 'portable_config/components.lock.json') -Raw -Encoding UTF8 | ConvertFrom-Json).core
    if ($Active.ffmpeg_commit -ne $FFmpegCommit) { throw '本轮锁定后在用 FFmpeg 有变化' }
    $ExpectedManifest = $Active.runtime_manifest_sha256
    $ExpectedVersion = $Active.version
    $ExpectedFiles = @{}
    foreach ($Entry in $Active.files) { $ExpectedFiles[$Entry.path] = $Entry.sha256 }
} else {
    if (!$Candidate) { throw '缺少指定提交的本机验收记录' }
    $Record = (Get-Content -LiteralPath $Candidate -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable).v3
    if (!$Record -or $Record.commit -ne $FFmpegCommit -or !$Record.upstream_fate -or
        $Record.core -ne $Record.files['mpv-core.dll'] -or
        'cb1-fel-present' -notin $Record.extra_fate -or 'cb1-fel-present-reference' -notin $Record.extra_fate) {
        throw 'FFmpeg 私包需要指定提交的 v3 版、上游 FATE 与亮室和参考档播放验收记录'
    }
    $Player = (Resolve-Path -LiteralPath $Record.root).Path
    $ExpectedManifest = $Record.manifest
    $ExpectedVersion = $Record.version
    $ExpectedFiles = $Record.files
}
$Runtime = Join-Path $Player 'runtimes/ffmpeg'
if ((Get-FileHash -LiteralPath (Join-Path $Runtime 'SHA256SUMS.txt')).Hash -ne $ExpectedManifest) {
    throw 'FFmpeg 清单与选定版本不符'
}
$Baseline = Get-Content -LiteralPath (Join-Path $Runtime '基线.txt') -Encoding UTF8
if ($Baseline[0] -ne "FFmpeg $FFmpegCommit" -or $Baseline[1] -notmatch '^Max Shared x86-64-v3 · libavcodec (\d+\.\d+\.\d+)$') {
    throw '私包提交或 v3 SDK 与候选不符'
}
$Codec = $Matches[1]
$Reported = Get-Content -LiteralPath (Join-Path $Runtime 'reports/ffmpeg-version.txt') -Encoding UTF8 -TotalCount 1
if ($Reported -notmatch '^ffmpeg version (\S+)-maxzr\b') { throw '无法识别 FFmpeg 工具版本' }
$FFVersion = $Matches[1]
$Checked = @('mpv.exe', 'mpv.com', 'mpv-core.dll',
            'libgcc_s_seh-1.dll', 'libstdc++-6.dll', 'libwinpthread-1.dll', 'libhwy.dll',
            'lua51.dll', 'vulkan-1.dll', 'zlib1.dll', 'runtimes/gio/libgio-2.0-0.dll',
            'runtimes/gio/LGPL-2.1-or-later.txt')
$Lock = Join-Path $Stage 'portable_config/components.lock.json'
$Document = Get-Content -LiteralPath $Lock -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
$Core = $Document.core
$Manifest = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
if ($ExpectedVersion -ne $Manifest.mpv_version -or !$ExpectedFiles['mpv-core.dll']) {
    throw '选择的播放器与本地核心构建清单不符'
}
foreach ($Name in $Checked) {
    $Path = Join-Path $Player $Name
    $Hash = (Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant()
    if ((!$UseInstalled -or $ExpectedFiles.ContainsKey($Name)) -and $Hash -ne $ExpectedFiles[$Name]) {
        throw "锁定后文件有变 $Name"
    }
    $Dest = Join-Path $Stage $Name
    # 若 01 或后续覆盖层已更换了播放器，应先重新验收这套播放器，不能用旧副本覆盖它。
    if ((Get-FileHash -LiteralPath $Dest).Hash -ne $Hash) { throw "合并后的播放器与验收版本不符 $Name" }
}
foreach ($Entry in $Core.files) {
    if ((Get-FileHash -LiteralPath (Join-Path $Stage $Entry.path)).Hash -ne $Entry.sha256) {
        throw "私包核心文件不匹配 $($Entry.path)"
    }
}
# 同一版本无需再复制。归档入口统一检查合并树的文件集合及每一项摘要。
if ($Core.ffmpeg_commit -eq $FFmpegCommit -and $Core.runtime_manifest_sha256 -eq $ExpectedManifest -and
    $Core.version -eq $ExpectedVersion -and $Core.ffmpeg -eq "FFmpeg $FFVersion-maxzr · libavcodec $Codec" -and
    (Get-FileHash -LiteralPath (Join-Path $Target 'SHA256SUMS.txt')).Hash -eq $ExpectedManifest) {
    Write-Host "分包已包含锁定的 FFmpeg $FFmpegCommit"
    return
}
# 整目录替换，绝不混用两版 DLL。原副本保留在本次合并目录之外。
$Previous = $Stage + '.original-ffmpeg'
[IO.Directory]::Move($Existing, $Previous)
Copy-Item -LiteralPath $Runtime -Destination $Target -Recurse -Force
& (Join-Path $PSScriptRoot 'Test-FFmpegRuntime.ps1') -RuntimeRoot $Target -ExpectedManifestHash $ExpectedManifest
$Core.version = $ExpectedVersion
$Core.ffmpeg = "FFmpeg $FFVersion-maxzr · libavcodec $Codec"
$Core.runtime_manifest_sha256 = $ExpectedManifest
$Core.ffmpeg_commit = $FFmpegCommit
[IO.File]::WriteAllText($Lock, (($Document | ConvertTo-Json -Depth 64).Replace(([string][char]13 + [char]10), [string][char]10) + [char]10), [Text.UTF8Encoding]::new($false))
Write-Host "已核对播放器并将通过验收的 FFmpeg $FFmpegCommit 写入私包暂存树"
