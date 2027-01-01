# 每月例行维护或上游重大更新时单独执行。mpv 的构建和打包只读取已启用的版本。
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$LocalBuild = Join-Path $Root 'buildtool/ffmpeg-full-private/vanta_local.py'
if (!(Test-Path -LiteralPath $LocalBuild -PathType Leaf)) {
    throw '缺少本机 FFmpeg 全量版构建入口，无法更新运行库。'
}
$Selection = Join-Path $Root ('tmp/ffmpeg-private/selection-' + [guid]::NewGuid().ToString('N') + '.json')
& python -B -X utf8 $LocalBuild update --selection $Selection | Out-Host
if ($LASTEXITCODE -ne 0) { throw '无法启用最新 FFmpeg 全量版，请查看本次维护日志' }
$Selected = Get-Content -LiteralPath $Selection -Raw -Encoding UTF8 | ConvertFrom-Json
$Lock = (Get-Content -LiteralPath (Join-Path $Root 'portable_config/components.lock.json') -Raw -Encoding UTF8 | ConvertFrom-Json).core
if ($Selected.commit -notmatch '^[0-9a-f]{40}$' -or $Selected.commit -ne $Lock.ffmpeg_commit -or
    $Selected.manifest -ne $Lock.runtime_manifest_sha256) {
    throw '本次锁定的提交或 FFmpeg 清单与已启用版本不一致'
}
$Selected.commit
