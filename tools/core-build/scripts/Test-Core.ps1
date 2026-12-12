<#
  对源码构建产物执行固定 FATE 基线。
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ArtifactRoot)

$ErrorActionPreference='Stop'
$repoRoot=(Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$artifact=(Resolve-Path -LiteralPath $ArtifactRoot).Path
$mpv=Join-Path $artifact 'mpv.exe'
if (-not (Test-Path -LiteralPath $mpv)) { throw "缺少 mpv.exe：$mpv" }

$env:APPDATA=Join-Path $artifact 'test-appdata'
$env:LOCALAPPDATA=Join-Path $artifact 'test-localappdata'
New-Item -ItemType Directory -Force -Path $env:APPDATA,$env:LOCALAPPDATA | Out-Null
$ffmpeg=Join-Path $artifact 'ffmpeg.exe'
if (-not (Test-Path -LiteralPath $ffmpeg)) { throw "缺少 ffmpeg.exe：$ffmpeg" }
& python -X utf8 (Join-Path $repoRoot 'tools/test-core-runtime-fate.py') --mpv $mpv --ffmpeg $ffmpeg
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
