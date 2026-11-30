# HQ SDR 的 FATE 风格回归

使用固定样本定义和参考输出，运行真实 mpv，并将规范化结果逐字比较；这不是 FFmpeg 官方 FATE 的构建目标。播放器配置仓库不需要构建 FFmpeg，也不需要测试应用。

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

```powershell
python -X utf8 tools/test-hq-3fp-static-hdr-fate.py --mpv <候选核心路径>
```

- 固定样本为 `samples/hq-3fp-static-hdr.json` 的 10 位 BT.2020 灰阶与彩色色块。HEVC 样本覆盖 PQ 的 MaxCLL 97、400、缺失，以及 HLG。生成后回读整数平面，与原始样本逐字节比较。
- `ref/hq-3fp-static-hdr` 来自 FFF.Player 2026.11.25 内嵌的原版 `FFF.Native.dll`，通过原生 D3D11 呈现及 `FFF3FP_ReadVideoPixel` 取得。参考锁定了提交和 DLL SHA-256。回归运行使用这些固定参考。
- 两个后端均通过生产 Lua 路由，在经典 SDR 目标下覆盖系统 SDR 白位报告 80、120，以及查询缺失回退 80。比较 RGB10A2 交换链的色块中心，允许每通道最多 2 个 10 位码阶。使用 `tmp/modernization/hq-3fp-static-hdr-fate/actual.json` 查看逐样本最大误差。

## HQ 的高精度 ACM 与静态 HDR 直出

```powershell
python -X utf8 tools/test-hq-3fp-output-fate.py
```

- 固定输入 `samples/hq-3fp-output.json`，固定参考 `ref/hq-3fp-output`。经典 SDR 覆盖 10／12 位 Rec.709、BT.2020、Display P3、DCI-P3。参考由同一固定版本的 3FP 原生渲染器生成。
- ACM 路径实测 FP16/scRGB。广色域色块与原版 3FP 的强制浮点输出比较，验证负值及超过 1.0 的分量。高位深 Rec.709 和映射至 SDR 的 HDR 由 3FP 的固定 SDR 码值经 sRGB 解码获得参考，另测系统白位 120 nit。
- HDR 直出的软件验证采用模拟 HDR 桌面状态及原版 3FP 的强制 scRGB 接口。比较 PQ／HLG、10 位 Rec.709 和 Display P3 的实际浮点值，D3D11 额外检查传给 DXGI 的静态 HDR10 数据和 SDR 的空数据块。实际 HDR 显示器和光学表现需在对应设备上验收。
- 12 位有限范围输入在灰阶带内使用相邻的 Y 码 800、801、802、803。两个后端逐通道核对四级灰阶在 FP16 读回中各自可分。D3D11 同时核对成功协商的 DXGI 色彩空间。
- HEVC 使用真实 SEI 覆盖单、双、三窗口 HDR10+、无效膝点、空元数据和 Vivid PQ／HLG。`ref/hq-3fp-dynamic` 来自固定版本原版 3FP 的色块读回和 HDR 信令诊断。各样本的 HDR 直出 RGB 已与对应基层的 FP16 参考逐项核对。另在同一个 D3D11 实例依次播放 1000、1010、1040 nit 的场景，核对 2% 阈值和母版亮度。结果位于 `tmp/modernization/hq-3fp-output-fate/actual.json`。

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

```powershell
python -X utf8 tools/test-overload-policy-fate.py
python -X utf8 tools/test-overload-fate.py
```

- 固定输入：`samples/overload.json`，包含编码样本参数及播放快照时间序列。
- 参考输出：`ref/overload-policy`、`ref/overload`；真实结果与规范化参考逐字比较。
- 策略回归十一行覆盖瞬态／负向声画差、持续落后、暂停／跳转／缓存保护、默认本片保持、可选恢复及指数退避、持续掉帧与计数复位、同模式重复重新同步及限频，以及硬解仅同步和硬解参考帧自动恢复。
- 真实 mpv 使用随包 FFmpeg 生成 AV1／H.264／HEVC／VP9 固定短片，在 D3D11／Vulkan 上检查参考帧往返、暂停和轨道保存、硬解优先、换片／重启完整解码、快速关闭／停止／替换、命令行覆盖、无音轨及 HQ／标准画质切换；没有独立测试应用。
- `samples/overload-playback.lua` 仅回放固定传感输入，实际解码／定位／轨道／事件仍由真实 mpv 执行；双后端各验证持续掉帧进入、暂停保护、两次模式内重新同步且解码器打开数不增加、用户跳转保持及关闭恢复。D3D11VA 直出及 Vulkan 渲染下的 D3D11VA copy 检查非参考帧追赶、自动恢复、换片清理及未启用非参考帧跳过的硬解路径仅在持续落后时限频同步。八组固定编码与后端组合分别以完整解码和非参考帧解码读取帧数。带有 `-vanta-av1-nonref` FFmpeg 构建标记的核心使用 `ref/overload-av1-nonref`。AV1 的三个应省略时间戳来自样本帧头，其余帧的时间戳逐一对照。真实 FATE 共 26 项播放生命周期用例及 16 项帧数测量，输出 16 行。性能需要另用真实播放测量。
- 自然过载的性能对照单独使用 `tools/benchmark-overload-catchup.py`。`--full-config --native-budget` 保留日常配置和线程预算；30 秒后的 0.25 倍速段验证默认保持，传入 `--auto-recover` 则验证可选恢复，不计入正常速度性能统计。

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

## VantaInstaller 一键升级

```powershell
python -X utf8 tools/test-vanta-upgrade-fate.py
```

- 固定输入为 `samples/vanta-upgrade.json`，包含 v1.6.10 的公开资产摘要、02 和 03 的来源 Release，以及安装目录和下载缓存样本。
- 参考输出为 `ref/vanta-upgrade`，逐项比较来源查询、待下载分卷、字节数和可安装的包编号。
- 使用现有 .NET 回归入口运行实际升级规划器和包扫描器。用例离线执行，涵盖归档改名、修改单个分卷、未安装扩展、缺失运行时、来源不可用、解压中断和缓存残留。
