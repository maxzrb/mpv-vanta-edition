# 构建时固定整套输入，本地验收允许替换为兼容的完整版本。
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RuntimeRoot,
    [string]$ExpectedManifestHash
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $RuntimeRoot).Path
$sums = Join-Path $root 'SHA256SUMS.txt'
if (-not (Test-Path -LiteralPath $sums -PathType Leaf)) { throw "缺少 FFmpeg 校验清单 $sums" }
$hash = (Get-FileHash -LiteralPath $sums -Algorithm SHA256).Hash.ToLowerInvariant()
if ($PSBoundParameters.ContainsKey('ExpectedManifestHash') -and $hash -ne $ExpectedManifestHash) {
    throw 'FFmpeg Shared 校验清单与核心构建基线不一致'
}

# 只对目录中实际枚举出的文件求哈希，避免把清单中的任意路径当作输入。
$files = @{}
foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -File -Force) {
    $relative = [IO.Path]::GetRelativePath($root, $file.FullName).Replace([char]92, [char]47)
    if ($relative -ne 'SHA256SUMS.txt') { $files.Add($relative, $file.FullName) }
}
$required = @(
    'ffmpeg.exe', 'ffplay.exe', 'ffprobe.exe', '基线.txt', '使用说明.txt',
    'reports/ffmpeg-buildconf.txt', '参考表/说明.txt', 'runtime/gcc/libwinpthread-1.dll',
    'runtime/libs/libffi-8.dll', 'runtime/ffmpeg/ffmpeg.dll', 'runtime/ffmpeg/ffplay.dll',
    'runtime/ffmpeg/ffprobe.dll'
)
foreach ($dll in 'avutil-61', 'swresample-7', 'swscale-10', 'avcodec-63', 'avformat-63', 'avfilter-12', 'avdevice-63') {
    $lib = 'lib' + $dll.Split('-')[0]
    $required += "runtime/ffmpeg/$dll.dll", "sdk/lib/$lib.dll.a", "sdk/include/$lib/version.h", "sdk/lib/pkgconfig/$lib.pc"
}
foreach ($name in $required) {
    if (-not $files.ContainsKey($name)) { throw "FFmpeg Shared 缺少 $name" }
}
$expected = @{}
foreach ($line in Get-Content -LiteralPath $sums -Encoding UTF8) {
    if ($line -notmatch '^([0-9a-f]{64})  (.+)$') { throw 'FFmpeg SHA256SUMS.txt 格式错误' }
    $relative = $Matches[2]
    if ($expected.ContainsKey($relative)) { throw "FFmpeg 清单重复列出 $relative" }
    if (-not $files.ContainsKey($relative)) { throw "FFmpeg Shared 缺少 $relative" }
    $expected.Add($relative, $Matches[1])
}
if (-not $expected.Count) { throw 'FFmpeg SHA256SUMS.txt 为空' }
if ($files.Count -ne $expected.Count) {
    $extra = $files.Keys | Where-Object { -not $expected.ContainsKey($_) } | Sort-Object
    throw "FFmpeg 目录含清单外文件 $($extra -join ', ')"
}
foreach ($name in $expected.Keys) {
    if ((Get-FileHash -LiteralPath $files[$name] -Algorithm SHA256).Hash -ne $expected[$name]) {
        throw "FFmpeg Shared 文件校验失败 $name"
    }
}
Write-Host "FFmpeg Shared 校验通过，共 $($files.Count) 个文件"
