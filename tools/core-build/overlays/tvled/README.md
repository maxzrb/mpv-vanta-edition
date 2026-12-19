# TV-led 动态桥覆盖层

本目录提供独立的 C++20 动态库 `tvled_bridge.dll`，以及供 mpv `gpu-next` 动态接入的桥接源码和补丁。打包器基于 Kodi 的 `DvGpuCarrier`、`DoviTunnel`、`DvMappingTables`、`DvRpuTransport` 与 `dovi_*.hlsl` 移植，负责把 P010 画面与 Dolby Vision RPU 打包为 8 位 TV-led 隧道载体。显示后端通过 NVAPI 查询并临时启用 NVIDIA HDMI TV-led 信令。

本覆盖层不写驱动，不修改 NVIDIA DRS，不修改注册表或 Windows 全局显示模式，不加载 `inpout` 等驱动访问库，也不会在非支持硬件上伪造 TV-led 状态。NVIDIA 后端不可用或任何条件不满足时返回错误，由调用方回退到普通渲染。

## 公开 C ABI

公开头文件为 `include/tvled_bridge.h`，当前 `TVLED_ABI_VERSION` 为 `1`。接口使用 `__cdecl`，共 14 个导出函数。原位 GUI 合成接口为新增导出，未改变已有结构体布局，旧调用方保持兼容。

| 分组 | 导出函数 | 用途 |
| --- | --- | --- |
| 版本与错误 | `tvled_abi_version`、`tvled_last_error` | 校验 ABI 版本，读取线程最近一次 UTF-8 错误 |
| 元数据 | `tvled_metadata_classify` | 只读判定 `AVDOVIMetadata`、Profile、兼容 ID 与映射模式 |
| 离屏打包 | `tvled_packer_create`、`tvled_packer_destroy`、`tvled_packer_pack` | 创建打包器，把 P010 基础层、可选 FEL 增强层和元数据写入目标纹理 |
| 原位 GUI 合成 | `tvled_packer_composite_gui` | 按最近一次打包的 RPU 色彩参数，把预乘 sRGB 字幕/OSD 混合进载体帧并保护传输位 |
| 显示探测 | `tvled_display_probe` | 检查 NVIDIA、HDMI、Dolby Vision、VSVDB、TV-led 能力与适配器匹配 |
| 显示生命周期 | `tvled_display_create`、`tvled_display_destroy`、`tvled_display_disable` | 创建句柄，恢复并销毁句柄 |
| 信令控制 | `tvled_display_check_fullscreen`、`tvled_display_enable`、`tvled_display_verify` | 检查全屏交换链，启用信令，回读验证模式 7 与 HDMI_VIC 0 标签 |

调用方传入真实的 `ID3D11Device` 与 `ID3D11DeviceContext`。`tvled_pack_frame` 中的解码纹理必须是 `DXGI_FORMAT_P010` 的 `ID3D11Texture2D`，`slice_index` 指定纹理数组切片。增强层可选，FEL 增强层宽高为基础层的一半。目标纹理必须是单切片、单采样的 `DXGI_FORMAT_B8G8R8A8_UNORM` 或 `DXGI_FORMAT_R8G8B8A8_UNORM`。

`dovi_metadata` 必须指向 FFmpeg `AV_FRAME_DATA_DOVI_METADATA` 侧数据中的 `AVDOVIMetadata`，不能传入裸 RPU 字节流。`profile` 为 `0` 时由 RPU 头推断。显式传入 `profile` 与 `compatibility_id` 可覆盖推断结果，支持 Profile 5、7（含 FEL）、8.1、8.4、8.6。`chroma_location` 数值与 FFmpeg `AVChromaLocation` 一致，`TOP_LEFT` 为 `3`。

有字幕或 OSD 时，先以 `TVLED_PACK_GUI_VISIBLE` 把载体写入内部纹理，再调用 `tvled_packer_composite_gui`。`tvled_gui_frame` 的 `frame_texture`、`gui_texture`、`target_texture` 必须同尺寸且为单切片、单采样 8 位 BGRA8/RGBA8，目标不能与任一输入相同。GUI 纹理是预乘 sRGB；`peak_nits` 控制纯白亮度，默认推荐 200 cd/m²。合成器按最近的 RPU 色彩元数据完成 sRGB→源线性→PQ→YCbCr 变换，按 4:2:2 邻域混合，并用 `packet_count` 对应范围的奇偶校验保护 RPU 传输位。

典型打包顺序为 `tvled_metadata_classify`、`tvled_packer_create`、每帧 `tvled_packer_pack`（有 GUI 时再调用 `tvled_packer_composite_gui`）、退出时 `tvled_packer_destroy`。典型显示顺序为 `tvled_display_probe`、`tvled_display_create`、`tvled_display_check_fullscreen`、`tvled_display_enable`、周期性 `tvled_display_verify`、退出时 `tvled_display_disable` 和 `tvled_display_destroy`。

## mpv 动态加载约定

`mpv/tvled_mpv.c` 只从 mpv 可执行文件所在目录加载固定相对路径：

```text
runtimes\tvled\tvled_bridge.dll
```

加载使用 `LoadLibraryExW`，搜索标志固定为 `LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32`。不会搜索系统 PATH、当前目录或用户目录。DLL 未放置到该路径时，桥接层安静地禁用 TV-led，mpv 保持普通渲染。

`mpv/` 目录包含以下接入文件，合并时放入 mpv 源树的对应位置：

| 文件 | 接入位置 |
| --- | --- |
| `mpv/tvled_mpv.h` | `video/out/gpu_next/tvled_mpv.h` |
| `mpv/tvled_mpv.c` | `video/out/gpu_next/tvled_mpv.c` |
| `mpv/video.c.patch` | 应用于 `video/out/gpu_next/video.c` |
| `mpv/meson.build.patch` | 应用于 mpv 根目录 `meson.build` |

`video.c.patch` 增加 `dovi-tunnel`（默认关闭）、`dovi-tunnel-gui-peak`（默认 `200`，范围 `10..10000` cd/m²）和 `dovi-tunnel-interactive-osd`（默认关闭）三个选项。启用条件包括 D3D11 `ra_ctx`、`IMGFMT_D3D11` 与 `IMGFMT_P010`、有效的 `AV_FRAME_DATA_DOVI_METADATA`、无旋转、无插帧。普通字幕与 OSD 通过 libplacebo `pl_render_image(NULL, …)` 渲染到透明、预乘 sRGB 的离屏纹理，再交给 `tvled_packer_composite_gui` 原位合成，因此播放中不再因为出现字幕或进度条而退出 TV-led。`blend-subs` 开启时字幕改为在输出坐标绘制一次，避免重复叠加。

`dovi-tunnel-interactive-osd` 供交互式菜单、信息面板和光驱菜单临时退出 TV-led；脚本可在交互层可见期间置为 `true`，关闭后恢复原位合成。打包或 GUI 合成失败、分辨率或格式不满足、选项关闭时恢复 HDMI 信令并回退普通渲染。

## 硬件信令边界

`tvled_display_probe` 会检查当前输出路径为 HDMI、D3D11 设备与显示器位于同一适配器、NVIDIA 驱动可用、显示器报告 Dolby Vision 与 TV-led VSVDB 能力。`tvled_display_enable` 还要求 SDR 桌面、未处于 VRR/G-SYNC、窗口无遮挡全屏或独占全屏、交换链为匹配分辨率的 8 位 BGRA8/RGBA8、当前 NVAPI timing 与内置 HDMI_VIC 模式表一致。

后端不会切换 Windows 全局显示模式。调用方需要先把桌面设置为与请求分辨率、刷新率一致的 HDMI_VIC timing，再调用 `tvled_display_enable`。后端通过 `NvAPI_DISP_TryCustomDisplay` 临时写入 HDMI_VIC 0 标签，并设置 NVAPI HDR 模式 7、RGB、VESA、8bpc，随后回读验证 HDR 模式、颜色格式、动态范围、位深与 timing 状态 `0x1b00`。

恢复路径优先写回启用前保存的原始 HDR 模式并回读确认完全一致。原始模式暂时无法恢复时，会先尝试 SDR 或 OFF 以退出 Dolby Vision，同时保留 NVAPI 租约、原始状态与待恢复标记，允许后续 `tvled_display_disable` 重试。timing 恢复先调用 `NvAPI_DISP_RevertCustomDisplayTrial`，只有回读确认标签消失后才清除状态。恢复未完成期间，新的 `enable` 会被拒绝，`check_fullscreen` 会返回错误，避免调用方继续按已启用状态输出。

`tvled_display_destroy` 没有返回值，会在删除句柄前最多重试三次恢复。若驱动持续拒绝恢复原始 HDR 模式，句柄最终仍会释放租约，但退出路径已先尝试退出 Dolby Vision 模式。该限制来自 void 销毁接口，调用方应在销毁前显式调用 `tvled_display_disable` 并检查返回值。

## 构建与 FATE

默认构建命令使用 UCRT64 g++、C++20、静态 libgcc 与 libstdc++，只链接固定的系统导入库 `d3d11`、`dxgi`、`d3dcompiler_47`、`user32`、`gdi32`、`ole32`、`uuid`。默认产物写入 `tmp/vanta-av/tv-work/`，不运行共享 ninja。

```powershell
chcp 65001
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$env:PATH = 'C:\msys64\ucrt64\bin;' + $env:PATH
$env:MSYSTEM = 'UCRT64'
& tools/core-build/overlays/tvled/build.ps1 -BuildFate
```

构建会从 `shaders/*.hlsl` 生成 `<BuildDir>/tvled_shaders.inc`，默认目录是 `tmp/vanta-av/tv-work`，可用 `-BuildDir` 指定独立目录。运行期由系统 `D3DCOMPILER_47.dll` 通过 `D3DCompile` 编译 HLSL 5.0 着色器。DLL 导入表不包含 NVAPI、inpout、FFmpeg、libdovi、libstdc++ 或 winpthread。

FATE 样例位于 `fate/samples/`，独立参考输出位于 `fate/ref/`，由 `fate/generate_fixtures.py` 按规范独立计算。运行器 `fate/tvled_fate.cpp` 比较序列化元数据、CRC、隧道包、P010 布局、色度上采样、12 位重塑与合成、8 位载体哈希及逐像素值。

```powershell
$root = (Get-Location).Path
$overlay = Join-Path $root 'tools\core-build\overlays\tvled'
$work = Join-Path $root 'tmp\av9\tv'
& "$root\tools\core-build\overlays\tvled\build.ps1" -BuildDir $work -BuildFate
& "$work\tvled_fate.exe" $overlay $work $work
& "$work\tvled_fate.exe" --probe-display $work
```

当前 15 个用例为 `metadata_profile81`、`metadata_cmv40`、`metadata_l5`、`metadata_scene`、`gpu_reshape_rgba8`、`gpu_reshape_bgra8`、`gpu_reshape_topleft`、`gpu_compose_fel`、`gpu_reject_profile`、`gpu_gui_profile81_rgba`、`gpu_gui_profile81_bgra`、`gpu_gui_profile7_fel_peak300`、`gpu_gui_profile5`、`gpu_gui_reject_inplace`、`gpu_gui_reject_packet_count`。GUI 用例覆盖 Profile 8.1、Profile 7 FEL、Profile 5 的 IPT/LMS 路径、RGBA/BGRA 通道顺序、200/300 cd/m² 峰值、半透明覆盖、色度邻域混合、边界钳制和 RPU 位保护。

## 当前真实缺口

- 当前机器为 AMD RX6600，无法实测 NVIDIA HDMI TV-led 信令、真实电视握手、HDR 模式恢复与 timing 回滚。已验证的是代码状态机、编译、导入表、离屏打包、原位 GUI 合成与非支持硬件拒绝路径。
- FFmpeg 帧侧数据不直接携带 Profile 8.6 的显式兼容 ID。mpv 动态桥对 HLG 推断 Profile 8.4，对 PQ 交给元数据头推断。需要 8.6 时应由调用方显式传入 `profile=8` 与 `compatibility_id=6`。
- FEL 合成依赖 GPU 的双精度浮点着色器能力。设备不支持时打包器会拒绝合成映射，调用方应回退普通渲染。
- `tvled_display_enable` 只接受当前 Windows 模式已经与请求 HDMI_VIC 一致的情况，不负责切换全局显示模式。

## 许可

打包器、着色器与显示后端包含 GPL-2.0-or-later 代码，整体按 GPL-2.0-or-later 提供，完整文本见 `LICENSE.GPL`。NVAPI 头文件为 MIT 许可，见 `third_party/nvapi/License.txt`。详细来源与声明见 `THIRD_PARTY_NOTICES.md`。
