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
$core = Join-Path $artifact 'mpv-core.dll'
if (-not (Test-Path -LiteralPath $core)) { throw "缺少 mpv-core.dll：$core" }

& (Join-Path $PSScriptRoot 'Test-OmniphonyRuntime.ps1') -RuntimeRoot (Join-Path $artifact 'runtimes/omniphony')
$ffmpeg=Join-Path $artifact 'runtimes/ffmpeg/ffmpeg.exe'
& (Join-Path $PSScriptRoot 'Test-FFmpegRuntime.ps1') -RuntimeRoot (Split-Path -Parent $ffmpeg)
& python -X utf8 (Join-Path $repoRoot 'tools/test-ffmpeg-runtime-fate.py') --root $artifact
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& python -X utf8 (Join-Path $repoRoot 'tools/test-core-runtime-fate.py') --mpv $mpv --ffmpeg $ffmpeg
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
foreach ($bridge in 'vst3/vst3_host.dll','tvled/tvled_bridge.dll','av3a/av3a_decoder.dll') {
    if (-not (Test-Path -LiteralPath (Join-Path $artifact "runtimes/$bridge") -PathType Leaf)) { throw "缺少运行库 $bridge" }
}
& python -B -X utf8 (Join-Path $repoRoot 'tools/test-iamf-audio-fate.py') --mpv (Join-Path $artifact 'mpv.com')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
