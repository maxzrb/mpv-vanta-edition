# MPV Vanta Edition

> 个人定制版 MPV 便携播放器，按编号覆盖、按需组装。
>
> Fork from [gaoxing64/MPV-lazy-full](https://github.com/gaoxing64/MPV-lazy-full) v2.0.0

## 自定义核心源码构建

动态核心的源码构建配方位于 [tools/core-build](tools/core-build/README.md)。该目录固定 mpv、libplacebo、davs2、uavs3d、libsixel、libaribcaption、subrandr、AviSynth+ 的上游提交与归档 SHA-256，固定 23 个核心与辅助依赖补丁、subrandr `Cargo.lock`、381 个 MSYS2 包以及 Rust `1.100.1-x86_64-pc-windows-gnu` 工具链。

```powershell
pwsh -File tools/core-build/scripts/Fetch-Msys2Packages.ps1 `
  -DownloadRoot C:\VantaCoreBuild\msys2-packages

pwsh -File tools/core-build/scripts/Bootstrap-Msys2Toolchain.ps1 `
  -InstallRoot C:\VantaCoreBuild\msys2-locked `
  -DownloadRoot C:\VantaCoreBuild\msys2-packages

pwsh -File tools/core-build/scripts/Build-Core.ps1 `
  -BuildRoot C:\VantaCoreBuild\v2.0.0-repro-1 `
  -MsysRoot C:\VantaCoreBuild\msys2-locked `
  -Clean
```

构建会使用空的源码、依赖、Meson 和 Cargo target，严格校验工具链和全部输入，再临时映射固定 `V:` 路径进行编译，以消除物理目录、PE 时间戳和配置字符串差异。旧版静态核心的 FATE、依赖归档地址核验和构建结果记录在 [核心源码可复现构建](docs/modernization/核心源码可复现构建-20261212.md)。构建入口不使用 GitHub Actions。

## 播放器和 FFmpeg

全量版解压到空目录后运行 `mpv.exe`。播放器、起播检测、动图导出、剪辑和语音字幕共用 `runtimes/ffmpeg`。[本地 FFmpeg 全量私包](tools/core-build/README.md#私用全量包与-ffmpeg)按月或遇上游重大更新时维护。验收通过后即供播放器和后续 mpv 构建、配套打包共用。要在其他目录调用 ffmpeg、ffprobe、ffplay，只需把这个含三个 EXE 的目录加入 PATH。播放器始终按自身位置找库，缺库时会报错。

升级时关闭播放器和正在使用这套 FFmpeg 的程序，保留旧目录，再完整替换运行库。新版需要提供相同主版本和核心所用的全部 API。更换主版本时请用随包 SDK 重建核心。当前 Max Shared 含 nonfree 组件，项目所有者已决定按现状分发；包内保留原始许可提示，使用者应自行确认授权范围。

## 本机语音字幕

选中音轨，按 `Alt+F` 启动或取消识别。设备、节奏和线程设置在「字幕 → 字幕工具 → AI 字幕（Qwen）」。自动线程取 6 和物理核数中的较小值。识别跟随所选音轨和拖动位置，生成的 SRT 默认保存在视频旁，例如 `影片.qwen.a2.srt`。同名文件会另存。

在安装器中勾选「03 Qwen · 本地语音字幕」，或将 03-mpv-qwen-asr-vX.Y.Z.7z 解压至 mpv.exe 所在目录。CPU、显卡与 Intel NPU 后端共用这个组件。只需安装 01 和 03 即可使用。

## AV2 解码（实验性）

01 Base 内含可选的 `runtimes/av2/`，由独立 DLL 完成 AV2 软件解码，核心只保留薄适配器。它支持 8/10 位、4:2:0／4:2:2／4:4:4、MKV 的 `V_AV2` 与 `V_MS/VFW/FOURCC AV02`、MP4、IVF 和裸 OBU 顺序播放，并传递色彩与静态 HDR 元数据。删除整个目录即可停用，其他编码与播放功能不受影响。

同目录的 `av2.conf` 可调解码线程数与帧级并行深度，缺省为自动。AV2 仍属实验性软件解码，早期草案码流可能无法解码，也不支持硬件解码；4K 10 bit 24 fps 需要约 9 至 11 个线程满载，详见 [AV2 运行库说明](tools/core-build/overlays/av2/README.md)。

## 四类包的关系

```
01 Base（核心播放器 + 基本配置，首个安装）
   ↓ 追加
02 Extras（着色器、VapourSynth、Python、工具）
   ↓ 追加
03 Qwen 语音字幕（可选，模型及运行时）
   ↓ 最终覆盖
04 Config（个人设置、OSC 主题，最后安装）
```

| 顺序 | 包 | 解压即用？ | 内容 |
|------|----|------------|------|
| **01** | **Base** | ✅ 基本播放 | mpv 核心 + 运行时 + 基础配置 + 启动 Logo 素材（启动页/起播格式 Logo）+ FFmpeg Max Shared 全套工具与 SDK |
| **02** | **Extras** | ✗ 需要 Base | 着色器、VapourSynth 补帧/超分、Python、工具 |
| **03** | **Qwen 语音字幕** | ✗ 需要 Base | 自带模型、独立 Python、Vulkan 与 Intel NPU 后端 |
| **04** | **Config** | ✗ 需要 Base | 个人设置的最终覆盖层，最后安装；字体、授权和启动 Logo 素材由 01 提供 |

## 安装与覆盖顺序

四类包全部安装时，必须按文件名前缀从小到大覆盖：

1. `01-mpv-base-vX.Y.Z.7z`
2. `02-mpv-extras-vX.Y.Z.7z.001`（`.002` 放在同一目录，只解压 `.001`）
3. `03-mpv-qwen-asr-vX.Y.Z.7z`（可选 AI 字幕）
4. `04-mpv-config-vX.Y.Z.7z`（个人设置，最后安装覆盖）

包之间允许存在交集以保证各自可用性。04 作为最终覆盖层可覆盖前面所有包的同名文件。
v2.0.4 使用基于 [mpv af4a2cd74](https://github.com/mpv-player/mpv/commit/af4a2cd74959d5f734f3d772dae7362c661cf740) 和 [libplacebo aaafef9d3](https://github.com/haasn/libplacebo/commit/aaafef9d3f42daadb89511a04a83f6355443abae)（7.420.0）的核心，并更新 FFmpeg 全量运行库；新增 CB1 HDR10、单轨双层播放与 FEL 分离重建，AV1 硬解过载追赶可由播放器省略安全的非参考帧，同时修复 SUP 定位并优化双层渲染开销。公开包按 01、02、03、04 的顺序安装；个人全量包仅供本地保留，不上传公开 Release。随附 FFmpeg Max Shared 含 nonfree 组件，详见运行库的使用说明；项目所有者已决定按现状分发，使用者应自行确认授权范围。

在「视频滤镜 → 补帧 → mpv 运动补偿 · GPU」可手动启用上游 [运动补偿](https://github.com/mpv-player/mpv/blob/af4a2cd74959d5f734f3d772dae7362c661cf740/DOCS/man/options.rst#L6283-L6299)。默认关闭。此模式由 `gpu-next` 合成中间帧，会增加 GPU 开销，在遮挡、快切等场景可能产生伪影。Alt+i 仍切换低负载的轻量插值。两种内置模式和 VS 补帧互斥。杜比视界使用 CB1 映射或请求 TV-led 直通时，播放器会保留原帧。退出这两种模式后，内置补帧按原选择自动恢复。再次选择当前模式或使用「关闭补帧」即可关闭，脚本会恢复此前接管的同步选项。

脚本保留已有的 `display-*` 同步，必要时临时切换至 `display-resample`。视频帧率接近刷新率时可能无需插值。运动估计不可用时上游可回退到普通混帧，详见画质状态中最近一帧的渲染报告。补帧期间暂停参考帧追赶，避免丢掉运动估计所需的画面。

v2.0.0 改用单核心和独立的 FFmpeg Max Shared 运行库。升级时请先备份个人设置，在空目录按 01、02、03、04 的顺序解压所需组件。01 提供播放器和 runtimes/ffmpeg，02 提供扩展着色器、VapourSynth 与 Python，03 提供本地语音识别，04 最后覆盖配置。个人全量包可直接解压到空目录，仅限本地使用。


个人全量包 `mpv-full-private-vX.Y.Z.7z` 按 01、02、03、04 的顺序合并，附安装器、Qwen 模型和运行时。打开视频后按 `Alt+F` 即可识别当前音轨。同一目录还会生成[配套的 FFmpeg 私包](tools/core-build/README.md#私用全量包与-ffmpeg)和两份 SHA-256 校验文件。独立包里的 `ffmpeg/` 与播放器里的 `runtimes/ffmpeg/` 逐文件一致。FFmpeg 内容不变时直接复用上一次的独立 7z，按本次播放器版本命名。两份私包只在本地保留。
该包含个人运行时状态与工具，只限本地备份和使用，不能公开上传。

## VantaInstaller（推荐）

> 三合一辅助工具：安装 / 卸载 / 设置，单文件自包含、免 .NET 运行时，随 Release 附装。

从 [Releases](https://github.com/maxzrb/mpv-vanta-edition/releases) 下载 `VantaInstaller-win-x64-v0.3.20.exe`，双击即用。

- **安装**：扫描 01~04 增量包（或个人全量包），自动校验完整性，支持覆盖升级与配置备份；可选安装完成后自动注册文件关联。
- **卸载**：默认备份 `portable_config` 到 `文档\MPV Vanta Edition\uninstall-backups`，删除明细日志，可选清理文件关联。
- **设置**：启动/打开目录、文件关联注册（多实例/单实例）、配置备份恢复、检查更新并下载增量包（aria2 多线程 + 镜像测速）、mpv 高频设置调节（默认值即当前 mpv.conf）、缓存清理。
- **手动指定**：可指定已安装的 mpv 位置与配置备份目录，工具台优先识别。

### 文件关联：多实例 / 单实例

注册后可在 Windows「打开方式」里自行选择，两个入口名称不同：

| 入口 | 显示名 | 行为 |
|------|--------|------|
| 多实例 | **MPV Vanta Edition** | 每次双击经 `mpv.exe` 新开窗口 |
| 单实例 | **MPV Vanta Edition (Single Instance)** | 经 `umpv.exe` 通过 IPC 复用已运行的 mpv 窗口（保持 mpv 常驻时生效） |

- 设置中心「文件关联」卡片提供「注册/取消多实例关联」「注册/取消单实例关联」四个按钮，可分别注册；关联写入当前用户，无需管理员权限或 UAC。
- 安装向导「选择组件」页可同时勾选两种入口，安装完成后自动注册；两套应用身份与 ProgID 完全独立，注册或取消其中一个不会影响另一个。
- 默认声明常见视频与音频格式，但不直接篡改扩展名默认值；最终默认播放器仍由 Windows「默认应用」或「打开方式」决定。
- 新版使用 `installer\associations\icons\mpv-document.ico` 作为稳定文档图标。注册时若检测到确属当前目录的旧版 `io.mpv.*` 系统级 ProgID，会创建带标记的 HKCU 兼容覆盖，修复旧图标路径和打开命令，但不会修改 Windows 的 `UserChoice`。

仅使用 01 包或个人全量包、没有 VantaInstaller 时，可直接在 `installer\` 根目录双击以下新版当前用户镜像入口；它们会转发到 `installer\associations\current-user\` 中的唯一实现：

| 操作 | 多实例 | 单实例 |
|------|--------|--------|
| 注册 | `register-multi.bat` | `register-single.bat` |
| 取消 | `unregister-multi.bat` | `unregister-single.bat` |

四个 `mpv-install/uninstall*.bat` 已集中到 `installer\associations\legacy-system-wide\`，明确保留为**旧版系统级兜底入口**：它们写入 HKLM、需要管理员权限，主要用于兼容或清理旧注册，不作为新版默认方案。

## 下载与安装

### 方案一：使用 VantaInstaller（推荐）

下载 [Releases](https://github.com/maxzrb/mpv-vanta-edition/releases) 中的
`VantaInstaller-win-x64-v0.3.20.exe`，双击运行，在「安装」向导中选择
包含 01~04 增量包的目录（或直接勾选「下载并安装」），它会自动完成：

- 安装前对每个包做 SHA-256 校验（有风险会提醒，默认取消）
- 按 `01 Base → 02 Extras → 03 Qwen → 04 Config` 顺序解压覆盖到同一目录
- 可选：安装完成后自动注册文件关联（多实例/单实例，默认勾选多实例）
- 覆盖升级前自动备份 `portable_config`

### 方案二：手动解压（备选）

不安装 VantaInstaller 时，从 [Releases](https://github.com/maxzrb/mpv-vanta-edition/releases) 下载全部包，按顺序解压到**同一目录**：

1. `01-mpv-base-vX.Y.Z.7z`（核心 + 运行时 + 基础配置 + 完整 FFmpeg 运行库，必须）
2. `02-mpv-extras-vX.Y.Z.7z.001` 和 `.002`（着色器 + VapourSynth + Python；两个分卷放同目录，用 7-Zip 打开 `.001` 即可）
3. `03-mpv-qwen-asr-vX.Y.Z.7z`（可选，AI 字幕）
4. `04-mpv-config-vX.Y.Z.7z`（个人配置覆盖层，最后解压）

解压完成后运行 `mpv.exe` 即可。

> 国内直连 GitHub 困难时，可从 ModelScope（魔搭）数据集 [AerithDream/mpv-vanta-edition](https://modelscope.cn/datasets/AerithDream/mpv-vanta-edition) 下载同名分卷（位于 `vX.Y.Z/` 子目录，文件与 GitHub Release 完全一致）；VantaInstaller 的「镜像检测/下载」也已内置该镜像，会自动测速择优。

### 方案三：只用配置

已有 mpv 播放器，只想用这套配置：

1. 下载 `04-mpv-config-vX.Y.Z.7z`
2. 解压到 mpv 的配置目录（覆盖 `portable_config/`）
3. 同时从 01 Base 获取 `portable_config/fonts/` 与 `licenses/`，保持 OSD 字体和图标完整

### 方案四：手动组装

1. 下载任意标准 mpv Windows 构建
2. 下载 `04-mpv-config-vX.Y.Z.7z`，解压到 mpv 目录
3. 从 01 Base 补齐 `portable_config/fonts/` 与 `licenses/`；如需滤镜与工具，再下载 `02-mpv-extras-vX.Y.Z.7z.00x` 解压

## 更新方式

- **仅更新配置**：已有对应 Base 资源时下载最新 Config 包；从 v1.6.1 或更早版本升级需同时覆盖新版 Base 和 Config
- **更新核心**：下载最新 Base 包
- **更新着色器/插件**：下载最新 Extras 包

日常小改动通常只需要更新 Config 包。

## 打包脚本

所有脚本都位于项目根目录，建议在 PowerShell 中从该目录运行。

### 发布前构建分包及个人私包

```powershell
.\build-all-packages.ps1 -Version '1.6.2' -IncludePrivate
```

输出 01 Base、02 Extras 分卷、03 Qwen、04 Config 公开包，以及仅本地保留的个人全量包。按维护者要求，全部构建和验收完成后，才开始上传公开资产；私包不上传。采用 02／03 原样复用流程时，也必须先补齐同版本私包并验收。

### 仅构建公开分包（独立构建用途）

```powershell
.\build-all-packages.ps1 -Version '1.6.2'
```

该命令不会生成私包；不能据此认定本项目发布前的全部构建已完成。

### 分别构建

```powershell
.\build-01-base.ps1 -Version '1.2.0'
.\build-02-extras.ps1 -Version '1.2.0'
.\build-03-qwen.ps1 -Version '1.2.0'
.\build-04-config.ps1 -Version '1.2.0'
.\build-full-private.ps1 -Version '1.2.0'
```

每个公开子包都有独立脚本，可单独构建，也可按需组合：

- `build-01-base.ps1`：构建 01，播放核心 + 运行时 + 基础配置（含 `.vanta-version` 版本标记与内置字体）。
- `build-02-extras.ps1`：构建 02，着色器 + VapourSynth + Python + 工具（自动分卷）。
- `build-03-qwen.ps1`：构建 03，AI 语音识别运行时。
- `build-04-config.ps1`：构建 04，个人设置最终覆盖层（字体、授权及启动 Logo 素材归 01）。
- `build-full-private.ps1`：合并 01–04 和安装器，内含完整 Qwen 本地语音字幕组件（仅本地）。
- `build-all-packages.ps1`：按 01→04 顺序一次构建四个公开包，`-IncludePrivate` 追加个人全量包。
- 所有脚本可用 `-OutputDir '目录名'` 修改输出目录，默认 `release`。

## 配置特性

### 音频
- WASAPI 输出，支持多声道
- 音速调整与音高校正

### 字幕
- 多语言、多格式字幕渲染
- AI 字幕生成（Qwen3-ASR，模型随 03 提供）

### 字体
- OSD 使用 `fonts/osd` 中的七个原样字体副本，减少界面重复加载完整字体库；字幕仍使用完整 `fonts`。维护者换机运行 `tools/prepare-osd-fonts.ps1` 后再打包，字体及授权由 01 Base 交付。
- 便携包内置 HarmonyOS Sans SC Regular/Bold，mpv、uosc、纯文本字幕和相关脚本默认使用该字体，无需安装到 Windows。
- Windows 使用 DirectWrite 处理字体缺字回退；在系统存在时，最终回退到 Microsoft YaHei。统计面板的普通文本使用 HarmonyOS Sans SC，数据列和控制台补全等需要列对齐的字段仍保留 Noto Sans Mono CJK SC。
- HarmonyOS Sans SC 未被修改；原始版权与授权协议见 `portable_config/licenses/HarmonyOS-Sans-SC-LICENSE.md`。

### 界面
- 基于 [uosc](https://github.com/tomasklaen/uosc) 的现代化 OSC
- 移植了来自[杳知mpv整合包](https://github.com/Yaozhil/mpv-Yaozhi/)的优秀uosc界面，并在此基础上做了个人定制
- 汉化统计信息 OSD；CPU 与显卡固定分占两行，采样完成后不改变行位或字号

### 视频处理
- 500+ GLSL 着色器（Anime4K、FSRCNNX、ESRGAN 等 35 类）
- VapourSynth 补帧/超分/降噪（RIFE、SVP、DRBA、ArtCNN）
- 显示能力明确时自动匹配 SDR／HDR 目标；未知时使用 SDR sRGB，支持会话内手动覆盖与可信 ICC

### 快捷键
- `h/j/k/l` — 基本播放控制
- `i` — 临时显示统计信息，`I`或`TAB` — 常驻显示
- `1`~`5`/`0` — 切换统计信息页面
- `Ctrl+0` — 清空着色器；`Ctrl+1/2/3` — 原有 FSRCNNX／FSRCNNX+／Anime4K 推荐方案
- `Ctrl+Alt+0` — 当前启用项（可滚动列表，含详情入口）；完整 Shader 库在「着色器 → 专家库」

「着色器」与「视频滤镜」保留原有推荐、用途、算法家族及分组。滤镜点击一次直接启用，首次模型／引擎初始化在真实播放中完成；HDR、广色域和倍率信息只作提示。组件审计仅供维护者手动执行。RIFE 提供 4.25 Lite、4.26 与 4.26 Heavy，DML、TensorRT、STD／NCNN 独立处理。两类各自清空；补帧、超分、降噪与 Shader 可以组合。

### 播放性能与色彩

普通播放默认用 `auto-safe` 优先选择硬解，CPU 滤镜按需走兼容路径。「视频 → 播放性能」中的「允许 D3D11VA 零复制」和「允许 D3D11 动态上传」可以分别关闭。勾选表示允许使用，实际传输方式见「画面 → 色彩 → 查看状态」。本地新核心仅在通过逐像素验证的显卡、驱动和格式组合上启用加速，其他情况保留常规复制或上传。已验证的硬件范围与回退步骤见[持续播放测试报告](docs/modernization/D3D11无损传输与播放优化-20261224.md)。

色彩模式与「画面 → 色彩 → 色度重建」单独设置。默认色度重建使用双线性，精细色度使用 Spline36。符合条件的 P7 FEL 片源会先分开合成亮度和色度，再用所选滤镜放大色度。切换这两个档位不再改变增强层重建滤波。详见[分离重建与倍速对照](docs/modernization/FEL分离重建-20261231.md)。

首次使用默认「标准」色彩模式，继承原整合包的自动目标及 HDR 映射设置。「HQ 高色准」在 Windows SDR 桌面上播放普通 8 位 Rec.709 时，保留范围归一化和 Y′CbCr 转 RGB 后的码值。遇到显式 sRGB、其他色域或 HDR 转 SDR 素材时，HQ 继续按片源和显示目标做转换。需要转换的素材在 SDR ACM 下采用 FP16 scRGB，由 Windows 负责显示校色。可信 ICC 偏好同时检查显示身份、桌面模式和系统 ICC 报告路径。线性缩小与上述两项选择相互独立。视频滤镜的直属「清空全部视频滤镜」会清除全部 VF，包括外部 VF；着色器仍单独清空。

历史版本采用过 shinchiro 20261111（mpv v0.42.0-38-gbcde6b93c、libplacebo v7.391.0）。上游 HLG 黑位修复消除了 HQ 高色准模式下原本可在高对比边缘出现的黑块，D3D11／Vulkan 均通过回归。原始 FP16 GPU 读回与色彩软件验证见[SDR ACM 与 FP16 输出优化](docs/modernization/SDR-ACM与FP16输出优化-20261008.md)，SDR 和 HLG 固定样本见 [FATE 回归](tools/fate/README.md)。

HQ 优先使用片源提供的 HDR 动态元数据，默认关闭 GPU 逐帧峰值分析，仍保留手动入口。原生 3FP 的 HDR 转 SDR 映射白默认 203 nit。SDR ACM 输出以线性 1.0 归一化，实际亮度由系统和显示器决定。Windows HDR 桌面播放 SDR 时，自动路线默认使用 sRGB 窗口并校正暗部。标准模式保留自身的场景分析策略。

支持 3FP 静态色彩处理的核心在 HQ 中使用 3FP 的 SDR 传递函数、原色矩阵和静态 PQ／HLG 色调映射。支持 ACM 的 SDR 桌面使用 FP16/scRGB 承载高位深、广色域和 HDR 转 SDR 的结果。广色域保留扩展范围，由 Windows 完成显示校色。普通 8 位 Rec.709 在 SDR 桌面继续码值直出。HDR 桌面使用系统 SDR 参考白，缺失时回退到 80 nit。HDR10+ 转 SDR 采用 3FP 的逐窗口曲线，Vivid 根据 PQ／HLG 基层确定源峰值。HDR 桌面的 scRGB 保留绝对亮度，HDR10+ 可用场景统计用于更新内容光级信令。固定输入与原版 3FP 交换链对照见 [FATE 回归](tools/fate/README.md#hq-的高精度-acm-与静态-hdr-直出)。

软解按进程可用逻辑处理器、帧尺寸、帧率和内存决定起步线程数。普通视频最多从 4 线程起步，高负载可预升到 8 或预算上限。持续供帧不足时再升档，重开解码器可能短暂停顿。各编码共用预算，仅 libdav1d 使用专用帧深。脚本按帧字节和前瞻时间限制软解队列。用户显式设置的线程、帧深和队列参数优先。

「视频 → 播放性能 → 过载追赶（省略部分画面）」默认关闭，保留用户已保存的选择。开启后，普通视频都参与监测。只有确认解码持续跟不上时，支持的软硬解路径才会在播放中省去部分非参考帧。切换时仅在左上角提示，省帧会减少运动细节。软解默认保持到本片结束，硬解稳定后尝试恢复。AV1 在 D3D11VA 直出和复制回传时由 mpv 检查参考帧，不能确认可省略时保留画面。VP9 等没有验证出省帧收益的路径保持完整解码。单纯渲染掉帧不会触发省帧，依赖完整输入的时域滤镜和手动跳帧设置优先。各编码和实片的输入、参考结果见 [FATE 回归](tools/fate/README.md)。

日常播放只将限长摘要写到 `portable_config/files/playback-diagnostics.log`，最多 128 KiB。专项排查时可用 `--log-file=独立文件名` 临时启用详细日志。

「工具 → 缓存维护」提供编译着色器缓存清理、同时重置 AMD Vulkan 驱动缓存，以及查看清理结果。选择后等待全部 mpv／mpvnet 实例退出，再将缓存移入根目录 `backup/shader-cache/`，下次启动重新编译；不清除 GLSL 源码、ICC 缓存、播放历史、播放进度或个人偏好。AMD 项额外处理当前用户 `%LOCALAPPDATA%/AMD/VkCache` 中的 `.parc`，属于驱动共享缓存，其他应用也可能重新编译。播放器无法打开时，运行 `installer/mpv-清理着色器缓存.cmd`；该入口与 `installer/clear-shader-cache.ps1` 随 01 Base 和 04 Config 同步分发。被占用或重解析点文件跳过并记录，备份清单含原路径及 SHA-256；不自动在每次启动清理。实现及边界见[着色器缓存维护](docs/modernization/着色器缓存维护-20261114.md)。

SVP 保留全分辨率、固定 59.94fps 目标；已达到目标的片源保留原帧，不重复运动估计、不降低原始帧率。裁黑边仍按 `C` 开启，只在实际检测旁路下载硬解表面，起播不再要求切换解码方式。状态列表可用滚轮、方向键和 PgUp/PgDn 查看；完整色彩信息进入「查看详细色彩与播放状态」。

v1.6.0 包含上述色彩、滤镜与播放体验修复。最新行为、测试数据与回退方法见
[滤镜恢复与色彩性能优化结果](docs/modernization/滤镜恢复与色彩性能优化结果-20261006.md)及[播放体验修复](docs/modernization/播放体验回归修复-20261007.md)。历史记录见[现代化实施报告](docs/modernization/实施报告.md)与[升级和回退](docs/modernization/升级和回退.md)。
旧安装请使用支持组件隔离的 VantaInstaller v0.3.14；手动覆盖需按回退说明移走旧弹幕程序目录，保留用户下载文件。

起播、主动打开新媒体和从最小化恢复时，播放器会抬到普通窗口前面；持续置顶选择仍由原菜单控制，暂停和自动切集不会反复抬窗。
- `Alt+数字` — 切换预设配置组

## 自定义

配置文件在 `portable_config/` 下：

| 文件 | 用途 |
|------|------|
| `mpv.conf` | 主配置 |
| `input.conf` | 键位绑定 + uosc 右键菜单 |
| `profiles.conf` | 条件配置组（分辨率/HDR自适应） |
| `scripts/` | Lua 脚本 |
| `script-opts/` | 脚本配置 |
| `fonts/` | 内置 HarmonyOS Sans SC 与图标字体 |
| `licenses/` | 内置第三方字体的原始授权文件 |
| `shaders/` | GLSL 着色器（Extras 包） |
| `vs/` | VapourSynth 脚本（Extras 包） |

## 项目来源

```
gaoxing64/MPV-lazy-full (v2.0.0)
    └── hooke007/MPV_lazy (原始 MPV-lazy)
    └── dyphire/mpv-config (配置参考)
    └── hooke007/mpv_PlayKit (着色器)
    └── LumeCraft-Labs/K7sfunc (VapourSynth 脚本)
    └── Yaozhil/mpv-Yaozhi (uosc界面参考)
```

## License

本项目各组件的许可证见各自源文件。原始项目按原作者 dyphire 的许可证约定执行。

## 色彩准确优化

「画面 > 色彩」可切换标准、CB1 杜比视界与 HQ 高色准，也可显式选择系统 ICC。播放器记住主模式，显示器偏好按屏幕身份和桌面模式区分。增强处理在「着色器」「视频滤镜」中选择。路线与诊断见[项目架构](docs/项目架构.md#播放与色彩的职责边界)。

菜单保留标准模式的磨砂噪点；HQ 的线性输出采用材质校正，让噪点更细腻。该调整只作用于菜单图层。`uosc.conf` 的 `menu_frosted_noise` 控制强度，`menu_frosted_match=no` 恢复原材质行为。实测及亮背景差异见[菜单磨砂验证](docs/modernization/菜单磨砂噪点匹配-20261012.md)。

播放器跟随 Windows 的 HDR 开关。HQ 使用配套 3FP 核心时，自动 HDR 直出优先协商 scRGB，协商失败时回落 SDR。`hdr_backend=pq` 可以显式选择 PQ，旧核心保留 scRGB → PQ → SDR 的兼容顺序。标准模式使用原配置的自动目标和 `hdr-contrast-recovery=0.30`，HQ 使用 0。模式切换见[模式验收](docs/modernization/标准与HQ色彩模式-20261012.md)。

HQ 的 3FP 静态曲线按 MaxCLL、母版峰值、1000 nit 的顺序选择源峰值，并应用 203 nit 的下界。杜比视界动态帧保留 RPU 重建。两条路线的 HDR→SDR 映射白默认 203 nit，可在「画面 > HDR > 输出峰值／参考白」调整。系统 SDR 白位、ACM 交接基准和真实 HDR 输出峰值各自独立。

CB1 的 SDR 参考档为 100 nit／Gamma 2.4 和 200 nit／Gamma 2.2。Windows 开启 SDR 自动色彩管理时，两档均通过线性 FP16 输出。HDR 桌面强制 SDR 时交给系统的是 sRGB。在「画面 > 色彩 > CB1 杜比视界」中调整映射。「画面 > 色彩 > 杜比视界防跳变」同时控制 CB1 和 HQ 默认杜比转 SDR 的镜头内亮度保护。影音诊断会显示当前参与保护的路线、实际映射、RPU 来源和适用的调色状态。详见[杜比转 SDR 实测](docs/modernization/杜比转SDR与无损优化-20261226.md)。

保留 HQ 主模式时，可在「色彩管理 → 杜比视界映射引擎」单独选择 CB1。CB1 默认自动分流，在支持且已开启 HDR 的桌面尝试 HDR10，其余情况使用 SDR。HDR10 保留近黑灰阶，限制 CM4 调色对黑位与高光的影响。播放 P7 FEL 时，打开「影音诊断」查看增强层是否已合成及其 D3D11VA 传输方式。详见[实测与适用范围](docs/modernization/CB1与双层播放-20261231.md)。

如果只想对照同一镜头的亮度变化，用「杜比视界防跳变」开关即可。它保留当帧的杜比重建和调色。`Alt+D` 切换的是动态／静态映射偏好。静态仅在非 CB1 的 P7／P8 上生效，P5 和 CB1 继续使用动态重建。切回兼容的片源后，播放器会沿用保存的偏好。

## 项目目录与维护

活动配置在 `portable_config/`；根目录的 Python／VS／DLL 和 `mpv/fonts.conf` 是便携运行支持。维护测试在 `tools/`，项目说明在 `docs/`，旧测试产物与回退快照进入本地 `backup/`，退役入口进入 `trash/`。完整职责、归档清单位置与回退约定见 [项目架构](docs/项目架构.md)。
