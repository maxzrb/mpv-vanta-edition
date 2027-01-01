param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]$Version,

    [string]$OutputDir = 'release',

    [ValidateRange(0,9)][int]$CompressionLevel = 7,
    [switch]$IncludePrivate,
    [string]$PrivateCandidate,
    [string]$FFmpegCommit
)

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
if (($PrivateCandidate -or $FFmpegCommit) -and !$IncludePrivate) { throw '候选参数仅用于 -IncludePrivate' }
if ($PrivateCandidate -and !$FFmpegCommit) { throw '请提供验收候选对应的完整 FFmpeg 提交号' }

# 01 和 04 都含组件锁，打包开始时读取本次要沿用的本地全量版。
$UseInstalled = $IncludePrivate -and !$FFmpegCommit
if ($UseInstalled) {
    $FFmpegCommit = & (Join-Path $Root 'tools/core-build/scripts/Get-InstalledFFmpegCommit.ps1')
}

Write-Host "开始构建 MPV v${Version} 的 01 Base、02 Extras、03 Qwen 和 04 Config" -ForegroundColor Cyan

& (Join-Path $Root 'build-01-base.ps1') -Version $Version -OutputDir $OutputDir
if ($LASTEXITCODE -ne 0) { throw '01 Base 包构建失败' }

& (Join-Path $Root 'build-02-extras.ps1') -CompressionLevel $CompressionLevel -Version $Version -OutputDir $OutputDir
if ($LASTEXITCODE -ne 0) { throw '02 Extras 包构建失败' }

& (Join-Path $Root 'build-03-qwen.ps1') -Version $Version -OutputDir $OutputDir
if ($LASTEXITCODE -ne 0) { throw '03 Qwen 包构建失败' }

& (Join-Path $Root 'build-04-config.ps1') -Version $Version -OutputDir $OutputDir
if ($LASTEXITCODE -ne 0) { throw '04 Config 包构建失败' }

if ($IncludePrivate) {
    Write-Host '继续构建 MPV 和 FFmpeg 两个个人私用全量包' -ForegroundColor Yellow
    & (Join-Path $Root 'build-full-private.ps1') -CompressionLevel $CompressionLevel -Version $Version -OutputDir $OutputDir `
        -PrivateCandidate $PrivateCandidate -FFmpegCommit $FFmpegCommit -UseInstalled:$UseInstalled
    if ($LASTEXITCODE -ne 0) { throw '个人私用全量包构建失败' }
}

Write-Host "MPV v${Version} 打包完成：$(Join-Path $Root $OutputDir)" -ForegroundColor Green
