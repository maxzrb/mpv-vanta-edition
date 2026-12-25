# MPV 核心与 HQ 的 FATE 回归

使用固定样本定义和参考输出，运行真实 mpv，并将规范化结果逐字比较。大多数播放器回归不需要构建 FFmpeg，也不需要独立测试应用。AVS2、AVS3 和 `libplacebo_scene` 另以维护构建中的 FFmpeg 原生 FATE 目标做像素回归。

## 动态运行库

`pwsh -File tools/core-build/scripts/Test-Core.ps1 -ArtifactRoot .` 校验整套文件并执行运行库、合成、图形和 LuaSocket 回归。`samples/ffmpeg-runtime.json` 规定了 160×96、每秒 12 帧、时长 1 秒的 MPEG-4 测试图，`ref/ffmpeg-runtime` 按输入规格固定编码、尺寸和 12 帧结果。缺库测试将七个有效 DLL 放进工作目录和 PATH，要求播放器逐个报告缺失项，退出码为 125。

## 菜单与空间音频回归

`python -B -X utf8 tools/test-playback-menu-fate.py --root .` 使用固定输入检查菜单边界、遮挡、悬停、搜索、CB1 参数、色彩 A/B 与音频切换。输入见 `samples/playback-menu.json`，预期输出见 `ref/playback-menu`。63 个完整的 E-AC-3 包各有 1536 帧，共 96768 帧。声道与帧数通过 ffprobe 核对。ASIO 硬件、功放、IAMF 解复用和扩展格式需要实机实片验收。

## 核心源码可复现构建

```powershell
pwsh -NoProfile -File tools/core-build/scripts/Test-ReproducibleBuild.ps1 `
  -ReferenceBuild C:\VantaCoreBuild\v1.7.2-repro-1 `
  -CandidateBuild C:\VantaCoreBuild\v1.7.2-repro-2
```

- 固定样本 `samples/core-build-artifacts.json` 列出三个核心文件、三个 FFmpeg 工具和两份构建清单。
- `ref/core-build-repro` 保留旧静态核心的历史结果。动态核心参考 `ref/core-build-dynamic-repro` 须由两次独立的空目录构建共同确认。
- 构建 A 与 B 使用不同的物理根目录、独立源码／Meson／Cargo 输出和同一份恢复后的锁定 MSYS2 前缀。全部路径在编译期映射到固定 `V:\`。
- 需要新增参考时才使用 `-UpdateReference`。日常验证不得自动更新参考。
- 完整工具链恢复和构建命令见 `tools/core-build/README.md`，最终结果见 `docs/modernization/核心源码可复现构建-20261212.md`。

## CB1 镜头内亮度稳定性

CB1 的 SDR 和 HDR10 路径默认启用防跳变，可用 `--cb1-stability=no` 或菜单「画面 > 色彩 > CB1 杜比视界 > 防跳变」关闭；关闭后完全跳过采样与改写。渲染器分别记录原始曲线请求与已应用曲线。比较相邻原始请求，避免对正常逐帧渐变累积误差。未触发保护的帧直接沿用 CB1 的完整渲染计划。

- 每帧在重塑前合并采样 32×18 个亮度和色度点。只有曲线突变或保护已启动时才回读。比较亮度、色度、局部结构及亮度直方图，场景刷新标志只辅助判断。
- 对画面相似的候选帧，用亮度直方图对 16 个灰阶探针的预测 PQ 变化加权。SDR 估算动态曝光和样条映射，HDR10 评估亮度曲线、斜率修正与 CM v4.0 亮度微调。探针不参与实际像素生成。
- 只有判定为突变后才沿用限速恢复。画面静止时，持续的新目标在 0.75 秒后开始逐步跟随。切镜或跳转清除保护，暂停、重绘和截图不推进历史。采样失败时记录警告，依靠相邻原始请求变化进行保守限速。重塑、色度、饱和度和增强层仍然使用当帧数据。
- 相似画面上的刻意曝光阶跃与错误元数据可能无法区分。固定参考检验指定样本、目标与本机 GPU 路径，不能代替 HDR 面板测量或 Dolby 参考监看。

### 固定输入和参考输出

| 目标后缀 | 输入及检验范围 | 参考来源 |
|---|---|---|
| `stability-sdr`、`stability-hdr10` | `samples/cb1-stability.mkv` 的 24 帧 P8.1 灰阶，画面在第 12、20 帧切换，RPU 每 4 帧刷新 | `ref/cb1-stability-*` 比较连续帧数、输出路径、峰值／平均 PQ 码及曲线斜率修正 |
| `fidelity-sdr`、`fidelity-hdr10` | `samples/cb1-fidelity.mkv`，P8.1 CM v2.9，含 L1、L2 | 未加防跳变的原始 CB1 |
| `cm4-sdr`、`cm4-hdr10` | `samples/cb1-cm4.mkv`，P8.1 CM v4.0，HDR10 逐帧确认实际应用 L8 | 未加防跳变的原始 CB1 |
| `off-sdr`、`off-hdr10` | `samples/cb1-stability.mkv`，附加 `--cb1-stability=no` | 未加防跳变的原始 CB1 |
| `sunrise-sdr`、`sunrise-hdr10` | 本地提供《沙丘》P8.1 3840×1604、24000/1001 fps，D3D11VA，从 6309.303 秒开始的 80 帧，含下一个镜头第一帧 | 上一版强制防跳变核心 |

两个彩条样本使用无损 HEVC Main10，320×192，24 fps，由 dovi_tool 2.3.4 注入合成 RPU。帧 0–7 为稳定段，8–15 为明显切镜后的稳定段，16–47 为连续亮度与元数据渐变，48–63 为保持亮度平面但切换色度的镜头。CM v4.0 另改变色度和饱和度。正常输入要求不启动限速，逐帧核对原始 CB1 的结果。

像素参考固定 SDR 100 nit Gamma 2.4 和 HDR10 1000 nit PQ，关闭抖动。用 mpv IPC 逐帧确认时间戳与实际映射，再由随附 FFmpeg 将 16 位窗口 PNG 整理为 RGB48LE，对每帧全部 RGB 字节做 SHA-256。原始核心 SHA-256 为 `33db017c7237a3e71d59dbda4c2a03dd1e7573aec9129469f723cadd07960e3d`，上一版为 `cc2f62798dcac845dcb09afeb5507466116d64626c97b8a29c61febd6d1f3547`。跨 GPU 或驱动发生差异时先用同设备基准复核，禁止以候选输出自动更新参考。电影及切片不进入仓库。

### 运行

在独立 Windows 桌面的 MSYS2 UCRT64 环境、FFmpeg 构建目录运行。指定 Windows Python 和相邻的 mpv.exe／mpv.com。六个固定目标不依赖外部片源，设置 `CB1_SUNRISE` 后才注册日出目标。

```bash
CB1_ROOT="/c/Program portable/mpv2"
cp "$CB1_ROOT/tools/fate/cb1-stability.mak" ./cb1-stability.mak
cb1_args=(MAKEFILES=cb1-stability.mak CB1_ROOT="$CB1_ROOT" CB1_MPV="$CB1_ROOT/mpv.com" \
          CB1_EXE="$CB1_ROOT/mpv.exe" CB1_PYTHON="$CB1_PYTHON")
make "${cb1_args[@]}" fate-cb1-{stability,fidelity,cm4}-{sdr,hdr10}
# 可选，CB1_SUNRISE 为本地原片的 Windows 绝对路径。
make "${cb1_args[@]}" CB1_SUNRISE="$CB1_SUNRISE" fate-cb1-sunrise-{sdr,hdr10}
```

## AVS2、AVS3 与 libplacebo_scene

AVS 解码和 Vulkan 场景合成使用 FFmpeg 原生 FATE。先在维护构建目录中放置固定样本并核对下载摘要：

```powershell
python -X utf8 tools/test-avs-scene-fate.py --samples-dir <构建目录>\fate\samples
```

下载完成后，用候选播放器验证裸流探测和实际解码器：

```powershell
python -X utf8 tools/test-avs-scene-fate.py --mpv <候选核心>\mpv.com --samples-dir <构建目录>\fate\samples
```

再把 `tools/fate/avs-scene.mak` 作为 `MAKEFILES` 附加目标运行。`TARGET_SAMPLES` 和 `AVS_SCENE_REF` 使用当前 FFmpeg 构建中的绝对路径：

```bash
MAKEFILES=<仓库>/tools/fate/avs-scene.mak \
make -C <FFmpeg 构建目录> \
  SAMPLES=<构建目录>/fate/samples \
  TARGET_SAMPLES=<构建目录>/fate/samples \
  AVS_SCENE_REF=<仓库>/tools/fate/ref \
  THREADS=2 KEEP_FILES=1 \
  fate-avs2-bqsquare fate-avs3-party fate-avs3-market fate-libplacebo-scene
```

- `samples/avs-scene.json` 固定 AVS2 BQSquare 8-bit、AVS3 PartyScene 8-bit 和 AVS3 MarketPlace 10-bit 码流来源及 SHA-256。三种码流均来自对应的上游样本仓库。
- `ref/avs2-bqsquare` 为 `cf9babd3440b696c998179071a608b85`。`ref/avs3-party` 和 `ref/avs3-market` 分别为上游给出的 `d22455bea7f05a74e2f7e98a80ef09b6` 与 `ea46707dd7200b23c51878c03e48ff0f`。
- `samples/avs-scene-layout.json` 固定两层 64×48 RGBA 场景。`ref/libplacebo-scene` 固定六帧 framemd5，覆盖背景、图层出现、保持和消失。
- `tools/test-avs-scene-fate.py --mpv <候选核心>` 另用真实 mpv 自动探测裸 `.avs2`／`.avs3` 文件，确认实际解码器、尺寸和像素格式，并通过 `--vf=lavfi=help` 确认根核心注册了 `libplacebo_scene`。

## 场景首帧、ANGLE 缺库与 LuaSocket

```powershell
python -X utf8 tools/test-core-runtime-fate.py --mpv <候选目录>\mpv.exe
```

- `samples/core-runtime.json` 定义短视频输入。mpv 通过 `lavfi-complex` 合成两条 FFV1 轨，在固定场景中关闭抖动，输出六帧 RGBA 原始视频。时间戳、尺寸和各帧校验和与 `ref/libplacebo-scene` 逐字比较。原生 FFmpeg 仅需跑 `fate-libplacebo-scene`。
- 在缺 `LIBEGL.DLL` 的独立目录显式选择 ANGLE，要求常规错误退出。在同一目录自动选 OpenGL，要求记录 ANGLE 加载失败、继续选中 WGL 并播出视频。
- `samples/core-runtime-socket.lua` 固定 16,384 次本地 UDP 收发、MIME 编解码和垃圾回收。检查真实 mpv 完成样本并正常退出。三项的规范化结果逐字比较 `ref/core-runtime`，各用例日志及实际结果保存在 `tmp/modernization/targeted-core-fixes/fate-*/`。
- Windows 图形回归从独立桌面启动。候选目录需包含 01 Base 已有的核心运行库和 LuaSocket／MIME 模块。链接要求见 [Windows 核心运行时补丁](../patches/mpv/core-runtime.md)。

## 色深、色彩元数据与呈现精度矩阵

```powershell
python -X utf8 tools/test-color-depth-matrix-fate.py --mpv <核心路径>
```

- 固定输入为 `samples/color-depth-matrix.json`，参考输出为 `ref/color-depth-matrix`。参考共 83 行、11,817 字节，SHA-256 为 `369E5F3C74ED046AFC439A9582F555C9691CF4C6C3A7141982A2DC207E3908C7`。
- 输入矩阵覆盖 YUV420／422／444 的 8／9／10／12／14／16-bit，常用深度的 full／limited，Rec.709、BT.2020、Display P3、DCI-P3、PQ 和 HLG。另覆盖 P010／P012／P016、P210／P212／P216、P410／P412／P416，以及 GBRP 8／9／10／12／14／16-bit。
- 每个源先用 FFV1 无损编码，再由 FFmpeg 按原像素格式回读并与固定帧逐字节比较；真实 mpv 同时核对 `pixelformat`、`component-depth`、`colorlevels`、矩阵、原色和传递函数。Pxxx 解码后会规范为同精度 planar YUV，GBRP8 会规范为 `bgr0`，更高精度 GBRP 保持 planar RGB，均以实际解码元数据固定。
- D3D11 读取 `rgba16hf` 交换链，覆盖 4:4:4 的 8／9／10／12／14／16-bit 及常用 full／limited。同一诊断进程随后切换到 `bgra8` 和 `rgb10_a2`，核对 8-bit 与 10-bit SDR 输出的量化码值。
- Vulkan 在 `target-colorspace-hint=yes` 下先读取同一 4:4:4 深度矩阵的 FP16/scRGB，再切回 `rgb10a2` 核对 8／10／12／16-bit 的 10-bit SDR 输出。D3D11、Vulkan 的 HDR 路径继续由 HQ SDR、HQ/3FP 输出和 HLG FATE 覆盖。
- 8-bit 源的线性容差为 `0.008 + 0.002×数值`，更高位深为 `0.003 + 0.002×数值`。8-bit 交换链允许 1 个码阶，10-bit 的 8-bit full 样本允许 4 个码阶，其余 10-bit 样本允许 2 个码阶。
- 当前核心与回滚核心使用同一参考时输出逐字节一致。GPU 测试应在独立 Windows 桌面运行，不切换当前前台桌面。Frida 工具偶发在创建新 D3D11 上下文时停滞；本回归将 FP16、BGRA8 和 RGB10A2 集中到同一 D3D11 诊断进程，避免把诊断注入竞争误判为核心颜色回退。

## 浮点输入与 Main10 硬解交接

在独立 Windows 桌面用 `python -X utf8 tools/test-color-input-paths-fate.py --mpv <核心路径>` 运行。输入色块由 `samples/color-input-paths.json` 固定，规范化结果对照 `ref/color-input-paths`。空闲时先确认尚无视频输出，再挂载交换链读回并打开样本。此顺序也用于下方的位深矩阵、静态 HDR 和 HQ 输出检查，避免诊断工具在播放器启动时与系统库加载相互干扰。

- FFV1 v4 以实验编码选项承载 `gbrpf32le`。测试核对首帧回读字节、mpv 的 32-bit 解码属性，以及 D3D11 和 Vulkan FP16/scRGB 交换链上的三档近黑顺序和 sRGB 转换误差。
- HEVC Main10 用同一条码流分别软解和硬解。D3D11 走 `d3d11va` 原生 P010 表面，Vulkan 走 `d3d11va-copy` 后上传 P010。检查实际后端、色彩属性、交换链和 16 个色块中心的最大线性 RGB 差值。需要支持 HEVC Main10 的 D3D11VA 设备及与位深矩阵相同的 GPU 读回环境。

## HQ SDR

- 输入：`samples/hq-sdr.json`。生成无损 FFV1 灰阶、全范围及有限范围 Rec.709、显式 sRGB 与 PQ 样本。PQ 中固定 40 nits 灰块不变，周围从 20 变为 1000 nits。
- 参考：`ref/hq-sdr`。
- 实际结果与样本：`tmp/modernization/hq-sdr-fate/`。
- 使用现有 GPU 读回工具，只附加到测试创建的 mpv 进程，不改变系统 HDR、桌面校色或用户播放偏好。

在项目根目录运行：

```powershell
python -X utf8 tools/test-hq-sdr-fate.py
```

需要仓库随附的 mpv／FFmpeg、支持 D3D11 和 Vulkan 的设备，以及维护环境中的 Python `frida`。隔离安装依赖时，可通过 `PYTHONPATH` 指向其目录；无需向播放器运行环境安装 Python 包。

检查覆盖 FP16 交换链读回标尺、独立 sRGB EOTF 灰阶参考、PQ 灰块的亮度稳定性、系统白位回退、切换显示身份、手动覆盖与切回标准模式。普通 Rec.709 检查范围归一化后的 RGB 码值、暂停状态与窗口连续性，包含 PQ 换回 Rec.709。显式 sRGB 即使同为 Rec.709 原色，也检查其继续走 scRGB 转换。FP16 灰阶的线性绝对容差为 0.002，标尺容差为 0.0001，Rec.709 的容差为 1.5 个 8 位码阶。读回发生在 GPU 交换链呈现前。

## HQ HLG 黑边

```powershell
python -X utf8 tools/test-hq-hlg-black-edge-fate.py
```

- 固定输入为 `samples/hq-hlg-black-edge.json` 中的 10-bit HLG 低于黑位、纯黑及近黑灰阶条带。测试生成有限范围原始 YUV，使用 Catmull–Rom 线性缩小，并固定 80 nit 参考白和 FP16/scRGB 输出。
- 参考输出为 `ref/hq-hlg-black-edge`。D3D11／Vulkan 均逐像素检查 RGB 有限值，并在条带中心检查黑位（绝对容差 0.000001）与近黑灰阶顺序。
- 实际结果和生成样本位于 `tmp/modernization/hq-hlg-black-edge-fate/`。可用 `--mpv <路径>` 验证指定核心。读回依赖与 HQ SDR 回归相同，无需私有原片。

## HQ 与 3FP 的静态 HDR 转 SDR

另测 `pq-420-downscale`。将 MaxCLL 400 的固定色块以最近邻扩展为 1024×1024 的 HEVC Main 10 4:2:0 输入，用线性 Catmull-Rom 缩至 256×256。均匀色块中心复用 `pq-cll-400` 的 3FP 参考输出。本项只检查缩放后的色块亮度和颜色，不比较边缘滤波。

```powershell
python -X utf8 tools/test-hq-3fp-static-hdr-fate.py --mpv <候选核心路径>
```

- 固定样本为 `samples/hq-3fp-static-hdr.json` 的 10 位 BT.2020 灰阶与彩色色块。HEVC 样本覆盖 PQ 的 MaxCLL 97、400、缺失，以及 HLG。生成后回读整数平面，与原始样本逐字节比较。
- `ref/hq-3fp-static-hdr` 的 `pq-cll-*`、`hlg` 和 `system-white-120` 来自 FFF.Player 2026.11.25 内嵌的原版 `FFF.Native.dll`，通过原生 D3D11 呈现及 `FFF3FP_ReadVideoPixel` 在手动映射目标 80／120 nit 下取得。`mapping-203-*` 由固定上游 3FP 数学公式独立计算。用同一公式分别重算 80 和 120 nit 时，各自与原版 DLL 同档参考相差不超过 1 个 10 位码。
- 两个后端均通过生产 Lua 路由，在经典 SDR 目标下验证默认映射目标 203 nit，并覆盖系统 SDR 白位报告 80、120 及查询缺失回退 80。手动覆盖 80／120 nit 继续逐项对照原版 DLL。比较 RGB10A2 交换链的色块中心，允许每通道最多 2 个 10 位码阶。使用 `tmp/modernization/hq-3fp-static-hdr-fate/actual.json` 查看逐样本最大误差。

## HQ 的高精度 ACM 与静态 HDR 直出

```powershell
python -X utf8 tools/test-hq-3fp-output-fate.py
```

- 固定输入 `samples/hq-3fp-output.json`，固定参考 `ref/hq-3fp-output`。经典 SDR 覆盖 10／12 位 Rec.709、BT.2020、Display P3、DCI-P3。静态广色域参考来自原版 3FP，HDR→SDR 自动映射使用独立计算的 203 nit 参考，动态元数据沿用原版手动 80 nit 固定参考。
- ACM 路径实测 FP16/scRGB。广色域色块与原版 3FP 的强制浮点输出比较，验证负值及超过 1.0 的分量。高位深 Rec.709 和映射至 SDR 的 HDR 由固定 SDR 码值经 sRGB 解码获得参考。默认映射目标为 203 nit，另测手动 80／120 nit；系统白位回报 120 nit 时，SDR ACM 仍按显示最大白归一化，映射目标与输出基准保持分离。
- HDR 直出的软件验证采用模拟 HDR 桌面状态及原版 3FP 的强制 scRGB 接口。PQ／HLG 按片源自动进入 HDR。10 位 Rec.709 和 Display P3 在 HDR 桌面先检查自动 SDR 窗口，再用 `color-select hdr` 检查 FP16，最后恢复自动并重新检查 SDR。显式切换不启用反向色调映射。自动窗口的 10 位参考使用改动前的 `4238841e32c8` 核心和原配置在相同测试参数下三轮一致的读回，另核对传递函数、原色、暗部校正、提示与回切状态。四类片源的实际浮点值仍与原版 3FP 参考比较，D3D11 额外检查传给 DXGI 的静态 HDR10 数据和 SDR 的空数据块。实际 HDR 显示器和光学表现需在对应设备上验收。
- 12 位有限范围输入在灰阶带内使用相邻的 Y 码 800、801、802、803。两个后端逐通道核对四级灰阶在 FP16 读回中各自可分。D3D11 同时核对成功协商的 DXGI 色彩空间。
- HEVC 使用真实 SEI 覆盖单、双、三窗口 HDR10+、无效膝点、空元数据和 Vivid PQ／HLG。`ref/hq-3fp-dynamic` 来自固定版本原版 3FP 在手动 80 nit 映射下的色块读回和 HDR 信令诊断，回归显式恢复该手动偏好。各样本的 HDR 直出 RGB 已与对应基层的 FP16 参考逐项核对。另在同一个 D3D11 实例依次播放 1000、1010、1040 nit 的场景，核对 2% 阈值和母版亮度。结果位于 `tmp/modernization/hq-3fp-output-fate/actual.json`。
- HQ 输出矩阵会快速连续创建多个 D3D11 诊断进程，旧核心和修复版都出现过一次上下文初始化停滞。该回归只对 `wait_video()` 的“视频尚未开始播放”最多重试三次；像素、HDR 元数据、场景信令和参考比较仍只执行一次，不会用重试掩盖颜色错误。

### HDR10+ 场景保持期限

`python -X utf8 tools/test-hq-3fp-hold-fate.py` 使用 `mkvmerge` 重建 HEVC 显示时间戳，`ffprobe` 确认 B 帧及全部 144 帧的顺序。`samples/hq-3fp-hold.json` 决定哪些 GOP 的首帧带 SEI。逐帧读取 D3D11 已成功提交的 MaxCLL，对照 `ref/hq-3fp-hold`。

普通 HEVC 解码可在后续帧重复同一份 side data。第一组验证这一实际行为。第二组用 lavfi `sidedata` 根据原始 PTS 清除指定帧的动态元数据，验证普通流在缺失帧恢复静态光级。第三组使用可选 `--declared-mpv`。其诊断构建在 `vd_lavc.c` 读取 `lav_codecpar->coded_side_data` 前，通过 `av_packet_side_data_new` 为测试流补入 `AV_PKT_DATA_DYNAMIC_HDR10_PLUS` 声明；解码、滤镜、队列和输出均使用同一份生产实现。带声明时，第 60 个连续缺失帧沿用旧光级，第 61 帧恢复静态值。新 SEI 立即更新，跨场景 seek 清除旧值。此组参考取自 3FP `HdrProcessor.cpp` 的保持规则。

## 静态 HDR 母版峰值与内容峰值

```powershell
python -X utf8 tools/test-hdr-static-metadata-fate.py
```

- 固定输入：`samples/hdr-static-metadata.json`，16 个不超过 97 nits 的 PQ 中性灰块，母版峰值 1000 nits、MaxCLL 97 nits。
- 参考输出：`ref/hdr-static-metadata`；D3D11/Vulkan 六项逐字比较。实际像素另与 `color-map-reference.py` 的独立 float64 样条结果按预定 0.002 线性容差比较。
- 对照保持 80 nits FP16/scRGB 输出、关闭峰值检测、对比恢复为零；只改变交给映射器的源峰值边界，区分母版能力与内容范围。固定媒体文件的 SHA 在两种映射之间保持不变。
- 结果写入 `tmp/modernization/hdr-static-metadata-fate/`。本测试验证峰值选择影响及数学实现，不修改日常配置，不证明所有片源的 MaxCLL 都可信，也不替代面板测量。
- 依赖与上面的 HQ SDR 回归相同；可用 `PYTHONPATH` 指向本地隔离 Frida 目录。

## HQ MaxCLL 自动选择

```powershell
python -X utf8 tools/test-hdr-content-peak-fate.py
```

- 输入：`samples/hdr-content-peak.json` 和 `test-hdr-content-peak-lifecycle.lua` 中的固定事件。使用带真实母版/MaxCLL SEI 的无损 HEVC；解码整数平面与固定原始输入逐字节比较。
- 参考：`ref/hdr-content-peak-policy` 六项生命周期和 `ref/hdr-content-peak` 配置读取及双后端九项；实际像素与独立 float64 样条参考按预定 0.002 容差比较。
- 覆盖同文件 MaxCLL 更新及免重复改链、换片 97→400→缺失回退、原母版参数保留、标准/HQ 往返、其他滤镜保留、手动接管、显式恢复、更新失败撤销旧边界，以及动态 HDR/HLG/SDR/HDR 输出不覆盖。
- 实际结果：`tmp/modernization/hdr-content-peak-fate/`。只启动隔离配置的测试进程，不写个人偏好或系统显示设置。

## 通用过载追赶

以下五个入口默认同时执行 D3D11 与 Vulkan。单独定位后端问题时，可传 `--backend d3d11` 或 `--backend vulkan`。可用范围包括 `test-overload-fate.py` 的固定输入、`test-color-input-paths-fate.py`、`test-color-depth-matrix-fate.py`、`test-hq-3fp-static-hdr-fate.py` 和 `test-hq-3fp-output-fate.py`。指定后端保留相关的独立软解或元数据检查，按原参考和原容差比较，结果文件另加后端名。单后端结果只代表所选路径。

```powershell
python -X utf8 tools/test-overload-policy-fate.py
python -X utf8 tools/test-overload-fate.py
```

- 固定输入：`samples/overload.json`，包含编码样本参数及播放快照时间序列。
- 参考输出：`ref/overload-policy`、`ref/overload`；真实结果与规范化参考逐字比较。
- 策略用例包含无解码计数、计数回退、倍速变化、纯输出掉帧、暂停／跳转／缓存、音画差正在收敛和持续供帧不足。只有同一稳定窗口能证明解码不足才尝试省帧，供帧仍不足或落后正在收敛时不做补救定位。
- 两个输出后端均测试 AV1、H.264、HEVC、MPEG-2 和 VP9。真实 mpv 检查暂停画面原位切换、解码器打开次数、视频及字幕轨、时间戳、换片／重启、用户指定选项、无音轨、HQ／标准切换和左上角提示的独立清除。VP9 保持全帧，仅同步监测。用 [固定传感输入](samples/overload-playback.lua) 驱动过载窗口，解码、线程升档、用户定位和恢复仍由 mpv 执行。
- 同一组编码还要按 `thread_update` 单独验证持续播放中的 4 → 8 线程升档。开启 `strict=normal`，等待首帧真正呈现和起播定位结束后模拟供帧不足。含起播共打开解码器两次，升档后播放位置继续推进。音视频及两条字幕的选择、硬解偏好、倍速和解码器选项均应保持，只有 libdav1d 需要同时调整帧深。
- D3D11VA 在 D3D11 上直接输出，在 Vulkan 上使用复制回传。以完整解码与非参考帧模式分别读取时间戳，检查自动恢复和仅同步监测。带 `-vanta-av1-nonref` 标记或实际加载的 avcodec 与[固定 SHA-256](samples/overload.json) 一致时，AV1 硬解的三个应省略时间戳来自样本帧头，使用 [专用参考](ref/overload-av1-nonref)。其他版本遵守 [通用参考](ref/overload)。
- 软解以 8 段各 192 帧的固定样片交叉核验。由 FFmpeg 独立运行完整解码与 `-skip_frame noref`，每个保留时间戳的 Y、U、V 校验都须与完整解码一致。再将 mpv 原位往返后的实际输出逐帧与前两组对照，允许切换命令到达前排队的少量帧自然输出。MPEG-1／2 和 MPEG-4 Part 2 固定两张 B 帧，保留每三帧的锚点和尾帧。VP8 使用双时间层，`trace_headers` 显示每组从 0 计数的第 7 帧还会刷新黄金参考槽。VP9 保留全部输入。
- 一帧输出队列用例在暂停时依次检查 H.264 软解、硬解、软解、VP9 和 H.264。每个阶段连续读取实际解码方式与原位切换能力，确保缓存随解码器和片源切换。提示用例保留第一张截图，在两张连续重绘一致后比较 16 位 RGBA 全部分量，左上角之外不得改变，定时清除后全图必须恢复，关闭 OSD 后不应留下提示。
- 长片回归另用 `python -B -X utf8 tools/test-overload-fate.py --external op $OpVideo --external kaguya $KaguyaVideo --external wild $LgVideo`。原片由本机提供，按[文件摘要](samples/d3d11-av1-external.json)与[解码参数](samples/overload.json)核验，可加 `--hwdec no`、`--hwdec d3d11va` 或 `--hwdec d3d11va-copy` 单独检查一条适用路径。
- [整段 AV1 参考](ref/overload-av1-external)来自 FFmpeg `trace_headers` 的可见画面。只排除不刷新参考槽的普通可见帧，保留 `show_existing_frame`。按源时间基依次将整数 PTS 写成十进制文本，每项含末尾 LF，分别对完整与保留的时间戳序列计算 SHA-256。原位切换允许前 24 张内已进队列的画面照常交付，不能漏掉任何应保留帧。软解和回传硬解逐时间戳比较平面校验值，直接硬解仅核对时间戳。三次运行都禁用 VO 丢帧，此项不计入正常速度性能。
- 自然过载的性能对照单独使用 `tools/benchmark-overload-catchup.py`。`--full-config --native-budget` 保留日常配置和线程预算；30 秒后的 0.25 倍速段验证默认保持，传入 `--auto-recover` 则验证可选恢复，不计入正常速度性能统计。

## 胶囊视频格式与统计页解码器

```powershell
python -X utf8 tools/test-video-codecs-fate.py
```

- `samples/video-codecs.lua` 回放轨道属性，覆盖 AV2、VVC、AV1、AVS2/3、AVC 和带误导标题的 MPEG-4。AV2 标签测试不要求核心具备 AV2 解码器。
- 随包 FFmpeg 以固定测试图生成 MPEG-4 和 AV1 短片，真实 mpv 软解后将统计页输出到终端。结果与 `ref/video-codecs` 比较，实际输出写入 `tmp/modernization/video-codecs-fate/actual.txt`。

## 统计面板固定字号

```powershell
python -X utf8 tools/test-stats-layout-fate.py
```

- 固定输入：`samples/stats-layout.json`；参考输出：`ref/stats-layout`。
- 真实 mpv 在固定 1280×720 窗口打开统计面板，先记录 GPU 占位行存在时的画布高度，再等待原生 CPU／GPU 样本到达并确认高度不变。
- 参考输出同时约束采样前后画布高度 `332.444444`；这来自 `stats-font_size=30` 的固定样本。实际结果与截图写入 `tmp/modernization/stats-layout-fate/`。
- 另有 `test-stats-lifecycle.py` 覆盖关闭取消采样、一次性显示清理以及切片后停止，不修改用户播放偏好。

## 当前核心的倍速掉帧与内存预算

```powershell
python -X utf8 tools/test-3fp-live-fate.py
```

- `samples/3fp-live.json` 固定样本参数，`ref/3fp-live` 固定结果。用随包 FFmpeg 生成 120 fps H.264、4K 10-bit 和四种编码的 4K60 固定短片，用当前 mpv.exe 实际播放。
- 4K60 运动片每种编码取 12 帧。先用 FFmpeg 单线程解码得到每个时间戳的 Y、U、V 校验值，再与 mpv 按可用处理器数量及配置上限并行解码的结果逐一比较。要求完整序列相同、仅打开一次，显式线程数和显式自动设置均保留。用 `--startup-only` 可单独运行。
- D3D11 以 60 Hz 测 1× 与 2×，要求两次均真实出现 VO 掉帧，解码器不掉帧并维持完整解码。该组直接读取实际计数。
- `burst` 取 120 帧/秒带静音轨的运动片前 5 秒，使用 mpv 自带的空音视频设备与 `--dump-stats`。30 Hz 输出配合 6 倍速音频时钟模拟严重迟到，稳定后两次绘制之间的连续丢帧数不超过 6。两组实际输出均为 5 Hz，分别报告 5 Hz 和 60 Hz，绘制时间跨度与 5 秒的偏差不得超过两个实际刷新周期。另有一组自报 60 Hz、实际 15 Hz，配合 6 倍速空音频设备检验追赶。绘制跨度的上限按音频时钟加软件缓冲、设备缓冲及首尾两个刷新周期计算。
- 1080p、24 帧/秒的 FFV1 浮点 RGB 用例，每像素 3 × 32 位。单帧 24,883,200 字节，6 帧前瞻超过 128 MiB，开局按 256 MiB 档和每帧大小限制到 5 帧。核对 `video-params/average-bpp`、实际帧数与字节预算。
- 准入池组固定诊断窗口，读取真实 mpv 设置的字节上限、帧数上限与解码队列的生效帧上限。128 MiB 已容纳 5 帧时保持原档。100 MiB 在持续压力下由 4 帧增至 5 帧，通过连续健康窗口及片内定位后仍保留 5 帧，换片重新按 100 MiB 准入 4 帧。
- 参考帧追赶使用同一 4K 10 位 4:2:0 样片，每帧 24,883,200 字节。30 帧/秒按 150 毫秒向上取整再加 2 帧，前瞻为 7 帧，常规上限为 5 帧。256 MiB 允许 5 → 7 → 5，128 MiB 只容纳 5 帧，外部接管跳帧时恢复常规档，用户指定 2 帧和 96 MiB 时保持原设置。先检查切换时保持暂停，再继续播放让解码线程处理下一包，核对底层帧数上限和仅打开一次解码器。可传入 `--pool-only` 仅跑准入池组。结果和诊断序列位于 `tmp/modernization/3fp-live-fate/`。

## 着色器缓存维护

```powershell
python -X utf8 tools/test-shader-cache-fate.py
```

固定文件输入为 `samples/shader-cache.json`，11 行参考输出为 `ref/shader-cache`；实际结果保存于 `tmp/modernization/shader-cache-fate/`。使用 Windows 自带 PowerShell 5.1、真实文件锁／目录联接和两版 mpv IPC，验证普通与 AMD 模式的范围、原文件 SHA、历史／设置／ICC／GLSL 保留、越界拒绝、占用跳过、无写入预览、多实例等待、退出时新增缓存、重复请求、中文与引号路径、缺少可选模块时的旧核心兼容。D3D11／Vulkan 实际生成缓存、清理后再启动生成；执行 04 的真实复制片段核验两个 installer 文件，检查 01 收录及私包合并关系，不创建发布归档。

所有 AMD 测试均将子进程 `LOCALAPPDATA` 指向夹具，不清空真实驱动缓存；菜单测试只清理隔离配置目录。测试不伪造着色器黑帧，也不将所有 Vulkan 黑屏归因于缓存。

## OSD 字体共享

```powershell
python -X utf8 tools/test-osd-shared-fonts-fate.py
```

- 固定输入为 `samples/osd-shared-fonts.json`。真实 mpv 通过 IPC 播放纯色源、加载打包字体和中文字幕，再创建不同分辨率、绘制顺序的中文和图标图层。运行中切换字体目录，覆盖关闭首个图层、重建图层、切回原目录、移除图层和字幕保留。
- `ref/osd-shared-fonts` 固定 10 张软件合成截图的 RGB24 SHA-256，以及两个目录的实际字体文件加载计数。像素参考取自改动前的 Windows 核心，字体使用随包文件，关闭系统回退并采用软件截图以隔离 GPU 和显示器差异。现有 FFmpeg 将截图解码为 RGB24。
- 可用 `--mpv` 指定候选核心。结果保存于 `tmp/modernization/osd-shared-fonts-fate/`。源码补丁 `tools/patches/mpv/osd-shared-fonts.patch` 以 mpv `1eab28e7b5` 为基线。性能单独用实播测量，FATE 不依赖操作系统内存采样。

## 01 Base 独立启动与默认 WebUI

```powershell
python -X utf8 tools/test-base-webui-fate.py
```

- 固定输入为 `samples/base-webui.json` 和 01 Base 暂存夹具，参考输出为 `ref/base-webui`。夹具执行实际构建器的文件暂存步骤，输出到含空格和中文的新目录。
- 从包外启动当前核心，子进程只继承 Windows 系统 PATH，使用独立应用数据目录，清除 Lua／mpv 搜索路径覆写。检查 `mpv.com --version` 和真实进程加载的包内 DLL，用随包 FFmpeg 生成 H.264／AAC 样本并用默认 D3D11 路径播放。
- 要求默认 8060 端口空闲。HTTP 回归逐字节比较首页、JS、CSS，读取播放状态并通过 WebUI 验证播放进度及暂停。规范化结果与日志保存在 `tmp/modernization/base-webui-fate/`。

## 首次启动的 files 目录

```powershell
python -X utf8 tools/test-first-run-files-fate.py
```

- 固定输入为 `samples/first-run-files.json`，参考输出为 `ref/first-run-files`。用多个 LuaJIT 进程同时创建同一个嵌套目录，核对可重复创建、已有内容保留，以及同名普通文件阻止创建的情况。
- 复用真实 01 Base 暂存流程，从没有 `portable_config/files` 的目录启动当前核心并播放固定样本。检查历史自动写入、书签保存和路径复制写入。路径复制通过正常绑定触发，剪贴板输出送到夹具文件。
- 重新启动同一暂存目录，验证三个脚本仍可写入并保留首次记录。首次启动和重启日志均检查目录已存在错误。规范化输出保存在 `tmp/modernization/first-run-files-fate/actual.txt`。

## VantaInstaller 一键升级

```powershell
python -X utf8 tools/test-vanta-upgrade-fate.py
```

- 固定输入为 `samples/vanta-upgrade.json`，包含 v1.6.10 的公开资产摘要、02 和 03 的来源 Release，以及安装目录和下载缓存样本。
- 参考输出为 `ref/vanta-upgrade`，逐项比较来源查询、待下载分卷、字节数和可安装的包编号。
- 使用现有 .NET 回归入口运行实际升级规划器和包扫描器。用例离线执行，涵盖归档改名、修改单个分卷、未安装扩展、缺失运行时、来源不可用、解压中断和缓存残留。

归档摘要不同但内容可能只差版本说明时，安装器只读取远端 7z 头尾并核对本机文件 CRC。该路径用独立固定样本验证：

```powershell
python -X utf8 tools/test-vanta-upgrade-probe-fate.py
```

- 固定输入为 `samples/vanta-upgrade-probe.json`，现场生成单卷和分卷 7z，并通过本机 Range HTTP 服务模拟 Release 资产。
- 参考输出为 `ref/vanta-upgrade-probe`，覆盖内容一致、0 字节文件、仅版本横幅不同、真实内容变化、缺文件、本机额外文件、分卷和小归档回退。
- 内容探测的 Range 请求固定 ModelScope 优先、GitHub 兜底，避免国内网络等待官方资产头尾超时。

## VantaInstaller Release 元数据

```powershell
python -X utf8 tools/test-vanta-release-metadata-fate.py
```

- 固定输入为 `samples/vanta-release-metadata.json`，参考输出为 `ref/vanta-release-metadata`。
- 校验 ModelScope 数据集根目录的版本排序，以及单版本清单必须同时包含 01 Base、02 Extras 和 04 Config 才视为完整。
- 安装器的版本检查与按版本摘要读取均固定 ModelScope 优先、GitHub API 兜底；本用例只验证离线解析，不访问网络。

## VantaInstaller 界面布局

```powershell
python -X utf8 tools/test-vanta-ui-layout-fate.py
```

- 固定输入为 `samples/vanta-ui-layout.json`，参考输出为 `ref/vanta-ui-layout`。
- 实际套用 App.xaml 的全局 `ProgressBar` 样式，核对 0／50／100% 时的不透明轨道、品牌紫填充和 `PART_Indicator` 宽度。
- 同时核对安装页百分比文字颜色与左下版本号左边距，防止浅色主题下再次出现白字混入背景或版本号偏左。

## 3FP 软解线程梯子

```powershell
python -X utf8 tools/test-thread-ladder-fate.py
```

- [固定输入](samples/thread-ladder.lua) 与[参考输出](ref/thread-ladder)覆盖逻辑处理器预算、进程硬亲和性、默认 CPU 集、多个处理器组、外部分配、小核数、固定预留、手动边界、起步压力和内存不足。Windows 读取走 [decode-processors.lua](../../portable_config/script-modules/decode-processors.lua)，不写亲和性或优先级。
- [decode-thread-policy.lua](../../portable_config/script-modules/decode-thread-policy.lua) 只做计算。首档综合有效数据量、帧率、倍速和可用内存，未知格式按像素吞吐保守起步。MPEG-2 在 4K60 保留普通首档，覆盖已知和未知格式、2 个逻辑处理器与 3 倍速重负载。其余编码的中档预升与所有编码的运行中升档保持不变。普通负载自动预留四分之一逻辑处理器，最多预留 4 个。重负载在内存允许时可用足预算，仍受 `max_threads` 和实际处理器数量约束。显式 `thread_ladder_reserve` 非负时固定预留。
- 供帧缺口决定是否从 4／8／16／24／32 中选更高档位，允许跨档或落在预算上限。暂停、跳转、计数回退后重新采样。解码供帧充足时，呈现掉帧不会触发线程升档。专用帧深按 16 位 4:4:4 最坏帧字节和内存预算折算，核心只给实际打开的 libdav1d 设置该选项。
- 用 `python -X utf8 tools/test-3fp-live-fate.py --startup-only` 验证 H.264、HEVC、VP9、MPEG-2 的实际初始线程与专用帧深，覆盖显式线程和显式自动两种选择。用 `tools/test-decode-performance.py` 验证实际 AV1 播放、换片及手工接管。

## 3FP 软件准入池

```powershell
python -X utf8 tools/test-decode-pool-fate.py
```

- 固定输入为 `samples/decode-pool.lua`，参考输出为 `ref/decode-pool`。
- `size` 计算有效平面字节数。参考按分量的存储宽度、平面数和子采样尺寸推导，奇数宽高的色度平面分别向上取整。12 个已知格式也可用 FFmpeg 的 `av_image_get_buffer_size(format, w, h, 1)` 复核。格式名和存储位数均缺失时保留未知结果。
- 验证 `128/256/384/512/768/2048 MiB` 档、单路 640 MiB 上限、`ceil(fps×150ms)+2` look-ahead 及单路 `8/5/3/2` 帧上限。开局仍按帧字节选档，并按常规内存预算截断。
- `reference` 为软解追赶时的临时上限。按当前字节预算除以每帧字节向下取整，最多取前瞻帧数，底层队列至少接收一帧。实测用例的 4K 4:4:4 12 位、48000/1001 帧/秒单帧为 49,766,400 字节，512 MiB 下常规 3 帧，追赶 10 帧。复查退出后常规档和字节数不变。
- 动态用例覆盖无新增帧的档位跳过、最多第 2 档的预爬升上限、解码及呈现瓶颈。还验证连续严重压力下有界增一帧、系统预算不足、手动禁用增长、健康窗口与中断后保留预算，以及 2 秒 settle。每步同时对照档位、有效帧数与实际设置的字节上限。

## HDR 字幕与界面

在现有 v1.7.0 核心补丁之后应用 `tools/patches/mpv/hdr-subs.patch`，构建启用 gpu-next 的 Windows mpv。以下命令在 MSYS2 UCRT64 的 FFmpeg 构建目录运行。将 `HDR_MPV` 和 `HDR_PYTHON` 指向候选播放器与 Windows Python。GNU Make 的 `MAKEFILES` 以空白分隔，示例将规则复制到构建目录。

```bash
HDR_ROOT="/c/Program portable/mpv2"
cp "$HDR_ROOT/tools/fate/hdr-subs.mak" ./hdr-subs.mak
make MAKEFILES=hdr-subs.mak HDR_ROOT="$HDR_ROOT" HDR_MPV="$HDR_MPV" HDR_PYTHON="$HDR_PYTHON" \
    fate-hdr-subs-d3d11 fate-hdr-subs-vulkan
```

- `samples/hdr-subs.json` 固定白块 SUP 字节、SRT、ASS 和 OSD 绘图。仓库随附 FFmpeg 生成 PQ、UHD PQ、HLG 和 SDR 画面。两个目标复用现有 mpv IPC 测试入口，`fate-run.sh` 用 `rawdiff` 对照 `ref/hdr-subs`。
- 读取 gpu-next 窗口截图中的 PQ 码值，允许量化误差 1 级。图形字幕原生 PQ 路径下指定数值会把 203 nit 参考白映射到所选档位，自动档保留源元数据。双 PGS 测试读取实际提交的图层色彩空间，同时检查 SDR 切换亮度后的逐像素一致性。菜单测试在独立配置中验证首次设置、重启和恢复自动档。
- `force-rgba-osd` 使用实际 BGRA OSD 图层核对 `osd-hdr-peak`，固定行为为 `before=203 after=400`，防止强制 RGBA 路径再次回落到文本字幕设置。
- PowerShell 单独复测可运行 `python -X utf8 tools/test-hdr-subs-fate.py --mpv <候选目录>/mpv.exe --gpu-api d3d11`，另一个后端为 `vulkan`。日志、画面和实际输出位于 `tmp/modernization/hdr-subs/`。

## 内封字幕缓存

Windows 核心在应用 `hdr-subs.patch` 后应用 `tools/patches/mpv/sub-cache.patch`。测试使用 Windows Python、Pillow、仓库中的 FFmpeg 和现有 mpv IPC 入口。用 tsMuxer 2.7.0 命令行版生成固定输入，指定一个新建的目录。网络目标另需 rclone，在本机回环地址临时提供只读 Range 访问。

```powershell
python -X utf8 tools/make-sub-cache-samples.py --output tmp/modernization/sub-cache-final/fixtures --tsmuxer <tsmuxer.exe>
```

在 MSYS2 UCRT64 的 FFmpeg 构建目录，设置 `SUB_CACHE_MPV`、`SUB_CACHE_PYTHON` 和 `SUB_CACHE_RCLONE` 为对应程序的绝对路径。两个渲染后端通过 `SUB_CACHE_GPU=d3d11` 或 `SUB_CACHE_GPU=vulkan` 切换。

```bash
SUB_CACHE_ROOT="/c/Program portable/mpv2"
cp "$SUB_CACHE_ROOT/tools/fate/sub-cache.mak" ./sub-cache.mak
make MAKEFILES=sub-cache.mak SUB_CACHE_ROOT="$SUB_CACHE_ROOT" \
    SUB_CACHE_PYTHON="$SUB_CACHE_PYTHON" SUB_CACHE_MPV="$SUB_CACHE_MPV" \
    SUB_CACHE_RCLONE="$SUB_CACHE_RCLONE" SUB_CACHE_GPU=d3d11 \
    SUB_CACHE_SAMPLES="$SUB_CACHE_ROOT/tmp/modernization/sub-cache-final/fixtures" \
    fate-sub-cache-files fate-sub-cache-disc fate-sub-cache-limits fate-sub-cache-network \
    fate-sub-cache-settings
```

- `samples/sub-cache.json` 定义视频源、静音音轨、PGS 的左右位置、显示时间和缓存配置。输出逐字匹配 `ref/sub-cache-*`。切轨次数以切换前后的 `debug-low-level-seeks` 和 `sub-cache-hits` 之差核算，主动定位的跳转单独处理。
- `files` 通过真实主副轨、外挂和快速切换检查 SRT，读取 GPU 窗口内的左右白块检查 MKV、M2TS。也检查关闭、重开、片内定位及回切。
- `disc` 验证顺播和第 16 秒起播，随后精确定位至 30、2、17 秒，再播放至下一句。输入包括 BDMV 目录、ISO 与三段 M2TS 组成的播放列表。
- `limits` 使用空视频输出，验证单轨自动跳过、强制单轨、关闭缓存、8 MiB 前向预算、单轨 1 KiB 回收与回读、32 轨高密度图形字幕播至末尾。网络目标验证可定位 HTTP MKV 的缓存命中与切换。
- `settings` 从真实原生菜单解析三条缓存命令，触发“关闭”后核对偏好文件，再重启确认仍为关闭并检查菜单勾选状态，最后经同一菜单恢复自动档。
- 临时复测可用 `python -X utf8 tools/test-sub-cache-fate.py --mpv <mpv.exe> --samples <样本目录> --case disc --gpu-api d3d11`。实际输出和日志位于 `tmp/modernization/sub-cache-final/`。播放器常驻统计页按 `I` 后按 `3` 查看字幕缓存占用、容量、轨数、命中、回收和最近切换状态。

## mpv 内置运动补偿

通过 [24 fps 输入与动作](samples/mpv-motion.json) 生成 H.264 测试片，使用独立桌面的真实 D3D11 呈现和 60 Hz 显示时钟。对照 [选项与实际合成参考](ref/mpv-motion)，核对标准、HQ 各自的硬解和软解。必须看到 `vo-passes/motion` 与 `frame interpolation (gather)`，随后切到轻量混帧、切回运动补偿、关闭并恢复原来的同步选项。不能仅凭菜单状态认定实际执行了补帧。

[菜单参考](ref/mpv-motion-menu) 同时要求原生菜单和 uosc 的五次单选勾选一致。临时显示同步不得改写用户保存的音频同步偏好。

[杜比视界输入](samples/cb1-cm4.mkv) 使用每帧独立的 RPU。[参考](ref/mpv-motion-dovi) 要求 CB1 的 SDR 和 HDR10 输出在选择两种内置插值时仍保留原始映射，TV-led 请求也不得混合不同帧。每组取十个不同时间点，然后关闭相应选项，验证插值重新执行。libplacebo 缓存重画的 `frame mixing (1 frame)` 只读一帧，不能算双帧合成。TV-led 测试未验证电视收到的信号。

```powershell
python -B -X utf8 tools/test-quality.py --motion --mpv .\mpv.exe --tag local-motion
```

[画质集成样例](finish/gpu/samples/quality-integration.lua) 和 [状态参考](finish/gpu/ref/quality-integration) 另测旧核心、渲染器不符、同步选项归属、切集、VS 异步失败与连续切换。24 fps 片源的每帧处理与运动估计用时分别为 15 和 4 ms，60 Hz 每次合成 2 ms，每秒共 576 ms。改用 3、22、4 ms 后每秒共 840 ms，只有后一种超过默认 78% 阈值。

## D3D11 传输与逐位对照

同步上游后以同一核心关闭快速传输为参考，保持解码器、显示目标和处理链一致。不同版本的色调映射和色彩常数可能有变化，跨版本差异单独列出，不能用来放宽同一版本的逐位要求。

```powershell
$test = 'tools/test-d3d11va-sampling-fate.py'
python -B -X utf8 $test --mpv .\mpv.exe --reference-mpv .\mpv.exe --mode default --steady --fixture-gamut bt.709 --tag steady-hw
```

`--steady` 对内容固定的输入连续读回四个不同时间戳。参考来自常规传输的同一画面，后续三帧须继续满足 [时间稳定性参考](ref/d3d11va-steady)，各分量逐位一致，输出信令保持不变。带时间变化的样例仍比较首帧，运动序列另用 `--sequence`。软解和回传分别追加 `--software`、`--copyback`，关闭加速的控制组用 `--mode no`。

跨桌面或显示状态比较时，还要区分编码原色和实际映射色域。未传参数时仍使用当前显示目标。给合成首帧或运动组加 `--fixture-gamut bt.709` 或 `--fixture-gamut bt.2020`，在参考与候选中使用同一目标色域。已经有明确色域的样例（如 HQ ACM）保留原值。命令只影响测试进程，不改播放配置。两边都要逐位对照，不能拿一种色域的像素摘要充当另一种色域的参考。

对 [固定的色域信令样例](samples/d3d11va-sampling.json) 还校验 DXGI 上报的 R、G、B 和白点 xy。分别以 BT.709 和 BT.2020 的标准坐标乘 50,000 取整得到[八个无符号整数](ref/d3d11-mastering-xy)。这与提交的编码原色、色彩空间枚举和亮度检查相互独立。读回时若没有 HDR10 元数据，不使用上一次的坐标。

使用 `tools/test-d3d11va-sampling-fate.py` 和 `tools/gpu-readback.js`，按 [静态输入](samples/d3d11va-sampling.json)、[运动输入](samples/d3d11va-sequence.json) 在独立桌面分别启动参考与候选播放器。参考指定修复前的独立核心并强制关闭直采。若参考是新版，也会关闭动态上传。输出在 `tmp/lossless/sampling/<tag>.json`，各次使用不同标签。共用生成样例的测试串行执行。

```powershell
$test = 'tools/test-d3d11va-sampling-fate.py'
$pair = @('--mpv', '.\mpv.exe', '--reference-mpv', $OriginalMpv)
python -B -X utf8 $test @pair --tag xy709 --mode default --copyback --fixture-gamut bt.709 --names tiles-standard deband-std full-range-std cb1-hdr
python -B -X utf8 $test @pair --tag xy2020 --mode default --copyback --fixture-gamut bt.2020 --names tiles-standard deband-std full-range-std cb1-hdr
python -B -X utf8 $test @pair --tag hw --mode default
python -B -X utf8 $test @pair --tag hw-off --mode no
python -B -X utf8 $test @pair --tag cpu --mode default --software
python -B -X utf8 $test @pair --tag copyback --mode default --copyback
python -B -X utf8 $test @pair --tag hw-filters --mode default --switch
python -B -X utf8 $test @pair --tag hw-motion --mode default --sequence
python -B -X utf8 $test @pair --tag hw-live --mode default --live
python -B -X utf8 $test @pair --tag hw-reverse --mode no --live
python -B -X utf8 $test @pair --tag output-switch --mode default --output-switch
```

`$OriginalMpv` 指向带配套 DLL 的基线程序。缺省使用同一程序关闭直采和动态上传，适合排查差异。交付验收需再用独立的原核心排除两路共有的变化。静态、连续帧和正反向切换都可分别传 `--software` 或 `--copyback`，纯平面 FFV1 无回传硬解。用 `--names` 选择样例。已验证组合以外的设备用 `--fallback --mode yes` 验证强制允许仍回退。

- [暂停输出切换](samples/d3d11-output-switch.json) 在同一张 HDR 色卡上只改变目标传递函数。标准和 HQ 分别从 SDR、scRGB 开始，各往返两次，每次只取命令后的首次提交。独立参考进程分别固定目标格式，强制走常规复制或上传。依据 DXGI 格式与色彩空间枚举，[参考输出](ref/d3d11-output-switch)要求 SDR 为 RGB10A2、G22 P709（24、0），scRGB 为 RGBA16F、G10 P709（10、1）。同时核对全部像素、HDR 元数据与暂停位置。不计后续重绘。可加 `--software` 或 `--copyback`，配合 `--mode no` 检验加速关闭时的行为。
- [静态参考](ref/d3d11va-sampling) 明确预期路径与零差异。首帧在加载前预约，校验实际解码器、物理纹理、视图、位深、呈现格式、色彩空间和 HDR 信令。包含亮度与色度边界、平移、裁剪、旋转、不同色度位置、BT.601、BT.709、BT.2020、全范围、ICC、不同映射白和 8K。ICC 用例须成功打开仓库内的参考显示器配置。
- [运动参考](ref/d3d11va-sequence) 要求逐对时间戳、动态场景参数、颜色信令和像素都相同，且序列中每帧哈希不同。输入含 B 帧、HDR10+、AV1、VP9、10 位 4:2:2、12/16 位 4:4:4 以及翻转的 16 位平面。交换链读取 RGBA8、RGB10A2 或 RGBA16F 原始字节，含 alpha，跳过行尾对齐区。禁止通过四舍五入、转为 SDR 或删除边缘像素消除差异。
- 在独立桌面串行运行 `python -B -X utf8 tools/test-d3d11va-sampling-fate.py --mpv $CandidateMpv --source-p010 wild $LgVideo --source-p010 kaguya $KaguyaVideo --tag p010-local`。FFmpeg 直接从 D3D11VA 下载 P010，核对[片段及取样位置](samples/d3d11-av1-external.json)和[逐帧 SHA-256 参考](ref/d3d11-av1-p010)。每帧原始像素为 7680 × 4320 × 3 字节。摘要记录片名键、输入起点（秒）、相对 PTS（帧）和像素摘要，完全绕过色彩映射及窗口呈现。
- 参考来自同片段的 CPU 解码。对每个起点执行 `ffmpeg -nostdin -filter_threads 2 -threads 1 -c:v libdav1d -ss $Start -i $Source -map 0:v:0 -an -sn -dn -frames:v 4 -vf format=p010le -threads 1 -pix_fmt p010le -c:v rawvideo -f framehash -hash sha256 -`。LG 另用 libaom-av1 复核。辉夜的 `seq_level_idx=23` 被这版 libaom 拒绝，使用 dav1d 单线程与双线程分别解码确认。不得用硬解结果更新参考。
- 用便携 Python 运行 `.\python.exe -B -X utf8 tools/test-op-gpu-source.py --mpv $CandidateMpv --source $OpVideo --backend d3d11` 检查原片第 5 秒。输入为 [AV1 实片定义](samples/d3d11-av1-external.json) 中的 `op`。FFmpeg 单线程解码的三平面是独立参考，逐字节核对 24,883,200 个 12 位样本，另按矩阵与 BT.1886 公式核对 324 个线性 RGB 分量。省略 `--backend` 时依次检查 D3D11、Vulkan。整套配置先进入空闲，再挂载探针并加载文件，要求挂载前尚未创建视频输出。用 `MPV_PIPELINE_OUT` 为每次运行指定独立的项目内临时目录。
- [暂停切换](samples/d3d11va-switch.json) 以[固定路径](ref/d3d11va-switch)检查同帧重映射。[连续切换](samples/d3d11-stream-switch.json) 的[参考](ref/d3d11-stream-switch)每行按帧号、正向上传、正向硬解、反向上传、反向硬解排列。计时路径和视图作独立校验，切换发生的第一帧也参与像素比较。另以[硬解每帧的映射参考](ref/d3d11va-live-views)核对全部 12 帧。样例从 0 计数，第 3 和第 8 帧的直接视图或复制操作必须立即符合新设置。
- 故障验证仅在生产补丁应用完毕后的独立测试源码树中追加 [硬解视图失败](samples/d3d11va-failure.patch) 和 [动态上传失败](samples/d3d11-stream-failure.patch)，分别在 mpv 与 libplacebo 应用，使用 `--fault`、`--fault --software` 和 `--fault --copyback`。另从生产源码单独追加 [未验证设备](samples/d3d11-unverified.patch) 后跑 `--fallback`。故障构建和模拟驱动构建不得投入实际播放。
- 交换链故障在已应用生产补丁的 libplacebo 上额外应用[故障注入补丁](samples/d3d11-output-failure.patch)。单独构建后用 `--output-fault --mode default` 对照未注入的参考核心。[固定窗口与输入](samples/d3d11-output-failure.json)分别模拟无法调整格式、无法设置颜色和颜色失败后无法回滚格式。前两项应保留 RGB10A2 与 sRGB。第三项在颜色与格式不匹配期间应无新提交。解除故障后，首次恢复均须满足[参考输出](ref/d3d11-output-failure)，同时逐位核对有效像素和 HDR 信令。测试补丁不得加入正式编译清单。
- 计时故障单独在已应用生产补丁的 mpv 和 libplacebo 上追加 [mpv 计时样本](samples/d3d11-timer-mpv.patch) 和 [libplacebo 计时样本](samples/d3d11-timer-libplacebo.patch)，运行 `--timer-fault`。以 1 MHz 下的 1000→999、1000→2000 交替输入验证两条路径，[有效结果](ref/d3d11-timer)均应为 1,000,000 纳秒。
- [开关偏好](samples/playback-transfer.json) 由 `tools/test-playback-preferences.py --mpv <mpv.exe>` 检查[重启与命令行覆盖](ref/playback-transfer)。`tools/test-desktop-playback-fate.py --cases decode-change` 交叉核验详细状态、实际传输方式以及软解请求数、上限和可用逻辑处理器数。硬解时不显示软解线程。`tools/test-color-state.lua` 用[单精度输入](samples/color-float32.lua)和[写入次数](ref/color-float32)验证相同值不重复写入，相邻值仍可更新。另用 [HDR 桌面的 SDR 输入](samples/hdr-desktop-sdr.lua)核对标准和 HQ 的自动校正、关闭校正及返回 SDR 桌面后的[实际设置和提示](ref/hdr-desktop-sdr)。
- [桌面场景](finish/desktop/samples/scenarios.json) 中，`hdr`、`color-transition`、`pipeline-contrast-carry`、`split-clear-ownership` 采用 Vulkan。同名加 `-d3d11` 的用例使用相同样片和[参考输出](finish/desktop/ref/scenarios)，在 D3D11 上验证切换、暂停位置、对比度和外部滤镜保留行为。可按后端逐个运行，例如 `python -B -X utf8 tools/test-desktop-playback-fate.py 2 --cases pipeline-contrast-carry-d3d11`。播放器必须实际使用样例指定的后端。
