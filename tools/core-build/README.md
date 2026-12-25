# Vanta 核心源码可复现构建

本目录通过 manifest.json 固定自定义 mpv 核心的上游提交、mpv 与辅助依赖补丁、subrandr 依赖锁、MSYS2 基础归档、381 个完整包和 Rust 工具链。构建从空源码、空依赖前缀、空 Meson 目录和空 Cargo target 开始，不读取根目录现有核心、正式前缀或构建缓存。

## 空间音频运行库

本地运行库经 SHA-256 校验后存放于 `runtimes/omniphony`。导入器锁定 DLL、YAML、许可证和构建清单。

本地恢复使用 `pwsh -File tools/core-build/scripts/Import-OmniphonyRuntime.ps1 -Source "参考用优秀mpv/VisionMPV_v1.38.14/VisionMPV"`。导入器不会覆盖已有目录。核心构建、01 Base 和 Test-Core 都校验组件文件及 SHA-256。DLL 从播放器目录按需加载，依赖查找限定在组件目录和 Windows 系统目录。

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
  -BuildRoot C:\VantaCoreBuild\v1.7.2-repro-1 `
  -MsysRoot C:\VantaCoreBuild\msys2-locked `
  -Jobs 4 `
  -Clean
```

默认读取 `runtimes/ffmpeg`、`runtimes/omniphony` 及根目录的 `lua51.dll`、`socket/core.dll` 和 `mime/core.dll`。`-FFmpegRuntime` 可指定同一套件的其他存放位置。构建时核对 `manifest.json` 锁定的清单哈希及每个文件。运行时允许独立更新兼容的整套 FFmpeg，缺库不回退到 PATH。

脚本依次执行以下检查与构建。

1. 按 manifest.json 校验全部补丁的 SHA-256，以及源码归档和固定文件的大小与 SHA-256。
2. 比较独立 MSYS2 前缀的完整包清单、工具链版本和锁定标记。
3. 按固定提交创建 8 个 Git 源码树并应用补丁。
4. 校验 subrandr `Cargo.lock` 的 SHA-256 和 264 个 dependency。
5. 从 PyPI 下载固定 CUDA Runtime wheel，核对大小和 SHA-256。
6. 从源码构建 libsixel、davs2、uavs3d、libaribcaption、subrandr、libplacebo 和 mpv，并链接通过校验的 FFmpeg Shared SDK。
7. 执行 Meson 安装步骤，取用 `strip=true` 后的 `mpv.exe` 与 `mpv.com`。
8. 将编译根统一映射为 `V:\`，归一化源码、依赖、Rust target 和 PE 时间戳。
9. 输出 `mpv.exe`、`mpv.com`、`mpv-core.dll`、完整 `runtimes/ffmpeg` 与 `runtimes/omniphony`、`BUILDINFO.json` 和 `SHA256SUMS.txt`。

源码归档下载使用三次重试和 `.partial` 临时文件。已有归档只有在大小与 SHA-256 同时正确时才会复用。

产物位于 `<BuildRoot>\dist`。

## 固定范围

本轮 mpv 内置运动补偿需要 libplacebo API 418 或更高，构建清单使用 420。编译播放器时由本次构建的 `libplacebo.pc` 指向安装目录中的静态归档，链接前检查 Meson 的实际输入，防止选中 MSYS2 自带的同名旧库。运行 `mpv.com --no-config --version` 应报告 libplacebo 7.420.0。[杜比视界原帧保护](../patches/mpv/dovi-frame-mixing.patch) 在计算队列半径和时戳前生效，仅对已带杜比视界元数据且启用 CB1 或请求 TV-led 的画面暂停混帧。对应验收见[内置补帧 FATE](../fate/README.md#mpv-内置运动补偿)。

这次只更换播放器及其链接的渲染库。随包的 FFmpeg Max Shared 沿用原清单，含 nonfree 配置，仅在本机私用。不得据此将当前运行库或含它的归档作为公开下载。

| 组件 | 固定提交或版本 |
|---|---|
| mpv | `af4a2cd74959d5f734f3d772dae7362c661cf740` |
| FFmpeg | `0fdbea2f6333392a917d3e8b54635cfdc1174a00` |
| libplacebo | `aaafef9d3f42daadb89511a04a83f6355443abae` |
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

`core-build-repro` 保留旧静态核心的历史结果。新动态核心的完整目录参考须由两次独立构建共同确认，当前入口单独读取动态参考。

准备两个完全独立的物理构建根。

```powershell
pwsh -NoProfile -File tools/core-build/scripts/Build-Core.ps1 `
  -BuildRoot C:\VantaCoreBuild\v1.7.2-repro-1 `
  -MsysRoot C:\VantaCoreBuild\msys2-locked `
  -Clean -SkipFATE

pwsh -NoProfile -File tools/core-build/scripts/Build-Core.ps1 `
  -BuildRoot C:\VantaCoreBuild\v1.7.2-repro-2 `
  -MsysRoot C:\VantaCoreBuild\msys2-locked `
  -Clean -SkipFATE
```

比较三个核心文件、三个 FFmpeg 工具和两份构建清单。新参考路径为 `tools/fate/ref/core-build-dynamic-repro`，仅首次建立参考时使用 `-UpdateReference`。

```powershell
pwsh -NoProfile -File tools/core-build/scripts/Test-ReproducibleBuild.ps1 `
  -ReferenceBuild C:\VantaCoreBuild\v1.7.2-repro-1 `
  -CandidateBuild C:\VantaCoreBuild\v1.7.2-repro-2
```

然后对候选产物运行标准核心运行时 FATE。

```powershell
pwsh -NoProfile -File tools/core-build/scripts/Test-Core.ps1 `
  -ArtifactRoot C:\VantaCoreBuild\v1.7.2-repro-2\dist
```

旧版静态核心的哈希、FATE 结果和干净环境边界见 `docs/modernization/核心源码可复现构建-20261212.md`。

## 视频传输与追赶

按 [manifest.json](manifest.json) 的顺序重放 mpv 和 libplacebo 的配套补丁。D3D11 有效边界采样和动态上传涉及两端接口，必须使用同一组头文件及静态库。交换链格式补丁保证在本帧缓冲上查询色彩空间，需配合 mpv 侧的 D3D11 提交保护，按[固定故障样例](../fate/samples/d3d11-output-failure.json)核对失败回滚和恢复。计时补丁只排除无效读数。独立测试使用的 [故障样本](../fate/samples/) 不进入生产构建。

AV1 4:4:4 12 位自动探测、实际 avcodec 模块标识及解码器原位切换为独立 mpv 补丁。共享 avcodec 的能力核对见 [FFmpeg 补丁说明](../patches/ffmpeg/README.md)。更换核心或运行库时需复验 [过载追赶](../fate/README.md#通用过载追赶)、[解码线程](../fate/README.md#3fp-软解线程梯子) 和 [交换链逐位对照](../fate/README.md#d3d11-传输与逐位对照)。

[live-nonref.patch](../patches/mpv/live-nonref.patch) 同时处理解码器状态快照和线程升档。线程数与 libdav1d 并行帧深在同一轮选项更新中只重建一次视频链，优先保留已排队的用户定位。更新该补丁时要同时复测开启解码队列后的能力读取和多编码升档。

[vo-burst-pacing.patch](../patches/mpv/vo-burst-pacing.patch) 在视频严重落后且能及时提交绘制时，为连续丢帧增加按媒体时长计算的上限。只作用于原本已决定丢弃的帧，不切换解码方式或丢弃级别。用 [倍速与慢输出测试](../fate/README.md#当前核心的倍速掉帧与内存预算) 验证连续丢帧和实际刷新低于标称值的情况。

## 单核心影音扩展

Build-Core.ps1 使用锁定的 UCRT64 g++ 和 vendor/vst3-pluginterfaces 中的 Steinberg 3.8.0_build_66 接口构建两个桥。产物只从 runtimes/vst3/vst3_host.dll 和 runtimes/tvled/tvled_bridge.dll 加载。构建时通过 compile-core.sh 部署 IAMF、音频滤镜和 gpu-next 接入源码。TV-led 依赖 NVIDIA HDMI 和 D3D11。对照 overlays/tvled 与 overlays/vst3 下的 README 和固定样例复验。

## MVC、AV3A 和物理声道

生产构建按 manifest 顺序应用 audio-device-channel-map.patch 和 av3a-mvc.patch。后者合并了两个驱动共有的注册、选项和解复用修改，覆盖层子目录中的独立开发补丁不再叠加。compile-core.sh 复制驱动及 edge264-mvc 源码。AV3A 使用 Cargo.lock 和 x86_64-pc-windows-gnu 目标构建，加载 runtimes/av3a/av3a_decoder.dll。Test-Core.ps1 对照 MVC 固定参考帧及 AV3A 参考 PCM。
