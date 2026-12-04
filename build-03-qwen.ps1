param(
    [Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version,
    [string]$OutputDir = 'release'
)
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'python.exe') -B (Join-Path $PSScriptRoot 'tools/pack-qwen.py') (Join-Path $PSScriptRoot $OutputDir) $Version
if ($LASTEXITCODE -ne 0) { throw '03 Qwen 构建失败' }
