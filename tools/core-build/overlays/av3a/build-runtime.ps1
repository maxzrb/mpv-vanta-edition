param(
    [Parameter(Mandatory = $true)]
    [string]$OutputDir,
    [string]$GccBin,
    [string]$TargetDir
)

$ErrorActionPreference = 'Stop'
chcp 65001 > $null
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)

$manifest = Join-Path $PSScriptRoot 'runtime\Cargo.toml'
if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) {
    throw "找不到运行库清单：$manifest"
}

if (-not $GccBin) {
    $gcc = Get-Command gcc.exe -ErrorAction SilentlyContinue
    if (-not $gcc) {
        $gcc = Get-Command gcc -ErrorAction SilentlyContinue
    }
    if (-not $gcc) {
        throw '未找到 gcc；请用 -GccBin 指定 UCRT64 bin 目录或将该目录加入 PATH。'
    }
    $GccBin = Split-Path -Parent $gcc.Source
}
$GccBin = (Resolve-Path -LiteralPath $GccBin).Path
$linker = Join-Path $GccBin 'gcc.exe'
if (-not (Test-Path -LiteralPath $linker -PathType Leaf)) {
    throw "找不到 gcc.exe：$linker"
}

$OutputDir = [IO.Path]::GetFullPath($OutputDir)
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
if (-not $TargetDir) {
    $TargetDir = Join-Path $OutputDir 'cargo-target'
}
$TargetDir = [IO.Path]::GetFullPath($TargetDir)

$oldToolchain = $env:RUSTUP_TOOLCHAIN
$oldPath = $env:PATH
$oldLinker = $env:CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER
try {
    # 宿主的构建脚本也需要链接器。未指定工具链时优先使用已安装的 GNU 宿主。
    if (-not $oldToolchain -and (Get-Command rustup.exe -ErrorAction SilentlyContinue)) {
        $installed = @(rustup toolchain list | ForEach-Object { ($_ -split ' ')[0] })
        if ($installed -contains '1.100.1-x86_64-pc-windows-gnu') {
            $env:RUSTUP_TOOLCHAIN = '1.100.1-x86_64-pc-windows-gnu'
        } elseif ($installed -contains 'stable-x86_64-pc-windows-gnu') {
            $env:RUSTUP_TOOLCHAIN = 'stable-x86_64-pc-windows-gnu'
        }
    }
    $env:PATH = "$GccBin;$oldPath"
    $env:CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER = $linker
    & cargo build --manifest-path $manifest --release --locked `
        --target x86_64-pc-windows-gnu --target-dir $TargetDir
    if ($LASTEXITCODE -ne 0) {
        throw "cargo build 失败，退出码 $LASTEXITCODE"
    }
} finally {
    $env:RUSTUP_TOOLCHAIN = $oldToolchain
    $env:PATH = $oldPath
    $env:CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER = $oldLinker
}

$dll = Join-Path $TargetDir 'x86_64-pc-windows-gnu\release\av3a_decoder.dll'
if (-not (Test-Path -LiteralPath $dll -PathType Leaf)) {
    throw "构建未生成运行库：$dll"
}
$destination = Join-Path $OutputDir 'av3a_decoder.dll'
Copy-Item -LiteralPath $dll -Destination $destination -Force
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $destination).Hash.ToLowerInvariant()
Write-Output "已生成：$destination"
Write-Output "SHA-256：$hash"
