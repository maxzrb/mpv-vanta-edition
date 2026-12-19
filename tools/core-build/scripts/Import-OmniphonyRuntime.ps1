# 从本地 VisionMPV 1.38.14 导入与源码锁一致的运行库和许可。
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source,
      [string]$Destination = (Join-Path $PSScriptRoot '../../../runtimes/omniphony'))

$ErrorActionPreference = 'Stop'
$manifest = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../manifest.json') -Encoding UTF8 -Raw | ConvertFrom-Json
$inputs = @{}
foreach ($entry in $manifest.omniphony.files.PSObject.Properties) {
    $name = $entry.Name
    $path = switch -Wildcard ($name) {
        '*.yaml' { Join-Path $PSScriptRoot "../overlays/spatial/$name" }
        '*.dll'  { Join-Path $Source "runtime/$name" }
        default  { Join-Path $Source $name }
    }
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $entry.Value) { throw "来源校验失败 $name" }
    $inputs[$name] = $path
}
if (Test-Path -LiteralPath $Destination) { throw "目标已存在，请使用新目录 $Destination" }
New-Item -ItemType Directory -Path (Join-Path $Destination 'licenses') | Out-Null
foreach ($name in $inputs.Keys) {
    Copy-Item -LiteralPath $inputs[$name] -Destination (Join-Path $Destination $name)
}
& (Join-Path $PSScriptRoot 'Test-OmniphonyRuntime.ps1') -RuntimeRoot $Destination
