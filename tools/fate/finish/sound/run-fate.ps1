# 声音生命周期 FATE：固定媒体经独立隐藏桌面实测，候选输出与独立参考逐字比较。
[CmdletBinding()]
param([string]$PlayerRoot = "")

$ErrorActionPreference = 'Stop'
chcp 65001 > $null
[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

$here = [System.IO.Path]::GetFullPath($PSScriptRoot)
$repo = [System.IO.Path]::GetFullPath((Join-Path $here '../../../..'))
if (-not $PlayerRoot) { $PlayerRoot = $repo }
$PlayerRoot = (Resolve-Path -LiteralPath $PlayerRoot).Path
$runner = Join-Path $here 'test-sound-fate.py'

# 隐藏桌面测试需要带 pywin32 的解释器；优先当前 PATH，再回退仓库自带 Python。
$candidates = @()
$candidates += (Get-Command python -All -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
$candidates += Join-Path $repo 'python.exe'
$python = $null
foreach ($candidate in $candidates) {
    if (-not (Test-Path -LiteralPath $candidate)) { continue }
    & $candidate -B -X utf8 -c "import win32api" 2>$null
    if ($LASTEXITCODE -eq 0) {
        $python = $candidate
        break
    }
}
if (-not $python) { throw '未找到带 pywin32 的 Python 解释器' }

& $python -B -X utf8 $runner --root $PlayerRoot
exit $LASTEXITCODE
