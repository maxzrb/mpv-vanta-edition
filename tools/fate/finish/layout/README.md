# 布局 FATE

本用例在每次新建的独立隐藏桌面中串行运行完整隔离配置，覆盖小窗口、竖屏、超宽矮窗、三级子菜单返回和搜索取消。

- `samples/scenarios.json` 定义固定窗口尺寸、固定媒体、各场景独立的导航步数、可见栏数与逻辑层级期望。
- `ref/scenarios` 是依据菜单源码语义独立编写的参考输出；级联布局只绘制放得下且不重叠的栏，逻辑返回层级不因祖先栏被挤出而减少。
- `run.py` 复用现有桌面前后台启动、`Player` 和隔离配置机制，逐项核对窗口 PID、菜单矩形边界、可见栏数、逻辑层级、搜索恢复、键盘焦点和正常退出。

运行方式：

```powershell
chcp 65001
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
python -B -X utf8 tools/fate/finish/layout/run.py
```

运行日志、窗口截图、播放器日志与单例摘要写入 `tmp/finish/layout/run-*`，最新目录记录在 `tmp/finish/layout/latest.txt`。
