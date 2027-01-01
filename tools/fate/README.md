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

- 固定样本 `samples/core-build-artifacts.json` 列出三个核心文件、三个 FFmpeg 工具、VST3 与 TV-led 两个桥和两份构建清单。
- `ref/core-build-repro` 保留旧静态核心的历史结果。动态核心参考 `ref/core-build-dynamic-repro` 须由两次独立的空目录构建共同确认。
- 构建 A 与 B 使用不同的物理根目录、独立源码／Meson／Cargo 输出和同一份恢复后的锁定 MSYS2 前缀。全部路径在编译期映射到固定 `V:\`。
- 需要新增参考时才使用 `-UpdateReference`。日常验证不得自动更新参考。
- 完整工具链恢复和构建命令见 `tools/core-build/README.md`，最终结果见 `docs/modernization/核心源码可复现构建-20261212.md`。

## CB1 镜头内亮度稳定性

CB1 的 SDR、HDR10 以及 HQ 默认杜比转 SDR 路径共用防跳变开关，可用 `--cb1-stability=no` 或「画面 > 色彩 > 杜比视界防跳变」关闭。关闭后跳过采样与亮度改写。当帧 L2 调色另由 `--cb1-sdr-trims` 控制。渲染器比较相邻原始请求，避免在正常逐帧渐变中累积误差。未触发保护的帧沿用原有渲染计划。

- 每帧在重塑前合并采样 L5 有效画幅内的 32×18 个亮度和色度点。只有曲线突变或保护已启动时才回读。比较亮度、色度、局部结构及亮度直方图，场景刷新标志只辅助判断。换画幅、尺寸、路线或目标时重置历史。
- 对画面相似的候选帧，用亮度直方图对 16 个灰阶探针的预测 PQ 变化加权。SDR 估算动态曝光和样条映射，HDR10 评估亮度曲线、斜率修正与 CM v4.0 亮度微调。探针不参与实际像素生成。
- 只有判定为突变后才沿用限速恢复。画面静止时，持续的新目标在 0.75 秒后开始逐步跟随。切镜或跳转清除保护，暂停、重绘和截图不推进历史。采样失败时记录警告，CB1 保留既有的保守限速，HQ 直接使用原始元数据。重塑、色度、饱和度和增强层仍然使用当帧数据。
- `video-target-params/dovi-stability` 报告参与分析的路线 `hq` 或 `cb1`。只在触发限速时才变更实际映射。HQ 只传入受保护的 L1 峰值、平均值，两个值参与渲染缓存键。实际混帧、手动峰值统计、ICC、LUT 或自定义曲线不借用默认 SDR 探针。
- 相似画面上的刻意曝光阶跃与错误元数据可能无法区分。固定参考检验指定样本、目标与本机 GPU 路径，不能代替 HDR 面板测量或 Dolby 参考监看。

### 固定输入和参考输出

| 目标后缀 | 输入及检验范围 | 参考来源 |
|---|---|---|
| `stability-sdr`、`stability-hdr10` | `samples/cb1-stability.mkv` 的 24 帧 P8.1 灰阶，画面在第 12、20 帧切换，RPU 每 4 帧刷新 | `ref/cb1-stability-*` 比较连续帧数、输出路径、峰值／平均 PQ 码及曲线斜率修正 |
| `fidelity-sdr`、`fidelity-hdr10` | `samples/cb1-fidelity.mkv`，P8.1 CM v2.9，含 L1、L2 | 未加防跳变的原始 CB1 |
| `cm4-sdr`、`cm4-hdr10` | `samples/cb1-cm4.mkv`，P8.1 CM v4.0，HDR10 逐帧确认实际应用 L8 | 未加防跳变的原始 CB1 |
| `off-sdr`、`off-hdr10` | `samples/cb1-stability.mkv`，附加 `--cb1-stability=no` | 未加防跳变的原始 CB1 |
| `area-sdr`、`area-hdr10` | `cb1-area.mkv` 固定底图的 24 帧 L1／L2／L5，`cb1-trim.mkv` 的 8 个独立镜头 | 画幅改变首帧与直通结果逐位相同。独立按 ST 2084 计算锚点、斜率、偏移、幂和饱和度，校验字幕、近黑、旋转与旁路 |
| `temporal-sdr`、`temporal-hdr10` | `cb1-ramp.mkv`，638×354、24000/1001 fps、78 帧，另用两个 64 帧正常场景 | 三处底图 YUV 不变时，保护后的整帧 RGB48 逐字节一致。连续段最大均值变化不超过 1 级。两个切镜首帧、第一处阶跃前和末尾切镜以后的画面与关闭保护时相同，正常样本逐字节不变 |
| `fate-hq-dovi` | `cb1-area.mkv`、`cb1-ramp.mkv`、`cb1-fidelity.mkv` 与 `cb1-cm4.mkv` | D3D11 和 Vulkan 的 RGB10、FP16 实际交换链。独立 CB1 灰轴按目标伽马还原，检查两档映射白、黑白端点、三处底图整帧相同、两次切镜和正常段 |
| `fate-dovi-profile5` | [P5 全范围](samples/cb1-profile5.mkv) 的 32 级灰阶和 8 个色块，预存静态偏好 | [独立线性 RGB](ref/profile5-linear.csv) 与 [六条路径](ref/dovi-profile5)。灰阶中性、色序与线性通道占比，两次只变 L1 时像素稳定，真正切镜时与直通一致。切换两次映射偏好，P5 始终保留重建 |
| `fate-dovi-seek` | [灰阶渐变](samples/cb1-ramp.mkv)中第 20、35、48 帧的 L1 跃迁 | [8 条输出路线](ref/dovi-seek)分别从前两帧进入，检查保护、向前定位、回看和暂停开关时的首次呈现。定位后不保留先前曲线，连续回看时恢复保护 |
| `fate-cb1-managed` | [两档白位、两种黑位及五次切屏](samples/cb1-managed.json)，使用画幅、调色、P5 共 10 帧 | [交换链与参考档](ref/cb1-managed)。按显式伽马还原普通 SDR，逐像素核对线性 FP16 及 sRGB。系统白位变化与切回普通 SDR 均逐位复核 |
| `fate-dovi-filter-roundtrip` | `cb1-area.mkv` 单独使用动态或静态映射，再各接一次 `lavfi=[null]` | [两种后端的映射](ref/dovi-filter-roundtrip)都须保持原有矩阵、传递函数及每帧交换链字节。静态时用兼容 PQ 基层 |
| `fate-hq-filter-peak` | [相同的 10 位 PQ 色板](samples/hq-3fp-static-hdr.json)，无标记、两个明确母版、MaxCLL、手动覆盖 | [双后端参考](ref/hq-filter-peak)规定源峰值和来源。比较暂停首帧与正常播放、直接与空滤镜前后的整帧 RGB10A2，另核对独立的 3FP 色块 |
| `sunrise-sdr`、`sunrise-hdr10` | 本地提供《沙丘》P8.1 3840×1604、24000/1001 fps，D3D11VA，从 6309.303 秒开始的 80 帧，含下一个镜头第一帧 | 上一版强制防跳变核心 |

两个彩条样本使用无损 HEVC Main10，320×192，24 fps，由 dovi_tool 2.3.4 注入合成 RPU。帧 0–7 为稳定段，8–15 为明显切镜后的稳定段，16–47 为连续亮度与元数据渐变，48–63 为保持亮度平面但切换色度的镜头。CM v4.0 另改变色度和饱和度。正常输入要求不启动限速，逐帧核对原始 CB1 的结果。

像素参考固定 SDR 100 nit Gamma 2.4 和 HDR10 1000 nit PQ，关闭抖动。用 mpv IPC 逐帧确认时间戳与实际映射，再由随附 FFmpeg 将 16 位窗口 PNG 整理为 RGB48LE，对每帧全部 RGB 字节做 SHA-256。跨 GPU 或驱动发生差异时先用同设备基准复核，禁止以候选输出自动更新参考。电影及切片不进入仓库。

- [7.420 参考](ref/cb1-7.420/)的 HDR10 取自 v2.0.2 原核心。SDR 在独立重放 v2.0.2 补丁后，仅对 libplacebo 追加[参考精度补丁](samples/cb1-reference-7.420.patch)，使用 `--off --reference-sdr` 指定参考黑。两者都未应用本次帧处理补丁。每路 64 + 64 + 24 帧。参考路径及哈希见[本轮审查](../../docs/modernization/杜比转SDR与无损优化-20261226.md)。
- 7.391 的历史参考仍在 `ref/cb1-*`。原始核心 SHA-256 为 `33db017c7237a3e71d59dbda4c2a03dd1e7573aec9129469f723cadd07960e3d`，上一版为 `cc2f62798dcac845dcb09afeb5507466116d64626c97b8a29c61febd6d1f3547`。只有该版本注册可选原片目标。
- [HQ 灰轴参考](ref/hq-dovi-neutral.csv)记录原版 2.0.2 在 `cb1-area.mkv` 首帧 y=90、x=8,24,…,312 的 RGB48，关闭保护、无限对比度。两档分别按 2.4 和 2.2 次幂还原线性值。指定 `CB1_REFERENCE` 将另行逐值验证旧核心。未指定时直接读取固定参考，不从被测程序生成。
- P5 固定输入为 320×192、24 fps、16 帧的全范围 10 位 IPT。第 4、8 帧只变元数据，第 12 帧切换画面。下半部色块取 I=384、P/T 以 512 为中心加上 CSV 前两列的偏移。按 dovi_tool 2.3.4 生成的 P5 RPU 矩阵从 IPT 转换到非线性 LMS，依 ST 2084 还原亮度，乘第二级校正矩阵和 HPE LMS → BT.2020 → BT.709 矩阵，得到独立参考。对各路线分别解码 sRGB、scRGB 或显示伽马，比较 RGB 各通道占总和的比例，最大绝对差须低于 0.01。低于母版峰值的灰阶另外检查中性和单调性。
- 色彩管理用 D3D11 真交换链，在测试配置内提供桌面属性。普通 SDR 的 10 位输出按各档伽马解码，sRGB 以分段反函数解码。整数各按半个码值反推线性区间，FP16 按相邻可表示值核对。区间间隙不得超过 0.00001，黑位另检。先测 HQ 独立选 CB1 和自动黑，再测 CB1 主模式和 0.005 nit 手动黑。系统白位回报从 80 改到 120 时，SDR ACM 两次逐帧摘要必须完全相同。

### CB1 HDR10 与双层播放

双层倍速比较的命令、环境和结果见[外挂 SUP 定位与 4K P7 FEL 倍速实测](../../docs/modernization/SUP定位与FEL倍速-20261231.md)。不同设备的耗时仅作性能对照，FATE 按下列画面和事件参考验收。

- `fate-cb1-area-sdr` 和 `fate-cb1-area-hdr10` 复用 [图形字幕样本](samples/hdr-subs.json)中的白色 SUP，显式按视频色彩显示。正常起播时逐帧确认左侧字幕可见，未被覆盖的右半幅与同 PTS 无字幕输出完全相同。再用 `--start=0` 取 24 帧、`--start=0.25` 取 3 帧，对照自然播放相同 PTS 的 RGB48 窗口像素。

- `fate-cb1-area-hdr10` 在原有画幅样本后追加 [CM4 灰阶](samples/cb1-hdr10.mkv)。320×192、24 fps、Main 10 无损，8 帧基底相同，Cb 和 Cr 均为 512。每 16 列一档，Y 依次为 64、65、66、70、76、82、89、96、104、155、254、420、560、664、698、704、708、712、716、720。基于 `cb1-cm4.mkv` 首帧的合成 RPU 设置目标 49，L1 峰值 3078，L8 中性。帧 1、2 将偏移分别改为 2176、1920，帧 3 将 clip trim 改为 3584，帧 4 使用正偏移并将 L5 上下边界各内收 24 行。帧 6 单独将 L1 峰值改成 3700。其余帧回到初值。
- [参考输出](ref/cb1-area-hdr10)要求未旋转和旋转 90° 时都能区分 20 档。1000 nit、对比度 200000 的黑位为 0.005 nit。独立按 ST 2084 算出其 PQ 值 B 和输入 x = (Y − 64) / 876。在 x < 2B 时使用满足黑位、零起始斜率和末端单位斜率约束的二次式 B + x² / (4B)，其后沿用 x。允许 RGB48 量化与 GPU 运算合计 2 码误差。检查正负偏移方向、峰值上限、灰阶顺序、L5 内外边界、切镜恢复和单帧 L1 保护。用 `CB1_HWDEC=d3d11va` 重跑硬解。
- 核心运行时测试用 [M2TS 空包](samples/cb1-null.m2ts) 检查 [轨道及时间戳](ref/cb1-null)。将 `cb1-area.mkv` 前 8 帧无重编码封装到 PID 0x1011，并向填充 PID 0x1FFF 放入相同的 PES 字节。只允许出现一条 PID 4113 的 HEVC 视频，时间戳按 24 fps 独立取整到毫秒。
- 可选 `fate-cb1-fel-planes` 使用下述两份 P7 和 1920×1080 桌面。独立参考为 Yaoplayer 1.1.9-3 普通核，使用相同命令加 `--yao-planes` 读出。每段在第 125、240、445 帧运行[平面采样着色器](samples/fel-planes.glsl)。在 CB1 映射前从亮度及色度纹理直接取交错的整数位置，Y 覆盖四种相位。每平面 960×1080 个 12 位码，拆为高低各六位，避免半精度输出舍入。按 Y、Cb、Cr 对小端 uint16 逐平面取 SHA-256 的前 16 个十六进制字符，和[固定参考](ref/cb1-fel-planes)作 rawdiff。可以传 `--report <临时目录>` 保留原始数据。详见[分离重建对照](../../docs/modernization/FEL分离重建-20261231.md)。
- 同组的 `fate-cb1-fel-stages` 复用两份 [P7 固定输入](samples/dovi-external.json)，D3D11VA、1080p 全屏、Spline36 色度、线性 Catmull-Rom 缩小，CB1 SDR 200 nit。采样帧与上一项相同。[读回着色器](samples/fel-stages.glsl) 按相同画面位置输出四个象限，每个 960×540。按顺序对 NATIVE、MAIN、SCALED、OUTPUT 的 RGB48LE 字节各取 SHA-256 前 16 位十六进制字符，再和[基准](ref/cb1-fel-stages)作 rawdiff。线性 SCALED 除以 16 以扩大可记录范围，绝对误差只在同一阶段之间比较。读回会改变合批，速度以独立连续播放测试为准。
- 四阶段参考来自优化前的分离重建核 `92a9eb59ce6a`，在 RX 6600 和 1920×1080 桌面固定，检查这次优化是否改变像素。用 `--fel-stages --fel-planes <CM4路径> <CM2.9路径>` 复验。可加 `--report <项目tmp下的目录>` 保存每帧 RGB48LE 及日志。额外控制组以 `--stage-option=--cb1-sdr=no` 等选项传入，对照播放器另加 `--yao-planes`，控制组不替换固定参考。
- [双层分流回归](ref/cb1-fel-packets)使用同一组 P7 样本和 `--fel-packets <CM4路径> <CM2.9路径>`。只在该项中用 FFmpeg 流复制将第 i 个视频包的时间设为 i × 42 毫秒，避免原 MKV 缺少 DTS 时重新封装会拒收重排帧。用 mpv 的 `--stream-record` 保存两路已选压缩包，逐一检查时间戳。播放和呈现测试仍用原片。
- `fate-cb1-fel-packets` 的参考按原片包序计算。BL 保留原单轨视频包全部字节，EL 将每个 63 类 NAL 去掉外层的两字节头后重新写入四字节大端长度，逐包与 FFmpeg 的 `dovi_split=mode=el` 对照。每路的最终 SHA-256 依次输入大端 64 位时间戳、大端 32 位长度和原始 32 字节的包 SHA-256。CM4.0 与 CM2.9 每层分别检查 2,908 和 614 个包。
- 可选 `fate-cb1-fel-present` 和 `fate-cb1-fel-present-reference` 针对不挂载读回着色器的连续播放。核对上述两份 P7 的整文件 SHA-256，再用[字幕生成器](../make-sub-cache-samples.py)的 `subtitle(300, stress=True)` 产生外挂 PGS。使用 D3D11VA、1920×1080 全屏、RGB10A2、CB1 SDR、2×、关闭自动丢帧和抖动。前者跑 200 nit／Gamma 2.2、对比度 2000，后者跑 100 nit／Gamma 2.4、自动黑位。双线性与 Spline36 两档均须在同一段命中颜色解码、纵向 `[FEL fused]` 与横向 `[FEL tiled]`，下一段须同时包含 `FEL linear RGB` 和色调映射，另需确认字幕叠加。留作回退的 `[FEL padded]` 不算命中。在暂停首帧后依次截取第 125、240、445 次呈现。登记的 CM4.0 另取第 528 次呈现（22.022 秒），同时核对非中性 L2 已生效。把 alpha 两位置零，按行连续排列的小端 uint32 计算完整 SHA-256，与 [200 nit 参考](ref/cb1-fel-present)、[100 nit 参考](ref/cb1-fel-present-reference)分别作 rawdiff，每档 14 行。
- 交换链参考取自合并前的 Vanta 核心 `ef9b6aeaed2ea96526b08dbeba396a145aab4c56546e2296e3c7f5c2a2b17e0c`，使用 RX 6600、驱动 32.0.21045.35002 和同一桌面。参考核尚无合并标记，采集时用 `--fel-quality` 单独读取 RGB10。100 nit 参考中原有的 CM4.0 三帧以 0.5× 采集，其余以 2× 采集，均按提交序号比对。第 528 帧由同一合并前参考核按两种亮度和两档色度独立采集，加入前先核对原三帧。该片段在 20.312 秒切入非中性 L2，25.317 秒恢复，前面三个取样点的调色均为中性。请勿以待测核心重新生成参考。完整测试与带宽口径见[FEL 带宽与合并着色器](../../docs/modernization/FEL带宽与合并着色器-20261231.md)。
- [FP32 缩小与显示映射实测](../../docs/modernization/FP32缩小与CM2.9亮度-20261231.md) 记录了各组曲线实验、图形字幕遮罩和倍速统计口径。性能记录中 `cpu_percent` 是进程相对单个逻辑核的百分数，`late_cpu_percent` 单独统计媒体区间后半段。`threads` 取起止均存活的同一批线程，按名称汇总，不能用其和替代进程总耗时。`thread_cycles` 按相同线程分组记录周期数。比较不同硬解线程数时应看总量，单线程模式会把部分工作移到调用线程。
- [横向缩小、显示映射与双层硬解](../../docs/modernization/FEL横向映射与硬解调度-20270101.md)记录同机复测。性能脚本的 `rate` 表示媒体时间推进倍率，`presented_fps` 用 Vanta 的 `video-presented-frame-count` 或 Yaoplayer 的 `dovi-fel-status/fel_presented_frames` 算出。两个计数器都在测量区间起止各读一次，独立计时，不能将 `rate` 乘片源帧率直接当作丢帧时的实际输出帧率。带音频时另存播放器报告的 `avsync` 秒数，`audio_sync` 汇总有效采样数、绝对差的中位数与最大值，并保留音画不同步和缓冲欠载警告。可选的 `--amd-metrics` 仅适用于本机 RX 6600，记录 ADL 原始读数。
- 对带独立 FFmpeg 目录的 Vanta，脚本把 `SHA256SUMS.txt`、相邻 `avcodec-63.dll` 和通过 `ffmpeg-avcodec-sha256` 读取的实际模块摘要写入结果的 `ffmpeg` 字段。画面和性能测试在计时区间外检查模块。换用其他版本的运行库时保留两个核心、两份运行库及各自的原始记录。
- 正常的双硬解性能测量要求 BL 和 EL 都走 D3D11VA 直采。对专用混解诊断核，`--expect-software-el --vd-lavc-threads 4` 额外检查增强层软解、基础层直采、两平面重建及没有漏配。前一个参数只校验已有解码路径，不能将正式播放器切到混解模式。
- 性能脚本保留每次采样的原始阶段名称和纳秒数。`gpu_ms` 包含全部阶段，`render_ms` 对所有核心统一排除硬解表面映射。若某个计时器报告负数或超过本次进程存活时间，`invalid_timers` 会记下阶段名称，含该项的统计返回空值。不能用媒体时钟或其他阶段的耗时补这个值。比较 100 nit 输出时用 `--fel-sdr matched100` 对双方固定 1000∶1 对比度，并单独向 Yaoplayer 传入 `--cb1-target-peak=100`。该核自动 SDR 档为 200 nit，即使交换链目标设为 100 nit，也须另外核对 `cb1-tone-map-status` 的峰值、黑位和伽马。自动黑位的 `reference` 只适合在 Vanta 之间对照。
- 用单个 Vanta 核心做 `--fel-media --fel-quality` 诊断时，可以另跑一组 `--fel-no-trims`。它只关闭 SDR L2，固定样本和其他映射参数保持不变。该控制组不能用于生成呈现参考。
- 多播放器性能组因外部负载中断后，可以指定 `--fel-skip-runs N` 和新输出目录，按原顺序跳过前 N 次已完成的播放。轮数、速度列表和播放器顺序必须与中断前一致。补测文件只记录新播放。合并统计前需核对片源、字幕、各核心及相同启动参数，逐一检查每个播放器、速度与轮次恰有一条记录。
- 可选 `fate-cb1-fel-transfer` 使用 [外部输入登记](samples/dovi-external.json) 的两段 P7，按顺序指定 `CB1_FEL_CM4` 与 `CB1_FEL_CM29`。需要支持 D3D11VA 直采的设备。每段在双线性和 Spline36 下定位三次，按复制、直采、复制的顺序各读取 8 帧。对照[参考](ref/cb1-fel-transfer)，核对真实合成、两层传输路径、影音诊断和全部交换链像素。参考由同设备常规复制路径独立提供，未使用候选直采结果生成摘要。

### 运行

在独立 Windows 桌面的 MSYS2 UCRT64 环境、FFmpeg 构建目录运行。指定 Windows Python 和相邻的 mpv.exe／mpv.com。18 个固定目标无需外部片源。HQ 交换链测试使用与现有 GPU 读回测试相同的 Python 依赖，可另传 `CB1_REFERENCE` 指定原版 mpv.exe。按顺序执行，避免多路占用显卡。

```bash
CB1_ROOT="/c/Program portable/mpv2"
cp "$CB1_ROOT/tools/fate/cb1-stability.mak" ./cb1-stability.mak
cb1_args=(MAKEFILES=cb1-stability.mak CB1_ROOT="$CB1_ROOT" CB1_MPV="$CB1_ROOT/mpv.com" \
          CB1_EXE="$CB1_ROOT/mpv.exe" CB1_PYTHON="$CB1_PYTHON")
make -j1 "${cb1_args[@]}" fate-cb1-{stability,fidelity,cm4,off,area,temporal}-{sdr,hdr10} \
     fate-hq-dovi fate-dovi-seek fate-dovi-profile5 fate-dovi-filter-roundtrip fate-hq-filter-peak fate-cb1-managed
# area、temporal 和 managed 支持独立复测硬解。可选 CB1_REPORT 将逐帧均值和像素摘要写入项目 tmp 下的目录。
make -j1 "${cb1_args[@]}" CB1_HWDEC=d3d11va CB1_REPORT="$CB1_ROOT/tmp/cb1-hw-report" \
     fate-cb1-{area,temporal}-{sdr,hdr10} fate-cb1-managed
# 仅当上面两个程序指向 7.391 时运行。CB1_SUNRISE 为本地原片的 Windows 绝对路径。
make -j1 "${cb1_args[@]}" CB1_LEGACY=1 CB1_SUNRISE="$CB1_SUNRISE" fate-cb1-sunrise-{sdr,hdr10}
```

### 可选的本地片源与播放耗时

按 [输入登记](samples/dovi-external.json) 的顺序传入三个本地文件。先核对整文件 SHA-256，再核对 FFprobe 的档案、范围、帧率及 dovi_tool 提取的调色信息。P7 在 `vo-passes/fresh` 中必须出现增强层合成，临时关闭后应消失，重新开启应恢复原帧。比较两次定位后的同 PTS 交换链字节，并单独旁路调色和保护。[参考](ref/dovi-external)覆盖两种后端共 24 组，指定 D3D11 时只比较前 18 行，含两档 CB1 的普通 SDR 和线性 ACM。P5 合成样本的硬解复测取 [P5 参考](ref/dovi-profile5) 前 4 行。真实片源和截图均不入库。

```powershell
python -B -X utf8 tools/test-hq-dovi-fate.py --profile5 --backend d3d11 --hwdec d3d11va
python -B -X utf8 tools/test-hq-dovi-fate.py --seek-history --backend d3d11 --hwdec d3d11va
python -B -X utf8 tools/test-hq-dovi-fate.py --external $P5 $P7 $P7CM29 --report tmp/dovi-external.json
python -B -X utf8 tools/test-hq-dovi-fate.py --external $P5 $P7 $P7CM29 --backend d3d11 --hwdec d3d11va --report tmp/dovi-hw.json
# 在 1080p 桌面核对合并路径的完整呈现，顺序为 CM4.0、CM2.9。
python -B -X utf8 tools/benchmark-playback.py --mpv ./mpv.exe --fel-present $P7 $P7CM29
python -B -X utf8 tools/benchmark-playback.py --mpv ./mpv.exe --fel-sdr reference --fel-present $P7 $P7CM29
# $Sup 指向生成的压力字幕。下列性能组不挂载读回着色器，不更新呈现参考。
$fel = @('--mpv', './mpv.exe', '--fel-media', $P7CM29, '--sup', $Sup, '--chroma', 'bilinear')
python -B -X utf8 tools/benchmark-playback.py @fel --speeds 2 4 --output tmp/fel-speed
python -B -X utf8 tools/benchmark-playback.py @fel --speeds 4 --fel-no-drop --output tmp/fel-clock
python -B -X utf8 tools/benchmark-playback.py @fel --fel-throughput --output tmp/fel-free
python -B -X utf8 tools/benchmark-playback.py @fel --fel-throughput --hwdec-threads 1 --vd-queue-samples 0 --output tmp/fel-single
python -B -X utf8 tools/benchmark-playback.py --cb1-media $Ramp4k --output tmp/cb1-playback
python -B -X utf8 tools/benchmark-playback.py --hq-dovi-media $Ramp4k --output tmp/hq-playback
python -B -X utf8 tools/benchmark-playback.py --hq-dovi-media $Ramp4k --cache-reference $BeforeCache --output tmp/hq-cache
```

跑分单独在非活动测试桌面执行。使用相同 4K P8.1 片段、D3D11VA 和画质配置。请求 1920×1080 窗口，实际尺寸见结果中的 `output.w` 和 `output.h`。CB1 默认只切换直采，HQ 只切换防跳变。另指定 `--cache-reference` 时，两边都打开保护并使用显示同步，应提供只相差待测试缓存精度的一对核心。单帧缓存和两遍色度重建的中间缓存分开比较。每个条件三轮，第二轮反序，每轮预热 5 秒后取样至少 20 秒。每次读取新帧各阶段的 GPU 耗时均值并求和，先取轮内中位数，再取三轮中位数。视频时钟、呈现帧数、掉帧、迟帧及单核 CPU 占用分别记录。缓存对照还用同一 PDH 计数器观察播放和暂停时的专用 GPU 内存。

### 色彩通知和前端重绘

- `tools/test-color-state.lua` 重放 [片源与实际输出变化](samples/color-source.lua)，对照 [状态参考](ref/color-source)。动态亮度不能触发换轨检查，场景峰值有变时仍要逐帧发布。标签迟到、换屏、手动白位、回滚与引擎选择单独检查。
- `tools/test-hdr-lifecycle.lua` 用同一组[峰值变化](samples/color-source.lua)检查手动接管、旧自动入口的等待取消与恢复。逐帧报告不能触发整表读取，[参考输出](ref/hdr-legacy)只允许一次切换请求。测试不改变 Windows HDR 状态。
- `tools/test-uosc-refresh.py` 在实际 uosc 中重放 [码率与布局](samples/uosc-rates.lua) 和 [视频变化](samples/video-refresh.lua)。[码率参考](ref/uosc-rates)检查 100 次静态重绘和 32 帧渐变的 ASS、透明度、文字测量、鼠标区域和布局还原。32 次连续改变码率和网速，每次只重画末组的两个标签和两个数字，只测量变化的两个数字。另测 32 次单独变动，每次只测量一个数字。离线、网速标签未改变、码率数据源未选中等 720 次通知应保留最新值但不触发重绘。四次真正改变可见数值或标签的通知仍应刷新。逐次比对强制重排的结果，再检查末组在窄窗口隐藏和恢复时的命中区。另连续发送 240 次帧率估计波动，显示不变时不重采集格式或请求重绘。再核对 23.976、50、容器回退 24 和 59.940 FPS。[视频参考](ref/video-refresh)检查缩略图、旋转与立体布局。对 8、30、120 秒素材重放同一组移动，核对请求合并、最终精确定位和计时器停止。使用只共享读取的 Windows 句柄占用上张 BGRA。核对释放后提交最新完整帧，待提交时新到的 7 字节截断图不能覆盖它。另验证两帧大小、恰好缺少或多出一整行的文件都被拒绝，120 次空检查不触发移图。真实管道和原生写入分别指定 200 和 192 像素最大宽度，按实际 DPI 和 16∶9 输入复算 BGRA 完整长度。关闭轨道与进程退出时一并核查源文件、两处暂存及已提交预览。
- `tools/test-thumbfast-lifecycle.py` 在六组退出场景后，按[轨道切换输入](samples/thumbfast-track.json)生成保留音轨的 8 秒片段。普通管道与原生写入分别检查 2、4、7 秒的预览，单独取消视频轨，要求子进程与旧预览都消失。恢复轨道后必须能交付不同的 5 秒画面。见[轨道切换参考](ref/thumbfast-track)。
- `tools/test-color-hdr-config.py` 使用便携 Python 和隔离配置，直接检查 PQ／HLG 在 CCD、CCD 加 RIFE 前后的 16 位静态色块，沿用最大绝对差 128 的限制，同时核对 1000 nit 默认峰值与 203 nit 映射白。模拟显示能力不会修改系统 HDR 开关。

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

- 固定输入为 `samples/color-depth-matrix.json`，参考输出为 `ref/color-depth-matrix`。参考共 123 行、14,777 字节，SHA-256 为 `09DF3CA6DFDDB1A590878643DE0C4D3A4FF297D3E9F34622AA8BDB23A2AB10D6`。
- 输入矩阵覆盖 YUV420／422／444 的 8／9／10／12／14／16-bit，常用深度的 full／limited，Rec.709、BT.2020、Display P3、DCI-P3、PQ 和 HLG。另覆盖 P010／P012／P016、P210／P212／P216、P410／P412／P416，以及 GBRP 8／9／10／12／14／16-bit。
- 每个源先用 FFV1 无损编码，再由 FFmpeg 按原像素格式回读并与固定帧逐字节比较；真实 mpv 同时核对 `pixelformat`、`component-depth`、`colorlevels`、矩阵、原色和传递函数。Pxxx 解码后会规范为同精度 planar YUV，GBRP8 会规范为 `bgr0`，更高精度 GBRP 保持 planar RGB，均以实际解码元数据固定。
- D3D11 读取 `rgba16hf` 交换链，覆盖 4:2:0、4:2:2、4:4:4 的 8／9／10／12／14／16-bit 及常用 full／limited。同一诊断进程随后切换到 `bgra8` 和 `rgb10_a2`，核对 8-bit 与 10-bit SDR 输出的量化码值。
- Vulkan 在 `target-colorspace-hint=yes` 下先读取上述三种采样格式的 FP16/scRGB，再切回 `rgb10a2` 核对 8／10／12／16-bit 的 10-bit SDR 输出。D3D11、Vulkan 的 HDR 路径继续由 HQ SDR、HQ/3FP 输出和 HLG FATE 覆盖。
- 8-bit 源的线性容差为 `0.008 + 0.002×数值`，更高位深为 `0.003 + 0.002×数值`。8-bit 交换链允许 1 个码阶，10-bit 输出的 8-bit 源样本允许 4 个码阶，其余 10-bit 样本允许 2 个码阶。
- 保留此前全范围色板构造方法和输入摘要，参考按实际整数解码。色度中点采用 `2^(n−1)`，不能直接取整段码值的均值。以上是通用兼容性检查，色度跨度另有下文的严格浮点检查。GPU 测试应在独立 Windows 桌面运行，不切换当前前台桌面。Frida 工具偶发在创建新 D3D11 上下文时停滞；本回归将 FP16、BGRA8 和 RGB10A2 集中到同一 D3D11 诊断进程，避免把诊断注入竞争误判为核心颜色回退。

## 浮点输入与 Main10 硬解交接

在独立 Windows 桌面用 `python -X utf8 tools/test-color-input-paths-fate.py --mpv <核心路径>` 运行。输入色块由 `samples/color-input-paths.json` 固定，规范化结果对照 `ref/color-input-paths`。空闲时先确认尚无视频输出，再挂载交换链读回并打开样本。此顺序也用于下方的位深矩阵、静态 HDR 和 HQ 输出检查，避免诊断工具在播放器启动时与系统库加载相互干扰。

- FFV1 v4 以实验编码选项承载 `gbrpf32le`。测试核对首帧回读字节、mpv 的 32-bit 解码属性，以及 D3D11 和 Vulkan FP16/scRGB 交换链上的三档近黑顺序和 sRGB 转换误差。
- 另用固定的 16 组全范围 YCbCr 整数生成无损 Main10。软解和硬解都与独立矩阵参考比较，单个通道预算与浮点输入相同。加 `--trace-planes` 复测 HQ 下的全范围、限幅与两种色度重建。双线性不应增加中间写回，Spline36 纵向结果以 RG32F 保留，按对应整数平面的归一化值核对。见[色度重建参考](ref/chroma-planes)。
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

用 `python -B -X utf8 tools/test-hq-3fp-static-hdr-fate.py --filter-peaks` 单独复查缺失母版信息的问题。固定灰阶的两个样本分别没有母版值和真实标注 10000 nit，不能用数值大小猜测二者。真实 1000 nit、MaxCLL 400 nit 和显式覆盖 400 nit 分别校验来源。暂停时在加载前预约第一次呈现，正常播放在源时间超过三帧后再读回，中间不改显示配置。两次核对整张交换链的有效字节。

另测 `pq-420-downscale`。将 MaxCLL 400 的固定色块以最近邻扩展为 1024×1024 的 HEVC Main 10 4:2:0 输入，用线性 Catmull-Rom 缩至 256×256。均匀色块中心复用 `pq-cll-400` 的 3FP 参考输出。本项只检查缩放后的色块亮度和颜色，不比较边缘滤波。

```powershell
python -X utf8 tools/test-hq-3fp-static-hdr-fate.py --mpv <候选核心路径>
```

- 固定样本为 `samples/hq-3fp-static-hdr.json` 的 10 位 BT.2020 灰阶与彩色色块。HEVC 样本覆盖 PQ 的 MaxCLL 97、400、缺失，以及 HLG。生成后回读整数平面，与原始样本逐字节比较。
- `ref/hq-3fp-static-hdr` 的 `pq-cll-*`、`hlg` 和 `system-white-120` 来自 FFF.Player 2026.11.25 内嵌的原版 `FFF.Native.dll`，通过原生 D3D11 呈现及 `FFF3FP_ReadVideoPixel` 在手动映射目标 80／120 nit 下取得。`mapping-203-*` 由固定上游 3FP 数学公式独立计算。用同一公式分别重算 80 和 120 nit 时，各自与原版 DLL 同档参考相差不超过 1 个 10 位码。
- 两个后端均通过生产 Lua 路由，在经典 SDR 目标下验证默认映射目标 203 nit，并覆盖系统 SDR 白位报告 80、120 及查询缺失回退 80。手动覆盖 80／120 nit 继续逐项对照原版 DLL。比较 RGB10A2 交换链的色块中心，允许每通道最多 2 个 10 位码阶。使用 `tmp/modernization/hq-3fp-static-hdr-fate/actual.json` 查看逐样本最大误差。

## HQ 广色域 SDR 的整数和浮点交接

`python -B -X utf8 tools/test-full-range-midpoint.py` 读取[固定整数输入](samples/full-range-chroma.json)，按 [H.273 式 30～32 和 36～38](https://www.itu.int/rec/dologin_pub.asp?id=T-REC-H.273-202407-I%21%21PDF-E&lang=e&type=items#page=18)独立计算 YCbCr。全范围色度为 `(C − 2^(n−1)) / (2^n − 1)`，限幅分母为 `224 × 2^(n−8)`。固定 BT.709 原色和 sRGB 传递，只切换矩阵、位深与范围。显式覆盖两个色度端点和中点相邻码。D3D11 与 Vulkan 分别核对三个源平面、保留越界分量的 RGBA32F 缓存和钳位后的 RGB10。浮点误差不超过 0.000002，舍入误差不超过半码加一次 FP32 乘法预算。对照 [48 行独立参考](ref/full-range-chroma)。此入口取代旧版有意断言 10／12 位中点偏移的历史诊断。

`luajit tools/test-color-state.lua` 按 [ICC 切屏和换片序列](samples/icc-handoff.lua)与[固定参考](ref/icc-handoff)检查十种状态。用 `python -B -X utf8 tools/test-color-preferences.py` 在隔离配置复核实际换片、系统配置关联变化、ACM 和跨启动恢复，要求未选 ICC 的屏幕不会被自动写入偏好。

`python -B -X utf8 tools/test-gamut-general.py --kind native-sdr` 走原生 HQ 配置。依赖与逐阶段 GPU 读回相同。以[样本定义](samples/hq-wide-sdr.json)和 [gamut-study-fixture.py](../gamut-study-fixture.py) 生成全范围 BT.2020、sRGB 传递、16 位 4:4:4 夹具。FFmpeg 无损往返后核对原始平面的 SHA-256，再按源与目标的 xy 原色、D65 白点和 sRGB 分段传递函数独立计算 1646 个色块的线性参考。

经典 SDR 在目标边界裁切并编码到 RGB10。量化前的 FP32 与独立参考比较，量化后再核对 RGB10 半码，合成误差也须达标。ACM 的 scRGB 使用线性值，每个分量按所在量级的 FP16 间隔加矩阵运算误差核对。超出 BT.709 单位立方体 0.001 以上的 832 块应保留负值或大于 1 的值。两种输出都要通过 257 级灰阶单调性和源平面逐字节校验。[固定输出](ref/hq-wide-sdr)涵盖 D3D11 与 Vulkan。诊断中的 ΔE00 仅表示应用端数值与数学目标的差异。

PQ 和 HLG 转 SDR 用 `python -B -X utf8 tools/test-gamut-general.py --kind native-hdr`。重新标记[同一套色码](samples/hq-wide-hdr.json)的传递函数，原始 16 位三平面摘要不变。每个输入在 D3D11／Vulkan 上分别核对普通 SDR、SDR ACM 和 203／200 nit 映射白。白位在启动前写入隔离配置，逐项确认实际生效，防止切换提示覆盖测试色块。要求真实源峰值报告为缺少母版时的 1000 nit，灰阶不逆转。普通 SDR 直接读 RGB10，ACM 在读回后按 sRGB 分段函数编码到同一比较标尺。每分量沿用 [3FP 原版色板](samples/hq-3fp-static-hdr.json)的 2 码上限，另检查连续颜色的 ΔE00。对应[16 行参考](ref/hq-wide-hdr)。

这里用双精度计算静态映射。用 BT.2020 和 BT.709 的 xy 原色、D65 和 HPE 推导两套锥体响应矩阵。令 PQ 峰值为 S，目标白为 W，膝点 K 为 (3W − S)／2。对大于 K 的强度 I，按两端函数值和斜率约束，映射到 W 的剩余距离为 `(W − K) × (max(S − I, 0) / (S − K))³`。当 I 下降时，色度包络 `I(3 − I)²` 的比值不小于强度比。因而可直接按强度比缩放三个 PQ 锥体分量，省去被测着色器的两次 IPT 矩阵变换。先在 [原版固定参考](ref/hq-3fp-static-hdr)的九组输入上核对该推导，再检查完整色板。旧 `--kind sdr`、`pq`、`hlg` 使用 2026 年 10 月的自适应映射模型，不能用来验收当前 3FP 静态曲线。

对显式 ICC 另用 `python -B -X utf8 tools/test-gamut-general.py --kind icc --production`，沿用 [CIEDE2000 的 34 对外部测试数据](https://hajim.rochester.edu/ece/sites/gsharma/ciede2000/)做算法自检。把作者页面的 `ciede2000testdata.txt` 放在项目 `tmp/modernization/gamut-general-20261012/` 下，测试不会更改系统 ICC。

### ICtCp 的传递特性和原色

`python -B -X utf8 tools/test-gamut-general.py --kind ictcp` 读取 [10 位 ICtCp 输入](samples/ictcp.json)，由 [H.273 的式 79～84](https://www.itu.int/rec/dologin_pub.asp?id=T-REC-H.273-202407-I%21%21PDF-E&lang=e&type=items#page=20)和 [BT.2100 表 7](https://www.itu.int/dms_pubrec/itu-r/rec/bt/R-REC-BT.2100-3-202502-I%21%21PDF-E.pdf#page=10)独立求解。矩阵编号都是 14，传递标记 18 使用 HLG 系数。先由 I、Ct、Cp 还原非线性锥体信号。PQ 逐分量解码到显示光，再转 BT.2020 RGB。HLG 先逆光电转换再转线性 RGB，按亮度施加系统伽马 1.2。全范围色度中点 512，跨度 1023。限幅色度跨度 896。

[64 行光度参考](ref/ictcp-light.csv)以 54 位十进制有效数字按行列式计算两次线性方程组，结果保留小数点后 10 位。每次测试先用双精度矩阵求逆复核至 1e−8 nit，再计算最终画面。四组各有 4 个灰阶和 12 个彩色样本，均有 3 个色块在线性 BT.709 中出现负分量。

FFV1 4:4:4 走 MKV 标签，HEVC Main10 4:2:0 同时含码流标签。两类交替省略原色。先以 FFmpeg 回读无损帧，再逐行核对 GPU 源平面。D3D11VA 按[实际 P010 视图](https://learn.microsoft.com/en-us/windows/win32/api/dxgiformat/ne-dxgiformat-dxgi_format)对应的数组切片和字节行距读取 Y 与 UV，Vulkan 复核硬解回传后的两平面。不能以软件回退通过硬解项。两后端检查普通 SDR、空滤镜往返、SDR ACM 和模拟 HDR 下的 scRGB。SDR 沿用每分量 2 个 RGB10 码和 ΔE00 ≤ 1 的上限，HDR 沿用线性参考的 `0.00125 + 0.002 × |参考值|`，同时核对负分量。对照 [40 行参考](ref/ictcp)。

标签复测使用 `python -B -X utf8 tools/test-color-input-paths-fate.py --ictcp-tags`。通过同一核心的 mpv.com 和 `--vo=null` 检查容器合并、滤镜返回以及手动指定原色、矩阵和传递特性的结果。见 [26 行标签参考](ref/ictcp-tags)。

定位复测使用 `python -B -X utf8 tools/test-gpu-readback-invariance.py --ictcp-seek`。两种后端均用无损 HEVC，覆盖 PQ 和 HLG 两种范围的硬解 HDR，以及限幅 PQ 软解转 SDR。每组按[预设帧号](samples/ictcp.json)往返定位 16 次，首先在未挂读回的进程中核对播放状态与日志，再创建只读交换链的实例。第三个进程沿用同一设备和命令池，每次定位都在当前帧再次精确定位，读取中间纹理和交换链。序列反复经过第 43 帧（硬解）或第 11 帧（软解）。色板整段恒定，去掉行尾填充后，16 次交换链读回的全部 FP16 或 RGB10A2 字节均应相同，逐阶段读回也须在每个位置逐字节一致。参见[定位参考](ref/ictcp-seek)。

### 整数灰阶与 FP16 舍入

`python -B -X utf8 tools/test-gpu-pipeline-hdr.py --dense-gray` 在两个后端复用现有色板生成、逐阶段读回和缩小测试。[样例输入](samples/hq-dense-gray.json)给出 RGB16 的全部 65,536 个码值，以及限幅 YUV444P12 的 3,505 个合法亮度码，两个色度平面均为 2048。分别验证整数纹理、线性中间写回和 FP16 scRGB 交换链。12 位源另验证 RGB10 舍入和缩小前的 BT.1886 线性值。

[参考计数](ref/hq-dense-gray)从数学值计算。将输入按区间两端归一化为 `x`。当 `x ≤ 0.04045` 时，线性值为 `x / 12.92`，其余为 `((x + 0.055) / 1.055)^(12/5)`。枚举非负半精度编码 `0x0000…0x3c00`。向零取整时边界为下一个表示值，最近偶数取整时为两值中点。所有边界都能精确表示为 `2^-25` 的整数倍，幂函数段可取五次方后交叉相乘比较整数。两种舍入独立得到相同的不同值数量，分别为 10,871 和 3,491。逐点按不超过一个半精度间距加上 0.000002 的线性运算误差验收，另核对灰阶单调性、通道和后续写回。

### 颜色测试的 FFmpeg FATE 入口

在配置好的 FFmpeg FATE 构建目录里用 [color-pipeline.mak](color-pipeline.mak) 加载测试。`COLOR_ROOT` 指向项目根，`COLOR_EXE` 指向待测目录的 mpv.exe，`COLOR_PYTHON` 是具备上文读回依赖的 Python。由隔离桌面启动，七项串行运行，使用 `rawdiff`，逐行结果应与仓库参考一致。GPU 读回依赖放在项目 `tmp/modernization/vs105-instrument/deps`。Windows 的 MSYS2 下可用不含空格的项目路径别名。

```sh
make -j1 MAKEFILES="$COLOR_ROOT/tools/fate/color-pipeline.mak" \
  COLOR_ROOT="$COLOR_ROOT" COLOR_EXE="$COLOR_EXE" COLOR_PYTHON="$COLOR_PYTHON" \
  fate-full-range-chroma fate-hq-wide-sdr fate-hq-wide-hdr fate-ictcp fate-ictcp-seek fate-ictcp-tags fate-hq-dense-gray
```

## HQ 的高精度 ACM 与静态 HDR 直出

`python -B -X utf8 tools/test-hq-3fp-output-fate.py --routes sdr acm --names hdr10plus-sequence` 单独检查状态同步。三个场景的 MaxSCL 按样本中的 0.1 nit 单位还原，与每段实际渲染峰值和色彩状态逐次比较，输出选项和映射白须保持不变。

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

此项和下方的 HQ MaxCLL 测试显式关闭原生 3FP，独立验证 libplacebo 7.420 的样条路径。`spline_7420` 使用该版本的拐点自适应系数 0.3 和肩部系数 0.15，以端点和斜率约束解出两段样条并保留高光直线段。保留既有线性容差。3FP 的 203 nit 下限和原生输出另按上面的固定样本验证。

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
- 真实播放启用 `lavfi=[minterpolate=fps=48:mi_mode=blend]` 时，原位追赶必须退出。同一个 24 fps 源模拟每秒只解出 16 帧，插帧启用期间 3 秒内保持 4 线程。撤销插帧后按完整新窗口升至 8 线程，含起播共打开解码器两次。
- 两个输出后端均测试 AV1、H.264、HEVC、MPEG-2 和 VP9。真实 mpv 检查暂停画面原位切换、解码器打开次数、视频及字幕轨、时间戳、换片／重启、用户指定选项、无音轨、HQ／标准切换和左上角提示的独立清除。VP9 保持全帧，仅同步监测。用 [固定传感输入](samples/overload-playback.lua) 驱动过载窗口，解码、线程升档、用户定位和恢复仍由 mpv 执行。
- 同一组编码还要按 `thread_update` 单独验证持续播放中的 4 → 8 线程升档。开启 `strict=normal`，等待首帧真正呈现和起播定位结束后模拟供帧不足。含起播共打开解码器两次，升档后播放位置继续推进。音视频及两条字幕的选择、硬解偏好、倍速和解码器选项均应保持，只有 libdav1d 需要同时调整帧深。
- AV1 硬解专项使用 [固定片源与时间戳](samples/overload.json)、[逐帧参考](ref/overload-av1-mpv) 和 [追赶参考](ref/overload-av1-catchup)。D3D11VA 在 D3D11 上直接输出，在 Vulkan 上复制回传。三种播放方式分别核对全帧、起播指定 nonref 和暂停后原位切换。直出核对 GPU 格式和所有时间戳，回传还核对保留帧的 Y、UV 平面校验值。追赶时必须仅打开一次视频解码器，进入和退出各一次，不补救定位。能力取决于当前解码器和序列头。完整回归默认使用 [AV1 省帧参考](ref/overload-av1-nonref)，只有显式指定 `--av1-sync-only` 复验旧核时才用 [旧参考](ref/overload)。
- 软解以 8 段各 192 帧的固定样片交叉核验。由 FFmpeg 独立运行完整解码与 `-skip_frame noref`，每个保留时间戳的 Y、U、V 校验都须与完整解码一致。再将 mpv 原位往返后的实际输出逐帧与前两组对照，允许切换命令到达前排队的少量帧自然输出。MPEG-1／2 和 MPEG-4 Part 2 固定两张 B 帧，保留每三帧的锚点和尾帧。VP8 使用双时间层，`trace_headers` 显示每组从 0 计数的第 7 帧还会刷新黄金参考槽。VP9 保留全部输入。
- 一帧输出队列用例在暂停时依次检查 H.264 软解、硬解、软解、VP9 和 H.264。每个阶段连续读取实际解码方式与原位切换能力，确保缓存随解码器和片源切换。提示用例保留第一张截图，在两张连续重绘一致后比较 16 位 RGBA 全部分量，左上角之外不得改变，定时清除后全图必须恢复，关闭 OSD 后不应留下提示。
- 长片回归另用 `python -B -X utf8 tools/test-overload-fate.py --external op $OpVideo --external kaguya $KaguyaVideo --external wild $LgVideo`。原片由本机提供，按[文件摘要](samples/d3d11-av1-external.json)与[解码参数](samples/overload.json)核验，可加 `--hwdec no`、`--hwdec d3d11va` 或 `--hwdec d3d11va-copy` 单独检查一条适用路径。
- [整段 AV1 参考](ref/overload-av1-external)来自 FFmpeg `trace_headers` 的可见画面。只排除不刷新参考槽的普通可见帧，保留 `show_existing_frame`。按源时间基依次将整数 PTS 写成十进制文本，每项含末尾 LF，分别对完整与保留的时间戳序列计算 SHA-256。原位切换允许前 24 张内已进队列的画面照常交付，不能漏掉任何应保留帧。软解和回传硬解逐时间戳比较平面校验值，直接硬解仅核对时间戳。三次运行都禁用 VO 丢帧，此项不计入正常速度性能。
- 自然过载的性能对照单独使用 `tools/benchmark-overload-catchup.py`。`--full-config --native-budget` 保留日常配置和线程预算；30 秒后的 0.25 倍速段验证默认保持，传入 `--auto-recover` 则验证可选恢复，不计入正常速度性能统计。

单独验证 AV1 时可只运行受影响的一项。输入为 320×180、24 fps 的 8 秒 AV1 和 FLAC，固定编码参数见 [样本生成入口](../test-overload-fate.py)。已备好样本时加 `--av1-sample`。两条命令均在隐藏桌面运行，结果写入项目 `tmp/modernization/`。

```powershell
python -B -X utf8 tools/test-overload-fate.py --av1-hardware
python -B -X utf8 tools/test-overload-fate.py --av1-catchup
```

时序头分支使用同一样本，保留视频载荷和音轨，仅由 FFmpeg 写入时基、固定帧间隔及时间分隔单元。帧头中每个 `show_existing_frame` 都应保留。普通可见 INTER 帧中恰有三张不更新参考槽，对应 1958、5958、7958 毫秒。两种序列头共用同一参考。

```powershell
$Out = 'tmp/modernization/overload-fate'
& ./runtimes/ffmpeg/ffmpeg.exe -hide_banner -loglevel error -y -i "$Out/av1.mkv" -map 0 -c copy -bsf:v 'av1_metadata=tick_rate=24000/1:num_ticks_per_picture=1000:td=insert' "$Out/av1-timed.mkv"
if ($LASTEXITCODE) { throw '生成 AV1 时序变体失败' }
python -B -X utf8 tools/test-overload-fate.py --av1-hardware --av1-sample "$Out/av1-timed.mkv"
```

也可由 FFmpeg 的 `MAKEFILES` 引入 [overload.mak](overload.mak)，将 `OVERLOAD_ROOT` 设为本项目路径，可选 `OVERLOAD_PYTHON` 与 `OVERLOAD_AV1_SAMPLE`。用 `-j1` 串行运行 `fate-overload-av1-mpv`、`fate-overload-av1-catchup`，分别按 `rawdiff` 比较两行输出。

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

## D3D11 高帧率窗口呈现

`python -B -X utf8 tools/test-playback-preferences.py --mpv ./mpv.exe` 按[呈现方式输入](samples/d3d11-presentation.json)核对[手写参考](ref/d3d11-presentation)。检查默认兼容、四项菜单名称及勾选、重启、文件局部值、命令行覆盖和其他字段保留。旧核心应隐藏相应入口。实际接口由 [D3D11 读回工具](../gpu-readback.js)跟踪原窗口交换链、合成交换链或 IPresentationManager 设置的纹理。图像对照和不带读回的呈现记录分开采集，详见[桌面验证](../../docs/modernization/D3D11硬件独立翻转-20261226.md)。

`pwsh -NoProfile -File tools/fate/finish/health/run-fate.ps1` 中的 `d3d11-pacing` 用[固定状态序列](finish/health/samples/d3d11-pacing.lua)和[手写参考](finish/health/ref/d3d11-pacing)逐项比较提交间隔写入及最终值。覆盖同卡竞争、焦点交接、窗口与刷新率变化、滤镜、手动值、写入失败、掉帧回退和换片清理。参考约定来自策略的作用域与所有权，性能和像素检查另见[桌面实测](../../docs/modernization/D3D11窗口呈现与桌面合成-20261226.md)。

## 3FP 软解线程梯子

`luajit tools/test-decode-performance.lua` 按[滤镜负载](samples/decode-filter-load.lua)和[参考结果](ref/decode-filter-load)区分普通降噪、本包的 `quality-memc` 滤镜、独立 RIFE 和 minterpolate。启用这些倍帧滤镜时下游取帧速度不能代表解码上限，不改变已选线程，不重载模型。禁用或移除插帧后重新积累样本，不影响用户明确指定的线程数。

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
    fate-sub-cache-sup fate-sub-cache-files fate-sub-cache-disc fate-sub-cache-limits fate-sub-cache-network \
    fate-sub-cache-settings
```

- `fate-sub-cache-sup` 用生成的 `video.mkv` 与外挂 `A.sup`，从 9 秒起播，在开启和关闭可定位缓存时各检查 9 个位置。首条 0.5 秒起，第二条 8 秒起，以后每 7 秒一条，持续 6 秒。通过窗口白块检查字幕起点、清屏间隙、跨显示集跳转、片尾与回拖，对照[固定参考](ref/sub-cache-sup)。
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

`--steady` 对内容固定的输入连续读回四个不同时间戳。参考来自常规传输的同一画面，后续三帧须继续满足 [时间稳定性参考](ref/d3d11va-steady)，各分量逐位一致，输出信令保持不变。HQ 与 CB1 的动态杜比样例在直采、软解和回传时均对照各自全部 8、16、24 或 78 帧，确认映射、实际传输路径和每帧摘要。包含全范围 P5、L2、画幅、SDR ACM 及 HDR 桌面强制 SDR。其他时变样例比较首帧，运动序列另用 `--sequence`。软解和回传分别追加 `--software`、`--copyback`，关闭加速的控制组用 `--mode no`。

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
- 对照 [AV1 实片](samples/d3d11-av1-external.json)时，`--external op $OpVideo --external wild $LgVideo --mode default` 会在参考进程关闭直采，在候选进程使用默认路径。先让两边加载同一份核心，按[零像素差参考](ref/d3d11-av1-external)判断传输是否等价。另传 `--reference-mpv $OldMpv` 可以测量色彩算法随版本的变化。结果中 `pixels` 统计所有原始分量有差异的像素，包含透明度。若存在差异，另给出整幅 RGB 的 `max_abs` 和 `mean_abs`，`linear` 表示线性光，`rgb10` 表示拆分 RGB10A2 后的 10 位码。跨版本的差异仍按同一参考报告失败，不能用它替换同版的通过条件。
- [暂停切换](samples/d3d11va-switch.json) 以[固定路径](ref/d3d11va-switch)检查同帧重映射。[连续切换](samples/d3d11-stream-switch.json) 的[参考](ref/d3d11-stream-switch)每行按帧号、正向上传、正向硬解、反向上传、反向硬解排列。计时路径和视图作独立校验，切换发生的第一帧也参与像素比较。另以[硬解每帧的映射参考](ref/d3d11va-live-views)核对全部 12 帧。样例从 0 计数，第 3 和第 8 帧的直接视图或复制操作必须立即符合新设置。
- 故障验证仅在生产补丁应用完毕后的独立测试源码树中追加 [硬解视图失败](samples/d3d11va-failure.patch) 和 [动态上传失败](samples/d3d11-stream-failure.patch)，分别在 mpv 与 libplacebo 应用，使用 `--fault`、`--fault --software` 和 `--fault --copyback`。另从生产源码单独追加 [未验证设备](samples/d3d11-unverified.patch) 后跑 `--fallback`。故障构建和模拟驱动构建不得投入实际播放。
- 交换链故障在已应用生产补丁的 libplacebo 上额外应用[故障注入补丁](samples/d3d11-output-failure.patch)。单独构建后用 `--output-fault --mode default` 对照未注入的参考核心。[固定窗口与输入](samples/d3d11-output-failure.json)分别模拟无法调整格式、无法设置颜色和颜色失败后无法回滚格式。前两项应保留 RGB10A2 与 sRGB。第三项在颜色与格式不匹配期间应无新提交。解除故障后，首次恢复均须满足[参考输出](ref/d3d11-output-failure)，同时逐位核对有效像素和 HDR 信令。测试补丁不得加入正式编译清单。
- 计时故障单独在已应用生产补丁的 mpv 和 libplacebo 上追加 [mpv 计时样本](samples/d3d11-timer-mpv.patch) 和 [libplacebo 计时样本](samples/d3d11-timer-libplacebo.patch)，运行 `--timer-fault`。以 1 MHz 下的 1000→999、1000→2000 交替输入验证两条路径，[有效结果](ref/d3d11-timer)均应为 1,000,000 纳秒。
- [开关偏好](samples/playback-transfer.json) 由 `tools/test-playback-preferences.py --mpv <mpv.exe>` 检查[重启与命令行覆盖](ref/playback-transfer)。`tools/test-desktop-playback-fate.py --cases decode-change` 交叉核验详细状态、实际传输方式以及软解请求数、上限和可用逻辑处理器数。硬解时不显示软解线程。`tools/test-color-state.lua` 用[单精度输入](samples/color-float32.lua)和[写入次数](ref/color-float32)验证相同值不重复写入，相邻值仍可更新。另用 [HDR 桌面的 SDR 输入](samples/hdr-desktop-sdr.lua)核对标准和 HQ 的自动校正、关闭校正及返回 SDR 桌面后的[实际设置和提示](ref/hdr-desktop-sdr)。
- [桌面场景](finish/desktop/samples/scenarios.json) 中，`hdr`、`color-transition`、`pipeline-contrast-carry`、`split-clear-ownership` 采用 Vulkan。同名加 `-d3d11` 的用例使用相同样片和[参考输出](finish/desktop/ref/scenarios)，在 D3D11 上验证切换、暂停位置、对比度和外部滤镜保留行为。可按后端逐个运行，例如 `python -B -X utf8 tools/test-desktop-playback-fate.py 2 --cases pipeline-contrast-carry-d3d11`。播放器必须实际使用样例指定的后端。
