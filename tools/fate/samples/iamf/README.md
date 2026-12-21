# IAMF 固定样例

运行 python -B -X utf8 tools/test-iamf-audio-fate.py --mpv mpv.com。多子流输入来自 AOMediaCodec/libiamf 的 IAMF 测试向量，文件名保留上游编号。

- `tone.iamf` 与 `tone.mp4` 是同一段 1 秒、48 kHz 立体声 Opus。51 个
  960 帧时间单元先裁开始 312 帧、再裁结束 648 帧，规范输出 48000 帧。
- `test_000036.iamf` 是 4 子流 PCM 官方样例，输出 240000 帧。
- `test_000045.iamf` 是 4 子流 Opus 官方样例，25 个 960 帧时间单元输出
  24000 帧。
- `test_000046.iamf` 是 16 子流 Opus 官方样例，25 个 960 帧时间单元输出
  24000 帧。
- MP4 从 0.25 秒播到 0.75 秒输出 24000 帧；从 0.90 秒播到 1.00 秒输出
  4800 帧。这两个硬切边界用例走无滤波前视的音箱路径；双耳路径由
  完整文件样例覆盖，Omniphony 0.8 新增的 5-sample HRTF 前视由播放器按
  `orender_output_latency_samples` 做时间戳补偿。

参考值来自输入时间单元、OBU/OpusHead trimming 与 seek 区间，不读取候选
程序的输出来更新。原始 IAMF 与 MP4 只比较两份 PCM 是否一致，不固定容易
受渲染器滤波版本影响的波形哈希。
