# Windows 核心的场景解析、ANGLE 与 Lua ABI

- 在 mpv 应用 `angle-missing-dll.patch`。加载 ANGLE 入口失败时，初始化直接返回失败，OpenGL 自动探测可继续尝试 WGL。
- 在 libplacebo 应用 `../libplacebo/scene-private-json.patch`，重建静态库。场景解析器的 Sheredom JSON 函数使用内部链接，避免被宿主的同名符号覆盖。需要同时核对 `libplacebo.pc` 与 FFmpeg `libavfilter.pc` 指向的库路径。将 FFmpeg 的 `libavfilter.pc` 中的 libplacebo 路径更新为此次重建的前缀，避免 Meson 先拉入旧静态库。
- Windows 候选的 `luajit.pc` 覆盖文件应使用工具链附带的 Lua 5.1 API 头文件，并将 `Libs:` 设为 `libluajit-5.1.dll.a` 的绝对路径。把 LuaJIT 和 FFmpeg 的覆盖目录放在 `PKG_CONFIG_PATH` 前端。复用构建目录时，显式设置 Meson 的 `-Dpkg_config_path` 并清除依赖缓存。保留其他库的静态链接设置。使用该导入库使 `mpv.exe`、`socket/core.dll` 和 `mime/core.dll` 共同使用 01 Base 随包的 `lua51.dll`。
- 核对最终链接命令只有新版 libplacebo 归档。用 `objdump -p` 查看三个二进制均导入 `lua51.dll`，核对 `mpv.exe` 的 `luaL_newstate` 通过导入表跳转，再运行 [针对性 FATE](../../fate/README.md#场景首帧angle-缺库与-luasocket)。
