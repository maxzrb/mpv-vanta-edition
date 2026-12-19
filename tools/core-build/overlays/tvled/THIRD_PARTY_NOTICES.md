# 第三方来源与许可声明

## Kodi Dolby Vision 代码

以下文件派生自 Kodi 的 Dolby Vision 输出与 GPU 载体实现，版权归 Kodi 作者所有，许可证为 GPL-2.0-or-later。

- `src/DvBlob.h`
- `src/DvGpuCarrier.h`、`src/DvGpuCarrier.cpp`
- `src/DvMappingTables.h`、`src/DvMappingTables.cpp`
- `src/DvRpuTransport.h`、`src/DvRpuTransport.cpp`
- `src/tvled_bridge.cpp`、`src/tvled_nvapi.cpp`
- `shaders/dovi_compose_chroma.hlsl`
- `shaders/dovi_compose_luma.hlsl`
- `shaders/dovi_copy_ps.hlsl`
- `shaders/dovi_el_horizontal.hlsl`
- `shaders/dovi_el_vertical.hlsl`
- `shaders/dovi_fullscreen_vs.hlsl`
- `shaders/dovi_gui_ps.hlsl`
- `shaders/dovi_pack.hlsl`
- `shaders/dovi_reshape.hlsl`
- `shaders/dovi_scale.hlsl`
- `shaders/dovi_unpack_p010.hlsl`

来源为 `dane-9/xbmc` 的 `dolby-vision-test` 提取代码，上游项目为 Kodi。各源文件保留原始版权与 SPDX 标识。GPL v2 完整文本见 `LICENSE.GPL`。由于包含上述 GPL 代码，`tvled_bridge.dll` 整体按 GPL-2.0-or-later 分发。

## NVIDIA NVAPI 头文件

`third_party/nvapi/` 下的头文件来自 NVIDIA `nvapi-main` 头文件包，许可证为 MIT，版权为 2024 NVIDIA CORPORATION & AFFILIATES。完整许可文本见 `third_party/nvapi/License.txt`。

运行时通过系统 `nvapi64.dll` 的 `nvapi_QueryInterface` 动态解析接口，不随覆盖层分发 NVIDIA 驱动或 NVAPI 二进制库。

## FFmpeg libavutil 元数据结构声明

`src/dv_ffmpeg_compat.h` 中的 `AVDOVIMetadata` 及相关侧数据结构布局对应 FFmpeg `libavutil/dovi_meta.h`，版权归 FFmpeg 作者所有，许可证为 LGPL-2.1-or-later。该文件仅包含与宿主 FFmpeg 运行时共享侧数据所需的结构声明，不链接或分发 FFmpeg 库。

## Direct3D 编译器

`src/DvGpuCarrier.cpp` 调用 `D3DCompile`，运行期依赖 Windows 系统组件 `D3DCOMPILER_47.dll` 编译 HLSL 5.0 着色器。该 DLL 不随覆盖层分发。

## 独立实现部分

`include/tvled_bridge.h`、`src/tvled_internal.h`、`fate/`、`mpv/` 与本说明文档为本覆盖层新增的 ABI、适配、测试和接入代码。新增代码遵循覆盖层整体 GPL-2.0-or-later 许可。
