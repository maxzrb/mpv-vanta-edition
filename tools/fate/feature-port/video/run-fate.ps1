# 视频图像处理 FATE：固定样例输入 → 候选脚本 → 手写参考逐字比较。
[CmdletBinding()]
param(
    [string]$CandidateConfig = "",
    [string]$WorkRoot = ""
)

$ErrorActionPreference = 'Stop'
chcp 65001 > $null
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new()
$OutputEncoding = [Console]::OutputEncoding

$videoDir = [System.IO.Path]::GetFullPath($PSScriptRoot)
$repo = [System.IO.Path]::GetFullPath((Join-Path $videoDir '../../../..'))
if (-not $CandidateConfig) {
    $CandidateConfig = Join-Path $repo 'tmp/vanta-av/app/portable_config'
}
$CandidateConfig = (Resolve-Path -LiteralPath $CandidateConfig).Path
if (-not $WorkRoot) {
    $WorkRoot = Join-Path $repo 'tmp/av10/video/fate'
}
$WorkRoot = [System.IO.Path]::GetFullPath($WorkRoot)
$allowed = [System.IO.Path]::GetFullPath((Join-Path $repo 'tmp/av10/video')).TrimEnd(
    [System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
if (-not ($WorkRoot + [System.IO.Path]::DirectorySeparatorChar).StartsWith(
        $allowed, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "测试输出必须位于 tmp/av10/video 下：$WorkRoot"
}

$luajit = Join-Path $repo 'luajit.exe'
$samples = Join-Path $videoDir 'samples'
$references = Join-Path $videoDir 'ref'
$cases = @('video-visual', 'video-upscale', 'visual-controls')

foreach ($name in $cases) {
    $work = Join-Path $WorkRoot $name
    New-Item -ItemType Directory -Force -Path (Join-Path $work 'files'), (Join-Path $work 'cache') | Out-Null
    $actual = Join-Path $work 'actual'
    $stderr = Join-Path $work 'stderr.txt'
    & $luajit (Join-Path $samples "$name.lua") $CandidateConfig $work 2> $stderr |
        Set-Content -LiteralPath $actual -Encoding UTF8
    if ($LASTEXITCODE -ne 0) {
        $message = if (Test-Path -LiteralPath $stderr) {
            Get-Content -Raw -Encoding UTF8 -LiteralPath $stderr
        } else { '' }
        throw "$name LuaJIT 退出码 $LASTEXITCODE`n$message"
    }
    if ((Get-Item -LiteralPath $stderr).Length -ne 0) {
        throw "$name 标准错误非空：$(Get-Content -Raw -Encoding UTF8 -LiteralPath $stderr)"
    }
    $expectedText = (Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $references $name)).Replace("`r`n", "`n")
    $actualText = (Get-Content -Raw -Encoding UTF8 -LiteralPath $actual).Replace("`r`n", "`n")
    if ($expectedText -cne $actualText) {
        throw "$name 与参考输出不一致"
    }
    Write-Host "PASS $name"
}
