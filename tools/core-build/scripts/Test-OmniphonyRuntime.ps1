[CmdletBinding()]
param([Parameter(Mandatory)][string]$RuntimeRoot)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $RuntimeRoot).Path
$manifest = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../manifest.json') -Encoding UTF8 -Raw | ConvertFrom-Json
$entries = @($manifest.omniphony.files.PSObject.Properties)
$files = @(Get-ChildItem -LiteralPath $root -Recurse -File -Force)
if (!$entries.Count -or $files.Count -ne $entries.Count) { throw 'Omniphony 文件集合不符' }
foreach ($entry in $entries) {
    $path = Join-Path $root $entry.Name
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $entry.Value) {
        throw "Omniphony 校验失败 $($entry.Name)"
    }
}
Write-Host "Omniphony 校验通过，共 $($entries.Count) 个文件"
