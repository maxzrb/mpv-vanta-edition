# 续播、历史与书签的隐藏桌面 FATE

运行：

```powershell
python -B -X utf8 tools/fate/finish/resume/test-resume-fate.py
```

测试串行创建独立隐藏桌面，每个场景只在一个新建桌面中运行真实 mpv，并逐个核对播放器窗口 PID 确实属于该桌面。隔离配置沿用 `tools/isolated-config.py` 的白名单复制方式，但目标目录限定为 `tmp/finish/resume/`。每个隔离配置排除 `simple-mpv-webui` 与 `mpv-torrserver.lua`，播放器统一带 `--no-ytdl --ao=null --input-media-keys=no --focus-on=never`。

固定媒体来自仓库现有样片 `Show.S01E01.mkv` 与 `Show.S01E02.mkv`，`ffprobe` 报告的时长均为 `24.021` 秒。输入定义见 `samples/scenarios.json`，独立参考见 `ref/`。参考时间按生产配置的规则直接推导：

- `simplehistory.conf` 的 `resume_offset=-10`，因此保存于 `15.0` 秒会在续播时跳到 `5.0` 秒，保存于 `12.0` 秒会在列表恢复时跳到 `2.0` 秒。
- `simplebookmark.conf` 的 `resume_offset=-1`，因此书签 `15.0` 秒恢复为 `14.0` 秒，书签 `5.0` 秒恢复为 `4.0` 秒，书签 `10.0` 秒恢复为 `9.0` 秒。
- 两个脚本默认按添加顺序升序排序，列表第 1 项是最新记录，第 2 项是较早记录。跨目录同名文件必须按完整路径区分，不能只比较文件名。
- `simplehistory` 的 `same_entry_limit=2`，每个样片退出后保留 1 条最终进度；`simplebookmark` 的 `same_entry_limit=-1`，同一路径的不同时间书签分别保留，最新一条位于列表第 1 项。

参考输出不是由被测程序回填。实际结果、逐进程日志、隔离配置、窗口 PID 核对记录和差异均写入 `tmp/finish/resume/` 下当次运行目录。
