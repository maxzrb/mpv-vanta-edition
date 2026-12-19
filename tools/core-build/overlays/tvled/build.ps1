#requires -Version 7.0
param(
    [string]$BuildDir = "",
    [string]$Compiler = "C:\msys64\ucrt64\bin\g++.exe",
    [switch]$BuildFate
)

$ErrorActionPreference = "Stop"
chcp 65001 > $null
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new()
$OutputEncoding = [System.Text.UTF8Encoding]::new()

$overlay = $PSScriptRoot
$repoRoot = (Resolve-Path (Join-Path $overlay "..\..\..\..")).Path
if (-not $BuildDir) {
    $BuildDir = Join-Path $repoRoot "tmp\vanta-av\tv-work"
}
New-Item -ItemType Directory -Path $BuildDir -Force | Out-Null

if (-not (Test-Path -LiteralPath $Compiler)) {
    throw "找不到编译器: $Compiler"
}

$env:PATH = (Split-Path -Parent $Compiler) + ';' + $env:PATH
$shaderDir = Join-Path $overlay "shaders"
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

function Read-Shader([string]$name) {
    return Get-Content -LiteralPath (Join-Path $shaderDir $name) -Raw -Encoding UTF8
}

$horizontal = Read-Shader "dovi_el_horizontal.hlsl"
$shaderNames = @(
    @("kDoviUnpackP010", "dovi_unpack_p010.hlsl", $false),
    @("kDoviScale", "dovi_scale.hlsl", $false),
    @("kDoviReshape", "dovi_reshape.hlsl", $false),
    @("kDoviPack", "dovi_pack.hlsl", $false),
    @("kDoviFullscreenVs", "dovi_fullscreen_vs.hlsl", $false),
    @("kDoviCopyPs", "dovi_copy_ps.hlsl", $false),
    @("kDoviGuiPs", "dovi_gui_ps.hlsl", $false),
    @("kDoviElVertical", "dovi_el_vertical.hlsl", $false),
    @("kDoviComposeLuma", "dovi_compose_luma.hlsl", $true),
    @("kDoviComposeChroma", "dovi_compose_chroma.hlsl", $true)
)

$builder = [System.Text.StringBuilder]::new()
[void]$builder.AppendLine("// 由 build.ps1 从 shaders/*.hlsl 自动生成，请勿手工修改。")
foreach ($entry in $shaderNames) {
    $symbol = $entry[0]
    $file = $entry[1]
    $expandInclude = $entry[2]
    $source = Read-Shader $file
    if ($expandInclude) {
        $source = $source.Replace('#include "dovi_el_horizontal.hlsl"', $horizontal)
    }
    if ($source.Contains(")TVLED_HLSL`"")) {
        throw "着色器 $file 含有保留的原始字符串结束标记"
    }
    [void]$builder.AppendLine("static constexpr char $symbol[] = R`"TVLED_HLSL(")
    [void]$builder.Append($source)
    if (-not $source.EndsWith("`n")) {
        [void]$builder.AppendLine()
    }
    [void]$builder.AppendLine(")TVLED_HLSL`";")
    [void]$builder.AppendLine()
}
$shaderInc = Join-Path $BuildDir "tvled_shaders.inc"
[System.IO.File]::WriteAllText($shaderInc, $builder.ToString(), $utf8NoBom)

$sources = @(
    "src\tvled_bridge.cpp",
    "src\tvled_nvapi.cpp",
    "src\DvRpuTransport.cpp",
    "src\DvMappingTables.cpp",
    "src\DvGpuCarrier.cpp"
) | ForEach-Object { Join-Path $overlay $_ }

$dll = Join-Path $BuildDir "tvled_bridge.dll"
$args = @(
    "-std=c++20",
    "-O2",
    "-shared",
    "-Wl,--no-insert-timestamp,--image-base,0x180000000",
    "-Wall",
    "-Wextra",
    "-Wno-unknown-pragmas",
    "-Wno-unknown-attributes",
    "-DUNICODE",
    "-D_UNICODE",
    "-DNOMINMAX",
    "-DWIN32_LEAN_AND_MEAN",
    "-I", (Join-Path $overlay "include"),
    "-I", (Join-Path $overlay "src"),
    "-isystem", (Join-Path $overlay "third_party\nvapi"),
    "-I", $BuildDir,
    "-static-libgcc",
    "-static-libstdc++",
    "-o", $dll
) + $sources + @(
    "-Wl,-Bstatic",
    "-lwinpthread",
    "-Wl,-Bdynamic",
    "-ld3d11",
    "-ldxgi",
    "-ld3dcompiler_47",
    "-luser32",
    "-lgdi32",
    "-lole32",
    "-luuid"
)

Write-Output "编译 $dll"
& $Compiler @args
if ($LASTEXITCODE -ne 0) {
    throw "DLL 编译失败，退出码 $LASTEXITCODE"
}

if ($BuildFate) {
    $fateSource = Join-Path $overlay "fate\tvled_fate.cpp"
    if (Test-Path -LiteralPath $fateSource) {
        $fateExe = Join-Path $BuildDir "tvled_fate.exe"
        $fateArgs = @(
            "-std=c++20",
            "-O2",
            "-Wall",
            "-Wextra",
            "-Wno-unknown-pragmas",
            "-Wno-unknown-attributes",
            "-DUNICODE",
            "-D_UNICODE",
            "-DNOMINMAX",
            "-DWIN32_LEAN_AND_MEAN",
            "-I", (Join-Path $overlay "include"),
            "-I", (Join-Path $overlay "src"),
            "-isystem", (Join-Path $overlay "third_party\nvapi"),
            "-I", $BuildDir,
            "-static-libgcc",
            "-static-libstdc++",
            "-o", $fateExe,
            $fateSource,
            (Join-Path $overlay "src\DvRpuTransport.cpp"),
            (Join-Path $overlay "src\DvMappingTables.cpp"),
            "-Wl,-Bstatic",
            "-lwinpthread",
            "-Wl,-Bdynamic",
            "-ld3d11",
            "-ldxgi",
            "-ld3dcompiler_47",
            "-lbcrypt",
            "-luser32",
            "-lgdi32",
            "-lole32",
            "-luuid"
        )
        Write-Output "编译 $fateExe"
        & $Compiler @fateArgs
        if ($LASTEXITCODE -ne 0) {
            throw "FATE 运行器编译失败，退出码 $LASTEXITCODE"
        }
    }
}

Write-Output "构建完成: $dll"
