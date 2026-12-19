# 空间音频纯函数 FATE：固定输入 → 参考输出逐字比较。
# 直接执行真实模块 spatial-core.lua，不构建额外测试应用。
[CmdletBinding()]
param(
    [string]$LuaJit = ''
)

$ErrorActionPreference = 'Stop'
chcp 65001 > $null
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$repo = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
if ($LuaJit -eq '') { $LuaJit = Join-Path $repo 'luajit.exe' }
$core   = Join-Path $repo 'portable_config/script-modules/spatial-core.lua'
$sample = Join-Path $PSScriptRoot 'samples/spatial.lua'
$driver = Join-Path $PSScriptRoot 'samples/spatial-run.lua'
$ref    = Join-Path $PSScriptRoot 'ref/spatial'
$actualPath = Join-Path $repo 'tmp/fate-spatial/actual.txt'

New-Item -ItemType Directory -Force -Path (Split-Path $actualPath) | Out-Null
function Normalize([string]$text) {
    $text = $text -replace "`r`n", "`n" -replace "`r", "`n"
    return ($text.TrimEnd("`n") + "`n")
}

$raw = & $LuaJit $driver $sample $core 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) { throw "luajit 退出码 $LASTEXITCODE`n$raw" }
$actual = Normalize $raw
[System.IO.File]::WriteAllText($actualPath, $actual, (New-Object System.Text.UTF8Encoding($false)))

$expected = Normalize ([System.IO.File]::ReadAllText($ref, [System.Text.Encoding]::UTF8))
if ($actual -ne $expected) {
    Write-Host 'FATE 失败：实际输出与参考不一致'
    $a = $actual -split "`n"; $e = $expected -split "`n"
    $n = [Math]::Max($a.Count, $e.Count)
    for ($i = 0; $i -lt $n; $i++) {
        $av = if ($i -lt $a.Count) { $a[$i] } else { '<缺>' }
        $ev = if ($i -lt $e.Count) { $e[$i] } else { '<缺>' }
        if ($av -ne $ev) { Write-Host ("行 {0}: 实际=<{1}> 参考=<{2}>" -f ($i + 1), $av, $ev) }
    }
    exit 1
}
Write-Host 'FATE 通过：spatial（固定输入 = 参考输出）'
