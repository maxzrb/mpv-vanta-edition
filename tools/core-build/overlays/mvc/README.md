# 单核心 H.264 MVC 3D 解码接入

本目录把 `jens-duttke/edge264-mvc`（BSD-3-Clause，提交
`4da0fc1c2b1134e5aebb330ba4146d5e5e69f255`）作为静态对象编入 mpv 核心，
由原生视频驱动 `vd_edge264mvc` 输出左右视图。它不修改 FFmpeg，
不向运行目录增加新的 DLL，也不要求系统安装解码器。

## 当前可合并内容

| 路径 | 用途 |
|---|---|
| `patches/0001-mvc-decoder-core.patch` | 基于共享 `mpv-port` 源码生成的七个现有文件改动 |
| `patches/0002-mvc-autodetect.patch` | 在 0001 之后应用的 H.264 MVC 自动标记补丁 |
| `patches/0003-mvc-tab-plane-fix.patch` | 修复已合入旧 0001 驱动的 TAB 上下平面打包 |
| `mpv/vd_edge264mvc.c` | 复制到 mpv 源码树 `video/decode/` 的原生视频驱动 |
| `vendor/edge264-mvc/` | 复制到 mpv 源码树 `third_party/edge264mvc/` 的固定上游源码和许可证 |
| `scripts/mvc-3d.lua`、`shaders/vision-3d-output.glsl` | 候选立体输出脚本与着色器 |
| `fate/` | 固定 MVC 码流与参考输出资产 |

`0001-mvc-decoder-core.patch` 仅含以下文件，不包含随包新增驱动或 vendor：

- `meson.options`
- `meson.build`
- `demux/stheader.h`
- `filters/f_decoder_wrapper.c`
- `filters/f_decoder_wrapper.h`
- `options/options.c`
- `options/options.h`

补丁 SHA-256：
`8600246467FC4CFB49E6FB77C2B6383AE3C42838A1CE5D63A8EFBE352230AD41`。
已在共享只读源码的隔离副本上执行 `git apply --check`，并重新编译隔离核心。

`0002-mvc-autodetect.patch` 仅改 `demux/demux_lavf.c` 和 `demux/demux_mkv.c`，
以当前已合入 0001 的共享 `mpv-port` 为基线生成，SHA-256：
`2419F6699C792E684420DDFDA1D361B02EFA93BEA4FF1D6E6EA704075A20BE45`。
它在打开阶段暂存并原样回放至多 32 个包（上限 16 MiB），扫描 H.264 的 15 号
subset SPS、14 号前缀 NAL 和 20 号扩展分片，只给命中的 H.264 流设置
`mvc_3d`。普通 2D H.264 以及非 H.264 流保持原有解码器链。

`0003-mvc-tab-plane-fix.patch` 以当前共享核心中已合入的旧驱动为基线，SHA-256：
`B0307A0882F140B1E59D87CD3CBDAE938601E16CFC4E48560FEECDE223E29833`。
它只调整 `video/decode/vd_edge264mvc.c` 的 TAB 复制目标：左眼保持在上半
平面，右眼写入下半平面。本目录的 `mpv/vd_edge264mvc.c` 已包含该修复；
若已部署旧驱动则应用 0003，后续全新部署直接复制本目录驱动即可，无需重复打 0003。

## 接入 mpv 源码

在应用现有全部 mpv 补丁之后、执行 Meson configure 之前，将本目录内容部署到
mpv 源码树的根目录。下面命令只改 `$MpvSource` 指向的工作源码，不修改共享源码。

```powershell
$overlay = 'C:\Program portable\mpv2\tools\core-build\overlays\mvc'
$MpvSource = '<隔离 mpv 源码树>'

New-Item -ItemType Directory -Force `
    -Path (Join-Path $MpvSource 'third_party') | Out-Null

Copy-Item -LiteralPath (Join-Path $overlay 'mpv\vd_edge264mvc.c') `
    -Destination (Join-Path $MpvSource 'video\decode\vd_edge264mvc.c') -Force

Copy-Item -LiteralPath (Join-Path $overlay 'vendor\edge264-mvc') `
    -Destination (Join-Path $MpvSource 'third_party\edge264mvc') -Recurse -Force

git -C $MpvSource apply --check `
    (Join-Path $overlay 'patches\0001-mvc-decoder-core.patch')
git -C $MpvSource apply `
    (Join-Path $overlay 'patches\0001-mvc-decoder-core.patch')

git -C $MpvSource apply --check `
    (Join-Path $overlay 'patches\0002-mvc-autodetect.patch')
git -C $MpvSource apply `
    (Join-Path $overlay 'patches\0002-mvc-autodetect.patch')
```

仅在源码树已部署过旧版 `vd_edge264mvc.c` 时再执行：

```powershell
git -C $MpvSource apply --check `
    (Join-Path $overlay 'patches\0003-mvc-tab-plane-fix.patch')
git -C $MpvSource apply `
    (Join-Path $overlay 'patches\0003-mvc-tab-plane-fix.patch')
```

在核心构建的 Meson configure 参数中加入：

```text
-Dedge264mvc=enabled
```

共享构建入口合入时，需要在 `tools/core-build/scripts/compile-core.sh` 的
`mpv-configure` 参数中加入上述选项，并让源码准备阶段部署驱动、vendor 和应用补丁。
本次交付没有修改该共享脚本和 `tools/core-build/manifest.json`。

## 运行时选项与接入约定

核心注册：

```text
--vd=edge264mvc
--mvc-3d=auto|sbs|tab|2d|off
--mvc-3d-threads=0..128
```

- `auto` 与 `sbs` 输出全宽左右并排 `1280×480`，标记为 `stereo=sbs2l`。
- `tab` 输出全高上下排列 `640×960`，标记为 `stereo=ab2l`。
- `2d`、`off` 输出单眼 `640×480`，标记为 `mono`。
- `--mvc-3d-threads=0` 使用 edge264-mvc 自动线程数，`1` 强制同步解码。

0001 完成驱动注册、显式选择、解码失败后回退 FFmpeg H.264，以及上述选项和像素
输出。0002 在原生 Matroska 与 libavformat 两条解复用路径首包探测到复合 MVC
访问单元时自动标记 `mvc_3d`，因此裸 `.264`、单轨 MVC MKV 和单 PID MVC TS
无需再传 `--vd=edge264mvc`。双 PID TS/M2TS 在同一节目内配对唯一的 AVC 0x1b 和 MVC 0x20。固定样片 mvc-pair.ts 将 MVCDS-4 的扩展视图和基础视图按 PID 分开，按 24 fps 的显示顺序设置 PTS，逐帧对照原始参考校验和。


候选 Lua 脚本只负责显示布局转换、自动选择和状态发布。它不得干预普通 2D 文件，
不得替换 `quality.lua` 管理的滤镜或着色器，不修改生产配置、uosc 或 input.conf。

## 候选脚本接入

将以下三个新增文件复制到候选配置的同名路径即可，不需要修改 `mpv.conf`、
`input.conf` 或 `uosc`：

```powershell
$config = '<候选 portable_config>'
Copy-Item -LiteralPath (Join-Path $overlay 'scripts\mvc-3d.lua') `
    -Destination (Join-Path $config 'scripts\mvc-3d.lua') -Force
Copy-Item -LiteralPath (Join-Path $overlay 'script-opts\mvc-3d.conf') `
    -Destination (Join-Path $config 'script-opts\mvc-3d.conf') -Force
Copy-Item -LiteralPath (Join-Path $overlay 'shaders\vision-3d-output.glsl') `
    -Destination (Join-Path $config 'shaders\vision-3d-output.glsl') -Force
```

`mvc-3d.lua` 只在当前轨道确为 MVC 解码器、`video-params/stereo-in` 带
`sbs2l`／`sbs2r`／`ab2l`／`ab2r`，或文件名带强 SBS/TAB 标记时介入。纯 2D 视
频不会添加着色器、滤镜或修改 `video-aspect-override`。脚本只增删自己的着色器
路径、自己的 `glsl-shader-opts` 键、自己的 `mvc-3d-meta` 格式滤镜；`quality.lua`
已有的提升、降噪、补帧滤镜和用户着色器均按原顺序保留。着色器放在链首，先完成
立体重排再交给后续质量着色器。

`script-opts/mvc-3d.conf` 默认 `mode=auto`。支持的模式：

| 模式 | 着色器输出 | `video-aspect-override` |
|---|---|---|
| `auto` | 保留核心原生全宽 SBS／全高 TAB；仅 `swap=yes` 时重排 | 不修改 |
| `off` | 不介入 | 恢复原值 |
| `2d_left` | 单眼 2D | 单眼比例 |
| `sbs_full` | 全宽 SBS | 眼宽乘二 |
| `sbs_half` | 半宽 SBS 信号 | 单眼比例 |
| `tab_full` | 全高 TAB | 眼高乘二后的整幅比例 |
| `tab_half` | 半高 TAB 信号 | 单眼比例 |
| `anaglyph` | Dubois 红蓝 | 单眼比例 |
| `row_interleaved` | 奇偶行交替左右眼 | 单眼比例 |

脚本消息：

```text
mvc-3d-status
mvc-3d-cycle
mvc-3d-set auto|off|2d_left|sbs_full|sbs_half|tab_full|tab_half|anaglyph|row_interleaved
mvc-3d-swap yes|no|toggle
mvc-3d-input auto|sbs2l|sbs2r|ab2l|ab2r
mvc-3d-refresh
```

`user-data/mvc-3d/state` 发布 JSON 状态，字段包括 `available`、`active`、
`shader`、`is_3d`、`is_mvc`、`source`、`input`、`input_code`、`is_full`、
`frame_aspect`、`eye_aspect`、`mode`、`output`、`out_code`、`swap`、
`aspect_override`、`waiting`。菜单或 OSC 由总集成读取该状态，不需要脚本直接
操作 uosc。设置 `manage_stereo_metadata=yes` 时，脚本在滤镜链末尾追加
`format=stereo-in=<输出布局>`，让 OSD 按转换后的 SBS／TAB／单幅画面定位。
已在隔离配置中与候选 `quality.lua` 同时加载，确认外部滤镜和着色器在激活与
退出时都被保留。

## 隔离验证

固定样本 `fate/samples/MVCDS-4.264` 为 640×480、9 帧 8-bit MVC，包含独立的左眼
和右眼信息。官方 `edge264_test.exe` 生成的 `MVCDS-4.sbs.y4m` 是像素判断基准，
不是待测 mpv 的输出。

隔离核心以 `lavfi-[showinfo]` 逐帧计算校验和，三种布局的尺寸、`stereo` 属性以及
SBS 的 9 帧像素校验和均与独立参考一致：

| 模式 | 输出尺寸 | 立体属性 |
|---|---:|---|
| `auto` / `sbs` | 1280×480 | `sbs2l` |
| `tab` | 960 高、640 宽 | `ab2l` |
| `2d` / `off` | 640×480 | `mono` |

SBS 九帧校验和：

```text
705E32F6 E117D29F 8A5B3555 29F9D3C4 AC93CFA1 CA9716EA 8B6CA13A F5CE56D2 7C1E3392
```

TAB 由官方 `edge264_test -O` 输出的 SBS 参考经 FFmpeg 左右裁切、垂直堆叠独立
推导，修复后九帧逐字节一致：

```text
60FA32F6 5B3BD29F E6A33555 968ED3C4 4CA5CFA1 A55816EA 350EA13A 4C6656D2 B2923392
```

2D 参考由同一官方 SBS 帧裁切左半平面得到，九帧逐字节一致：

```text
ACD5F9A8 5D409636 E98AE89B 2AA5EA9E 0B10BD7B 79DCDA24 93592E44 A2F9E8AF 9FD8096D
```

0002 已在隔离核心验证自动选择，且同一组普通 2D H.264 MKV／TS 仍由标准
`h264` 解码：

| 固定输入 | 自动识别来源 | 结果 |
|---|---|---|
| `fixtures/MVCDS-4.264` | `demux_lavf.c` 首包探测 | `edge264mvc`，1280×480，`sbs2l` |
| `tmp/av9/mvc-test.mkv` | `demux_mkv.c` 首簇块探测 | `edge264mvc`，1280×480，`sbs2l` |
| `tmp/av9/mvc-test.ts` | `demux_lavf.c` 首包探测 | `edge264mvc`，1280×480，`sbs2l` |
| 普通 H.264 MKV／TS | 无 MVC NAL | 标准 `h264`，保持原尺寸与格式 |

候选脚本在隔离核心的 `vo=null` 路径验证了状态机、着色器链、格式滤镜和显示比例：
`auto` 对三种 MVC 容器都不添加着色器；`tab_full`、`tab_half`、
`row_interleaved`、`anaglyph`、`2d_left` 和 `swap=yes` 均产生对应 `out_code`
与着色器参数。现有 `quality.lua` 共存测试中，脚本激活前后的 `vf` 与
`glsl-shaders` 都保留外部项，且仅移除脚本自己的条目。实际 GPU 像素呈现由总集成
的 D3D11／Vulkan 验证覆盖；本次核心侧已做无损 YUV 逐帧校验。

## 标准 FATE 资产

`fate/mvc.mak` 是供 FFmpeg `MAKEFILES` 引入的硬件型 FATE 目标，参考输出位于
`fate/ref/`，固定输入位于 `fate/samples/`。在 MSYS2 环境中，从可用的 FFmpeg
构建目录执行：

```bash
cd <FFmpeg 构建目录>
MAKEFILES=/c/Program\ portable/mpv2/tools/core-build/overlays/mvc/fate/mvc.mak \
MVC_ROOT=/c/Program\ portable/mpv2 \
MVC_MPV=/c/Program\ portable/mpv2/<候选目录>/mpv.com \
make fate-mvc-auto-raw fate-mvc-auto-mkv fate-mvc-auto-ts \
     fate-mvc-tab fate-mvc-2d fate-mvc-ordering fate-mvc-h264-2d
```

七个目标均逐行比较真实 mpv 的规范化日志：

- `auto-raw`、`auto-mkv`、`auto-ts`：不传 `--vd`，确认自动选择 edge264-mvc，
  输出 1280×480、`stereo=sbs2l`，九帧校验和逐帧一致。
- `tab`：输出 640×960、`stereo=ab2l`，九帧与官方 CLI SBS 参考经 FFmpeg
  左眼/右眼裁切后垂直堆叠的独立结果一致。
- `2d`：输出 640×480，九帧与官方 CLI SBS 参考裁切左眼的独立结果一致。
- `ordering`：32×16、8 帧，使用 `--demuxer-lavf-format=h264` 固定裸流识别，
  对照官方 `edge264_test -O` 的显示顺序参考。该小样本不依赖容器探测。
- `h264-2d`：固定 160×96、3 帧普通 H.264，确认没有打开 `edge264-mvc`，仍由
  标准 FFmpeg `h264` 解码，三帧解码结果与 FFmpeg 独立回读参考一致。

参考帧来源不取待测 mpv 的输出：SBS 九帧和 ordering 八帧由固定提交的官方
`edge264_test -O -s -y` 生成；TAB／2D 由该官方 Y4M 经 FFmpeg 独立裁切与
堆叠推导；`h264_2d.264` 的三帧由 FFmpeg 自带 `showinfo` 独立回读固定。
所有 YUV 校验和覆盖完整帧平面，尺寸与立体标记同时受参考约束。

## 参考包调查结论

- `VisionMPV_v1.38.14` 是实际参照：核心内建 `edge264mvc` 驱动、MVC 双 PID
  配对和独立立体输出选项，能产生左右眼不同的成对视图。
- `Yaoplayer-1.1.8-2` 没有 MVC 解码器、`mvcC` 处理或立体输出选项，视频路线仍是
  标准 FFmpeg `h264`。
- edge264-mvc 为 BSD-3-Clause 开源实现，支持 8–10 bit、4:2:0／4:2:2、MBAFF／场、
  MVC base/dependent 和自动多线程。相比旧 MVC fork，本次固定的版本覆盖 High 10
  和 4:2:2，适合作为随核心静态构建的唯一新解码依赖。
