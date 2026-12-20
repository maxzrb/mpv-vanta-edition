#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputDir,
    [string]$Archive,
    [string]$MsysRoot = 'C:\msys64',
    [ValidateRange(1, 256)][int]$Jobs = 8
)

$ErrorActionPreference = 'Stop'
chcp 65001 | Out-Null
[Console]::OutputEncoding = $OutputEncoding = [Text.UTF8Encoding]::new($false)
$revision = '5ecf2ac5bb5e5c343de2ed41fb05d1eeed4760d9'
$expected = '86419fcfe6a40179264c4e4cbb02347f3fd97ba50c0b07feecda131aa9e4ba74'
$output = [IO.Path]::GetFullPath($OutputDir)
$tmp = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../../tmp'))
$work = Join-Path $tmp ('av2-build-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
if (!$Archive) {
    $Archive = Join-Path $work 'dav2d.tar.gz'
    Invoke-WebRequest "https://code.videolan.org/videolan/dav2d/-/archive/$revision/dav2d-$revision.tar.gz" -OutFile $Archive
}
$Archive = (Resolve-Path -LiteralPath $Archive).Path
if ((Get-FileHash -LiteralPath $Archive -Algorithm SHA256).Hash -ne $expected) {
    throw 'dav2d 源码归档 SHA-256 校验失败'
}
& "$env:SystemRoot/System32/tar.exe" -xf $Archive -C $work --strip-components=1
if ($LASTEXITCODE) { throw '解压 dav2d 失败' }

$oldPath = $env:PATH
try {
    $env:PATH = "$MsysRoot/ucrt64/bin;$MsysRoot/usr/bin;$oldPath"
    # 静态链接 dav2d，运行时只依赖 Windows 系统库。
    $build = Join-Path $work 'build'
    # 与 mpv 核心保持相同的 x86-64-v3 基线，C 路径可获得 AVX2 自动向量化。
    & meson setup $build $work --buildtype=release --default-library=static -Denable_tests=false -Denable_tools=false -Denable_asm=true "-Dc_args=-march=x86-64-v3" "-Dcpp_args=-march=x86-64-v3"
    if ($LASTEXITCODE) { throw '配置 dav2d 失败' }
    & ninja -C $build -j $Jobs src/libdav2d.a
    if ($LASTEXITCODE) { throw '编译 dav2d 失败' }
    $dll = Join-Path $build 'av2_decoder.dll'
    # 固定首选基址，避免链接器根据临时输出路径生成不同的重定位值。
    & gcc -std=c11 -Wall -O3 -march=x86-64-v3 -shared -static -s '-Wl,--no-insert-timestamp,--image-base,0x3b78b0000' "-I$work/include" "-I$build/include" "$PSScriptRoot/av2_runtime.c" "$build/src/libdav2d.a" -o $dll
    if ($LASTEXITCODE) { throw '链接 AV2 运行库失败' }
    New-Item -ItemType Directory -Force -Path $output | Out-Null
    Copy-Item -LiteralPath "$work/COPYING",$dll -Destination $output -Force
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'av2.conf') -Destination $output -Force
    Get-FileHash -LiteralPath (Join-Path $output 'av2_decoder.dll')
} finally {
    $env:PATH = $oldPath
}
