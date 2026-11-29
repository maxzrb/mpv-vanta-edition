# FFmpeg 本地补丁

## av1-nonref.patch

补丁针对 FFmpeg `libavcodec/av1dec.c`。当 `skip_frame` 达到 `AVDISCARD_NONREF` 时，新图像若 `refresh_frame_flags` 为零，就在帧分配和硬件提交前丢弃。该图像不会成为后续帧的参考，因此保留参考帧链；`show_existing_frame` 仍输出已有参考图像。

本地 Windows 构建在 FFmpeg `configure` 参数中加入 `--extra-version=<commit>-vanta-av1-nonref`。`decode-performance.lua` 只对带此后缀的实际核心启用 AV1 硬解 `nonref`，避免把补丁能力错误地假定给股票核心。

固定样本、参考输出和帧摘要验证位于 `tools/fate`。应用补丁后，D3D11VA 的 H.264、HEVC、AV1 分别从 192 个输出帧降到 105、97、189 个；VP9 仍为 192 个，因其原生解码路径不处理此丢弃级别。
