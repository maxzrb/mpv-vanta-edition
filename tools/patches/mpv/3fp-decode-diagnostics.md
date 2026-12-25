# 3FP 软解诊断属性

初始测量使用 mpv `1eab28e7b5adab874dbe3dc5bb3883ec34be3d94`。当前补丁已移植到 `af4a2cd74959d5f734f3d772dae7362c661cf740`，以[源清单](../../core-build/manifest.json)的顺序为准。

应用顺序：

1. `tools/patches/mpv/hq-3fp-static-hdr.patch`
2. `tools/patches/cb1/mpv-cb1.patch`
3. `tools/patches/mpv/3fp-decode-diagnostics.patch`

补丁只新增只读属性，不改变解码、滤镜、色彩或同步决策：

- `video-decoded-frame-count`
- `video-presented-frame-count`
- `video-queue-frame-count`
- `video-queue-max-samples`
- `video-queue-pump-ticks`
- `video-queue-bound-ticks`
- `video-queue-starved-ticks`
- `video-upload-total-ns`
- `video-upload-count`

解码帧与呈现帧使用进程级单调原子计数。线程梯子升档会重建视频链，普通 per-decoder
或 per-VO 计数会归零并让梯子丢窗；单调计数避免这个问题。呈现计数排除
`frame->repeat`。

已用干净源码验证三步顺序可干净应用。构建候选核心需要与现有播放器配对的 Windows
FFmpeg 9.1 开发前缀；仅找到 Android arm64 开发库时不链接核心。

2026-12-09 已用最新 FFmpeg 9.1 git
`c287508b845ffd0a8d1c9a7de4a7b5aeaba9f4d9`、libplacebo 7.391.0 和上述三步补丁
构建候选核心 `mpv-3fp-test.exe`（56,385,369 字节，SHA-256
`BAC332D68786B11C24DFF953EE4B8A37860C91A87F33767595116DA36D181D17`）。
空闲态 `property-list` 同时包含两个进程级帧计数属性；8K AV1 单核饥饿实测线程梯子
`4 → 8 → 12`，`thread-ladder-steps=2`，两次视频链重建后计数继续增长。
