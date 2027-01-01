# Vanta 核心源码可复现构建

本目录通过 manifest.json 固定自定义 mpv 核心的上游提交、mpv 与辅助依赖补丁、subrandr 依赖锁、MSYS2 基础归档、381 个完整包和 Rust 工具链。构建从空源码、空依赖前缀、空 Meson 目录和空 Cargo target 开始，不读取根目录现有核心、正式前缀或构建缓存。

## D3D11 窗口呈现

[`--d3d11-presentation=compat|auto|ipm|dcomp`](../patches/mpv/d3d11-presentation.patch) 默认 `compat`。桌面版 gpu-next 在原 D3D11 设备上按帧选择渲染目标。新接口只从系统目录动态解析，缺失时旧系统仍能加载核心。两条实验路径沿用原 libplacebo 颜色参数与像素格式，原窗口交换链负责回退。详见[适用范围与验证](../../docs/modernization/D3D11硬件独立翻转-20261226.md)。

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

仓库物理路径可以含空格。将项目 `tmp/` 中的工作目录通过空闲盘符映射为无空格路径，`-MsysRoot` 与 `-BuildRoot` 均用该盘符，保留 `V:` 给构建脚本。编译器和资源编译器显式使用同一个 UCRT64 前缀，libsixel 使用该工具链的链接器。libplacebo 的系统库按库名解析，静态归档则固定到本轮安装目录。构建完成后解除本次建立的盘符映射。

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
3. 按清单解压 9 份锁定的源码归档并应用补丁，包括 GLib 2.90.2 发布归档。
4. 校验 subrandr `Cargo.lock` 的 SHA-256 和 264 个 dependency。
5. 从 PyPI 下载固定 CUDA Runtime wheel，核对大小和 SHA-256。
6. 从源码构建 GIO、libsixel、davs2、uavs3d、libaribcaption、subrandr、libplacebo 和 mpv，并链接通过校验的 FFmpeg Shared SDK。
7. 执行 Meson 安装步骤，取用 `strip=true` 后的 `mpv.exe` 与 `mpv.com`。
8. 将编译根统一映射为 `V:\`，归一化源码、依赖、Rust target 和 PE 时间戳。
9. 输出 `mpv.exe`、`mpv.com`、`mpv-core.dll`、`runtimes/gio`、完整 `runtimes/ffmpeg` 与 `runtimes/omniphony`、`BUILDINFO.json` 和 `SHA256SUMS.txt`。

播放器启动器优先加载 `runtimes/gio/libgio-2.0-0.dll`。该库用[固定版本的 GLib](https://download.gnome.org/sources/glib/2.90/glib-2.90.2.tar.xz) 和[按需初始化补丁](../patches/glib/win32-defer-appinfo.patch)构建，只推迟 Windows 应用关联枚举。真正查询关联时由 GIO 等待首次枚举完成。目录同时保留相应许可证。播放器没有这份可选库时使用 FFmpeg 自带版本。FFmpeg 工具入口和整套运行库的固定散列保持原值。独立升级 FFmpeg 时，需核对随附 GLib 与 GIO 的版本、导出符号、依赖和 `gio mime` 的查询结果。

源码归档下载使用三次重试和 `.partial` 临时文件。已有归档只有在大小与 SHA-256 同时正确时才会复用。

产物位于 `<BuildRoot>\dist`。

## 私用全量包与 FFmpeg

`build-all-packages.ps1 -Version $Version -IncludePrivate` 和复用分包时的 `build-full-private.ps1 -Version $Version` 共用[配套归档入口](scripts/New-PrivateArchives.ps1)。两份 7z 和两份同名 `.sha256` 写在同一个输出目录。只留在本地，不纳入公开资产或公开校验单。版本号由维护者指定。

- `mpv-full-private-vX.Y.Z.7z` 仍按 01、02、03、04 的顺序合并。
- `ffmpeg-full-private-vX.Y.Z-<提交前12位>.7z` 包含顶层 `ffmpeg/`，可以独立解压使用。文件名中的版本是配套播放器版本。FFmpeg 自己的版本、完整提交与指纹分别见 `reports/ffmpeg-version.txt`、`基线.txt` 和 `SHA256SUMS.txt`。
- 先在本次输出目录、中间分包目录及项目 `release/` 查找同一提交短号的独立私包，优先使用最近的有效归档。核对原文件名及其 `.sha256` 后逐字节复制，检查归档路径集合、`7z t`、运行库清单和每个文件的 SHA-256。即使提交相同，只要构建内容有变化就不能复用。没有合格旧包时才压缩独立的 FFmpeg 7z。
- 跨 mpv 版本复用时，独立 7z 的内容和 SHA-256 保持不变，校验文件写入本次配套文件名。mpv 个人私包仍从本次合并树完整生成，解压后可以直接运行，不需要再展开独立的 FFmpeg 包。
- 本地构建后在 `release/` 保留 01、02 两个分卷、03、04 及分包校验清单，与两份私包并排存放。默认从输出目录读取分包。需要从其他目录取分包时，可单独给 `build-full-private.ps1` 传 `-InputDir`。安装器仍从 `-OutputDir` 选择，归档过程不删除分包。
- FFmpeg 全量私包每月例行更新一次。遇到上游重大更新时可提前。维护时单独运行 [Update-FFmpegRuntime.ps1](scripts/Update-FFmpegRuntime.ps1)，锁定当时的主线提交。已有相同版本时复用，需要新版本时构建并验收，通过后立即启用 v3，同步 `runtimes/ffmpeg`、核心构建清单和组件锁。后续 mpv 核心编译直接使用这套 SDK 和导入库。
- mpv 更新和打包按[本地锁定版本](scripts/Get-InstalledFFmpegCommit.ps1)取用全量版。总入口在 01 前读取提交号，01 和 04 沿用本地组件锁。复用 02、03 时也不需要先运行 FFmpeg 更新。合并私包、打配套 7z 时不查询 FFmpeg 上游，不触发 FFmpeg 编译或播放回归。即便上游新增普通提交也沿用同一版，直到下一次维护。
- 合并私包时核对暂存树中的核心和依赖。与本机版本一致的 FFmpeg 直接使用。旧版运行库只在暂存树中整套换入，播放器文件不符时停止。AV1 等播放策略保留在 mpv 核心。
- 需要复验历史组合时，显式传入 `-PrivateCandidate $Record -FFmpegCommit $Commit`。两项分别对应本机生成的 `validated.json` 和 40 位完整提交号。仅传 `-FFmpegCommit` 时按该提交核验合并树原有的运行库。
- 在本机私库运行 `status` 可对照最近验收和 mpv 使用的版本，`status --refresh` 可单独检查重要上游变更。维护时保留原有全量扩展，定位、调度与字幕策略优先由 mpv 处理。私库源文件、离线输入及私用归档不加入公开仓库。

打包前验证组件清单、运行库的文件集合与逐项摘要。两个压缩包分别运行 `7z t`，再解出各自的 FFmpeg，在[运行库检查脚本](scripts/Test-FFmpegRuntime.ps1)中比对同一份清单和实际文件。验收失败时不替换上一套输出。演练时指定单独的 `-OutputDir tmp/…`，正式发布另按根目录的发布流程执行。

## 固定范围

本轮 mpv 内置运动补偿需要 libplacebo API 418 或更高，构建清单使用 420。编译播放器时由本次构建的 `libplacebo.pc` 指向安装目录中的静态归档，链接前检查 Meson 的实际输入，防止选中 MSYS2 自带的同名旧库。运行 `mpv.com --no-config --version` 应报告 libplacebo 7.420.0。[杜比视界原帧保护](../patches/mpv/dovi-frame-mixing.patch) 在计算队列半径和时戳前生效，仅对已带杜比视界元数据且启用 CB1 或请求 TV-led 的画面暂停混帧。对应验收见[内置补帧 FATE](../fate/README.md#mpv-内置运动补偿)。

当前使用本机 v3 全量版。FFmpeg Max Shared 含 nonfree 配置，仅在本机私用。不得将当前运行库或含它的归档作为公开下载。

| 组件 | 固定提交或版本 |
|---|---|
| mpv | `af4a2cd74959d5f734f3d772dae7362c661cf740` |
| FFmpeg | `c6fb622a103b2fa29f2b8535a23d11b9c5da9ca0` |
| libplacebo | `aaafef9d3f42daadb89511a04a83f6355443abae` |
| GLib / GIO | 2.90.2，归档 SHA-256 见清单 |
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

当前构建依照 `manifest.json` 配对应用 [CB1 补丁](../patches/cb1/README.md#当前动态版的帧处理)。更改播放器或 libplacebo 的共享结构时同步编译，两边分别固定补丁哈希。验证方法见 [CB1 回归](../fate/README.md#cb1-镜头内亮度稳定性)。`tools/fate/samples/cb1-reference-7.420.patch` 只供独立旧核计算参考值，禁止加入生产补丁链。

[FEL 合并缩小补丁](../patches/libplacebo/fel-fp32-tiled-downscale.patch)依赖分离重建和 FP32 二倍缩小补丁。在 D3D11 硬件上将部分 CB1 SDR 的解码、线性化和纵向缩小合并，按两列存储六个 FP32 分量。只对重建后的离散 12 位平面做可逆的居中存储。横向缩小和颜色映射继续使用 FP32。用 [FEL 呈现回归](../fate/README.md#cb1-hdr10-与双层播放)核对无钩子输出，带采样钩子的四阶段检查会走原路径。

[P7 单轨分流补丁](../patches/mpv/fel-el-packet-view.patch)在 mpv 的 `dovi_split` 调用前检查 hvcC 四字节长度、HEVC 头和基础层切片。遇到首个 63 类 NAL 时，仅将交给增强层过滤器的包视图移至该位置。基础层继续持有完整的原始包，后续 RPU 与尾部填充都保留。无法识别的前缀、其他长度和 Annex B 继续传整包。用 [fate-cb1-fel-packets](../fate/ref/cb1-fel-packets) 逐包核对两路，再以原片检查直采、呈现和调色。

[横纵合并补丁](../patches/libplacebo/fel-fp32-horizontal-tile.patch)紧随上项应用。完整二倍缩小且目标纹理与输出矩形一致时，颜色解码、纵向和横向八抽头复用同一块工作组内存。每个 64×16 工作组输出至多 29×16 个像素，缩小后以目标尺寸平铺三个 FP32 通道。最终映射从这张 R32F 纹理读出线性 RGB，防止映射阶段的精度约束改变上游解码矩阵的舍入。目标翻转、画面偏移、纹理或工作组资源不足时保留上项路径。可在 `vo-passes/fresh` 中检查 `[FEL fused]` 和 `[FEL tiled]` 是否在同一阶段，且下一阶段具有 `FEL linear RGB`。详见[横向缩小与硬解调度复测](../../docs/modernization/FEL横向映射与硬解调度-20270101.md)。

[全范围色度补丁](../patches/libplacebo/full-range-chroma.patch)按 H.273 的式 36～38 解码 YCbCr 和 ICtCp。只修正全范围正端整数化前的跨度，保持限幅、杜比矩阵和 YCgCo 路线。分别用 [48 组固定整数输入和广色域参考](../fate/README.md#hq-广色域-sdr-的整数和浮点交接) 核对量化前后的画面。

[HQ 限幅偏置补丁](../patches/libplacebo/hq-yuv-origin.patch)只调整普通限幅 YCbCr 主画面的矩阵运算顺序，按实际采样位深先扣除黑位和色度中点。保持公开解码接口、叠加层、全范围输入、杜比重建和手动亮度控制不变。用[稠密灰阶回归](../fate/README.md#整数灰阶与-fp16-舍入)核对原始整数、三通道中性、单调性、半精度量化及各次写回。

[ICtCp 标签补丁](../patches/mpv/ictcp-transfer.patch)在导入 AVFrame 和合并容器标签后，根据 H.273 的传递特性选择 PQ 或 HLG 矩阵。仅在 ICtCp 原色缺失时按 BT.2100 补 BT.2020。更改帧导入或色彩推断时复测 [40 组 ICtCp](../fate/README.md#ictcp-的传递特性和原色)。

[色度中间纹理补丁](../patches/libplacebo/chroma-plane-cache.patch)仅在两遍正交重建的源色度平面上选择支持线性采样的 FP32。适用 HQ、普通全范围和 ICC。默认双线性、单轴重建和主图缩放不增加该纹理。CB1 SDR 本身要求 32 位中间精度，HDR10 专用实现不走这个补丁。缺少对应纹理时保留原格式。用 `test-color-input-paths-fate.py --trace-planes` 核对实际格式和精度。

[HDR 帧属性补丁](../patches/mpv/hdr-frame-metadata.patch)维护滤镜前后的源峰值与重建状态。[单帧缓存补丁](../patches/libplacebo/hq-single-frame-cache.patch)只在 HQ 整数 sRGB 呈现前把单帧缓存提高到 RGBA32F，实际混帧和浮点输出不变。改动以上任一补丁时，复测 `fate-hq-filter-peak`、`fate-dovi-filter-roundtrip` 和完整配置的 CCD／RIFE，分别核对暂停、播放与滤镜重建。

AV3A 桥的 Rust 构建也继承固定时间戳。通过 `CARGO_ENCODED_RUSTFLAGS` 把源码、Cargo 缓存和构建根路径分别归一化，保留路径中的空格。与主程序一样移除次序不稳定的私有符号，保留 PE 导出。构建结束后恢复调用方的环境。用 `Test-Core.ps1` 核对实际加载和 PCM 参考。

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

比较三个核心文件、三个 FFmpeg 工具、VST3 与 TV-led 两个桥和两份构建清单。清单覆盖其余产物。新参考路径为 `tools/fate/ref/core-build-dynamic-repro`，仅首次建立参考时使用 `-UpdateReference`。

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

AV1 4:4:4 12 位探测、模块标识和[硬解非参考帧选择](../patches/mpv/av1-hw-nonref.patch)都由 mpv 实现。共享库的模块摘要只用于诊断。现有全量版不应用[旧 FFmpeg 补丁](../patches/ffmpeg/README.md)。按变更范围选用[过载追赶](../fate/README.md#通用过载追赶)、[解码线程](../fate/README.md#3fp-软解线程梯子)和[交换链逐位对照](../fate/README.md#d3d11-传输与逐位对照)的专项回归。

[live-nonref.patch](../patches/mpv/live-nonref.patch) 同时处理解码器状态快照和线程升档。线程数与 libdav1d 并行帧深在同一轮选项更新中只重建一次视频链，优先保留已排队的用户定位。更新该补丁时要同时复测开启解码队列后的能力读取和多编码升档。

[vo-burst-pacing.patch](../patches/mpv/vo-burst-pacing.patch) 在视频严重落后且能及时提交绘制时，为连续丢帧增加按媒体时长计算的上限。只作用于原本已决定丢弃的帧，不切换解码方式或丢弃级别。用 [倍速与慢输出测试](../fate/README.md#当前核心的倍速掉帧与内存预算) 验证连续丢帧和实际刷新低于标称值的情况。

## 单核心影音扩展

Build-Core.ps1 使用锁定的 UCRT64 g++ 和 vendor/vst3-pluginterfaces 中的 Steinberg 3.8.0_build_66 接口构建两个桥。产物只从 runtimes/vst3/vst3_host.dll 和 runtimes/tvled/tvled_bridge.dll 加载。构建时通过 compile-core.sh 部署 IAMF、音频滤镜和 gpu-next 接入源码。TV-led 依赖 NVIDIA HDMI 和 D3D11。对照 overlays/tvled 与 overlays/vst3 下的 README 和固定样例复验。

## MVC、AV3A 和物理声道

生产构建按 manifest 顺序应用 audio-device-channel-map.patch 和 av3a-mvc.patch。后者合并了两个驱动共有的注册、选项和解复用修改，覆盖层子目录中的独立开发补丁不再叠加。compile-core.sh 复制驱动及 edge264-mvc 源码。AV3A 使用 Cargo.lock 和 x86_64-pc-windows-gnu 目标构建，加载 runtimes/av3a/av3a_decoder.dll。Test-Core.ps1 对照 MVC 固定参考帧及 AV3A 参考 PCM。
