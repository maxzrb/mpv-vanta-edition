# 播放器构建只读取最近一次在本机启用的全量版。更新主线由独立维护入口负责。
[CmdletBinding()]
param(
    [string]$PlayerRoot = (Join-Path $PSScriptRoot '../../..')
)

$ErrorActionPreference = 'Stop'
$Build = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$Core = (Get-Content -LiteralPath (Join-Path $PlayerRoot 'portable_config/components.lock.json') -Raw -Encoding UTF8 | ConvertFrom-Json).core
$Runtime = Join-Path $PlayerRoot 'runtimes/ffmpeg'
$Baseline = Get-Content -LiteralPath (Join-Path $Runtime '基线.txt') -Encoding UTF8 -TotalCount 2
$Hash = (Get-FileHash -LiteralPath (Join-Path $Runtime 'SHA256SUMS.txt') -Algorithm SHA256).Hash
$Commit = $Build.ffmpeg_commit
if ($Commit -cnotmatch '^[0-9a-f]{40}$' -or $Core.ffmpeg_commit -cne $Commit -or
    $Baseline[0] -cne "FFmpeg $Commit" -or $Baseline[1] -notmatch '^Max Shared x86-64-v3 · libavcodec \d+\.\d+\.\d+$' -or
    $Hash -ne $Core.runtime_manifest_sha256 -or $Hash -ne $Build.ffmpeg_runtime_manifest_sha256) {
    throw '本地 FFmpeg 全量版与组件锁或核心构建清单不一致，请检查最近一次运行库更新。'
}
$Commit
