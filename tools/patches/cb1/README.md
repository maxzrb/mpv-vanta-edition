# Vanta CB1 Windows 合并构建

根目录 `mpv.exe` 同时支持标准、CB1 杜比视界和 HQ 高色准。在「画面 → 色彩」中选择相应模式，沿用色彩模式偏好。已配对的双轨杜比视界 MP4 可从隐藏的增强层补充主轨缺失的 DV 配置。

选中 CB1 后，杜比视界在已开启 Windows HDR 的受支持显示器上尝试 BT.2020/PQ，否则使用 BT.709、Gamma 2.4、100 nit 的 SDR 参考输出。普通片源使用标准模式。色彩状态区分所选目标和渲染器上报的实际映射。CB1 生效时保留旧静态杜比视界偏好，退出 CB1 时恢复该偏好的作用。

当前动态版按 `tools/core-build/manifest.json` 的顺序应用补丁。`mpv-cb1-public-metadata.patch` 在播放器内处理扩展元数据，使用 FFmpeg 公共接口。升级 Shared 运行库后应复测 CM2.9、CM4.0 的 SDR 和 HDR10 输出。

### 当前动态版的帧处理

`mpv-cb1-frame.patch` 与 `libplacebo-cb1-frame.patch` 配套构建。后续的 `mpv-cb1-hdr10-fel.patch` 和 `libplacebo-cb1-hdr10-fel.patch` 需要一起应用，具体顺序以构建清单为准。播放器检查当帧元数据，渲染库负责浮点映射、采样和输出。两个补丁更改了内部结构，必须使用同次构建的头文件和静态库。

- SDR 的两档参考白为 100 nit／Gamma 2.4 与 200 nit／Gamma 2.2。自动黑位使用参考黑，手动黑位与实际白位配对。色调表至少 4096 项、FP32，沿用当前色域表精度。不能线性过滤 FP32 查找表时，报告 `cb1-fallback=fp32-lut`。
- `--cb1-sdr-white=auto|100|200` 将 CB1 参考档和 Windows 的交接编码分开。默认 `auto` 仍按显式 Gamma 2.4／2.2 分档。管理器在 SDR ACM 或 HDR 桌面强制 SDR 时指定参考档，末端分别输出线性 FP16 或 sRGB。真实 HDR 浮点输出和 HDR10 不使用这项映射。
- `--cb1-sdr-trims=yes` 在存在适用 L2 锚点时按 PQ 位置取当前帧调色值。缺失、中性、冲突或只有更亮的锚点时跳过。附加调色避开 L5 画幅以外的字幕，并在近黑处渐入。可独立关闭。SDR 不把 L8 的存在当成已应用，空间细节控制尚未实现。
- `--cb1-stability=yes` 默认启用，CB1 与 HQ 默认杜比转 SDR 共用此项。分析和正片共用可见区域直采条件，切换引擎、画幅、源尺寸或同时间戳的请求改变时重置历史。关掉保护只跳过网格和亮度限速。切镜后使用当帧曲线，L2 与 L5 不跨帧借用。
- `dovi-frame-mixing.patch` 在有 RPU 的 CB1／TV-led 请求上保留原帧，用户的插值设置会在退出后继续生效。真正需要混帧、混入视频的字幕、ICC 或自定义 LUT 仍走兼容渲染。叠层字幕单独合成。
- 查看 `video-target-params` 中的 `cb1-mapping`、`cb1-fallback`、`cb1-rpu-source`、`cb1-sdr-l2-applied`、`cb1-l8-present` 和 `cb1-l8-applied`。`dovi-stability` 的 `hq` 或 `cb1` 表示参与亮度分析的路径，仅在画面与曲线同时满足条件时才会限速。逐帧验证入口与参考来源见 [FATE](../../fate/README.md#cb1-镜头内亮度稳定性)。

### HDR10 暗部、场景调色与双层解码

- [mpv 补丁](mpv-cb1-hdr10-fel.patch)在 CM4 有效画幅内应用 L8。正负偏移在黑位和峰值处归零，高光增益随可用空间收敛。明确切镜且亮度调色指令已经变化时立即重建历史。同一镜头内单独跳动的 L1 继续受保护。播放器的中性灰探针同步计算这些变化。
- [libplacebo 补丁](libplacebo-cb1-hdr10-fel.patch)在显式 HDR10 曲线前平滑连接目标黑位，自动黑位和手动黑位共用同一套计算。L5 只限定附加的 L8 调整，画幅外的图文仍参与基础色调映射。CB1 与按片源色彩处理的叠层字幕各自缓存映射表。
- MPEG-TS 的 0x1FFF 填充 PID 不参与选轨。单轨双层分离保留文件位置，复用有引用计数的原包载荷。基础层队列先满时仍等待同时间戳的增强层，已过期的增强层及时丢弃。独立双轨保留原队列回退。
- D3D11VA 采用现有设备与格式检查。两层分别按可见尺寸计算亮度、色度范围，支持双线性和 Spline36。用户关闭零复制、启用去色带或自定义钩子时仍走复制路径。检查 `vo-passes` 的 `fresh` 列表，`map frame (hwdec)` 和 `map EL (hwdec)` 的 `[D3D11VA direct]` 只标记实际直采。合成状态以 `enhancement layer` 渲染记录为准。
- 回归输入、独立推导和双层逐帧对照见 [FATE](../../fate/README.md#cb1-hdr10-与双层播放)。

## 旧静态构建记录

| 组件 | 已验证的源码及补丁顺序 |
| --- | --- |
| mpv | `1eab28e7b5adab874dbe3dc5bb3883ec34be3d94`，先应用 Vanta v1.6.10 的 `tools/patches/mpv/hq-3fp-static-hdr.patch`，再应用 `mpv-cb1.patch` |
| libplacebo | `c2cf6e7`，先应用 Vanta v1.6.10 的 `tools/patches/libplacebo/hq-3fp-static-hdr.patch`，再应用 `libplacebo-cb1.patch` |
| FFmpeg 9.1 | `94cafa1805620244885192f3d9d020e2a425099d`，依次应用 Vanta v1.6.10 的 `av1-nonref.patch`、本目录的 `ffmpeg-9.1-dovi-ext-block.patch`、`ffmpeg-9900-02-libavutil__dovi_meta.h.patch` 和 `ffmpeg-9900-03-source-dovi-raw.patch`。用 `--extra-version=94cafa1805-vanta-av1-nonref` 标记实际具备的 AV1 补丁 |
| FFmpeg 9.0 上轮实验 | CB1 锁定的 `ffmpeg-9.0.tar.xz`，SHA-256 为 `7f607a00dd0d28a729d5a4811205812eef01cf6ef6155025febb6f36a9062d52`，按文件名顺序应用三个 `ffmpeg-9900-*.patch` |

用同一套重新编译的 libplacebo 和 FFmpeg 头文件及库构建 mpv。启用 FFmpeg `dovi_split` 以支持单轨双层 FEL。Windows 核心使用 MSYS2 UCRT64、Meson、Ninja、shaderc 及 zimg，编译 D3D11、OpenGL 和 Vulkan。CB1 菜单使用 D3D11。AMD Windows OpenGL 使用同步上传以避免本机驱动崩溃。静态链接的 libplacebo 需要链接 `libstdc++`。源码树保留原有 SPDX 和许可证。移植使用 CB1 源码中的映射计划、元数据解析及 PQ 曲线。 [CroqueMr CB1 R1.2.0](https://github.com/CroqueMr/libreelec-CB1/tree/R1.2.0/CB1)

- 在 `--no-config` 的隔离测试中，`--cb1-hdr10=yes` 在 BT.2020/PQ 目标下使用动态亮度曲线及适用的 L2 亮度调节。以目标色彩设置提供峰值和黑位，现阶段使用 Vanta 的杜比视界重建与色域映射。HDR10 Expert 在目标线性 RGB 上按当前帧的创作元数据调整色度和饱和度，再进行 PQ 编码。可解析的 L8 按目标峰值选择或插值；空间细节控制仍待验证。Windows RGB10 整数目标在范围编码后执行一次 Expert 取整，全范围和有限范围的黑位码分别为 0 和 64。
- `--cb1-sdr=yes` 在 BT.709 Gamma 2.4 或 Gamma 2.2 目标下使用 CB1 的 100 nit 或 200 nit 参考值以及解码帧的杜比视界元数据。采用 libplacebo 的 SDR 映射和 FP32 中间渲染路径。当前覆盖常规单帧播放和窗口截图。
- 旧静态版在混帧、把字幕混进视频、使用自定义 LUT 或 ICC 时使用 Vanta 标准渲染。关闭增强层画面仍保留同帧可用的动态元数据。基础层和增强层均无本帧 RPU 时回退。普通叠层字幕仍走输出合成。
- 本机构建的 JPEG XL 依赖 `libhwy.dll` 及三个配套 GCC 运行库。HDR 实屏色准、HDMI TV-led 及长期 4K FEL 性能仍待验证。

CB1 防跳变的 `mpv-cb1-stability.patch` 另在 `mpv-cb1.patch` 之后应用。开关为 `--cb1-stability=yes|no`，默认 yes；关闭后完全跳过采样与曲线改写。它只在本帧原始曲线突变、画面亮度与色度结构近似不变且预测映射变化超过阈值时启动限速；正常帧不修改渲染参数。固定回归见 `tools/fate/cb1-stability.mak`。

本机重建和安装验证记录位于 `tmp/cb1/merged-verification`。TV-led 原型证据位于 `tmp/cb1/verified-tvled-packets.log`。TV-led 日志覆盖真实 RPU 序列化和 D3D11 纹理读回，后续仍需把封包接进交换链并在 HDMI 实机上检查模式切换。
