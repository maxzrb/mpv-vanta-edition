param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]$Version,

    [string]$OutputDir = 'release',
    [ValidateRange(0,9)][int]$CompressionLevel = 7,
    [string]$PrivateCandidate,
    [string]$FFmpegCommit,
    [switch]$UseInstalled,
    [string]$InputDir
)

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
$SevenZip = Join-Path $Root '7z.exe'
$OutputRoot = Join-Path $Root $OutputDir
# 单独生成个人私包时可将中间分包留在项目 tmp，仅将最后两份私包与校验文件交付到输出目录。
$InputRoot = if ($InputDir) { Join-Path $Root $InputDir } else { $OutputRoot }
$PackageName = "mpv-full-private-v${Version}"
$Stage = Join-Path $Root "tmp/package-build/$PackageName"
$CoreScripts = Join-Path $Root 'tools/core-build/scripts'
if ($UseInstalled -and $PrivateCandidate) { throw '不能同时指定在用版本与独立候选' }
if ($PrivateCandidate -and !$FFmpegCommit) { throw '请提供验收候选对应的完整 FFmpeg 提交号' }
if ($FFmpegCommit -and $FFmpegCommit -notmatch '^[0-9a-f]{40}$') { throw '需要完整 FFmpeg 提交号' }

$BaseArchive    = Join-Path $InputRoot "01-mpv-base-v${Version}.7z"
$ExtrasArchive  = Join-Path $InputRoot "02-mpv-extras-v${Version}.7z.001"
$QwenArchive    = Join-Path $InputRoot "03-mpv-qwen-asr-v${Version}.7z"
$ConfigArchive  = Join-Path $InputRoot "04-mpv-config-v${Version}.7z"

foreach ($required in @($SevenZip, $BaseArchive, $ExtrasArchive, $QwenArchive, $ConfigArchive)) {
    if (-not (Test-Path -LiteralPath $required)) {
        throw "缺少个人全量包所需文件：$required"
    }
}

# 单独合并时沿用本地全量版。由总入口启动时使用它在 01 前锁定的提交。
if (!$FFmpegCommit) {
    $FFmpegCommit = & (Join-Path $CoreScripts 'Get-InstalledFFmpegCommit.ps1')
    $UseInstalled = $true
}

# 每次从空目录合并，避免把前一次构建的残留文件写入归档。
if (Test-Path -LiteralPath $Stage) { $Stage += '-' + [guid]::NewGuid().ToString('N') }
$null = New-Item -ItemType Directory -Force -Path $Stage
$null = New-Item -ItemType Directory -Force -Path $OutputRoot

function Get-InstallerVersion {
    param([string]$FileName)
    # VantaInstaller-win-x64-v0.3.2.exe -> 0.3.2
    $marker = 'VantaInstaller-win-x64-v'
    $idx = $FileName.IndexOf($marker, [System.StringComparison]::OrdinalIgnoreCase)
    if ($idx -lt 0) { return $null }
    $ver = $FileName.Substring($idx + $marker.Length)
    $exeIdx = $ver.IndexOf('.exe', [System.StringComparison]::OrdinalIgnoreCase)
    if ($exeIdx -gt 0) { $ver = $ver.Substring(0, $exeIdx) }
    $parts = $ver.Split('.')
    if ($parts.Length -ne 3) { return $null }
    foreach ($p in $parts) {
        if (-not ($p -match '^\d+$')) { return $null }
    }
    return $ver
}

function Compare-Version {
    param([string]$A, [string]$B)
    $pa = $A.Split('.'); $pb = $B.Split('.')
    for ($i = 0; $i -lt 3; $i++) {
        $x = [int]$pa[$i]; $y = [int]$pb[$i]
        if ($x -ne $y) { return $x.CompareTo($y) }
    }
    return 0
}

function Expand-Package {
    param([string]$ArchivePath)

    Write-Host "覆盖解压：$(Split-Path -Leaf $ArchivePath)" -ForegroundColor DarkGray
    & $SevenZip x -y "-o$Stage" $ArchivePath
    if ($LASTEXITCODE -ne 0) {
        throw "解压失败：$ArchivePath"
    }
}

# 严格按公开包的覆盖顺序合并。
Expand-Package $BaseArchive
Expand-Package $ExtrasArchive
Expand-Package $QwenArchive
Expand-Package $ConfigArchive
if ($PrivateCandidate -or $UseInstalled) {
    & (Join-Path $CoreScripts 'Set-PrivateCandidate.ps1') -UseInstalled:$UseInstalled -Stage $Stage -Candidate $PrivateCandidate -FFmpegCommit $FFmpegCommit
}
Copy-Item -LiteralPath (Join-Path $Root 'README.MD') -Destination $Stage -Force

# 预建空数据目录，避免首次启动时多个脚本并发建目录而报错；不携带个人历史。
$null = New-Item -ItemType Directory -Force -Path (Join-Path $Stage 'portable_config/files')

# 打包最新 VantaInstaller（发布时候选已移入 release 目录；按版本号取最大者）
$InstallerCandidates = @(Get-ChildItem -LiteralPath $OutputRoot -File -Filter 'VantaInstaller-win-x64-v*.exe' `
    -ErrorAction SilentlyContinue)
$InstallerExe = $null
foreach ($candidate in $InstallerCandidates) {
    $ver = Get-InstallerVersion $candidate.Name
    if ($null -eq $ver) { continue }
    if ($null -eq $InstallerExe -or (Compare-Version $ver $InstallerExe.Version) -gt 0) {
        $InstallerExe = [pscustomobject]@{ Path = $candidate.FullName; Version = $ver; Name = $candidate.Name }
    }
}
if ($null -eq $InstallerExe) {
    Write-Warning 'release 目录未找到 VantaInstaller-win-x64-v*.exe，个人全量包将不包含安装器。'
} else {
    Write-Host "打包 VantaInstaller：$($InstallerExe.Name)" -ForegroundColor Gray
    Copy-Item -LiteralPath $InstallerExe.Path -Destination (Join-Path $Stage $InstallerExe.Name) -Force
}

$PrivateReadme = Join-Path $Stage 'README-个人私用全量包.txt'
@"
MPV 个人私用全量包 v${Version}

本包按以下顺序合并，最终的播放器与 FFmpeg 版本见包内 portable_config/components.lock.json 和 runtimes/ffmpeg/基线.txt。
  01. 01-mpv-base-v${Version}.7z
  02. 02-mpv-extras-v${Version}.7z.001/.002
  03. 03-mpv-qwen-asr-v${Version}.7z
  04. 04-mpv-config-v${Version}.7z

并携带随包最新的 VantaInstaller（发布候选）：VantaInstaller-win-x64-v*.exe。

本包已内置 Qwen 本地语音字幕模型及运行时。打开有音轨的视频后，按 Alt+F 开始识别。

完整 FFmpeg Max Shared 位于 runtimes/ffmpeg。可将该目录加入 PATH，直接调用 ffmpeg、ffprobe 和 ffplay。
配套的独立 FFmpeg 私包与此目录逐文件相同。更换运行库时请完整替换目录，不要将 DLL 复制到 mpv.exe 旁边。
解压后即可按项目配置使用。

本包含个人运行时状态与工具，只限个人本地备份和使用。
不要上传 GitHub Release，不要公开分享或转售。
"@ | Set-Content -LiteralPath $PrivateReadme -Encoding UTF8

# 全量包门禁：不得套入 Release、build、tmp、Git 元数据或 Python 缓存。
$ForbiddenTopLevel = @('release', 'build', 'tmp', '.git')
foreach ($name in $ForbiddenTopLevel) {
    if (Test-Path -LiteralPath (Join-Path $Stage $name)) {
        throw "个人全量包含不允许的顶层目录：$name"
    }
}

$CacheDirs = @(Get-ChildItem -LiteralPath $Stage -Recurse -Directory -Force `
    -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -in @('__pycache__', '.pytest_cache', '.mypy_cache')
    })
if ($CacheDirs.Count -gt 0) {
    throw "个人全量包仍含缓存目录：$($CacheDirs.FullName -join ', ')"
}

$GeneratedExtensions = @(
    '.pyc', '.pyo', '.log', '.tmp', '.bak',
    '.pdb', '.obj', '.ilk', '.dmp'
)
$GeneratedFiles = @(Get-ChildItem -LiteralPath $Stage -Recurse -File -Force `
    -ErrorAction SilentlyContinue | Where-Object {
        $_.Extension.ToLowerInvariant() -in $GeneratedExtensions
    })
if ($GeneratedFiles.Count -gt 0) {
    throw "个人全量包仍含生成文件：$($GeneratedFiles.FullName -join ', ')"
}

& (Join-Path $CoreScripts 'New-PrivateArchives.ps1') -Stage $Stage -OutputRoot $OutputRoot -InputRoot $InputRoot `
    -Version $Version -CompressionLevel $CompressionLevel -ExpectedFFmpegCommit $FFmpegCommit
