[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$SdkRoot,

    [string]$OutputDir = (Join-Path $PSScriptRoot 'dist'),

    [string]$ToolchainRoot = 'C:\msys64\ucrt64'
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)

$sdk = (Resolve-Path -LiteralPath $SdkRoot).Path
$out = [System.IO.Path]::GetFullPath($OutputDir)
$gxx = Join-Path $ToolchainRoot 'bin\g++.exe'
if (-not (Test-Path -LiteralPath $gxx -PathType Leaf)) {
    throw "未找到 UCRT64 g++：$gxx"
}
$env:PATH = (Join-Path $ToolchainRoot 'bin') + ';' + $env:PATH
foreach ($required in @(
    'base\funknown.h',
    'base\ipluginbase.h',
    'vst\ivstcomponent.h',
    'vst\ivstaudioprocessor.h',
    'vst\ivsteditcontroller.h',
    'vst\vstspeaker.h'
)) {
    $candidate = Join-Path $sdk $required
    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
        throw "VST3 SDK 缺少文件：$candidate"
    }
}

$buildDir = Join-Path $out 'build'
$stageRoot = Join-Path $buildDir 'include'
$stageApi = Join-Path $stageRoot 'pluginterfaces'
$objDir = Join-Path $buildDir 'obj'
$dll = Join-Path $out 'vst3_host.dll'

if (Test-Path -LiteralPath $stageApi) {
    $resolvedStage = (Resolve-Path -LiteralPath $stageApi).Path
    if (-not $resolvedStage.StartsWith($out, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "拒绝清理输出目录之外的路径：$resolvedStage"
    }
    Remove-Item -LiteralPath $resolvedStage -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $stageApi, $objDir | Out-Null
foreach ($dir in @('base', 'vst', 'gui', 'test')) {
    $source = Join-Path $sdk $dir
    if (Test-Path -LiteralPath $source -PathType Container) {
        Copy-Item -LiteralPath $source -Destination (Join-Path $stageApi $dir) -Recurse
    }
}

$sdkMap = $sdk.Replace('\', '/')
$outMap = $out.Replace('\', '/')
$commonFlags = @(
    '-std=c++17',
    '-O2',
    '-pipe',
    '-march=x86-64-v3',
    '-mtune=generic',
    '-DNDEBUG',
    '-DWIN32_LEAN_AND_MEAN',
    '-DNOMINMAX',
    '-ffunction-sections',
    '-fdata-sections',
    '-fno-ident',
    '-frandom-seed=vst3-host',
    "-ffile-prefix-map=$sdkMap=/vanta/vst3-sdk",
    "-ffile-prefix-map=$outMap=/vanta/vst3-host",
    "-I$stageRoot",
    "-I$PSScriptRoot"
)

$sources = @(
    (Join-Path $PSScriptRoot 'vst3_host.cpp')
)
$objects = @()
$index = 0
foreach ($source in $sources) {
    $object = Join-Path $objDir ("unit{0}.o" -f $index)
    & $gxx @commonFlags -c $source -o $object
    if ($LASTEXITCODE -ne 0) {
        throw "编译失败：$source"
    }
    $objects += $object
    $index++
}

& $gxx @commonFlags -shared -static -static-libgcc -static-libstdc++ `
    '-Wl,--gc-sections' `
    '-Wl,--no-insert-timestamp' `
    '-Wl,--exclude-libs,ALL' `
    '-Wl,--disable-auto-image-base' `
    '-Wl,--image-base,0x180000000' `
    '-Wl,--dynamicbase' `
    '-Wl,--nxcompat' `
    $objects `
    '-luser32' `
    '-lgdi32' `
    '-lole32' `
    '-lshell32' `
    -o $dll
if ($LASTEXITCODE -ne 0) {
    throw '链接 vst3_host.dll 失败'
}

Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'vst3_host.h') `
    -Destination (Join-Path $out 'vst3_host.h') -Force

$hash = (Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host "已生成：$dll"
Write-Host "SHA-256：$hash"
