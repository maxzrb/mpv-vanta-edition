# G4 / G5 / G9 FATE：固定输入与独立参考逐字比较，运行产物只写入 tmp/finish/health。
[CmdletBinding()]
param([string]$PlayerRoot = "")

$ErrorActionPreference = 'Stop'
chcp 65001 > $null
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new()
$OutputEncoding = [Console]::OutputEncoding

$fate = [System.IO.Path]::GetFullPath($PSScriptRoot)
$repo = [System.IO.Path]::GetFullPath((Join-Path $fate '../../../..'))
if (-not $PlayerRoot) { $PlayerRoot = $repo }
$PlayerRoot = (Resolve-Path -LiteralPath $PlayerRoot).Path
$candidate = Join-Path $PlayerRoot 'portable_config'
$samples = Join-Path $fate 'samples'
$refs = Join-Path $fate 'ref'
$workRoot = [System.IO.Path]::GetFullPath((Join-Path $repo 'tmp/finish/health/fate'))
$healthPrefix = [System.IO.Path]::GetFullPath((Join-Path $repo 'tmp/finish/health')).TrimEnd(
    [System.IO.Path]::DirectorySeparatorChar
) + [System.IO.Path]::DirectorySeparatorChar
if (-not $workRoot.StartsWith($healthPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "测试输出必须位于 tmp/finish/health 下：$workRoot"
}
$actualDir = Join-Path $workRoot 'actual'
New-Item -ItemType Directory -Force -Path $actualDir | Out-Null

$luajit = Join-Path $repo 'luajit.exe'
$python = Join-Path $repo 'python.exe'

function Write-Utf8([string]$path, [string]$text) {
    [System.IO.File]::WriteAllText(
        $path,
        $text,
        [System.Text.UTF8Encoding]::new($false)
    )
}

function Normalize-Text([string]$text) {
    if ($null -eq $text) { $text = '' }
    $normalized = $text -replace "`r`n", "`n" -replace "`r", "`n"
    return ($normalized.TrimEnd("`n") + "`n")
}

function Invoke-TextCase([string]$name, [string]$actual, [string]$reference) {
    $actualPath = Join-Path $actualDir $name
    Write-Utf8 $actualPath (Normalize-Text $actual)
    $expected = Normalize-Text ([System.IO.File]::ReadAllText(
        $reference,
        [System.Text.Encoding]::UTF8
    ))
    if ((Normalize-Text $actual) -cne $expected) {
        Write-Host "FATE 失败：$name 与 $reference 不一致"
        Write-Host "实际：$actualPath"
        exit 1
    }
    Write-Host "PASS $name"
}

$syncRaw = & $luajit `
    (Join-Path $samples 'sync-health-run.lua') `
    (Join-Path $candidate 'script-modules/sync-health-core.lua') `
    (Join-Path $samples 'sync-health.lua') 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) { throw "同步健康纯函数 FATE 运行失败`n$syncRaw" }
Invoke-TextCase 'sync-health' $syncRaw (Join-Path $refs 'sync-health')

$samplingRaw = & $luajit `
    (Join-Path $samples 'gpu-sampling.lua') `
    (Join-Path $candidate 'script-modules/system_metrics.lua') 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) { throw "GPU 区间采样 FATE 运行失败`n$samplingRaw" }
Invoke-TextCase 'gpu-sampling' $samplingRaw (Join-Path $refs 'gpu-sampling')

$pacingRaw = & $luajit `
    (Join-Path $samples 'd3d11-pacing.lua') `
    (Join-Path $candidate 'script-modules/d3d11-pacing.lua') 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) { throw "D3D11 窗口调度 FATE 运行失败`n$pacingRaw" }
Invoke-TextCase 'd3d11-pacing' $pacingRaw (Join-Path $refs 'd3d11-pacing')

$musicRaw = & $luajit `
    (Join-Path $samples 'music-mode-run.lua') `
    (Join-Path $candidate 'script-modules/music-mode-core.lua') `
    (Join-Path $samples 'music-mode.lua') 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) { throw "音乐模式纯函数 FATE 运行失败`n$musicRaw" }
Invoke-TextCase 'music-mode' $musicRaw (Join-Path $refs 'music-mode')

$mpvRaw = & $python -B -X utf8 (Join-Path $fate 'test-mpv-fate.py') `
    --runtime $PlayerRoot 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) { throw "真实 mpv FATE 运行失败`n$mpvRaw" }
Invoke-TextCase 'mpv-health' $mpvRaw (Join-Path $refs 'mpv-health')
