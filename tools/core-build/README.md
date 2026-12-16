# Vanta 核心源码可复现构建

本目录固定 v1.7.1 自定义 mpv 核心的上游提交、18 个补丁、subrandr 依赖锁、MSYS2 基础归档、381 个完整包和 Rust 工具链。构建从空源码、空依赖前缀、空 Meson 目录和空 Cargo target 开始，不读取根目录现有核心、正式前缀或构建缓存。

## 机器前提

- Windows 10/11 x64。
- PowerShell 7 或更高版本。
- Git for Windows，`git.exe` 位于 `PATH`。
- 已安装 rustup。
- Windows 自带 `C:\Windows\System32\tar.exe`。
- `V:` 盘符空闲。编译阶段会临时把它映射到物理构建根目录。
- 首次下载与两次完整构建建议预留至少 30 GiB 磁盘。

安装锁定 Rust 工具链。

```powershell
rustup toolchain install 1.100.1-x86_64-pc-windows-gnu --profile minimal
```

## 恢复固定工具链

先下载、校验并缓存基础归档、381 个包及对应签名。

```powershell
pwsh -NoProfile -File tools/core-build/scripts/Fetch-Msys2Packages.ps1 `
  -DownloadRoot C:\VantaCoreBuild\msys2-packages
```

再从 MSYS2 基础归档和完整包缓存恢复独立 UCRT64 前缀。

```powershell
pwsh -NoProfile -File tools/core-build/scripts/Bootstrap-Msys2Toolchain.ps1 `
  -InstallRoot C:\VantaCoreBuild\msys2-locked `
  -DownloadRoot C:\VantaCoreBuild\msys2-packages
```

基础归档、每个包的大小与 SHA-256 都在运行前逐项核对。恢复过程使用基础归档内的独立 pacman runner，并传入 `--noscriptlet`，避免事务更新 `msys2-runtime` 时替换正在执行的自身。恢复完成后会核对 381 行 `pacman -Q`、GCC/G++、binutils、CMake、Meson、Ninja、pkgconf、Python、NASM 和 Rust 提交，再写入 `.vanta-msys2-locked` 标记。

包缓存可保留供离线重建。构建入口只接受与锁文件完全一致并带当前元数据哈希的独立前缀，版本漂移会在下载源码前停止。

## 构建

```powershell
pwsh -NoProfile -File tools/core-build/scripts/Build-Core.ps1 `
  -BuildRoot C:\VantaCoreBuild\v1.7.1-repro-1 `
  -MsysRoot C:\VantaCoreBuild\msys2-locked `
  -Jobs 4 `
  -Clean
```

脚本依次执行以下检查与构建。

1. 校验 18 个补丁、9 个源码归档及全部固定文件的大小与 SHA-256。
2. 比较独立 MSYS2 前缀的完整包清单、工具链版本和锁定标记。
3. 按固定提交创建 9 个 Git 源码树并应用补丁。
4. 校验 subrandr `Cargo.lock` 的 SHA-256 和 264 个 dependency。
5. 从 PyPI 下载固定 CUDA Runtime wheel，核对大小和 SHA-256。
6. 从源码构建 libsixel、davs2、uavs3d、libaribcaption、subrandr、libplacebo、FFmpeg 和 mpv。
7. 执行 Meson 安装步骤，取用 `strip=true` 后的 `mpv.exe` 与 `mpv.com`。
8. 将编译根统一映射为 `V:\`，归一化源码、依赖、Rust target 和 PE 时间戳。
9. 输出 `mpv.exe`、`mpv.com`、`ffmpeg.exe`、`ffprobe.exe`、`BUILDINFO.json` 和 `SHA256SUMS.txt`。

源码归档下载使用三次重试和 `.partial` 临时文件。已有归档只有在大小与 SHA-256 同时正确时才会复用。

产物位于 `<BuildRoot>\dist`。

## 固定范围

| 组件 | 固定提交或版本 |
|---|---|
| mpv | `1eab28e7b5adab874dbe3dc5bb3883ec34be3d94` |
| FFmpeg | `e9abcb89f6b9742694020a1bc3fecc6c22f59ba1` |
| libplacebo | `c2cf6e72daee00cbb8ef089059a5d12c06018cbd` |
| davs2 | `b41cf117452e2d73d827f02d3e30aa20f1c721ac` |
| uavs3d | `0e20d2c291853f196c68922a264bcd8471d75b68` |
| libsixel | `764f4e618c8bbc427fb74622e3227243fe6762fb` |
| libaribcaption | `f1fb3be467dab1418a114439e2e74924d93bfbb0` |
| subrandr | `76ac4d3f1b589567d54a7e5a25d7813132760cf9` |
| AviSynth+ headers | `21fdc997f9724b994896ba5520ddf64d677976b3` |
| AMF | `57ee0cfb0e1a08d9041f77435653794c1b012be0` |
| CUDA Runtime | `12.9.79` |
| MSYS2 基础归档 | `msys2-base-x86_64-20261120.tar.xz` |
| MSYS2 UCRT64 | 381 个锁定包 |
| Rust | `1.100.1-x86_64-pc-windows-gnu` |

精确工具链记录在 `locks/toolchain.json`。完整包版本、仓库、文件名、字节数、SHA-256 和下载地址记录在 `locks/msys2-packages.json`。`locks/msys2-packages.lock` 提供可人工审阅的名称与版本清单。

## 可复现控制

编译器会记录 Meson、FFmpeg 和 Cargo 的构建根、依赖前缀、target 目录以及 native import library 临时路径。构建入口在编译阶段把物理根目录临时映射到唯一 `V:\`，并设置以下输入。

- GCC `-ffile-prefix-map` 与 `-fdebug-prefix-map`。
- 独立 `CARGO_HOME=V:\toolchain\cargo-home`。
- Rust `--remap-path-prefix`。
- `SOURCE_DATE_EPOCH=1765411200`。
- `CARGO_INCREMENTAL=0`、`cargo --locked` 和固定 target。
- `BUILDINFO.json` 使用固定 UTC 时间，不包含物理 `BuildRoot`。

Meson `strip=true` 的安装产物仍包含 PE TimeDateStamp 和 CheckSum。正式入口在继承 `SOURCE_DATE_EPOCH` 的环境内执行 `ninja install`，因此两份独立构建的 PE 时间戳与校验和也会一致。

## 可复现 FATE

当前构建在 sub-cache 之后应用 `tools/patches/cb1/mpv-cb1-stability.patch`。CB1 的 SDR 与 HDR10 输出都自动保护镜头内亮度，验证方法见 [CB1 回归](../fate/README.md#cb1-镜头内亮度稳定性)。

`core-build-repro` 固定的是 2026-12-12 的历史产物。增加补丁后，旧哈希预期不匹配。只有两次独立的完整构建逐字一致后才能更新参考，不能用本地增量链接产物覆盖。

准备两个完全独立的物理构建根。

```powershell
pwsh -NoProfile -File tools/core-build/scripts/Build-Core.ps1 `
  -BuildRoot C:\VantaCoreBuild\v1.7.1-repro-1 `
  -MsysRoot C:\VantaCoreBuild\msys2-locked `
  -Clean -SkipFATE

pwsh -NoProfile -File tools/core-build/scripts/Build-Core.ps1 `
  -BuildRoot C:\VantaCoreBuild\v1.7.1-repro-2 `
  -MsysRoot C:\VantaCoreBuild\msys2-locked `
  -Clean -SkipFATE
```

逐字比较六个固定产物并对照 `tools/fate/ref/core-build-repro`。

```powershell
pwsh -NoProfile -File tools/core-build/scripts/Test-ReproducibleBuild.ps1 `
  -ReferenceBuild C:\VantaCoreBuild\v1.7.1-repro-1 `
  -CandidateBuild C:\VantaCoreBuild\v1.7.1-repro-2
```

然后对候选产物运行标准核心运行时 FATE。

```powershell
pwsh -NoProfile -File tools/core-build/scripts/Test-Core.ps1 `
  -ArtifactRoot C:\VantaCoreBuild\v1.7.1-repro-2\dist
```

实际最终哈希、FATE 结果和干净环境边界见 `docs/modernization/核心源码可复现构建-20261212.md`。
