<#
  下载固定 MSYS2 基础包、完整包锁与签名，只做缓存和完整性校验。
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$DownloadRoot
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

function Get-FixedFile {
    param(
        [string]$Url,
        [string]$Path
    )
    if (Test-Path -LiteralPath $Path) {
        return
    }
    $temporary = "$Path.partial"
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            Invoke-WebRequest -Uri $Url -OutFile $temporary -TimeoutSec 300
            Move-Item -LiteralPath $temporary -Destination $Path -Force
            return
        } catch {
            Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
            if ($attempt -eq 3) {
                throw
            }
            Start-Sleep -Seconds $attempt
        }
    }
}

$DownloadRoot = [System.IO.Path]::GetFullPath($DownloadRoot)
$downloaded = 0
$reused = 0
foreach ($package in $metadata.packages) {
    $repoDir = Join-Path $DownloadRoot $package.repo
    New-Item -ItemType Directory -Force -Path $repoDir | Out-Null
    $packagePath = Join-Path $repoDir $package.filename
    $isReused = Test-Path -LiteralPath $packagePath
    if ($isReused) {
        $isValid = (Get-Item -LiteralPath $packagePath).Length -eq $package.size -and
            (Get-FileHash -LiteralPath $packagePath -Algorithm SHA256).Hash.ToLowerInvariant() -eq $package.sha256
        if (-not $isValid) {
            Remove-Item -LiteralPath $packagePath -Force
            $isReused = $false
        }
    }
    if (-not $isReused) {
        Get-FixedFile -Url $package.url -Path $packagePath
        $downloaded++
    } else {
        $reused++
    }
    if ((Get-Item -LiteralPath $packagePath).Length -ne $package.size -or
        (Get-FileHash -LiteralPath $packagePath -Algorithm SHA256).Hash.ToLowerInvariant() -ne $package.sha256) {
        throw "MSYS2 包大小或 SHA-256 不匹配：$($package.filename)"
    }
    Get-FixedFile -Url ($package.url + '.sig') -Path ($packagePath + '.sig')
}

$base = $manifest.msys2_base
$baseDir = Join-Path $DownloadRoot 'base'
New-Item -ItemType Directory -Force -Path $baseDir | Out-Null
$basePath = Join-Path $baseDir $base.filename
$baseReused = Test-Path -LiteralPath $basePath
if ($baseReused) {
    $baseValid = (Get-Item -LiteralPath $basePath).Length -eq $base.size -and
        (Get-FileHash -LiteralPath $basePath -Algorithm SHA256).Hash.ToLowerInvariant() -eq $base.sha256
    if (-not $baseValid) {
        Remove-Item -LiteralPath $basePath -Force
        $baseReused = $false
    }
}
if (-not $baseReused) {
    Get-FixedFile -Url $base.url -Path $basePath
}
if ((Get-Item -LiteralPath $basePath).Length -ne $base.size -or
    (Get-FileHash -LiteralPath $basePath -Algorithm SHA256).Hash.ToLowerInvariant() -ne $base.sha256) {
    throw "MSYS2 基础包大小或 SHA-256 不匹配：$($base.filename)"
}

$size = (Get-ChildItem -LiteralPath $DownloadRoot -Filter '*.pkg.tar.zst' -File -Recurse |
    Measure-Object Length -Sum).Sum
Write-Host "固定 MSYS2 套件校验完成：下载包 $downloaded，复用包 $reused，包体总大小 $size 字节"
Write-Output "download_root=$DownloadRoot"
Write-Output "base_archive=$basePath"
