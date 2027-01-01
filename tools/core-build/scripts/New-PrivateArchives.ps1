# 私包只从同一份最终暂存树取材。在两个归档及各自的校验文件全部就绪后才交付。
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Stage,
    [Parameter(Mandatory)][string]$OutputRoot,
    [Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version,
    [ValidateRange(0,9)][int]$CompressionLevel = 7,
    [string]$ExpectedFFmpegCommit,
    [string]$InputRoot
)

$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$SevenZip = Join-Path $Root '7z.exe'
$Check = Join-Path $PSScriptRoot 'Test-FFmpegRuntime.ps1'
$Runtime = Join-Path $Stage 'runtimes/ffmpeg'
$Manifest = (Get-FileHash -LiteralPath (Join-Path $Runtime 'SHA256SUMS.txt')).Hash
& $Check -RuntimeRoot $Runtime -ExpectedManifestHash $Manifest
$Baseline = Get-Content -LiteralPath (Join-Path $Runtime '基线.txt') -Encoding UTF8 -TotalCount 1
if ($Baseline -notmatch '^FFmpeg ([0-9a-f]{40})$') { throw '私包需要 FFmpeg 基线中的完整提交号' }
$Commit = $Matches[1].ToLowerInvariant()
if ($ExpectedFFmpegCommit -and $ExpectedFFmpegCommit -ne $Commit) {
    throw "本次要求 FFmpeg $ExpectedFFmpegCommit，合并后为 $Commit"
}
$VersionFile = Join-Path $Stage 'portable_config/.vanta-version'
if ([Convert]::ToHexString([IO.File]::ReadAllBytes($VersionFile)) -ne
    [Convert]::ToHexString([Text.Encoding]::UTF8.GetBytes($Version))) {
    throw '暂存树与指定的 MPV 版本不符'
}
$Lock = Get-Content -LiteralPath (Join-Path $Stage 'portable_config/components.lock.json') -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
if ($Lock.core.runtime_manifest_sha256 -ne $Manifest) { throw '包内组件清单与 FFmpeg 运行库不符' }
if ($Lock.core.ffmpeg_commit -and $Lock.core.ffmpeg_commit -ne $Commit) { throw '包内 FFmpeg 提交记录不符' }
$PlayerName = "mpv-full-private-v$Version.7z"
$FFmpegName = "ffmpeg-full-private-v$Version-$($Commit.Substring(0,12)).7z"
$Names = @($FFmpegName, "$FFmpegName.sha256", $PlayerName, "$PlayerName.sha256")
$Work = Join-Path $Root ('tmp/package-build/pair-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $Work

function Test-PrivateArchive {
    param([string]$Archive, [string]$Member)
    & $SevenZip t -mmt=4 -bsp0 $Archive | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "归档测试失败 $Archive" }
    $Unpack = "$Archive.check"
    & $SevenZip x -y -mmt=4 -bsp0 "-o$Unpack" $Archive $Member | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "回读失败 $Archive" }
    & $Check -RuntimeRoot (Join-Path $Unpack $Member) -ExpectedManifestHash $Manifest
}

function Copy-PreviousFFmpegArchive {
    # 提交短号只用于缩小查找范围。同一提交也可能使用了不同的 SDK、扩展或构建参数。
    $Short = $Commit.Substring(0,12)
    $Folders = @($OutputRoot, $InputRoot, (Join-Path $Root 'release')) |
        Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) } |
        ForEach-Object { (Resolve-Path -LiteralPath $_).Path } | Select-Object -Unique
    $Candidates = Get-ChildItem -LiteralPath $Folders -File -Filter "ffmpeg-full-private-v*-$Short.7z" |
        Where-Object { $_.Name -cmatch "^ffmpeg-full-private-v(\d+\.\d+\.\d+)-$Short\.7z$" } |
        Sort-Object LastWriteTimeUtc -Descending
    foreach ($File in $Candidates) {
        $SumFile = $File.FullName + '.sha256'
        if (!(Test-Path -LiteralPath $SumFile -PathType Leaf)) { continue }
        $Line = ([string](Get-Content -LiteralPath $SumFile -Raw -Encoding UTF8)).TrimEnd()
        if ($Line -notmatch '^([0-9a-f]{64})  (.+)$' -or $Matches[2] -cne $File.Name) {
            Write-Warning "旧校验文件格式或文件名不符，跳过 $SumFile"
            continue
        }
        $Digest = $Matches[1].ToLowerInvariant()
        if ((Get-FileHash -LiteralPath $File.FullName).Hash -ne $Digest) {
            Write-Warning "归档摘要不符，跳过 $($File.FullName)"
            continue
        }

        # 在独立目录检验副本。除清单内文件外，也检查根目录、多余成员及重复路径。
        $Trial = Join-Path $Work ('reuse-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $Trial
        $Copy = Join-Path $Trial $FFmpegName
        [IO.File]::Copy($File.FullName, $Copy)
        if ((Get-FileHash -LiteralPath $Copy).Hash -ne $Digest) { throw "归档复制后摘要不符 $Copy" }
        $Expected = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        [void]$Expected.Add('ffmpeg')
        foreach ($Entry in Get-ChildItem -LiteralPath $Runtime -Force -Recurse) {
            [void]$Expected.Add((Join-Path 'ffmpeg' ([IO.Path]::GetRelativePath($Runtime, $Entry.FullName))))
        }
        $Listing = & $SevenZip l -ba -slt -sccUTF-8 $Copy
        $Valid = $LASTEXITCODE -eq 0
        foreach ($Item in $Listing) {
            if ($Item.StartsWith('Path = ') -and !$Expected.Remove($Item.Substring(7))) { $Valid = $false; break }
        }
        if (!$Valid -or $Expected.Count) {
            Write-Warning "旧归档目录与本次全量版不符，跳过 $($File.FullName)"
            continue
        }
        try {
            Test-PrivateArchive $Copy 'ffmpeg'
        } catch {
            Write-Warning "旧归档与当前全量版校验不符，跳过 $($File.FullName) $($_.Exception.Message)"
            continue
        }
        [IO.File]::Move($Copy, (Join-Path $Work $FFmpegName))
        Write-Host "原样复用 $($File.FullName) -> $FFmpegName，SHA-256 $Digest"
        return $Digest
    }
}

function Invoke-PrivateArchive {
    param([string]$Name, [string]$Parent, [string]$Source, [string]$Member)
    $Archive = Join-Path $Work $Name
    $Digest = $null
    if ($Name -eq $FFmpegName) { $Digest = Copy-PreviousFFmpegArchive }
    if (!$Digest) {
        Write-Host "压缩 $Name"
        Push-Location -LiteralPath $Parent
        try {
            # 全量模型与运行库合并后超过数 GB。限制并行压缩的字典数量，留出桌面内存。
            & $SevenZip a -t7z "-mx=$CompressionLevel" -mmt=6 -ms=on -bsp0 $Archive $Source
            if ($LASTEXITCODE -ne 0) { throw "压缩失败 $Name" }
        } finally {
            Pop-Location
        }
        Test-PrivateArchive $Archive $Member
        $Digest = (Get-FileHash -LiteralPath $Archive).Hash.ToLowerInvariant()
    }
    # 复用时 7z 字节保持不变，校验文件必须写本次的配套文件名。
    [IO.File]::WriteAllText("$Archive.sha256", "$Digest  $Name" + [char]10, [Text.UTF8Encoding]::new($false))
}

# 独立包解出 ffmpeg/，可以直接放入 runtimes。归档工作目录始终位于暂存树之外。
Invoke-PrivateArchive $FFmpegName (Join-Path $Stage 'runtimes') 'ffmpeg' 'ffmpeg'
Invoke-PrivateArchive $PlayerName $Stage '*' 'runtimes\ffmpeg'

# 重建同一版本时保留上一次输出，任何一步替换失败都回滚已换的文件。
$Done = [Collections.Generic.List[string]]::new()
try {
    foreach ($Name in $Names) {
        $Source = Join-Path $Work $Name
        $Target = Join-Path $OutputRoot $Name
        if (Test-Path -LiteralPath $Target -PathType Leaf) {
            [IO.File]::Replace($Source, $Target, (Join-Path $Work "$Name.previous"))
        } else {
            [IO.File]::Move($Source, $Target)
        }
        $Done.Add($Name)
    }
} catch {
    $Done.Reverse()
    foreach ($Name in $Done) {
        $Previous = Join-Path $Work "$Name.previous"
        $Target = Join-Path $OutputRoot $Name
        if (Test-Path -LiteralPath $Previous -PathType Leaf) {
            [IO.File]::Replace($Previous, $Target, (Join-Path $Work $Name))
        } else {
            [IO.File]::Move($Target, (Join-Path $Work $Name))
        }
    }
    throw
}
Write-Host "本地私包已校验 $PlayerName 和 $FFmpegName" -ForegroundColor Green
Write-Host "FFmpeg 提交 $Commit，运行库清单 SHA-256 $($Manifest.ToLowerInvariant())"
