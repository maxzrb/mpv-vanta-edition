# AV3A 独立解码覆盖层

本目录提供 AV3A（Audio Vivid）的独立解码运行库、mpv 核心接入补丁、固定 FATE 输入与参考输出。共享 FFmpeg 不需要添加解码器或解复用器。

## 交付文件

| 路径 | 用途 |
| --- | --- |
| `mpv/av3a-core.patch` | 基于共享 `mpv-port` 源码的统一补丁 |
| `runtime/` | 独立运行库 Rust 源码与 Cargo 清单 |
| `vendor/avs3a/` | MIT 许可的 `avs3a-rust` 源码与模型资源 |
| `vendor/omniphony/` | GPLv3 `renderer` 及依赖 crate，内嵌 ISC 许可的实测 SAF KEMAR HRIR |
| `av3a_runtime.h` | 运行库 C ABI 声明 |
| `av3a_common.h`、`av3a_common.c` | AV3A 帧头解析与声道布局映射 |
| `ad_av3a.c` | mpv 音频解码器，动态加载独立运行库 |
| `demux_av3a.c` | 裸 `.av3a` 解复用器 |
| `build-runtime.ps1` | 构建 `av3a_decoder.dll` 并输出 SHA-256 |
| `fate/` | 固定 `.av3a`、MP4、TS 输入、可信参考 WAV/PCM、参考文本与 FATE 规则 |
| `portable_config/scripts/av3a.lua` | 生产内容选择脚本 |

## 核心补丁接入

补丁基线为只读目录 `tmp/ffmpeg-runtime-check/dynamic/sources/mpv-port`。补丁只包含 AV3A 所需的修改，不包含工作副本中其他覆盖层的实验性变更。

在维护者准备合并的 mpv 源码树中执行：

```powershell
chcp 65001 > $null
git apply --check tools/core-build/overlays/av3a/mpv/av3a-core.patch
git apply tools/core-build/overlays/av3a/mpv/av3a-core.patch
```

补丁 SHA-256：

```text
ABD4216EE4E36F9B50D33614CBB9306230862E28F0E025E14B08E9D1BD271B7E
```

补丁修改 8 个已有文件并新增 5 个核心源文件：

- `meson.build` 加入 `ad_av3a.c`、`av3a_common.c`、`demux_av3a.c`。
- `options/options.h` 与 `options/options.c` 注册 `ad-av3a` 选项组。
- `filters/f_decoder_wrapper.h` 声明 `ad_av3a` 与 `ADCTRL_GET_AUDIO_AV3A_INFO`。
- `filters/f_decoder_wrapper.c` 注册并选择 `ad_av3a`，覆盖 `av3a`、`avs3a` 和兼容 codec 名称。
- `demux/demux.c` 注册原生 `av3a` 解复用器。
- `demux/demux_lavf.c` 接管 MP4、TS 等由 FFmpeg 解复用的 AV3A 轨。识别码为 `av3a` 标签和 `0xd5` 标签，轨道转交 mpv 的 `av3a` 音频解码链。
- `player/command.c` 增加 `audio-av3a-content-info` 只读属性，并在 `MPV_EVENT_AUDIO_RECONFIG` 时通知订阅者。
- 新增 `audio/decode/ad_av3a.c`、`audio/decode/av3a_common.c`、`audio/decode/av3a_common.h`、`audio/decode/av3a_runtime.h`、`demux/demux_av3a.c`。

核心构建只增加对 `libavcodec`、`libavutil` 现有头文件的编译依赖。解码运行库不参与链接，构建时不需要安装 Rust 工具链。运行时通过 `LoadLibraryExW` 从固定路径加载 `<mpv.exe 所在目录>/runtimes/av3a/av3a_decoder.dll`，搜索范围限制为 DLL 自身目录和 `System32`。

## 独立运行库构建与部署

运行库以 Rust GNU 目标构建，由本地 UCRT64 gcc 链接。仓库内不提交大型 DLL，构建产物放入 `tmp/`，集成时复制 DLL：

```powershell
chcp 65001 > $null
pwsh -NoProfile -File tools/core-build/overlays/av3a/build-runtime.ps1 `
  -OutputDir tmp/av9/av3/runtime-out `
  -GccBin tmp/ffmpeg-runtime-check/max-src/tmp/mabs/msys64/ucrt64/bin `
  -TargetDir tmp/av9/av3/cargo-target

New-Item -ItemType Directory -Force -Path <打包目录>/runtimes/av3a | Out-Null
Copy-Item -LiteralPath tmp/av9/av3/runtime-out/av3a_decoder.dll `
  -Destination <打包目录>/runtimes/av3a/av3a_decoder.dll -Force
```

脚本在标准输出打印 DLL 的 SHA-256。部署布局必须保持 `runtimes/av3a/av3a_decoder.dll` 与 `mpv.exe` 的相对位置。

## 运行时接口

mpv 选项：

| 选项 | 默认值 | 说明 |
| --- | --- | --- |
| `--ad-av3a-render=native` | `native` | 输出解码器运输 PCM，保留原始声道布局 |
| `--ad-av3a-render=speakers` | 可选 | 7.1.4 声道床直接输出 12 声道扬声器 PCM，布局与运输层一致 |
| `--ad-av3a-render=binaural` | 可选 | 通过内嵌实测 SAF KEMAR HRIR、ITD、ILD 与 LFE 等功率直通渲染真实双耳立体声 |
| `--ad-av3a-content=<ID>` | `-1` | `-1` 保留全部内容。`0..255` 按静态内容表筛选对象，适合通过 `file-local-options/ad-av3a-content` 按文件设置 |

mpv 属性 `audio-av3a-content-info` 返回运行库发布的 UTF-8 JSON。字段含义：

| 字段 | 说明 |
| --- | --- |
| `version` | 协议版本，当前为 `1` |
| `status` | `ok`、`no-metadata` 或 `unsupported` |
| `render` | 当前实际渲染模式：`native`、`binaural` 或 `speakers` |
| `render_modes` | 当前声道布局支持的渲染模式。固定 7.1.4 样例为 `native,binaural,speakers` |
| `speaker_layout` | 声道床布局，固定 7.1.4 样例为 `7.1.4` |
| `content_in_native` | 当前输出是否为原生运输 PCM，双耳与扬声器渲染时为 `false` |
| `selected` | 当前内容 ID，`-1` 表示全部 |
| `applied` | 是否已实际按内容 ID 过滤对象声道 |
| `contents` | 静态元数据中的内容列表，每项含 `id` 与 `objects` |
| `objects` | 静态元数据中的对象列表，每项含 `id` 与可选的 `name` |

运行库导出 10 个 `av3a_runtime_*` C ABI 符号，ABI 版本为 `0x00010000`。核心负责增量分帧、PCM 队列、复位、结尾完整性检查与错误隔离。

## 候选脚本

`portable_config/scripts/av3a.lua` 监听 `audio-av3a-content-info`、选中音轨和音频参数变化，向 uosc 发送现有 `open-menu` / `update-menu` 协议。菜单类型为 `av3a`，每项显式指定单选图标，因此不要求修改候选 uosc 的类型白名单。

脚本消息和可选无默认按键绑定：

| 入口 | 说明 |
| --- | --- |
| `script-message-to av3a av3a-menu` 或 `script-binding av3a/av3a-menu` | 打开内容选择菜单 |
| `script-message-to av3a av3a-select <ID>` | 写入 `file-local-options/ad-av3a-content`，范围 `-1..255` |
| `script-message-to av3a av3a-cycle` 或 `script-binding av3a/av3a-cycle` | 在全部内容和当前音轨可选内容间循环 |
| `script-message-to av3a av3a-render <native|binaural|speakers>` | 写入 `file-local-options/ad-av3a-render`，菜单可切换原生、双耳 HRTF 与 7.1.4 扬声器 |
| `script-message-to av3a av3a-cycle-render` 或 `script-binding av3a/av3a-cycle-render` | 在运行库当前支持的输出模式间循环 |
| `script-message-to av3a av3a-status` | 屏幕提示当前解码和内容状态 |
| `script-message-to av3a av3a-refresh` | 重新读取属性 |

脚本同时发布 `user-data/av3a`，字段包括 `supported`、`av3a`、`status`、`selected`、`applied`、`content_count`、`object_count`、`render` 和 `render_modes`。文件级选项修改会触发 `UPDATE_AD` 重建解码器并保留当前音轨。旧核心没有 `ad-av3a` 选项时，脚本进入只读降级状态。

## FATE 校验

`fate/av3a.mak` 提供七个真实 mpv 目标，全部使用固定输入和参考输出，不依赖独立测试应用：

| 目标 | 固定输入与参考 |
| --- | --- |
| `fate-av3a-raw` | `fate/samples/av3a-ref8.av3a` 解码 WAV 与 `fate/ref/av3a-ref8-yaoplayer.wav` 逐字节比较 |
| `fate-av3a-mp4` | `fate/samples/av3a-ref8.mp4` 经 lavf 接管后的 WAV 与同一参考比较 |
| `fate-av3a-ts` | `fate/samples/av3a-ref8.ts` 经 lavf 接管后的 WAV 与同一参考比较 |
| `fate-av3a-speakers` | `--ad-av3a-render=speakers` 的 12 声道 7.1.4 WAV 与 Yaoplayer 参考逐字节比较 |
| `fate-av3a-binaural` | `--ad-av3a-render=binaural` 的 2 声道 HRTF PCM16 与 `fate/ref/av3a-ref8-binaural-hrtf.pcm` 逐字节比较 |
| `fate-av3a-content-info` | 检查 `audio-av3a-content-info`、音频参数和默认选项，参考为 `fate/ref/av3a-content-info` |
| `fate-av3a-content-preselection` | 以 `--ad-av3a-content=3` 检查选中值传播，参考为 `fate/ref/av3a-content-preselection` |
| `fate-av3a-script` | 加载候选 `av3a.lua` 与 `fate/samples/av3a-script-driver.lua`，检查输出模式项、菜单、合法选择、越界拒绝、内容与模式切回，参考为 `fate/ref/av3a-script-menu` |

当前工作目录的共享 FFmpeg 构建包装 Makefile 指向不存在的 `/v/sources/ffmpeg`，因此验证使用 `tmp/av9/av3/fate-build` 隔离目录和现有预编译 FATE 工具。复跑命令：

```powershell
$msys = Resolve-Path tmp/ffmpeg-runtime-check/max-src/tmp/mabs/msys64
$env:PATH = "$msys\usr\bin;$msys\ucrt64\bin;$env:PATH"
& "$msys\usr\bin\make.exe" -C tmp/av9/av3/fate-build `
  -f ../../../../tools/core-build/overlays/av3a/fate/av3a.mak `
  -f ../../../ffmpeg-runtime-check/dynamic/sources/ffmpeg/Makefile `
  SRC_PATH=../../../ffmpeg-runtime-check/dynamic/sources/ffmpeg `
  AV3A_OVERLAY=../../../../tools/core-build/overlays/av3a `
  AV3A_MPV=../build/mpv-port/mpv.com `
  AV3A_WORK=../fate-run `
  AV3A_SCRIPT=../../../vanta-av/app/portable_config/scripts/av3a.lua `
  fate-av3a-raw fate-av3a-mp4 fate-av3a-ts fate-av3a-speakers fate-av3a-binaural `
  fate-av3a-content-info `
  fate-av3a-content-preselection fate-av3a-script
```

## 验证与已知边界

- 上游 `avs3a-rust` 库测试 166 项通过，计入命令行工具共 170 项通过。
- 运行库 release 测试 4 项通过，覆盖非法策略拒绝、原生解码、speakers 7.1.4 声道床以及 binaural 实测 HRTF 参考逐样本比较。
- 核心新增与修改文件通过 UCRT64 编译，隔离候选 `mpv.exe` 链接成功。
- 裸 `.av3a` 与 MP4 两条端到端路径均输出 12 声道、44100 Hz PCM16，WAV 大小 196,676 字节，SHA-256 均为 `87BE87BA66C5CDC9ADC0BF80B2604F8BD7E219D67ADFF6FCFDADEF86E421DD65`，与 Yaoplayer 参考逐字节一致，最大 PCM 偏差为 0 LSB。
- `speakers` 模式输出 12 声道 7.1.4 PCM，与可信 Yaoplayer WAV 逐字节一致。
- `binaural` 模式输出 2 声道 44100 Hz PCM16，原始 PCM 为 32,768 字节，SHA-256 为 `C92F7BDE1ECE575F84A168766E2690ABA5788A45D5D571730F0E804E855FEEE8`。参考 PCM 由原始上游 Omniphony 0.7.0 `renderer` crate 直接处理固定样片生成，候选运行库输出与上游参考逐字节一致。左右耳输出存在实测 HRIR 卷积产生的 ITD/ILD 差异，相关性和非零耳间差均单独核对。
- 内容属性、预选选项、候选脚本菜单、模式切换与选择链路均通过真实候选 mpv 的 FATE 目标，七份 `.rep` 报告退出码均为 0。
- `binaural` 支持 `mono`、`stereo`、`4.0`、`5.1`、`7.1`、`5.1.2`、`5.1.4`、`7.1.2`、`7.1.4` 声道床到真实 HRTF 的渲染。
- Mixed 按传输声道引用关联对象与静态音频包。动态坐标、静音与增益驱动双耳 HRTF 或 7.1.4 VBAP。无动态坐标的对象初始居中。扬声器模式对非跳变事件作帧内增益插值。
- HOA 按一至三阶 ACN/N3D 实球谐系数解码到 7.1.4，双耳模式再通过 HRTF 渲染。独立的 LFE 不参与 HOA 投影。其他归一化和多节目对象筛选仍缺独立参考。
- [运动样本与参考判据](fate/MOTION.md)覆盖 Mixed 和三种阶数，分别检查扬声器与双耳输出。使用参考编码器生成的合成测试音，未验证商业电影混音。
- TS 固定输入由 av3a-ref8.av3a 通过 FFmpeg data → mpegts 无转码封装，PMT 的流类型从私有数据改为 0xd5 并重算 CRC-32/MPEG-2。该夹具验证解复用和解码的完整 PCM，未覆盖广播流的时间戳连续性或多节目切换。

## 上游来源

解码核心来自 MIT 许可的 `kiko-love/avs3a-rust`，源码和四个二进制模型或表格资源随覆盖层保存在 `vendor/avs3a/`。许可证见 `vendor/avs3a/LICENSE`。

双耳与 7.1.4 渲染来自 GPLv3 的 Omniphony 0.7.0 `renderer` crate，以及其 `bridge_api`、`omniphony_geometry`、`omniphony-osc-contract` 依赖，保存在 `vendor/omniphony/`。许可证见 `vendor/omniphony/LICENSE`。内嵌 `saf_kemar.bin` 为 SAF 默认 KEMAR 人工头实测 HRIR，48 kHz 重采样到输入采样率，数据和衍生许可见 `vendor/omniphony/renderer/src/binaural/data/saf_kemar.LICENSE`。
