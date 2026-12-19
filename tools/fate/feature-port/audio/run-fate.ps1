# 音频控制 FATE：标准样例输入 → 候选模块/真实 mpv → 参考输出逐字比较。
[CmdletBinding()]
param([string]$PlayerRoot = "")

$ErrorActionPreference = 'Stop'
chcp 65001 > $null
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new()
$OutputEncoding = [Console]::OutputEncoding

$fate = [System.IO.Path]::GetFullPath($PSScriptRoot)
$audio = [System.IO.Path]::GetFullPath((Join-Path $fate '..'))
$repo = [System.IO.Path]::GetFullPath((Join-Path $fate '../../../..'))
if (-not $PlayerRoot) { $PlayerRoot = $repo }
$PlayerRoot = (Resolve-Path -LiteralPath $PlayerRoot).Path
$candidate = Join-Path $PlayerRoot 'portable_config'
$mpv = Join-Path $PlayerRoot 'mpv.exe'
$luajit = Join-Path $repo 'luajit.exe'
$python = Join-Path $repo 'python.exe'
$workRoot = [System.IO.Path]::GetFullPath((Join-Path $repo 'tmp/feature-port/audio/feature-port-test'))
$audioPrefix = [System.IO.Path]::GetFullPath((Join-Path $repo 'tmp/feature-port/audio')).TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
if (-not $workRoot.StartsWith($audioPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "测试输出必须位于 tmp/feature-port/audio 下：$workRoot"
}
$actualDir = Join-Path $workRoot 'actual'
$sampleDir = Join-Path $fate 'samples'
$refDir = Join-Path $fate 'ref'
New-Item -ItemType Directory -Force -Path $actualDir | Out-Null

function Write-Utf8([string]$path, [string]$text) {
    [System.IO.File]::WriteAllText($path, $text, [System.Text.UTF8Encoding]::new($false))
}

function Normalize-Text([string]$text) {
    return (($text -replace "`r`n", "`n" -replace "`r", "`n").TrimEnd("`n") + "`n")
}

function Invoke-TextCase([string]$name, [string]$actual, [string]$reference) {
    $actualPath = Join-Path $actualDir $name
    Write-Utf8 $actualPath (Normalize-Text $actual)
    $expected = Normalize-Text ([System.IO.File]::ReadAllText($reference, [System.Text.Encoding]::UTF8))
    if ((Normalize-Text $actual) -cne $expected) {
        Write-Host "FATE 失败：$name 与 $reference 不一致"
        Write-Host "实际：$actualPath"
        exit 1
    }
    Write-Host "PASS $name"
}

function Invoke-Lua([string]$name, [string[]]$arguments, [string]$reference) {
    $raw = & $luajit @arguments 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { throw "$name LuaJIT 失败`n$raw" }
    Invoke-TextCase $name $raw $reference
}

# 纯函数 FATE：升混图、链排序、响度、菜单、换轨保护。
Invoke-Lua 'audio-core' @(
    (Join-Path $sampleDir 'audio-core-run.lua'),
    (Join-Path $candidate 'script-modules/audio-upmix-core.lua'),
    (Join-Path $candidate 'script-modules/audio-chain-core.lua'),
    (Join-Path $candidate 'script-modules/audio-controls-core.lua'),
    (Join-Path $sampleDir 'audio-core.lua')
) (Join-Path $refDir 'audio-core')

Invoke-Lua 'audio-guard' @(
    (Join-Path $sampleDir 'audio-guard-run.lua'),
    (Join-Path $candidate 'script-modules/audio-switch-guard.lua'),
    (Join-Path $sampleDir 'audio-guard.lua')
) (Join-Path $refDir 'audio-guard')

# 项目既有空间、BEQ、声道纯函数 FATE，输出改写到本任务目录。
Invoke-Lua 'spatial' @(
    (Join-Path $repo 'tools/fate/spatial/samples/spatial-run.lua'),
    (Join-Path $repo 'tools/fate/spatial/samples/spatial.lua'),
    (Join-Path $candidate 'script-modules/spatial-core.lua')
) (Join-Path $repo 'tools/fate/spatial/ref/spatial')
Invoke-Lua 'beq' @(
    (Join-Path $repo 'tools/fate/samples/beq-run.lua'),
    (Join-Path $repo 'tools/fate/samples/beq.lua'),
    (Join-Path $candidate 'script-modules')
) (Join-Path $repo 'tools/fate/ref/beq')
Invoke-Lua 'channel-map' @(
    (Join-Path $repo 'tools/fate/channel/samples/channel-map-run.lua'),
    (Join-Path $candidate 'script-modules/audio-devices-core.lua'),
    (Join-Path $repo 'tools/fate/channel/samples/channel-map.lua')
) (Join-Path $repo 'tools/fate/channel/ref/channel-map')

$runtimeRoot = Join-Path $workRoot 'runtime'
if (-not $runtimeRoot.StartsWith($audioPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "拒绝清理测试目录之外的路径：$runtimeRoot"
}
if (Test-Path -LiteralPath $runtimeRoot) {
    Remove-Item -LiteralPath $runtimeRoot -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $runtimeRoot | Out-Null

function New-Runtime([string]$name, [string[]]$scripts, [string[]]$extraModules, [bool]$withVst) {
    $root = Join-Path $runtimeRoot $name
    foreach ($directory in @('scripts', 'script-modules', 'script-opts', 'files')) {
        New-Item -ItemType Directory -Force -Path (Join-Path $root $directory) | Out-Null
    }
    foreach ($script in $scripts) {
        Copy-Item -LiteralPath (Join-Path $candidate "scripts/$script") -Destination (Join-Path $root "scripts/$script") -Force
    }
    foreach ($module in @('audio-chain-core.lua', 'audio-upmix-core.lua', 'audio-controls-core.lua', 'audio-switch-guard.lua', 'safe-file.lua') + $extraModules) {
        Copy-Item -LiteralPath (Join-Path $candidate "script-modules/$module") -Destination (Join-Path $root "script-modules/$module") -Force
    }
    foreach ($option in @('audio_controls.conf', 'audio_passthrough.conf')) {
        $source = Join-Path $candidate "script-opts/$option"
        if (Test-Path -LiteralPath $source) {
            Copy-Item -LiteralPath $source -Destination (Join-Path $root "script-opts/$option") -Force
        }
    }
    if ($withVst) {
        $mverb = ([System.IO.Path]::GetFullPath((Join-Path $sampleDir 'MVerb.vst3'))).Replace('\', '\\')
        $template = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $sampleDir 'vst3-config.json')
        Write-Utf8 (Join-Path $root 'files/vst3.json') $template.Replace('@MVERB@', $mverb)
    }
    return $root
}

function Wait-Result([string]$path, [string]$log, [int]$seconds = 8) {
    $deadline = [DateTime]::UtcNow.AddSeconds($seconds)
    while (-not (Test-Path -LiteralPath $path) -and [DateTime]::UtcNow -lt $deadline) {
        Start-Sleep -Milliseconds 50
    }
    if (-not (Test-Path -LiteralPath $path)) {
        $tail = if (Test-Path -LiteralPath $log) { (Get-Content -Encoding UTF8 -LiteralPath $log -Tail 30) -join "`n" } else { '' }
        throw "mpv 未生成结果：$path`n$tail"
    }
    return Get-Content -Raw -Encoding UTF8 -LiteralPath $path
}

function Assert-LogClean([string]$path, [string]$name) {
    if (-not (Test-Path -LiteralPath $path)) { throw "$name 缺少日志" }
    $bad = Get-Content -Encoding UTF8 -LiteralPath $path | Where-Object {
        $_ -match '\[e\].*(lavfi|aeval|pan=|loudnorm|dynaudnorm|setBusArrangements)|Lua error|stack traceback'
    }
    if ($bad) { throw "$name 日志含音频错误`n$($bad -join "`n")" }
}

function Get-PcmStats([string]$path, [string]$part = 'all') {
    $raw = & $python (Join-Path $sampleDir 'analyze_pcm.py') $path $part 2>&1
    if ($LASTEXITCODE -ne 0) { throw "PCM 分析失败：$path`n$($raw -join "`n")" }
    $map = @{}
    foreach ($line in $raw) {
        $pair = ([string]$line).Split('=', 2)
        if ($pair.Count -eq 2) { $map[$pair[0]] = $pair[1] }
    }
    return $map
}

$runtimeSummaries = [System.Collections.Generic.List[string]]::new()
$stereoInput = Join-Path $sampleDir 'input-stereo.wav'

function Invoke-Feature([string]$case, [string]$key, [bool]$withVst = $false) {
    $scripts = @('audio-passthrough.lua', 'audio-controls.lua')
    if ($withVst) { $scripts += 'vst3.lua' }
    $runtime = New-Runtime $key $scripts @() $withVst
    $out = Join-Path $runtime 'out.txt'
    $log = Join-Path $actualDir "$key.log"
    $pcm = Join-Path $actualDir "$key.wav"
    $menu = Join-Path $runtime 'menu.json'
    if (Test-Path -LiteralPath $pcm) { Remove-Item -LiteralPath $pcm -Force }
    $oldCase, $oldOut, $oldMenu = $env:AV10_FATE_CASE, $env:AV10_FATE_OUT, $env:AV10_MENU_OUT
    $env:AV10_FATE_CASE, $env:AV10_FATE_OUT = $case, $out
    $env:AV10_MENU_OUT = $menu
    Push-Location -LiteralPath $runtime
    try {
        $mpvArgs = @(
            '--no-config', "--config-dir=$runtime", '--load-scripts=no',
            '--vo=null', '--ao=pcm', "--ao-pcm-file=$pcm", '--loop-file=inf',
            '--msg-level=all=info', "--log-file=$log",
            "--script=$(Join-Path $runtime 'scripts/audio-passthrough.lua')",
            "--script=$(Join-Path $runtime 'scripts/audio-controls.lua')",
            "--script=$(Join-Path $sampleDir 'uosc.lua')"
        )
        if ($withVst) { $mpvArgs += "--script=$(Join-Path $runtime 'scripts/vst3.lua')" }
        $mpvArgs += @("--script=$(Join-Path $sampleDir 'audio-feature-probe.lua')", $stereoInput)
        & $mpv @mpvArgs 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "$key mpv 退出码 $LASTEXITCODE" }
    } finally {
        Pop-Location
        $env:AV10_FATE_CASE, $env:AV10_FATE_OUT, $env:AV10_MENU_OUT = $oldCase, $oldOut, $oldMenu
    }
    $result = (Wait-Result $out $log).TrimEnd("`r", "`n")
    Assert-LogClean $log $key
    $runtimeSummaries.Add("-- $key --")
    $runtimeSummaries.Add($result)
    return $pcm
}

foreach ($scheme in @('tv', 'film', 'music')) {
    $key = "upmix-$scheme"
    $pcm = Invoke-Feature $key $key
    $stats = Get-PcmStats $pcm 'all'
    if ($stats.channels -ne '12' -or $stats.active.Split(',').Count -ne 12) {
        throw "$key 未输出全部 12 路：$($stats.rms)"
    }
    $runtimeSummaries.Add("$key.pcm=12ch-all-active")
}

foreach ($preset in @('dialogue', 'r128')) {
    $key = "loudness-$preset"
    $null = Invoke-Feature $key $key
}

$comboPcm = Invoke-Feature 'combo' 'combo-vst' $true
$stats = Get-PcmStats $comboPcm 'all'
if ($stats.channels -ne '12' -or $stats.active.Split(',').Count -ne 12) {
    throw "combo-vst 未经过升混输出 12 路：$($stats.rms)"
}
$runtimeSummaries.Add('combo-vst.pcm=12ch-all-active')

$testPcm = Invoke-Feature 'test-slot' 'test-slot'
$stats = Get-PcmStats $testPcm 'tail'
if ($stats.channels -ne '12' -or $stats.active -ne '5') {
    throw "test-slot 尾段不是仅第 5 路：$($stats.rms)"
}
$runtimeSummaries.Add('test-slot.pcm=12ch-active-5')

$menuPcm = Invoke-Feature 'menu-state' 'menu-state'
$menuFile = Join-Path $runtimeRoot 'menu-state/menu.json'
if (-not (Test-Path -LiteralPath $menuFile)) { throw 'audio_controls 菜单没有发到 uosc 接收桩' }
$menuModel = Get-Content -Raw -Encoding UTF8 -LiteralPath $menuFile | ConvertFrom-Json
if ($menuModel.type -ne 'audio_processing') { throw "菜单类型错误：$($menuModel.type)" }
$runtimeSummaries.Add('menu-state.upmix_hint=' + $menuModel.items[1].hint)
$runtimeSummaries.Add('menu-state.loudness_hint=' + $menuModel.items[2].hint)
$runtimeSummaries.Add('menu-state.upmix_active=' + $menuModel.items[1].items[1].active)
$runtimeSummaries.Add('menu-state.upmix_value=' + ($menuModel.items[1].items[1].value -join ','))

# 直通设备回归：ASIO 暂停源码直通、WASAPI 不强改独占/声道，以及 VST3 稳定槽位号。
$controlsSummaries = [System.Collections.Generic.List[string]]::new()
function Invoke-Controls([string]$case, [string]$probeName) {
    $runtime = New-Runtime "controls-$case" @('audio-passthrough.lua') @() $false
    if ($probeName -eq 'audio-controls-probe.lua' -and $case -eq 'vst3') {
        Copy-Item -LiteralPath (Join-Path $candidate 'scripts/vst3.lua') -Destination (Join-Path $runtime 'scripts/vst3.lua') -Force
        $mverb = ([System.IO.Path]::GetFullPath((Join-Path $sampleDir 'MVerb.vst3'))).Replace('\', '\\')
        $template = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $sampleDir 'vst3-config.json')
        Write-Utf8 (Join-Path $runtime 'files/vst3.json') $template.Replace('@MVERB@', $mverb)
    }
    $out = Join-Path $runtime 'out.txt'
    $log = Join-Path $actualDir "controls-$case.log"
    $oldCase, $oldOut = $env:AV10_FATE_CASE, $env:AV10_FATE_OUT
    $env:AV10_FATE_CASE, $env:AV10_FATE_OUT = $case, $out
    Push-Location -LiteralPath $runtime
    try {
        $arguments = @(
            '--no-config', "--config-dir=$runtime", '--load-scripts=no', '--vo=null',
            '--ao=null', '--loop-file=inf', '--msg-level=all=info', "--log-file=$log"
        )
        if ($case -eq 'asio') { $arguments += '--audio-device=asio/test' }
        elseif ($case -eq 'wasapi') { $arguments += '--audio-device=wasapi/test' }
        $arguments += @(
            "--script=$(Join-Path $runtime 'scripts/audio-passthrough.lua')",
            "--script=$(Join-Path $sampleDir $probeName)"
        )
        if ($case -eq 'vst3') {
            $arguments += "--script=$(Join-Path $runtime 'scripts/vst3.lua')"
        }
        $arguments += $stereoInput
        & $mpv @arguments 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "controls-$case mpv 退出码 $LASTEXITCODE" }
    } finally {
        Pop-Location
        $env:AV10_FATE_CASE, $env:AV10_FATE_OUT = $oldCase, $oldOut
    }
    $result = (Wait-Result $out $log).TrimEnd("`r", "`n")
    Assert-LogClean $log "controls-$case"
    $controlsSummaries.Add($result)
}

$null = Invoke-Controls 'asio' 'audio-controls-probe.lua'
$null = Invoke-Controls 'wasapi' 'audio-controls-probe.lua'
$null = Invoke-Controls 'vst3' 'audio-controls-probe.lua'
Invoke-TextCase 'audio-controls' ($controlsSummaries -join "`n") (Join-Path $refDir 'audio-controls')

# 双音轨实际切换 + 直通重开，验证换轨保护接入后仍可播放。
$switchRuntime = New-Runtime 'switch' @('audio-passthrough.lua') @() $false
$switchOut = Join-Path $switchRuntime 'out.txt'
$switchLog = Join-Path $actualDir 'switch.log'
$oldOut = $env:AV10_FATE_OUT
$env:AV10_FATE_OUT = $switchOut
Push-Location -LiteralPath $switchRuntime
try {
    & $mpv --no-config "--config-dir=$switchRuntime" --load-scripts=no --vo=null --ao=null `
        '--msg-level=all=info' "--log-file=$switchLog" `
        "--script=$(Join-Path $switchRuntime 'scripts/audio-passthrough.lua')" `
        "--script=$(Join-Path $sampleDir 'audio-switch-probe.lua')" `
        (Join-Path $sampleDir 'two-audio.mkv') 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "switch mpv 退出码 $LASTEXITCODE" }
} finally {
    Pop-Location
    $env:AV10_FATE_OUT = $oldOut
}
$switchResult = (Wait-Result $switchOut $switchLog).TrimEnd("`r", "`n")
Assert-LogClean $switchLog 'switch'
$runtimeSummaries.Add('-- switch --')
$runtimeSummaries.Add($switchResult)

$runtimeActual = ($runtimeSummaries -join "`n") + "`n"
$runtimeRef = Join-Path $refDir 'audio-runtime'
if (-not (Test-Path -LiteralPath $runtimeRef)) {
    Write-Utf8 (Join-Path $actualDir 'audio-runtime') $runtimeActual
    throw "缺少运行时参考输出：$runtimeRef"
}
Invoke-TextCase 'audio-runtime' $runtimeActual $runtimeRef

Write-Host 'FATE 全部通过：audio-core / audio-guard / spatial / beq / channel-map / audio-controls / audio-runtime'
