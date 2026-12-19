# mpv VST3 音频滤镜桥接

本目录提供独立的 C++ VST3 动态宿主、mpv `af_vst3` 滤镜源码、可复现构建脚本和标准 FATE 片段。桥接 DLL 只依赖 Windows 系统库与 UCRT，不依赖 `libstdc++-6.dll`、`libgcc_s_seh-1.dll` 或 `libwinpthread-1.dll`。

## 文件

- `vst3_host.h`：C ABI 声明与状态/参数结构。
- `vst3_host.cpp`：独立 VST3 宿主实现。
- `af_vst3.c`：mpv 音频滤镜，定义 `const struct mp_user_filter_entry af_vst3`。
- `build-host.ps1`：使用 MSYS2 UCRT64 `g++` 的静态依赖构建脚本。
- `fate/vst3.mak`、`fate/samples/vst3.json`、`fate/samples/vst3-input.wav`、`fate/samples/vst3-editor.lua`、`fate/ref/*`：固定输入、参考摘要、编辑器状态机驱动和 FATE 目标。

## 固定宿主路径

`af_vst3.c` 只从当前播放器可执行文件所在目录加载：

```text
<mpv.exe 目录>\runtimes\vst3\vst3_host.dll
```

加载使用 `LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32`，不读取环境变量、不搜索 PATH、不回退其他目录或库名。缺少该 DLL 时滤镜创建直接失败。

## 构建桥接 DLL

SDK 使用项目本地官方 MIT 包 `tools/core-build/vendor/vst3-pluginterfaces`。脚本会把 SDK 头文件暂存到输出目录的 `build/include/pluginterfaces`，不修改 SDK 原件。

```powershell
pwsh -NoProfile -File tools/core-build/overlays/vst3/build-host.ps1 `
  -SdkRoot tools/core-build/vendor/vst3-pluginterfaces `
  -OutputDir tmp/vanta-av/vst-work
```

产物为 `vst3_host.dll` 和 `vst3_host.h`。构建参数包含 `-O2 -march=x86-64-v3 -static -static-libgcc -static-libstdc++`，并链接系统 `user32`、`gdi32`、`ole32`、`shell32`；固定时间戳、固定首选 ImageBase `0x180000000` 和路径映射，同一 SDK 与工具链重复构建得到相同哈希。

## 接入 mpv 源码

本轮不修改共享源码，由维护者接入：

1. 复制 `af_vst3.c` 和 `vst3_host.h` 到 `audio/filter/`。
2. 在 `meson.build` 的音频源列表加入 `audio/filter/af_vst3.c`。
3. 在 `filters/user_filters.h` 增加 `extern const struct mp_user_filter_entry af_vst3;`。
4. 在 `filters/user_filters.c` 的 `af_list[]` 加入 `&af_vst3,`。
5. 把 `vst3_host.dll` 放到最终 `mpv.exe` 同级的 `runtimes\vst3\`。

`af_vst3.c` 用 `mp_autoconvert` 固定接收平面 `AF_FORMAT_FLOATP`。处理时使用 `mp_pin_can_transfer_data()` 判断输入/输出可传输，并对 `MP_FRAME_NONE`（`frame.type == 0`）直接返回，EOF 原样传递。

## 滤镜选项

```text
af=@slot:vst3=file=%<长度>%<绝对VST3路径>:uid=<32位十六进制>:state=%<长度>%<绝对状态路径>:block-size=1024:bypass=no
```

- `file`：必填，绝对 UTF-8 路径；可以是 `.vst3` 包目录或组件 DLL。长度前缀 `%<长度>%` 按 UTF-8 字节数计算，用于处理空格、冒号等字符。
- `uid`：可选，32 个十六进制字符的原始 TUID 字节序，大小写均可；不填时选模块中第一个 `Audio Module Class`。`write-status` 返回的 `plugin_uid` 即该格式。
- `state`：可选，绝对 UTF-8 路径。初始化时若文件存在且非空则自动加载；销毁时若有未保存改动或文件不存在则自动保存。
- `block-size`：可选，`1..65536`，默认 `1024`。桥接层会把超过该长度的 mpv 帧分块送入插件。
- `bypass`：可选，布尔值，默认 `no`。旁通由宿主直接复制输入到输出，保证逐样本直通。

不支持 `library` 或宿主路径覆盖；宿主路径固定。当前也不接受 `channel-mode`、`safety-clamp` 选项。

## 参数与状态命令

通过 mpv `af-command` 发给滤镜标签：

```text
set-bypass yes|no|on|off|true|false|1|0|toggle
set-param <id>=<0..1>
set-param-plain <id>=<plain值>
reset
save-state [绝对路径]
load-state [绝对路径]
write-status <绝对JSON路径>
open-editor [窗口标题]
close-editor
toggle-editor [窗口标题]
```

- `<id>` 是 VST3 `ParamID`，不是参数列表下标。
- `set-param` 使用归一化值并夹到 `0..1`；只读或隐藏参数返回失败。
- `set-param-plain` 使用插件单位值，经 `plainParamToNormalized()` 转换。
- `save-state` / `load-state` 省略路径时使用滤镜选项 `state`。
- `write-status` 要求宿主已完成首次音频帧初始化；未初始化时返回失败。

## 原生编辑器

`open-editor` 会在独立 UI 线程创建顶层父窗口，调用控制器 `createView(ViewType::kEditor)` 获取真实 `IPlugView`，通过 `attached(parent, kPlatformTypeHWND)` 把插件视图挂到该窗口，并用该线程自己的 `GetMessage` / `TranslateMessage` / `DispatchMessage` 消息泵维持交互。`close-editor` 先发送退出消息，让插件在父窗口仍有效时收到 `removed()`，再释放视图、销毁窗口并回收线程。

- 编辑器尺寸取 `IPlugView::getSize()`。插件可调整大小时按 `canResize()` 开放窗口边框，拖动后调用 `checkSizeConstraint()` 和 `onSize()`。
- `IPlugFrame::resizeView()` 会异步通知 UI 线程调整窗口并回调 `onSize()`，避免在插件自己的调用栈里递归改窗口。
- 宿主查询 `IPlugViewContentScaleSupport`，按窗口 DPI 调用 `setContentScaleFactor()`，并在 `WM_DPICHANGED` 时重新应用。
- UI 线程先 `CoInitializeEx(COINIT_APARTMENTTHREADED)`，退出时成对 `CoUninitialize()`。
- `IHostApplication::createInstance()` 现在提供 `IMessage` 和 `IAttributeList`，供 DPF 等插件在编辑器与控制器之间传递 `init` / `close` / `idle` 消息。缺少这两个接口时 DPF 编辑器会在关闭阶段报 `E_NOTIMPL`。
- 用户点窗口关闭按钮只结束消息泵，宿主仍在同一线程完成 `removed()` 和 `release()`；之后状态 `editor_open=false`，再次打开会复用新的视图实例。
- 隐藏或只读参数不会出现在可编辑参数表中；编辑器内改动通过 `IComponentHandler::performEdit()` 回写控制器并标记 `state_dirty`。关闭编辑器或销毁宿主时若存在未保存改动，会原子保存到 `state` 文件。
- `open-editor` 的标题参数为 UTF-8。`parent_hwnd` 预留在 C ABI 中，当前滤镜命令传 `0`，使用独立窗口；后续核心接入可直接把播放器窗口句柄作为父窗口。

## 状态 JSON

`write-status` 原子写入 UTF-8 JSON，字段包括：

```json
{
  "active": true,
  "bypassed": false,
  "faulted": false,
  "fault_stage": "",
  "fault_msg": "",
  "sample_rate": 48000,
  "channels": 2,
  "input_channels": 2,
  "output_channels": 2,
  "arrangement": "L R",
  "latency_samples": 0,
  "latency_ms": 0,
  "tail_samples": 0,
  "has_editor": true,
  "editor_open": true,
  "editor_hwnd": 123456,
  "editor_error": "",
  "state_dirty": false,
  "state_file": "C:\\...\\slot.vst3state",
  "plugin_name": "3 Band EQ",
  "plugin_vendor": "DISTRHO",
  "plugin_uid": "2046504473616c635145334400000000",
  "last_error": "",
  "params": {"3": 0.5},
  "parameter_info": [
    {
      "id": 3,
      "title": "Low",
      "short_title": "Low",
      "units": "dB",
      "step_count": 0,
      "flags": 1,
      "default_normalized": 0.5,
      "min_plain": -24,
      "max_plain": 24,
      "normalized": 0.5,
      "plain": 0
    }
  ]
}
```

`params` 是以字符串参数 ID 为键的归一化值对象。`parameter_info` 同时给出人类可读信息，便于前端直接渲染参数表。

## 桥接 C ABI

`vst3_host.h` 导出：

- 生命周期：`vst3_host_abi_version`、`vst3_host_create`、`vst3_host_destroy`。
- 处理：`vst3_host_reset`、`vst3_host_process`、`vst3_host_set_bypass`。
- 状态：`vst3_host_get_status`、`vst3_host_write_status_json`。
- 参数：`vst3_host_param_count`、`vst3_host_get_param_info`、`vst3_host_param_get/set`、`vst3_host_param_get_plain/set_plain`。
- 持久化：`vst3_host_save_state`、`vst3_host_load_state`。
- 编辑器：`vst3_host_has_editor`、`vst3_host_open_editor`、`vst3_host_close_editor`、`vst3_host_editor_is_open`。

`vst3_host_status` 和 `vst3_host_param_info` 调用前必须填写 `struct_size = sizeof(...)`。状态结构尾部新增的 `editor_open`、`editor_hwnd`、`editor_error` 为增量字段，`vst3_host_get_status` 会按调用方传入的 `struct_size` 截断拷贝，旧版滤镜仍可读取原有字段。`vst3_host_process` 使用平面 float 指针数组，输入和输出可指向同一组声道平面；桥接层在内部按 `max_block_size` 分块，并为插件提供全部音频总线槽位、主总线激活、非主总线静音占位、输入/输出参数变化队列和基本 `ProcessContext`。

状态文件格式为 32 字节头（`V3ST`、版本 1、16 字节原始 TUID、组件字节数、控制器字节数）加组件状态和可选控制器状态，写入采用临时文件替换。加载时校验魔数、版本、类 UID 和长度。

## 已做验证

- UCRT64 静态构建成功；导入表只有 `KERNEL32.dll`、`USER32.dll`、`GDI32.dll`、`ole32.dll` 和 UCRT `api-ms-win-crt-*`，不含 `libstdc++-6.dll`、`libgcc_s_seh-1.dll` 或 `libwinpthread-1.dll`。
- 三个独立输出目录重复构建的 `vst3_host.dll` SHA-256 均为 `f885dd17e67ea36d0dec3011176d30bed1843fd4350f079a9e34f31d5052472e`。
- 使用 `tmp/vanta-av/dpf.zip` 本地提取的 `3BandEQ.vst3` 验证：加载、9 参数枚举、只读参数拒绝、平面 float 处理、分块处理、精确旁通、重置、状态保存/重载、JSON 状态、错误 UID、相对路径和不存在路径清理。
- 直接调用编辑器 API 验证 `3BandEQ.vst3` 与 `MVerb.vst3`：`has_editor=1`，`open-editor` 返回成功，`editor_open=1`，`editor_hwnd` 为正且 `IsWindow=true`、窗口可见、标题来自参数、客户区尺寸来自 `IPlugView::getSize()`；参数写入 `0.420000001788139` 后 `save-state` 写出 166 字节状态，关闭后 `editor_open=0` 且窗口句柄失效。再把参数改为 `0.31` 后直接 `destroy`，新宿主加载同一状态文件读回 `0.310000002384186`，证明析构自动保存和重载均生效。
- DPF 编辑器打开和关闭全程无 `DistrhoUIVST3.cpp` 断言；`IHostApplication::createInstance(IMessage)` 已完成 `IMessage` / `IAttributeList` 消息通道，不再返回 `E_NOTIMPL`。
- 在修正后的候选 mpv 上用标准 FATE 片段运行 `fate-vst3-bypass` 和 `fate-vst3-3bandeq-flat`，两个报告均为 `0`；固定立体声样例上另验证 `MVerb.vst3` 正常加载处理，无“收到非音频帧”或滤镜禁用。
- 新增 `fate-vst3-editor`：固定 48 kHz 立体声样例加载 3BandEQ，依次打开和关闭原生窗口，参考输出为 `has_editor=yes`、`editor_open=yes`、`editor_hwnd_positive=yes`、`editor_open_after_close=no`。该目标需要交互桌面，默认随 `FATE_HW-yes` 执行。
- 以 `state=%<长度>%<绝对路径>` 运行候选 mpv，确认首次退出自动写出状态文件、下次启动自动加载成功。
- 用参考 `VisionMPV v1.38.14/runtime/vision-vst3.dll` 生成独立参考：固定 48 kHz 立体声输入在 3BandEQ 默认状态下输出原始 float32 PCM 的 SHA-256 为 `803602e0bef203c51d88e12effd35e46f77a59aaa787ac76999dd6537e5f6d97`，与本桥接 DLL 输出一致；旁通输出与输入 PCM 摘要 `d1928327870f060509b4354616e643cbe9576821750f317904a5add140a9b62e` 一致。
- `af_vst3.c` 已按 mpv `SRC/audio/filter/af_format.c` 的头文件和接口编译为对象文件，`mp_pin_can_transfer_data()` 与空帧处理已修正。

## FATE 运行

标准 FATE 片段使用参考宿主生成的固定摘要，不把待测程序输出当参考。插件不随仓库分发，需本地提供绝对路径：

```bash
make -C <FFmpeg构建目录> \
  -f <仓库>/tools/core-build/overlays/vst3/fate/vst3.mak \
  -f <FFmpeg构建目录>/Makefile \
  VST3_OVERLAY=<仓库>/tools/core-build/overlays/vst3 \
  VST3_MPV=<候选mpv.com绝对路径> \
  VST3_TEST_PLUGIN=<本地3BandEQ.vst3绝对路径> \
  VST3_WORK=<W/vst-work/tmp/fate-run绝对路径> \
  fate-vst3-bypass fate-vst3-3bandeq-flat fate-vst3-editor
```

`fate-vst3-editor` 会短暂打开真实插件窗口，需要交互桌面。`vst3.mak` 必须排在 FFmpeg Makefile 之前，使 `FATE_HW-yes` 在 `tests/Makefile` 展开前生效。仓库路径含空格时，GNU make 的 `MAKEFILES` 会按空白拆分文件名，因此这里使用两个 `-f` 并显式传入 `VST3_OVERLAY`。若构建目录的 Makefile 已指向可用源码树，无需额外覆盖 `SRC_PATH`。

输入定义、插件 UID/二进制摘要、参考宿主和两个输出摘要见 `fate/samples/vst3.json`。

## 真实缺口

- 仅支持一个主音频输入总线和一个主音频输出总线；辅助/侧链总线保持关闭，不做自动升混或降混，插件主总线声道数必须与当前 mpv 声道数一致。
- 目前面向 Windows x86_64。ARM64 插件二进制未支持。
- 插件的 `outputParameterChanges` 会传入有效队列，但不会异步回写控制器 UI/状态；状态读取以控制器当前值为准。
- 状态文件按类 UID 绑定，不提供跨插件版本或跨 UID 的迁移。
- SDK 使用 Steinberg vst3_pluginterfaces 3.8.0_build_66。状态文件 v2 保留暂停时尚未提交的参数，仍可读取 v1。
