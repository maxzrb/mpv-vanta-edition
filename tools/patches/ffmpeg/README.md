# FFmpeg 本地补丁

## av1-nonref.patch 历史实现

当前全量版沿用上游 AV1 解码器。D3D11VA 直出和复制回传的省帧由 [mpv 补丁](../mpv/av1-hw-nonref.patch)在送包前完成，见[固定输入与参考](../../fate/README.md#通用过载追赶)。本目录的旧补丁仅供历史版本复现。

补丁针对 FFmpeg `libavcodec/av1dec.c`。当 `skip_frame` 达到 `AVDISCARD_NONREF` 时，新图像若 `refresh_frame_flags` 为零，就在帧分配和硬件提交前丢弃。该图像不会成为后续帧的参考，因此保留参考帧链；`show_existing_frame` 仍输出已有参考图像。

- 旧版静态构建通过 `--extra-version=<commit>-vanta-av1-nonref` 标记该能力。共享运行库可能和上游使用相同版本串。Windows 核心按需读取实际加载的 avcodec 模块路径，计算一次 SHA-256，由 `ffmpeg-avcodec-sha256` 提供，不能用工作目录中同名文件代替。旧版验证模块为 `c1b8b9867d718fd0715100d04fad9ce5722f48476143372acce3affa3e1fb995`。
当前脚本使用解码器实时报告的 `video-decoder-live-nonref`。模块 SHA-256 只用于识别实际加载的 DLL，切换 FFmpeg 不需要新增能力白名单。

固定样本、参考输出和帧摘要验证位于 `tools/fate`。在旧版应用此补丁后，D3D11VA 的 H.264、HEVC、AV1 分别从 192 个输出帧降到 105、97、189 个；VP9 仍为 192 个，因其原生解码路径不处理此丢弃级别。
