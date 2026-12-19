param(
    [string]$Mpv = ''
)

chcp 65001 | Out-Null
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new()
$PSDefaultParameterValues['Get-Content:Encoding'] = 'utf8'
$ErrorActionPreference = 'Continue'

$root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$samples = Join-Path $PSScriptRoot 'samples'
$refDir = Join-Path $PSScriptRoot 'ref'
$outDir = Join-Path $root 'tmp/fate-channel/fate-out'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

function Read-Normalized([string]$path) {
    return ((Get-Content -Raw -Encoding UTF8 -LiteralPath $path) -replace "`r`n", "`n").TrimEnd("`n")
}

function Assert-Reference([string]$name, [string]$actual, [string]$reference) {
    $actualFile = Join-Path $outDir ($name + '.actual')
    Set-Content -Encoding utf8NoBOM -LiteralPath $actualFile -Value ($actual + "`n")
    if ($actual -cne $reference) {
        Write-Output ("FAIL {0}: actual={1} differs from reference" -f $name, $actualFile)
        exit 1
    }
    Write-Output ("PASS {0}" -f $name)
}

$luajit = Join-Path $root 'luajit.exe'
$runner = Join-Path $samples 'channel-map-run.lua'
$module = Join-Path $root 'portable_config/script-modules/audio-devices-core.lua'
$sample = Join-Path $samples 'channel-map.lua'
$moduleLines = & $luajit $runner $module $sample 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Output 'FAIL channel-map: luajit exited with an error'
    exit 1
}
$moduleActual = (($moduleLines | ForEach-Object { $_.ToString() }) -join "`n").TrimEnd("`n")
Assert-Reference 'channel-map' $moduleActual (Read-Normalized (Join-Path $refDir 'channel-map'))

$manifest = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $samples 'core-mapping.json') | ConvertFrom-Json
if ($Mpv -eq '') {
    $Mpv = Join-Path $root 'mpv.com'
}
$Mpv = (Resolve-Path -LiteralPath $Mpv).Path
if (-not (Test-Path -LiteralPath $Mpv -PathType Leaf)) {
    Write-Output ("FAIL core-mapping: missing mpv runtime {0}" -f $Mpv)
    exit 1
}

$prefix = '^\[\s*\d+\.\d+\]\[[^\]]+\]\[[^\]]+\]\s*'
$kept = '^\[ao/[^\]]+\] (Physical speaker slots:|Invalid audio-device-channel-map:|Physical speaker profile belongs|Physical speaker profile does not cover|audio-device-channel-map is not supported)|^AO: \['
$lines = [System.Collections.Generic.List[string]]::new()
foreach ($case in $manifest.cases) {
    $inputPath = Join-Path $samples $case.input
    $mapDevice = if ($case.PSObject.Properties.Name -contains 'map_device') {
        $case.map_device
    } else {
        'null/test'
    }
    $mpvArgs = @(
        '--no-config'
        '--load-scripts=no'
        '--vo=null'
        '--ao=null'
        '--audio-device=null/test'
        ('--audio-device-channel-map-device=' + $mapDevice)
        ('--audio-device-channel-map=' + $case.map)
        '--msg-level=ao=v,cplayer=info'
        $inputPath
    )
    $raw = & $Mpv @mpvArgs 2>&1 | ForEach-Object { $_.ToString() }
    $code = $LASTEXITCODE
    $lines.Add('case ' + $case.name)
    foreach ($line in $raw) {
        $normalized = $line -replace $prefix, ''
        if ($normalized -match $kept) {
            $lines.Add($normalized)
        }
    }
    if ($code -ne 0) {
        $lines.Add('status=failed')
    }
}
$coreActual = ($lines -join "`n").TrimEnd("`n")
Assert-Reference 'core-mapping' $coreActual (Read-Normalized (Join-Path $refDir 'core-mapping'))

$runtime = Join-Path $root 'tmp/fate-channel/fate-runtime'
$runtimeModules = Join-Path $runtime 'script-modules'
New-Item -ItemType Directory -Force -Path $runtimeModules | Out-Null
Copy-Item -LiteralPath $module -Destination (Join-Path $runtimeModules 'audio-devices-core.lua') -Force
$scriptActualPath = Join-Path $outDir 'audio-devices-script.actual'
$scriptPath = Join-Path $root 'portable_config/scripts/audio-devices.lua'
$probePath = Join-Path $samples 'audio-devices-probe.lua'
$actionsPath = Join-Path $samples 'audio-devices-actions.lua'
$oldActions = $env:AV9_FATE_ACTIONS
$oldOut = $env:AV9_FATE_OUT
$env:AV9_FATE_ACTIONS = $actionsPath
$env:AV9_FATE_OUT = $scriptActualPath
$probeArgs = @(
    '--no-config'
    "--config-dir=$runtime"
    '--load-scripts=no'
    '--idle=yes'
    '--vo=null'
    '--ao=null'
    '--audio-device=null/test'
    "--script=$scriptPath"
    "--script=$probePath"
)
Push-Location $runtime
try {
    $null = & $Mpv @probeArgs 2>&1
    $scriptExit = $LASTEXITCODE
} finally {
    Pop-Location
    if ($null -eq $oldActions) {
        Remove-Item Env:AV9_FATE_ACTIONS -ErrorAction SilentlyContinue
    } else {
        $env:AV9_FATE_ACTIONS = $oldActions
    }
    if ($null -eq $oldOut) {
        Remove-Item Env:AV9_FATE_OUT -ErrorAction SilentlyContinue
    } else {
        $env:AV9_FATE_OUT = $oldOut
    }
}
if ($scriptExit -ne 0 -or -not (Test-Path -LiteralPath $scriptActualPath)) {
    Write-Output 'FAIL audio-devices-script: probe did not complete'
    exit 1
}
$scriptActual = Read-Normalized $scriptActualPath
Assert-Reference 'audio-devices-script' $scriptActual (Read-Normalized (Join-Path $refDir 'audio-devices-script'))
