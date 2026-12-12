<#
  从固定基础归档与 380 个锁定包恢复独立 MSYS2 UCRT64 工具链。
  pacman 事务使用外部 runner，并跳过安装脚本，避免自替换 msys2-runtime
  时卡死。包体和基础归档均按 manifest 与元数据锁逐字节校验。
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$InstallRoot,
    [Parameter(Mandatory)][string]$DownloadRoot,
    [string]$BaseArchive,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$manifestPath = Join-Path $PSScriptRoot '..\manifest.json'
$manifest = Get-Content -LiteralPath $manifestPath -Encoding UTF8 | ConvertFrom-Json
$metadataPath = Join-Path $repoRoot $manifest.toolchain.packages_metadata
$metadataLock = $manifest.fixed_files | Where-Object path -eq $manifest.toolchain.packages_metadata
if (-not $metadataLock -or
    (Get-Item -LiteralPath $metadataPath).Length -ne $metadataLock.size -or
    (Get-FileHash -LiteralPath $metadataPath -Algorithm SHA256).Hash.ToLowerInvariant() -ne $metadataLock.sha256) {
    throw "MSYS2 包元数据与 manifest 固定哈希不一致：$metadataPath"
}
$metadata = Get-Content -LiteralPath $metadataPath -Encoding UTF8 | ConvertFrom-Json
$metadataHash = (Get-FileHash -LiteralPath $metadataPath -Algorithm SHA256).Hash.ToLowerInvariant()
$base = $manifest.msys2_base
$downloadRootFull = [System.IO.Path]::GetFullPath($DownloadRoot)
$installRootFull = [System.IO.Path]::GetFullPath($InstallRoot).TrimEnd('\', '/')

if ($installRootFull -match '\s') {
    throw "InstallRoot 不能含空格：$installRootFull"
}
if ($downloadRootFull -match '\s') {
    throw "DownloadRoot 不能含空格：$downloadRootFull"
}
foreach ($pathValue in @($installRootFull, $downloadRootFull)) {
    if ($pathValue -match "['`r`n]") {
        throw "路径不能包含单引号或换行：$pathValue"
    }
}
$installParent = Split-Path -Parent $installRootFull
$installLeaf = Split-Path -Leaf $installRootFull
if ([string]::IsNullOrWhiteSpace($installLeaf) -or
    $installRootFull -eq [System.IO.Path]::GetPathRoot($installRootFull).TrimEnd('\', '/')) {
    throw "拒绝使用磁盘根目录作为 InstallRoot：$installRootFull"
}

$markerName = '.vanta-msys2-locked'
$markerPath = Join-Path $installRootFull $markerName
if (Test-Path -LiteralPath $installRootFull) {
    if (-not $Force) {
        throw "InstallRoot 已存在，如需替换锁定环境请加 -Force：$installRootFull"
    }
    if (-not (Test-Path -LiteralPath $markerPath -PathType Leaf)) {
        throw "现有 InstallRoot 缺少锁定标记，拒绝删除：$installRootFull"
    }
    $marker = Get-Content -LiteralPath $markerPath -Encoding UTF8 | ConvertFrom-Json
    if ($marker.package_metadata_sha256 -ne $metadataHash) {
        throw "现有 InstallRoot 的锁定标记与当前元数据不一致，拒绝删除：$installRootFull"
    }
    Remove-Item -LiteralPath $installRootFull -Recurse -Force
}

New-Item -ItemType Directory -Force -Path $downloadRootFull | Out-Null
if (-not $BaseArchive) {
    $BaseArchive = Join-Path $downloadRootFull (Join-Path 'base' $base.filename)
}
$basePath = [System.IO.Path]::GetFullPath($BaseArchive)
$missingPackage = @(
    $metadata.packages | Where-Object {
        -not (Test-Path -LiteralPath (
            Join-Path $downloadRootFull (Join-Path $_.repo $_.filename)
        ))
    }
).Count -gt 0
if ($missingPackage -or -not (Test-Path -LiteralPath $basePath -PathType Leaf)) {
    Write-Host '[1/5] 下载缺失的固定 MSYS2 套件'
    & (Join-Path $PSScriptRoot 'Fetch-Msys2Packages.ps1') -DownloadRoot $downloadRootFull
} else {
    Write-Host '[1/5] 复用完整 MSYS2 套件缓存'
}

if ((Get-Item -LiteralPath $basePath).Length -ne $base.size -or
    (Get-FileHash -LiteralPath $basePath -Algorithm SHA256).Hash.ToLowerInvariant() -ne $base.sha256) {
    throw "MSYS2 基础包大小或 SHA-256 不匹配：$basePath"
}
foreach ($package in $metadata.packages) {
    $path = Join-Path $downloadRootFull (Join-Path $package.repo $package.filename)
    if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or
        (Get-Item -LiteralPath $path).Length -ne $package.size -or
        (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $package.sha256) {
        throw "MSYS2 包大小或 SHA-256 不匹配：$path"
    }
}

$workRoot = Join-Path $installParent ('.{0}.bootstrap-{1}' -f $installLeaf, [guid]::NewGuid().ToString('N'))
$stageRoot = Join-Path $workRoot 'stage'
$runnerRoot = Join-Path $workRoot 'runner'
$flatPackages = Join-Path $workRoot 'packages'
$emptyHooks = Join-Path $workRoot 'empty-hooks'
$tar = Join-Path $env:SystemRoot 'System32\tar.exe'
if (-not (Test-Path -LiteralPath $tar -PathType Leaf)) {
    throw "找不到 Windows tar：$tar"
}

function Remove-WorkRoot {
    if (-not (Test-Path -LiteralPath $workRoot)) {
        return
    }
    $resolvedWork = [System.IO.Path]::GetFullPath($workRoot)
    $resolvedParent = [System.IO.Path]::GetFullPath($installParent).TrimEnd('\', '/') + '\'
    if (-not $resolvedWork.StartsWith($resolvedParent, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "临时目录越过 InstallRoot 父目录：$resolvedWork"
    }
    Remove-Item -LiteralPath $resolvedWork -Recurse -Force
}

try {
    Write-Host '[2/5] 解压固定基础环境与独立 pacman runner'
    foreach ($path in @($stageRoot, $runnerRoot, $flatPackages, $emptyHooks)) {
        New-Item -ItemType Directory -Force -Path $path | Out-Null
    }
    foreach ($destination in @($stageRoot, $runnerRoot)) {
        & $tar -xf $basePath -C $destination --strip-components 1
        if ($LASTEXITCODE -ne 0) {
            throw "MSYS2 基础归档解压失败：$destination"
        }
        New-Item -ItemType Directory -Force -Path (
            Join-Path $destination (Join-Path 'home' $env:USERNAME)
        ) | Out-Null
    }

    foreach ($package in $metadata.packages) {
        $source = Join-Path $downloadRootFull (Join-Path $package.repo $package.filename)
        $destination = Join-Path $flatPackages $package.filename
        if (Test-Path -LiteralPath $destination) {
            throw "MSYS2 包文件名重复：$($package.filename)"
        }
        try {
            New-Item -ItemType HardLink -Path $destination -Target $source | Out-Null
        } catch {
            Copy-Item -LiteralPath $source -Destination $destination
        }
    }

    $runnerBash = Join-Path $runnerRoot 'usr\bin\bash.exe'
    if (-not (Test-Path -LiteralPath $runnerBash -PathType Leaf)) {
        throw "基础归档缺少 runner Bash：$runnerBash"
    }
    function Convert-ToPosix([string]$Path) {
        $value = & $runnerBash -lc "cygpath -u '$($Path.Replace('\', '/'))'"
        if ($LASTEXITCODE -ne 0) {
            throw "cygpath 转换失败：$Path"
        }
        return $value.Trim()
    }

    $stagePosix = Convert-ToPosix $stageRoot
    $config = Join-Path $workRoot 'pacman-bootstrap.conf'
    $configPosix = Convert-ToPosix $config
    $dbPosix = Convert-ToPosix (Join-Path $stageRoot 'var\lib\pacman')
    $cachePosix = Convert-ToPosix (Join-Path $stageRoot 'var\cache\pacman\pkg')
    $hookPosix = Convert-ToPosix $emptyHooks
    $flatPosix = Convert-ToPosix $flatPackages
    $log = Join-Path $workRoot 'pacman-install.log'
    $logPosix = Convert-ToPosix $log
    $configText = @"
[options]
Architecture = auto
SigLevel = Never
LocalFileSigLevel = Never
HookDir = $hookPosix
"@
    [System.IO.File]::WriteAllText(
        $config,
        $configText.Replace("`r`n", "`n"),
        [System.Text.UTF8Encoding]::new($false)
    )

    $installScript = Join-Path $workRoot 'install-packages.sh'
    $installScriptPosix = Convert-ToPosix $installScript
    $installText = @"
#!/usr/bin/env bash
set -euo pipefail
cd '$flatPosix'
set -- *.pkg.tar.zst
printf '固定包数量=%s\n' "`$#"
exec /usr/bin/pacman.exe \
    --config '$configPosix' \
    --root '$stagePosix' \
    --dbpath '$dbPosix' \
    --cachedir '$cachePosix' \
    --hookdir '$hookPosix' \
    --noconfirm --noprogressbar --noscriptlet --overwrite '*' \
    -U "`$@" >'$logPosix' 2>&1
"@
    [System.IO.File]::WriteAllText(
        $installScript,
        $installText.Replace("`r`n", "`n"),
        [System.Text.UTF8Encoding]::new($false)
    )

    Write-Host '[3/5] 在外部 runner 中安装全部固定包'
    & $runnerBash -lc "bash '$installScriptPosix'"
    if ($LASTEXITCODE -ne 0) {
        if (Test-Path -LiteralPath $log) {
            Get-Content -LiteralPath $log -Encoding UTF8 -Tail 80
        }
        throw "MSYS2 固定包事务失败，退出码 $LASTEXITCODE"
    }

    Write-Host '[4/5] 核对独立前缀与工具链版本'
    $targetBash = Join-Path $stageRoot 'usr\bin\bash.exe'
    $repoPosix = Convert-ToPosix $repoRoot
    $pacmanConfigPosix = Convert-ToPosix (
        Join-Path $repoRoot 'tools/core-build/locks/pacman-toolchain.conf'
    )
    $syncDirectory = Join-Path $stageRoot 'var\lib\pacman\sync'
    if (Test-Path -LiteralPath $syncDirectory -PathType Container) {
        Get-ChildItem -LiteralPath $syncDirectory -File -Force |
            Remove-Item -Force
    }
    New-Item -ItemType Directory -Force -Path (
        Join-Path $stageRoot 'etc\pacman.d\gnupg'
    ) | Out-Null
    $env:MSYSTEM = $manifest.msystem
    $env:CHERE_INVOKING = '1'
    $initializationLog = Join-Path $workRoot 'msys2-initialization.log'
    & $targetBash -lc 'true' *> $initializationLog
    if ($LASTEXITCODE -ne 0) {
        Get-Content -LiteralPath $initializationLog -Encoding UTF8 -Tail 80
        throw '独立前缀首次初始化失败'
    }
    $actualPackages = @(
        & $targetBash -lc "pacman --config '$pacmanConfigPosix' -Q | LC_ALL=C sort"
    )
    if ($LASTEXITCODE -ne 0) {
        throw '独立前缀 pacman 查询失败'
    }
    $expectedPackages = @(
        Get-Content -LiteralPath (Join-Path $repoRoot $manifest.toolchain.packages_lock) -Encoding UTF8 |
            Where-Object { $_ -and -not $_.StartsWith('#') } |
            ForEach-Object { $_ }
    )
    [System.Array]::Sort($expectedPackages, [System.StringComparer]::Ordinal)
    $packageDiff = Compare-Object -ReferenceObject $expectedPackages -DifferenceObject $actualPackages
    if ($packageDiff) {
        $packageDiff | Format-Table -AutoSize | Out-String | Write-Host
        throw '独立前缀包清单与锁文件不一致'
    }

    $verifyScript = Join-Path $repoRoot 'tools/core-build/scripts/verify-toolchain.sh'
    $verifyScriptPosix = Convert-ToPosix $verifyScript
    & $targetBash -lc "bash '$verifyScriptPosix' '$repoPosix'"
    if ($LASTEXITCODE -ne 0) {
        throw '独立前缀工具链锁定校验失败'
    }

    $markerData = [ordered]@{
        schema = 1
        build_id = $manifest.build_id
        target = $manifest.target
        base_archive = $base.filename
        base_archive_sha256 = $base.sha256
        package_metadata_sha256 = $metadataHash
        package_count = $metadata.package_count
    }
    [System.IO.File]::WriteAllText(
        (Join-Path $stageRoot $markerName),
        ($markerData | ConvertTo-Json -Depth 4) + "`n",
        [System.Text.UTF8Encoding]::new($false)
    )

    Write-Host '[5/5] 提交独立 MSYS2 前缀'
    Move-Item -LiteralPath $stageRoot -Destination $installRootFull
    Remove-WorkRoot
} catch {
    if (Test-Path -LiteralPath $workRoot) {
        Remove-WorkRoot
    }
    throw
} finally {
    Remove-Item Env:MSYSTEM -ErrorAction SilentlyContinue
    Remove-Item Env:CHERE_INVOKING -ErrorAction SilentlyContinue
}

Write-Output "install_root=$installRootFull"
Write-Output "package_count=$($metadata.package_count)"
Write-Output "package_metadata_sha256=$metadataHash"
