param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]$Version,

    [string]$OutputDir = 'release'
)

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
$SevenZip = Join-Path $Root '7z.exe'
$PackageName = "04-mpv-config-v${Version}"
$Stage = Join-Path $Root "tmp/package-build/$PackageName"
$OutputRoot = Join-Path $Root $OutputDir
$Archive = Join-Path $OutputRoot "$PackageName.7z"

if (-not (Test-Path -LiteralPath $SevenZip)) {
    throw "找不到 7z.exe"
}

if (Test-Path -LiteralPath $Stage) { $Stage += '-' + [guid]::NewGuid().ToString('N') }
$null = New-Item -ItemType Directory -Force -Path $Stage
$null = New-Item -ItemType Directory -Force -Path $OutputRoot

# 复制 portable_config（排除大型素材：shaders/vs 归 Extras，script-assets 启动 Logo 归 Base）
$configDest = Join-Path $Stage 'portable_config'
$configSrc = Join-Path $Root 'portable_config'
Write-Host "复制 portable_config/（排除 shaders vs script-assets cache files）..." -ForegroundColor Gray
$null = New-Item -ItemType Directory -Force $configDest
Copy-Item -Recurse -Force "$configSrc\*" $configDest
foreach ($exclude in @('shaders', 'vs', 'cache', 'files')) {
    $exPath = Join-Path $configDest $exclude
    if (Test-Path $exPath) { Remove-Item -Recurse -Force $exPath }
}
# 内置 HarmonyOS Sans SC 字体与其授权文件归 01 Base，04 Config 不重复携带
foreach ($exclude in @('fonts', 'licenses')) {
    $exPath = Join-Path $configDest $exclude
    if (Test-Path $exPath) { Remove-Item -Recurse -Force $exPath }
}
# 备份目录两级约定：
# - 项目根 backup/ = 用户级备份，不进公开包（也不在 portable_config 复制范围内）
# - portable_config 下各 backup/（如 backup、script-opts/backup、scripts/backup）= 开发级备份，
#   是开发升级过程中淘汰但曾可用的脚本/配置，体积小，随包保留以便回滚
# 启动 Logo 素材（启动页/起播格式 Logo）归 01 Base，Config 不重复携带
$assetsPath = Join-Path $configDest 'script-assets'
if (Test-Path $assetsPath) { Remove-Item -Recurse -Force $assetsPath }
    # 个人运行时状态（窗口记忆）不进公开包
    $stateFile = Join-Path $configDest 'script-opts/window_state.conf'
    if (Test-Path $stateFile) { Remove-Item -Force $stateFile }
    # 保留开发备份，排除本机诊断报告。
    $report = Join-Path $configDest 'backup/dxdiag-tmp.txt'
    if (Test-Path -LiteralPath $report) { Remove-Item -LiteralPath $report -Force -ErrorAction Stop }

    # Vanta 安装标记由 01 Base 写入，04 Config 不得覆盖（防止 04 覆盖版本标记）
    $vantaMarker = Join-Path $configDest '.vanta-version'
    if (Test-Path $vantaMarker) { Remove-Item -Force $vantaMarker }

# 项目说明文件：显式目标路径复制（README.MD 必须随 04 包分发）
# 配置包的菜单依赖这两个小型维护入口；单独更新 04 时也必须同步携带。
$installerDest = Join-Path $Stage 'installer'
$null = New-Item -ItemType Directory -Force -Path $installerDest
foreach ($file in @('clear-shader-cache.ps1', 'mpv-清理着色器缓存.cmd')) {
    $src = Join-Path (Join-Path $Root 'installer') $file
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { throw "缺少缓存维护入口：$file" }
    Copy-Item -LiteralPath $src -Destination (Join-Path $installerDest $file)
}

foreach ($file in @('README.MD', '.gitignore')) {
    $src = Join-Path $Root $file
    if (Test-Path -LiteralPath $src) {
        Copy-Item -LiteralPath $src -Destination (Join-Path $Stage $file) -Force
    }
}

# 打包前校验 README.MD 已进入构建目录（缺失即终止）
if (-not (Test-Path -LiteralPath (Join-Path $Stage 'README.MD'))) {
    throw 'README.MD 未进入 04 构建目录，终止打包。'
}

# 清理缓存
$cacheDirs = @(Get-ChildItem -LiteralPath $Stage -Recurse -Directory -Force `
    -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -in @('__pycache__', '.pytest_cache', '.mypy_cache')
    } | Sort-Object FullName -Descending)
foreach ($dir in $cacheDirs) {
    Remove-Item -LiteralPath $dir.FullName -Recurse -Force
}
# 与 Base 相同，清除运行／编译生成文件；保留可回退的开发级备份源码。
$generatedExtensions = @('.pyc', '.pyo', '.log', '.tmp', '.bak', '.pdb', '.obj', '.ilk', '.dmp')
foreach ($file in @(Get-ChildItem -LiteralPath $Stage -Recurse -File -Force)) {
    if ($file.Extension.ToLowerInvariant() -in $generatedExtensions) {
        Remove-Item -LiteralPath $file.FullName -Force
    }
}

$Readme = Join-Path $Stage 'README-Config包.txt'
@"
MPV Vanta Edition 04 Config v${Version}
==================================

这是最终覆盖层，包含个人定制的脚本、OSC 主题和设置。
字体、授权及启动 Logo 素材由 01 Base 提供，本包不重复携带。
安装顺序上排最后，可覆盖前面所有包的同名文件。

安装与覆盖顺序：
  01. 01-mpv-base-v${Version}.7z
  02. 02-mpv-extras-v${Version}.7z.001（将 .002 放在同目录，只解压 .001）
  03. 03-mpv-qwen-asr-v${Version}.7z（可选，含 CPU、显卡和 Intel NPU 后端）
  04. 04-mpv-config-v${Version}.7z（本包，最后安装）

已具备对应 Base 资源时，可以只更新本包。
从 v1.6.1 或更早版本升级，需同时覆盖新版 01 Base 和本包，补齐 fonts/osd。
"@ | Set-Content -LiteralPath $Readme -Encoding UTF8

if (Test-Path -LiteralPath $Archive) {
    Remove-Item -LiteralPath $Archive -Force
}
& $SevenZip a -t7z -mx=7 -md=64m -ms=on $Archive "$Stage\*"
if ($LASTEXITCODE -ne 0) { throw 'Config 包创建失败' }

Write-Host "Config 包已生成：$Archive" -ForegroundColor Green
