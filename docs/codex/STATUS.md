# STATUS.md — MPV 便携配置项目

## v2.0.4 同版本覆盖：统计 OSD 内缩（2027-01-02）

用户要求重新打包并覆盖已发布的 v2.0.4。保留 `v2.0.4` 标签与版本号，只覆盖同名公开资产；个人全量包继续仅本地保留。

### 3.1 工作区与 Git 状态

- [x] `git fetch origin --prune` 成功；起点 `master...origin/master` 同为 `0dfc440`。仅有统计 OSD 的 Lua 与说明改动，无夹带。
- [x] 功能改动提交 `7368cc9`（`fix: restore horizontal margin for stats OSD`）；构建记录与发布结果按流程单独提交。

### 3.2 发布内容影响评估

- [x] 未命中第 3.2 节：仅调整统计 OSD 的 ASS 绘制坐标，不改变包结构、构建方式、核心、运行时、资源边界或安装顺序。

### 3.3 文档与记录

- [x] `version/版本迭代记录.md` 与 `version/工作进度.md` 记录同版本替换；`docs/modernization/统计OSD固定字号-20261208.md` 说明顶部与左侧同时内缩。
- [x] 不修改《发布流程.md》、README 安装顺序或版本号；根目录与 `portable_config/.vanta-version` 仍逐字节为 `2.0.4`。

### 3.4 功能验证

- [x] `stats.lua` 通过 LuaJIT 语法检查，UTF-8 无 BOM、LF；`git diff --check` 通过。
- [x] `tools/test-stats-layout-fate.py` 通过固定参考：CPU/GPU 采样前后画布均为 `332.444444`；`tools/test-stats-lifecycle.py` 通过关闭取消、一次性显示清理与切片检查。
- [x] 覆盖层改用 `\pos(inset,inset)`，不改变排版测量、字号和画布高度。

### 4. 构建

- [x] 旧 01、04、个人全量包、配套 FFmpeg 与校验文件留档于 `backup/20270101-v2.0.4-before-osd-inset/`。
- [x] 用 `build-01-base.ps1 -Version 2.0.4`、`build-04-config.ps1 -Version 2.0.4` 和 `build-full-private.ps1 -Version 2.0.4` 重建。
- [x] 02 Extras 双卷与 03 Qwen 的打包输入不在本次改动范围内，沿用原 v2.0.4 归档；VantaInstaller 0.3.20 与配套 FFmpeg 归档原样复用。

### 5. 构建后验证

- [x] 01、02 双卷、03、04、个人全量包与配套 FFmpeg 归档重跑 `7z t`，全部通过。
- [x] 新哈希：01 `612566e566e65fbdafaafbe6587cb4d9f3eb9e82ec8ed3a63a69eca392ae8562`；04 `f10b2d63b4710ad65a69d38e697086142520b60419d4d38647b816f114d3ac0e`；个人全量包 `03a67d5e12d5357c1d76a9431bd9ed3f02b9196525d92f146954b6415fa3f430`。
- [x] 01、04 与个人全量包内 `stats.lua` 与工作区逐字节一致；01 的 `.vanta-version` 为 5 字节无 BOM `2.0.4`，04 不含版本标记或启动素材；01 含 731 个启动素材条目和 FFmpeg 运行库。
- [x] 01/04 无 `release/`、`build/`、`tmp/`、`.git/`、根级 `backup/`、缓存、日志、`window_state.conf`、LSFG 或 Lossless 文件；个人全量包安装器 SHA-256 与 `release/` 一致并含 Qwen 模型。
- [x] 新个人全量包与覆盖前包路径集合一致，仅 `.gitignore`、`README.MD`、`portable_config/scripts/stats.lua` 变化；Qwen 与语音字幕运行时不涉及本次改动，沿用相同 03 的既有验收。

### 6 至 8 节

- [x] 功能提交 `7368cc9` 与构建记录提交 `3a1122d` 已推送；标签 `v2.0.4` 仍指向原提交 `9db5551…`，未移动。
- [x] GitHub v2.0.4 仍为正式 Latest；01、04 已同名覆盖，六项公开资产名称、数量、大小与 SHA-256 全部匹配，无重复资产或私包。Release Note 已追加统计 OSD 内缩条目。
- [x] ModelScope `v2.0.4/` 的 01、04 已替换，目录提交 `2f4b6aa832f318c67e669af7e4bb860f9da9c2b9`；六项匿名 Range 均 HTTP 206，大小与 `X-Linked-ETag` 全部匹配。
- [x] 发布结果 JSON、版本迭代记录与工作进度已更新；收尾提交推送后确认 `master` 与 `origin/master` 同步。

## FFmpeg 月度全量版私有发布（2027-01-01）

- [x] 使用已验收的 `c6fb622a103b` 本机构建，v3 与 compat 各通过 95/97 项实测；两项 NVENC 因本机没有 `nvcuda.dll` 保留未通过记录，未宣称 NVIDIA 实机通过。
- [x] 私库 `sources/` 对应当前构建，`sha256.json` 中 645 项离线输入逐项核验通过；v3、compat 和新建离线输入归档均通过 `7z t`。
- [x] 仅发布到私有仓库 `maxzrb/ffmpeg-full-private`：标签 `v9.1.git-maxzr-win64-20270101-104223`，标签对象 `5ff0f3cf1e35dab2fdd7807909b7665198428352`，解引用到提交 `e821afa03a4fef563102c739e8dadeba3fc0e61a`。Release 为非草稿、非预发布并设为 Latest。
- [x] 远端共 7 项资产：v3、compat、离线输入三份 7z，三份配套 `.sha256` 与 `SHA256SUMS-release.txt`；服务端大小和 SHA-256 与本地全部一致。
- [x] 发布流程原先漏列离线输入 `.sha256`，已补传并修正 `publish.py` 与私有仓库记录（提交 `9c60345`）；随后统一发布元数据为 LF（提交 `fb745bc`）。发布标签保持指向原发布提交，不移动标签。
- [x] FFmpeg 归档未上传到公开 GitHub Release 或 ModelScope；结果记录见 `docs/modernization/ffmpeg-release-results-20270101.json`。

## v2.0.4 正式发布检查（2027-01-01）

项目所有者明确确认“豁免 2.0.4 Gate；FFmpeg 只发私有仓库”。未修改《发布流程.md》。MPV 2.0.4 公开到 GitHub Release 与 ModelScope；FFmpeg 月度全量版只发布到私有仓库 `maxzrb/ffmpeg-full-private`。

### 3.1 工作区与 Git 状态

- [x] 起点 `master...origin/master` 同为 `894c4ed`；`git fetch origin --prune` 成功，无远端差异。原有 35 个已跟踪改动和 48 个未跟踪条目，均为 2.0.4 的功能、测试、补丁和记录；`$null` 为 0 字节误生成文件，保留并加入忽略规则。
- [x] 功能与测试改动整理为提交 `f08ad14`（`feat: add FEL reconstruction and AV1 catch-up for v2.0.4`）；构建与发布记录单独提交。

### 3.2 发布内容影响评估（大改动 Gate）

- [x] 命中：FFmpeg 运行库更新到 `c6fb622a103b`，核心更新到 `b58a158afb57`，并加入 FEL、CB1、SUP、AV1 与 GIO 补丁；项目所有者已明确豁免。
- [x] 包结构和安装顺序仍为 01→02→03→04，构建入口及 7-Zip 参数未改变；02 双卷和 03 按 4.1.1 原样复用 v2.0.3；安装器 0.3.20 无改动。
- [x] 01 Base 继续随附含 nonfree 组件的 FFmpeg Max Shared，保留原始许可提示；项目所有者已决定公开包按现状分发。FFmpeg 独立归档不进入公开资产。

### 3.3 文档与记录

- [x] `README.MD` 已更新为 v2.0.4 公开口径；`version/版本迭代记录.md` 建立“当前版本 v2.0.4”，v2.0.3 移入历史；`version/工作进度.md` 记录发布准备。
- [x] 根目录 `.vanta-version` 与 `portable_config/.vanta-version` 均为 UTF-8 无 BOM、无换行、逐字节 `2.0.4`。
- [x] `docs/modernization/release-results-v2.0.4.json` 已记录 GitHub、ModelScope 与标签核验结果，并补入版本迭代记录和本页。

### 3.4 功能验证

- [x] 复用同一产物的专项实测记录：CB1 HDR10 与双层播放、FEL 分离重建及传输、AV1 硬解非参考帧追赶、SUP 定位、D3D11/Vulkan 运行库回归；相关记录见 [CB1](../modernization/CB1与双层播放-20261231.md)、[AV1](../modernization/AV1硬解非参考帧与全量运行库-20270101.md)和[运行库配套](../modernization/FEL横向映射与硬解调度-20270101.md)。
- [x] 修改的 `av-diagnostics.lua`、`decode-performance.lua`、`playback_settings.lua` 经 `luajit.exe` 逐文件语法检查通过；`git diff --check` 通过。
- [x] 代码在验证后未变化；完整配置及目标渲染沿用同一核心、运行库和脚本的既有实测，不把旧版本测试归入新核心。

### 4. 构建

- [x] 使用项目所有者已生成的 `release/` 产物，不重新压缩：01、04 为 v2.0.4；02 双卷、03 原样复用 v2.0.3；安装器沿用 0.3.20。
- [x] 01、04 中 `README.MD`、组件锁、三个修改的 Lua 文件、`mpv-core.dll` 与 FFmpeg 运行库均与最终工作区逐字节一致。

### 5. 构建后验证

- [x] 重跑 01、02 双卷、03、04 与配套 FFmpeg 归档 `7z t`，全部退出码 0。
- [x] 六项公开资产的大小和 SHA-256 与 `release/SHA256SUMS-v2.0.4.txt` 全部一致，最大资产 1,992,294,400 字节，低于 GitHub 2 GiB 限制。
- [x] 01 的 `portable_config/.vanta-version` 为 5 字节 `32 2E 30 2E 34`，无 BOM、换行或尾随空格；04 不含该文件。01 含 731 个 `script-assets` 文件条目，04 不含该目录。
- [x] 01/04 均不含 `release/`、`build/`、`tmp/`、`.git/`、根级 `backup/`、缓存、日志、`window_state.conf`、LSFG 或 Lossless 组件。
- [x] 公开资产仅包含 01、02 双卷、03、04 与安装器；`mpv-full-private-v2.0.4.7z` 和配套 FFmpeg 归档保持本机私有，不上传公开渠道。

### 6 至 8 节

- [x] 构建记录提交 `9db5551`；附注标签 `v2.0.4`（标签对象 `b75c03eb5cfce259ebc2dbcd35dec94d8128292a`）已推送，远端解引用到 `9db5551aba77e34c26773a5dbce68f1679b678a4`。
- [x] GitHub Release https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v2.0.4 于 2027-01-01 18:39:00（Asia/Shanghai）正式发布，`isDraft=false`、`isPrerelease=false`、Latest；恰好 6 个公开资产，服务端大小与 SHA-256 全部匹配，无重复或私包。
- [x] ModelScope `AerithDream/mpv-vanta-edition/v2.0.4/` 恰好 6 项，目录提交 `4bb8a3d6a4fb93ae709c7a7431e8488d4262839f`；六项匿名 Range 均 HTTP 206，完整大小与 `X-Linked-ETag` 均匹配本地 SHA-256。
- [x] 发布结果文件 `docs/modernization/release-results-v2.0.4.json` 与收尾文档已写入；提交并推送后确认 `master` 与 `origin/master` 同步。

## v2.0.4 个人私包（2027-01-01，仅本地）

- [x] 已完整核对《发布流程.md》。第 3.2 节涉及打包方式、核心和运行库调整。项目所有者指定生成 2.0.4 个人私包并直接放入 `release/`。按后续要求在同一目录保留 01～04 和分包校验清单。仅在本地生成和保留，正式公开发布仍停在门禁处。未修改发布流程。
- [x] 已核对工作区并执行 `git fetch origin`。mpv 的 `master` 与 `origin/master` 均在 `894c4ed`，领先、落后均为 0，上次正式发布为 v2.0.3。保留工作区未提交的核心、配置、测试、构建和文档改动及原有用户文件。两处本机版本标记与公开记录保持 2.0.3。不提交、打标签、推送、上传或同步镜像。
- [x] 以已启用的 FFmpeg 全量版和含 AV1 硬解省帧的新核心为准。保留原安装器，按 01 → 02 → 03 → 04 合并。01、02 两卷、03 和 04 已保留在 `release/` 并核对 SHA-256，独立的两份私包不列入分包校验清单。复用既有专项验证，不重复运行未变化的音视频测试。
- [x] 第 3.3、3.4 节已更新工作进度、[本地构建记录与校验和](../../version/版本迭代记录.md)和使用说明。沿用已验证的 Lua 及播放专项结果，新修改的打包入口已核对脚本语法和实际运行。工作区 `git diff --check` 通过。
- [x] 第 4.1.1 节复用 2.0.3 的 02 和 03。输入分别为 10,544 项、4,605,720,826 字节及 2,076 项、2,456,334,593 字节，路径、大小、CRC、最新修改时间均与上次一致。原件复用已通过的 7z 检查并比对 SHA-256，新文件名副本做完整性检查。两份资源说明保留 v2.0.0。01、04 按当前内容重建并验证。
- [x] 第 5 节两份归档均通过 `7z t`。播放器 14,814 个文件和合并预期逐项一致，保留 2,078 个 03 归档文件和 VantaInstaller 0.3.20。安装标记逐字节为 2.0.4。回读核心、AV1 追赶脚本、组件锁和安装器，解出的播放器实报 libavcodec 63.37.100。复用本轮 AV1 和字幕专项的记录，语音识别沿用同一份 03 在 2.0.3 时的通过记录。本次没有重跑完整的播放、语音识别与字幕实测。
- [x] 独立 FFmpeg 7z 沿用上次 2.0.3 演练归档，文件名改为 `ffmpeg-full-private-v2.0.4-c6fb622a103b.7z`，大小 393,403,682 字节，SHA-256 没有变化。739 个清单条目与清单自身同播放器内一致。缺包、摘要错误和目录布局不符均不能命中复用。[验收记录](../../tmp/private-2.0.4/final.json)
- [x] `release/` 原有 26 个文件的大小和修改时间未变。本次新增 01～04 共 5 份归档文件、分包校验清单、两份私包与各自的校验文件。未改已发布版本的资产清单，不执行第 6 至 8 节的公开发布步骤。
- [ ] 自动审批以策略限制为由拒绝清理本轮临时目录，未执行删除。`tmp/package-build/` 中的本轮未压缩合并树、04 暂存树和解包核验副本仍保留，共约 13.58 GB。成品和校验文件均位于 `release/`。

## 已启用 FFmpeg 全量版与 mpv 的 AV1 硬解省帧（2027-01-01）

- [x] 按项目所有者最新要求启用本次本地构建的 v3 全量版，提交 `c6fb622a103b`，libavcodec 63.37.100，mpv 核心 `b58a158afb57`。完整运行库、旧核心、追赶脚本和锁文件保存在 [本地备份](../../backup/20270101-before-ffmpeg-c6fb622a-av1/)。
- [x] 由 mpv 处理 AV1 非参考帧，保留 FFmpeg 主线解码器。仅对受影响的直出、复制回传、追赶和时序输入做增量回归。[安装、实测与回退记录](../modernization/AV1硬解非参考帧与全量运行库-20270101.md)注明各版本对应的证据。
- [x] 按项目所有者明确的节奏，FFmpeg 全量私包每月例行更新或遇重大更新提前维护。验收后立即启用并同步 mpv 构建清单、SDK 和组件锁。mpv 的后续编译和配套归档只取本机已启用版，本机私库 `pair` 同样不查主线。[离线选择记录](../../tmp/av1-mpv-20270101/local-selection/selection.json)确认播放器和暂存树均为 `c6fb622a103b`，旧版本被拒绝。
- [x] 已在项目 tmp 验证切换、复用、只读回退和私包暂存树。上次演练归档仍含旧核心，本轮没有重打或发布。正式版本号和第 3.2 节门禁仍待项目所有者决定。

## MPV 与 FFmpeg 私包配套演练（2027-01-01）

- [x] 已核对《发布流程.md》。本轮涉及核心、运行库与打包入口变更，命中第 3.2 节。项目所有者指定只接入入口并在 `tmp/` 实测，正式打包时再定版本。未修改发布流程，没有开始正式发布。
- [x] 本地演练借用已有 2.0.3 版本标记和对应安装器，02 两个分卷及 03 仅作读取输入。01、04 与两份私包输出均位于独立测试目录。正式 `release/`、标签及远端保持原样。
- [x] 私包入口分别生成 MPV 个人全量包和配套 FFmpeg 私包。两者与校验文件只在本地保留，不写入公开资产清单。主线更新只在私用暂存树应用，不替换在用 FFmpeg。
- [x] 本机时间 13:22，复用分包的私包入口在线确认 [FFmpeg 主线提交 c6fb622a103b](https://github.com/FFmpeg/FFmpeg/commit/c6fb622a103b2fa29f2b8535a23d11b9c5da9ca0)。使用本项目私库工作区的本地构建，645 项输入，未调用 GitHub Actions。主线保留了 P7 分流、D3D11VA、PGS 等 10 个关键文件的原始内容。mpv 的分流优化留在播放器层。
- [x] 两档各 262 个编码器、584 个解码器、597 个滤镜，按名称与在用版对照，所查十类未见缺项。两版各通过 25 项上游 FATE、运行库检查和逐包分流参考。原始归档已解包核对 739 项摘要和 SDK，两个构建都满足 mpv 需要的 276 个共享库导入符号。
- [ ] 私库原有的全硬件发布条件没有通过。RX 6600 上两档各通过 95/97 项实测。H.264 AMF 和 HEVC AMF 通过，两项 NVENC 均明确缺少 `nvcuda.dll`，随包原始报告保留未通过状态。本地解包检查单独记录，不能当作 NVIDIA 实机验收。
- [x] 配套 MPV 使用 v3 版，实际加载 libavcodec 63.37.100。结合 [播放器实测记录](../modernization/FEL横向映射与硬解调度-20270101.md)，本轮仅补新运行库的兼容性验证。两个 SDR 目标各 14 帧、双层传输、FEL 平面及阶段、色彩管理、SDR/HDR10 有效画幅和两后端 SUP 输出符合既有参考。兼容版不装入播放器私包，未为其另跑整套画面测试。在用 FFmpeg 及其 AV1 硬解省帧授权摘要未改，新运行库依原策略保留 AV1 全帧。
- [x] [本地演练目录](../../tmp/ffmpeg-private/candidate/v2.0.3)生成以下两份归档和对应的 `.sha256`。两包均通过 `7z t` 和回读。播放器内的 `runtimes/ffmpeg/` 与独立包的 `ffmpeg/` 共 740 个文件，清单 SHA-256 均为 `56c47311964db18e74239300e291d3fca249588e55fb0027ca7d017d5a3c3939`。文件集合、大小、CRC 和逐项 SHA-256 一致。
- [x] MPV 私包共 14,814 个文件。保留 01～04 合并清单中的 14,070 个原始文件，含 03 的 2,078 项。包内安装器与输入摘要相同，版本标记逐字节为 `2.0.3`。组件锁仅更新 FFmpeg 版本、提交与清单摘要。原 `release/` 的 26 项文件大小和修改时间未变，未覆盖工作区运行库。
- [x] 复用同一代码和样本的既有通过记录，未重复执行整套倍速、语音识别和完整配置播放测试。此前的倍速结果对应仍在用的 `0fdbea2f6333`。本次只完成本地私包演练，未指定新版本、执行公开发布或上传任何内容。
- [ ] 正式版本、分发决定、正式发布检查及上传均留待维护者明确授权。

| 本地归档 | 字节数 | SHA-256 |
|---|---:|---|
| `mpv-full-private-v2.0.3.7z` | 5,760,712,761 | `e771cfe0d0bbdd250faff9773430c94973cfe352b2da8d8df12ce900b4ecc615` |
| `ffmpeg-full-private-v2.0.3-c6fb622a103b.7z` | 393,403,682 | `d2bbb9b03c65c75751ff3ba4dc10595a9b548bf21e80019d6348a9931615a9e0` |

## v2.0.3 正式发布检查（2026-12-27）

项目所有者指定 2.0.3，明确允许分发并豁免《发布流程.md》第 3.2 节大改动 Gate。未修改发布流程；FFmpeg nonfree 原始提示保留，分发责任由项目所有者承担。

### 3.1 工作区与 Git 状态

- [x] 起点 `master...origin/master` 同为 `1f22534`；`git fetch origin` 无新增远端提交。
- [x] 工作区原有 88 个已跟踪改动、76 个未跟踪条目；功能与测试改动已整理为提交 `f6675ff`（`feat: improve Dolby tone mapping and D3D11 presentation for v2.0.3`）。`$null`、`参考用优秀mpv/` 保持未跟踪，不纳入提交。
- [x] 构建记录提交 `c416145`；附注标签 `v2.0.3`（标签对象 `2212cb263e74641ffd8590d0154b8c4d2f54083b`，解引用到 `c4161459dfa96917dbc8a180717cdda8c8347870`）已推送，远端标签与本地一致。

### 3.2 发布内容影响评估（大改动 Gate）

- [x] 命中：`mpv-core.dll` 摘要由 `dc90827f…` 变为 `0108f1e8…`；核心补丁集新增 D3D11 呈现、杜比帧元数据、ICtCp 与色彩缓存补丁，属于核心/运行时升级。用户已明确豁免。
- [x] 许可提示：01 Base 继续随附 Max Shared FFmpeg（nonfree，原始使用说明标注“仅限私人使用，请勿再分发”）；用户明确允许分发，README 保留原始提示与项目所有者决定。
- [x] 未命中项：包结构仍为 01→02→03→04；构建入口与 7-Zip 参数未改；02/03 输入未变，可按 4.1.1 复用；安装器 0.3.20 无源码改动；未新增大型资源。

### 3.3 文档与记录

- [x] `README.MD` 已更新为 v2.0.3 公开口径；`本地色彩准确优化（未发布）` 已改为 `色彩准确优化`。
- [x] `version/版本迭代记录.md` 已建立“当前版本 v2.0.3（正式发布）”，v2.0.2 移入历史；`version/工作进度.md` 已追加公开发布条目。
- [x] 根 `.vanta-version` 与 `portable_config/.vanta-version` 均为 UTF-8 无 BOM、无换行、逐字节 `2.0.3`。
- [x] 已补 Release 链接与 ModelScope 结果（见第 6 至 8 节）。

### 3.4 功能验证

- [x] 复用 2026-12-26 本地私包验收：224 份 Lua 语法检查、21 个配置改动编码检查、47 份补丁哈希与 `git diff --check` 通过；完整配置 D3D11/Vulkan 对 HEVC 10 位、PQ、HLG 共 6 组实际播放、标准/HQ 往返、窗口缩放与暂停恢复通过。
- [x] 独立解压私包：14,809 个文件，组件锁、Qwen 输入与安装器摘要一致；Qwen CPU 12 秒整窗 22/22 词，字幕轨选中且显示后 20,052 像素变化。
- [x] 最终 01/04 的 `README.MD`、`mpv.conf`、`input.conf`、`components.lock.json`、`startup_format_logos.conf`、`evafast.lua`、`decode-performance.lua` 与工作区 SHA-256 一致；包内 `uosc.conf` 使用 `seek_mode=exact`、`destination_time=playtime-remaining`，本机保留 `keyframes`、`total`。

### 4. 构建

- [x] `build-01-base.ps1 -Version 2.0.3` 重建 01；`build-04-config.ps1 -Version 2.0.3` 重建 04。构建时临时使用包内 `uosc` 默认值，完成后恢复本机偏好。
- [x] 02 双卷、03 单卷按 4.1.1 原样复用 v2.0.2；来源与副本 SHA-256 完全一致，均通过 `7z t`；内部说明保留 v2.0.0 文字。
- [x] `build-full-private.ps1 -Version 2.0.3 -CompressionLevel 3` 重建私包；共 14,809 个文件，5,759,919,826 字节。旧私包与校验文件备份到 `backup/20261226-before-public-2.0.3/`。
- [x] 安装器 0.3.20 未改动，沿用 `release/VantaInstaller-win-x64-v0.3.20.exe`（69,728,891 字节，SHA-256 `fe7d84c6…`）。

### 5. 构建后验证

- [x] 01、02 两卷、03、04、私包全部通过 `7z t`（退出码 0）。
- [x] 公开资产 SHA-256/字节：01 `422,405,211 / 9518e646…`；02 卷 1 `1,992,294,400 / ea74ab9d…`；02 卷 2 `1,220,891,116 / 939094b3…`；03 `1,942,954,173 / a92449d4…`；04 `9,116,187 / 68c86ce2…`；安装器 `69,728,891 / fe7d84c6…`。私包 `5,759,919,826 / b359626e9b41e6a40f80d437437670ec14872bc90a8ad09e933c4f23fa3d4dcf`（仅本地）。
- [x] 01 含 726 份启动素材（`script-assets` 731 个条目含目录）、`runtimes/ffmpeg/ffmpeg.exe`、`runtimes/omniphony/orender.dll`、`runtimes/av2/av2_decoder.dll` 与逐字节 `2.0.3` 的 `.vanta-version`；04 不含 `.vanta-version` 与 `script-assets`。
- [x] 01/04 门禁零命中：无 `release/`、`build/`、`tmp/`、`.git/`、`__pycache__`、`.pyc`、`.log`、根级 `backup/`、`window_state.conf`、Lossless/LSFG。公开资产均小于 2 GiB。
- [x] 私包门禁零命中；包含 Qwen 模型/运行时、安装器、版本标记；安装器 SHA-256 与 `release/` 候选一致。新私包与旧备份逐项对比仅 `README.MD` 与 `uosc.conf` 变化，其余路径集合、大小与 CRC 一致，因此复用 2026-12-26 的解压版播放、语音识别与字幕验证。
- [x] 构建暂存目录清理；`release/` 保留产物与 `SHA256SUMS-v2.0.3.txt`、`mpv-full-private-v2.0.3.7z.sha256`。

### 6 至 8 节

- [x] 构建记录提交 `c416145`；附注标签 `v2.0.3` 指向 `c416145…`；`git push origin master --tags` 成功，`master` 与 `origin/master` 同步。
- [x] 正式 Release https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v2.0.3 ，`isDraft=false`、`isPrerelease=false`、`isLatest=true`；发布时间 2026-12-27 14:01:26（Asia/Shanghai）；恰好 6 个公开资产，无重复或私包；GitHub 返回的大小与 `digest` 全部匹配本地 SHA-256。
- [x] ModelScope `AerithDream/mpv-vanta-edition/v2.0.3/` 目录恰好 6 项，目录提交 `d4a0f237a8772ba81753335d8c48e8855fd2cb4d`；六项匿名 Range 均 HTTP 206，`Content-Range` 总大小与 `X-Linked-ETag` 匹配本地 SHA-256，无私包。
- [x] `docs/modernization/release-results-v2.0.3.json` 已记录发布结果；发布结果记录提交并推送后确认 `master` 与 `origin/master` 同步。

## 2026-12-26 v2.0.3 本地私包

### 范围与构建前检查

- [x] 已完整阅读《发布流程.md》。按用户指定版本 2.0.3 只生成本机个人全量包及其校验文件，保留 2.0.2 原包。公开版本仍为 2.0.2。用户要求沿用已通过的测试。
- [x] 第 3.1 节。已检查工作区并获取 origin，master 与 origin/master 都为 `1f22534`，领先和落后均为 0。检查时有 86 个已跟踪改动、76 个未跟踪条目，暂存区为空。本次用户授权从未提交的工作区打私包，不提交或推送。状态清单保存在本机备份。
- [x] 第 3.2 节。更换了播放器核心，用户明确豁免本次本机私包门禁。沿用现有分层、合并顺序、安装器和打包脚本。按 2.0.2 相同的运行库布局核验 `runtimes/ffmpeg/ffmpeg.exe`，没有旧的顶层 `ffmpeg/ffmpeg.exe`。不修改发布流程，随附 Max Shared 仅用于这份本机私包。
- [x] 第 3.3 节。更新状态、工作进度和版本记录。主要改动见[杜比与色彩](../modernization/杜比转SDR与无损优化-20261226.md)、[窗口调度](../modernization/D3D11窗口呈现与桌面合成-20261226.md)、[硬件独立翻转](../modernization/D3D11硬件独立翻转-20261226.md)和[HDR10+ 对照](../modernization/HDR10Plus与3FP实测-20261226.md)。安装顺序、公开下载方式及包结构不变。最终使用的核心摘要为 `0108f1e8db0084881870bfc18e3f3a32299adef24801d296c9d691f6d4bbbdd7`。
- [x] 第 3.4 节。复用本轮通过的 224 份 Lua 语法检查、21 个配置改动的编码检查、脚本及菜单联动、组件锁、47 份补丁哈希和 `git diff --check`。完整配置 D3D11 与 Vulkan 对 HEVC 10 位、PQ、HLG 共 6 组播放通过，包含标准与 HQ 往返、窗口缩放和暂停恢复。
- [x] 第 4.1.1 节。来源 2.0.2 的 02 共 10,544 个输入、4,605,720,826 字节，最新修改时间为 2026-12-19 18:44:48。03 共 2,076 个输入、2,456,334,593 字节，最新修改时间为 2026-12-19 12:10:25。Git 及忽略目录检查、文件集合、大小、CRC 和时间相符。复用来源的 7z 完整性及 SHA-256 结果。安装器沿用 0.3.20。

### 第 4、5 节构建与私包验收

- [x] 01 与 04 已按 2.0.3 重建。按 4.1.1 原样复用 `02-mpv-extras-v2.0.2.7z.001/.002` 和 `03-mpv-qwen-asr-v2.0.2.7z`。来源与新副本大小和 SHA-256 完全相同，内部说明保留最初的 2.0.0 字样。各层、随包安装器和私包完整摘要见[版本记录](../../version/版本迭代记录.md)，本次临时公开层的每个文件均小于 2 GiB。
- [x] 新 01、02 两卷合测、03、04 及全量包均通过 `7z t`。各层均无根备份、回收目录、个人文件、窗口状态、测试缓存、LSFG 或调试产物。01、04 各保留 30 和 5 份开发备份。01 有 726 份启动素材和原生运行库路径的 FFmpeg，04 不含素材或版本标记。01、解压私包和工作区标记均为 5 字节 `2.0.3`，无 BOM 或换行。
- [x] 私包用 `build-full-private.ps1 -Version 2.0.3 -CompressionLevel 3` 按 01 → 02 → 03 → 04 合并。空目录解压后的 14,809 个文件全部与归档清单的大小和 CRC 相符。与旧版相比新增 1 份、移除 0 份、更新 26 份。新文件为 `portable_config/script-modules/d3d11-pacing.lua`。uosc 采用本机关键帧定位和总时长显示。
- [x] 已核对解压目录的 7 个核心组件、10,016 个 VS 相关文件、2 个外部工具、736 个 FFmpeg 文件、19 个 Omniphony 文件和 2,076 个 Qwen 打包输入。包内安装器与本机候选、2.0.2 记录 SHA-256 均相同，沿用 12 月 25 日无全局 .NET 的自包含启动验证，未执行安装。
- [x] 独立解压副本通过 HEVC Main10、PQ、HLG 的 D3D11 实际播放、标准和 HQ 往返、缩放、暂停及恢复。Qwen CPU 12 秒整窗样本匹配 22/22 词，字幕轨已选中，5 秒处显示字幕后有 20,052 个像素变化。未复测默认断句、GPU 和 NPU 推理。
- [x] 最终私包 5,759,918,503 字节，SHA-256 `a818ca1e954bb5656b95221484689ac008546be4be5b9bfd2bc8e180d55ff14f`。历史发布资产原样保留。私包及校验文件仅保存在本机 release 目录，工作记录和验证证据保存在 `backup/20261226-private-2.0.3/`。
- [x] 第 6、7 节及第 8 节对外操作不适用。仅本机保留，禁止上传 GitHub Release 或 ModelScope。

## 2026-12-26 本地未发布

从 2.0.2 功能检查点继续，在 `1f22534` 工作区替换本机 `mpv-core.dll` 并同步组件锁。两份干净构建的 767 个文件逐一一致。运行核心 SHA-256 为 `3afc23837523614bbcf97425e267831344d88c4fe460f1b1fdc7839f526af4c2`。保留原启动程序、其余运行库、版本号和三份色彩偏好。本轮未打包或上传，未修改发布流程。

- [专项报告](../modernization/杜比转SDR与无损优化-20261226.md)和[逐帧抽样表](../modernization/杜比亮度抽样-20261226.csv)记录耀知 1.1.9 两套核心与 Vanta 的对照。原片缺失，使用日出历史记录重建的 P8.1 和本机 P5、P7 片段。HQ 和 CB1 共用可关闭的镜头内保护。
- 交付核心通过 18 项软解、5 项硬解杜比 FATE 和 7 项色彩 FATE。真实 P5、P7 片段共 42 组、712 帧。安装目录通过 21 项播放及前端检查、64 个独立桌面场景和 6 项解码调度检查。
- 19 项传输检查共 4,298 对画面，8 项故障检查共 556 对画面，两者均无像素差异。高精度修正会改变部分旧版像素。按用户要求取消剩余性能对照，不据此宣称整体提速。
- 保留两项诊断限制。旧版 Vulkan 逐阶段读回时出现过两次设备丢失，未稳定复现。本机多路并行时 8K AV1 原始硬解有 4 帧失配，单独复测 12 帧原始值和 48 对呈现画面均通过。详见[8K 记录](../modernization/杜比转SDR与无损优化-20261226.md#8k-av1-并行硬解的限制)。
- [项目架构](../项目架构.md)列出色彩目标、杜比偏好、解码负载、界面和核心的职责。[FATE 入口](../../tools/fate/README.md)包含样例和参考输出。本机回退材料在根目录 `backup/20261226-before-dovi-sdr-2.0.2/`，不进包。

## v2.0.2 正式发布检查（2026-12-25）

项目所有者要求将 2.0.2 从本机私包转为公开发布。初次评估命中第 3.2 节大改动 Gate，并发现 01 Base 随附 FFmpeg 自述 nonfree、不可合法再分发；用户随后明确回复“允许分发”“豁免门禁”。按用户决定继续发布，未修改《发布流程.md》；FFmpeg 原始许可提示保留，分发责任由项目所有者承担。

### 3.1 工作区与 Git 状态

- [x] 起点 `master...origin/master` 同为 `d7fdd44`，领先和落后均为 0；`git fetch origin` 无新增远端提交。
- [x] 工作区原有 96 个已跟踪改动、62 个未跟踪条目；功能与测试改动已整理为提交 `4d96bd0`（`feat: add lossless D3D11 paths and motion compensation for v2.0.2`）。`$null`、`参考用优秀mpv/` 保持未跟踪，不纳入提交。
- [x] 构建记录提交 `0bd47d5`；附注标签 `v2.0.2`（标签对象 `8a302f5b3c82bb29663370a725eb97e15029fcc0`，解引用到 `0bd47d5f384e0d6594fb0f2db7e0f6d30e29edf7`）已推送，远端标签与本地一致。

### 3.2 发布内容影响评估（大改动 Gate）

- [x] 命中：`portable_config/components.lock.json` 显示核心由 `v0.42.0-dev-g1eab28e7b` 升至 `v0.42.0-dev-gaf4a2cd74`（mpv `af4a2cd74`），libplacebo 由 `v7.391.0` 升至 `v7.420.0`；`mpv.exe`、`mpv-core.dll` 摘要变化，属于核心/运行时升级。
- [x] 许可阻断：`build-01-base.ps1` 将 `runtimes/ffmpeg` 整体写入 01 Base；`使用说明.txt` 写明含 GPL、version3、nonfree 组件且“仅限私人使用，请勿再分发”，`ffmpeg -L` 输出“not legally redistributable”，buildconf 含 `--enable-nonfree`、`--enable-libfdk-aac`。v2.0.1 公开包内同一路径也含相同说明与配置，问题并非 2.0.2 新引入。
- [x] 用户豁免：2026-12-25 明确回复“允许分发”“豁免门禁”；按用户决定继续，未修改流程。
- [x] 未命中项：包结构仍为 01→02→03→04，构建入口与 7-Zip 参数未改；02/03 输入未变，可按 4.1.1 复用；安装器仍为 0.3.20，无源码改动；未新增大型资源。

### 3.3 文档与记录

- [x] `README.MD` 已改为公开发布口径：公开包按 01→02→03→04 安装，个人全量包仅本地保留；保留 FFmpeg nonfree 许可提示与项目所有者分发决定。
- [x] `version/版本迭代记录.md` 已建立“当前版本 v2.0.2（正式发布）”，2.0.1 移入历史；`version/工作进度.md` 已追加公开发布条目。
- [x] `portable_config/.vanta-version` 与根 `.vanta-version` 均为 UTF-8 无 BOM、无换行、逐字节 `2.0.2`。
- [x] 已补 Release 链接与 ModelScope 结果（见第 6 至 8 节）。

### 3.4 功能验证

- [x] 复用 2026-12-25 已完成的 2.0.2 功能与私包验收：核心同版 4,712 次逐像素检查、三部实片标准/HQ 路径、两部 8K AV1 各 12 帧 P010 与独立软解参考一致；完整桌面/声音/播放菜单/核心运行时 FATE 与右方向键 WASAPI 回归通过（零重开、零欠载、零丢帧）。
- [x] 267 份 Lua、166 份 Python 语法检查、49 个变更文本 UTF-8 无 BOM 与 `git diff --check` 通过（2026-12-25 记录）。
- [x] 最终 01/04 的 `README.MD`、`mpv.conf`、`input.conf`、`components.lock.json`、`startup_format_logos.conf`、`evafast.lua`、`decode-performance.lua` 与工作区 SHA-256 一致；包内 `uosc.conf` 使用 `seek_mode=exact`、`destination_time=playtime-remaining`，本机保留 `keyframes`、`total`。

### 4. 构建

- [x] `build-01-base.ps1 -Version 2.0.2` 重建 01；`build-04-config.ps1 -Version 2.0.2` 重建 04。01/04 均在包内使用精确定位；本机配置在构建后恢复。
- [x] 02 双卷、03 单卷按 4.1.1 原样复用 v2.0.1；来源与副本 SHA-256 完全一致，来源与副本均通过 `7z t`；内部 README 保留 v2.0.1 文字。
- [x] `build-full-private.ps1 -Version 2.0.2 -CompressionLevel 3` 重建私包；共 14,808 个文件，5,759,890,557 字节。旧私包与校验文件备份到 `backup/20261225-before-public-2.0.2/`。
- [x] 安装器 0.3.20 未改动，沿用 `release/VantaInstaller-win-x64-v0.3.20.exe`（69,728,891 字节，SHA-256 `fe7d84c6…`）。

### 5. 构建后验证

- [x] 01、02 两卷、03、04、私包全部通过 `7z t`（退出码 0）。
- [x] 公开资产 SHA-256/字节：01 `422,281,406 / bffbba49…`；02 卷 1 `1,992,294,400 / ea74ab9d…`；02 卷 2 `1,220,891,116 / 939094b3…`；03 `1,942,954,173 / a92449d4…`；04 `9,110,192 / 702c5b95…`；安装器 `69,728,891 / fe7d84c6…`。私包 `5,759,890,557 / bf4319bf7d3a0e637ec79c5da2914ba79a90b126a6200ec3e31273713bbb03e8`（仅本地）。
- [x] 01 含 726 份启动素材（`script-assets` 731 个条目含目录）、`runtimes/ffmpeg/ffmpeg.exe`、`runtimes/omniphony/orender.dll`、`runtimes/av2/av2_decoder.dll` 与逐字节 `2.0.2` 的 `.vanta-version`；04 不含 `.vanta-version` 与 `script-assets`。
- [x] 01/04 门禁零命中：无 `release/`、`build/`、`tmp/`、`.git/`、`__pycache__`、`.pyc`、`.log`、根级 `backup/`、`window_state.conf`、Lossless/LSFG。公开资产均小于 2 GiB。
- [x] 私包门禁零命中；包含 Qwen 模型/运行时、安装器、版本标记；安装器 SHA-256 与 `release/` 候选一致。新私包与旧备份逐项对比仅 `README.MD` 变化，其余路径集合、大小与 CRC 一致，因此复用 2026-12-25 的解压版播放、CPU 语音识别 22/22 词与字幕显示验收。
- [x] 已清理 `tmp/package-build` 与空目录 `build/`；`release/` 保留本地产物与校验清单 `SHA256SUMS-v2.0.2.txt`、`mpv-full-private-v2.0.2.7z.sha256`；`tmp/release-2.0.2/` 保留验证证据。

### 6 至 8 节

- [x] 构建记录提交 `0bd47d5`；附注标签 `v2.0.2` 指向 `0bd47d5…`；`git push origin master --tags` 成功，`master` 与 `origin/master` 同步。
- [x] 正式 Release https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v2.0.2 ，`isDraft=false`、`isPrerelease=false`、`isLatest=true`；发布时间 2026-12-25 21:14:33（Asia/Shanghai）；恰好 6 个公开资产，无重复或私包；GitHub 返回的大小与 `digest` 全部匹配本地 SHA-256。
- [x] ModelScope `AerithDream/mpv-vanta-edition/v2.0.2/` 目录恰好 6 项，目录提交 `40edb728588ae69443b986cb3465689a38ef3a74`；六项匿名 Range 均 HTTP 206，`Content-Range` 总大小与 `X-Linked-ETag` 匹配本地 SHA-256，无私包。
- [x] `docs/modernization/release-results-v2.0.2.json` 已记录发布结果；发布结果记录提交并推送后确认 `master` 与 `origin/master` 同步。

## v2.0.2 右方向键长按倍速复核（2026-12-25）

用户反馈长按右方向键进入倍速和松开时音画同时短顿。复现后已解除冻结，完成修复、本机部署和同版本私包验收后重新冻结。旧私包、校验文件与修复前原件保存在 `backup/20261225-before-hold-speed/`。下方原记录保留，重打包结果以本节为准。

- [x] 第 1 至 3.2 节。已重读《发布流程.md》。用户指定保留 2.0.2、重打同版本私包、备份旧包。未变更核心、打包脚本、包结构或安装器，无新大改动，沿用本次 FFmpeg 路径豁免。工作区核对时 91 个已跟踪改动和 62 条未跟踪记录，`git fetch origin` 后 master 与 origin/master 同为 d7fdd44，领先及落后均为 0。保护既有改动，仅在本机操作。
- [x] 第 3.3 至 3.4 节。长按右方向键触发 evafast。修复前静音 WASAPI 复现两次额外打开、两次欠载、7 帧丢失。仅在倍速穿过常速边界时对 PCM 兼容格式复用当前设备，换片前恢复原策略。每 50 ms 按当前速度加 5.7% 或减 5.4%，修正减速误用加速步长。1 到 3 倍和返回各 20 步，未缩短缓冲，未改变音高修正。修复后 WASAPI 同样本零重开、零欠载、零丢帧。声卡测试静音，未做主观听感验收。
- [x] 第 4.1.1 节。核对 02 和 03 的输入与忽略目录，文件集合、字节数、CRC 和最新时间与原审计一致。分别为 10,544 和 2,076 个输入。核验 2.0.1 来源与改名复制后的各卷 SHA-256，原卷与复制卷的完整性测试均通过。已用旧私包的 2,191 项构建输入清单隔离构建，按用户最新要求同步当前起播徽标偏好（show_on_mouse=no），包内保留精确定位，本机仍为关键帧定位。相对于原私包，仅倍速脚本、倍速配置、徽标配置三项有变更。首次合并旧徽标的临时压缩已中止。
- [x] 第 3.4 节。267 份 Lua 语法检查及 `git diff --check` 通过。音频 FATE 长按、声道切换、关闭重开三项与独立参考一致。见 `tmp/finish/sound/run-20261225-200128-3516/`。长按前后对照见 `tmp/hold-speed-20261225/wasapi-comparison.json`。
- [x] 第 4 节。重建 01 和 04。沿用安装器 0.3.20，复用 02 双卷、03 单卷。仅在隔离副本中按 01、02、03、04 顺序合并，运行 `build-full-private.ps1 -Version 2.0.2 -CompressionLevel 3`。所有分层和安装器均小于 2 GiB。
- [x] 第 5 节归档。01、04、复用归档和私包通过 `7z t`。全部临时分层、安装器及最终私包的字节数和 SHA-256 已写入 `version/版本迭代记录.md`。与原私包逐文件对照，路径集合相同，仅前述 3 个文件变化。先验证原包备份及校验文件，再替换本地私包并复核 SHA-256。
- [x] 第 5 节目录与内容。已排除根目录备份、构建和发布目录、缓存、日志、个人窗口状态、调试产物和 LSFG，保留配置内三类开发备份。01 包含 726 份起播素材及豁免路径 `runtimes/ffmpeg/ffmpeg.exe`。01、私包、本机版本标记逐字节为 `2.0.2`。04 不含素材及版本标记。本机关键帧定位，01、04 及私包精确定位。沿用的 Max Shared FFmpeg 仅本机私用。
- [x] 第 5 节安装器及私包。空目录解压 14,808 个文件，逐项核对大小及 CRC，核验组件锁、Qwen 运行时及模型、安装器 SHA-256。验证安装器在空 .NET 根目录下自包含启动。解压版核心和三段 D3D11 实片标准与 HQ 往返、窗口变化和暂停恢复均通过。12 秒完整语音窗匹配参考 22/22 词，字幕已选中且渲染有像素变化。
- [x] 解压版实测。读取到并排、右上、白色、鼠标不重新唤出的徽标设置。静音 WASAPI 从常速到 3 倍并恢复，切换过程中没有重开、欠载或丢帧。已核验带字幕连续两次 1.25 到 1.5 倍往返、保留已有无缝音频设置、短按前进 5 秒和卸载恢复。证据见 `tmp/hold-speed-20261225/` 下的 `private-verified.json`、`delivery.json`、`playback.json` 及 `voice.json`。
- [x] 第 6 至 8 节。此次只交付本机私包及其校验文件，未提交、打标签、推送或上传。已更新进度、版本记录及测试报告。其余 10 个原有发布文件保持不变。

## v2.0.2 本地私包核验（2026-12-25）

### 范围与版本

- [x] 按用户最后确认的范围，只交付本机全量私包与校验文件。2.0.1 仍是最近一次公开版本。现有 Max Shared FFmpeg 含 nonfree 配置，使用说明限定为个人使用。本次不对外分发，01 至 04 只作为私包的临时输入。
- [x] 已完整阅读《发布流程.md》。版本号由用户指定为 2.0.2，安装器源码未改，沿用 VantaInstaller 0.3.20。本次已获第 3.2 节豁免，按现有 01 脚本实际使用的 `runtimes/ffmpeg/ffmpeg.exe` 验收。未修改流程。
- [x] 第 3.1 节检查时，`git fetch origin` 后 `master` 与 `origin/master` 均为 `d7fdd44`，领先和落后均为 0。当时 72 个已跟踪改动、53 个未跟踪条目。保留既有工作区、`$null`、`参考用优秀mpv/` 和本机 uosc 关键帧偏好。构建副本 01、04 使用 2.0.1 的精确定位。
- [x] 第 3.3 节已记录本轮变更。覆盖 D3D11VA 有效区域采样、动态上传、FP16 写出、参考白与交换链切换、软解资源预算、过载追赶、界面开销、日志及上游运动补偿。保留起播徽标，不改动态壁纸。

### 第 3.4 节回归与冻结条件

- [x] 核对上游 mpv `af4a2cd74` 和 libplacebo `aaafef9d3`，重放补丁，校验 8 份源码归档、38 个补丁、460 个固定输入和 762 个运行库文件。
- [x] 初版固定色域复制首帧曾差 679 个像素，重复静帧可稳定复现半精度写出偏差。已限定设备和驱动修复。新核心 81 组各四帧一致。VS 切换失败丢设置、连续操作回退和运动成本误计均已先复现再通过同一输入。
- [x] 干净重编、独立撤销测试注入后重编，mpv.exe、mpv.com、mpv-core.dll 与候选完全相同。运行库、音频、D3D11 与 Vulkan 的相关测试记录见[验证报告](../modernization/D3D11无损传输与播放优化-20261224.md)。
- [x] 真实播放发现杜比映射回退、uosc 补帧选中态缺失和显式硬解重载后沿用旧队列，均已在解冻期间修正。相同输入复核通过，补帧 16 步、杜比视界 6 组及原生菜单和 uosc 5 种连续状态符合参考。完整配置切换到 D3D11VA 回传时脚本正常、队列释放、无目标错误。脚本选项、267 个 Lua 文件、166 个 Python 文件和 `git diff --check` 通过。保留原本为 CRLF 的两份 CB1 补丁。
- [x] 两部 8K AV1 原片串行硬解 24 帧 P010 与独立软解参考相同。多进程同时高负载硬解时，直接用 FFmpeg 也记录到解码输出差异。此环境不作为无损验证条件，保留失败数据与使用限制。用户要求尽快完成，不重跑长时性能测试，旧性能只作历史参考。
- [x] 交付核心的 20 组同版对照全部通过。3,254 次主对照与 1,458 次静帧复核合计 4,712 次，像素差为零。其中三部实片在标准和 HQ 下共 12 组 144 帧。2026-12-25 按单路播放验收范围重新冻结本地 2.0.2。

### 第 4 至 8 节

- [x] 第 4.1.1 节复用输入审计已通过。02 共 10,544 个文件、4,605,720,826 字节，03 共 2,076 个文件、2,456,334,593 字节。逐文件 CRC、大小、文件集合、最新输入时间和来源卷 SHA-256 与 2.0.1 一致。旧归档已通过 `7z t`。
- [x] 01、04 在隔离目录与末组实片验证并行准备，重新冻结后核对分层输入。四份归档包括改名复用卷均已通过 `7z t`。01 有 726 个启动素材文件，04 无启动素材。01 和本机的版本标记均逐字节等于 `2.0.2`，04 无标记。01 包含指定的 FFmpeg 路径。各层保留配置目录的开发备份，排除根级归档、私有状态、生成物与 LSFG 残留。02 两卷、03 单卷、其余临时输入均小于 2 GiB。
- [x] 私包按 01 → 02 → 03 → 04 合并，采用 7-Zip 3 档无损压缩。归档完整性、空目录解压、逐文件清单与 CRC、逐项组件锁、2,076 个 Qwen 输入及安装器摘要均通过。安装器实际启动并从临时目录加载自包含运行库，未执行安装。
- [x] 新解压的播放器通过核心与音频检查、三种真实视频输入的模式往返及暂停恢复、CPU 语音识别与字幕显示。默认按语音断句得到 19/22 个词，和旧版相同组件直接运行的 SRT 逐字节一致，改用 12 秒整窗得到 22/22，保留原默认值。私包及各层大小和 SHA-256 见[版本记录](../../version/版本迭代记录.md)。分层与私包暂存目录已清理。根目录 release 新增私包及对应校验文件，原有 10 个文件共 11,156,461,423 字节，大小、SHA-256 与修改时间均未变化。
- [x] 第 6、7 节及第 8 节对外核验不在本次私包范围内。本次不提交、不推送、不建标签，不创建 GitHub Release，不同步 ModelScope。旧发布资产保留。

## v2.0.1 正式发布检查（2026-12-22）

### 3.1 工作区与 Git 状态

- [x] 起点 `master...origin/master` 在 `853dce7` 同步，`git fetch origin` 无新增远端提交。
- [x] 工作区改动分为此前功能修复、v2.0.1 版本与安装器记录、测试与构建记录；按“功能 → 构建记录 → 发布结果”分次提交。
- [x] `$null`、`参考用优秀mpv/` 保持未跟踪且不纳入提交。

### 3.2 发布内容影响评估（大改动 Gate）

- [x] 命中第 3.2 节：Omniphony 渲染器、C ABI、harletty-bridge 与 Dolby／DTS／IAMF 三桥升级，属于运行时升级。
- [x] 用户于 2026-12-22 明确回复“豁免 3.2，继续发布 2.0.1”，并指定发布完成后关机；按用户决定执行，未修改《发布流程.md》。
- [x] VantaInstaller 升级 0.3.19 → 0.3.20，按附属工具独立规则处理。

### 3.3 文档与记录检查

- [x] `version/版本迭代记录.md` 已建立“当前版本：v2.0.1”，v2.0.0 移入历史。
- [x] `version/工作进度.md` 已追加 v2.0.1 功能、构建与验证记录。
- [x] `README.MD` 已更新安装器文件名至 v0.3.20；包结构与安装顺序未变。
- [x] `docs/modernization/reuse-audit-v2.0.1.json` 保存 02／03 的 4.1.1 逐文件复用审计。

### 3.4 功能验证

- [x] 完整桌面 FATE 59/59 PASS，覆盖音轨、解码切换、HDR、CB1、菜单快捷键、全局配色和参考白。
- [x] 声音 FATE 7/7 PASS（`tmp/finish/sound/run-20261222-001128-480`），Omniphony E-AC-3、TrueHD、DTS、IAMF 输出与连续换轨正常。
- [x] 播放菜单 FATE、核心运行时 FATE 通过。
- [x] 213 个 Lua 文件 `loadfile` 语法检查、166 个 Python 文件 AST 语法检查通过。
- [x] 49 个变更文本文件 UTF-8 解码且无 BOM；`git diff --check` 通过。
- [x] `Ctrl+T` 在 SDR／HDR 下分别修改 `hdr-reference-white`／`target-peak`，`+1/-1` 往返、自动恢复、自定义输入和重启持久化均实测通过；`Ctrl+t` 仍轮转 `target-trc`。

### 4. 构建

- [x] `.vanta-version` 为 UTF-8 无 BOM、无换行、无尾随空格，内容逐字节 `2.0.1`。
- [x] 01 Base 使用 `build-01-base.ps1 -Version 2.0.1` 重建，含 `runtimes/omniphony` 19 个文件、`runtimes/av2` 3 个文件、`script-assets` 726 个文件和动态 FFmpeg 运行时。
- [x] 04 Config 使用 `build-04-config.ps1 -Version 2.0.1` 重建，排除 `.vanta-version`、`script-assets`、窗口状态与个人运行时文件。
- [x] 02 Extras、03 Qwen 按 4.1.1 原样逐字节复用 v2.0.0 归档，输入数量、字节数、最新修改时间与 CRC 审计一致。
- [x] 个人私包使用 `build-full-private.ps1 -Version 2.0.1 -CompressionLevel 7` 从 01→02→03→04 重建，并纳入 VantaInstaller v0.3.20。
- [x] VantaInstaller 0.3.20 Release 构建 0 警告 0 错误；UI layout、upgrade、content probe、upgrade files、navigation、release metadata 与独立启动全部通过（`tmp/installer-fate-v2.0.1.json`）。

### 5. 构建后验证

- [x] `7z t`：01、02 两卷、03、04、私包全部退出码 0。
- [x] 字节与 SHA-256：01 `422,341,793 / 9b1c73cb…`，02 卷 1 `1,992,294,400 / ea74ab9d…`，02 卷 2 `1,220,891,116 / 939094b3…`，03 `1,942,954,173 / a92449d4…`，04 `9,100,200 / 61285413…`，安装器 `69,728,891 / fe7d84c66a891329e18d99b5494325f421b6a4ce4b9497b01550228c88891dd2`，私包 `5,172,484,819 / d1ae5308cce4867ed172ebca0378fa48af6b5b328864020f269e73a175fdde78`。
- [x] 01 包内 `.vanta-version` 提取为恰好 `b'2.0.1'`；04 不含该文件。根目录本地副本一致。
- [x] 01／04 公开包门禁零命中：无 `release/`、`build/`、`tmp/`、`.git/`、`__pycache__`、`.pyc`、`.log`、项目根 `backup/`、`window_state.conf` 或第三方专有组件。
- [x] 公开资产均低于 GitHub 2 GiB 单文件限制；02 为两卷、03 为单文件。
- [x] 04 内 `audio-passthrough.lua`、`color-target.lua`、`uosc/lib/menus.lua`、`uosc/lib/theme.lua`、`input.conf`、`uosc-themes.json` 与工作区最终文件 SHA-256 完全一致。
- [x] 新解压 01＋04 最终构建完成 d3d11 × compat-hevc10／hdr10／hlg 共 3 组实际播放、标准／HQ 往返、窗口变化和暂停恢复，全部 PASS（`tmp/release-playback-d3d11-final-v2.0.1.json`）。
- [x] 驱动状态正常时的候选构建已完成 d3d11／vulkan 共 6 组（`tmp/release-playback-pkg-v2.0.1.json`）。最终复跑 Vulkan 时，本机 `vulkaninfo` 和根目录 `mpv.exe` 均独立复现 `vkGetPhysicalDeviceSurfaceCapabilitiesKHR ERROR_UNKNOWN`，属整机 Vulkan 驱动状态问题，不作为包内容失败；发布后关机重启可恢复驱动环境。
- [x] 私包文件集合与构建合并目录逐项一致，共 14,807 个文件；包内安装器 SHA-256 与 `release/` 候选一致。
- [x] 私包播放器实际加载 CPU Qwen 生成的 SRT 并显示 “The quick brown fox jumps over the lazy dog.”。

### 6. 提交与标签

- [x] 功能与版本记录提交为 `554ff0a`（`feat: fix shortcuts and unify interface controls`），构建与发布计划提交为 `a080216`（`docs: record v2.0.1 build, checksums and release plan`）。
- [x] 附注标签 `v2.0.1`（标签对象 `8eed7181ac11711d7f4794cad28a307ba8e643bd`）解引用到 `a0802169398401fba74af6ae395ef5cd8c61e762`；`master` 与标签均已推送，远端引用与本地一致。

### 7. GitHub Release

- [x] 正式发布 https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v2.0.1 ，`isDraft=false`、`isPrerelease=false`，GitHub API 的 Latest 返回 `v2.0.1`；发布时间为 2026-12-22 01:10:52（Asia/Shanghai）。
- [x] 恰好 6 个公开资产，无重复、无私包；GitHub 服务端字节数与 SHA-256 和本地清单逐项一致：01 `422,341,793 / 9b1c73cb…`、02 卷 1 `1,992,294,400 / ea74ab9d…`、02 卷 2 `1,220,891,116 / 939094b3…`、03 `1,942,954,173 / a92449d4…`、04 `9,100,200 / 61285413…`、安装器 `69,728,891 / fe7d84c66a891329e18d99b5494325f421b6a4ce4b9497b01550228c88891dd2`。
- [x] `mpv-full-private-v2.0.1.7z` 未上传 GitHub Release。

### 7.1 ModelScope 镜像

- [x] `AerithDream/mpv-vanta-edition/v2.0.1/` 恰好 6 项，目录提交为 `bcfa3e3d69a2c1e3ebec2639a56bb291e5503bb0`；六项匿名 Range 均为 HTTP 206，`Content-Range` 总大小及 `X-Linked-ETag` 与本地 SHA-256 逐项一致，无私包。

### 8. 收尾

- [x] Release／ModelScope 结果已写入 `docs/modernization/release-results-v2.0.1.json` 及中文记录，提交并推送后确认 `master` 与 `origin/master` 同步。
- [x] 发布完成后按用户要求关闭计算机。

## Yaozhi V1.1.8-3 跟进（2026-12-21）

- **范围结论**：本仓库单核心 mpv 可直接复用的部分已跟进，Yaozhi 1.1.8-3 的媒体库、账号、家庭影院与下载生态尚未整体移植。
- **Omniphony**：渲染器 0.8.0、C ABI 0.12、harletty-bridge 0.10.0。四个 DLL 与 1.1.8-3 包内文件一致：`orender.dll` `e27ae4afe35b020dded791b6c01e86d2d6a9817e35eb3d5020e0746aa6ff422e`，`harletty_dolby_bridge.dll` `03ea6917b1a0a5fe17ff1ef20023a136f0a48b7bb06f89f4b996b46e3ebe2865`，`harletty_dts_bridge.dll` `d744a80a4f6b097f73c8c218ad6afd7864d9691d4469876da766b098dbf0c063`，`harletty_iamf_bridge.dll` `7f9c50c9d7168ca9e182790af73e8e96ad8181213f79c853030f2eab573f77d2`。
- **验证**：`Test-OmniphonyRuntime.ps1` 校验 19 个文件通过；声音 FATE 7/7 PASS（`tmp/finish/sound/run-20261221-233416-5068`）。E-AC-3、TrueHD、DTS、IAMF 均由 orender 输出 12 声道，双耳输出 2 声道，同一进程连续五次换轨后 PID 与 12 声道输出保持。
- **其他复用项**：前向缓存已调低为 384 MiB，后向缓存调低为 64 MiB，前后合计 448 MiB，配合 120 秒预读；安装器滑块默认值和上限同步为 384／64 MiB。IPTV 独立短等待、快速切轨与直通恢复、音画时钟重新对齐、统计页估算帧数均已存在或补齐。
- **未移植**：海报墙推荐首页、实体收藏盒、Emby／本地媒体库 ClearLogo、在线字幕压缩包完整解包与多字幕选择、本地弹幕续集记忆、IPTV 订阅导入、手机遥控、115 网盘目录、ISO 错误分类与启动 Logo 遮挡专项。

## v2.0.0 正式发布检查（2026-12-20）

### 3.1 工作区与 Git 状态

- [x] `git status --short --branch`：分支 `master`，领先 `origin/master` 5 个提交，基点 `51cea9d`。
- [x] 经本机代理执行 `git ls-remote origin refs/heads/master`，远端仍为 `51cea9d`，无未合并改动（直连 github.com:443 被网络策略阻断，HTTPS 走 127.0.0.1:7897 代理）。
- [x] 未跟踪的 `$null`（早期误创建的产物）与 `参考用优秀mpv/`（外部参考副本）不纳入提交，保持原样。
- [x] 本轮改动按“功能提交 → 构建记录提交 → 发布结果提交”分组，未夹带无关修改。

### 3.2 发布内容影响评估（大改动 Gate）

- [x] 命中第 3.2 节：新增 `runtimes/av2` 运行库、更新 mpv 核心、修改 `compile-core.sh`／`manifest.json`／`build-01-base.ps1`，涉及核心运行时、构建脚本与基础包内容。
- [x] 用户于 2026-12-20 明确要求“正式发布 2.0.0，合入 AV2 解码，不考虑公开分发许可问题，强制发布”，并要求 Release Note 注明架构变化、推荐重新安装；据此按用户决定豁免本 Gate，未修改《发布流程.md》。

### 3.3 文档与记录检查

- [x] `docs/codex/STATUS.md`、`version/工作进度.md`、`version/版本迭代记录.md` 已记录本次改动与验证。
- [x] `README.MD` 已补充 AV2 解码说明，补丁数量由 22 更新为 23。

### 3.4 功能验证

- [x] AV2 标准 FATE 12/12 通过；用户 4K 10 bit 样片首组 161 帧、尾组 67 帧逐帧校验和与独立 AVM 参考一致；整片实时播放 111.08 秒、显示与解码掉帧均为 0。
- [x] 完整配置真实播放：d3d11／vulkan × compat-hevc10／hdr10／hlg 共 6 组，标准与 HQ 模式往返、窗口尺寸变化、暂停恢复全部 PASS（`tmp/release-playback.json`）。
- [x] Lua 211 个文件语法通过，Python 170 个文件语法通过，着色器引用与统计掉帧检查通过；`check-modernization.py` 末尾因缺少历史基线 `backup/modernization-20261004` 退出，属本机备份缺失，与本次改动无关。
- [x] 本次新增与修改文本文件均为 UTF-8 无 BOM；`tools/` 下为 LF，PowerShell 脚本沿用仓库既有 CRLF 约定。
- [x] `git diff --check` 通过。

### 4. 构建

- [x] 01 Base、04 Config 重建（核心与清单变化）；02 Extras、03 Qwen 输入未变，按 4.1.1 原样复用；`build-full-private.ps1` 重建个人私包；安装器沿用 v0.3.19。
- [x] 复用 02／03 时按 4.1.1 跳过总入口，改用 `build-01-base.ps1`、`build-04-config.ps1`、`build-full-private.ps1`，并在下文逐项核验。

### 5. 构建后验证

- [x] `7z t`：01 退出码 0，02 卷 1 退出码 0（同时校验卷 2），03 退出码 0，04 退出码 0，私包退出码 0。单独测试 02 卷 2 返回 2 属分卷非首卷的正常行为。
- [x] 哈希：01 `1253e48b…`（421,092,916 字节）、02 卷 1 `ea74ab9d…`（1,992,294,400）、02 卷 2 `939094b3…`（1,220,891,116）、03 `a92449d4…`（1,942,954,173）、04 `7fba99f7…`（9,094,106）、安装器 `0c24b8bb…`（69,728,587）、私包 `c8f7b9e8…`（5,170,013,796）。02／03 与上一版字节完全一致。
- [x] 门禁：01／04 均不含 `release/`、`build/`、`tmp/`、`.git/`、`__pycache__`、`.pyc`、`.log`；均不含项目根 `backup/`；01 不含 `window_state.conf`。
- [x] 01 含 `portable_config/script-assets/`（731 项）与 `runtimes/av2/`（DLL、配置、COPYING）；04 不含 `script-assets` 与 `.vanta-version`。
- [x] `.vanta-version`：包内提取为字节 `b'2.0.0'`（无 BOM、无换行、无前缀）；根目录本地副本一致。
- [x] 旧流程第 5 节的 `ffmpeg/ffmpeg.exe` 条目自 v2.0.0 单核心架构起由 `runtimes/ffmpeg` 取代，用户上一版已豁免该条，本次沿用。
- [x] 资产大小均低于 2 GiB；02 为两卷、03 为单文件。
- [x] 私包含 14,800 个文件，含 `runtimes/av2` 三文件；包内安装器 SHA-256 与 `release/` 候选一致（`0c24b8bb…`）。
- [x] 新解压的 01＋04 通过 d3d11／vulkan × compat-hevc10／hdr10／hlg 实际播放、模式往返、窗口变化与暂停恢复 6/6 PASS（`tmp/release-playback-pkg.json`），包内 `av2-runtime` 解码固定 AV2 样片通过。
- [x] 03 与上一版为同一归档（字节一致），语音识别验收沿用该归档既有结果。
- [x] VantaInstaller v0.3.19 与上一正式版本为同一二进制（SHA-256 `0c24b8bb…` 一致），其自包含启动验证沿用该版本既有结果；本轮未改动安装器源码。

### 6. 提交与标签

- [x] 提交顺序：功能 `e4b50ec` → 构建记录 `09e51f2`；标签 `v2.0.0` 指向 `09e51f2`。
- [x] `git push origin master` 与 `git push origin v2.0.0` 通过（本机 127.0.0.1:7897 代理），`git ls-remote --tags origin v2.0.0` 返回 `a7c1ac2ce921f6fabe48c2e9269f081b9d9b585e`。

### 7. GitHub Release

- [x] 正式发布（`isDraft=false`、`isPrerelease=false`）：https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v2.0.0
- [x] 上传 6 个公开资产，远端大小与本地逐项一致，无重复资产：01 421,092,916；02 卷 1 1,992,294,400；02 卷 2 1,220,891,116；03 1,942,954,173；04 9,094,106；安装器 69,728,587。
- [x] 未上传 `mpv-full-private-v2.0.0.7z`。
- [x] Release Note 只保留本次更新条目，逐行使用 `[新增]`／`[更改]`／`[移除]` 前缀，并写明“架构变化，推荐重新安装”。

### 7.1 ModelScope 镜像

- [x] 6 个公开资产已上传到数据集 `AerithDream/mpv-vanta-edition` 的 `v2.0.0/`，直链 HEAD 全部 `200 OK`，`content-length` 与本地逐项一致。

### 8. 收尾

- [x] 清理 `tmp/verify-pkg-v200`、`tmp/package-build` 等本次暂存；`release/` 保留本地产物与 `SHA256SUMS-v2.0.0.txt`。
- [x] 工作树仅余既有未跟踪项 `$null` 与 `参考用优秀mpv/`，`master` 与 `origin/master` 同步。

## AV2 解码性能评估与调优（2026-12-20）

- [x] 定位瓶颈。3840×2080 10 bit 24 fps 样片实测，播放 CPU 的约 97% 在 dav2d 解码，D3D11 输出只额外占约 3%（9.11 核对 9.36 核），适配器相对命令行解码器只多约 5%，因此优化集中在解码运行库。
- [x] 交付可调参数。`runtimes/av2/av2.conf` 支持 `threads`、`frame_delay`、`apply_grain`，缺省值等于原自动策略；文件缺失或键值非法时回退默认。构建脚本改为与核心一致的 `x86-64-v3` 基线，并一并输出配置文件。新 DLL 的 SHA-256 为 6E000B70E11D8E2CF957A741C131A71D3BEA2FAF6F54F17EA87F96A77D060137，配置为 24092029E69DDACDF46C8E87EC115C226DAE5484D92BF526E7A66A84DC17C2E1，旧 DLL 留在 backup/av2-20261220-142339。
- [x] 收益量化。同段落 20 秒窗口三次采样取中位：旧 DLL 187.25 CPU 秒，新 DLL 182.08 CPU 秒，约低 2.8%，两侧均为 0 掉帧。整片实时播放 111.08 秒放完 110.17 秒内容，显示掉帧与解码掉帧均为 0，见 tmp/av2-perf/full-result.json。
- [x] 线程实测（0–22 秒最重段落，D3D11，20 秒窗口）。自动 16 线程 9.11 核、380 ms/帧、0 掉帧；12 线程 8.29 核（少 9%）、346 ms/帧、无掉帧但落后实时约 3%；10 线程掉帧 5–8 次，跟不上。默认保持自动线程，配置文件注释写明取舍。
- [x] 否决项均实测。`frame_delay` 2/4/6/8 差异 1% 内；LTO 无收益，PGO 约 2%，`-funroll-loops` 无收益，均未采用；关闭汇编慢 47%，证明热点已由 SIMD 覆盖；限定 12 个性能核线程慢 12%，限定 4 个能效核只剩 13.8 fps。
- [x] 回归验证。AV2 FATE 12/12 通过；用户样片首组 161 帧与尾组 67 帧的逐帧校验和与独立 AVM 参考完全一致；`av2.conf` 删除后仍正常解码；精确跳转 0.1–5.5 秒，耗时与离上一个关键帧的距离成正比。
- [x] 核心未改动，`portable_config/components.lock.json` 不变；本次仍为本地部署，不涉及打包发布。完整方法与数据见 tools/core-build/overlays/av2/README.md。

## 可选 AV2 运行库本地部署（2026-12-20）

- [x] 根目录已换用含 AV2 薄适配器的 mpv-core.dll，SHA-256 为 4238841e32c8b24171734817f855c257e93af35ee1c6301212892d3f595654e4。7 项核心锁校验通过。旧核心和锁文件保存在 backup/av2-20261220-142339/。已打开的旧进程继续使用原映像，重新启动后使用新核心。
- [x] runtimes/av2 只含 COPYING 和 av2_decoder.dll，DLL 的 SHA-256 为 8e4ce456c68f64d2f239bfc160639e3bffbe4e25b4ddc7c30352e19706b8f4a2。独立脚本从固定 dav2d 源码重新构建得到相同哈希。清单 23 项补丁、459 项固定文件通过校验，重放补丁和覆盖层后 970 个源码文件按统一换行比较一致。
- [x] 本地根目录 mpv.com 通过 AV2 FATE 12/12，覆盖 8/10 位、三种彩色采样、IVF、裸 OBU、AV02 MP4、V_AV2 和 VfW MKV、AAC 与 SubRip 共存、PQ、隐式帧时间戳和定位。参考像素来自 AOM AVM v1.0.0。复跑说明见 tools/core-build/overlays/av2/README.md，日志见 tmp/av2-root-fate.log。
- [x] 用户 3840×2080、24 fps、10 位的 SVT-AV2 MKV 旧核心退出码 2。交付二进制空输出解出 2643 帧，耗时 88.54 秒，显示时间戳严格递增，最后两个压缩包间隔 167 毫秒。首尾两组共 228 帧逐帧校验与 AVM 相同。使用活动配置副本、关闭联网入口、空音频输出，独立桌面 D3D11 实时完整播放到 110.166667 秒，显示和解码丢帧计数均为 0。另两次短时跳转测试 D3D11、Vulkan 起播分别记录 1、3 帧显示丢帧，解码丢帧均为 0，55、4、108.3 秒定位和片尾排空通过。原片只有视频轨。日志见 tmp/av2-stage/ 下 full.log、gpu-d3d11.txt、gpu-vulkan.txt、root-d3d11.txt 和 *-pixels.log。
- [x] 同进程 AV2 → H.264 → AV1 → HEVC → VP9 → AV2 验证按需卸载及重载。移走独立目录后解码器列表与旧核心一致。正常、缺件、接口不兼容三种环境下，四种普通视频共 24 帧与旧核心一致。缺件和错误接口下 AV2 单视频样例退出码均为 2。对应记录见 tmp/av2-stage/ 下 compat-*.log 和 optional-*.log。
- [x] 根目录 Test-Core.ps1 和 9 项独立桌面播放场景通过，见 tmp/av2-core-test.log、tmp/av2-desktop-fate.log。实验性软件解码仍有早期草案样片不兼容，裸 OBU 只支持顺序播放。
- [ ] 正式打包和发布涉及核心、可选目录及新增许可，触发《发布流程.md》3.2，待维护者决定发布流程如何处理。此次仅完成本地部署。

## v2.0.0 本地构建（2026-12-20）

- [x] 3.1 构建前已执行 git status 和 git fetch origin，master 与 origin/master 在 51cea9d 同步。功能变更按项目目录整理为本地提交，排除参考播放器和根目录临时文件。原始清单见 tmp/release200/status-before.txt。
- [x] 3.2 用户明确豁免本版大改动。01 按当前单核心规则携带 runtimes/ffmpeg 全量组件。旧流程第 5 节中 gyan 检测版 ffmpeg/ffmpeg.exe 的路径已由新路径取代。FFmpeg Max Shared 包含 nonfree，本轮产物限本地使用。
- [x] 3.3 已更新版本记录、工作进度、README 与五字节版本标记，安装器沿用 v0.3.19。
- [x] 3.4 按 tmp/finish/expanded-evidence.json 复核 77 项独立桌面记录，212 个 Lua 文件语法和 298 个活动文本文件 UTF-8 无 BOM、LF 检查通过，核心清单 7 项 SHA-256 一致。git diff --check 通过。
- [x] 4.1 通过 build-all-packages.ps1 -Version 2.0.0 -IncludePrivate -CompressionLevel 3 完成全链路，02 和私包使用 3 级压缩。01、04 排除个人 DxDiag 报告，并将已退役的 LSFG 控制脚本移至根目录 trash。修正后重新生成 01、04，使用本轮全新构建的 02、03 再次运行 build-full-private.ps1。功能提交 65954c7，排除报告 7377187，移除失效入口 e05b764，测试更新 172e738。
- [x] 5.1 五个逻辑归档的 7z t 全部通过，02 从 .001 联测两卷。7 个物理产物的字节数与 SHA-256 见版本迭代记录和 release/SHA256SUMS-v2.0.0.txt。02 首卷最大，1,992,294,400 字节，各分包和安装器均低于 2 GiB。私包 5,756,799,925 字节。
- [x] 5.2 逐项检查包清单，未见根 backup、trash、release、build、tmp、.git、生成缓存、调试文件、窗口状态、用户历史目录文件、DxDiag 报告、LSFG 或 Lossless Scaling 组件。保留配置内开发备份和 pip 自带 operations/build 模块。未对全量 FFmpeg 作公开许可结论。
- [x] 5.3 01 含 script-assets、两项基本着色器、单核心和 runtimes/ffmpeg/ffmpeg.exe。按 3.2 豁免使用新路径，未添加旧版 ffmpeg/ffmpeg.exe。01、私包及工作区 .vanta-version 均为五字节 2.0.0。04 不含标记、素材、着色器、VS、字体、许可目录。安装器 v0.3.19 单文件独立启动，确认 Vanta Installer 窗口并正常关闭，退出码 0，私包内外哈希相同。
- [x] 5.4 依次合并 01～04 得 14,795 个文件，与私包的同名文件逐项比对大小和 CRC，差异 0。私包仅新增安装器和说明，共 14,797 个文件，解压为 9,458,279,969 字节。完整性检查与解压到空目录均通过。核对核心 7 项、Lua 运行库 3 项、FFmpeg 736 项和 Omniphony 12 项。所有 22 个补丁及 434 个固定输入在本机哈希匹配，其中 3 个 Lua DLL 依照仓库忽略规则仅在本地和成品内核对。最终合并目录 213 个 Lua 通过随包 LuaJIT 语法检查。
- [x] 5.5 03 共 2,078 项，其中 2,076 项逐一对照构建源 SHA-256，另核对生成的版本文件和 Python 导入路径。模型覆盖 CPU、Vulkan 与 Intel NPU，实测 CPU 4 线程。私包内置 Python、FFmpeg、Qwen 识别固定英文语音，mpv 实际显示两条字幕，81 个脚本加载。第二句漏识别开头的 Welcome，关键词和字幕时间验证通过，未按全文无误计。
- [x] 5.6 新解压 mpv 在独立桌面使用配置副本，禁用联网入口与媒体键，空音频输出。D3D11 和 Vulkan 分别播放 HEVC 10 位、HDR10、HLG，标准 → HQ → 标准、暂停恢复、尺寸调整共 6 组通过。Windows ACM 下 HQ 实际为 BT.709、FP16 scRGB，LUT 96×64×256，恢复后所有记录的色彩设置与切换前一致。双后端 6 次启动检查菜单、偏好、外部覆盖、源参数和重复切换。旧测试在解码完成前读取宽高且未计入 CB1 偏好，已按实际保存结构和就绪条件修正并复测。
- [x] 5.7 HQ 使用 test-color-config.py 的固定 16 色块、FFV1 编码回读和独立矩阵参考。8、10、12、16 位 × 601、709、2020 × 全／有限范围 × 两个后端共 48 组，GPU 高位深视频截图的 RGB 中心采样最大误差 82/65535，项目上限 128/65535，两后端各组最大误差一致。48 份日志无错误。此项为视频输出数值测试，未测物理屏幕色差、实机 HDR 切换或功放链路。
- [x] 5.8 build 为空，本版暂存已移出 tmp/package-build。系统阻止批量删除，暂存与旧归档保留在 trash/release200-staging（25,627,608,023 字节）。证据目录 tmp/release200，含 test-0～4、files-0～4、union-final.json、playback.json、modes-results.json、color-grid-*/metrics.json、recognized.srt 与 subtitle-result.txt。
- 6–8 本次仅保留本地提交和构建记录。标签、推送、发布、上传及镜像同步均在本轮范围外。工作区保留既有未跟踪项 $null 和参考用优秀mpv/。

## 2026-12-19 扩展场景复核

本轮汇总 77 个不同用例。按场景保留最后一次通过的实测记录，修复后的定向复测替换早先失败记录。测试使用生产启动器和核心、隔离配置副本、独立 Win32 桌面与空音频输出。完整索引见 tmp/finish/expanded-evidence.json。

| 用例组 | 通过 | 核对内容 |
| --- | ---: | --- |
| 桌面播放 | 55/55 | 解码、切片、混合媒体、EOF、字幕重载、队列增删、截图、色彩管线、统计页及滤镜组合 |
| 续播与书签 | 7/7 | 特殊路径、同名条目、短暂和持续占用、保存时外部追加 |
| 菜单布局 | 5/5 | 小窗口、竖屏、宽矮窗口、逐级返回、搜索取消 |
| 音频 | 6/6 | 升混退出、切轨声道、响度与 EQ、空间模式及手动选择优先级 |
| 追剧 | 4/4 | 片头片尾、章节、跨季队列、手动选轨 |

调色写入失败时恢复画面属性及菜单值，文件解除占用后可重试。首次管线测试有一次读取状态文件大小失败（Windows 错误 6），独立文件读写和原场景复测均通过，触发条件尚未确定。文件占用复现的错误 5 另有专门回归。生产日志和参考核对依据见 tmp/parallel-swfazqjd。实际扬声器、HDMI TV-led 和 HDR 刷新率切换仍需对应设备实测。公开发布仍受第 3.2 节及随包 FFmpeg 许可限制。

## 2026-12-19 独立桌面回归与本地 FFmpeg 全量归档

- 3.1 本地 master 与已获取的 origin/master 左右差异为 0/0，工作树中有移植、构建、测试与本地参考目录等未提交内容。
- 3.2 本轮涉及单核心、启动器和动态运行库、基础包依赖及第三方许可，正式发布仍需项目所有者决定流程调整或豁免。FFmpeg 启用 nonfree，按随包说明限个人使用。
- 3.3 本地验收记录已更新。当前工作范围为本地测试与独立 FFmpeg 归档。
- 3.4 生产目录启动器、单核心和隔离配置在隐藏 Win32 桌面通过 24 种场景，每种 1 次，最多 8 个并发。见 tools/test-desktop-playback-fate.py 和 tmp/parallel-tttyql50。失效文件用例精确匹配两条预期错误并核对下一项实际播放。快速旋转后截图、暂停置顶、菜单首键及片头编辑器 Esc 时序已修复。212 个活动 Lua 文件通过 loadfile，22 个补丁和 434 个构建固定输入校验通过。
- 补测中用户反馈工作桌面弹窗，已关闭这一批四个代理并复核相关进程。应用与防火墙日志无法指认来源。四组附加用例仍需核对，重点为多列布局、音频解码器状态及中断的跨进程与章节测试。主场景结果仅覆盖上列 24 项。
- 4–5 独立工具归档 release/ffmpeg-9.1.git-maxzr-0fdbea2f-win64-v3-max-shared-full-private.7z，326665162 字节。SHA-256 为 a3070af55f3738e35ee1467c093e2e22eb7f1cdd5d655399e9ef9cafe64e6e3b。7z t、解压目录 736 项固定哈希及清单本身、三工具版本、12 帧 MPEG-4 样例和 HEVC 10 位 + AAC 转码回读通过。含 VVC 编解码，当前 FFmpeg 工具未列出 AV2 编解码器。
- 6–8 mpv 版本、整套发布包验收、提交、标签、上传和发布后流程留待正式发布。

## v1.7.2 发布检查（2026-12-17，Asia/Shanghai）

- [x] 3.1 Git：`master...origin/master` 同步；功能提交后工作区仅剩发布记录。
- [x] 3.2 Gate：用户已明确豁免核心运行时与构建脚本大改动，授权发布 v1.7.2；未修改《发布流程.md》。
- [x] 3.3 文档：`version/版本迭代记录.md` 当前版本更新为 v1.7.2，`version/工作进度.md` 追加记录；README 同步版本与 18 个补丁。
- [x] 3.4 验证：10 项 CB1 FATE、核心运行时 FATE、Lua 加载、菜单层级、`git diff --check` 通过。
- [x] 4 构建：`01/02/03/04` 与私包全部按 1.7.2 重建；安装器沿用 v0.3.19（无源码改动）。
- [x] 5 归档：01／02 分卷／03／04／私包 `7z t` 全部通过；公开门禁零命中。
- [x] 5 版本标记：01 与私包内 `.vanta-version` 逐字节为 `1.7.2`（5 字节，CRC F87A159F），04 不含；根副本同步为 `1.7.2`。
- [x] 5 素材：01 含 `script-assets` 与 `ffmpeg/ffmpeg.exe`，04 排除；01／04 均无 `window_state.conf`。
- [x] 5 安装器：v0.3.19 从独立目录启动存活，私包内 SHA-256 与 `release/` 一致。
- [x] 5 私包：按 01→02→03→04 覆盖合并，仅额外包含安装器与私包说明；CPU Qwen 识别固定 TTS 语音并生成 SRT。
- [x] 5 实播：01＋04 解压在独立桌面以 D3D11 播放，`--cb1-stability` 默认 yes，菜单为 `色彩 → CB1 杜比视界 → [开关, 防跳变]`，无错误。
- 说明：本轮未做双份完整可复现核心构建；核心与包均为本机增量构建并通过上述运行验收。临时验证目录位于 `tmp/pkgtest-172`、`tmp/privcheck` 等，未进入任何包。
- 7 发布：GitHub Release v1.7.2 正式发布并设为 Latest，6 个资产服务端大小与 SHA-256 全部一致；标签指向 `b4896e7`。
- 7.1 ModelScope：`AerithDream/mpv-vanta-edition/v1.7.2/` 六个资产上传完成，匿名 Range 全部 HTTP 206，大小与 `X-Linked-ETag` 一致。
- 8 收尾：发布结果写入 `docs/modernization/release-results-v1.7.2.json`；私包仅本地保留。

## 发布前置检查（v1.7.2，2026-12-17，暂停于 3.2 门禁）

- 3.1 Git：`master...origin/master` 无领先／落后；`git fetch origin` 无新提交。工作区有本次 CB1／uosc 改动未提交，需按功能提交整理后才能发布。
- 版本：当前 `portable_config/.vanta-version` 为 `1.7.1`，最新标签 `v1.7.1`，按 Z+1 目标为 `1.7.2`。
- 3.2 大改动评估：**命中**。本次包含新 mpv 核心（`mpv.exe` 3AD9F7BC…5AD6DE0，含新 `--cb1-stability` 渲染选项与防跳变重写）、新增核心补丁与 FATE 参考、`tools/core-build/manifest.json`／`Build-Core.ps1` 变更。属于“mpv 核心、运行时升级/更换”和“构建脚本、产物生成方式修改”。
- 3.3／3.4 尚未执行。按《发布流程.md》第 9.3 条，命中 3.2 时必须停止发布并汇报，由用户决定豁免或修正流程；本次未修改《发布流程.md》，未构建、未打标签、未上传、未关机。
- 参考先例：v1.7.1 记录中用户曾明确指定 Z+1 并豁免 3.2 核心运行时门禁。

## uosc 子菜单悬停延迟调整（2026-12-17，Asia/Shanghai）

- `portable_config/script-opts/uosc.conf` 的 `menu_submenu_delay` 由 `0.1` 降至 `0.05` 秒，鼠标停在含子菜单项上时弹出更跟手。`0` 表示立即展开，键盘导航不受影响。
- 以整合配置在独立桌面加载 uosc 验证，无 Lua 错误；菜单数据正常生成。本次仅改配置，未改核心。

## CB1 菜单层级整理（2026-12-17，Asia/Shanghai）

- 「画面 > 色彩」中的 CB1 项改为子菜单「CB1 杜比视界」，内含「开关」与「防跳变」两个勾选项。开关对应新增 `toggle-cb1` 消息，在 CB1 与标准模式之间切换；防跳变沿用 `cb1-stability toggle`。
- 使用 mpv 原生 `menu-data` 验证层级为 `色彩 → CB1 杜比视界 → [开关, 防跳变]`，两项均按当前状态勾选；运行中切换 CB1 开／关往返正常，偏好仍保存为 CB1 且防跳变开启。
- 本次仅改菜单与脚本，核心 `mpv.exe` 保持 SHA-256 `3AD9F7BCCB231E4998EC1B5AD61EF37D3B97D15970D1C6E8C5D691B5F5AD6DE0`，未重新构建。未提交、打包或发布。

## CB1 防跳变开关（2026-12-16，Asia/Shanghai）

- 新增核心选项 `--cb1-stability`，默认 `yes`。关闭时 `cb1_stabilize` 完全跳过，不采样、不读回、不改写曲线，输出回到未加保护的 CB1。菜单「画面 > 色彩 > CB1 杜比视界 > 防跳变」、`script-message cb1-stability toggle|on|off` 均可切换，状态显示在 `Ctrl+Alt+0` 状态页。
- 开关偏好写入 `files/color-pipeline-preferences.json` 的 `stability` 字段，与色彩模式一起启动恢复；旧文件缺少该字段时按默认 `yes` 处理。
- 新增 `fate-cb1-off-sdr`／`fate-cb1-off-hdr10`，以 `--cb1-stability=no` 播放 `samples/cb1-stability.mkv`，参考来自未加保护的原始核心。全部 10 个 CB1 FATE 目标在独立桌面 PASS。
- 根目录 `mpv.exe` 替换为 160,033,280 字节、SHA-256 `3AD9F7BCCB231E4998EC1B5AD61EF37D3B97D15970D1C6E8C5D691B5F5AD6DE0`；`mpv.com` 未变。上一版核心备份在 `backup/core-before-cb1-switch-20261216/`。
- `manifest.json` 更新 `mpv-cb1-stability.patch` 哈希，`build_id` 为 `vanta-core-1.7.1-cb1-stability-2`。仍未做两次独立完整可复现构建，未提交、打包或发布。

## CB1 防跳变保真度重写（2026-12-16，Asia/Shanghai）

- `tools/patches/cb1/mpv-cb1-stability.patch` 重写为异常优先：分别记录原始曲线请求和已应用曲线，正常帧直接使用 CB1 完整渲染计划。每帧在重塑前合并采样 32×18 亮度与色度点，仅对突变候选回读；以亮度、色度、局部结构和直方图排除真实切镜，再用 16 个灰阶探针按画面亮度分布估算映射曲线变化。只有确认异常时才启动限速恢复。CB1 的 SDR 与 HDR10 两条路径均无条件启用，无关闭开关。
- 新增固定 FATE：`cb1-stability-*`、`cb1-fidelity-*`、`cb1-cm4-*` 共 6 个目标，`CB1_SUNRISE` 可选注册 2 个本地日出目标。正常彩条（CM v2.9 与 CM v4.0，含 L2／L8）以未加保护核心为参考，逐帧比对 16 位 RGB48 全字节 SHA-256；HDR10 CM v4.0 同时断言 L8 实际应用。日出片段以 12 月 16 日上一版核心为参考，覆盖 6309.303 秒起 80 帧及下一镜头首帧。
- 独立 Windows 桌面实测：FFmpeg 原生 Makefile 的 8 个目标全部 PASS；正常彩条无 `guard=1`，软解与 D3D11VA 硬解逐帧一致；日出三处元数据跳变（6310.262／6310.888／6311.430）继续被抑制，6312.598 切镜立即采用新参数；日出 SDR 相邻帧最大跳变 0.3526（原始 CB1 29.8 量级），HDR10 0.1746。
- 实时播放 1920×802、D3D11VA、221 帧：显示与解码掉帧均为 0，无探测失败和渲染错误。整合配置启动复测为 CB1／SDR，77 帧保护记录，0 错误。
- 根目录 `mpv.exe` 已替换为 160,033,280 字节、SHA-256 `2FEFA3A40B2CB756499FA3191473F3C9882EE972503D51071913EC68202BE36F`；`mpv.com` 保持 `9DB0CA42…3EBA2DAF6`。旧核心与 8 项报告保存在 `backup/core-before-cb1-fidelity-20261216/`。
- `manifest.json` 补丁总数 18，`build_id` 为 `vanta-core-1.7.1-cb1-stability-1`。本次为现有构建树增量编译，未做两次独立完整可复现构建，`core-build-repro` 历史哈希仍指向 12 月 12 日产物。未提交、打包或发布。

## 自定义核心源码可复现构建（2026-12-12 19:35，Asia/Shanghai）

- 新增 `tools/core-build/` 固定构建套件，锁定 mpv `1eab28e7b5`、FFmpeg `e9abcb89`、libplacebo `c2cf6e72`、davs2、uavs3d、libsixel、libaribcaption、subrandr、AviSynth+ 头文件、AMF 头文件、CUDA Runtime `12.9.79`、Rust `1.100.1-x86_64-pc-windows-gnu`、17 个补丁及全部归档 SHA-256。
- MSYS2 工具链从官方基础归档 `msys2-base-x86_64-20261120.tar.xz` 和 381 个锁定包恢复。`Fetch-Msys2Packages.ps1` 校验包与签名缓存，`Bootstrap-Msys2Toolchain.ps1` 在外部 runner 中安装并以 `--noscriptlet` 避开 `msys2-runtime` 自替换停滞，再逐行核对 `pacman -Q` 和编译器版本。
- 首次空前缀构建发现旧开发快照中的 UCRT64 Vulkan 头文件为手工残留，包数据库没有对应记录。现补入 `mingw-w64-ucrt-x86_64-vulkan-headers 1~1.4.357.0-1`，包体 1,769,549 字节，SHA-256 `96749E9C3C10BD7DD6624530006B4ED5C165C0F1BC37125522E046C63AED649C`；重建空工具链后 libplacebo 配置通过。
- 两次构建分别位于 `C:\VantaCoreBuild\repro-final-clean-a` 和 `repro-final-clean-b`，均从空源码、空依赖、空 Meson／Cargo target 开始。六个产物逐字一致，`mpv.exe` 为 160,027,136 字节、SHA-256 `7cac43dd1963acb8e818a6b3b4e95fe4f42c21f3625dfbfa74b7aa4bae666286`，`mpv.com` 为 `f4154fec79e8e771e8442bea248fb5c6b369955b019b4ec13fd24d910ae003c8`。
- 正式入口改为在继承 `SOURCE_DATE_EPOCH=1765411200` 的环境中执行 Meson `strip=true` 的 `ninja install`，并从安装前缀取用 `mpv.exe`／`mpv.com`。两份 PE TimeDateStamp 为 `0x693A0980`，CheckSum 随最终字节一致。`BUILDINFO.json` 使用固定 UTC 时间且不再包含物理构建根。
- `Test-ReproducibleBuild.ps1` 对照 `ref/core-build-repro` 的六项大小与 SHA-256 全部 `PASS`。源码归档下载增加三次重试和 `.partial` 原子落盘，首次构建 B 遇到的 TLS EOF 已在该入口内恢复并继续通过。
- 最终构建 B 通过核心运行时 4 项、HDR 字幕 D3D11／Vulkan 各 17 行、内封字幕缓存 D3D11 `files/disc/limits/network/settings`、Vulkan `files/disc/network`、HQ 静态 HDR 12 项、HQ 输出 75 项及 HDR10+ 场景信令。强制 RGBA OSD 仍为 `before=203 after=400`。
- 最终 `mpv.exe` 的 PE 头包含 `HIGH_ENTROPY_VA`、`DYNAMIC_BASE`、`NX_COMPAT`，TimeDateStamp 为 `0x693A0980`。根目录 `mpv.exe`／`mpv.com` 仍为 `33DB017C…07960E3D`／`9DB0CA42…3EBA2DAF6`，本轮未替换。
- 构建链、可复现 FATE、工具链恢复与边界记录在 `tools/core-build/README.md`、`tools/fate/README.md` 和 `docs/modernization/核心源码可复现构建-20261212.md`。本轮未替换根目录 `mpv.exe`／`mpv.com`，未修改《发布流程.md》，未创建 Release 或上传资产。

## 安装器 0.3.19 覆盖 v1.7.1 Latest（2026-12-12 18:30，Asia/Shanghai）

- 已完整阅读《发布流程.md》。本次仅替换安装器资产并重打个人私包，VantaInstaller 独立版本迭代不触发 3.2 大改动 Gate；未修改流程文件。
- 3.1：开始 `git status --short --branch` 为 `master...origin/master` 0/0，HEAD `332ab7a`；本安装器网络统一改动作为功能提交，发布记录另提交；不夹带另一条核心源码可复现构建工作区的未完成改动。
- 3.3～4.1：安装器版本 `0.3.19`，单文件自包含候选 69,728,587 字节，SHA-256 `0C24B8BBF6555E9216CCFDDBD73D69F3B410D1F32C9410B544B8AF8F48B05230`，FileVersion `0.3.19.0`；从仅含 exe 的独立目录启动，窗口标题 `Vanta Installer`，正常关闭退出码 0。
- 3.4／5：Release 构建 0 警告 0 错误；`vanta-ui-layout` 3 项、`vanta-upgrade` 16 项、`vanta-upgrade-probe` 13 项、`vanta-upgrade-files` 1 项、`vanta-navigation` 2 项、`vanta-release-metadata` 5 项通过。01～04 公开包未改动。
- 网络审计：`UpdateService` 版本/Release 元数据改为 ModelScope 数据集目录优先、GitHub API 兜底；一键升级下载、内容探测和安装器自更新均固定 ModelScope→GitHub；设置页下载按首选镜像后 ModelScope→GitHub 自动降级。
- 7：GitHub v1.7.1 已上传 0.3.19、删除 0.3.18；仍为正式 Latest，恰好 6 个资产，远端 digest 与本地一致，匿名 Range 返回 HTTP 206（0-0/69728587），旧 0.3.18 地址 404。Release Note 已更新 0.3.19、SHA 和网络统一说明。
- 7.1：ModelScope `v1.7.1/` 已上传 0.3.19、删除 0.3.18；目录重新列出仅一个安装器。0.3.19 匿名 Range 返回 206、`Content-Range=bytes 0-0/69728587`、`X-Linked-ETag=0c24b8bb…5230`，0.3.18 旧地址 404；删除提交 `da34a4580ef71e7e8b73428ca31fc463869e705b`。
- 8：个人私包已重打为 `release/mpv-full-private-v1.7.1.7z`，4,893,504,039 字节，SHA-256 `B05CFB2F7C748D979E737FE3ABD01CFFCFD0326C008E62F9E1379B16255DC6F5`；`7z t` 通过（13,957 文件／7,673,991,612 字节），01→02→03→04 并集 13,953 项无缺失，私包额外仅 0.3.19 安装器和私包说明，根 `README.MD` 按当前发布说明刷新。旧私包与旧校验单归档在 `backup/private-v1.7.1-installer-0.3.18-20261212/`。私包仅本地保留，未上传。

## 安装器 0.3.18 覆盖 v1.7.1 Latest（2026-12-12 17:35，Asia/Shanghai）

- 已完整阅读《发布流程.md》。本次仅替换安装器资产，VantaInstaller 独立版本迭代不触发 3.2 大改动 Gate；未修改流程文件。
- 3.1：0.3.18 代码提交 `c3e6482`，随后提交发布记录与 README；未夹带另一条核心源码可复现构建工作区的未完成改动。
- 3.3～4.1：安装器版本 `0.3.18`，单文件自包含候选 69,725,438 字节，SHA-256 `752448E95C888C1D6672F4854945C9DED8A826583619B0CF11010832D4D18E68`，FileVersion `0.3.18.0`；从仅含 exe 的独立目录启动，窗口标题 `Vanta Installer`，正常关闭退出码 0。
- 3.4／5：Release 构建 0 警告 0 错误；`vanta-ui-layout` 3 项、`vanta-upgrade` 16 项、`vanta-upgrade-probe` 13 项、`vanta-upgrade-files` 1 项、`vanta-navigation` 2 项通过。01～04 公开包未改动。
- 真实升级验证：0.3.17 首次实跑暴露 GitHub 资产头尾读取超时和 7z 空文件 CRC 误判；0.3.18 改为内容探测 ModelScope 优先、GitHub 兜底，并将 0 字节文件按 CRC=0 处理。隔离 v1.7.0 安装一键升级实测 45 秒完成：`[02]` 跳过 2.57 GB、`[03]` 跳过 1.81 GB，下载目录仅含 01/04，最终版本 1.7.1。日志保存在 `tmp/upgrade-live-test-log-0.3.18-final.txt`。
- 7：GitHub [v1.7.1](https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.7.1) 已上传 0.3.18、删除 0.3.17；仍为正式 Latest，恰好 6 个资产，无重复安装器。远端 digest 与本地一致，匿名 Range 返回 HTTP 206（0-0/69725438），旧 0.3.17 地址 404。Release Note 已更新 0.3.18、SHA 和实测结果。
- 7.1：ModelScope `AerithDream/mpv-vanta-edition/v1.7.1/` 已上传 0.3.18、删除 0.3.17；目录重新列出仅一个安装器。0.3.18 匿名 Range 返回 206、`X-Linked-ETag=752448e9…8e68`，0.3.17 旧地址 404。
- 8：个人私包已用 0.3.18 重打为 `release/mpv-full-private-v1.7.1.7z`，4,893,587,932 字节，SHA-256 `3b174fefadd0936c8a4b1f1af5c688d089aa8226816f19c79bfb7cc399337ccd`；`7z t` 通过，01→02→03→04 并集 13955 项逐项大小／CRC 无差异，私包仅额外包含 0.3.18 和私包说明。旧私包与旧校验单归档在 `backup/private-v1.7.1-installer-0.3.17-20261212/`。私包仅本地保留，未上传 GitHub／ModelScope；本轮仅安装器变化，未重复完整实播。
- 收尾：`release/SHA256SUMS-private-v1.7.1.txt`、`docs/modernization/release-results-v1.7.1.json`、`version/版本迭代记录.md`、`version/工作进度.md` 和 `README.MD` 已同步；公开校验单未变；安装器候选同时保留在 `VantaInstaller/publish/win-x64-v0.3.18-verify/` 和 `VantaInstaller/publish/win-x64/`。构建暂存和临时 ModelScope SDK 已清理；最终实跑日志保留在 `tmp/`。

## 安装器进度条与版本号布局（2026-12-12，Asia/Shanghai）

- 一键升级页原先进度条使用 WPF-UI 默认模板，在 Mica／半透明卡片上轨道发透，百分比文字与背景对比不足。现在 App.xaml 统一覆盖 `ProgressBar`：不透明浅灰轨道 `#FFEDE9F7`、品牌紫填充 `#FF8A6BF8`、细边框，并通过 `PART_Track`／`PART_Indicator` 保留真实进度宽度。
- 安装页百分比改为浅紫底深紫字徽标，当前状态和文件文字显式使用深色；设置页下载百分比也改为深色，避免跟随主题资源变成白字。
- 左下版本号容器左边距由 13 调整为 25，与 `VANTA` 标题和导航文字内容左缘对齐。
- 新增 `vanta-ui-layout` 固定样本 FATE 3 项，实际套用 App.xaml 样式并核对 0／50／100% 填充宽度、轨道／填充／百分比颜色和版本号左边距；Release 构建 0 警告 0 错误。
- 应用版本继续升至 `0.3.18`，候选为 `release/VantaInstaller-win-x64-v0.3.18.exe`，69,725,438 字节，SHA-256 `752448E95C888C1D6672F4854945C9DED8A826583619B0CF11010832D4D18E68`，FileVersion `0.3.18.0`。已覆盖 v1.7.1 Latest 和 ModelScope 同名安装器，详见顶部发布记录。

## 安装器一键升级内容核对（2026-12-12，Asia/Shanghai）

- 复现并定位 02/03 反复提示“内容有变化或无法确认本机包来源”的原因：v1.7.1 的 02/03 重新压缩过，与 v1.7.0 相比 02 的 10527 个文件里只有 `EXTRAS-README.txt` 的 CRC 改变，03 的 2078 个文件里只有 `Qwen-ASR/PACKAGE.txt` 的 CRC 改变，其余内容完全一致。安装器原先只比较整包 SHA-256，因此把仅版本横幅变化误判为内容变化。
- `UpgradePackagePlanner` 在来源归档 SHA 不同后增加内容核对：只通过 HTTP Range 读取远端 7z 前 32 字节和尾部最多 4 MiB，列出归档文件清单，再与本机文件大小和 CRC-32 对照；全部一致才跳过整包下载，真实差异、缺文件、解压中断或远端不支持 Range 时仍下载整包。
- 新增 `Crc32`、`UpgradePackageContentProbe` 和安装器内容探测 FATE；更新 `vanta-upgrade` 固定样本/参考输出至 16 项，新增 `vanta-upgrade-probe` 13 项，覆盖单卷、分卷、大于 4 MiB 的头尾读取、小归档完整读取、仅版本横幅、0 字节文件、真实内容变化、缺文件、缺失版本说明、来源 Release 不可用、本机额外文件、04 覆盖的共享脚本和 Faster-Whisper 旧包。内容探测范围请求现固定 ModelScope 优先、GitHub 兜底。
- 验证：`python -X utf8 tools/test-vanta-upgrade-fate.py` 16 项通过；`python -X utf8 tools/test-vanta-upgrade-probe-fate.py` 13 项通过；`dotnet build VantaInstaller/VantaInstaller.slnx --configuration Release` 0 警告 0 错误。后续界面与探测修复统一升到 0.3.18 发布。

## v1.7.1 正式发布（2026-12-12，Asia/Shanghai）

- 标签 `v1.7.1` 指向功能、测试与构建记录提交 `e3f2d976a03243af9b6ed5f304015e89544e05f1`，并已随 `master` 推送至远端。
- GitHub Release [v1.7.1](https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.7.1) 已正式发布，状态为非草稿、非预发布并设为 Latest；6 个公开资产的服务端大小和 SHA-256 与本地清单全部一致。
- ModelScope 已上传到 `AerithDream/mpv-vanta-edition/v1.7.1/`，6 个公开资产的匿名 Range 请求均返回 HTTP 206，完整大小和 `X-Linked-ETag` 均与本地 SHA-256 一致。
- 个人私包 `mpv-full-private-v1.7.1.7z` 仅保留在本地，未上传 GitHub Release 或 ModelScope。
- 发布核验结果已写入 `docs/modernization/release-results-v1.7.1.json`，公开与私包校验单分别位于 `release/SHA256SUMS-v1.7.1.txt` 和 `release/SHA256SUMS-private-v1.7.1.txt`。

## 发布前安全与稳定性审计（2026-12-11 21:25，Asia/Shanghai）

- 用户明确豁免《发布流程.md》第 3.2 节大改动 Gate，并要求发布前不得存在已知 bug 或漏洞。本轮以该条件继续审计，未修改发布流程。
- 发现并复现一个真实功能缺陷：启用 `--force-rgba-osd-rendering=yes` 后，BGRA OSD 只应用文本字幕峰值，`osd-hdr-peak=400` 前后读数均为 203 nit。修复为按 `SUB_LAYER_TEXT`／`SUB_LAYER_OSD` 分别取文本与界面峰值，并加入 `force-rgba-osd before=203 after=400` 固定 FATE 行。
- 修复版 `mpv.exe` SHA-256 为 `33DB017C7237A3E71D59DBDA4C2A03DD1E7573AEC9129469F723CADD07960E3D`，大小 192,425,438 字节；`mpv.com` 保持 `9DB0CA427568A85858784C5ADC6DF9B9CE24FB8E039006211C8EC8E3EBA2DAF6`。更新后 `hdr-subs.patch` 为 359 行，SHA-256 `3FF3F5A240F0F8B003710D1DADFDE266FF1D726FBF5F77FF0DA0220CD031D771`。
- HDR 字幕 FATE 的 D3D11、Vulkan 各 17 行逐字匹配参考，覆盖文本／图形／OSD 独立亮度、色彩空间自动判断、主副轨、强制 RGBA OSD、首次设置、重启记忆与自动恢复。HQ 静态 HDR 12/12、HQ 输出 75/75 通过。
- 内封字幕缓存 FATE 的 D3D11 `files`、`disc`、`limits`、`network`、`settings` 与 Vulkan `files`、`disc`、`network` 全部逐字匹配参考。新增 `settings` 用例从真实菜单命令写入偏好文件，重启后核对属性和菜单勾选状态，再经菜单恢复自动档。
- 82.15 GiB UHD Remux 在修复版和替换后的根核心上复验通过。首字幕 0.645 秒可用，首次轨切换后连续 8 次 A-B-A 为零底层回退，关闭缓存对照为 6 次；71.5 秒精确定位恢复至 71.113 秒，随后 5 秒零掉帧、零缓存停顿。
- SRT、双 PGS 和 32 轨对抗测试均播至 EOF，日志错误为 0，私有内存增长分别约 9.4、10.8、27.6 MiB。PQ 纹理映射 64 轮相对普通截图额外增长约 8.8 MiB，没有线性泄漏。
- GCC `-fanalyzer` 对 `demux.c`、`demux_disc.c`、`demux_lavf.c`、`demux_mkv.c`、`dec_sub.c`、`gpu_next/video.c` 均为 0 输出。Clang 只报告未改动代码和 `MP_TARRAY_APPEND` 宏展开的假阳性，没有新增补丁行缺陷。
- 修复版相对替换前核心的 PE 导入集合均为 56 项且增减为空；`DYNAMIC_BASE`、`NX_COMPAT`、`HIGH_ENTROPY_VA` 保持启用。Lua、Python、JSON、UTF-8 无 BOM／LF、补丁正反向和 `git diff --check` 通过。
- 根目录替换前已备份至 `backup/core-before-osd-fix-20261211-210940/`，旧 `mpv.exe` 哈希为 `290DCA1EA40E454505E287D7A3CF13CE4B8E35D4365EA7FAED05D42E052458D3`。修复版通过临时文件校验后替换根 `mpv.exe`，根版本查询、完整配置、右键菜单、设置记忆、核心运行时、OSD 字体、统计布局和统计生命周期复测通过。
- HQ 快速重建 D3D11 诊断进程时会偶发卡在 GPU 上下文初始化。新旧核心均已在不同测试项复现；HQ 输出回归现仅对“视频尚未开始播放”最多重试三次，像素、元数据和参考比较仍只执行一次。最终根核心 75/75 一次重试标记为零。
- 当前没有发现新的确定性功能 bug、越界、释放后使用或线程锁顺序漏洞。仍需人工复核的边界是物理 HDR 显示效果、商业 BD-J／多分支原盘和特定显卡驱动组合；这些不属于已复现代码缺陷。
- Release 仍未创建。按《发布流程.md》第 2 节，用户尚未指定本次 `X.Y.Z`，`version/版本迭代记录.md` 与 `.vanta-version` 未切换，不能自行定号、打标签、打包或上传。

## v1.7.1 发布检查（2026-12-11，Asia/Shanghai）

- [x] 版本号：用户指定在当前 `v1.7.0` 上执行 Z+1，本次目标为 `v1.7.1`。包名、版本记录和 `.vanta-version` 统一使用 `1.7.1`。
- [x] Git 前置状态：分支 `master`，起始 HEAD `6b2e70a2d78ab308801656b6e4d0e8bf53c8a680`，`git fetch origin` 后与 `origin/master` 同步。现有修改均为本轮 HDR 字幕、内封缓存、FATE 和记录，按功能提交与构建记录提交两步整理。
- [x] 3.2 大改动 Gate：本次替换自定义 mpv 核心，用户已明确豁免；《发布流程.md》未修改。
- [x] 文档：`README.MD` 更新安装说明，`version/版本迭代记录.md` 切换当前版本，`version/工作进度.md` 与 STATUS 追加审计记录。构建校验和将在归档完成后补入。
- [x] 功能验证：HDR 字幕双后端、内封缓存双后端、HQ 静态与输出、真实 UHD Remux、菜单设置记忆、核心运行时、OSD 字体、统计布局及异常路径已通过。
- [x] 静态检查：Lua／Python 语法、JSON、UTF-8 无 BOM／LF、`git diff --check`、GCC／Clang 分析、补丁正反向和 PE 防护检查通过。
- [x] 安装器：`VantaInstaller/` 本轮无改动，沿用已验证的 `VantaInstaller-win-x64-v0.3.16.exe`。
- [x] 构建：`build-all-packages.ps1 -Version 1.7.1 -IncludePrivate` 退出码 0，01～04 和个人私包全部重新生成。
- [x] 归档完整性：01、02 两卷、03、04、私包全部通过 `7z t`。公开包文件数为 1350／10527／2078／290，私包 13957 个文件。
- [x] 归档门禁：公开包不含禁止顶层目录、缓存、生成扩展、项目根 backup、窗口状态或专有 LSFG／Lossless 文件；01 含 `script-assets` 和 `ffmpeg/ffmpeg.exe`，04 不含 `script-assets` 和 `.vanta-version`。最大的 02.001 为 1,992,294,400 字节，低于 GitHub 单文件限制。
- [x] 版本标记：根目录、01 和私包内 `portable_config/.vanta-version` 均为 5 字节 UTF-8 无 BOM 的 `1.7.1`，04 不含该文件。
- [x] 私包并集：01→02→03→04 最终覆盖集合与私包逐文件大小和 CRC 一致，私包只额外包含私包说明和 VantaInstaller v0.3.16；包内安装器 SHA-256 与 `release/` 候选一致。
- [x] 播放验收：新解压的 01 Base、公开包完整并集和私包各通过 6 个真实播放组合，覆盖 D3D11／Vulkan、SDR 兼容 HEVC、HDR10、HLG、标准／HQ 往返、窗口变化和暂停恢复，目标错误为 0。
- [x] 可选后端日志：本机为 AMD RX 6600，FFmpeg 探测不存在的 NVIDIA CUDA 时会记录两条可选后端缺失。发布包测试只忽略这两条提示，其他 `[e]`／`[f]`／Lua error 仍会失败；修正提交为 `e701b59`。
- [x] 安装器与 Qwen：VantaInstaller v0.3.16 从仅含该 exe 的目录启动，窗口标题正确，正常退出码 0。私包 CPU Qwen 识别固定语音并逐字生成参考 SRT。
- [x] 校验和：全部产物 SHA-256 写入 `version/版本迭代记录.md`，公开与私包清单为 `release/SHA256SUMS-v1.7.1.txt` 和 `release/SHA256SUMS-private-v1.7.1.txt`。
- [x] 停止点：个人私包完成后先按用户要求暂存；随后用户继续发布，最终结果见顶部“v1.7.1 正式发布”记录。

## Release 前置检查（2026-12-11 19:50，Asia/Shanghai，未通过）

- 版本号 Gate 未通过。用户尚未指定本次 `X.Y.Z`，当前正式版本仍为 v1.7.0，不能创建标签、包名或 Release。
- Git 同步检查通过。`git fetch origin` 成功，`master` 与 `origin/master` 为 `0 0`，HEAD 为 `6b2e70a docs: record v1.7.0 release results`。
- 工作区 Gate 未通过。当前有 10 个已修改文件和 14 个未跟踪文件，包含 HDR 字幕、内封字幕缓存核心补丁、FATE、菜单和记录，尚未按发布提交整理。
- 3.2 大改动 Gate 已命中。根目录 mpv 核心已从 v1.7.0 版更换为自定义 `hdrsubs-subcache` 核心，涉及核心运行时替换，必须由用户决定豁免或调整发布流程。agent 未修改发布流程。
- 文档与验证检查部分通过。STATUS、工作进度、FATE 和真实 82.15 GiB UHD Remux 验收均已有记录，完整配置日志无目标错误，Lua 语法与 `git diff --check` 通过。
- 发布构建未开始。`version/版本迭代记录.md` 尚未切换到新版本，01～04、VantaInstaller、校验和、`.vanta-version` 和私包均未按新版本生成。
- 处理决定：前置条件和 3.2 Gate 未闭合，本轮停在检查阶段，未构建、未提交、未打标签、未上传 GitHub Release 或 ModelScope。

## 根目录已启用内封字幕缓存核心（2026-12-11 19:21，Asia/Shanghai）

- 根目录 `mpv.exe` 和 `mpv.com` 已切换至最终候选 `v0.42.0-dev-g1eab28e7b-vanta-cb1-hdrsubs-subcache`，SHA-256 分别为 `290DCA1E…E052458D3`、`9DB0CA42…3EBA2DAF6`。旧双入口及清单备份在 `backup/core-before-subcache-20261211-191852/`。
- 新核心为 MKV、M2TS、蓝光目录、ISO 和 HTTP Range 增加有界内封字幕缓存。`auto` 缓存多轨，`yes` 也缓存单轨，压缩包总量默认 32 MiB，每轨默认 4 MiB，并同时受主前向预算约束。
- 蓝光精确定位和从中途起播会在目标前最多 10 秒重建 PGS 时间线。MKV、M2TS 与蓝光目录、ISO、分段时间轴在 A→B→A、关闭重开和片内定位时均未新增底层跳转。
- 标准 FATE 中，D3D11 的 `files`、`disc`、`limits`、`network` 全部逐字匹配参考。Vulkan 的 `files`、`disc`、`network` 通过，32 轨压力样本有界回收到 EOF。HDR 字幕 12 项、HQ 输出 75 项、核心运行时、OSD 字体、统计布局与右键菜单通过。
- 根目录替换后再次通过 `sub-cache-files` FATE、完整配置加载、右键菜单和设置记忆检查。旧 HDR 核心读取新配置时不加载缓存菜单，新增设置键在共享偏好文件中保持原样。
- 82.15 GiB 的真实 UHD Blu-ray Remux 已通过独立桌面验收。PQ／BT.2020／1000 nit 母版与 MaxCLL 97／MaxFALL 55 正确识别，首字幕约 0.63 秒可用，热缓存连续切轨零底层跳转，关闭缓存对照产生 6 次跳转。5 秒连续播放无掉帧或缓存停顿。
- 真实文件首次切换到未预热 PGS 轨仍会做一次时间线重建。当前显示器目标是 SDR 80 nit，真实 PQ 解码和交换链格式已验证，物理 HDR 屏幕亮度仍需在 HDR 显示模式下目视复核。
- 本轮仅本地替换核心，未提交、打包或发布。商业 UHD、BD-J 和多分支原盘的蓝光定位表现仍需用实际盘复核，精确定位会增加最多 10 秒字幕预读。

## 根目录已启用 HDR 字幕核心（2026-12-11 18:23，Asia/Shanghai）

- 根目录 `mpv.exe` 和 `mpv.com` 已切换至 `v0.42.0-dev-g1eab28e7b-vanta-cb1-hdrsubs`。旧版双入口及 SHA-256 清单位于 `backup/core-before-hdr-subs-20261211-182230/`。公开版与本地版本标记仍为 v1.7.0。
- 构建目录 `C:/Users/maxzr/.codex/worktrees/vanta-hdr-subs-20261211/`，核心补丁 `tools/patches/mpv/hdr-subs.patch`。候选阶段的 FATE 结果见 18:05 日志，本次按用户要求仅核验版本与文件。

## v1.7.0 发布检查（2026-12-11，Asia/Shanghai）

发布流程逐项检查，构建与发布进度在此更新。

- [x] 1. 工作区与 Git：`git fetch origin` 后 `master` 与 `origin/master` 同步（领先 0）。改动已按功能整理为提交：3FP 解码策略、AVS／场景与核心运行时、01 Base WebUI 与首次启动、HQ 色彩与 OSD 展示、本发布记录。
- [x] 2. 3.2 大改动 Gate：核心替换与 Lua 链接方式变更，用户 2026-12-11 明确确认豁免，由用户决定。
- [x] 3. 文档与记录：`docs/codex/STATUS.md`、`version/工作进度.md`、`version/版本迭代记录.md`、`README.MD` 已按 v1.7.0 更新；包内 README 文本版本号一致。
- [x] 4. 功能验证：本轮定向 FATE 全部通过（场景六帧、ANGLE 缺库、LuaSocket 16,384 次、准入池 21 行、3FP 实播准入池）；Lua 语法与 `git diff --check` 通过。未重跑全套 FATE。
- [x] 5. 构建：01、02 由 `build-all-packages.ps1` 完成。03 首次打包因本地 `Qwen-ASR/vendor` 已含同版本 numpy 与复制目标冲突，修正 `tools/pack-qwen.py` 为先清理同名目标后再复制；随后用子脚本完成 03、04 与私包。
- [x] 6. 构建后验证：01／02（按 .001 测试整套分卷）／03／04／私包 `7z t` 全部通过；SHA-256 已记录。公开包无 `release/`、`build/`、`tmp/`、`.git/`、`__pycache__`、`.pyc`；01 含 `script-assets`、`ffmpeg/ffmpeg.exe`、LuaSocket 与 README；04 不含 `.vanta-version`；01 与私包标记逐字节为 `1.7.0`；私包含安装器且包内 SHA-256 与 `release/` 一致。新解压 01 在独立桌面完成 D3D11 播放与字幕加载，私包 Qwen 运行时 CPU 语音识别生成 SRT。
- [x] 7. 提交、标签与推送：功能提交、构建记录提交、`v1.7.0` 标签、`git push origin master --tags` 已完成，远端标签指向 `fa9fe31`。
- [x] 8. GitHub Release 与 ModelScope：GitHub Release `v1.7.0` 正式发布，6 个公开资产远端 SHA-256 与本地一致，私包未上传。ModelScope `v1.7.0/` 6 个资产已上传，Range 请求返回 206，`X-Linked-Etag` 与本地 SHA-256 逐一一致。
- [x] 9. 发布后收尾：更新 STATUS 与版本记录，工作树干净，按用户要求关机。


## 软解准入池升档后保持预算（2026-12-11 00:31，Asia/Shanghai）

- 移除动态准入池在连续健康窗口后的常规降档和额外一帧预算回收。当前软解播放段只自动加深，供帧恢复、暂停和片内定位保持已升高的预算。换片按新片参数重新计算。
- 软解常规内存上限、严重缺帧时最多有界增一帧、预爬升判定及用户队列设置仍由既有策略约束。
- `test-decode-pool-fate.py` 的 21 行输出逐字匹配参考。根 `mpv.exe` 在独立桌面通过 `test-3fp-live-fate.py --pool-only`。128 MiB 从头到尾保持 5 帧；100 MiB 压力下由 4 帧增至 5 帧（118.7 MiB），健康时和片内定位后保持 5 帧，换片重新从 4 帧起步。

## 根核心已替换并复测（2026-12-11 00:21，Asia/Shanghai）

- 根目录 `mpv.exe` 和 `mpv.com` 已替换为最终候选，SHA-256 分别为 `015EBF288B715C44CC066255A5B33F866CA9F6C62DE12E1F4C7D0BAAD3B8D8C5`、`CC5FB355C7EA54458B27866FCDCE8C37E7D1AC1839275ED3138458315A6EE2F8`。上版两文件备份在 `backup/core-targeted-runtime-20261211-001815/`，两端哈希见其中的 `promotion.json`。
- 替换后的根 `mpv.exe` 从独立桌面通过四行定向 FATE，包括场景六帧逐字匹配既有 framemd5、缺 EGL 的显式 ANGLE 正常失败与 WGL 自动回退、16,384 次 UDP/MIME/GC。D3D11 场景首帧约 0.36 秒，从隔离测试目录提供配套 DLL 后同一个根核心的显式 ANGLE 首帧约 0.16 秒。
- 根核心播放用户 4K AV1 12-bit 原片至 92.09 秒，呈现 2,093 帧，156 次 WebUI 请求成功，`nonref` 追赶运行且重同步计数为 0，退出码 0。其后从包外调用根 `umpv.exe`，两次加载均使用根 `mpv.exe`、同一 PID 35716，实际程序哈希与候选一致。
- 核心达到发布候选的定向验收要求。正式发布仍需依据 [发布流程](../../发布流程.md) 第 3.2 节处理核心替换和 Lua 链接方式变更，并完成版本号确认、提交整理及公开包与本地私包的产物验收。

## 场景首帧、ANGLE 缺库与 LuaSocket 崩溃修复候选（2026-12-11 00:12，Asia/Shanghai）

- 独立候选位于 `C:\Users\maxzr\.codex\worktrees\mpv-avs-scene-20261210\candidate-targeted-final`。`mpv.exe` SHA-256 为 `015EBF288B715C44CC066255A5B33F866CA9F6C62DE12E1F4C7D0BAAD3B8D8C5`，`mpv.com` SHA-256 为 `CC5FB355C7EA54458B27866FCDCE8C37E7D1AC1839275ED3138458315A6EE2F8`。根目录仍为本轮基线 `1D37241E…019A1E0F`。
- 修复场景解析中的同名 JSON 符号绑定、ANGLE 加载失败后误用 EGL 清理入口，以及 LuaJIT 静态与动态运行时共享状态。源码补丁和本地链接配置见 [Windows 核心运行时补丁](../../tools/patches/mpv/core-runtime.md)。
- 仅运行原生 `fate-libplacebo-scene` 及 mpv 定向回归。原生 FATE 和候选的六帧 RGBA framemd5 均精确匹配参考。缺 EGL 的显式 ANGLE 正常报初始化失败，OpenGL 自动切 WGL，并通过 16,384 次回环 UDP／MIME／GC；同一固定输入在根核心复现场景超时和访问冲突。
- 最终候选在独立 Windows 桌面实测 D3D11 场景约 0.37 秒首帧，有配对 EGL/GLES DLL 的显式 ANGLE 正常呈现。用户 4K AV1 12-bit 原片从头播至 92.09 秒，实际呈现 2,088 帧，157 次 WebUI 状态请求成功，`nonref` 已启用且重同步计数为 0，进程正常退出。

## 核心最终核验（2026-12-10 23:40，Asia/Shanghai）

- 根核心及回滚哈希、FFmpeg／mpv 构建清单、当前 01 Base 干净暂存启动播放、默认 WebUI、首次启动目录、umpv、AVS2／AVS3、FFmpeg 原生场景 FATE 均通过。与冻结的 shinchiro 20261204 构建对照，归一化 FFmpeg 组件集合已经补齐三项差异。
- 双后端过载 16 行分两次运行匹配参考。Vulkan 最后一项连续执行超时，单项在当前和回滚均通过。3FP 动态池实播参考通过。线程梯子新增计数回退重建采样窗口，固定 FATE 20 行通过。
- 默认配置 4K AV1 12-bit 样片 45 秒重测完成，末 20 秒当前 23.93 fps、回滚 23.96 fps，重同步均为零。强制 HQ 1× 参考帧阶段约 19.33 fps。首次默认配置曾在约 26 秒因 `lua51.dll+0x80ad` 的 `0xC0000005` 退出，故障日志留档。AV1 level 初始档未交付。
- 两版通过 83 行位深矩阵，也通过新增的 32-bit 浮点 RGB 与 HEVC Main10 P010 硬解交接。16 个色块中心软硬解 GPU 读回差值为零。此次复核 HQ／3FP 既有日志实际有 75 项，早期摘要的 58 项为计数错误。CB1 六张固定截图、OSD 字库和统计版式本轮通过。
- mpv 的 `libplacebo_scene` 注册有效，双轨 `lavfi-complex` 在首帧前超时。当前与回滚核心的 ANGLE 路径均缺 `LIBEGL.DLL`，WGL 与 DXInterop 出帧正常。详细验收与证据路径见 [核心最终核验](../modernization/核心最终核验-20261210.md)。

## 色彩位深与呈现一致性验收（2026-12-10 23:16，Asia/Shanghai）

- 新增 `color-depth-matrix` FATE，固定输入覆盖 planar YUV 4:2:0／4:2:2／4:4:4 的 8／9／10／12／14／16-bit、常用 full／limited、Rec.709／BT.2020／Display P3／DCI-P3／PQ／HLG，另覆盖 P010、P012、P016、P210、P212、P216、P410、P412、P416 和 GBRP 8／9／10／12／14／16-bit。83 行参考 SHA-256 为 `369E5F3C74ED046AFC439A9582F555C9691CF4C6C3A7141982A2DC207E3908C7`。
- D3D11 FP16、BGRA8、RGB10A2 与 Vulkan FP16、RGB10A2 的呈现检查全部通过。当前核心和回滚核心在同一独立桌面回归中的实际输出均与固定参考逐字节一致，当前为 `1D37241E…019A1E0F`，回滚为 `67F5D852…99B1DFE0B`。
- `render-precision.lua` 现优先读取 `component-depth`，兼容逐分量数组，并正确识别 P210／P212／P216／P410、NV20、packed 10／12／16-bit、Gray 和 GBR 浮点格式。Lua 精度单测通过。
- 既有 HQ SDR 16 项、HQ/3FP 高位深／ACM／HDR 58 项、HLG 近黑 6 项均在独立桌面重跑通过。所有 GUI 测试没有切换或干扰主桌面前景窗口。
- 本轮只改诊断识别与测试材料，不改视频处理阈值、生产色彩管线或核心。未提交、打包或发布。详细报告为 `docs/modernization/色彩位深与呈现一致性-20261210.md`。

## 参考帧同步补救改为单次（2026-12-10 21:32，Asia/Shanghai）

- 参考帧模式和硬解仅同步模式增加独立 2 秒解码供帧窗口。只有声画落后至少 750 ms、持续 2 秒、且实际解码供帧达到需求 90% 时才允许一次 exact resync。
- 同一供帧窗口仍不足时不再重新定位，因为 exact seek 不能提高解码吞吐。单次同步补救后继续卡顿会停止本文件后续自动重复同步，状态原因明确标记为“解码供帧仍不足，已停止重复重新同步”。
- 修复前策略允许 10／20／40／60 秒反复同步，容易在当前卡顿样本上重复出现“保持参考帧模式并重新同步”。现在最多一次，用户手动跳转、线程升档和准入池不受影响。
- 过载策略 FATE 新增并逐字通过三项：持续落后只同步一次、供帧不足不触发同步、硬解供帧有余量时允许一次。真实 mpv `continuing_catchup` 单测通过，结果 `single_resync=1`、模式内 resync 解码器重开为 0。
- 未重跑完整硬件矩阵。根核心哈希不变，本轮未提交、打包或发布。

## 3FP 线程供帧与 4K AV1 追赶修复（2026-12-10 21:26，Asia/Shanghai）

- 撤销会直接开 32 线程／32 帧延迟的冷启动方案。线程梯子保持 3FP 的 4 线程起步、`4/8/16/24/32` 档位和 16 逻辑核减 4 后的 12 线程上限，当前机器实际最高 12。
- 健康判定改为用同一实际窗口的解码供帧率对比片源需求；VO 呈现低但解码足够时不再误升档，解码不足而呈现更低时也不会被积压掩盖。梯子按实测缺口一次跳到所需档位，避免逐档重复重建。
- 追赶状态不再阻断线程梯子。AV1 线程升档会在同一视频链事务中协调 `max_frame_delay`，并按最坏帧字节和内存预算限制；自动硬解回退后只把当前文件固定为软解，避免再次探测硬解时把 AV1 私有选项传给不支持的后端。
- 当前根核心长测该样本：12 线程／12 帧延迟，`nonref` 稳定段呈现约 `23.977 fps`，最大绝对声画差 `0.000164s`，`catchup-resyncs=0`、OBU 错误 0、无效 AVOption 0，VO drain 仅存在于进入追赶前。线程梯子只升不降，本文件内保持，换片或用户改解码方式时重置。
- 针对性 FATE 与单测通过：线程梯子、准入池预算、过载判定、解码脚本单测及“追赶期间仍可升档且模式内重定位不重开解码器”真实 mpv 用例。按用户要求未重跑无关完整硬件矩阵。根核心哈希未变，本轮未提交、打包或发布。

## 当前根核心已补齐 AVS／场景组件（2026-12-10 20:10，Asia/Shanghai）

- 已备份替换前的 `mpv.exe`／`mpv.com` 到 `backup/core-avs-scene-20261210-194841/`，备份哈希 `67F5D852…99B1DFE0B`／`037F530E…F9F69236` 已逐项核对。根目录现为候选核心，`mpv.exe` 为 `1D37241EDAD2F1CFFAA011ED9367AA68567312D3E878BC39506858D6019A1E0F`，`mpv.com` 为 `469FE26822116CA195DBD3851A53B68FD78B61E19A1FB29ABB9798BD260D40DB`。
- FFmpeg 继续基于 `e9abcb89` 和 AV1 nonref 补丁，新增 `libdavs2`、`libuavs3d`、`libplacebo_scene`。davs2 使用 shinchiro 同源 `f5043505` 的 10-bit 标量静态构建，uavs3d 使用 `0e20d2c2` 的 1.2.0 十位构建并实际包含 SSE4.2／AVX2 对象，libplacebo 继续使用已验证的 7.391.0。
- 原始 FFmpeg FATE 的 AVS2 BQSquare、AVS3 PartyScene、AVS3 MarketPlace 和 `libplacebo_scene` 四项目标全部通过。新增固定输入、参考摘要和 `MAKEFILES` 扩展位于 `tools/fate/`。两份 AVS3 已由候选核心自动探测并以 `libuavs3d` 解码，8 位输出 `yuv420p`，10 位输出 `yuv420p10`。
- 进程内枚举候选与根核心后，解码器 548→550，仅新增 `libdavs2`、`libuavs3d`，滤镜 548→549，仅新增 `libplacebo_scene`。编码器 224、硬件配置 151、硬件设备 8、解封装 377、封装 188、输入／输出协议 41／32、输入／输出设备 5／0 均无变化。61 项 mpv 特性和 54 项 PE 直接／延迟导入集合完全相同。
- 候选核心在独立 Win32 桌面通过 3FP 1×／2× 无错误追赶、100／128 MiB 动态池、D3D11／Vulkan 过载、AV1 nonref `192/189`、HQ 静态 HDR、HQ 动态 HDR／色彩精度、HLG 黑边、CB1 Profile 7 六条路由、OSD 共享字体和统计面板固定字号。六张 CB1 截图及 OSD 截图哈希与此前核心一致。
- 新增 mpv 裸 AVS3 探测补丁和 uavs3d 横幅输出补丁，均通过正向／反向应用检查。AVS2 加速路径在当前 GCC 16／Windows 上产生与上游标量参考不同的像素，官方 CLI 还会在固定样本触发非法指令，因此候选保留标量解码。后续优化应先修复该路径再证明输出一致。
- 替换后再次用根目录 `mpv.exe`／`mpv.com` 运行 AVS、3FP、D3D11／Vulkan 过载、HQ 静态／动态 HDR、HLG、CB1、OSD、统计 OSD 和 umpv。全部通过，umpv 两次打开文件复用同一暂存核心和同一 PID。根核心 `--vf=lavfi=help` 实际列出 `libplacebo_scene`。
- 本轮已完成本地根核心替换，未提交、打包或发布。详细报告为 `docs/modernization/AVS解码与场景滤镜候选核心-20261210.md`，证据位于 `tmp/modernization/avs-scene-fate/`。

## 首次启动 files 目录复测（2026-12-10 18:50，Asia/Shanghai）

- simplehistory、simplebookmark 和 smartcopypaste_II 共用可重复执行的目录创建函数。Windows LuaJIT 使用原生 CreateDirectoryW，确认同名项为目录才复用，缺父目录时递归补齐。
- 从缺少 `portable_config/files` 的 01 Base 暂存目录运行当前核心，再用不同固定样本重启。两次都正常写入历史、书签和路径复制日志，保留首次记录，目录已存在错误均为 0。原 01 Base／WebUI FATE 也通过。

## 01 Base 与默认 WebUI 独立验证（2026-12-10 18:42，Asia/Shanghai）

- 01 Base 现在必收 `zlib1.dll`、`vulkan-1.dll`、`lua51.dll`，核对 LuaSocket／MIME 配套文件。WebUI 以 mpv.exe 所在目录定位便携模块，从包外启动也能加载。
- 干净暂存目录使用当前核心、Windows 系统 PATH、独立应用数据且无 Lua 路径覆盖。实际进程加载包内九个目标 DLL，D3D11 播放样本，默认 8060 返回页面、资源和状态，HTTP 播放与暂停均通过。

## 3FP 供帧与准入池复测（2026-12-10 18:30，Asia/Shanghai）

- 过载现在以同一实际时间窗的解码帧增量和 VO 掉帧增量判断供帧，需求按片源帧率乘倍速。120 fps H.264 固定样本在 D3D11 60 Hz 的 2× 实播中约 241 解码帧／秒，842 次 VO 掉帧，参考帧模式切换为 0。D3D11／Vulkan 原有过载 FATE 与 AV1 nonref 参考通过。
- 准入池的开档和普通升档受配置预算及开片时系统内存上限约束，跳过实际不增加帧数的档位。持续两窗严重缺帧才允许临时多一帧，超额同时受配置、25% 比例、单帧字节和系统上限约束，三窗健康后归还。当前核心实测 128 MiB 保持 5 帧；100 MiB 从 4 帧增至 5 帧、字节限额 124,416,000，再恢复至 4 帧、104,857,600 字节。
- 新增固定输入和参考输出的当前核心复测。活动 EXE 哈希仍为验收时的 67F5D852…B1DFE0B。下文 18:10 记录保留修复前的复现结果。

## 最近一次核心验收（2026-12-10 18:10，Asia/Shanghai）

- 活动核心与 12 月 10 日构建目录逐字节一致。对 12 月 9 日回滚核心的 FFmpeg 运行时枚举和 mpv 特性集无删项，目标七项均补齐。对 SHA-256 已验证的 shinchiro 20261204 x86_64，另有 AVS2／AVS3 解码器和 `libplacebo_scene` 三项差异。回滚副本独立启动、播放正常，umpv 两次打开文件共用同一路径和 PID。
- 01 Base 文件清单在隔离目录中可复现 `0xc0000135`。本机补入 `zlib1.dll` 即恢复，`vulkan-1.dll` 由系统目录提供。默认 Lua 搜索路径使 WebUI 找不到随包 LuaSocket。临时补齐测试进程的 Lua 路径后，过载及统计 FATE 通过。
- 两项行为验收未通过。120 fps 样本在 2× 下把纯 VO 掉帧误判为软解过载。准入池固定窗口可把配置的 128 MiB 改成 384 MiB，帧上限仍为 5。其余证据和 SIMD 对照见文末本次记录。

## 2026-12-10 17:25 核心补齐 shinchiro 缺失组件

- 已将根目录 `mpv.exe` / `mpv.com` 替换为补齐缺失组件后的完整核心；旧核心备份在 `backup/core-complete-20261210/`（`mpv-old.exe` / `mpv-old.com`）。旧核心 SHA-256 仍为 `B759D7CE02C6550055D72001B1FB9A878675BFCD3387CE6D87004AEF60BA6ACB`（177,505,904 字节），新核心 SHA-256 为 `67F5D85257CDBD4F24CB0EDD9310B670D210C40DAF3D4F2BA91E49799B1DFE0B`（191,137,746 字节），`mpv.com` 为 `037F530E996B92674229FB0E8D590D6F39DFD36762069546044C2622F9F69236`（28,096 字节）。
- 新核心仍为 `mpv v0.42.0-dev-g1eab28e7b-vanta-cb1`、libplacebo `7.391.0`、FFmpeg `9.1.git-e9abcb89-vanta-av1-nonref`；继续包含 HQ 3FP 静态 HDR、CB1、OSD 字体共享和 3FP 解码诊断补丁。
- 相对 12-09 核心新增启用 `libaribcaption`、`libzvbi`、`libbs2b`、`libopenmpt`、`libsvtav1`、AviSynth 和 FFmpeg OpenAL；`cuda-llvm` 在 12-09 构建中已实际为 `CONFIG_CUDA_LLVM=1`，本轮显式固定并保留。
- 依赖真实性审计：AMF 头为真实 `1.5.3.0`，`AMF/core/Version.h` 的 SHA-256 与 GPUOpen 官方 `v1.5.3` 原始文件逐字节一致；CUDA 为 `12.9.79`（`CUDART_VERSION 12090`），shaderc `2026.3.1`，SPIRV-Cross `0.66.0`，libplacebo `PL_API_VER 391`。新增库版本分别为 libaribcaption `1.1.2`、libzvbi `0.2.44`、libbs2b `3.1.0`、libopenmpt `0.8.7`、SVT-AV1 `4.2.0`、AviSynth+ `3.7.3`（官方提交 `21fdc997`）、OpenAL `1.25.2`；未修改或伪造任何版本宏。
- 构建：`libaribcaption` 以 CMake/Ninja 静态构建，启用 DirectWrite、Fontconfig 和系统 FreeType；AviSynth 仅安装官方提交的 `HEADERS_ONLY` 头文件；OpenAL 使用独立 pkg-config 覆盖层补齐 `ole32/propsys/uuid/winmm/imm32/version/avrt` 静态依赖；FFmpeg 完整前缀为 `ffmpeg-9.1-cb1-complete-prefix`（脚本 `ffmpeg-cb1-static/configure-complete.sh`），mpv 在独立 `build-complete` 目录重链（脚本 `mpv-cb1-build/configure-complete.sh` 与 `native-complete.ini`）。
- 验证：静态 API 探针确认 `libaribcaption`、`libzvbi_teletextdec`、`libsvtav1`、`avisynth`、`libopenmpt`、`bs2b`、`openal` 全部可枚举；独立 Win32 桌面完成 H.264 1080p 与 8K AV1 的 `d3d11va-copy` 硬件解码、320×180 AV1 的 D3D11 与 Vulkan 真实呈现、OpenAL 音频输出、`bs2b` 立体声滤波和 `libopenmpt` 模块解码，均正常退出。
- 根目录新核心复核：`--version`、8K AV1 硬件解码、D3D11 呈现、Vulkan 呈现以及完整 `portable_config` 加载全部通过；非系统导入 DLL 仍只有 `libgcc_s_seh-1.dll`、`libhwy.dll`、`vulkan-1.dll`、`zlib1.dll`，运行继续使用根目录已有 `libstdc++-6.dll`、`libwinpthread-1.dll`。核心体积相对旧版增加约 13.6 MB（13.0 MiB）。
- `umpv.exe` 是 umpv-go 单实例启动器（Go 1.23.12，当前 1.5.1），不内嵌 FFmpeg 或 mpv 核心；它启动同目录 `mpv.exe`，因此替换根目录核心后自动使用新核心，无需另建“umpv 核心”。若用户另有一份独立命名的核心文件，需要提供路径再单独处理。
- 本轮未提交、推送、打包或发布；构建脚本、前缀和日志保留在仓库外工作树，新增公开特性仍待正式发布流程验收。

## 2026-12-09 核心替换为 CB1 正式重建版

- 已将根目录 `mpv.exe` / `mpv.com` 替换为基于 `1eab28e7b` 的 CB1 正式重建版；旧核心备份在 `backup/core-cb1-rebuild-20261209/`（`mpv-old.exe` / `mpv-old.com`）。
- 新核心版本 `mpv v0.42.0-dev-g1eab28e7b-vanta-cb1`，libplacebo `7.391.0`，FFmpeg `9.1.git-e9abcb89-vanta-av1-nonref`；已应用 HQ 3FP 静态 HDR、CB1、OSD 字体共享和 3FP 解码诊断补丁。
- 新核心 SHA-256 为 `B759D7CE02C6550055D72001B1FB9A878675BFCD3387CE6D87004AEF60BA6ACB`（177,505,904 字节）。导入的非系统 DLL 仅 `libgcc_s_seh-1.dll`、`libhwy.dll`、`vulkan-1.dll`、`zlib1.dll`（运行还依赖已有 `libstdc++-6.dll`、`libwinpthread-1.dll`）。
- 已确认 `cb1-hdr10`、`cb1-sdr`、`hq-3fp-color`、`video-decoded-frame-count`、`video-presented-frame-count` 存在；在独立 Win32 桌面通过 D3D11 VO、H.264 D3D11VA、4K AV1 D3D11VA 和 Vulkan `d3d11va-copy` 冒烟播放，未抢前台。
- 当时对比 shinchiro 20261204 认为缺 `libaribcaption`、`libzvbi`、`libbs2b`、`libopenmpt`、`libsvtav1`、AviSynth、FFmpeg OpenAL、CUDA-LLVM；后续 2026-12-10 审计确认 `CUDA-LLVM` 已实际启用（`CONFIG_CUDA_LLVM=1`），其余 7 项已补齐。
- 本轮未提交、推送、打包或发布；`mpv-cb1-test.exe` 仅作为备份副本留在 `backup/core-cb1-rebuild-20261209/`。

## 当前快照（2026-12-09 18:20，Asia/Shanghai）

- 已确认 mpv 过载追赶存在与 3FP 旧版同类的误判：旧规则只看 `frame-drop-count`（VO 掉帧），显示节律、字幕或渲染压力也会在解码有余量时触发 `nonref`。现要求掉帧路径同时满足 `estimated-vf-fps < 片源帧率×速度×90%`；持续声画落后路径保留 VSP 式触发。未新增关键帧第三档。
- 变更文件：`overload-policy.lua`、`decode-performance.lua`、`decode-performance.conf`、过载 FATE 样本／参考／真实核心夹具、README、专项文档。策略 FATE 13 行、真实核心 D3D11／Vulkan FATE 全部通过；120 fps 强制 60 Hz 样本产生 383 次 VO 掉帧但未误切，4K 12-bit 4:4:4 软解样本实际进入并自动恢复。
- 统计 OSD 已改为 CPU 第一行、显卡从第二行起固定占位；原生采样到达前即显示显卡名称和“采样中”。同一面板首次排版后锁定字号，采样只换文字不重算。`stats-layout` FATE 与完整配置实测采样前后均为 `332.444444／343.111111`，不再从 `320.000000` 跳高。
- 真实 `mpv.exe` 已在 Win32 独立桌面完成当前配置复核：1499×866 窗口、默认 24 号字，首次排版／GPU 采样完成／稳定后三次 layout 均为 `288／scale=1`，采样前 GPU 行已显示 `AMD Radeon RX 6600: 采样中/采样中`，采样后只换文字。另加仅绘制层的顶部内缩，首行不再被窗口裁切，不参与 layout 测量。前台进程标题前后一致。
- 最新候选核心 `mpv-3fp-test.exe` 已在独立桌面 `VantaStatsLive-live09-latest` 重跑：三次 layout 仍为 `244.766744／288／scale=1`，采样前 GPU 占位为真，截图确认 GPU 行不换行、字号不跳动；最新核心的 Vulkan、LittleCMS 2、libavdevice 均已启用，`AV1-SoftDecode-Vulkan` 配置组实际创建 `winvk` 上下文、AMD Radeon RX 6600 设备和 1920×1080 首帧，相关启动缺项错误消失。
- 已按用户“严格移植 3FP、不得自设保守边界”的要求重做软解策略：线程梯子面向所有 CPU 软解，从 `4` 起按 `4/8/16/24/32`、2 秒窗口只升不降，上限 `min(max_threads,64,逻辑处理器数-4)`；准入池同样不限编码，预算 `128/256/384/512/768/2048 MiB`、帧上限 `4/4/6/8/12/24`、look-ahead `ceil(fps×150ms)+2`、单路 `8/5/3/2` 帧、期初 3 帧。删除旧版的 AV1-only、4K/8K-only、AV1 level 和保守像素格式估算。
- 2026-12-10 21:26 已取代此处的“线程梯子只改线程”实现：AV1 线程与受内存预算限制的帧延迟改为同一视频链事务协调，其它编码仍只改线程。准入池判定继续使用核心新增的 pump/bound/starved、解码/呈现计数和上传累计时间；`bound≥0.95` 无掉帧可预爬升到第 2 档，连续 3 个健康窗口回退。
- 新增 `tools/patches/mpv/3fp-decode-diagnostics.patch`，按 `1eab28e7b5 → hq-3fp-static-hdr → mpv-cb1 → 3fp-decode-diagnostics` 在干净源码上逐步应用通过。解码帧和呈现帧改为进程级单调计数，避免线程升档重建视频链后归零；呈现计数排除重复帧。
- 补丁已于 23:08 从 `a → b` 重新生成（15,337 字节，SHA-256 `8AAD3ECC…A17CE57E`，无 BOM／CRLF），仓库外正反向应用和产物逐文件比对通过。2026-12-09 已用 FFmpeg 9.1 git 最新提交 `c287508b` 重建静态前缀（版本 `9.1-latest-9.1-git-c287508-vanta-av1-nonref`）、配对 libplacebo 7.391.0（D3D11＋Vulkan＋LittleCMS 2）和 mpv 候选核心；mpv 启用 `libavdevice`、`vulkan`、`lcms2`、`d3d11`、`luajit`、`zimg`。
- 最新链接曾误选缺少 glslang／SPIRV-Tools 传递依赖的 `libshaderc_combined.a`；最终用 pkg-config 覆盖层只把 shaderc 指回 `libshaderc_shared.dll`，FFmpeg、libplacebo 等仍保持静态库。核心实际导入 `libshaderc_shared.dll`、`libspirv-cross-c-shared.dll`、`vulkan-1.dll`。
- 最新候选核心作为 `mpv-3fp-test.exe` 放回本机，大小 56,385,369 字节，SHA-256 `BAC332D68786B11C24DFF953EE4B8A37860C91A87F33767595116DA36D181D17`；原 `mpv.exe` 未覆盖，SHA-256 仍为 `996D2C616CDCB42D19526301E7EE316921BEA46F090E37478A1CFCF4C6673455`。旧 f808 测试入口备份在 `backup/3fp-core/mpv-3fp-test-f808.exe`，SHA-256 `6D57FF37FCBAA77556607197723C558F14E8C9B88DC6EE2E9149B85CF0DD34D3`。
- 新增线程梯子 FATE（8 核预算钳制、16／24 核上限、边界、单窗口升档、呈现停住、暂停重置）与准入池 FATE（4K/8K 各像素格式、开局档、预爬升及上限、呈现/解码受限、健康回退、停住），`test-thread-ladder-fate.py`、`test-decode-pool-fate.py`、`test-decode-performance.lua` 全部通过。
- 最新核心动态升档已验证：8K 10-bit AV1 循环源在单核亲和、1× 播放和 `display-vdrop` 下产生确定的解码饥饿，实际 `vd-lavc-threads` 为 `4 → 8 → 12`，`thread-ladder-steps=2`；末次采样解码 669 帧、呈现 361 帧，80 个采样点无计数回退。mpv 用原生视频链重建和定位完成升档，没有重建整个播放器；单核限制只用于稳定制造饥饿，不是 8K 性能排名。
- 修正启动阶段误报：脚本现在通过空闲态 `property-list` 判断核心是否声明 `video-decoded-frame-count` 与 `video-presented-frame-count`。旧核心明确为假，新核心明确为真；不再因为解码器尚未创建而误报“缺少 3FP 解码属性”。
- 本轮仅本地修改，未提交、未推送、未打包、未发布；`master` 相对 `origin/master` 领先 2，工作树另有用户原有未跟踪文件。候选核心不启用 `libarchive`、`libcurl`、`javascript`、`vapoursynth`、`dvdnav`、`libbluray`、OpenGL、`rubberband`、`uchardet`，不能替代完整生产包的外设／网络能力。详细记录见专项文档和本文件末尾条目。

## 04 Config v1.6.11 重建覆盖（2026-12-05 15:00，Asia/Shanghai）

- 用户指定重新构建并覆盖 `04-mpv-config-v1.6.11.7z`。已完整重读《发布流程.md》，不修改流程或打包脚本；本次仅同步 04 包内 README、规范行尾并清理公开边界禁止文件，不触发 3.2 节大改动 Gate。
- 3.1：`git fetch origin` 后先快进本地 `master` 到 `6f28474`；安装器修复和固定样本已提交为 `fb5747b`。为避免夹带当前工作树中未审阅内容，04 构建在 `v1.6.11` 标签独立工作树完成，并仅补入旧 04 已包含的 manager 与开发级备份四件。
- 3.3／3.4：独立构建输出 5,400,416 字节，SHA-256 `2E2BF6914F0886CE412AB0A994278162487B5C7CFEAD1CE54C215A9493C86B4`。旧包为 5,414,123 字节、SHA-256 `906ebfae4619e95b16df030821fb5e0b698c7346fcd843f725011198b1522b88`。
- 内容核验：新包 286 个文件；README.MD 20,585 字节，已含 `VantaInstaller-win-x64-v0.3.16.exe` 且不再含 0.3.15。保留 `manager.json`、`manager-update.ps1` 和两份 `script-opts/backup`；移除 `portable_config/backup/dxdiag-tmp.txt` 与 `file_browser_favourites.txt`；4 个文本文件仅 CRLF→LF，预期外内容变化为 0。`7z t` 通过。
- 发布：GitHub Release `v1.6.11` 与 ModelScope `v1.6.11/` 已同名覆盖。GitHub 服务端大小和 SHA-256 与新包一致；两边匿名 Range 均返回 HTTP 206，`Content-Range: bytes 0-0/5400416`，ModelScope `X-Linked-ETag` 与新 SHA-256 一致。
- Release 说明已追加 04 重建条目；发布结果更新到 `docs/modernization/installer-release-results-v0.3.16.json`。04 本地产物位于 `release/04-mpv-config-v1.6.11.7z`，临时 `v1.6.11` 构建工作树已清理；本发布记录随当前文档提交。

## VantaInstaller v0.3.16 覆盖 v1.6.11（2026-12-05 13:05，Asia/Shanghai）

- 用户指定覆盖 v1.6.11 安装器。GitHub Release 先上传 `VantaInstaller-win-x64-v0.3.16.exe`，确认成功后删除 `VantaInstaller-win-x64-v0.3.15.exe`；Release 保持非草稿、非预发布和 Latest，仍为六项公开资产。
- GitHub 服务端核对：0.3.16 为 69,714,739 字节，SHA-256 `c68df7ac0866ac9d692eb6c962d01355ee0b12bfd8f8109b4a9f7fb4d80e5033`；旧 0.3.15 下载地址返回 404，新地址匿名 Range 请求返回 206，`Content-Range` 总大小一致。
- ModelScope `AerithDream/mpv-vanta-edition/v1.6.11/` 已上传同名 0.3.16；旧文件的 OSS 删除被 token 权限拒绝，改用官方 `repos/{type}s/{repo_id}/commit/{revision}` 删除提交（commit `ea2f0dd1d16c4ada1b029e71ff37f4d738868b91`），未删除 01～04。当前六项资产大小和 SHA-256 与 GitHub 一致，旧地址返回 404，新地址匿名单字节 Range 返回 206，`Content-Range` 为 69714739，`X-Linked-ETag` 与 SHA-256 一致。
- 仓库 README 的两处安装器文件名已更新为 0.3.16，Release 说明同步改为 v0.3.16 并记录两项修复。04 公开包未重打包，因此包内 README 仍保留 0.3.15 文件名；Releases 页面与仓库 README 已指向 0.3.16。个人私包未重打，仅本地副本仍内含 0.3.15。
- 发布结果记录在 `docs/modernization/installer-release-results-v0.3.16.json`。源码、测试与文档仍未提交，`master` 保持 `e73ce8c`。

## VantaInstaller v0.3.16 候选构建（2026-12-05 12:48，Asia/Shanghai）

- 已完整阅读根目录《发布流程.md》。本次仅构建安装器候选，不创建 GitHub Release、不上传 GitHub 或 ModelScope；安装器功能修复按 3.2 节独立工具条款不触发大改动 Gate。
- 3.1：`master` 为 `e73ce8c`；工作树包含 v1.6.11 标签同步、`input.conf` 升级修复和后台安装导航修复，尚未提交。候选构建按独立安装器流程执行，正式发布前仍需按流程整理提交。
- 3.3／3.4：候选包含 `UpgradeFiles.Apply` 覆盖升级 `input.conf` 修复和 `MainViewModel` 后台安装返回进度页修复；FATE、完整 `RescanRegression`、现代化检查与 UTF-8／LF 检查通过。
- 构建：按 4.1 节执行 `dotnet publish src\Vanta.Installer\Vanta.Installer.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true -o publish\win-x64`。`VantaInstaller-win-x64-v0.3.16.exe` 为 69,714,739 字节，SHA-256 `C68DF7AC0866AC9D692EB6C962D01355EE0B12BFD8F8109B4A9F7FB4D80E5033`；同时位于 `VantaInstaller/publish/win-x64/` 和 `release/`，未替换公开的 v0.3.15。
- 验证：PE `FileVersion 0.3.16.0`；从仅含该 exe 的独立临时目录启动，窗口标题 `Vanta Installer`，`CloseMainWindow` 正常退出；完整 `RescanRegression`、`vanta-navigation` 2 项、`vanta-upgrade-files` 1 项、`vanta-upgrade` 12 项、Release 构建 0 警告 0 错误和 `check-modernization --options-baseline-ref v1.6.11` 全部通过。未上传、未创建 Release。

## VantaInstaller 后台安装导航修复（2026-12-05 12:42，Asia/Shanghai）

- 复现：一键升级进入安装进度页后，点击品牌圆点返回首页或设置；再点“安装”导航时，`StartInstall()` 因 `InstallViewModel.IsRunning` 直接 `return`，页面不切换，后台下载继续，只能重启安装器。
- 修复：`MainViewModel.StartInstall()` 在安装运行中通过 `ShowInstallPage()` 回到现有进度页，不调用 `Reset()`；`StartUninstall()` 在安装进行中同样回到进度页；`Cancel()` 改为检查安装页实例的实际运行状态，避免离开页面后可绕过进行中状态退出。
- 回归：新增 `VantaInstaller/tests/RescanRegression/NavigationFate.cs`、`tools/fate/samples/vanta-navigation.json`、`tools/fate/ref/vanta-navigation`、`tools/test-vanta-navigation-fate.py`，覆盖从首页和设置返回正在运行的安装页 2 项固定样本。既有 `vanta-upgrade` 12 项、`vanta-upgrade-files` 1 项、Release 构建和 `check-modernization --options-baseline-ref v1.6.11` 全部通过。
- 安装器版本保持 0.3.15，源码已改、未构建发布。相关位置：`MainViewModel.cs:349`（返回进度）、`:368`（拦截安装中卸载）、`:568`（退出保护）、`:600`（显示进度页）。

## v1.6.11 本机升级新特性缺失修复（2026-12-05 12:34，Asia/Shanghai）

- 根因确认：`VantaInstaller v0.3.15` 的 `UpgradeFiles.Apply` 在覆盖升级时把 `portable_config/input.conf` 与用户状态文件一并跳过。v1.6.11 的 CB1 快捷键（`Ctrl+Alt+R`）和 Qwen 菜单／`Alt+F` 都定义在该文件，因此核心与 03 Qwen 实际已安装，但操作入口仍是旧的 `sub_fastwhisper`。
- 本机修复：用 04 发布包内的 v1.6.11 `input.conf` 恢复（242503 字节，SHA-256 `EF4948192FE4BF07802CA0381B196D74BA5EE9FAA4E6E52D2203A271FDFF3CB1`）；旧文件备份在 `backup/input-conf-pre-v1.6.11-20261205/input.conf`。旧 `sub-fastwhisper.lua`、`sub_fastwhisper.conf`、`Faster-Whisper-XXL/` 和旧构建脚本移至 `backup/retired-fastwhisper-20261205/`。
- 安装器源码：`UpgradeFiles.cs` 不再跳过 `input.conf`，仍保留 `portable_config/files/`、`sub_qwen.conf`、`audio_passthrough.conf`；新增 `UpgradeFilesFate` 与 `tools/test-vanta-upgrade-files-fate.py` 固定样本/参考输出回归。`vanta-upgrade-files` 1 项和既有 `vanta-upgrade` 12 项通过，`dotnet build` 零警告零错误，`python -X utf8 tools/check-modernization.py --options-baseline-ref v1.6.11` 的 Lua 153／Python 144 及各项检查全部 PASS。
- 本机验证：`mpv v0.42.0-dev-g1eab28e7b-vanta-cb1`，`cb1-hdr10`／`cb1-sdr` 属性存在；启动探针为 `Ctrl+Alt+r → cycle-color-pipeline`、`Alt+f → sub_qwen generate`，`sub-qwen.lua` 已加载且 `sub-fastwhisper.lua` 不再加载；Qwen runtime 为 Python 3.14.6／sherpa_onnx 2.0.3。04 包 288 个文件修复后 diff=0；03 包 2078 个文件无缺失、无大小不一致。
- 安装器版本保持 0.3.15，未构建发布；工作树已按 `v1.6.11` 标签同步构建脚本、版本记录、Qwen 源码与配置，个人 `uosc.conf`／`window_size_position.conf` 未改动。`master` 仍指向 `e73ce8c`，本轮变更未提交、未推送。

## v1.6.10 安装器同名覆盖与私包重打（2026-11-30 20:27，Asia/Shanghai）

- 第 3.1 节：`git fetch origin` 后 `master` 与 `origin/master` 同步于 `e6a8134`。安装器与固定样本、README 已单独提交 `bf1a6b8`，两份个人配置未纳入提交。远端 `v1.6.10` 指向 `72dbde7`，为可编辑的正式 Latest。
- 第 3.2 节：只覆盖 `VantaInstaller-win-x64-v0.3.14.exe` 并用同版正式 01／02／04 重打私包。包结构、覆盖顺序、版本号和打包脚本无变化，适用独立安装器发布豁免。
- 第 3.3／3.4 节：README 已补充按需升级，12 项 FATE、既有 aria2 与重扫、Git 差异检查通过。没有 Lua 源码变化；由相同公开归档解包的隔离目录在 D3D11／Vulkan 各完成 SDR、PQ、HLG 真实播放、模式往返、窗口变化与暂停恢复。
- 第 4／5 节：五个公开 01～04 归档的名称、字节数及 SHA-256 已逐项与 GitHub 比对；四个逻辑归档 `7z t` 通过。安装器通过自包含发布、单文件启动与正常退出，PE 版本信息包含功能提交。已备份旧 EXE。私包用原脚本压缩并通过验收，五个既有公开归档通过边界审计。GitHub 与 ModelScope 同名替换完成并核验。

## VantaInstaller 一键升级按包判断（2026-11-30 20:04，Asia/Shanghai）

- 01 Base 和 04 Config 仍按发布顺序安装。02 Extras 与 03 Faster-Whisper 用各自的包内说明识别归档来源，并逐卷比较 GitHub Release 的大小和 SHA-256。已装且一致的扩展直接沿用，缺少来源或上次解压中断的扩展可重新安装。仅有私包 03 占位说明时跳过下载。
- 核对 v1.6.9 → v1.6.10 的真实发布资产。02 两卷和 03 全部相同，仅选 01／04 时下载量为 152701098 字节，少下载 4298469110 字节。仓库开发目录没有两份扩展包说明，运行时会保守重装已有扩展来建立来源。
- 升级计划用于下载、目录扫描和安装校验。固定 FATE 12 项、安装器原有重新扫描／真实 aria2 回归及 .NET Release 本地构建通过。候选位于 `VantaInstaller/src/Vanta.Installer/bin/Release/net10.0-windows/`。
- 安装器版本保持 0.3.14，未替换用户安装、未提交、未发布。master 与 origin/master 的 HEAD 同步，工作树保留本轮修改和原有两份个人配置差异。

## v1.6.10 正式发布完成（2026-11-29 21:25，Asia/Shanghai）

- `v1.6.10` 标签指向构建记录提交 `72dbde76bf90612aa4c5d8665f364f5a10d1a698`。功能提交 `736d010`，固定样本与补丁提交 `07ce3b805d91f7db2317a0508a770e7f687d9493`。
- [GitHub v1.6.10](https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.6.10) 已正式发布并设为 Latest，非草稿、非预发布。六项公开资产名称、数量、字节数及服务端 SHA-256 全部通过，未出现私包或重复资产。
- ModelScope `AerithDream/mpv-vanta-edition/v1.6.10/` 六项同步完成。匿名 Range 请求均为 HTTP 206，`Content-Range` 总大小和 CDN SHA-256 全部一致。
- 个人私包 `mpv-full-private-v1.6.10.7z` 为 3051697594 字节，仅本地保留，明确未上传 GitHub 或 ModelScope。
- 发布结果记录在 `docs/modernization/release-results-v1.6.10.json`。完成该结果提交后，工作树只保留用户本地 `uosc.conf` 与 `window_size_position.conf` 偏好。

## 当前 v1.6.10 构建验收通过（2026-11-29 21:02，Asia/Shanghai）

- 用户指定当前版本末位加一发布，目标为 `v1.6.10`，并明确豁免第 3.2 节 mpv 核心与运行时变化触发的大改动 Gate。已完整阅读根目录《发布流程.md》，未修改该流程或构建脚本。
- 第 3.1 节：`git fetch origin` 完成，基线 HEAD 为 `6158bb9`，`master...origin/master` 同步。功能与测试已整理为提交 `736d010`、`07ce3b8`；版本、构建和发布记录将作为独立构建记录提交。个人 `uosc.conf` 与 `window_size_position.conf` 偏好不进入提交或公开包。
- 第 3.2 节：公开 01 Base 会收录根目录新核心 SHA-256 `e9876577fe0288e4b7e1b0dadf66163f9ac66f450bbdba288e4832db1af7dd00`，配对 mpv／libplacebo 3FP 补丁、FFmpeg AV1 nonref 补丁和 OSD 字体共享补丁位于 `tools/patches/`。用户已明确豁免。
- 第 3.3／3.4 节：实际安装版与包内 150 份 Lua 语法、Lua 色彩事务、伪显示配置、Python／JSON、UTF-8 无 BOM／LF、补丁正反向应用与 `git diff --check` 通过。75 项输出与信令、12 项静态 HDR、16 项兼容 SDR、15 项 MaxCLL、6 项 HLG 黑边、12 行 OSD 字体、6 项稀疏 HDR10+、策略／播放过载和四类解码器重载生命周期通过。真实 SDR ACM 实片使用 D3D11VA，物理 HDR 面板仍不可用。
- 第 4／5 节：01／04 与同版私包重建。02 两卷和 03 在输入集合、大小、CRC、最新时间及来源归档完整性全部一致后逐字节复用 v1.6.9。全部归档 `7z t`、SHA-256、分卷小于 2 GB、公开边界、版权边界、版本标记、1431 个配置逐字节覆盖及 11804 项私包并集通过。
- 实际 01／02／04 合并包与私包各通过六组 D3D11／Vulkan 完整配置实播，覆盖 SDR、PQ、HLG、标准／HQ 往返、窗口变化和暂停恢复。私包内含同 SHA 的 VantaInstaller 0.3.14、Faster-Whisper 占位，严格仅本地保留。
- 构建结果见 `docs/modernization/release-build-results-v1.6.10.json`，原始证据和校验单见 `tmp/release-v1.6.10/` 与 `release/SHA256SUMS-v1.6.10.txt`。下一步是提交构建记录、创建并推送 `v1.6.10` 标签、发布六项公开资产与 ModelScope 镜像。

## HQ 色彩复验与播放优化（2026-11-29 20:25，Asia/Shanghai）

- 3FP 定值对照在 D3D11 和 Vulkan 的经典 SDR 最大相差 1 个 10 位码。ACM 最大线性分量误差 0.001355。HDR scRGB 的固定色块与参考相同。12 位 SDR 保持四个可分的相邻灰阶，BT.2020 测得扩展范围约为 −0.5874 至 1.6592。
- 渲染器在帧级换算静态 PQ 峰值与 Vivid 源峰值，按传递函数、色域和输出类型生成对应着色器。HDR10+ 曲线保留原 GPU 峰值运算的舍入方式。VO 的 HDR 光级提示只存峰值、平均值和 Vivid 标记，未声明的流不复制保持快照。
- 修复两个复验发现的问题。HDR10+ 流级声明可跨 lavfi 往返保留。暂停换入 ACM 片源时，对可定位文件以当前 PTS 重画一次，以重新确认交换链。稀疏 SEI 按真实呈现顺序检查，带流声明的维护构建在第 60 个连续缺失帧仍保持，在第 61 帧回退，后续新 SEI 立即更新，seek 清除旧场景。
- 已安装核心 SHA-256 `e9876577fe0288e4b7e1b0dadf66163f9ac66f450bbdba288e4832db1af7dd00`。上一核心 `70de4cf446099624a43803cc10b2e6133ff5109a14e8cc1fcf813b5829e9b37c` 和启动器已校验归档到 `backup/core-3fp-perf-20261129-201508/`。
- 安装版实片 A/B 固定 1600×900、D3D11VA、约第 8～13 秒。4K Vivid 的横向缩放与色彩输出阶段从 0.482 降至 0.451 ms/帧。两轮 GPU 各阶段总和的变化方向不同。`DSC_4038.MP4` 的 GPU 阶段总和约 0.93 ms/帧，各组掉帧计数增量均为零。结果见 `tmp/modernization/hq-perf/installed-comparison.json`。

## HQ 已对齐 3FP 逐帧 HDR10+、Vivid 峰值和 HDR 场景信令（2026-11-29 19:50）

- 固定 3FP 2026.11.25 源码 5efa9fc8 和原生 DLL 沿用上轮校验值。HDR10+ 对 1～3 个窗口分别构建 256 项单调三次曲线，IPT 中先映射内容目标，再转 SDR。拒绝无效膝点／锚点时仍使用可用的动态源峰值。取不到有效相对坐标时沿用 3FP 的整幅窗口处理。
- Vivid 按原版使用场景峰值。PQ 转 SDR 随最大 maxRGB，HLG 按原有 HLG／静态峰值处理。HDR10+ 的窗口 0 提供 HDR 直出内容光级，Vivid 保留原有静态信令及其缺省值规则。测试中的 HDR scRGB 色块与原版强制浮点输出完全相同。真实 HDR 面板尚缺。
- 活动核心 SHA-256 为 70de4cf446099624a43803cc10b2e6133ff5109a14e8cc1fcf813b5829e9b37c。旧核心 49d26468… 及启动器在 backup/core-3fp-dynamic-20261129-194826/。仅本机安装，master 工作树保留此前改动。

## HQ 在 SDR ACM 保留 FP16/scRGB，已安装并复核（2026-11-29 19:32，Asia/Shanghai）

- 10／12 位 Rec.709 在 ACM 以 sRGB 码值含义写入线性 scRGB。BT.2020、Display P3、DCI-P3 保留扩展分量，静态 PQ／HLG 按 3FP 转 SDR 后写 FP16。普通 8 位 Rec.709 走码值路线。系统 SDR 参考白优先，本机 DisplayConfig v2 报告 80 nit，缺失时回退 80。
- 对照 3FP 2026.11.25（5efa9fc8），原生参考 FFF.Native.dll SHA-256 为 1300cc5b8d1881618c4242351a4248bd74c78f5b34c72247f942405ea34250ef。固定输入在两后端的经典 SDR 最大相差 1 个 10 位码，ACM 最大线性分量误差约 0.00119。BT.2020 饱和色块读回覆盖 −0.5874 至 1.6592。12 位低两位可区分。模拟 HDR 直出静态色块与固定 FP16 参考相同。
- 已安装核心 49d26468b966678eab58177be4578877c74ed0e46114f8c446a3f5cfea65260d。上一核心 342e7523dcc741677606fa4535fdae87347bb78e4046282f8da5f0cb70022573 以及配套启动器保存在 backup/core-3fp-acm-20261129-192809/。日常启动器和候选启动器 SHA-256 相同。
- 有效 HDR10+ 在 SDR 条件下绕过静态分支，HDR scRGB 保留像素绝对亮度。Vivid 兼容 PQ 基层、DV P7 静态选择及 P5 保护已本机复播。动态曲线、多窗口处理、HDR 桌面逐场景信令和真实 HDR 面板仍需单独验收。

## HQ 的 3FP 静态 HDR→SDR 已安装（2026-11-29 18:36，Asia/Shanghai）

- 对照 FFF.Player 2026.11.25，提交 5efa9fc8fd28e4b6bcc53d0c4a16694626e8d80b。由本机 FFF.Player.exe 的单文件清单提取并核验原版 FFF.Native.dll。通过原生 D3D11 实际渲染接口取固定色块参考。3FP 当前保存的 HDR 映射 SDR 目标也是 80 nit，该保存值与本机 Windows DisplayConfig v2 实际报告 80 nit 分别核对，未推定用户手动设置。
- HQ 在 SDR 桌面采用 3FP 的静态 BT.2020 PQ／HLG → Rec.709 sRGB。使用上游 IPT 色度约束、BT.2390、无额外黑位补偿的 sRGB 编码，以及 MaxCLL→母版峰值→1000 nit 的来源和 203 nit 源峰值下界。目标采用 Windows 有效 SDR 参考白，缺失回退 80。已识别的动态元数据退出静态路径。
- D3D11／Vulkan 的生产路由 FATE 12 项通过，RGB10A2 每通道最大误差 1 个 10 位码阶。固定对照包含 PQ MaxCLL 97／400／缺失、HLG、系统白位 120 和缺失回退 80。完整便携配置确认本机使用系统读数，保持原始 MaxCLL／母版信息、PQ→普通 Rec.709 换片窗口与 D3D11VA。
- HQ SDR 兼容路线 16 项、MaxCLL 15 项、HLG 黑边 6 项、OSD 字体共享 12 行和 Lua 色彩事务均通过。新 mpv.exe SHA-256 为 342e7523dcc741677606fa4535fdae87347bb78e4046282f8da5f0cb70022573；旧核心与启动器备份在 backup/core-3fp-static-hdr-20261129-183607/。
- 整个 HQ 仍需核对高位深／广色域 SDR、HDR10+／HDR Vivid／杜比视界动态与 HDR 输出。当前 FFmpeg→libplacebo 桥接只把 HDR10+ 的第一个窗口传给现有映射；3FP 按窗口应用曲线，需要完整原始 ST 2094 数据进入渲染链。本机 SDR 显示器无法验收 HDR 实际交换链及面板输出。

## HQ 普通 Rec.709 SDR 保留 RGB 码值（2026-11-29 18:05，Asia/Shanghai）

- 依据用户选择，Windows SDR 桌面（含 ACM）下，HQ 对有效矩阵／原色为 BT.709、传递标记为 BT.709（mpv 显示为 BT.1886）的片源，按片源量程转换为 RGB 后保留码值。可信 ICC 及 HDR 桌面优先按既有显示策略处理。显式 sRGB、其他色域及 HDR→SDR 继续按需要转换。
- D3D11 的 HQ SDR ACM 通过 gpu-next 色彩提示协商 FP16/scRGB。普通 Rec.709 与需要转换的素材切换时共用输出窗口，避免撤轨。伽玛归还原配置后解除选项管理，异步通知核对当前值。
- 原片 DSC_4038.MP4 的 1396.311583 秒，D3D11VA、960×540、DXGI RGB10A2 sRGB，隔离实例的 HQ 与标准模式 1,555,200 个 RGB 通道码值逐项一致。完整便携配置副本复播到同帧，确认 HQ 保留码值、D3D11VA 及正常暂停。读回及状态见 tmp/modernization/dsc4038-sdr-compare/final-real-frame.json 和 final-portable-state.json。
- 双后端 HQ SDR FATE 16 行、MaxCLL 15 行、HLG 黑边 6 行及 Lua 色彩事务通过。原片读回测量的是送交 Windows 之前的交换链，未测 HDR 面板光学输出。

## 同一 SDR 原帧的标准与 HQ 输出对照（2026-11-29 16:44，Asia/Shanghai）

- 冻结 DSC_4038.MP4 1396.311583 秒的原始全范围 YUV 帧，D3D11 960×540 实际交换链读回。当前核心空配置自动输出和套装标准模式均为 RGB10A2／DXGI 色彩空间 0（sRGB），低梯度区域的原片 RGB 通道码 20／64／128 输出等效 19.94／64.06／127.87。
- 隔离实例按活动 HQ 的实测色彩参数复现 FP16／DXGI 色彩空间 1（线性 scRGB）；同样三档折算为 sRGB 码值 7.25／53.53／120.99。与上一轮桌面截图一致。活动模式、文件和 Windows 显示设置保持原样。
- 标准模式匹配本机空配置自动行为。HQ 的 BT.1886 解释匹配 HDTV 参考，不能从播放器标签推定所有 SDR 相机拍摄素材的监看意图。记录 tmp/modernization/dsc4038-sdr-compare/route-readback.json。

## 全范围 BT.709 原片的 SDR 对照（2026-11-29 16:16，Asia/Shanghai）

- 对照用户截图左侧 FFF.Player 2026.11.25（5efa9fc8）与右侧 mpv，实际 IPC 暂停点 1396.311583 秒。帧为 8 位全范围 BT.709 YUV，mpv 输入全范围 BT.709／BT.1886，D3D11VA 硬解、HQ SDR ACM／FP16 scRGB，HDR 关闭。FFF.Player 对应版本的 SDR 直出源码和截图数值一致。
- 独立用全范围 BT.709 矩阵、BT.1886 零黑位参考及 sRGB 编码复算对齐截图。低梯度区域平均绝对误差以 8 位码值计，mpv 对 BT.1886→sRGB 约 0.26，对原 RGB 直通约 7.02，FFF.Player 对直通约 1.01，对 BT.1886→sRGB 约 6.61。输入 RGB 通道码 20／64／128 的截图中位数，左侧 20／64／128，右侧 7／53／121，参考 7.3／53.5／121.0。
- 按 HDTV SDR 参考观看条件，右侧更贴近 BT.1886。结论限定于所测信号和截图，面板光学表现需另测。原始采样位于 tmp/modernization/dsc4038-sdr-compare/comparison.json。此次只读查询活动播放器和独立解码原片。

## OSD 字体共享已安装并完成复测（2026-11-29 15:41，Asia/Shanghai）

- 核心补丁 tools/patches/mpv/osd-shared-fonts.patch 以 mpv 1eab28e7b5 为基线。同一字体目录的 OSD 图层共享 ASS_Library，独立保留渲染器和轨道。运行时切换目录保留仍在使用的旧字体库，最后一个使用者销毁时释放。字幕继续独立管理字体。
- 原片完整配置、1600×900、D3D11VA／gpu-next，第 15／30／55 秒私有工作集分别由 715／807／897 降至 475／566／656 MiB，节省约 241 MiB。第 55 秒缓存均为 348.80 MiB。OSD 字体文件加载从 56 次降到 7 次，Noto 从 8 次降到 1 次。短预读对照由 545 降到 293 MiB。
- 固定输入和参考输出的 OSD FATE 12 行通过，包含与旧核心逐像素相同的 10 张软件截图。D3D11／Vulkan 的 uosc 菜单区域分别逐像素相同，HQ HLG 双后端 6 项通过。正式目录完整配置复播无 Lua 错误，使用该轮采样作为最终数据。
- 重用 Windows MSYS2 UCRT64 的增量构建，限制逻辑处理器 12–15 和 Ninja -j4，保留 11 月 26 日的 FFmpeg AV1 nonref 和 libplacebo。根 mpv.exe SHA-256 为 a94cd9e51373b9d7bb0c5598ba3ded7c3d60aa288d962652fbb8233ccda39ccc，mpv.com 与旧版逐字节一致。旧核心备份在 backup/core-osd-shared-fonts-20261129-153914/，构建、实播和像素记录位于 tmp/modernization/osd-shared-fonts/。


## 本地高码率播放内存实测（2026-11-29 15:25，Asia/Shanghai）

- 同片 1080p59.94 H.264 SDR，容器约 48.69 Mb/s。mpv 完整配置副本、1600×900、D3D11VA 直解与 gpu-next/D3D11，第 15／30／55 秒的私有工作集约 693／785／877 MiB，解复用缓存约 177／265／349 MiB。后向缓存可借未使用的前向额度，默认总量接近 350 MiB。
- 同窗口和解码路径，关闭可回退缓存并保留 1 秒预读为约 543 MiB。只移出副本的 fonts/osd、保留脚本与字幕字体后约 193 MiB，减少约 350 MiB。活动配置启动产生 8 次 libass 字体初始化，每次含约 35.3 MiB 的打包 OSD 字体。关闭自带脚本的对照仅初始化一次，约 117 MiB。空配置 D3D11VA 对照约 95 MiB。前一核心在完整配置、短预读对照约 490 MiB，日志有 7 次 OSD 字体初始化。
- 2 秒预读、64／16 MiB 额度且禁用缓存借用的实播对照在第 25 秒约 545 MiB，解复用缓存约 29 MiB。VSP Full 1.2.1 使用独立副本和已保存 3FP／VS 路线，启动后第 20–40 秒私有工作集约 293–295 MiB。采样通过 Windows PSAPI，VSP 启动后读盘增速与原片码率一致。


## 本地重编最新版 mpv 与 FFmpeg AV1 nonref 完成（2026-11-26 22:57，Asia/Shanghai）

- 采用 mpv Git 最新提交 `1eab28e7b5adab874dbe3dc5bb3883ec34be3d94` 和 FFmpeg Git 最新提交 `94cafa1805620244885192f3d9d020e2a425099d`，以本地 MSYS2 UCRT64 构建，libplacebo 保留已验证 HLG 修复的 `c2cf6e7`。用户要求改用小核后，新增依赖构建、候选核心全量链接和全部回归测试均限制在 i5-12600KF 能效核逻辑处理器 12–15，并行度 4。
- `tools/patches/ffmpeg/av1-nonref.patch` 在原生 AV1 帧分配和硬件提交前让 `NONREF` 丢弃不更新参考槽的新图像，`show_existing_frame` 保持输出。Lua 以 FFmpeg 的 `-vanta-av1-nonref` 构建标记识别补丁。固定样本帧头标注 `1958`、`5958`、`7958` ms 三张可见非参考图像。
- 候选核心启用 D3D11VA、Vulkan、LuaJIT、Sixel、subrandr、VapourSynth 和 JavaScript，并动态使用仓库既有 `lua51.dll`。实际依赖仅系统 DLL、`lua51.dll` 与 `vulkan-1.dll`，不携带 MSYS2 运行路径。
- 固定样本生命周期回归 26 项、双后端帧数测量 16 项和过载策略 11 项通过。D3D11VA 与 Vulkan 的 D3D11VA copy 均为 AV1 `192→189`、H.264 `192→105`、HEVC `192→97`、VP9 `192→192`；AV1 保留帧像素摘要与完整解码逐项一致，被移除的 PTS 仅 `1958`、`5958`、`7958` ms。HQ HLG 双后端无效像素均为 0，完整配置无 GPU 启动检查无错误。
- 原片完整 107.57 秒的 6448 张输出中有 286 张新可见图像可被 `NONREF` 安全丢弃，占 4.44%；另有 2744 张 `show_existing_frame` 展示已有参考且当前补丁保持输出。真实 8K 卡顿仍需结合之后的无游戏复播数据判断，不能仅凭补丁假定已彻底解决。
- 已验证核心已替换根目录 `mpv.exe`、`mpv.com`。新 SHA-256 分别为 `5bbcb0c33ea6cfe4f495cb84a5260ea2e76445b5e2dad82d4ce148c675651742`、`0b8e5f7a07864377162b61d8fe88a7d0a0411959b906ce1a588a8c9939bf0446`；旧核心、版本输出、构建命令、日志和验证结果位于 `backup/core-upgrade-20261126-av1-nonref/`。
- CS2 仍在占用大核和 GPU，真实 8K 双后端性能复播尚待游戏结束后执行，避免用被游戏污染的采样判断追赶效果。核心更新仅属本机工作，未提交、打包或发布。

## 硬解追赶改用真实非参考帧或限频同步（2026-11-26 20:12，Asia/Shanghai）

- 撤掉此前对硬解每两帧取一帧的固定滤镜。mpv 当前 FFmpeg `cd4e96eb3` 的原生 AV1 解码器未处理 `AVDISCARD_NONREF`。固定 192 帧样本在 D3D11VA 直出及 Vulkan 渲染下的 D3D11VA copy 均为 H.264 192→105、HEVC 192→97、AV1／VP9 192→192。
- 已验证的 H.264／HEVC D3D11VA 路径复用参考帧重载。稳定后尝试恢复完整解码并保留退避。其他硬解保留用户解码和输出设置，持续声画落后时限频重新同步。软件参考帧模式仍按原配置控制恢复。杜比视界映射自动恢复保持静默。
- 原 8K AV1 以已保存开关双后端复播，保留实际硬解、默认 skipframe 和约 59.94 fps 滤镜输出，确认各有一次自动同步。统计的是送往渲染的帧率，持续硬件压力仍可能造成掉帧。采样见 `tmp/modernization/validation/wild8k-native-overload.json`。

## 软硬解过载追赶与杜比视界换片提示（2026-11-26 20:00，Asia/Shanghai）

- 过载追赶沿用同一个保存开关。软解保留非参考帧追赶。硬解在持续落后或掉帧时选择每两帧中的一帧送往渲染，保留实际硬解、单帧格式及时间戳。持续落后可限频重新定位。关闭、切解码方式或换片移除自有滤镜，用户滤镜保留。
- 原 8K 59.94 fps AV1 的日常配置副本实测。D3D11VA 直出约 6.6 秒、Vulkan 渲染下 D3D11VA copy 约 5.1 秒自然触发，输出约 29.97 fps。另用已保存开关且无命令行覆盖，验证新脚本直接触发。原片仍有声画落后，首次重新定位到恢复播放分别约 3.5／2.4 秒。日志及对照汇总在 `tmp/modernization/validation/wild8k-hw-catchup-*`。
- 杜比视界映射在加载时静默恢复已保存偏好，手动操作继续显示反馈。固定片源三次加载及两次手动操作的 OSD 对照通过。

## 8K AV1 卡顿未触发过载追赶（2026-11-26 19:48，Asia/Shanghai）

- 复核 11 月 26 日用户实播日志。The Wild 为 7680×4320 AV1、59.940 fps，D3D11VA 硬解实际生效。脚本状态为追赶已开启、切换 0 次、等待原因为「硬解保持完整解码」。原日志有 16 次音频欠载和 60 条视频时间戳跳跃。
- 1600×900 完整配置副本复播。默认 D3D11VA 约 11.2 秒累计 433 个视频输出掉帧、解码器掉帧 0，采样声画差约 1.37 秒。仅在诊断实例指定软解时，核心日志 7.571 秒确认切换到 nonref，短测后段仍出现声画落后。
- 零复制、经 IPC 确认的双线性缩小且关闭线性缩小、空音频输出均仍大量掉帧。Vulkan 此处自动选用 d3d11va-copy，短测也未消除卡顿。现有证据不足以细分硬解吞吐、驱动同步和渲染输出的各自耗时。

## 当前 v1.6.9 已正式发布（2026-11-19 00:23，Asia/Shanghai）

- 用户要求更新 Release、版本号 Z+1，基于 v1.6.8 确定目标 v1.6.9。发布前已核对分支同步及目标标签和 Release 尚未占用。
- 已完整阅读《发布流程.md》。本次公开 01 Base 收录 shinchiro 20261111，较 v1.6.8 的 20261110 更换 `mpv.exe`、`mpv.com` 及随附手册。个人私包通过 01 Base 继承新核心。
- 用户已明确豁免第 3.2 节核心变更 Gate。既有个人窗口偏好、项目架构文档和未跟踪本地文件未纳入发布，HLG FATE 三项新文件及说明已纳入发布源码提交。
- 第 3.3／3.4 节已更新 README、版本记录和版本标记。实际公开包通过 35 项色彩回归、双后端六组完整配置实播、原 HLG 冻结帧和 uosc 双后端读回，两后端菜单合成前后均无无效像素。150 份实际包 Lua 语法及发行修改 UTF-8 无 BOM／LF、`git diff --check` 通过。
- 第 4／5 节已构建 01／04 与同版私包，02 两卷和 03 经完整输入、CRC、字节数、时间、来源归档和新归档核验后复用 v1.6.8。包内说明仍为 Extras 1.6.0／Faster-Whisper 1.5.7。VantaInstaller 0.3.14 沿用已通过启动及退出验收的同 SHA-256 文件。
- 已验证全部归档、SHA-256、分卷、公开包边界、1431 个配置与素材、版本标记、11804 项私包并集、根级安装器和 Faster-Whisper 占位。实际私包默认启动并持续输出视频。个人偏好逐字节恢复，`build/` 移入本地发行备份。
- 第 6／7 节功能提交 `908763a`、构建记录及标签 `0ef332e` 已推送。GitHub [v1.6.9](https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.6.9) 于 2026-11-19 00:21:40 正式发布并设为 Latest。草稿及正式状态的六项资产名称、字节数和服务端 SHA-256 均与本地一致。
- 第 7.1／8 节 ModelScope `AerithDream/mpv-vanta-edition/v1.6.9/` 公开目录恰有六项，匿名下载 HTTP 206 及 `Content-Range`、`X-Linked-ETag` 均通过。个人私包和独立校验单留在本机。结果见 `docs/modernization/release-results-v1.6.9.json`，构建产物在 `release/`，安装器产物保留。

## 当前 HQ HLG 黑边修复（2026-11-18 23:40，Asia/Shanghai）

- 本机活动核心已从 shinchiro 20261110 更新为 20261111，mpv `bcde6b93c`、libplacebo `c2cf6e7`。上游比较确认 `20b98c635a84` 是候选 libplacebo 的祖先。该提交修复 HLG 系统伽马低于 1 时黑位求幂产生 NaN 的问题。
- 固定 4K HLG 原帧、1600×900 下，旧版 D3D11 有 8065 个 NaN 像素，电缆区域有 3999 个。候选 D3D11／Vulkan 读回均为零。活动 `mpv.exe` 以完整配置副本复测，进入 HQ SDR ACM，保留系统 80 nit 参考白、Catmull–Rom 线性缩小和 FP16/scRGB。双后端播放及开启 uosc 模糊菜单的交换链均为有限值且画面正常。
- 新增 `tools/test-hq-hlg-black-edge-fate.py` 及合成 10-bit HLG 样本和固定参考。旧版 D3D11／Vulkan 各有 4352 个无效像素，新版均为零、黑位及近黑顺序通过。活动核心 HLG 6 项、HQ SDR 8 项、PQ 静态元数据 6 项和 MaxCLL 15 项全部通过。
- 候选归档 `backup/core-upgrade-20261113/mpv-x86_64-20261111-git-bcde6b93cc.7z`，SHA-256 `f259b5fd4b5c395617c948a4fadcdf55bba1c5282fb7c13e88626b3f71072baf`。回退副本及哈希清单位于 `backup/hq-hlg-core-fix-20261118-233913/`，更新文件为 `mpv.exe`、`mpv.com`、`doc/manual.pdf`。
- 2026-11-18 当轮仅作本机修复。个人播放配置及 Windows 显示设置未改，未清理着色器或驱动缓存。v1.6.8 使用 20261110，随后 v1.6.9 已纳入这项核心升级。

## HQ HLG 暗边读回诊断（2026-11-18 23:16，Asia/Shanghai）

- 同一冻结 4K 10-bit HLG 帧缩至 1600×900，以既有 D3D11 探针在 `Present` 前读取原始 FP16/scRGB。整帧 8065 个像素含 NaN，其中电缆区域 3999 个。强制 `dither-depth=8` 后 RGB 数值及 NaN 分布相同，关闭线性缩小后整帧降至 342 个。
- 本机 HLG OOTF shader 在 `hdr-reference-white=80` 使用负指数 `-0.18227762`，零亮度可触发零底数的负幂。单改 `target-peak` 至 500 时计数不变，单改 `hdr-reference-white` 至 500 时指数为正且整帧 NaN 为 0。后者改变 HLG 曲线，仅作诊断。上游源码已有零亮度保护，待验证包含保护的核心。
- 纠正先前对 Windows 8-bit 量化及 VSP 实际交换链的确定归因。VSP 实播尚未读回。生产配置、核心与版本未改。私有固定帧与 `summary.json` 位于忽略目录 `tmp/modernization/hlg-edge-mv3tx9tx/`。

## 当前本地清理与分支归档完成（2026-11-15 15:15，Asia/Shanghai）

- 用户要求清理分支并把可清理的旧内容暂存到 `trash/`，同时明确仓库继续使用 `master`，不创建或改名 `main`。
- `research/lsfg-windows` 已确认完全并入 `master`，先导出并在 `trash/cleanup-20261115/git/research-lsfg-windows.bundle` 验证通过后删除本地分支；分支提交 `a9732f6754ebed3172b2b67f320aa1d47d7dd619` 完整保留。当前本地及远端均只剩 `master`。
- 旧版 Release 资产/校验单、v1.6.6/v1.6.7 历史构建备份、v1.5.7 归档、旧项目清理备份、整个 `tmp/`、误生成的根目录 `$null`、旧清理文档和 2026-11-02 `.workbuddy-ai` 记忆已按原类别移入 `trash/cleanup-20261115/`。
- 本次共归档 40 个顶层条目、210642 个文件和 109302885075 字节；`MANIFEST.json` 记录原路径、目标路径、类型、文件数、字节数和时间，未永久删除任何归档内容。
- 当前 v1.6.8 六项公开包、个人私包、两份 SHA 清单、安装器及 `backup/release-v1.6.8-20261115` 构建证据保留；当前包与私包的 SHA-256 清单复核通过。
- Frida 测试依赖 `backup/hdr-sdr-fix-20261113/deps`、个人私包快照、核心升级备份、个人 `uosc.conf`/窗口设置及仍在使用的 `docs/项目架构.md` 均保留。用户后续可直接删除整个 `trash/cleanup-20261115/`。

## 当前 v1.6.8 已正式发布（2026-11-15 14:55，Asia/Shanghai）

- 用户已明确授权按《发布流程.md》发布 Release。流程原件已再次完整阅读且不修改；本次仍为普通 HQ 静态 PQ→SDR MaxCLL 修复，核心、运行时、构建脚本、包结构、覆盖顺序和版权边界未变，3.2 大改动 Gate 不触发。
- 3.1：`git fetch origin` 成功，`origin/master` 为 HEAD 的祖先；释放源为功能提交 `551fa2f` 和构建/校验记录提交 `e39c48d`，`master` 领先 `origin/master` 2 个提交。远端无 `v1.6.8` 标签或 Release，未发现上次中断产生的半完成发布。
- 3.1 工作树中原有 `docs/项目架构.md`、个人 `uosc.conf`/`window_size_position.conf`、`$null`、`.workbuddy-ai/` 和 `docs/项目架构清理-20261102.md` 均属发布前已有用户本地差异；本轮保持逐字节不变、不提交、不进入包，发布标签从干净 HEAD 创建。
- 3.3：`STATUS.md`、`version/工作进度.md`、`version/版本迭代记录.md` 和 README 已记录 1.6.8 功能、构建、SHA 与升级边界。3.4：实际公开包 MaxCLL 15 项、HQ 8 项、静态元数据 6 项、双后端六组实播、私包启动、150 份包内 Lua 语法、UTF-8/LF 和 `git diff --check` 均通过。
- 4/4.1.1：01/04 与个人私包已构建；02 两卷/03 在完整输入集合、大小、CRC、时间、来源及新归档完整性核验后原样复用 v1.6.7，归档内 README 版本说明差异已记录。5：全部公开归档、版本标记、公开边界、1431 项配置覆盖、11804 项私包公开并集、安装器/FW 占位、分卷大小、实际包播放和 SHA 均通过。
- 6：发布前记录提交 `41da4e0`；`v1.6.8` 标签和 master 已推送，二者均指向 `41da4e055bf34a3cc5bb2bd11cfde54e313f399f`，远端核验一致。
- 7：GitHub [v1.6.8](https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.6.8) 于 `2026-11-15 14:49:12 Asia/Shanghai` 正式发布，`draft=false`、`prerelease=false` 且为仓库 Latest。草稿上传六项后备注明/数量/大小/SHA全部与本地一致，之后才切换正式状态；无重复资产或私包。
- 7.1：ModelScope `AerithDream/mpv-vanta-edition/v1.6.8/` 六项公开资产已同步；六条匿名 Range 请求均 HTTP 206，`Content-Range` 总大小与本地一致，CDN `X-Linked-ETag` SHA-256 逐项一致。私包未上传 GitHub 或 ModelScope。
- 8：结果已写入 `docs/modernization/release-results-v1.6.8.json`、版本记录和中文进度；结果记录提交 `b7b9f8a` 已推送，远端 master 同步。`release/` 保留全部本地产物与公开/私包 SHA 清单，根 `build/` 无残留；发布使用的临时干净工作树已移除。

## v1.6.8 全部本地构建验收完成（2026-11-15 00:30，Asia/Shanghai）

- 用户Z+1授权已完成：01/04重建、02两卷/03按4.1.1全输入核验后复用1.6.7，同版个人私包3038195672字节已构建，安装器0.3.14同SHA沿用。所有产物与公开/私包校验单位于release。
- 3.1 功能/版本准备本地提交551fa2f，构建记录待本地提交；master领先origin，按用户要求不推送。原架构/uosc/window/.workbuddy-ai/$null差异保留不夹带。3.2 普通脚本修复无Gate，核心/运行时/脚本/包结构/流程均未改。
- 3.3 版本纯标记1.6.8、历史/README/中文进度更新；当前正式线上仍1.6.7。3.4/5 全部归档完整性/公开边界/分卷/版本/1431配置覆盖/11804私包并集/安装器与FW占位/SHA通过。
- 实际包MaxCLL15项、HQ8项、六组双后端实播及私包默认持续视频通过；150包内Lua语法、编码/Python/diff通过。个人六类偏好逐字节恢复。
- 4 依4.1.1受影响子包+复用并完整执行build-full-private。6 仅本地提交，不创建标签/推送。7/7.1 用户明确暂不上传发布，GitHub/ModelScope未改。8 build已安全归档backup/release-v1.6.8-20261115/build-staging，无根build残留。
- 机器报告docs/modernization/release-build-results-v1.6.8.json；证据backup/release-v1.6.8-20261115。私包严禁公开上传。

## 当前 v1.6.8 本地打包准备（2026-11-15 00:16，Asia/Shanghai）

- 用户明确Z+1构建公开包及个人私包，暂不上传发布；当前正式1.6.7，目标1.6.8，无需另定版本。
- 已完整阅读发布流程、AGENTS、STATUS与构建入口。3.1 git fetch后master/origin一致，HEAD71ef8aa；本次修复/测试/文档待整理本地功能提交，原个人uosc/window/架构/.workbuddy-ai/$null保留不夹带。
- 3.2 本次只新增普通Lua/选项/状态显示，递归复制已覆盖；构建脚本、核心、运行时、版权边界、包数量和顺序不变，不触发Gate。流程原件不改。
- 3.3 版本标记纯1.6.8与版本历史已准备；STATUS/中文进度记录本地候选，线上仍1.6.7。
- 3.4 MaxCLL15项/原HQ8项/静态6项、完整实播、148 Lua及编码/diff已通过，实际包仍待验。4 重建01/04，02/03待全输入CRC/时间/来源7z核验后按4.1.1复用；必须构建build-full-private。
- 5 归档/边界/分卷/版本/全功能覆盖/私包并集/实际包播放待执行。6 仅本地整理提交，无标签/推送。7/7.1 按用户要求不上传GitHub或ModelScope、不建Release。8 构建完成后归档暂存、保留本地包与校验单。
- 个人偏好逐字节备份backup/release-v1.6.8-20261115/personal；构建期间使用发行默认并finally恢复。安装器0.3.14来源及既有实启验收待同SHA确认。

## 当前 HQ MaxCLL 优先修复完成（2026-11-15 00:11，Asia/Shanghai）

- 用户明确授权优先动态读取MaxCLL修复。新增hdr-content-peak脚本/conf；HQ静态PQ→SDR随元数据/换片变化读取原始MaxCLL，缺失/无效/矛盾回退。只覆盖渲染元数据，原片与原始母版保留。
- 标准/HDR输出、HLG/SDR及动态亮度/DV分支不覆盖；用户目标/滤镜接管保留，失败撤旧边界。状态显示所选MaxCLL，README/注释/FATE说明同步。
- 新15项固定参考通过，原HQ8项/静态6项及色彩事务/范围/HDR生命周期通过；原片D3D11VA、原生显示检测、FP16读回和完整脚本标准/HQ往返通过。148活动Lua语法、Python AST及UTF8/LF/diff检查完成。
- 原片母版1000/MaxCLL97，自动渲染边界97，目标与参考白80；峰值检测仍关闭/对比恢复0。真实动态HDR与HDR桌面端到端本轮未重测，不作面板光学认证。
- 未改核心/版本，未提交/推送/打包/发布；原个人配置/架构等差异保留。报告docs/modernization/HQ-MaxCLL优先修复-20261115.md及同目录结果JSON；私有帧只在忽略目录。

## 当前 HQ HDR→SDR 偏暗实测完成（2026-11-14 23:59，Asia/Shanghai）

- 用户恢复测试并提供原片/VSP路径。原片约5225.82秒，母版1000/MaxCLL97/MaxFALL55，独立解码帧最高RGB通道77.2017 nits。已验证母版能力与内容范围的源峰值选择是本段明显压暗的因果环节。
- 冻结FFV1帧逐字节回读等同原始YUV；1000→97只改映射边界，HQ选项及80 nits FP16/scRGB输出合同逐项相同，原始交换链明显变亮。峰值检测始终no、对比恢复始终0，不恢复先前已撤回的归因。
- 新增固定输入/独立样条参考FATE双后端6项通过，最大线性误差0.00064135<0.002；原HQ SDR 8项通过。40nit输出18.23→35.10、77nit输出27.48→64.65，均为信号等效值，非面板光度。
- VSP Full1.1.3实读INI为3FP native/SDR100；固定上游优先MaxCLL但还有paperWhite下界，曲线为BT.2390。随包DLL无窗口数值探针通过；未操作GUI/读取VSP交换链，不能称逐像素同图验收。
- 生产配置未改；本轮仅诊断/测试/记录，无核心更换、computer use、Actions、提交或发布。自动静态内容峰值策略尚未实现，不能无条件采用所有MaxCLL。详见docs/modernization/HQ-HDR转SDR偏暗实测-20261114.md及同目录JSON；私有帧/预览只在忽略目录。

## 当前v1.6.7同版本替换完成（2026-11-14 20:44，Asia/Shanghai）

- 用户指令已完成：撤回未发布的 Punch 路线；去除杜比视界防御性后缀的版本已替换今天 v1.6.7 发布。标签 `6e0dd87c76ebbc5c1d82c42c1928158daefabe49` 保持不动，仅覆盖 01/04。
- 功能提交 `16368dd`、构建记录提交 `7fc6482` 已推送 master；OSD 只保留“杜比视界映射：动态/静态”，移除“当前未应用静态”“RPU 已关闭”等后缀；P5 真实功能提示保留。
- GitHub [v1.6.7](https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.6.7) 仍为正式 Latest/非草稿/非预发布；01/04 同名资产已覆盖，02/03/安装器0.3.14未变。远端六项名称/数量/字节/SHA与本地一致，无重复资产、无私包。
- ModelScope `AerithDream/mpv-vanta-edition` 的 v1.6.7/01、04 已替换；六项匿名 HTTP 206 且大小逐项一致，历史版本未删除，私包未上传。
- 本地 01 `137139870` 字节/`de2d9e6e…e6ca6c`，04 `5385052` 字节/`74a70828…3cbbf9`，私包 `3038136371` 字节/`d0beb141…a610722`，仅本地。149 Lua、UTF-8/LF/diff、全部归档、1429 配置覆盖、11802 私包并集、HQ/实播/解码/过载/缓存 FATE 和私包实启均通过。
- 旧 01/04/私包及校验单硬链接留档 `backup/release-v1.6.7-defensive-replace-20261114/old-release`；个人 uosc/window/playback 偏好已逐字节恢复，架构文档与 .workbuddy-ai 未夹带。
- 报告：`docs/modernization/release-build-results-v1.6.7-defensive-20261114.json`、`docs/modernization/release-results-v1.6.7-defensive-20261114.json`。

## 当前v1.6.7发布完成（2026-11-14 14:29，Asia/Shanghai）

- GitHub正式Latest：https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.6.7；六项公开资产名称/数量/大小/SHA全部与本地一致，非草稿/非预发布，无私包或重复安装器。ModelScope v1.6.7/六项同步且匿名下载大小一致。
- 本次发布通用软解过载追赶（持续落后或掉帧触发、本片保持、限频重新同步）和着色器缓存维护（菜单与installer离线入口，保护源码/历史/设置，AMD模式可选重置共享VkCache）。核心沿用已验收20261110，安装器0.3.14同SHA沿用。
- 用户明确Z+1并放行门禁；流程和构建脚本除已审阅04 installer依赖复制外未改。01/04及同版私包重建，02/03核验后由1.6.6原样复用，包结构/顺序不变。
- 全部归档完整性/公开门禁/版本/分卷/1429配置逐字节覆盖/私包（3038059228字节）并集和安装器/FW占位/SHA通过。实际公开包双后端HQ八项、六组实播、四类解码重载及过载/缓存FATE通过；实际私包默认启动通过；149 Lua语法与UTF-8/LF/diff通过。
- 标签v1.6.7=`6e0dd87c76ebbc5c1d82c42c1928158daefabe49`，保持构建提交；结果收尾另行提交推送master。原v1.6.6标签不变。个人uosc/window/playback偏好逐字节恢复；原有架构/清理文档和.workbuddy-ai保持未夹带。
- 私包release/mpv-full-private-v1.6.7.7z仅本地；build已归档backup/release-v1.6.7-20261114/build-staging，release保留公开/私包及校验单。报告docs/modernization/release-results-v1.6.7.json及build/playback/decoder同目录。

## 当前v1.6.7全部构建验收完成，待发布（2026-11-14 14:13，Asia/Shanghai）

- 用户授权发布、Z+1且门禁通过；功能提交9e7d57f。01/04及同版私包重建，02/03按4.1.1核验后逐字节复用v1.6.6；包数量和覆盖顺序不变，流程原件未改。
- 01/02两卷/03/04/安装器六项公开资产及本地私包已生成。全部归档7z t、公开边界、分卷大小、1.6.7纯标记、ffmpeg/Logo/窗口状态、版权边界、安装器SHA、Faster-Whisper占位通过。
- 1429个配置/模块/素材逐字节覆盖；私包3038059228字节，公开并集11802个文件大小/CRC一致，安装器同SHA，仅本地。
- 实际公开包双后端HQ八项、六组SDR/HDR实播及暂停窗口模式往返、四类解码生命周期、过载追赶固定/真实FATE、缓存维护11项通过；实际私包默认启动与持续视频通过。149 Lua语法、UTF-8/LF及diff通过。
- 构建报告docs/modernization/release-build-results-v1.6.7.json；实播、解码生命周期同目录；evidence backup/release-v1.6.7-20261114。上传尚未开始。
- 下一步：提交构建记录，创建v1.6.7标签并推送；GitHub草稿上传六项并核验后转正式Latest，再同步ModelScope；私包不得上传。

## 当前v1.6.7发布准备（2026-11-14 13:58，Asia/Shanghai）

- 用户授权发布Release、Z+1并“门禁通过”；当前正式1.6.6，目标1.6.7。根AGENTS、发布流程全篇、STATUS与HandShake已读，git pull --ff-only无新增；v1.6.7标签不存在。
- 3.1工作区：master与origin一致；本地过载追赶/缓存维护及文档待审阅提交；原架构清理文档、uosc/window个人差异和.workbuddy-ai保留，不夹带。待按功能→构建→结果分次提交。
- 3.2：04脚本新增两个installer文件显式复制，用户本轮明确放行；不改流程原件/核心/运行时/包数量与顺序，无Actions或computer-use。
- 3.3：标记与版本记录提升1.6.7，保留1.6.6完整历史；README已含新功能与01/04交付说明，STATUS及中文进度追加。
- 3.4：既有功能FATE通过，正在复核最终源码与实际归档；审阅发现同模式同步退避计数上限需由3调4，保证10/20/40/60秒，已补固定参考覆盖60秒封顶。
- 4/4.1.1：重建01/04及私包；02/03先全输入集合/大小/CRC/时间/来源完整性及SHA核验后才复用。5：所有归档边界/完整性/版本/完整覆盖/实际包播放与新功能/安装器/私包并集待执行。6～8：尚未提交、上传或发布，全部验收后推进。
- 偏好逐字节备份backup/release-v1.6.7-20261114/personal；临时构建发行默认后finally恢复。私包必须仅本地。

## 当前着色器缓存维护完成（2026-11-14 13:52，Asia/Shanghai）

- 用户明确不改mpv核心，要求缓存清理机制；后续指定两个清理脚本放installer并随发布打包。实现installer/clear-shader-cache.ps1和installer/mpv-清理着色器缓存.cmd；portable_config/scripts/shader-cache.lua仅负责菜单和状态。工具→缓存维护提供普通清理、额外AMD Vulkan缓存重置、查看结果。
- 独立任务先预检，等待全部标准mpv/mpvnet实例及明确请求父进程退出，再重新枚举最后写入的缓存。只逐文件移动到根backup/shader-cache，含原路径/SHA清单；占用或重解析点子项跳过报告partial，根/祖先重解析点与越界路径拒绝。用户历史/进度/偏好/ICC/GLSL保留，不每次启动自动清理。
- AMD模式额外处理LOCALAPPDATA/AMD/VkCache根的编号parc，属于共享驱动缓存，菜单与离线入口明确影响其他应用。测试LOCALAPPDATA重定向到夹具，没有清空当前用户真实驱动缓存。自定义mpv缓存仅接受config/cache/shaders_cache及子目录，外部路径拒绝；不处理NVIDIA/Intel驱动缓存。
- 固定文件样本/参考输出11行通过；真实Windows文件锁/目录联接/多实例等待/退出新增缓存/重复请求/中文引号路径、旧0.41和当前0.42核心/无可选读取模块、D3D11/Vulkan实际清理后重建通过。141 Lua语法、PS解析、Python AST、UTF8 LF、原色彩/解码单元及diff通过。WindowsPS5.1以UTF8显式载入，避免系统代码页误解析；状态原子替换。
- 01既有installer递归复制收录两入口；04构建脚本已补显式复制及缺失检查，实际执行复制片段逐字节核验，私包既有01/04并集继承。已完整阅读发布流程，未改原件；04构建脚本变更将命中正式发布3.2评估，本轮不是发布任务，未构建归档/提交/推送/上传或提升版本，线上仍v1.6.6。
- 文档README、tools/fate/README、docs/modernization/着色器缓存维护-20261114.md和shader-cache-results-20261114.json；实际输出tmp/modernization/shader-cache-fate，日志已复制backup/shader-cache-maintenance-20261114。git pull --ff-only无新增，起始多项本地过载追赶/个人差异保留；无computer-use/Actions/核心变更。

## 当前过载追赶跟进修正完成（2026-11-14 13:23，Asia/Shanghai）

- 2026-11-14 13:28口径补充：3～4.5秒是含精确定位/预解码/输出恢复的切换总耗时，非解码器创建；旧日志5.467s选定、9.077s首帧。保存的开启状态跨视频自动监测，只有参考帧临时模式每片重置。
- 默认改为 `catchup_recover=no`：进入后本片保持参考帧模式，避免低延迟被误判为全帧解码余量并反复重建；用户关闭、换片或明确选择硬解恢复。可显式配置自动恢复，仍保留原驻留／退避。
- 补齐完整解码持续掉帧触发：2秒至少3帧／5%，持续1.5秒且近期仍增加；只在完整模式判定。参考帧模式持续落后750ms达2秒，可在同模式限频重新定位，不撤轨／不改跳帧参数／不重建解码器；10/20/40/60秒间隔。状态区分模式切换／模式内同步次数。
- 策略FATE九行、真实核心24用例/12行通过，细化瞬态保护后以最终源码再跑双后端持续掉帧／保持／重复同步，解码器打开次数不增加。偏好九组、重载四种生命周期、色彩/HDR及140个scripts/modules Lua语法、Python AST与UTF-8 LF通过。
- 原OP 4K12-bit444/内封ASS/完整HQ/日常预算：双后端都进入并保持nonref，降到0.25倍后仍保持；自然未发生模式内同步，重复同步由固定快照真实核心验证。音频欠载关闭/开启D3D11=4/2、Vulkan=2/2，未解决音频稳定性。D3D11关闭组最大声画差285ms仍累计掉帧670，确认只看350ms声画差会漏检；不把掉帧单独等同CPU解码瓶颈。
- VSP固定commit源码核实：8K libdav1d CFR在独立关键包处落后>250ms进入、<75ms退出，DoSeek恢复完整解码；无本片保持记忆。切换替换上下文，不整文件重载或全局回溯定位，未测其具体停顿时长。
- 最近用户日志没有nonref（切换数全0），不能据此否定更早事件。关键帧跳转控制目标精度；hr-seek-framedrop控制精确跳转到目标前的中间解码，独立于播放过载追赶。保留用户关键帧偏好及overload-catchup=true/hwdec=auto-safe，不擅改。
- 报告及SHA已更新docs/modernization/overload-catchup-results-20261114.json；最终日志和样本在backup/overload-followup-20261114。HandShake沿用已读AGENTS/STATUS；INDEX不存在。git pull --ff-only无新增。仅本地修改，未提交/推送/打包/发布，线上仍v1.6.6；无computer-use/Actions，原无关差异保留。

## 当前通用过载追赶已在本地实现并验收（2026-11-14 12:48，Asia/Shanghai）

- 用户要求实现过载追赶，并明确要求通用和协调优化，拒绝仅AV1的分阶段交付。已实现通用软解参考帧追赶，菜单「视频→播放性能→过载追赶（省略部分画面）」；默认关闭，开启后才允许省略画面。需重启现有mpv窗口加载脚本。
- 350ms持续1.5s进入参考帧模式；稳定低于60ms至少8s后尝试完整解码，配合12s驻留、30s起步/最高240s退避。暂停/跳转/缓存/变速保护；无音轨墙钟回退；硬解、显式跳帧和时域滤镜隔离。仅保存开关，临时跳帧及视频轨均为文件局部，不跨片/启动保存。
- 复用解码事务锁，原地暂停/撤视频轨/安全定位/设置模式/恢复原轨并精确定位；音轨和当前文件保留，超时才安全整文件回退。用户硬解优先；画质撤轨期间保留还原责任。输出重建状态通知徽标截图等待/取消，消除重建空窗截图错误；状态未变化不重复通知菜单。
- 148 Lua语法/UTF-8 LF/diff、策略FATE4行、真实FATE22用例/10行、额外双后端七类命令行优先边界、原偏好九组/四种重载生命周期、色彩状态/HDR生命周期、HQ数值FATE八项及徽标预算/取消三组均通过。
- 完整HQ/日常线程预算/原8K AV1/WASAPI管线对照：D3D11关闭末尾落后13.258s，开启统计段最大79.670ms/末尾-0.246ms；Vulkan关闭12.960s，开启最大52.451ms/末尾-0.008ms，两组均无解码error或音频欠载。源10-bit420、FP16/scRGB及线程预算保持；此收益来自省略画面，不是48fps全帧软解。
- 本片进入/恢复预解码耗时：D3D11 3.617/4.499s、Vulkan3.954/3.248s。同步误差不包含停顿的连续播放承诺；30秒后用0.25倍速验证恢复，不混入1倍速统计。当前dav1d API需重建，未声称无缝。
- 说明docs/modernization/过载追赶与解码协调-20261114.md，结构化结果overload-catchup-results-20261114.json；原文件基线/探针/最终日志在backup/overload-catchup-20261114。原个人关键帧/1600x900/remember_size=no逐字节保留。
- 当前改动未提交/推送/打包/发布，线上v1.6.6仍是先前产物；root标记未提升。不使用computer-use或GitHub Actions，未改核心/运行时/发布脚本。保留原有架构/清理文档、两项个人偏好及.workbuddy-ai。

## 当前v1.6.6发布完成（2026-11-14 00:37，Asia/Shanghai）

- GitHub正式Latest：https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.6.6；六项公开资产名称/数量/大小/SHA全部与本地一致，非草稿/非预发布，无私包或重复安装器。ModelScope v1.6.6/六项同步且匿名下载大小一致。
- 本次包括mpv核心20261110（0.42.0-19-ga61f6c3ab、libplacebo7.387）、HQ元数据优先/关闭逐帧峰值分析、系统SDR参考白优先/80兜底、亮度来源说明，以及此前未上线的解码安全重载/异常恢复/偏好保存和解码菜单整理。字幕排版组件随核心更新，项目字幕样式配置不变。
- 用户已明确豁免核心升级Gate；流程和构建脚本未修改，01/04及同版私包重建，02/03核验后由1.6.5原样复用，安装器0.3.14沿用。不使用GitHub Actions或computer use。
- 全部归档完整性/公开门禁/版本/分卷/1427配置逐字节覆盖/私包并集和安装器/FW占位/SHA通过。147 Lua语法、源码UTF-8/LF、色彩状态/HDR生命周期、偏好九组、实际公开包双后端FATE八项/六组视频/四类解码重载、实际私包默认启动通过。
- 标签v1.6.6=`c701e0683c944ab08ce61b4d938960cd401e6566`，保持构建提交；结果收尾另行提交推送master。原v1.6.5标签不变。工作树保留原有个人偏好、架构/清理文档和.workbuddy-ai，不夹带、不清除；本轮发布文件应全部提交。
- 私包release/mpv-full-private-v1.6.6.7z仅本地；build已归档backup/release-v1.6.6-20261114/build-staging，release保留公开/私包及校验单。核心旧版及缓存备份保留，历史和偏好未清除。
- 报告：docs/modernization/release-build-results-v1.6.6.json、release-playback-v1.6.6.json、release-decoder-lifecycle-v1.6.6.json、release-results-v1.6.6.json。

## 当前v1.6.6全部构建验收完成，准备上传（2026-11-14 00:21，Asia/Shanghai）

- 用户已明确豁免核心升级Gate，目标1.6.6；功能提交08e50c2。01/04与本地私包重建，02/03按4.1.1由1.6.5原样复用，安装器0.3.14沿用，流程及构建脚本不改。
- 全部归档完整性/SHA/公开门禁/分卷/ffmpeg与Logo/1.6.6纯标记/个人状态排除/1427配置逐字节覆盖/私包11798并集CRC/安装器及FW占位通过。私包3038159404字节、仅本地。全部构建验收先于上传。
- 实际公开合并包双后端FATE八项、六组真实播放和四种解码重载生命周期通过；实际私包默认标准模式启动和持续视频通过。安装器真实启动及正常退出码0；147 Lua语法、UTF-8/LF与diff检查通过。
- 详细清单/SHA：docs/modernization/release-build-results-v1.6.6.json，实播与解码生命周期同目录。个人偏好已逐字节恢复；原有架构/清理文档与.workbuddy-ai未夹带。
- 下一步：提交构建记录、标签v1.6.6、推送master及该标签，上传六项公开资产并核对远端SHA，正式Latest后同步ModelScope；最后归档build暂存和结果记录。当前尚未上传，不能称为已发布。

## 当前v1.6.6构建验收中（用户已豁免核心升级Gate）

- 用户明确授权“豁免，继续发布”，目标1.6.6；3.2本次豁免有效，流程原件不改。功能提交08e50c2；此前8条本地提交将随本次发行同步。
- 01/04已构建，02/03由1.6.5逐字节复用并完成全部输入CRC/大小/时间、来源及新归档完整性/SHA核验；安装器0.3.14有效主窗口、正常退出和SHA通过。私包正在原脚本压缩，上传尚未开始。
- 已验收实际公开合并包：双后端8项HQ FATE、D3D11/Vulkan×SDR/HDR10/HLG六组真实播放/模式往返/窗口变化/暂停恢复，以及正常/失败/停止/换片四组解码重载生命周期。147 Lua语法/源码UTF-8 LF、色彩状态/HDR生命周期、偏好保存九组通过。
- 本机根路径Vulkan黑帧与同SHA干净路径正常的差异，在备份并移开AMD可再生VkCache后消失，根核心与实际包FATE均通过。原缓存52个parc文件及清单在backup/release-v1.6.6-20261114/amd-vulkan-cache；未改驱动设置、系统HDR或用户播放进程。本轮继续用20261110，不改为未验收构建。
- 下一步：私包完成后归档门禁/并集/完整配置覆盖/实际私包启动/SHA检查，构建记录提交、标签/分支推送、六项公开资产GitHub正式Latest和ModelScope同步，最后记录收尾。个人偏好由构建finally逐字节恢复；无关架构/清理文档和.workbuddy-ai保持原样。

## 当前v1.6.6发布前检查：等待核心升级Gate豁免（2026-11-13 23:56，Asia/Shanghai）

- 用户要求发布Release、补丁号Z+1；当前标记/线上版本1.6.5，目标确定为1.6.6，尚未修改版本标记或创建标签。
- 已完整阅读发布流程。3.2明确将mpv核心/运行时升级列为必须停止发布并由用户决定修订或豁免的情形；本次20261008→20261110命中。仅做只读检查与记录，未执行打包/上传/推送，未修改流程原件。
- 可审阅方案：沿用01→02→03可选→04边界与原构建脚本；01包含已验收20261110核心及配套文件，01/04包含HQ参考白与元数据优先修正，纳入此前未上线的解码安全重载/偏好保存修复。02/03仅在4.1.1核验通过后原样复用；安装器0.3.14无源码变化时沿用；同版私包必须在上传前构建验收，仅本地。
- 当前fetch成功，master领先origin/master 8、落后0；v1.6.6标签不存在。已有个人偏好、架构清理记录及.workbuddy-ai等差异须保留并审阅，不把无关内容混入功能提交。

## 当前本地核心升级完成（2026-11-13 22:30，Asia/Shanghai）

- 活动核心shinchiro20261110：mpv v0.42.0-19-ga61f6c3ab / libplacebo7.387 / FFmpeg b2b543c07。20261111在本机Vulkan黑帧未采用。双后端HQ FATE八项和完整配置原沙丘播放/模式切换通过，今日HQ策略保留。
- 6项原核心/配套文件保留backup/core-upgrade-20261113/old；所有替换文件与验收候选SHA一致。README与版本记录已更新。仅本地升级，项目发行仍1.6.5，未打包/提交/推送/发布。未来发布涉及3.2核心运行时Gate。

## 当前HQ亮度修正完成（2026-11-13 20:42，Asia/Shanghai）

- SDR ACM参考白改为有效系统值优先、缺失才80兜底；当前机器使用系统返回80，驱动峰值270不替代工作白。HQ默认关闭逐帧峰值分析，保留片源元数据/手动覆盖；状态页区分来源。
- D3D11/Vulkan原始GPU输出FATE八项、状态/HDR生命周期、Lua/UTF-8检查通过；原片45秒曝光收窄至0.942–0.944，无峰值Shader。未作物理校准，未一对一捕获用户具体异常帧。
- 仅本地源码与回归改动，未提交/推送/发布，既有个人改动保留。细节见末尾会话记录与backup/hdr-sdr-fix-20261113/verification.json。

## 当前亮度诊断补充（2026-11-13 20:13，Asia/Shanghai）

- 四组GPU对照已定位大幅动态曝光主要由hdr-compute-peak的逐帧分析驱动，场景阈值可加速响应；只关RPU仍存在。详见末尾会话记录与本地backup/dune-brightness-isolation-20261113/summary.json。
- 未修改生产播放配置；尚未捕获用户未提供时间点的具体同镜头异常，不能宣称已修复。

## 当前《沙丘》亮度突变诊断（2026-11-13 19:48，Asia/Shanghai）

- 用户反馈《沙丘》DoVi P8 在同一镜头中无固定规律地整体亮度突变；本轮只诊断，没有修改播放脚本、配置或持久偏好，未使用 computer use。
- ffprobe 实取本地 26,598,334,964 字节片源：3840×1604、HEVC 10-bit、24000/1001fps、BT.2020/PQ，DoVi Profile 8 / compatibility ID 1（HDR10 兼容底层），RPU 有、增强层无；抽样帧静态元数据 MaxCLL=787、MaxFALL=239、母版峰值4000 nits。
- 最近播放日志为《沙丘》5914秒起播会话，显示 ASUS VG249Q1A、HDR unsupported、HQ sdr-acm、scRGB 80 nits；播放中目标峰值与传递函数未反复切换。dv-map 当前 dynamic，未见切换静态滤镜。
- 日志含190条 Dynamic tone map target 曝光变化记录，例如进程14.985秒 exposure=0.962x / scene avg=1.3 nits，18.479秒 exposure=0.629x / scene avg=217.7 nits，28.821秒0.706x；直接证明当前渲染路径会按场景统计/元数据改变全图曝光。不同日志点可能跨镜头，不把这些点冒充用户所见同镜头故障复现；尚无精确影片故障时间与同步帧证据。
- profiles.conf 的 HDR2SDR 启用 tone-mapping=auto、hdr-compute-peak=auto、decay=20、scene threshold=1/3。RPU 动态元数据与逐帧峰值分析都是后续对照变量；不能单凭这些选项认定GPU峰值分析始终实际运行，不能保证只关 hdr-compute-peak 就停止全部动态亮度调整。
- 现有 ALT+d / 画面→HDR→杜比视界映射 可切静态（忽略RPU）；该选项会保存偏好。无窗口/无配置、vo=null、软件解码、同片5914秒两帧对照均exit=0：默认输出dolbyvision/bt.2020/pq；format=dolbyvision=no输出bt.2020-ncl/bt.2020/pq，确认本片可用HDR10底层作对照。此对照只验证路径与滤镜，不是GPU亮度故障视觉复现。
- 建议用户先用现有静态入口对照同片；若仍跳，再临时 set hdr-compute-peak no，进一步排查场景分析/核心动态曝光。代价是失去相应动态亮度适配，不应当作所有HDR内容的全局默认修复。
- Git pull --ff-only 返回 Already up to date；master领先origin/master 8条。保留既有STATUS、架构文档、uosc/window_size_position个人偏好等修改；仅新增本轮HandShake诊断记录，无提交、推送、发布或构建。原日志证据已存本地backup，避免后续播放覆盖。


## 开发体积核验与归档（2026-11-02 23:27，Asia/Shanghai）

- 用户要求核验后归档过期开发文件、将可安全删除内容移入 `trash`。活动体积 219.10 GB → 26.42 GB（含 `.git` 0.53 GB），未永久删除。
- 搬移 35 项／192.70 GB／445,236 文件到 `trash/project-cleanup-20261102-232722/`：`tmp/` 整体、`backup` 下 16 个构建暂存与打包前快照、`release` 中 v1.6.2–v1.6.4 旧版包。失败 0。
- 核验：v1.6.2–v1.6.5 的 02 两卷与 03 分包 SHA 逐字节相同（纯重复）；v1.6.5 的 01／04／02／03／安装器与 `SHA256SUMS-v1.6.5.txt` 一致；`mpv.exe --version` 正常；`git status` 仅剩清理前已存在的 2 项个人偏好改动。
- 归档 82,237 个文本文件为 `backup/project-cleanup-20261102-232722/开发文本证据.7z`（58 MiB，`7z t` 通过）。保留 v1.5.7 归档、v1.6.5 最新私包快照与 benchmark 共享夹具。
- 缺口：`release` 无 `mpv-full-private-v1.6.5.7z`，清单 `f1fc4e91…` 在磁盘无匹配；三份历史构建均不等值，需按 `build-full-private.ps1` 重建。未触发发布流程 3.2 Gate（仅本地文件搬移，未改包结构／构建脚本／核心运行时）。
- 报告见 [项目清理-20261102.md](../项目清理-20261102.md)；清单见 `backup/project-cleanup-20261102-232722/`（`inventory.json`、`move-manifest.json`、`verification.json`）。

## 当前1.6.5重载收尾候选完成（2026-11-01 19:43，Asia/Shanghai）

- 用户授权的重载失败／取消清理与精确恢复位置修复已完成，功能提交`ee41c2a`。已使用原脚本重建01／04及同版私包，02／03按4.1.1全输入CRC等核验后复用1.6.4，安装器0.3.14同SHA沿用。
- 3.1：fetch无远端新增，按功能／构建记录本地提交；暂不上传指令下不push、不移动原v1.6.5标签，master本地领先为预期。两项个人偏好逐字节恢复，未纳入提交或发行。
- 3.2：只改普通脚本／测试，不改核心、运行时、构建脚本、包边界或许可范围，不触发Gate；发布流程原件未改。3.3：STATUS／中文进度／版本同版候选记录已更新，README安装说明无需更改。
- 3.4：Lua模拟、真实正常／失败／停止／换片、多编码切换、偏好、22项解码菜单、AV1参数恢复均通过；145个Lua语法、源码UTF-8无BOM／LF及diff检查通过。旧文件正常卸载不提前清锁，过期回调不覆盖新选择；关键帧偏好下恢复1.000秒且还原hr-seek=no。
- 4／4.1.1：02的10473文件4603603173字节、03的5121文件4714825519字节，全输入集合／大小／CRC／最新时间未变；来源和新文件名7z t与SHA通过。包内README仍保留来源1.6.0／1.5.7，内容未重压。
- 5：全部逻辑归档7z t、SHA、公开门禁／分卷／备份／版权边界、版本纯标记、01 ffmpeg／Logo、04排除项、1427配置资源逐字节覆盖、11798私包并集／CRC、安装器SHA／有效窗口／正常退出、FW占位全部通过。
- 实际归档解压后D3D11／Vulkan×SDR／HDR10／HLG六组持续视频／模式往返／暂停恢复／窗口变化，以及正常重载／加载失败／停止／换片四类生命周期均通过。故障注入的缺失文件错误属预期，恢复阶段无新增目标错误；不作所有硬解后端实机认证。
- 6／7／7.1：GitHub／ModelScope未上传、Git未推送，原线上v1.6.5及标签`2c3606e`保持不变，私包严格仅本地。8：旧候选与build暂存已归档，根build不存在，release保留本轮产物和公开／私包校验单。
- 汇总：`docs/modernization/repack-build-results-v1.6.5-reload-cleanup-20261101.json`；私包逻辑解压体积5140982235字节（4.787913GiB），无新增大型依赖。

## 当前1.6.5重载收尾候选准备（2026-11-01 19:27，Asia/Shanghai）

- 用户授权修复解码重载失败／取消后的状态清理，重打1.6.5公开分包及个人私包，暂不上传。已完整阅读AGENTS、HandShake与发布流程，INDEX不存在。
- 3.1：fetch后master领先origin/master 6条、落后0；仅两项个人偏好为原差异。新增脚本／测试会单独提交，禁止push、GitHub／ModelScope上传和修改现有v1.6.5标签。
- 3.2：普通Lua／测试修复；不改核心、运行时、构建脚本、包结构或版权边界，不触发Gate。3.3：STATUS与中文进度已记录；同版本候选验收后追加版本表，保留线上历史。
- 修复区分旧文件正常卸载与新加载失败，清除异常事务并隔离过期回调。真实回归发现关键帧偏好使恢复位置偏移，已增加仅重载期间的精确定位，恢复后还原原偏好。
- 3.4待验证：Lua模拟／真实加载失败／停止／换片、多编码切换和偏好回归；4.1.1复核全部02／03输入集合／CRC／大小／最新时间后复用1.6.4，重建01／04／私包；安装器0.3.14沿用。
- 5待完成：所有归档7z t及SHA、公开边界、纯版本标记、全配置覆盖、私包并集与安装器／FW占位、实际包六组视频与重载异常恢复。旧候选归档、个人偏好逐字节备份，打包后还原。
- 6／7／7.1按用户暂不上传指令跳过远端步骤；8本地验收／记录／暂存归档继续执行，不能称为已重新上线。

## 当前1.6.5解码切换候选快照（2026-11-01 17:18，Asia/Shanghai）

- 用户要求把安全解码切换修复加入同版本1.6.5，重新打包但暂不上传。已完整阅读发布流程；普通脚本／测试改动，不触发3.2 Gate，流程与build脚本未修改。
- 功能提交 `a7234b0`；按默认发行偏好重建01／04／私包，02／03按4.1.1复用。01 `136919731` 字节 SHA `aa6e29c7…9071`，04 `5373054` 字节 SHA `b9be4ec0…a881c`，私包 `3037991886` 字节 SHA `2cb69441…ba99a`。
- 全部归档7z t、公开门禁、分卷、版本标记、ffmpeg／Logo、04排除项、1427配置文件逐字节覆盖、私包11798文件并集／CRC、安装器及FW占位通过。安装器0.3.14同SHA候选启动、主窗口句柄和正常关闭通过。
- 实际包D3D11／Vulkan×SVC／HDR10／HLG六组视频、模式往返、窗口变化、暂停恢复通过；实际包HEVC `no -> d3d11va-copy -> no` 切换位置0.0、无参考帧错误。报告在`repack-build-results-v1.6.5-decoder-fix-20261101.json`等三份文档。
- release已更新为本地候选；旧候选保存在`backup/release-v1.6.5-before-decoder-fix-20261101-1703`。GitHub／ModelScope未上传、Git未推送、远端v1.6.5标签未移动，私包仅本地；用户两项偏好逐字节恢复。

## 当前解码器安全切换修复快照（2026-11-01 16:54，Asia/Shanghai）

- 用户要求修复 HEVC 切换解码器时的参考帧错误，并排查其他编码。已确认根因是活动视频在 GOP 中直接修改 `hwdec`，新解码器收到依赖旧参考帧的码流。
- `decode-performance.lua` 已改为事务式安全重建：保存时间点、暂停状态、视频／音频／主副字幕选择及外挂轨，重载当前播放列表项并从安全位置恢复；快速连按串行排队，不可定位流保留当前解码器并让选择下个文件生效。
- 多组完整配置旧直切三轮对照中，HEVC、H.264、AV1、VP9 至少各复现一次参考帧或硬件解码帧错误，单次尝试为 0～402 条；说明这是时序竞态而非 HEVC 单编码问题。安全路径覆盖同五种样片，位置准确恢复且目标错误为 0。
- 原先失败的完整配置 `no -> d3d11va-copy` 场景复测通过：实际切换为 `d3d11va-copy`，位置 0.0，无参考帧错误。详细矩阵见 `docs/modernization/解码器安全切换-20261101.md` 与 JSON 报告。
- 安全切换不是无缝切换，会有短暂重开和定位；NVDEC／QSV／AMF 等共用事务但本机无对应硬件，未做实际后端认证。该快照时的旧候选已在17:18重建，当前候选见顶部快照。

## 当前切换边界复核快照（2026-11-01 16:27，Asia/Shanghai）

- 用户追问HEVC参考帧错误影响。复核原始日志后纠正之前“只在首帧前、属于测试过早”的过窄说明：choose组0.827s切换、1.609s重新显示画面；restart组1.073s已显示画面、1.794s切换后同样有参考错误。
- 影响为切换时新解码器缺少HEVC参考画面，可能跳过无法重建的帧并造成黑屏／停顿／跳画面；首组约0.8秒后重新显示画面，不能据此保证其它文件恢复时长或必然自动恢复。未观察到该两组崩溃。
- 正常画面推进后的三阶段选择／重启及六组持续视频复测通过，这不等于已经修复切换竞态，也不能证明全部解码切换安全。无配置中途切换基准未复现，问题归因与完整触发范围尚待进一步核验。
- 已修正候选报告JSON及版本记录的边界说明；本轮不改代码、归档或SHA，1.6.5本地候选仍未上传，原线上版本和标签不变。

## 当前本地候选完成快照（2026-11-01 16:23，Asia/Shanghai）

- 用户指定同版本1.6.5重新打包且暂不上传，已完成六项公开资产及同版私包的本地准备／验收；release保留新候选和公开／私包SHA清单，旧本地产物保留在backup/release-v1.6.5-before-repack-20261101-1604。
- 本地候选包含硬解／播放性能持久化、通用保存修复和22项解码菜单整理／copy文案；功能提交bb066e1。过载追赶仅诊断报告，不接入生产；正式线上v1.6.5、远端资产和原标签2c3606e均不改变。
- 流程3.1：fetch基线4a95962同步，功能／诊断及构建记录分别本地提交；按用户暂不上传指令不push，master本地ahead属于预期。3.2：脚本／配置普通改动，无Gate；流程和build-*.ps1未改。3.3：STATUS／中文进度／同版本候选和SHA记录已更新，原线上历史保留，README安装说明无需变更。
- 流程3.4：safe-file、state-storage、偏好9组、22项菜单及AV1生命周期通过；145个Lua语法、UTF-8／LF、diff和完整配置实播通过。4：原脚本重建01／04／私包；02／03按4.1.1全输入及来源／新归档测试与SHA后原样复用1.6.4；安装器0.3.14同SHA候选沿用已通过启动验证。
- 流程5：全部归档7z t及SHA、分卷限制、门禁／版权／备份边界、ffmpeg／Logo、1.6.5纯版本标记、04排除标记、个人窗口状态排除、私包安装器／Faster-Whisper占位和完整并集全部通过。1427个配置资源逐字节覆盖、11798个私包合并文件大小／CRC一致。个人keyframes／remember_size=no原样恢复。
- 实际包六组D3D11／Vulkan×SDR／HDR10／HLG持续视频、模式往返、窗口变化及暂停恢复，新偏好跨重启与私包默认真实启动均通过，无目标错误。结果见docs/modernization/repack-build-results-v1.6.5-20261101.json及repack-playback-v1.6.5-20261101.json。
- 附加探针保留：首次在首帧未呈现时注入硬解切换产生HEVC参考错误；无配置正常播放中切换未复现，修正测试为等待真实视频推进后同样切换／重启全部通过。原日志在tmp同轮目录保留，本轮未改初始化阶段切换，不宣称无缝切换认证。
- 流程6／7／7.1：原标签不移动，Git推送／GitHub上传／ModelScope同步均按本轮指令暂缓，不能称为已重新上线。8：本地构建及验收记录完成，build暂存归档后本地提交收尾；后续需用户明确恢复上传再处理同版本远端覆盖与标签策略。

## 当前本地重打包快照（2026-11-01 16:04，Asia/Shanghai）

- 用户明确要求重新发布1.6.5但暂不上传，本轮目标为同版本本地候选，禁止GitHub／ModelScope上传、Git推送或改动现有v1.6.5标签。原线上正式版保持现状。
- 已完整阅读发布流程／AGENTS／HandShake，fetch后master与origin/master同为4a95962，领先落后0／0。待发布改动为硬解／播放性能偏好可靠保存、通用偏好快速退出／并发修复、解码菜单补齐与copy文案；过载追赶只有诊断报告，不接入生产。
- 3.2：核心、运行库、分包结构／边界、安装方式、构建入口、许可范围均未变，普通脚本／配置变更，不触发Gate；流程与build-*.ps1不修改。
- 3.1：功能提交将在验证后本地整理；用户暂不上传覆盖远端同步步骤，最终本地ahead是预期，原发布标签不移动。3.3：当前记录与中文进度已开始，版本记录保留线上历史、另列本地重打包候选；README安装说明无需变更。
- 3.4待完成：新偏好／22项菜单／可靠保存／AV1生命周期回归、Lua／UTF-8／LF／diff和完整配置实播。4.1.1：02／03全输入集合、大小、CRC、最新时间及源归档测试通过后，从1.6.4原样复制同名1.6.5候选；01／04及同版私包全部重建，安装器0.3.14同SHA沿用。按允许复用规则调用原子包入口，不改构建脚本。
- 5待完成：每个归档7z t、SHA、公开门禁、全功能覆盖、版本标记、ffmpeg／Logo边界、私包并集及实际包视频。旧本地1.6.5全部归档与SHA清单先移入根backup；两项个人偏好和files内运行状态不进包，构建后原样恢复。
- 6～8远端标签／上传／镜像步骤按用户本轮指令暂缓；本地构建／验收／记录与暂存清理继续完成，不称为已重新上线。

## 当前可行性快照（2026-11-01 15:59，Asia/Shanghai）

- 用户追问mpv能否实现过载跳过部分画面追赶，已按当前mpv36bf3d529／FFmpeg5d4755f7d实取源码与同片实测核验；全程无computer-use，未改生产配置或启用自动降级。
- 原生framedrop=decoder+vo可请求解码丢帧，但此libdav1d只在初始化读取skip_frame；单开该选项实测未明显改善，丢帧计数增长不能证明dav1d少解码。
- 启动参考帧nonref模式末尾AV差约-1ms，运行中恢复default后约3.30s，再切nonref后约4ms，证明模式本身有效；直接set会重建解码器并出现AV1 OBU错误与一次音频欠载，不能宣称动态平滑切换完成。
- 自动追赶需要关键帧安全切换／重新定位、迟滞与冷却、跳转／逐帧／切集保护。仅用户开关可持久化，nonref为按文件临时状态。连续码流无明显停顿方案需进一步处理核心或FFmpeg／dav1d生命周期。
- 已追加既有VS对照报告并新增mpv-overload-feasibility-20261101.json，原始测试与同提交源码在tmp/overload-catchup-20261101。仍保留上一轮未提交功能及个人偏好；未发布、正式版v1.6.5不变。

## 当前诊断快照（2026-11-01 15:50，Asia/Shanghai）

- 用户要求比较D:/tmp/VS-Player.exe与mpv在ChouKaguya432048-Part.mkv软解时“VS画面顺但无声、mpv有声但掉帧”，明确禁止computer-use；全程仅命令行、IPC、文件／日志与原生API，无界面自动化。
- 本片8K 47.952fps 10-bit420 AV1、AAC 48kHz六声道，本机i5-12600KF／RX6600。mpv纯解码960帧45.42秒约21fps；完整／无配置、关闭音频、32线程／32延迟对照均未恢复实时。time-pos推进约半速不代表声音半速，AV差持续扩大到8～11秒。
- 实取VS-Renderer-GUI 1.0.16源码deefd4f，并校验缓存内层exe／FFF.Native.dll与用户原自解包EXE逐文件SHA一致；隔离复制INI启动原程序，实际日志CATCHUP references=1 lag_ms=4736，关闭追赶后无事件。
- 原包API20隔离渲染核心对照：默认追赶约19.12秒时钟／15.56秒画面PTS、末尾落后6.43秒；关闭追赶约19.09秒时钟／9.91秒画面PTS、末尾落后12.18秒。两组持续输入电平非零、39/39快照输出零，约19.11秒补静音；恢复期间大量丢弃迟到／重叠音频。
- 同一原包核心／片源／设备仅关闭视频解码，20秒音频输出电平非零且欠载／补静音／重叠丢弃全部为0，定位高负载音频恢复问题。非物理扬声器录音，也不把核心接收呈现计数称为监视器FPS；不能据主观顺滑断言VS整体性能胜过mpv。
- 详见docs/modernization/VS-Player与mpv软解对照-20261101.md及vs-player-comparison-20261101.json；全部本地脚本、原始日志／快照及源码在tmp/vs-player-compare-20261101。未改生产配置、原播放器INI／媒体、未提交／打包／发布；此前持久化／解码菜单未提交修改和两项个人偏好保留，正式版仍v1.6.5。

## 当前实施快照（2026-11-01 15:16，Asia/Shanghai）

- 用户在v1.6.5正式发布后反馈硬件解码重启重置，并要求整理／补齐解码菜单，随后要求“复制回传”统一改成copy。本轮已完成本地修改，未提交／打包／发布；上次正式发布仍为v1.6.5，master与origin/master基线4a95962同步。
- 硬解原先只在decode-performance.lua的user_policy内存中跨文件保留；现经preference-store.lua把明确的菜单／绑定选择立即可靠保存到files/playback-preferences.json，并在启动时恢复。菜单勾选表示用户请求策略；自动CPU滤镜复制、AV1局部软解、实际hwdec-current均不写回。命令行与显式文件配置优先。
- 新playback-preferences.lua通过显式菜单消息保存video-sync、hr-seek-framedrop、d3d11va-zero-copy，会跨文件／启动恢复；quality-interpolation临时同步调整不写回。脚本目标名必须为playback_preferences（mpv将文件名连字符规范为下划线）。原Ctrl+h已绑定HDR色彩空间标记，未占用或改动；现有可调用硬解切换绑定也支持保存。
- 重写persist_properties保存路径：首次变更立即进入pending、五秒去抖及shutdown刷新；只合并变更字段，支持多行JSON／BOM／未知字段，双实例退出不覆盖另一实例。损坏数据拒绝覆盖，失败保留待保存内容。原持久化白名单不扩大到片源临时状态。safe-file增加状态目录创建及父目录不存在的缺省读取。
- 解码菜单按自动、D3D11、NVDEC、Vulkan、其他后端、软件顺序组织，同一后端直出／copy相邻。主层10项，其他后端13项，共22个去重策略入口；补齐D3D12、QSV、AMF、DXVA2、CUDA/CUVID、VAAPI-copy及扩展自动策略。按当前核心--hwdec=help全部注册项对照，排除官方文档限定Linux的VAAPI直出；Windows复制入口保留，别名不重复。所有菜单显示已统一为copy，着色器／视频滤镜原文与顺序不变。
- test-playback-preferences九组通过：快速退出、四类解码请求恢复、自动／局部回退隔离、可调用绑定、性能偏好、CLI、双实例合并、BOM多行与坏文件保护。22项逐项保存／重启／唯一勾选通过，完整配置实际菜单及quality临时同步通过；copy仅改标签后复用先前22项存取结果并重新核验双菜单和实机截图。safe-file／state-storage及12-bit444AV1生命周期回归通过，145个脚本／模块／主题Lua语法、UTF-8／LF和diff检查通过。
- 可用性边界：22项存取恢复在无片源状态逐项核验；真实视频验证软件、自动、D3D11-copy及AV1回退。当前测试环境NVDEC请求因缺nvcuda.dll回退，预期错误单独记录，不把恢复选择称为全部GPU后端解码认证。源码清单／官方来源／结果见docs/modernization/playback-preferences-20261101.json。
- 根uosc.conf的keyframes与window_size_position.conf的remember_size=no两项原个人偏好逐字节保留。新版设置需完全退出mpv再打开并重新选择一次解码方式，之后持久化；是否发布由后续用户指令决定，当前不改版本记录。

## 当前发布完成快照（2026-11-01 14:11，Asia/Shanghai）

- 用户Z+1版本v1.6.5已正式发布为GitHub Latest：[发布页](https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.6.5)。六项公开资产远端大小／SHA与本地一致，非草稿／非预发布，无重复资产或私包。ModelScope v1.6.5/六项同步完成，匿名HTTP200和大小一致。
- 本次包含菜单按用途／频率重组、直接关键帧／连播开关及可见勾号、可靠保存与历史书签并发保护、缩略图生命周期、媒体信息缓存和UTF-8编辑修复；全部联网字幕移除，旧版残留Assrt不再加载。着色器797／视频滤镜23条菜单原文与排序、所有有效快捷键保持。
- 01／04与同版私包重建；02／03按4.1.1复用1.6.4并完整验证输入／归档／SHA，安装器0.3.14沿用。全部构建验收先于上传；实际包六组视频与私包正常启动、1425配置／资源覆盖、11796文件并集及全部归档门禁通过。
- 流程3～8清单已完成，发布流程及构建脚本未改、没有Gate内容或GitHub Actions构建。标签v1.6.5=2c3606ec03c863e409972e9c3648b2f0ee321f37，收尾提交后推送并核对master／origin/master。
- 私包release/mpv-full-private-v1.6.5.7z严格仅本地；build已移入backup/release-v1.6.5-build-staging，release保留公开／私包及SHA清单。根目录用户keyframes与remember_size=no偏好保留，不纳入提交／发行；工作树预期仅两项个人偏好差异，无待发布功能。
- 构建报告docs/modernization/release-build-results-v1.6.5.json，实际包播放release-playback-v1.6.5.json，发布结果release-results-v1.6.5.json；后续任务从本快照及末尾日志继续。

## 当前发布快照（2026-11-01 13:53，Asia/Shanghai）

- v1.6.5全部构建和验收通过，尚未上传；用户Z+1授权及后续菜单整理均已落实，功能／许可提交7a8106c、5613393。
- 01／04及同版私包重建，02／03按4.1.1原样复用1.6.4并完成输入／来源与新归档测试及SHA；安装器0.3.14同SHA候选沿用。实际包六组播放和私包普通启动通过。
- 菜单已按频率／场景整理、关键帧与连播直接切换及可见勾号；着色器／视频滤镜原文和排序、全部有效快捷键不变。联网字幕完整撤下且旧版残留不会加载。可靠保存／历史书签／缩略图回收／信息缓存均保留。
- 所有归档完整性、公开门禁、纯版本标记、完整文件覆盖、私包并集及安装器／占位核验完成；用户本地keyframes与remember_size=no逐字节恢复。流程未改，无大改动Gate。
- 下一步：构建记录提交、标签与推送，六项公开资产上传后核对GitHub SHA转正式Latest，再同步ModelScope并完成记录／暂存归档。私包仅本地。

## 当前菜单与发布快照（2026-11-01 13:43，Asia/Shanghai）

- 用户在v1.6.5发布准备阶段要求整理除着色器／视频滤镜外全部菜单；已纳入同轮发行，尚未上传。已完整阅读发布流程，仍为普通菜单／脚本功能变更，核心／运行时／分包／安装／构建入口未变，不触发3.2 Gate。
- 导航按常用顺序排列暂停、切集、播放列表、自动连播；关键帧跳转为二级直接切换；跳转／章节／书签集中各自操作，播放速度与循环分开。播放性能移入视频，与解码／同步／预设相邻；其它改为界面，收纳时间轴、标识、封面和列表面板。打开／文件／画面／音频／字幕／工具同步按用途重组与简化标签。
- 着色器797条与视频滤镜23条菜单行原文及顺序完全一致；所有实际生效快捷键命令一致。原生和uosc结构实测通过，800×500及1280×720菜单截图已人工检查。移除非用户用途的括号防御文字，维护说明改为配置注释。
- uosc原先不呈现#@state勾选，现复用dyn_menu求值结果，开启状态显示独立勾号，避免和悬停行高亮混淆；受保护的两套菜单不参与此轮呈现更改。自动连播／关键帧直接开关、原生／uosc状态及跨启动保存实测通过。用户本地keyframes／remember_size=no保留。
- 菜单、跳转真实控制／重启、连播、uosc刷新、画质菜单回归及135 Lua通过；状态保存补充区分读取大小API失败与超限诊断，回归核验中。02／03全输入核验／来源及新归档测试和SHA已通过并按4.1.1原样复用v1.6.4；01／04及私包待构建，安装器沿用0.3.14。未提交或上传。

## 当前发布快照（2026-11-01 13:21，Asia/Shanghai）

- 用户授权“发布Z+1release”；GitHub正式Latest为v1.6.4，因此明确目标v1.6.5。已完整阅读《发布流程.md》，沿用HandShake记录；fetch后master与origin/master均无领先／落后。
- 本次仅普通脚本、配置和菜单改动；01～04边界、核心／运行时、安装方式、构建脚本和入口不变，不触发3.2 Gate。Yaozhi许可为现有脚本适配的MIT署名，保留原BSD／MPL头并随01现有licenses目录分发，不引入专有文件或改变许可边界。
- 发布内容：自动连播单项切换默认关闭、可靠保存／历史书签并发保护、缩略图生命周期、媒体信息缓存、UTF-8编辑修复、移除全部联网字幕。补充加载器退役名单，防止旧版覆盖升级留下sub-assrt.lua后重新加载；README撤下旧联网字幕描述。
- 关键帧跳转仍在“导航→跳转→跳转方式”，当前exact；本次增加实播回归，不删除或改变原跳转功能。
- 计划重建01／04与同版私包；02／03仅在全输入核验、来源7z t和SHA通过后按4.1.1复用；安装器0.3.14未改源码，沿用候选。所有产物验收前不上传。用户remember_size=no本地差异排除提交／发行，构建后逐字节恢复。
- 3.3记录已开始；3.4功能／语法／编码检查、构建后门禁、实际包实播、私包并集、GitHub及ModelScope上传核验待逐项执行。工作区尚未提交，非发布完成状态。

## 当前实施快照（2026-10-31 21:19，Asia/Shanghai）

- 用户明确取消整个“联网搜索／下载字幕”，并非只退回Assrt单源。当前已移除sub-assrt.lua、sub_assrt.conf、五个字幕联网模块及专用联网测试；Ctrl+f联网绑定和字幕菜单入口已删除。uosc原生OpenSubtitles函数、绑定、主副字幕下载动作、下载目录／API配置也移除，维护者上游审计表不再包含sub-assrt。
- 八个退役文件按源路径原样移入根backup/removed-online-subtitles-20261031-211548，SHA清单复核一致；用户原Assrt配置随之本地保留，不进入仓库或公开包。活动配置没有遗留在线字幕搜索／下载命令。
- 保留可靠保存、历史／书签多实例保护、缩略图回收、媒体信息缓存和中文emoji编辑修复。自动连播继续为单个切换项且默认关闭，用户remember_size=no偏好未动。
- 移除后完整配置实播验证：不加载在线脚本、无联网字幕输入绑定；本地SRT加载、主副字幕菜单／本地加载按钮、本地字幕浏览器正常，均无在线下载动作；uosc-refresh回归通过。当前Lua数量135，语法和diff检查通过。
- 上一轮Yaozhi实际发行源码核验保留作历史证据；联网字幕的实现、HTTP夹具和实网结果均已标注为撤销功能历史，不再作为当前功能说明。报告及JSON同步追加本轮移除结果。
- 未提交／推送／发布，工作区有本轮和此前未提交改动；切换设备前建议单独提交实现与记录并排除用户窗口偏好。未更换核心、调整版本或打包。

## 当前任务快照（2026-10-31 20:05，Asia/Shanghai）

- 最新只读调研：已核查 Yaozhi 公开版 1.0.8-3（10.28）、1.0.8 内测更新及公开补丁。建议优先参考配置／历史可靠保存、后台任务退出和状态刷新减负，其次字幕聚合；HDR 图形字幕色彩接口有价值但需自维护核心。MEL／FEL 信息按用户10.17决定继续搁置，不因对照重新启动。详见末尾20:05记录。
- 用户反馈找不到 uosc 自动连播管理入口且持续跳到下一集。本地已补“更多 → 导航 → 自动连播”直接切换项，按用户后续要求取消三级开／关子菜单，勾选表示开启；默认 `auto_next=no`，播完当前集暂停并停留末尾，选择自动写回 uosc.conf。
- 根因：autoload.lua 自动填充同目录播放列表，mpv 默认继续播放；原 uosc `autoload=no` 仅关闭自身目录续播，没有提供核心播放列表连播开关。
- uosc 统一设置 keep-open／keep-open-pause，并让随机播放和目录续播服从关闭选项；手动切集与单集循环保留。
- `tools/test-auto-next.py` 使用中文文件名两集音频、真实 mpv IPC、实际动态菜单与独立配置验证 EOF、开关／勾选状态、双向重启记忆、手动下一集、单集循环、随机／目录续播；整套活动配置独立副本也通过，日志无错误。Lua loadfile 与 git diff --check 通过。
- 启动读取根 AGENTS.md／本 STATUS；INDEX.md 不存在。`git pull --ff-only` 已为最新，master 与 origin/master 同步；原有 window_size_position.conf 用户偏好未动。
- 本轮修改尚未提交／推送；未改版本、未打包／发布。切换设备前建议单独提交本轮功能、测试及记录，排除用户窗口偏好。此前 v1.6.4／安装器 0.3.14 发布状态维持。

## 当前任务快照（2026-10-25 15:09，Asia/Shanghai）

- 用户要求“推送 0.3.14，撤 13 更新包”已完成：当前正式 Latest v1.6.4 的 GitHub／ModelScope 安装器均为 0.3.14，当前路径的 0.3.13 均撤回且 HTTP 404；历史 Release 保留。
- 安装器 0.3.14 包含下载目录交接、进入向导自动刷新、重扫按钮修复、旧结果隔离／补扫、安装目录权限预检和准确权限说明；源码／README 已推送，源码标签 v0.3.14=836c2594920c3382d11d2e889159e2b8690b3871。
- 六项公开附件的大小／GitHub SHA 与本地一致，镜像匿名 HTTP 200／大小一致；真实 UpdateService 参数 0.3.13 能检测 0.3.14，当前 0.3.14 无更新，内置 aria2 镜像下载 SHA 一致。
- 本地私包 mpv-full-private-v1.6.4.7z 已重建包含新安装器，通过 7z t／11796 文件完整并集／安装器 SHA／版本及发行默认／FW 占位检查，严格仅本地；01～04 原件不变，播放器 v1.6.4 标签未移动。
- 自包含候选有效窗口与正常退出、外部 DOTNET_ROOT 隔离、真实 WPF／aria2／拒绝写入 ACL 回归、六组完整配置实播通过；不声称已在独立无 .NET 机器测试。
- 旧私包／旧安装器／校验单和新构建暂存已分别归档 backup/installer-v0.3.14-before-release、backup/installer-v0.3.14-build-staging；build 不再存在。新候选、私包和校验单保留 release/。
- 收尾记录提交推送后核对 master 与 origin/master 同步；工作区唯一允许差异为用户原有 portable_config/script-opts/window_size_position.conf（remember_size=no），未纳入提交／公开包／私包。

## 本轮续接快照（v1.6.4 已正式发布，Asia/Shanghai）

- 用户指定发布1.6.4；本轮为普通配置／脚本／菜单改动，不触发发布流程3.2 Gate，流程原件未修改。功能提交b6f6c82。
- 前次上传阶段主机意外关机；恢复后复核草稿已有01／02.002／04／安装器且SHA一致，补传02.001／03，六项远端SHA全部匹配后转正式Latest。
- 01／04及同版本私包已重建；02／03输入与v1.6.3完全一致，按4.1.1原样复用；安装器沿用0.3.13。
- 源完整配置及实际合并包D3D11／Vulkan×SDR／HDR10／HLG、色彩模式往返、窗口变化与暂停恢复通过；包内容门禁、版本标记、Logo／ffmpeg边界和264项配置覆盖通过。
- 用户本地uosc.conf（keyframes）与window_size_position.conf（remember_size=no）未提交、未写入公开包，本轮未改动。
- [GitHub v1.6.4](https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.6.4)正式Latest；ModelScope v1.6.4/六项匿名HTTP200及大小一致；私包仅本地。
- 报告docs/modernization/release-build-results-v1.6.4.json与release-results-v1.6.4.json；build已归档backup/release-v1.6.4-build-staging。

## 当前状态快照

| 项目 | 状态 |
|------|------|
| **项目** | MPV 便携播放器个人配置（fork from gaoxing64/MPV-lazy-full v2.0.0） |
| **用户核心优先级** | 软件层面完整验证 SDR／HDR 路线准确性，不以校色仪／真实HDR屏幕为条件；性能不重编译、不再增加线程，默认 D3D11、跨片源／后端通用；不推广 OP 单片参数，用户不关注超分／补帧 |
| **分支** | master／origin/master在收尾提交后同步；v1.6.4标签保留构建提交be98e40 |
| **最新发布提交** | be98e40（tag v1.6.4）；GitHub及ModelScope六公开资产已核验，个人私包只本地 |
| **工作区** | v1.6.4分包及私包全部构建验收后发布；结果记录随master保存 |
| **MPV 核心版本** | v0.41.0-1107-g36bf3d529（shinchiro 20261008；FFmpeg N-127242-g5d4755f7d；libplacebo 0d043c7，含99e80abd浮点截断修复）；已纳入v1.6.0候选 |
| **项目版本** | v1.6.4正式发布，Latest；安装器独立0.3.14（2026-10-25替换附装） |
| **上次操作** | 2026-10-18 22:17完成v1.6.4正式发布、国内镜像、私包核验和暂存归档 |
| **当前排查** | 默认标准恢复原有效auto目标及HDR对比度恢复0.30；原gamma2.2为注释。HQ保持FP32运算／FP16主纹理、经典sRGB／ACMscRGB／可信ICC／HDR分工及加密表，原精度结论保留。OP原速整片零丢帧未达成，8K48搁置 |
| **自定义脚本** | quality.lua、quality_status.lua、color-target.lua、color-range-fix.lua、display-color.lua＋display-color-native.lua、hdr-mode.lua、stats.lua＋system_metrics.lua、startup-format-logos.lua（保留用户定制） |

## 环境

- **操作系统**: Windows 11 Pro for Workstations 10.0.26220
- **架构**: x86_64
- **Python**: 3.14.6（便携，根目录）
- **MPV 构建源**: shinchiro/mpv-winbuild-cmake

## 工作目录结构

```
c:\Program portable\mpv2\
├── mpv.exe, mpv.com          # MPV 核心 (gitignore)
├── yt-dlp.exe                # 在线视频解析器 (gitignore，Base 包会复制)
├── portable_config/          # 配置文件 (git 跟踪)
│   └── scripts/stats.lua     # yosh-wang 汉化版统计信息脚本（自动翻译+CPU/GPU 监控）
├── vs-plugins/, vs-scripts/  # VapourSynth (gitignore)
├── Faster-Whisper-XXL/       # AI 字幕 (gitignore)
├── lua/, socket/, mime/      # Lua 运行时
├── installer/                # 安装/更新脚本
└── settings.xml              # 更新器配置 (未跟踪)
```

## TODO

- [x] 本机 HQ／SDR ACM 冷启动双窗口及后台播放：预查输出与窗口重建抬升、通知空档确认，双后端与启动页回归通过（2026-10-13）
- [x] 根目录Python Scripts EXE误加载已在v1.6.2修复，只发现活动配置脚本；与ACM起播问题分别处理。

- [x] 菜单噪点偏好标准：校正HQ线性材质并修复过渡参考；双后端实际菜单与视频隔离验证通过（2026-10-12）

- [x] 标准／HQ色彩主模式：首次默认继承auto；主模式记忆、菜单状态、静态基线与HQ原数值等值、事务回滚通过（2026-10-12）

- [x] 实际GPU源／主图像写回／交换链／编译Shader逐阶段验证及反例定位，修正709 scRGB冗余映射（2026-10-11；总验收失败）
- [x] 全范围10/12bit中点默认单线程配置修复，实际GPU／全码阶／HDR／ICC／硬解／既有滤镜交接／播放代价验证（2026-10-11；核心本体未改）
- [x] 3FP当前固定公开提交／预编译字节码精度对照，以及默认perceptual表／静态自适应HDR／两者组合独立数值参考（2026-10-12）
- [x] 广覆盖1646颜色×四类×三档×双后端、8组生产参数复测；PQ动态峰值31帧×双后端；48轮冷热缓存／软硬解／独立实片；加密表默认落地（2026-10-12）
- [ ] 可继续扩展：更多黑点和输出目标、HLG／DV动态元数据时序；实际CPU上传／解码独占耗时需单独探针。不得把项目门槛通过写成全部算法／全部显示目标的认证

- [x] 固定线程的双后端队列／呈现反例、跨 AV1／HEVC／VVC／HLG 的通用后台预算与独立小队列验证（2026-10-11）
- [ ] 通用持续吞吐提升及 OP 整片原速同步零丢帧仍未达成；后续区分解码、CPU 上传、GPU 渲染／呈现耗时，先验证独立片源及硬解，禁止按单片最优参数／历史非同轮基线宣传全局提速

- [x] 不重编译的 Vulkan＋异步队列优化、SDR ACM 原始 FP16 参考、手动软解徽标修正及整片对照（2026-10-11）

- [x] VSPlayer 1.0.10 Native API18及固定源码核查、本机与mpv完整字幕对照；可选异步软解profile和像素／色彩验收（2026-10-11）
- [x] 群友样片评估及无降质 AV1 软解并行优化，默认开启；像素一致性／色彩及播放状态回归完成（2026-10-11）
- [x] 下一版本发布准备、可回退清理及起播前台显示修复（2026-10-08）
- [x] v1.6.0正式Release、ModelScope六附件及实际包验收完成；私包仅本地（2026-10-08）
- [ ] 搁置：本机8K48 AV1软解性能优化；仅用户明确恢复后继续

- [x] 删除低功耗档／默认 HQ／菜单排序／直属清空；SDR ACM 与 ICC 分工、FP16 最终截断核心修复、线性缩小及原始读回验证（2026-10-08）

- [x] 色彩原生状态／NaN去重、CCD同帧率完成事件、真实精度详情与K7补丁覆盖恢复回归（2026-10-08）
- [x] PQ／HLG独立GPU数值参考、18组交接三轮20秒／54次启停、资源观察、带音频组合与HDR状态回归（2026-10-08）
- [ ] 可选优化候选：RIFE首次初始化的短停顿／音频欠载，高分辨率CCD并行效率和内存；需独立测量，不自动降质或增加播放前核验

- [x] 修复负／缺失帧时长导致的短片EOF撤链；保留有效VFR与EOF占位，CCD＋RIFE循环／长片时钟／跳转通过

- [x] 色彩精度核查及3FPlayer固定提交源码对照（2026-10-07）；区分普通FP16渲染、滤镜精度、最终输出及面板
- [x] 修正RIFE／DRBA／超分／CCD等固定709矩阵与范围，兼容现代／旧桥接属性；601／709／2020 NCL软件回归通过
- [x] 通用包装层保留可桥接整数YUV高位深与色度；模型IO精度及SVP兼容格式保持原样；本机DML16bit实播通过
- [x] 补完整配置SDR／广SDR像素参考与HDR静态组合回归、模拟FP16输出；真实屏幕测量不作为本轮完成条件

- [x] 播放体验后续修复：裁剪硬解误报与实际旁路、SVP 目标满足时原帧保留、低帧率三轮回归、简洁滚动状态及播放性能迁至其它（2026-10-07）

- [x] 恢复所有滤镜一键请求，移除解锁、普通流程组件扫描与模拟试跑，分离 RIFE 后端
- [x] 修复色彩事务／恢复失败重试／外部覆盖／免重建／显示身份偏好与用户设置所有权
- [x] 增加 RIFE 4.26／Heavy，更新 K7sfunc 1.8.1、VSORT v15.16 与 zsmooth 0.20.0，归档重复旧 SVP
- [x] 完成三轮硬解／缩放／峰值分析／长 GOP／起播对比，推广 auto-safe，保留手动性能档与实验零复制
- [x] 本轮结果报告、摘要 JSON、回退快照与 HandShake 记录更新（2026-10-06）
- [ ] 可选后续实机补充：真实HDR色准、NVIDIA／Intel、DV与更多素材（不作为本轮软件验收条件，未以模拟结果替代）

- [x] `settings.xml` 已加入 `.gitignore`
- [x] 根据个人需求定制 mpv.conf
- [x] 安装官方 yt-dlp 2026.07.04，并纳入公开 Base 包
- [x] 升级 Python 3.14.3 → 3.14.6，并验证 SSL、SQLite、pip 与现有 VapourSynth R73
- [x] 为 VapourSynth R78 设计无需全局环境变量、兼容直接双击 `mpv.exe` 的便携加载方案（已放弃：R73 为明确支持 Win7 的最后版本，暂不升级，R78 试验文件已清理）
- [x] 更新 7-Zip 25.01 → 26.02、TorrServer MatriX.141 → 142.2、umpv-go 1.4.0 → 1.5.1
- [x] 安全合并更新器报告的 15 个脚本、文档和着色器差异，保留本地个性化文件
- [x] 修复 manager 的 PlayKit 分支、quality-menu 白名单、同名脚本覆盖和 Git blob 误报
- [x] 手工完成小型依赖维护：uosc 5.13 关键修复、blacklist/config 一致性和弹幕 API 兜底
- [x] 基于现有 uosc 5.13 分阶段移植参考界面（媒体参数胶囊与配色已完成；紧凑底栏已完成；起播格式 Logo 已移植参考版完整方案）
- [x] 为 uosc 建立 SU7 车漆灵感十色主题注册表，并接入配置文件和 VantaInstaller 设置页
- [x] 从官方 HarmonyOS Sans 字体包内置 SC Regular/Bold，设为 mpv/uosc/字幕默认字体并保留 Microsoft YaHei 回退（未发布，待发布 Gate 审核）
- [x] 用官方 `audio-spdif`/WASAPI 实现默认关闭、失败回退的 Dolby/DTS 源码直通菜单
- [x] 采用 mpv 上游式 Applications/Capabilities 结构重构 VantaInstaller 文件关联：当前用户、音视频、双入口独立、无需 UAC
- [x] 为不使用 VantaInstaller 的 01/全量包用户补齐四个当前用户手动注册/取消入口，并保留旧 HKLM BAT 兜底
- [x] 将本机 mpv 核心从已停更的 dyphire 构建切换到 shinchiro 20260811，并验证 D3D11、Vulkan、D3D11VA、FEL 选项和完整配置
- [x] 安装 Faster-Whisper-XXL 公开版 r245.4，从 Extras 拆分为独立 04 增量包
- [x] 恢复“着色器 / 视频滤镜”一级分类，在完整技术分类前补充少量互斥推荐入口
- [x] 为 Anime4K v4 增加 HQ/Fast 两档 A、B、C、A+A、B+B、C+A 共 12 套官方标准预设
- [x] 去掉 VapourSynth 菜单中间层，让补帧、超分、降噪按用途直达
- [x] 将完整着色器库按用途重组，同时保留按原算法家族查找的专家库
- [x] 允许补帧、超分、降噪同时启用，并提供竖排状态 OSD 与直属清空入口
- [x] 将 LSFG 2×/3×/4×测试入口接入补帧菜单，并支持按当前进度重启切换
- [x] 将四个 LSFG 预设收进独立子菜单，使其与其他补帧滤镜处于同一层级
- [x] 将左上角静态置顶标记改为可点击且带状态高亮的 uosc 顶栏按钮
- [x] 为 LSFG 增加 Layer 实时帧率遥测与可切换 OSD 覆盖层
- [x] 为视频滤镜补齐直属状态查看和完整清空入口
- [x] 让 LSFG 遥测跟随 Tab 常驻 stats OSD，并移至屏幕右上角
- [x] 将五类安装包按 01 Base → 02 Config → 03 Extras → 04 FW → 05 LSFG 编号并写明覆盖顺序
- [x] 将第 04 包改为零 Steam 文件的公开扩展包，仅要求用户自备 `Lossless.dll`
- [x] 统一生成 v1.2.0 四类公开包和个人私用全量包，并完成内容、交叉和完整性审计

## v1.5.2 发布前置检查清单（2026-08-13）

### 3.1 工作区与 Git 状态
- [x] `git status --short --branch`：`master` 与 `origin/master` 同步（0 领先/0 落后）；`git fetch origin` 后无远端新改动。
- [x] 未提交改动（按逻辑整理中）：VantaInstaller v0.3.2 系列源码（Aria2 Next 下载核心、安装前 SHA-256 校验、测速样本、下载目录刷新、版本号动态化、默认注册多实例、关联显示名）、`installer/associations` 三个关联脚本显示名、`portable_config`（一键更新撤下 + 维护者审计工具降级 + stats 解码方式）、`docs/cf-github-proxy-worker.js` 与 `tools/`（下载站 KV 自动快照）、AGENTS/CLAUDE/.gitignore、STATUS/工作进度/版本迭代/README。
- [x] 未跟踪临时文件：`docs/worker代码备份.js`、`portable_config/backup/`、`portable_config/script-opts/backup/` → 已加入 .gitignore（不提交）；`VantaInstaller/src/Vanta.Core/Assets/`（aria2-next.exe + COPYING）与 `THIRD-PARTY-NOTICES.md` 为需提交的授权文件。

### 3.2 发布内容影响评估（大改动 Gate）
- 本次发布内容 = mpv 版本 Z+1 至 v1.5.2；VantaInstaller 附属工具 v0.3.2（功能/界面/版本迭代，流程明确不触发 Gate）；关联脚本显示名文本；下载站 Worker（独立 Cloudflare 部署，不进 01~05 包）。
- 公开包数量/编号/命名/覆盖顺序：**不变**（01~05）。构建脚本 `build-*.ps1`：**无改动**。mpv 核心/运行时：**无升级**。大型资源增删：**无**。安装/启动方式结构：**无变化**（仅 FriendlyAppName 显示名文本）。VantaInstaller 构建方式/产物形态：不变（单文件自包含 publish）。分卷规则：不变。
- 第三方版权边界：Aria2 Next 2.5.5（GPL-2.0-or-later）随 VantaInstaller 内置，已新增 THIRD-PARTY-NOTICES.md 与 COPYING.txt 资源；不进 01~05 公开包，不属公开包 Gate。
- 结论：**不触发大改动 Gate**，走标准流程。

### 3.3 文档与记录检查
- [x] STATUS.md 本清单已更新；[x] version/工作进度.md 已追加发布准备条目；[x] version/版本迭代记录.md 已建立 v1.5.2 当前版本并归档 v1.5.1；[x] README.MD 已更新 VantaInstaller v0.3.2 与关联显示名。

### 3.4 功能验证
- [x] 完整配置播放测试视频：无 [e]/[f] 错误行；uosc、dyn_menu、startup_format_logos、gpu-next 等正常加载（startup_format_logos 的 "Subprocess failed: killed" 为 2 帧测试截断，非真实错误）。
- [x] Lua 语法检查：portable_config/scripts + script-modules 共 138 个脚本 loadfile 全部通过（FAIL 0）。
- [x] `git diff --check`：通过（仅 CRLF warning，无尾随空格错误）。
- [x] 脚本配置与 script-opts 一致，UTF-8 无 BOM、LF 换行。

---

## v1.5.0 发布前置检查清单（2026-08-11）

### 3.1 工作区与 Git 状态
- [x] `git status --short --branch`：`master` 领先 `origin/master` 6 个提交（0721fb6 / 5335a39 / d40c3dd / 36e7738 / c0e3742 / 5e8486e）；`git fetch origin` 后无远端新改动。
- [x] 未提交改动：`portable_config/script-opts/uosc.conf`（注释更新 + proximity_scale_min=0.8 行尾随空格）、`发布流程.md`（第 3 条警告语强化）；`portable_config/backup/`、`portable_config/script-opts/backup/` 未跟踪（打包脚本会排除，不提交）。
- [x] 待提交整理：uosc.conf 尾随空格清理后提交（当前 0 行尾随空格）；发布流程.md 强化条款已纳入提交（f141442）。

### 3.2 发布内容影响评估（大改动 Gate）
- 命中 Gate 项：mpv 核心切换（dyphire → shinchiro 20260811）、构建脚本重构（build-01~05 + build-all-packages.ps1）、安装/关联方式变化、内置 HarmonyOS Sans SC 字体（01 携带）、VantaInstaller 0.3.0。以上均为用户此前明确要求并已批准/测试的既定内容。
- **新发现（需用户决策）**：`build-01-base.ps1` 运行时 DLL 清单仍为 dyphire 时代，包含 `vulkan-1.dll`（根目录不存在，被静默跳过）、不含 shinchiro 必需 `d3dcompiler_43.dll`（根目录已有 4.48MB）→ 01 包将缺 D3D11 编译依赖，需在脚本清单补入该文件（构建脚本修改，命中 Gate，待用户确认）。
- VantaInstaller 0.2.0 → 0.3.0：附属工具版本迭代，不触发 Gate；csproj 已是 0.3.0，publish 已有 v0.3.0.exe，源码无改动可沿用。

### 3.3 文档与记录检查
- [x] STATUS.md 本清单已更新；[x] version/工作进度.md 已追加；[x] version/版本迭代记录.md 已更新 v1.4.3 → v1.5.0；[x] README.MD 已更新 VantaInstaller v0.3.0。

### 3.4 功能验证
- [x] 完整配置 idle 启动 6 秒：无 [e]/[f]/error，uosc、uosc_danmaku、startup-format-logos、webui、stats、lsfg_control 等全部正常加载。
- [x] Lua 语法检查：portable_config/scripts + script-modules 共 138 个脚本 loadfile 全部通过（FAIL 0）。
- [x] `git diff --check`：通过（仅 发布流程.md CRLF warning，无尾随空格错误）。
- [x] 脚本配置与 script-opts 一致，UTF-8 无 BOM、LF 换行（uosc.conf 行尾空格待清理）。

---

## 会话日志
### 2026-08-13 私用全量包内置 VantaInstaller + 发布流程统一候选目录

- `build-full-private.ps1`：从 `release/` 按版本号取最新 VantaInstaller 打包到私包根级（无候选告警跳过），私包 README 同步。
- 《发布流程.md》（用户授权）：VantaInstaller 候选先移入 `release/` 再统一上传；4.1/4.2/5/7 更新。
- 私包重建 `mpv-full-private-v1.5.2.7z`：根级含 v0.3.2 exe（SHA-256 与 `release/` 候选一致 `52A186D9...`），新 SHA-256 `D444AE10...1766`；7z t 通过；仅本地保留。
- 最新 v0.3.2 候选已放入 `release/`（与远端一致）。

### 2026-08-13 VantaInstaller 启动自动检查自身更新 + 下载徽标

- `UpdateService.CheckInstallerUpdateAsync`（找 VantaInstaller-win-x64-v*.exe 资产、解析版本、比较）；MainViewModel 启动异步检查 + `OpenInstallerUpdateCommand`；MainWindow 左下角版本号右侧徽标按钮。
- 验证：版本解析/比较 5 用例全过；Debug/Release 启动探针存活；提交 `c3ac48e` 推送；重建 v0.3.2 并 `--clobber` 上传（SHA-256 `52A186D9...7D7C8A`，与远端一致）。当前最新即 v0.3.2，徽标不自我提示。

### 2026-08-13 v1.5.2 资产重传（evafast 可调 + README 加固随发布生效）

- 提交 `57b1be1`（feat）+ `3a82d18`（docs）推送；01/05 重建 + VantaInstaller v0.3.2 重建。
- `gh release upload v1.5.2 --clobber` 覆盖上传 01、05、exe；远端 7 资产大小与本地一致、无重复、无私包；02/03/04 未变。
- 新校验和：01 `7B7F0AE9`、05 `0E3743B0`、exe `6AB6645C`，已写入版本迭代记录"补充重传"节。

### 2026-08-13 v1.5.2 之后：01/05 README 加固 + evafast 方向键快进选项（未发布）

- **README 核实纠正**：此前"01/05 包从不携带根级 README"为解析误判（`7z -ba` 正则漏匹配 5 字段行）；`7z l -slt` 确认 v1.5.1/v1.5.2 包一直含根级 README.MD。构建脚本加固（显式复制 + 打包前校验 + 归档内验证），本地重建 01/05（含最新安装说明）。
- **evafast 可调**：`evafast.lua` 新增 `subs_limit`；VantaInstaller 新增 EvafastConfigService，「mpv 调节」卡片内新增「方向键快进」分组（无字幕/有字幕倍速滑条 + 字幕限速开关），保存并入「保存 mpv 设置」按钮。
- **验证**：VantaInstaller Debug 构建 0 警告 0 错误；evafast.lua LuaJIT 通过；01/05 根级 README 确认存在且最新。
- **状态**：未构建全套、未上传；本地重建 01/05 新校验和已记录（6A4D.../1A34...），待用户决定重新发布或并入下一版本。

### 2026-08-13 v1.5.2 发布完成（流程 6~8）

- **构建**：`build-all-packages.ps1 -Version 1.5.2 -IncludePrivate` 一次通过（约 25.7 分钟）；VantaInstaller v0.3.2 Release 重建（最新源码，SHA-256 `7307B41147B4FFE30B47E2E107391F5169BAD8CD7723EF6BDA4915094B734808`，启动探针 4 秒存活）。
- **验证**：7z t 全过；SHA-256 全部写入版本迭代记录；门禁通过（01 含 script-assets/fonts/ffmpeg/.vanta-version=1.5.2；05 全排除；04 仅 Lossless.dll+GPL；顶层无 release/build/tmp/.git/__pycache__）；01 包内 `.vanta-version` 逐字节 `1.5.2`，根目录同步。
- **提交与推送**：功能/文档 4 提交 + 构建记录 `1987f90` + 安装说明 `52a82fd`；标签 `v1.5.2` 推送；master 与 origin 同步、工作树干净。
- **Release**：https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.5.2 （正式）；7 个公开资产大小与本地 SHA-256 一致、无重复资产、无私包；误传 release-notes 资产已删。
- **安装说明与时俱进**：README/Release 说明以 VantaInstaller 为推荐安装方式，手动解压降为备选；01/05 包内从不携带根级 README（历史行为），未触发重建。

### 2026-08-12 v1.5.1 发布完成（流程 6~8）

- **构建**：`build-all-packages.ps1 -Version 1.5.1 -IncludePrivate` 一次通过，耗时约 21.6 分钟；01 包首次携带 `ffmpeg/ffmpeg.exe`（98.3MB，7z 后 129.9MB）。
- **验证**：7z t 全过；SHA-256 全部写入版本迭代记录；门禁扫描通过（01 含 script-assets/fonts/ffmpeg/.vanta-version=1.5.1；05 全部排除；04 仅 Lossless.dll + GPL 源码）；根目录 `.vanta-version` 已同步 1.5.1；VantaInstaller v0.3.0 沿用（SHA-256 与 v1.5.0 一致）。
- **提交**：`b2511ca`（发布前置记录）、`327728b`（构建记录/校验和）→ 标签 `v1.5.1` → 推送 master+tags。
- **Release**：https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.5.1 （正式，非草稿/预发布）；7 个公开资产上传完毕，大小与本地 SHA-256 逐字节一致、无重复资产、无私包。
- **状态**：发布完成；master 与 origin 同步、工作树干净。

### 2026-08-12 v1.5.1 发布前置检查（流程 3.1~3.4）

- **版本号**：用户指定 v1.5.1（Z+1，小功能修复补足；杳知 8.12 跟进与后瞻检测优化）。
- **3.1 Git 状态**：`master` 与 `origin/master` 同步（0/0）；仅 `docs/codex/STATUS.md` TODO 清理未提交；backup 目录继续不跟踪。
- **3.2 大改动 Gate 评估**：本次发布内容 = 后瞻单路/双路统一、40s 快速深探针、第二确认窗、采样分辨率提升、随包 ffmpeg（均为 8/12 已提交并推送的功能/脚本改动）。**01 包首次携带 ffmpeg（约 +26MB 压缩）属"大型资源增删/包体积变化"**，但为用户 8/12 明确要求并亲自提供文件、且本次指令再次确认（"看一下 ffmpeg 有没有进入 01 包的打包脚本，然后执行发布流程"），视为用户已批准的既定内容；包结构 01~05 不变、构建脚本无新改动。其余项（VantaInstaller 0.3.0 沿用、README/发布流程为文档同步）不触发 Gate。
- **3.3 文档检查**：STATUS/工作进度/版本迭代/README 将在发布各阶段同步更新（本记录即 3.3 前置项）。
- **3.4 功能验证**：Lua 130/130 语法通过；完整配置 idle 启动无 `[e]/[f]/error`（auto_profiles 条件评估为 v 级正常提示）；`git diff --check` 通过；ffmpeg 已确认在 `build-01-base.ps1`（`Invoke-CopyTo @("ffmpeg")`，根目录 `ffmpeg/ffmpeg.exe` 98.3MB 存在）。
- **状态**：前置检查通过，准备构建。

### 2026-08-12 15:08 会话：杳知 8.12 跟进收尾（提交+推送+文档）

- **提交**：起播 Logo 后瞻单路/双路统一、40 秒快速深探针、第二确认窗、随包 ffmpeg 等共 16 个提交（`1259500`→`549468a`）已提交并推送 `origin/master`，工作区干净（backup 目录继续不跟踪）。
- **构建脚本适配核验**：build-01 已含随包 ffmpeg 复制（`Invoke-CopyTo @("ffmpeg")`，缺失跳过保护）；01/05 均递归排除 backup 目录；`script-modules/startup-logo-bounds.lua` 随 portable_config 整目录复制；02/03/04 不涉及，无需改动。
- **文档**：README 01 包描述补"随包检测专用 ffmpeg"；《发布流程.md》4.2 产物清单 01 行与第 5 节门禁清单补 ffmpeg 核验项；版本迭代记录新增"未发布：v1.5.0 之后的累积改动（杳知 8.12 跟进）"；工作进度补收尾记录。
- **镜像站**：mirror.loliland.cn 下载服务已从服务器 Caddy 关闭（保留 emby/media），服务器上 4.3G release 副本已清理；`vanta-web` 防火墙链保留保护 emby 回源。
- **状态**：待提交上述文档收尾改动；未构建、未打包、未发布。

### 2026-08-12 14:25 会话：单路/双路后瞻逻辑统一（未提交）

- **用户约束**：单路与双路必须是同一方案的不同并发度，不能在采样点、判定门槛或回退策略上分叉。
- **重构**：合并为 `run_common_plan(concurrency)`；两种模式共同使用固定 40 秒快速深探针、相同近端/深端补测计划、黑边优先、无黑边门槛、视觉回退和锚点冻结。唯一模式差异为困难补测每批启动 `1` 或 `2` 个 ffmpeg。
- **配置统一**：正式键改为 `encoded_bar_fast_probe=40`；旧 `encoded_bar_parallel_fast_probe` 作为隐藏兼容键保留，值 >=0 时仍可覆盖，避免已有配置失效。菜单名称改为“后瞻方案·单路检测（实验性）/双路检测（实验性）”。
- **真实样片一致性**：铃芽 AV1：单路 1.71/1.74 秒，双路 1.78/1.75 秒，均完整画幅；Radioactive Emergency 窄黑边：单路 1.36/1.37 秒，双路 1.36/1.38 秒，均识别上下黑边。两类常见路径只需快速深探针，因此两种模式实际峰值均为 1。
- **困难回退**：构造 40 秒探针为黑屏、其他时段为全幅内容的 80 秒视频，强制进入补测。单路约 1.18~1.22 秒、峰值 1；双路约 0.89~0.93 秒、峰值 2；结论均为无黑边，残留 0，无 Lua 错误。
- **验证**：`git diff --check` 通过；未构建、未打包、未提交。

### 2026-08-12 14:18 会话：AV1 稀疏发行方片头快速深探针（未提交）

- **样片**：`D:\read\铃芽之旅...aomav1...webm`。旧双路模式在 3~10 秒得到三帧全幅亮画面、10~30 秒得到黑屏/稀疏字幕，六样本耗尽后仍无法形成后窗共识，实跑 9.5 秒仍未结算；问题不是单帧 AV1 seek 本身（约 0.4~1.4 秒），而是确认窗恰好落在长发行方片头。
- **时间窗**：深确认窗由 10~30 秒改为 30~75 秒，避开常见发行方黑屏/字幕。双路模式在首帧稳定时预启动后瞻，不再等三次 screenshot-raw 结束；当前帧若先发现可信黑边仍可取消后瞻。
- **快速深探针**：新增 `encoded_bar_parallel_fast_probe=40`。双路先检测固定 40 秒深帧；若其内容充分，黑边扫描有结果则采用黑边，无结果则直接确认完整画幅；只有该深帧仍稀疏/黑屏才进入原随机补测。固定点避免随机落到 AV1 慢 GOP。
- **探针基准**：40 秒：AV1 平均 1.28 秒、HEVC 0.94 秒；50 秒：1.27/1.43；60 秒：0.76/2.26。默认选 40 秒作为综合最优；偏重 AV1 用户可手动改 60。
- **最终验证**：铃芽双路三次检测结算 1.26/1.27/1.35 秒，含配置 `delay=0.45` 后徽章实际显示 1.73/1.75/1.80 秒；结果均为完整画幅，ffmpeg 残留 0，无 Lua 错误。窄黑边 HEVC 样片 40 秒探针约 0.91~0.97 秒正确识别黑边。
- **放弃方案**：两个深 AV1 seek 同时并发会争抢资源（铃芽 4.14~7.19 秒）；复用低覆盖当前帧投票不成立且会触发 fallback（3.37~9.42 秒）；降低每进程线程数平均更慢。以上均未保留。
- **状态**：`git diff --check` 通过；未构建、未打包、未提交。

### 2026-08-12 13:56 会话：后瞻单路/双路并发可选模式（未提交）

- **模式设计**：保留 `mode=current` 为“后瞻方案·单路（实验性）”，新增 `mode=parallel` 为“后瞻方案·双路并发（实验性）”；旧配置无需迁移。uosc 菜单“其它 > 起播格式 Logo > 检测模式”已加入两个独立勾选入口，杳知视觉与不检测模式保持不变。
- **并发调度**：双路模式按（近端1+远端1）→（近端2+远端2）→（近端3+远端3）成对执行，每轮最多两个 ffmpeg；任一路命中可信黑边立即结算并通过 `mp.abort_async_command` 取消同组另一请求，回调补充临时文件清理。单路模式继续交错串行。
- **样片对比**：`Radioactive Emergency S01E04` 从 13 秒歧义起点各测 3 次。单路日志时间 3.94 / 3.17 / 3.30 秒，平均约 3.47 秒，峰值 1；双路 2.88 / 3.33 / 2.44 秒，平均约 2.88 秒，峰值 2。六次均正确识别上下 0.0556，结算后 ffmpeg 残留 0，无 Lua 错误。
- **无黑边回归**：35 秒 1080p 合成片，单路约 1.98 秒、双路约 1.61 秒，均完成六样本并正确确认无黑边；峰值分别为 1/2，残留均为 0。
- **文件**：修改 `startup-format-logos.lua`、`startup_format_logos.conf`、`input.conf`；HandShake 记录同步更新。`git diff --check` 通过。未构建、未打包、未提交。

### 2026-08-12 13:50 会话：确认窗交错采样加速（未提交）

- **原因**：上一版虽然把峰值降到单 ffmpeg，但必须串行耗尽 3 个近端黑屏/不可信样本，才开始 10~30 秒确认窗；样片 13 秒歧义起点因此约需 6 秒。
- **优化**：把执行顺序改为近端1→远端1→近端2→远端2→近端3→远端3；第一帧仍保留 3~4 秒近端快速响应，若不可信则第二帧立即寻找更后的正片。仍为单进程、4 线程串行，任一可信黑边立即停止。
- **样片验证**：13 秒歧义起点重复 3 次，均仅解码两帧并正确识别上下 0.0556；日志完成时间 3.18 / 3.34 / 3.83 秒，较约 6 秒缩短 36%~47%；峰值均为 1 个 ffmpeg，无 Lua 错误。
- **无黑边回归**：35 秒 1920×1080 合成片按交错顺序完成六样本，约 1.8 秒正确确认无黑边，峰值 1 个 ffmpeg，无错误。
- **边界**：若继续追求约 2 秒，需要有限并发或硬件解码，会重新提高起播峰值或引入跨显卡/解码格式兼容风险；当前方案是低峰值与响应速度间的稳健折中。未构建、未打包、未提交。

### 2026-08-12 13:44 会话：降低后瞻检测起播性能峰值（未提交）

- **瓶颈**：旧后瞻每窗并发启动 3 个 ffmpeg，各自打开文件并软件解码一帧 4K DV/HEVC；进入第二确认窗会再并发 3 个。响应快，但起播瞬间 CPU、磁盘与进程峰值较高。
- **基准**：样片 24 秒单帧解码，自动线程平均墙钟 1.13 秒 / CPU 5.54 秒；4 线程平均 1.22 秒 / CPU 3.22 秒。4 线程只慢约 0.09 秒，CPU 工作量下降约 42%。
- **优化**：新增 `encoded_bar_ffmpeg_threads=4`；同一时间只运行一个 ffmpeg，按采样时间串行短 seek；任一帧发现可信黑边立即结束本窗，不再解码剩余样本。没有改成连续解码到最晚时间点，避免为了取三帧连续解码十几秒 4K 视频。
- **验证**：样片从 20 秒黑屏启动，首个样本命中时约 2.9 秒完成；从 13 秒歧义段启动，首窗不可信后进入确认窗，约 6.0 秒正确识别上下 0.0556；两者实测峰值均为 1 个 ffmpeg。35 秒 1920×1080 无黑边合成片经过两窗六样本约 2.1 秒正确确认无黑边，峰值仍为 1。无 Lua error/stack traceback；`git diff --check` 通过。
- **取舍**：歧义片头显示徽章可能比三路并发晚约 2~4 秒，但播放器起播更平稳；常见首帧命中只解码一次。未构建、未打包、未提交。

### 2026-08-12 13:37 会话：后瞻方案双时间窗修复（未提交）

- **样片**：`F:\download\Radioactive.Emergency.S01E04.We.Always.Have.Options.2160p.NF.WEB-DL.DDP.5.1.Atmos.DV.H.265-BlackTV.mkv`（DV Profile 5，3840×2160）；正片为上下约 120px 窄黑边，片头在全幅亮画面、稀疏暗画面和黑屏之间切换。
- **根因**：旧聚合规则允许首窗任意一帧内容充分的全幅片头直接确认“无黑边”，置信门槛低于“有黑边”，导致徽章过早锁到右上角；640×360 分辨率不是主因，该分辨率能稳定测得上下各 20px（0.0556）。
- **修复**：保留 3~10 秒首窗随机三采样；首窗发现可信黑边即采用，只有无黑边/不可信时才进入 10~30 秒分层随机三采样。后窗任一可信黑边优先；确认无黑边需至少两帧共识；仍无可信结论才回退当前帧复检。徽章依旧仅在结论确定后显示并冻结，不会显示后跳位。
- **配置**：新增 `encoded_bar_confirm_lookahead=30`、`encoded_bar_confirm_samples=3`，确认终点不超过视频时长；前者小于等于首窗终点可关闭第二窗。
- **验证**：离线 0.5 秒步进分析 3~30 秒共 55 帧（黑边 21 / 无边 19 / 不可信 15）；隔离 mpv 从 20 秒黑屏启动，首窗三帧均识别 0.0556；从 13 秒歧义场景重复三次均在约 4 秒正确锁边；强制首窗单个不可信样本后，第二窗同时遇到全幅画面与窄黑边，仍在约 5.2 秒正确锁边。无 Lua error/stack traceback；`git diff --check`、UTF-8 无 BOM、LF 检查通过。
- **Git**：`master` 领先远端 15 个既有提交；本次修改 `startup-format-logos.lua` 与 `startup_format_logos.conf` 尚未提交；backup 目录保持不跟踪。未构建、未打包、未推送。

### 2026-08-12 会话：v1.5.0 发布结果（关机中断恢复）

- 2026-08-11 晚 `gh release create v1.5.0`（正式）成功；上传公开资产时意外关机，关机前完成 01/04/05/VantaInstaller-v0.3.0 四资产。
- 2026-08-12 恢复：`gh release upload` 补齐 02 分卷与 03 FW 包（约 12 分钟）。
- 最终核对：远端 7 个公开资产全部 `uploaded`，SHA-256 与本地逐字节一致（01 204B98DCC… / 02.001 220B18209… / 02.002 E252F55C0… / 03 2C38210A4… / 04 3F0BD15C2… / 05 7CA8AF172… / VantaInstaller 575D34155…），无重复资产，无私包；`mpv-full-private-v1.5.0.7z` 仅本地。
- Release：https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.5.0
- 收尾：版本迭代记录补充发布结果、工作进度追加、本文件快照更新；随后提交 `docs: record v1.5.0 release results` 并推送。

### 2026-08-11 会话：v1.5.0 发布构建（主版本提升 + VantaInstaller v0.3.0）

- **前置检查**：Git 同步（fetch 后无远端新改动）；138 个 Lua 脚本语法全过；完整配置 idle 启动无 error；缺漏文件核验发现唯一缺漏——01 运行时清单 vulkan-1.dll（dyphire 残留、根目录不存在）缺 shinchiro 必需 d3dcompiler_43.dll（已批准修复）。
- **提交**：`d9e76e2` build-01 Base 运行时 DLL 适配 shinchiro（d3dcompiler_43.dll）；`307950b` uosc 渐隐下限注释补充（值保持 0.8）；`f141442` 发布流程强化全功能包校验条款 + README VantaInstaller v0.3.0 + 本文件前置检查记录。
- **构建**：`build-all-packages.ps1 -Version 1.5.0 -IncludePrivate` 一次通过，01~05 + 私包共 7 个归档（约 8.17GB，私包 4204MB）；私包合并 01→05 + 完整 Lossless Scaling，不受构建脚本拆分影响。
- **验证**：7z t 全部 Ok；SHA-256 全部写入版本迭代记录；门禁扫描无顶层 release/build/tmp/.git、无 .pyc/.log/.pdb/.tmp/.bak/__pycache__；01 含 script-assets/fonts/d3dcompiler_43.dll/mpv.exe、不含 vulkan-1.dll/window_state.conf、`.vanta-version` 逐字节=1.5.0（无 BOM/换行/v）；05 不含 .vanta-version/script-assets/window_state.conf/fonts；04 仅 LSFG Layer + Lossless.dll + GPL 源码；根目录 `.vanta-version` 已同步 1.5.0。
- **VantaInstaller v0.3.0**：csproj=0.3.0，源码最新修改 19:34 早于产物 20:03，沿用现成构建；启动验证通过；SHA-256 `575D341555B990B3FCF7A1BE9F43030AB046AD04EC333F8FB0760CEBC2C32DF7`。
- **待办**：提交构建记录（含 .vanta-version=1.5.0）→ 标签 v1.5.0 → 推送 → 创建 Release 上传 01~05 + VantaInstaller v0.3.0 → 发布后收尾。

---

## 会话日志
## 会话日志

### 2026-08-11 发布前记录：v1.4.3 发布（文件关联注册入口分离）

- **版本**：v1.4.3（用户指定；02/03/04 无内容改动仅推版本号，01/05 重建，VantaInstaller v0.2.0 重建）。
- **改动清单**：
  - 设置中心文件关联卡片：注册多实例（mpv.exe）/ 注册单实例（umpv.exe）独立按钮，可分别注册，Windows 打开方式自行选择。
  - 安装向导组件页：勾选注册多实例/单实例关联（可同时勾选），安装后自动注册（各弹一次 UAC）。
  - 单实例脚本 `FriendlyAppName`：mpv → mpv-single（打开方式可区分）。
  - `portable_config/script-opts/window_size_position.conf`：size=1280x720、position=center（05 包内容变化）。
- **影响包**：01（installer bat + 版本标记）、05（window_size_position.conf）重建；02/03/04 无改动推版本号；VantaInstaller 源码改动独立构建。
- **Git 状态**：功能提交 `5bf448d`、chore `UI 截图删除` 已本地；master 与 origin/master 同步；工作树干净。
- **验证计划**：7z t 完整性、SHA-256、门禁、.vanta-version 逐字节核验（01=1.4.3、05 不含、根目录副本=1.4.3）。

## 会话日志

### 2026-08-11 会话: VantaInstaller 增强与 v1.4.2 installer 重建

- **功能提交** `9b1c6a1`：指定已安装 mpv 位置（首页/设置/卸载三处，持久化优先识别）；配置备份目录选择（立即备份/历史/恢复跟随）；卸载前配置默认备份到 `文档\MPV Vanta Edition\uninstall-backups`；修复 WPF-UI InfoBar 显式 Style 覆盖默认模板导致高度塌陷不可见；新增 `InverseBooleanToVisibilityConverter` 修复 Visibility 绑定静默失败；根目录 `portable_config/.vanta-version` 标记（1.4.2）。
- **构建**：正式版 `VantaInstaller\publish\win-x64\VantaInstaller-win-x64-v0.2.0.exe`（67.5MB，压缩自包含单文件），启动验证通过。
- **发布**：仅重建 installer（用户指示不全量构建），`gh release upload v1.4.2 --clobber` 覆盖；先误传为 `VantaInstaller.exe`（同名覆盖未命中），已删除并改用规范名重新上传。
- **核对**：远端 `VantaInstaller-win-x64-v0.2.0.exe` SHA-256 `7E3D0B412CCA273FC26861972B459A84C61BE7F205B2AE27F2702AA4CBCF6FF3`，大小 67570562，与本地一致；旧 hash 资产已清除。
- **收尾**：Release 说明已更新（installer SHA-256 改为 7E3D0B41... 并附 2026-08-11 重建说明）；docs 提交 `4edea12` 已推送，master 与 origin/master 同步。
- **未提交/未夹带**：`portable_config/script-opts/window_size_position.conf`（用户私有改动）、`backup/`（测试残留）均未纳入提交。
- **流程修订**（用户指示，写入《发布流程.md》）：① VantaInstaller 使用独立版本号（如 v0.2.0），是 mpv 附属工具，功能/界面/版本迭代**不触发**大改动 Gate、不提升 mpv 项目版本号；② 资产命名铁律——本地 VantaInstaller 产物文件名必须与远端资产名完全一致（`VantaInstaller-win-x64-v<版本>.exe`），禁止通用名上传，`--clobber` 仅覆盖同名资产，上传后须核对无重复资产。 ③ **`.vanta-version` 内容铁律**——它是安装器识别 mpv 版本的唯一依据（CurrentVersion/更新检测/Vanta 区分），内容必须为纯版本号不带 `v`、UTF-8 无 BOM 无换行无尾随空格，与包文件名/标签/版本记录完全一致；写入方：build-release.ps1 以 -Version 写入 01、build-config-public.ps1 05 排除；构建后须逐字节核验 01 包内文件、05 排除、根目录副本一致。


### 2026-07-30 会话: 统一 v1.2.0 打包与归档审计

- 四类公开包统一命名为 `01-mpv-base-v1.2.0.7z`、`02-mpv-config-v1.2.0.7z`、`03-mpv-extras-v1.2.0.7z.001/.002`、`04-mpv-lsfg-addon-v1.2.0.7z`。
- 新增 `mpv-full-private-v1.2.0.7z`，按 01 → 02 → 03 → 04 顺序合并，并只额外加入个人自备的 `Lossless.dll`。
- 打包门禁会排除缓存、日志、临时文件和调试产物；Extras 清除了 121 个 `__pycache__` 目录、1321 个生成文件，约 21.9 MiB。
- 未发现旧 Release、`build`、`tmp`、`.git` 或其他归档被意外套入新包。
- Config 与 Base 的 257 个相同文件属于更新包设计；LSFG 和 Extras 与 Base/Config 均无路径重叠。
- 六个实际归档文件均通过 `7z t`；个人全量包与四个公开包的合并结果一致，仅按设计移除公开源码/占位说明并加入 `Lossless.dll` 和私用说明。
- 旧 v1.1.1 输出已可恢复地移至 `tmp/release-backup-before-v1.2.0/`，没有删除。
- 新增统一入口 `build-all-packages.ps1` 和个人包脚本 `build-full-private.ps1`；当前尚未提交、推送或上传 Release。

### 2026-07-27 会话 2: 汉化 stats.lua OSD 统计界面

- **操作**: 从 mpv 源码获取 stats.lua → 翻译所有 OSD 显示文为中文
- **文件变更**: 新增 `portable_config/scripts/stats.lua` (覆盖内置)
- **翻译范围**: 6 个信息页的标题、标签、状态文本全覆盖
  - 页1 默认信息: 文件、视频、音频、HDR、滤镜等 40+ 字段
  - 页2 扩展帧时间: 帧时间表格、总计
  - 页3 缓存统计: 队列、状态、速度、范围
  - 页4 活跃键位绑定: 搜索提示
  - 页5 轨道信息: 编解码器、回放增益、杜比视界、轨道标志
  - 页0 内部性能信息
- **保留原文**: HDR10+、PQ(Y) 等技术标准名称
- **验证**: `mpv --no-config --script=stats.lua` 加载无报错
- **状态**: 完成，期待用户实际播放视频时测试显示效果

### 2026-07-27 会话 3: 创建 GitHub 仓库 + 三包发布

- **仓库**: https://github.com/maxzrb/mpv-portable (公开)
- **Release**: v1.0.0 (https://github.com/maxzrb/mpv-portable/releases/tag/v1.0.0)
- **三包方案**:
  - `mpv-config-v1.0.0.7z` (32 MB) — 配置/脚本/OSC/字体
  - `mpv-base-v1.0.0.7z` (75 MB) — 核心播放器 + 运行时 + 配置
  - `mpv-extras-v1.0.0.7z.001/.002` (2.6 GB) — 着色器 + VS + AI + 工具 (分卷)
- **新增文件**: build-release.ps1 (打包脚本)
- **Git 提交**: 3 次提交推送到 origin/master
- **状态**: Release 已发布，GitHub Pages 需手动启用

### 2026-07-27 会话 1: MPV 核心升级

- **操作**: 从 dyphire/mpv-winbuild 下载并解压最新构建
- **版本变化**: v0.41.0-198-gb74121a3a (Feb 20) → v0.41.0-860-gc8c7d91a8 (Jul 6)
- **方法**: 手动下载 `mpv-x86_64-20260706-git-c8c7d91a8e.7z` + 7z 解压覆盖
- **文件变更**: mpv.exe, mpv.com, lua51.dll, luajit.exe, vulkan-1.dll, doc/, installer/, updater.bat, lua/, mime/, mpv/, socket/
- **git 可见变更**: 仅新增 settings.xml (未跟踪)
- **验证**: `mpv.com --version` 确认版本正确
- **状态**: 升级成功，工作区干净，二进制文件由 .gitignore 排除

### 2026-07-29 14:58 会话: 着色器与视频滤镜菜单分类审查

- **范围**: 只读检查 `input.conf`、`mpv.conf`、`profiles.conf`、`dyn_menu.lua`、387 个 GLSL 文件及 13 个 VapourSynth 菜单脚本。
- **硬件基线**: AMD Radeon RX 6600，1920×1080，165 Hz；当前使用 `vo=gpu-next`、`gpu-api=d3d11`。
- **主要发现**:
  - 着色器菜单共有 388 项，其中 387 项是素材库全部 GLSL 文件的直接展开，并非面向使用场景的精选菜单。
  - 121 个着色器支持运行时参数，但菜单只提供开关；317 个着色器带触发条件，未满足条件时点击可能无实际效果。
  - 所有着色器菜单项都没有动态勾选状态，无法直观看出已启用项目，且多个超分、降噪或锐化算法可以被叠加。
  - `[SD]` 条件配置会对 720p 及以下视频自动启用 `FSRCNNX+`，与手动选择其他放大着色器存在叠加风险。
  - VS 菜单混入 5 个明确的 NVIDIA 专用项目，不适用于当前 RX 6600。
  - 视频滤镜菜单将 VS、几何变换、帧率改写和色彩元数据修复混在一层；“强制 59.94 帧”不是运动补帧，`format` 色彩项主要用于修复错误标记。
- **建议方向**:
  - 改为“常用预设、片源修复、放大、色度、锐化、流畅度、画面变换、专家库”的用途分类。
  - 常用方案互斥设置并提供当前状态/一键清理，避免任意叠加。
  - 优先使用 mpv 内置缩放、去色带和轻量插值；VapourSynth 与完整 GLSL 库移入专家区。
- **文件变更**: 仅更新 HandShake 记录；播放器配置未修改。
- **Git 状态**: 本地 `master` 领先远程 1 个提交；进入本次研究前 `docs/codex/STATUS.md` 已有未提交记录。

### 2026-07-29 15:23 会话: 优化着色器与视频滤镜菜单

- **目标**: 将面向算法仓库的菜单改造成面向播放场景的日常菜单，同时保留完整专家入口。
- **菜单重组**:
  - 新增一级菜单“画质处理”，顺序为“查看当前处理 → 常用方案（互斥）→ 单项处理（替换当前方案）→ 片源修复 → 流畅度”。
  - `Ctrl+0～9` 从可叠加着色器开关改为互斥方案：关闭、通用高清、通用低清、动画柔和修复、动画高清、动画低清、色度增强、轻度降噪、SSim 低负载和 SGEDS 缩放锐化。
  - 常用方案根据 `glsl-shaders` 实际内容显示动态勾选状态。
  - 去色带、去交错、去色块归入“片源修复”；翻转、旋转和补黑边归入“画面变换”。
  - 容易误用的色彩元数据强制、帧率改写和默认 6500K 色温移动到“专家工具”。
- **流畅度优化**:
  - 日常入口保留 mpv 轻量插值、关闭动态平滑、MVT-LQ 与适配 RX 6600 的 RIFE-DML。
  - VapourSynth 使用 `@quality-vs` 标签切换，只替换自身，不再执行 `vf set` 清空其他滤镜。
  - NVIDIA 专用 VS 项目独立归档到“专家工具 > VapourSynth > NVIDIA 专用”。
- **冲突消除**:
  - 停用 `[SD]` 条件配置的自动触发，低清增强改为手动选择，避免换文件时覆盖用户方案或与其他超分叠加。
  - 完整 387 个 GLSL 文件全部保留在“专家工具 > 着色器库”，无缺失、无重复。
- **验证**:
  - `mpv --no-config --input-conf=portable_config/input.conf --idle=no`：输入配置解析成功。
  - `mpv --no-config --include=portable_config/profiles.conf --show-profile=SD`：手动 SD profile 展开正确。
  - IPC 运行时逐项验证 10 种画质方案：着色器内容和菜单勾选全部匹配。
  - IPC 验证 MVT-LQ：`quality-vs` 标签、VapourSynth 文件和流畅度勾选正确。
  - 动态 `menu-data` 验证日常菜单顺序正确；专家着色器覆盖 `387/387`。
  - `git diff --check` 通过，配置保持 UTF-8、LF。
- **文件变更**: `portable_config/input.conf`、`portable_config/profiles.conf`、`docs/codex/STATUS.md`、`version/工作进度.md`。
- **Git 状态**: `master` 领先远程 1 个提交；本次修改尚未提交。

### 2026-07-29 15:46 会话: 恢复清晰的技术分类

- **用户反馈**: “画质处理 / 专家工具”结构牺牲了原有分类，完整库入口过深，预设名称也不够直观。
- **菜单纠偏**:
  - 恢复“着色器”和“视频滤镜”两个一级菜单，移除“画质处理”和“专家工具”菜单路径。
  - 387 个 GLSL 入口直接回到“着色器”下的原技术分类，不再经过“专家工具 > 着色器库”。
  - “着色器 > 推荐”只保留关闭、真人 720p、真人低清、动画修复、动画 720p、动画 SD 六个场景化入口。
  - CfL、kBFDN、SSim 和 SGEDS 快捷项分别并回原本的 CfL、其他效果、SSim 和高通分类，避免新增重复分类。
  - 片源修复、流畅度、画面变换、错误标记修复、帧率改写、色彩调整、滤镜管理和 VapourSynth 全部直属“视频滤镜”。
- **保留的底层改进**:
  - 着色器快捷方案继续互斥替换并显示动态勾选。
  - VapourSynth 继续使用 `@quality-vs` 标签安全切换，不清空其他视频滤镜。
  - `[SD]` 自动触发继续停用，避免切换视频时覆盖手动方案。
- **验证**:
  - mpv 实际 `menu-data` 中“着色器 / 视频滤镜”均为一级菜单，旧的“画质处理 / 专家工具”入口为零。
  - 完整着色器库覆盖 `387/387`，零缺失、零过期路径、零重复。
  - `mpv --no-config --input-conf=portable_config/input.conf --idle=no` 解析成功。
- **Git 状态**: 本次纠偏仍未提交。

### 2026-07-29 15:58 会话: 提升补帧与超分入口

- **用户反馈**: 视频滤镜中的关键补帧和超分功能仍藏在“VapourSynth”深层菜单。
- **菜单调整**:
  - 去掉用户可见的“VapourSynth”中间层。
  - “补帧”“超分”“降噪”成为“视频滤镜”最前面的三个直属分类。
  - 补帧直接列出关闭、mpv 轻量插值、MVT-LQ、RIFE-DML、DRBA-DML、RIFE-STD、SVP Pro 和两个 NVIDIA 方案。
  - 超分直接列出 UAI-DML、UAI-MIGX、UAI-NV-TRT 和 ArtCNN。
  - AMD、Intel、NVIDIA 和负载要求直接写在方案名称中，不再要求用户先理解技术后端。
  - CCD 与 BM3D 移入直属“降噪”；管理菜单保留关闭当前 VS 处理的入口。
- **保留行为**:
  - 所有 VS 方案继续通过 `@quality-vs` 单一标签安全替换。
  - 每个补帧、超分和降噪方案都增加或保留动态勾选状态。
- **验证**:
  - mpv 实际菜单顺序为“补帧 → 超分 → 降噪 → 片源修复 → …”，VapourSynth 菜单路径为零。
  - RIFE-DML 与 UAI-DML 均能正确加载预期脚本，并在实际 `menu-data` 中显示勾选。
  - 输入配置解析成功，测试 mpv 进程正常退出。
- **Git 状态**: `master` 领先远程 1 个提交；整批菜单优化仍未提交。

### 2026-07-29 16:21 会话: 建立着色器用途与专家双索引

- **用户目标**: 日常按用途寻找着色器，同时避免 AMD、Anime4K 等同一技术家族因用途拆分后无法集中浏览。
- **分类依据**:
  - 读取本地 387 个 GLSL 菜单入口和文件元数据。
  - 对照 mpv_PlayKit 当前《用户着色器》Wiki 的各族用途说明，特别处理 AMD、Anime4K、ArtCNN、ESRGAN、NVIDIA、RAISR、SSim 和 ETC 等混合用途家族。
- **用途索引**:
  - 建立“超分与缩放、修复与去模糊、锐化与细节、降噪与平滑、抗锯齿与抗振铃、去色带、色度修复、色彩与观感、去交错、画面工具与特效”十个直属用途分类。
  - 每个用途继续按片源类型或处理方式、算法家族分层，避免单层塞入数百项。
  - `Ctrl+6～9` 快捷单项迁入对应用途路径，继续保留动态勾选。
- **专家索引**:
  - 新增“着色器 > 专家库”，完整复制原来的 35 个算法家族菜单路径。
  - 双索引仅重复菜单引用，不复制 GLSL 文件，不增加着色器磁盘占用。
- **典型分流**:
  - AMD 的 5 个 EASU/FSR 放大项进入“超分与缩放”，6 个 CAS/RCAS 项进入“锐化与细节”。
  - “专家库 > AMD”仍集中保留全部 11 项。
  - Anime4K 分流到超分、动画修复、降噪、动画线条和抗振铃。
- **验证**:
  - 用途索引覆盖 `387/387`，零缺失、零过期路径；另有 4 个快捷菜单项。
  - 专家索引覆盖 `387/387`，零缺失、零重复、零过期路径。
  - mpv 实际 `menu-data` 顺序、35 个专家家族、AMD 分流数量全部符合预期。
  - 双索引菜单实际读取约 7 ms；`Ctrl+8` 勾选和 `Ctrl+0` 清理正常。
  - 输入配置解析成功，测试 mpv 进程正常退出。
- **Git 状态**: `master` 领先远程 1 个提交；整批菜单优化仍未提交，建议现在提交。

### 2026-07-29 16:52 会话: 放宽滤镜叠加并改进状态查看

- **用户需求**:
  - VS 补帧、超分和降噪需要允许同时启用。
  - “查看当前启用项”必须标出并提供可记忆的快捷键。
  - 当前着色器和滤镜需要在 OSD 中逐项竖排并显示数量。
  - 着色器直属二级菜单需要一键清空全部着色器。
- **滤镜槽拆分**:
  - 将原共享 `@quality-vs` 拆为 `@quality-memc`、`@quality-upscale`、`@quality-denoise`。
  - 不同用途可以同时存在；同一用途切换时只替换自身。
  - mpv 轻量插值现在只移除 VS 补帧，保留当前 VS 超分与降噪。
  - 补帧、超分、降噪菜单分别提供关闭项；管理菜单保留一键关闭全部三类处理。
- **状态 OSD**:
  - 新增 `portable_config/scripts/quality_status.lua`。
  - 着色器和视频滤镜按“数量 + 编号 + 每行一项”显示。
  - VS 滤镜显示 `[补帧]`、`[超分]`、`[降噪]` 用途及脚本文件名，并单列 mpv 轻量插值状态。
  - 原拟使用 `Ctrl+Shift+0`，但 mpv 在 Windows 下不会把数字 Shift 组合注册为该按键；最终改为可用且无冲突的 `Ctrl+Alt+0`。
- **菜单入口**:
  - “着色器 > 查看当前启用项 · Ctrl+Alt+0”成为首项。
  - “着色器 > 清空全部着色器 · Ctrl+0”提升为直属第二项，不再藏在推荐子菜单。
- **验证**:
  - 实际同时加载 RIFE-DML、UAI-DML、CCD，三个独立标签和菜单勾选均正确。
  - 补帧从 RIFE-DML 切换到 MVT-LQ 后，超分与降噪保持不变。
  - 切换到 mpv 轻量插值后，仅 VS 补帧被移除，超分与降噪仍存在。
  - `Ctrl+Alt+0` 已进入 mpv 实际 `input-bindings`；`Ctrl+1` 加载及 `Ctrl+0` 清空着色器正常。
  - 用模拟的 2 个着色器与 4 个滤镜验证竖排 OSD 文本、数量和用途标签。
  - 测试 mpv 进程正常退出。
- **文件变更**: 新增 `portable_config/scripts/quality_status.lua`，修改 `portable_config/input.conf` 及 HandShake 记录。
- **Git 状态**: `master` 领先远程 1 个提交；整批菜单优化仍未提交，建议现在提交。

### 2026-07-29 17:46 会话: 菜单优化提交前复核

- **范围**: 对当天的着色器分类、视频滤镜槽拆分、状态 OSD 和低清 profile 调整做最终提交前复核。
- **远程状态**: 已执行 `git fetch origin`；远程 `origin/master` 没有新增提交，本地仍领先 1 个既有提交。
- **验证结果**:
  - `git diff --check` 通过。
  - 使用 `av://lavfi:testsrc` 实际启动 mpv，成功加载 `quality_status.lua`、`input.conf` 和 `profiles.conf`，退出码为 0。
  - 本地 387 个 GLSL 文件在用途索引和专家索引中均覆盖 `387/387`，引用总集无缺失、无过期路径。
  - 仓库附带的 `luajit.exe` 不支持 `-b` 命令，因此 Lua 验证改用 mpv 实际加载完成。
- **待执行**: 提交并推送本批修改；随后根据三包内容决定 Release 更新范围。
- **Git 状态**: `master` 领先远程 1 个提交；待提交文件为 `input.conf`、`profiles.conf`、`quality_status.lua` 及 HandShake 记录。

### 2026-07-29 17:56 会话: 提交菜单优化并准备 v1.1.0

- **提交与同步**:
  - 已提交 `175b4f4 feat: 按用途重组着色器与视频滤镜菜单`。
  - 已推送到 `origin/master`，本地与远程同步。
- **Release 范围判断**:
  - `v1.0.0..HEAD` 只涉及 README、菜单配置、profile、状态脚本和项目记录。
  - 着色器、VapourSynth、插件、模型、Python 环境及额外工具没有变化。
  - 决定发布 v1.1.0 的 config 与 base 两包，不重传 extras；v1.0.0 extras 保持兼容。
- **打包机制**:
  - 为 `build-release.ps1` 新增 `-SkipExtras` 开关。
  - 使用 `.\build-release.ps1 -Version '1.1.0' -SkipExtras` 构建。
- **产物**:
  - `mpv-config-v1.1.0.7z`：33,817,819 字节；SHA-256 `E44E99294C82C6979163952D6F047EB987C126F05EAD347A1EED767C89ED7C6B`。
  - `mpv-base-v1.1.0.7z`：78,173,383 字节；SHA-256 `5D34E29B84AFCE34D29E43FFF314C0494F71C11373E116785C4262524B4CC5A6`。
- **验证**:
  - 两个 7z 包完整性测试通过。
  - 两包均包含 `quality_status.lua`，且均未误包含 shaders 或 VS 素材。
  - 解压基础包后实际启动 mpv，成功加载新脚本、`input.conf` 和 `profiles.conf`。
  - 解包验证产生的忽略目录 `build/validate-v1.1.0` 仍在本地；自动递归清理被执行环境策略拦截，不影响 Git 或发布包。
- **待执行**: 提交版本与打包机制，创建并上传 GitHub Release v1.1.0。

### 2026-07-29 18:02 会话: 发布 GitHub Release v1.1.0

- **发布提交**: `bf1be68 release: 准备 v1.1.0 配置与基础包`。
- **标签**: 已创建并推送带注释标签 `v1.1.0`，远程标签解引用到 `bf1be68`。
- **Release**: https://github.com/maxzrb/mpv-portable/releases/tag/v1.1.0
- **上传资产**:
  - `mpv-config-v1.1.0.7z`：33,817,819 字节，GitHub digest 与本地 SHA-256 一致。
  - `mpv-base-v1.1.0.7z`：78,173,383 字节，GitHub digest 与本地 SHA-256 一致。
- **发布状态**: 正式发布，非草稿、非预发布；Release 说明明确复用 v1.0.0 extras。
- **未上传**: extras 分卷未变化，因此没有重新构建或上传。
- **本地临时文件**:
  - `release/` 内保留两个已上传包，由 `.gitignore` 排除。
  - `build/validate-v1.1.0` 是解包启动验证副本，由 `.gitignore` 排除；执行环境阻止递归删除，可由用户稍后手动删除。
- **Git 状态**: 发布代码和标签均已同步；本条 HandShake 收尾记录提交后应保持工作树干净。

### 2026-07-29 18:48 会话: 精简 SVP 菜单并准备 v1.1.1

- **用户需求**: 将“SVP Pro · 需安装 SVP”缩短为“SVP”，提交并更新 Release。
- **本地核验**:
  - 当前系统未安装 SVP 软件，但项目自带 `svpflow1_vs.dll` 与 `svpflow2_vs.dll`。
  - `MEMC_SVP_PRO.vpy` 通过 `k7sfunc.SVP_PRO()` 调用随包 SVPFlow 插件，不依赖 SVP Manager。
  - 使用测试视频实际加载 SVP 滤镜成功。
- **菜单修改**: `portable_config/input.conf` 中补帧菜单名称已改为“SVP”，滤镜命令和动态勾选逻辑保持不变。
- **验证**:
  - `input.conf` 由 mpv 实际解析成功。
  - SVP 滤镜独立处理 12 帧测试视频成功。
  - `git diff --check` 通过。
- **发布范围**: 仅菜单配置变化，构建 v1.1.1 的 config 与 base 两包；extras 继续复用 v1.0.0。
- **发布包**:
  - `mpv-config-v1.1.1.7z`：33,817,671 字节；SHA-256 `BA6270CD61493C3E8BC6EFDBDDCF33144586A4382C8E90473BBE3D76E54F2C60`。
  - `mpv-base-v1.1.1.7z`：78,173,427 字节；SHA-256 `979884132A5BA9A19EA9E8BEB076171007A1DE74D849B01F170AE265EDA526D9`。
- **包体核验**: 两包 7z 完整性测试通过，均包含新菜单文案且不含旧文案；没有误包含 shaders 或 VS 素材。
- **待执行**: 提交、推送、创建 v1.1.1 标签与 GitHub Release，并上传两包。

### 2026-07-29 18:51 会话: 发布 GitHub Release v1.1.1

- **发布提交**: `9735802 release: 发布 v1.1.1 菜单修正`，已推送到 `origin/master`。
- **标签**: 已创建并推送带注释标签 `v1.1.1`，远程标签解引用到 `9735802`。
- **Release**: https://github.com/maxzrb/mpv-portable/releases/tag/v1.1.1
- **发布状态**: 正式发布，非草稿、非预发布。
- **远程资产核验**:
  - `mpv-config-v1.1.1.7z`：33,817,671 字节，GitHub SHA-256 与本地一致。
  - `mpv-base-v1.1.1.7z`：78,173,427 字节，GitHub SHA-256 与本地一致。
- **extras**: 着色器、VapourSynth、模型和工具未变化，因此继续复用 v1.0.0 extras。
- **Git 状态**: 发布提交、分支和标签均已同步；本条 HandShake 收尾记录提交后应保持工作树干净。

### 2026-07-29 23:22 会话: Windows 原生 LSFG 接入研究

- **研究分支**: 已从当前版本建立本地 `research/lsfg-windows`，没有推送公开仓库。
- **素材核验**:
  - 用户提供的 Lossless Scaling 3.2.2 目录共 440 个文件、183,809,856 字节。
  - `Lossless.dll` 含 300 个 `RT_RCDATA` 资源；lsfg-vk 需要的 304–400 号 SPIR-V 模型资源全部存在。
  - 运行方案仅将 `Lossless.dll` 当作 PE 资源容器读取，不加载或执行其中的专有代码。
- **Windows 移植**:
  - 导入 `PancakeTAS/lsfg-vk` develop 提交 `8b0da2661c6f3473a7fccc8ba643880050e71642`。
  - 将 Linux 文件描述符共享路径改造为 Win32 `HANDLE`、`OPAQUE_WIN32`、外部内存与外部时间线信号量。
  - 增加 Windows Vulkan Loader、进程识别、便携路径、符号导出和 MinGW 构建支持。
  - 下载的 w64devkit 2.9.0、CMake 4.4.1、Ninja 1.13.2 均通过发布方 SHA-256 校验。
- **运行验证**:
  - 生成的 `lsfg-vk-layer.dll` 只依赖 Windows 系统 DLL，并正确导出 `vkNegotiateLoaderLayerInterfaceVersion`。
  - 启动器按绝对 DLL 路径动态生成 Vulkan 清单，不写注册表；默认隔离 OBS/Steam 隐式层。
  - mpv 使用 Vulkan/WinVK 播放 30 帧合成视频，Layer 报告 `frame generation context ready (320x240, 2x)`，进程退出码为 0。
  - 因为 Layer 位于最终交换链，生成帧会包含字幕、OSD 和菜单；本方案不需要重新构建 mpv。
- **私有研究包**:
  - `release/mpv-lsfg-research-private.7z`，51,938,897 字节。
  - SHA-256：`7C73A5EA24A9952ED44C77598634B7757435144D4C6B5444800F1C82C6E85B5E`。
  - 包含完整 Lossless Scaling 目录、运行 Layer、启动器和对应 GPL 研究源码；7z 完整性检查通过。
- **隔离措施**: `.gitignore` 已排除根目录 `Lossless Scaling/` 和 `lsfg-vk/`，不会误纳入公开提交。
- **Git 状态**: 本次研究改动尚未提交、未推送，也没有创建或更新公开 Release。

### 2026-07-30 00:02 会话: 将 LSFG 接入 mpv 补帧菜单

- **菜单入口**:
  - 在“视频滤镜 → 补帧”直属加入 LSFG 2×质量、2×性能、3×质量、4×质量和状态查看。
  - LSFG 启用时，对 mpv 轻量插值及所有 VapourSynth 补帧项返回 `disabled` 状态，避免双重补帧。
  - 原“关闭补帧”现在同时识别 LSFG；处于 LSFG 模式时会重启回普通 mpv。
- **续播控制**:
  - 新增 `portable_config/scripts/lsfg_control.lua`，保存当前时间、暂停状态和播放列表后启动新进程。
  - 切换到 LSFG 前移除 `@quality-memc` 并关闭 mpv 插值，防止与 RIFE/SVP 叠加。
  - 启动参数通过忽略目录中的临时 JSON 文件传递，规避 Windows PowerShell 原生数组参数只能绑定首项的问题。
  - `start-mpv-lsfg.ps1` 新增 `-Disable` 和 `-MpvArgumentsFile`，并兼容 Windows PowerShell 5.1 对无 BOM UTF-8 脚本的解析。
- **状态显示**:
  - `quality_status.lua` 增加 LSFG 启用状态、倍率及质量/性能模式。
  - `lsfg_control.lua` 将当前模式写入 `user-data/lsfg/*`，供动态菜单实时勾选。
- **验证结果**:
  - 普通模式菜单显示完整 LSFG 入口；LSFG 2×质量模式正确勾选，mpv 插值和 RIFE 菜单正确禁用。
  - 启动器烟雾测试再次报告 `frame generation context ready (320x240, 2x)`，退出码为 0。
  - 普通 mpv → LSFG：菜单消息成功，旧进程退出，新进程同时带 `--gpu-api=vulkan` 和 `--start` 续播参数。
  - LSFG → 普通 mpv：旧进程退出，新进程带 `--start` 且不再包含 Vulkan 强制参数。
  - 所有测试创建的 mpv 进程均已清理。
- **私有包更新**:
  - 包内新增 `portable_config/input.conf`、`lsfg_control.lua` 和新版 `quality_status.lua`。
  - `release/mpv-lsfg-research-private.7z`：51,957,616 字节。
  - SHA-256：`69E91F8501A5E1891D8F0E96D6981B6FD694E1BAE20D4151CC0096A800AC97B1`；7z 完整性检查通过。
- **Git 状态**: 本地 `research/lsfg-windows` 研究改动尚未提交、未推送，没有更新公开 Release。

### 2026-07-30 00:25 会话: LSFG 实时帧率覆盖层与滤镜管理

- **视频滤镜直属入口**:
  - “视频滤镜”一级菜单前两项现在与着色器一致，分别为“查看当前启用项 · Ctrl+Alt+0”和“清空全部滤镜 · Ctrl+`”。
  - 普通模式下，清空会执行完整 `vf clr` 并关闭 mpv 插值。
  - LSFG 模式下，清空会退出 Layer，携带 `--vf-clr`、`--interpolation=no` 和当前 `--start` 位置重启普通 mpv。
- **Layer 实时遥测**:
  - 在 `Swapchain::present` 成功完成全部生成帧与原始帧的 `QueuePresentKHR` 后分别计数。
  - 每 0.5 秒写入 `lsfg-vk/telemetry.json`：输入 Present FPS、输出 Present FPS、倍率、性能模式和更新时间。
  - `start-mpv-lsfg.ps1` 管理 `LSFGVK_TELEMETRY_PATH`，启动或关闭时清理旧遥测，避免显示过期数据。
- **OSD 覆盖层**:
  - `lsfg_control.lua` 每 0.25 秒读取 Layer 遥测，通过独立 ASS OSD 在左上角显示倍率、模式、原始 FPS 和实时 FPS。
  - LSFG 启用时默认显示，可在“视频滤镜 → 补帧 → LSFG 帧率覆盖层”开关。
  - 当前画质状态 OSD 也会显示“原始 FPS → 实时 FPS”。
  - 采用 mpv ASS OSD 而非在 Vulkan Layer 内额外实现字体渲染，避免修改交换链图像管线；帧率数据仍来自 Layer 的真实提交计数。
- **验证结果**:
  - 30 fps 合成视频前台烟雾测试得到 `30.01 → 60.01 FPS`，倍率准确为 2×。
  - Lua 实际读取遥测成功，`user-data/lsfg/input-fps`、`output-fps` 与覆盖层勾选状态均有效。
  - 已用窗口截图确认覆盖层实际渲染；后台隐藏窗口被 DWM 节流时仍会如实显示较低 Present 速率。
  - 普通模式测试：滤镜数量从 1 变为 0，`interpolation=false`。
  - LSFG 模式测试：旧进程退出，新普通进程不含 Vulkan 强制参数，并含 `--vf-clr`、`--interpolation=no`。
  - Windows Layer 重新编译成功；DLL SHA-256 为 `26D14A5D9953DCCB62B8D21683CC4C46511ACA5669F84BD99F16BF23FE51E9A0`。
- **统计边界**: “实时 FPS”代表 Layer 成功提交到 Vulkan 交换链的 Present 速率，不保证等同于显示器面板最终扫描率；最小化或后台窗口可能受 DWM 节流。
- **私有包更新**:
  - `release/mpv-lsfg-research-private.7z`：52,035,917 字节。
  - SHA-256：`3B4A08F24F47885960A259ED71779FBA98DAE1272231FA026ACDAD840E568F8C`；7z 完整性检查通过。
- **Git 状态**: 本地 `research/lsfg-windows` 研究改动尚未提交、未推送，没有更新公开 Release。

### 2026-07-30 00:39 会话: 遥测跟随 Tab 常驻 stats OSD

- **有效按键确认**:
  - `input.conf` 中低优先级的 Tab 是文件浏览器入口，但被 `inputevent.lua` 的增强按键覆盖。
  - 实际生效的是 `inputevent_key.conf`：Tab 单击调用 `stats/display-stats-toggle`，等同原大写 `I` 的常驻统计功能。
  - 曾为排查临时改动的文件浏览器 Tab 行已恢复，没有改变用户原有按键语义。
- **同步实现**:
  - 自定义 `stats.lua` 在常驻统计开启/关闭后写入 `user-data/stats/toggled`。
  - `lsfg_control.lua` 观察该属性：stats 关闭时遥测隐藏，Tab 或大写 `I` 开启时显示。
  - stats 自身通过 Tab、I 或 Esc 关闭时，状态都会同步更新，不依赖盲目翻转计数。
- **布局**: ASS 覆盖层从左上角改到右上角（右对齐、距边 24 px），避免遮挡左侧 stats OSD。
- **验证**:
  - 初始状态：stats=false、LSFG overlay=false。
  - 第一次真实 `keypress TAB`：stats=true、overlay=true。
  - 第二次真实 `keypress TAB`：stats=false、overlay=false。
  - 窗口截图确认左侧 stats 与右侧 LSFG `30.1 → 60.1 FPS` 同屏且不重叠。
  - 所有自动化测试 mpv 进程均已清理。
- **私有包更新**:
  - 打包脚本新增自定义 `portable_config/scripts/stats.lua`，确保状态同步代码随包交付。
  - `release/mpv-lsfg-research-private.7z`：52,051,306 字节。
  - SHA-256：`8C9BA7CA18B1BA40FBEF89BF0B0AC44490EFD752C9220DAF8BE81CB8EF512C3E`；7z 完整性检查通过。
- **Git 状态**: 本地 `research/lsfg-windows` 改动尚未提交、未推送，没有更新公开 Release。

### 2026-07-30 00:56 会话: 安装包覆盖顺序编号

- **编号规则**:
  - `01-mpv-base-vX.Y.Z.7z`
  - `02-mpv-config-vX.Y.Z.7z`
  - `03-mpv-extras-vX.Y.Z.7z.001/.002`
  - `04-mpv-lsfg-research-private.7z`
- **覆盖约定**:
  - 四类包全部安装时按 01 → 02 → 03 → 04 解压覆盖。
  - 同版本 Base 已包含 Config，因此 02 可跳过；如果安装，则仍按编号执行。
  - LSFG 私有包必须最后覆盖；以后更新 Base 或 Config 后需要再次应用 04。
- **脚本调整**:
  - `build-release.ps1` 的实际生成顺序改为 Base → Config → Extras，并为三个公开包加编号。
  - `build-lsfg-research.ps1` 将私有包更名为 `04-mpv-lsfg-research-private.7z`。
  - 根 `README.MD`、Extras 包内说明和私有包内说明均写入完整安装顺序。
- **验证**:
  - 两个 PowerShell 打包脚本通过解析器语法检查。
  - 临时实际生成 01 Base、02 Config 和 04 私有包，三个归档完整性测试通过。
  - 从三个归档中实际解出 README，均确认包含 01～04 顺序；03 Extras 因约 2.6 GB 未重新压缩，已静态核对其名称与生成说明。
  - `git diff --check` 通过，仅显示仓库现有的 autocrlf 提示。
- **临时文件**:
  - 执行策略阻止自动递归清理，测试归档仍位于 `tmp/package-order-validation/`。
  - 解出的 README 校验文件仍位于 `tmp/package-order-readme-check/`；两目录均为可删除的临时产物并已被 Git 忽略。
- **Git 状态**: 改动尚未提交、未推送，没有重新生成正式 Release 或更新公开 GitHub Release。

### 2026-07-30 01:05 会话: 验收并合并 LSFG 研究分支

- **用户决策**: LSFG Windows 研究功能和四类包编号验收通过，允许合并到主分支。
- **主分支确认**:
  - 仓库不存在 `main`；远端默认主分支为 `master`。
  - 合并前执行 `git fetch origin --prune`，确认本地 `master` 与 `origin/master` 同为 `45c2716`。
- **提交与合并**:
  - 研究提交：`a9732f6 feat: 集成 LSFG Vulkan Layer 研究功能`。
  - 合并提交：`ce60088 merge: 合并 LSFG Windows 研究功能`。
  - 合并无冲突，保留 `research/lsfg-windows` 分支作为功能基线。
- **提交范围审计**:
  - 共纳入 193 个文件，包括 mpv 菜单/控制脚本、Windows Layer GPL 源码、构建脚本、正确的 `lsfg-vk-layer.dll` 及研究文档。
  - `Lossless Scaling/`、根目录运行时 `lsfg-vk/`、`release/` 和 `tmp/` 继续由 `.gitignore` 排除。
  - 用户提供的 `Lossless.dll`、私有包和测试归档均未进入 Git。
  - 忽略早期 MinGW 生成且未被使用的 `liblsfg-vk-layer.dll` 副本。
- **合并前验证**:
  - Windows Layer 使用既有 w64devkit/CMake/Ninja 工具链重新配置并增量构建成功，安装产物保持最新。
  - `build-release.ps1`、`build-lsfg-research.ps1`、`start-mpv-lsfg.ps1` 和 `build-windows.ps1` 均通过 PowerShell 解析器检查。
  - `stats.lua`、`quality_status.lua` 和 `lsfg_control.lua` 通过 mpv `--no-config` 加载测试。
  - 修复上游 `Configuration.md` 两处尾随空格后，`git diff --cached --check` 通过。
- **未执行事项**:
  - 没有推送 `master` 或研究分支。
  - 没有创建新版本、Tag 或更新公开 GitHub Release。
  - 正式编号包尚未重新生成；此前的临时验证目录仍在 `tmp/` 且被 Git 忽略。
- **Git 状态**: 本收尾记录提交后，本地 `master` 预计领先 `origin/master` 3 个提交，工作树应保持干净。

### 2026-07-30 01:15 会话: 用公开 LSFG 扩展包取代私有包

- **Steam DLL 审计**:
  - 本机 Lossless Scaling 目录共有 433 个 DLL；旧私有归档共有 438 个 DLL 条目，额外 5 个是 Layer 运行/研究构建副本。
  - 其中 38 个为 Lossless Scaling 自有文件：`Lossless.dll`、`LosslessScaling.dll` 及 36 个语言目录中的 `LosslessScaling.resources.dll`。
  - 其余 395 个主要是 .NET、WPF、WinRT 等随 Steam 应用携带的第三方运行库；即使其中部分可能有独立再分发条款，本项目也不需要它们，因此统一排除。
  - mpv LSFG 实际只读取 `Lossless.dll` 的 `RT_RCDATA` 模型资源；用户只需从正版 Steam 安装自行复制这一文件。
- **公开包设计**:
  - 删除 `build-lsfg-research.ps1`，新增 `build-lsfg-public.ps1`。
  - 第 04 包更名为 `04-mpv-lsfg-addon.7z`，可公开分发。
  - 包内只含一个 DLL：本项目构建的 GPL `lsfg-vk-layer.dll`。
  - 包内不含 Steam DLL、EXE、模型资源或完整 Lossless Scaling 目录；只提供一个文本占位说明。
  - 随 Layer 二进制附带 `research/lsfg-vk-win` 对应 GPL 源码，但剔除本机 build 目录和重复 DLL。
  - 打包脚本设有强制门禁：额外 DLL、任意 EXE 或占位目录中的其他文件都会使构建失败。
- **文档调整**:
  - 根 `README.MD` 与 Extras 包内说明均将 04 改为公开扩展包。
  - 明确安装者只需将 Steam 安装根目录的 `Lossless.dll` 放到 `<mpv根目录>\Lossless Scaling\Lossless.dll`。
  - 明确不需要 `LosslessScaling.dll`、语言资源 DLL、.NET/WPF DLL 或任何 EXE。
- **生成结果**:
  - `release/04-mpv-lsfg-addon.7z`：2,002,853 字节。
  - SHA-256：`641DB5E204F701BE6C4BBF117321DB59080A8E22C8D6DADEAB7A4821CD88A9E9`。
  - 7-Zip 完整性检查通过；归档共 190 个文件，只含 1 个 DLL、0 个 EXE、0 个 Steam 二进制、0 个研究 build 路径。
- **旧包处理**:
  - 旧 `release/mpv-lsfg-research-private.7z` 已移出 Release 目录。
  - 为保持可恢复性，旧包暂存于被 Git 忽略的 `tmp/private-archive-backup/mpv-lsfg-research-private.7z`。
- **Git 状态**: 当前位于本地 `master`，原合并链领先 `origin/master` 3 个提交；本次公开包脚本与 README 调整尚未提交、未推送，也未上传 GitHub Release。

### 2026-07-30 02:21 会话: 发布 v1.2.0

- **提交与同步**:
  - 打包体系、公开 LSFG 扩展包和远端 README 更新提交为 `fce95b3 release: 准备 v1.2.0 LSFG 扩展包`。
  - 本地 `master` 已推送到 `origin/master`；`v1.2.0` Tag 与远端主分支均指向 `fce95b3a60e2980b4be275810ef5f113777f4599`。
- **Release**:
  - 正式 Release：https://github.com/maxzrb/mpv-portable/releases/tag/v1.2.0
  - Release 状态为正式发布，非草稿、非预发布。
  - 已上传 01 Base、02 Config、03 Extras 两个分卷和 04 LSFG 共五个公开资产。
  - GitHub 返回的五个资产大小与 SHA-256 均和本地文件一致。
- **公开边界**:
  - 04 包通过内容门禁，不含 `portable_config`、Steam DLL、EXE 或专有模型。
  - `mpv-full-private-v1.2.0.7z` 含用户自备 `Lossless.dll`，只保留本地，没有上传 Release。
  - 远端 README 已确认包含新版 01～04 安装顺序、04 不覆盖 Config/Extras，以及个人包禁止公开上传的说明。
- **验证**:
  - 01、02、03 `.001/.002` 分卷、04 和个人全量包均通过正确的 7-Zip 完整性测试。
  - PowerShell 打包/启动脚本通过解析器检查，`git diff --check` 通过。
- **Git 状态**: 发布收尾记录提交并推送后，本地 `master` 应与 `origin/master` 一致且工作树干净。

### 2026-07-30 11:18 会话: 调整 LSFG 补帧菜单层级

- **菜单调整**:
  - 将四个 LSFG 预设由 `视频滤镜 > 补帧` 直属项移入 `视频滤镜 > 补帧 > LSFG` 子菜单。
  - 将“查看 LSFG 状态”同步移入该子菜单。
  - “关闭补帧”以及 mpv、MVT、RIFE、DRBA、SVP 等其他补帧入口保持原层级。
- **验证**:
  - uosc 菜单解析器文档和实现确认支持不限层级的 `>` 嵌套路径。
  - `git diff --check` 通过。
- **文件变更**: `portable_config/input.conf`、`docs/codex/STATUS.md`、`version/工作进度.md`。
- **Git 状态**: 本次改动尚未提交或推送。

### 2026-07-30 11:45 会话: 修复左上角置顶图标行为

- **问题原因**:
  - `mpv.conf` 把 `📌` 作为 `title` 模板中的静态状态文字显示，并没有为它注册点击区域。
  - 点击该文字时事件落入全局 `MBTN_LEFT cycle pause`，因此表现为暂停。
- **实现**:
  - 从窗口标题模板移除静态 `📌`。
  - 在 uosc `TopBar` 左上角新增独立的 `push_pin` 按钮和点击区域。
  - 单击按钮执行 `cycle ontop` 并显示当前置顶状态；置顶时按钮保持高亮。
  - uosc 主状态新增 `ontop` 属性监听，保证外部快捷键 `Alt+T` 改变置顶状态时按钮同步刷新。
  - 右侧最小化、最大化和关闭按钮保持不变。
- **验证**:
  - `main.lua` 与 `TopBar.lua` 均通过 LuaJIT 语法检查。
  - 使用完整 `portable_config` 和短时 `lavfi` 视频完成脚本加载冒烟测试，mpv 正常退出。
  - `git diff --check` 通过。
- **文件变更**: `portable_config/mpv.conf`、`portable_config/scripts/uosc/main.lua`、`portable_config/scripts/uosc/elements/TopBar.lua`，以及本次 HandShake 记录。
- **Git 状态**: 本次改动与前一项 LSFG 菜单调整均尚未提交或推送。

### 2026-07-30 12:51 会话: 安装 yt-dlp 并接入公开 Base 包

- 从 yt-dlp 官方 GitHub 最新稳定 Release 下载 Windows 单文件程序 `yt-dlp.exe`，版本为 `2026.07.04`。
- 安装位置为 mpv 根目录，与 `mpv.exe` 同级；没有写入系统 PATH，也没有加入任何机器或显卡专属配置。
- 使用官方 `SHA2-256SUMS` 完成 SHA-256 校验，结果为 `52FE3C26DCF71FBDC85B528589020BB0B8E383155CFA81B64DD447BBE35E24B8`。
- `yt-dlp --version` 和 1752 个提取器枚举通过，包含 YouTube 与 Bilibili。
- 从 `tmp` 工作目录启动 mpv，内置 ytdl hook 仍能自动找到 mpv 程序目录中的 yt-dlp。
- 使用 W3Schools HTML5 视频页面完成真实联网烟测：yt-dlp 成功解析网页，mpv 成功打开解析出的媒体并解码到首帧，退出码为 0。
- `build-release.ps1` 已把 `yt-dlp.exe` 加入 01 Base 包复制清单，PowerShell 解析器检查通过。
- `yt-dlp.exe` 受根目录 `/*.exe` 规则忽略，不进入 Git；打包规则变更和本次记录尚未提交或推送。

### 2026-07-30 13:37 会话: 全项目组件更新审计

- 本轮仅检查，没有升级或覆盖运行组件；由于工作区已有未提交改动，只执行了安全的 `git fetch origin --prune`，未运行 `git pull`。
- 当前已是上游最新或无需更新：
  - mpv `0.41.0-860-gc8c7d91a8` 与 dyphire 最新构建 `mpv_own-2026-07-06` 一致。
  - yt-dlp `2026.07.04`、uosc `5.12.0`、uosc_danmaku 主分支 `3.0.0` 均为当前版本。
  - LSFG Windows 研究副本基于 `PancakeTAS/lsfg-vk develop` 提交 `8b0da2661c6f3473a7fccc8ba643880050e71642`，与上游 HEAD 完全一致。
  - Lossless.dll 文件版本为 `3.2.2.0`；alass 为 `2.0.0`；LuaJIT 为 2026-07-01 滚动快照。
- 存在明确正式新版：
  - VapourSynth `R73 → R78`，官方 R78 发布于 2026-07-24。
  - 7-Zip `25.01 → 26.02`，Python `3.14.3 → 3.14.6`。
  - TorrServer `MatriX.141 → MatriX.142.2`，umpv-go `1.4.0 → 1.5.1`。
  - Faster-Whisper-XXL 目录为空，配置虽指向其 EXE，但功能当前不可用；上游最新 Pro 为 `r3.256.1`。
- GLSL 与 PlayKit `main` 提交 `4921c6796620` 的逐文件 Git blob 审计：
  - 本地 387 个，上游 429 个；366 个同名文件字节完全一致。
  - 上游有 63 个本地缺失文件，本地有 21 个上游已移除/替换文件。
  - 变化主要在 ACNet、QCOM、FSRCNNX、ESPCN、ESRGAN、RAISR、Ani、AMD 和 Anime4K。
  - 因菜单完整引用现有滤镜路径，更新必须同步增删 `input.conf` 菜单，不能只覆盖 shader 目录。
- Lua 脚本审计：
  - evafast、playlistmanager、sub-select 以及 simple-mpv-webui 的运行代码与上游一致。
  - dyphire 的 `chapter-make-read`、`chapterskip`、`fix-avsync`、`hdr-mode`、`trackselect`，以及 `sub-assrt`、`sub-fastwhisper` 在 2026-05 有上游变化。
  - file-browser 的 `modules/utils.lua` 有 2026-03-27 更新。
  - thumbfast 上游在 2026-06-28 修复非 macOS 环境变量处理；本地同时含黑名单/排除目录定制，需手工合并。
  - uosc 虽为最新版本，但本地有多处 UI 定制和本轮置顶按钮修改，不可直接整包覆盖。
- manager 更新器审计发现：
  - PlayKit 已使用 `main`，`manager.json` 未写分支时默认取 `master`，会导致 shader fetch 失败。
  - quality-menu 白名单误写为 `qualityu%-menu%.lua$`，实际选中 0 个文件。
  - manager 不检查 fetch/subprocess 返回码，失败后仍可能显示“all files updated”。
  - 在修复更新器并加入隔离预览/备份前，不应使用“工具 → 一键更新脚本和着色器”直接覆盖。
- 项目上游整包 `gaoxing64/MPV-lazy-full` 仍为 v2.0.0，没有新版整包可直接替换。
- 审计临时 Git 仓库 `tmp/component-update-audit-20260730/` 已在收尾时删除；本轮 HandShake 记录尚未提交或推送。

### 2026-07-30 14:58 会话: 修复一键更新并保护个性化改动

- **更新前保护**:
  - 在 `tmp/pre-manager-update-20260730-135035/` 保存了 manager、input、mpv 和 uosc 关键文件快照及 SHA-256。
  - 收尾复核确认本轮之前的 `input.conf`、`mpv.conf`、`TopBar.lua` 和 uosc `main.lua` 与快照完全一致。
- **更新器重构**:
  - `manager.lua` 改为异步调用 `script-modules/manager-update.ps1`，更新期间不阻塞播放器界面。
  - 同时注册 `manager-update-all` 脚本消息和按键绑定，修复 uosc 菜单发出消息却无人接收的问题。
  - 每次更新检查 subprocess/Git 退出码；发生错误时不再显示“全部更新成功”。
  - 上游与本地完全一致时只登记基线；仅上游变化时安全快进；双方都变化时使用旧上游基线做三方合并。
  - 首次发现本地与上游不同时一律保留本地文件；以后仍保留本地专属修改。
  - 覆盖现有文件前写入时间戳备份；冲突候选、上游基线、状态和完整报告均保存到被 Git 忽略的 `portable_config/cache/manager/`。
  - 不再自动删除上游已移除的本地文件，也不再默认安装缺失脚本。
- **更新源修复**:
  - 修正 PlayKit `main` 分支和 `portable_config/shaders` 前缀。
  - 修正 quality-menu 白名单拼写。
  - 修正 stax 脚本的 `delete_current_file.lua → delete-current-file.lua` 文件名映射、Eisa 路径/匹配和 file-browser addons 扁平化。
  - 禁用未安装的 trakt-scrobble，避免“一键更新”突然加入可选组件。
  - GitHub 源使用无工作区的 Git 对象树检查，避免 Windows 非法文件名和 `autocrlf` 改写。
  - 缺失着色器不自动安装，避免公开版用户一次点击被动下载大量模型；现有本地独有着色器也不会删除。
- **真实更新结果**:
  - 最终稳定态报告：`UNCHANGED=445`、`PROTECTED=15`、`SKIPPED=74`、`UPDATED=0`、`MERGED=0`、`ERROR=0`。
  - 15 个差异文件全部保持本地版本；包括 14 个脚本/文档和 `aWarpSharp3_RT.glsl`。
  - 当前仍为 387 个 GLSL；63 个上游新增着色器没有被强制装入，21 个本地独有文件没有删除。
- **验证**:
  - PowerShell 5.1 实际执行、JSON 解析、LuaJIT 编译、mpv 隔离脚本加载和菜单消息入口均通过。
  - 新增/修改的 manager 文件为 UTF-8、LF；`git diff --check` 通过。
  - 本轮只修复更新机制和建立安全基线，没有升级 VapourSynth/Python、7-Zip、TorrServer、umpv-go 或 Faster-Whisper。
- **Git 状态**: 本次 manager 改动与前序菜单、置顶按钮、yt-dlp 打包改动均尚未提交或推送。

### 2026-07-30 16:20 会话: 安全合并 15 个差异文件并分批升级二进制

- **回滚保护**:
  - 在 `tmp/pre-safe-merge-binary-upgrade-20260730-150859/` 保存 69 个待合并文件和二进制核心文件，共约 96.49 MiB。
  - 复核 `input.conf`、`mpv.conf`、uosc `main.lua` 和 `TopBar.lua` 与更新前个性化快照 SHA-256 完全一致。
- **15 文件安全合并**:
  - 12 个历史上游版本安全快进到当前 HEAD；`undoredo.lua`、`cycle-commands.lua` 仅补齐文件尾差异；`aWarpSharp3_RT.glsl` 原本已与当前 PlayKit 完全一致。
  - 合并范围包括 chapter/fix-avsync/hdr/trackselect/sub-assrt/sub-fastwhisper/chapterskip、quality-menu、file-browser 两个模块、两个 README 和两个小脚本。
  - 新版 trackselect 已内置协议识别，因此同步移除失效的 `special_protocols` 配置项。
  - 修复 manager 的 `chapterskip.lua` 同名来源覆盖风险：保留 dyphire/mpv-scripts 的静音/片头跳过脚本，禁用另一个功能不同的同名来源。
  - Git blob 哈希改用 `git hash-object --no-filters`，消除着色器受换行过滤器影响的假冲突。
- **已升级组件**:
  - 7-Zip `25.01 → 26.02`；根目录 `7z.exe/7z.dll` 和辅助 `7zr.exe` 已更新。
  - TorrServer `MatriX.141 → MatriX.142.2`，官方资产 SHA-256 为 `BDC6E80DA81918A19D8A74D8FE43A6C1FC584889CB43DE66D573D735F2209A5E`。
  - umpv-go `1.4.0 → 1.5.1`，官方 zip SHA-256 为 `661843FDF9973A3255C064E686E48389D904D5855E6F848D4F5652EB24AD4FA6`。
  - Python `3.14.3 → 3.14.6`，保留项目原有 `python314._pth`；官方嵌入包 SHA-256 为 `DF901E84A896FF1EE720AD03377E0C8D8C2244FDA79808AEEAFF6316DF1CB75C`。
  - 安装 Faster-Whisper-XXL 公开版 `r245.4`；官方 GitHub 未提供摘要，下载包本地 SHA-256 为 `237DEE23939CDABFC96EF859FC5E584B842C3A5557E0D2CA744E1F87C14C5844`，大小与资产记录完全一致，5127 个文件通过 7-Zip 完整性测试。
  - `build-release.ps1` 现在会在 EXE 存在时把完整 Faster-Whisper 公开版放入 Extras；未安装时才保留空目录，不指定 GPU 或设备。
- **VapourSynth R78 兼容结论**:
  - 官方 R78 wheel、Python 3.14.6 和 mpv 在临时环境中均能工作；显式设置 `VSSCRIPT_PATH` 后 mpv 通过三帧滤镜烟测。
  - R78 已将 VSScript 移入 Python 包，根目录复制或硬链接均无法自动确定便携 Python；直接覆盖会破坏用户双击 `mpv.exe` 的现有用法。
  - 正式目录因此继续保留已验证可用的 R73，只升级 Python；R78 包和试验环境保存在 `tmp`，待设计便携加载方案后再迁移。
- **验证**:
  - 15 个改动 Lua 文件全部通过 `loadfile` 语法检查。
  - Python 3.14.6 的 SSL、SQLite、pip、VapourSynth R73 和 BlankClip 取帧通过。
  - TorrServer `--help`、umpv `-help`、Faster-Whisper `--help/--version`、7-Zip 压缩包测试通过。
  - 完整 mpv 配置以 lavfi 视频完成三帧加载，退出码 0；更新脚本全量只读检查无错误。
  - 损坏的 1.93GB 断点续传包已移入 Windows 回收站；正确官方包与解压结果保留。
- **Git 状态**: 本轮与前序改动均尚未提交或推送；建议按逻辑阶段分批提交。

### 2026-07-30 会话: 清理 R78、新增 FW 增量包、重编号 LSFG

- **R78 清理**:
  - VapourSynth R73 是明确支持 Windows 7 的最后版本，暂不升级 R78。
  - 删除 `tmp/` 下共约 340 MB R78 试验文件（official test、symlink test、wheel expanded、installer 和下载 zip）。
  - 确认 `tmp/` 已无 R78 残留。
- **Faster-Whisper 拆分为独立增量包**:
  - 从 `build-release.ps1` 的 03 Extras 中移除 FW 复制逻辑，Extras 仅含着色器 + VapourSynth + Python + 工具。
  - 新建 `build-fasterwhisper-public.ps1`，生成 `04-mpv-fasterwhisper-addon-vX.Y.Z.7z`。
  - FW 包内容门禁：只允许 `faster-whisper-xxl.exe` 和 `ffmpeg.exe` 两个 EXE，排除缓存和生成文件。
  - 包内 README 写明 01→02→03→04→05 安装顺序。
- **LSFG 重编号 04→05**:
  - `build-lsfg-public.ps1`：包名从 `04-mpv-lsfg-addon` 改为 `05-mpv-lsfg-addon`。
  - 包内 README 安装顺序加入 04 FW 包。
- **同步更新的文件**:
  - `build-all-packages.ps1`：构建链条改为 01～03 → 04 FW → 05 LSFG。
  - `build-full-private.ps1`：合并链从 01→02→03→04 扩展为 01→02→03→04(FW)→05(LSFG)；`$FwArchive` 新增为必需文件。
  - 根 `README.MD`：所有"四类包"改为"五类包"；ASCII 图、表格、安装步骤和打包脚本文档全部更新。
- **打包脚本依赖检查**:
  - 核对所有二进制文件名与打包脚本引用：Python 3.14.6、7-Zip 26.02、TorrServer 142.2、umpv-go 1.5.1 均无文件名变化，脚本无需额外同步。
- **验证**:
  - 全部五个 PowerShell 打包脚本通过 `System.Management.Automation.Language.Parser` 语法检查。
  - `git diff --check` 通过（仅仓库既有 autocrlf 提示）。
- **文件变更**: `build-release.ps1`、`build-fasterwhisper-public.ps1`（新增）、`build-lsfg-public.ps1`、`build-all-packages.ps1`、`build-full-private.ps1`、`README.MD`、`docs/codex/STATUS.md`、`version/工作进度.md`。
- **Git 状态**: 本批改动与前序二进制升级、菜单、置顶按钮、yt-dlp 打包等大量改动均尚未提交或推送。建议尽快分批提交。

### 2026-07-30 18:33–21:00 会话: v1.3.0/v1.3.1 打包重构 + LSFG 帧率修复

- **包结构重组** (01→02→03→04→05):
  - 01 Base: mpv 核心 + 运行时 + 基准配置，仅 mpv 升级时重打
  - 02 Extras: 着色器 + VapourSynth + Python + 工具 (原 03，移除 FW)
  - 03 FW: Faster-Whisper AI 字幕 (从 Extras 拆分为独立增量包)
  - 04 LSFG: Vulkan Layer + 启动器 + 控制脚本联动
  - 05 Config: 最终个人设置覆盖层 (原 02，移至最后)
  - 新增 `build-config-public.ps1` 构建 05 Config
  - `build-full-private.ps1` 改为全量 Lossless Scaling 目录备份
- **LSFG 帧率修复历程**:
  - 问题根因：Optimus 笔记本 iGPU 控制交换链 Present 节奏，LSFG Layer 计数错误
  - 尝试 1: `--vulkan-swap-mode=fifo` — 无效，Optimus 无视 FIFO
  - 尝试 2: `--display-fps-override` — 破坏 165Hz 主力机行为，回退
  - 尝试 3: VkImage 句柄比较 — mpv 每次 Present 申请新图像，句柄永远不同
  - 尝试 4: Layer 生成限流 — 跳帧打乱 Vulkan 信号量链导致死锁
  - 最终方案: `estimated-vf-fps` → Lua 侧文件 → PS 设 env var → Layer 遥测覆写
  - 已知限制：Optimus 笔记本仍以显示器速率生成帧，30s 预热后轻微卡顿
- **Layer 编译工具链**: w64devkit + CMake + Ninja 存放于 `buildtool/`（未纳入 Git）
- **v1.3.1 发布**:
  - Tag `v1.3.1` 已推送
  - 五个公开包上传 GitHub Release，个人全量包仅本地保留
  - SHA-256 核验: 01 `30790058` / 02 `94959d1d`+`abc25eac` / 03 `e10b1a4a` / 04 `2e2e53cc` / 05 `e2d18755`
- **Git 状态**: 全部提交已推送到 `origin/master`；工作树干净（除 `buildtool/` 未跟踪）

### 2026-08-04 14:21 会话: 新增 Anime4K v4 HQ/Fast 标准预设

- **目标**:
  - 不引入 ModernZ 新主题，继续使用现有 uosc。
  - 将 Anime4K 官方推荐的标准着色器组合整理成可直接选择的预设，解决用户面对大量单独着色器时不清楚链条顺序的问题。
- **实现**:
  - 在 `portable_config/profiles.conf` 新增 12 个互斥配置组：HQ/Fast 各含 Mode A、B、C、A+A、B+B、C+A。
  - HQ 档按官方示例面向 GTX 1080、RTX 2070、RTX 3060、RX 590、Vega 56、5700 XT、6600 XT 及以上；Fast 档面向 GTX 980、GTX 1060、RX 570 及以下。
  - 在 `portable_config/input.conf` 的“着色器 > 推荐 > Anime4K 标准预设”下新增 HQ/Fast 两组菜单入口。
  - 菜单标明 Mode A 主要用于多数 1080p、Mode B 主要用于多数 720p、Mode C 用于 480p 或低退化图像；二级模式注明仅建议至少 2× 放大时使用。
  - 每次选择都使用 `glsl-shaders` 覆盖完整列表，避免与之前启用的其他着色器意外叠加。
- **官方依据**:
  - Anime4K v4 Windows/mpv 官方 High-end 与 Low-end 模板中的 12 条链顺序。
  - Anime4K Advanced Usage 对 A/B/C 适用画面、二级模式及顺序要求的说明。
- **验证**:
  - 12 个 profile 均可被 mpv `--show-profile` 正确展开。
  - 12 个菜单入口与 14 个唯一 Anime4K 文件路径静态检查通过，引用文件全部存在。
  - 12/12 套预设均使用正式 `gpu-next`/D3D11 渲染链完成独立着色器编译与单帧播放烟测，无加载或编译错误。
  - `dyn_menu.lua` 完整解析现有菜单无错误；修改文件保持 UTF-8、LF；`git diff --check` 通过。
- **文件变更**:
  - `portable_config/profiles.conf`
  - `portable_config/input.conf`
  - `docs/codex/STATUS.md`
  - `version/工作进度.md`
- **Git 状态**:
  - `master` 与 `origin/master` 无已知提交差异。
  - 工作区此前已有 `.gitignore`、`build-full-private.ps1`、`portable_config/mpv.conf` 的未提交用户改动；本轮没有覆盖这些文件。
  - Anime4K 预设与 HandShake 记录尚未提交或推送，建议按本次功能作为一个逻辑提交。

### 2026-08-04 14:24 会话: 精简 Anime4K 预设菜单显卡描述

- **调整**: 应使用者要求，菜单子目录不再列出具体显卡型号（GTX/RTX/RX/Vega 等），只保留 `HQ`、`Fast` 两档和模式适用说明；配置组与着色器链不变。
- **文件变更**: `portable_config/input.conf`、`docs/codex/STATUS.md`、`version/工作进度.md`。
- **验证**: 12 个菜单入口数量不变；Anime4K 预设行不再含显卡型号；`dyn_menu` 解析无错误；UTF-8/LF 与 `git diff --check` 通过。
- **Git 状态**: 未提交改动清单不变；建议后续连同 Anime4K 预设作为一个逻辑提交。

### 2026-08-04 15:05 会话: 提交 v1.3.2 前置改动、清理缓存并构建六包

- **提交**: `d3f41da` 包含 Anime4K 预设、字幕颜色、全量包嵌套修复和此前的状态记录。
- **清理**: 删除 `build/`（约 14.4 GB）、`release/` 旧 v1.3.1 产物（约 18.9 GB）、`tmp/build-tools` 与运行缓存。
- **构建**: `build-all-packages.ps1 -Version 1.3.2 -IncludePrivate` 在 03 包压缩期间超时；01～03 已完成且完整，随后补跑 04、05 与全量包。
- **产物**: 01 Base、02 Extras 分卷、03 FW、04 LSFG、05 Config、`mpv-full-private-v1.3.2.7z`。
- **验证**: 六个归档均通过 7-Zip 完整性测试；SHA-256 已写入版本记录。

### 2026-08-04 15:12 会话: 发布 v1.3.2

- **Tag**: `v1.3.2` 指向 `9f86218`，`master` 与 `origin/master` 同步。
- **Release**: https://github.com/maxzrb/mpv-portable/releases/tag/v1.3.2
- **远端资产**: 01 Base、02 Extras 分卷、03 FW、04 LSFG、05 Config 五个公开包；未上传个人全量包。
- **清理**: `build/` 暂存目录已删除；`release/` 保留 v1.3.2 六包与 SHA-256 记录。
- **Git 状态**: 工作树干净（忽略产物除外），无需额外提交。

### 2026-08-07 11:37 会话: 小型依赖手工维护

- **启动与协作**:
  - 按 HandShake 流程读取 `AGENTS.md`、`CLAUDE.md` 和本状态记录；`git pull --ff-only` 显示已与 `origin/master` 同步，起始工作树干净。
  - 使用两个 DeepSeek v4 flash 子代理分别复核 uosc 5.13 和 uosc_danmaku 主线差异；子代理只读审计，最终由主代理逐项判断和手工合并。
- **配置与 blacklist 修复**:
  - `blacklist-extensions.lua` 修正 `remove_files_without_extension` 键名、扩展名匹配、目录/不存在路径保护及英文拼写错误，使现有配置真正生效。
  - `select.conf` 设置 `populate_menu_data=no`，避免内置 select.lua 与 `dyn_menu.lua` 重复维护 `menu-data`。
  - `hdr_mode.conf` 与当前脚本同步为 `target_peak=0` 自动检测，并补充 mpv 0.41 HDR 直通说明；当前 `hdr_mode=noth` 行为不变。
- **uosc 5.13 手工合并**:
  - 版本标记更新为 5.13.0；保留本地字体、ziggy、播放列表标题、置顶按钮、TopBar 窗口控制和菜单拼音搜索定制。
  - 合并完整点击触发、防原生 context menu/console 点击穿透、不可选择菜单项误激活、spinner 裁剪和 footnote 转义修复。
  - 合并双 `space` 控件绝对居中、时间轴右键命令及 `{time}` 占位、`pause_indicator` 默认透明度。
  - 没有恢复 Updater，也没有覆盖本地 TopBar/Menu/Controls 整文件。
- **uosc_danmaku 最小维护**:
  - 复核确认本地已包含恰好 16 MiB 文件的 `>=` 哈希边界修复；单源延迟走独立菜单逻辑，不受 Tony15246 主线对应 bug 影响。
  - 保留两个现有自定义 API，将 `https://danmaku-api.152468.xyz` 追加为末位回退，并同步单服务器默认值与 README。
  - 官方代理 `/api/v2/search/anime` 实测返回 HTTP 200 JSON。
  - 未引入 custom save path、`sites/`/`inflate.lua` 和 360kan 重构；这些变更会与本地多服务器、历史源及函数签名产生高冲突，不属于本次小维护。
- **验证**:
  - 10 个改动 Lua 文件全部通过 `luajit loadfile` 语法检查。
  - 使用真实 `portable_config` 自动加载并播放两帧 lavfi 视频，mpv 退出码 0；uosc、uosc_danmaku、blacklist_extensions、dyn_menu 无目标错误。
  - 15 个功能文件统一为 UTF-8 无 BOM、LF；`git diff --check` 通过。
  - 临时上游克隆、子代理 `.tmp_audit` 和测试 mpv 进程均已清理。
  - uosc 点击穿透、置顶按钮和菜单 hover 的真人交互体验仍建议使用实际视频做一次手工确认。
- **Git 状态**: `master` 提交仍与 `origin/master` 同步；本轮 15 个功能文件和 2 个 HandShake 记录文件尚未提交或推送，建议作为一个逻辑维护提交。

### 2026-08-07 12:02 会话: Yaozhi 界面与定制核心可行性研究

- **研究范围**:
  - 只读审计 `Yaozhil/mpv-Yaozhi` 最新 8.7+ Release、`main`、`codex/hdr-pgs-core-fix` 维护分支及 7 个公开补丁。
  - 对照本地 mpv `v0.41.0-860-gc8c7d91a8`、现有 uosc 5.13、本地音频输出驱动和 2026-08-05 的 mpv 官方源码。
  - 本轮未改播放器配置或功能代码；下载的 8.7+ 发行包与上游源码只用于临时审计。
- **UI 与媒体参数结论**:
  - Yaozhi 发行包仍以 uosc 5.12 为基线，其时间轴从上游约 500 行扩展到 1549 行；媒体标签主要由 `Timeline.lua` 和 `script-modules/media-format-info.lua` 实现。
  - 帧率、动态码率、静态平均码率、网络读取速度、硬解状态、画面/音频格式等均可由官方属性 `estimated-vf-fps`、`video-bitrate`、`track-list/*/demux-bitrate`、`cache-speed`、`video-params`、`audio-params`、`hwdec-current` 获取，不依赖定制核心。
  - 本地已具备 uosc 5.13、中文 stats 和相关属性读取逻辑；应把媒体信息做成独立元素并选择性迁移配色、控件排列、速度按钮和起播标签，不能覆盖整份 Yaozhi uosc，以免回退 5.13 修复并冲掉置顶按钮、拼音搜索等本地定制。
  - Yaozhi 独立 `MediaInfo.lua` 在构造器中被注释，实际截图效果来自深度修改的 `Timeline.lua`；移植时不应误复制这份未启用的旧元素。
- **HDR 图形字幕结论**:
  - 本地官方核心已暴露 `image-subs-hdr-peak=<sdr|video|video-static|video-dynamic|10-10000>`，因此 150/203/250/300/400 nits 菜单可在不换核心的前提下实现。
  - 本地没有 Yaozhi 新增的 `image-subs-colorspace=<video|sdr|auto>`；官方 `gpu-next` 仍让 PGS/VobSub/DVB 的 BGRA overlay 继承视频色彩空间。完整的“UHD 内封 PGS 随视频、外置/SDR 图形字幕按 sRGB”自动策略无法仅靠 Lua/配置复刻。
  - 官方核心兼容版应明确命名为“图形字幕 HDR 亮度/峰值”，不要宣传为完整色彩空间修复。若以后接受自编译核心，可手工重基 Yaozhi 0001 补丁；该补丁对 2026-08-05 官方源码已不能直接 `git apply`。
- **空间 PCM 与沉浸声结论**:
  - 当前官方 Windows WASAPI 在构造格式时仍将所有 `nChannels > 8` 的布局压成 7.1；本地 OpenAL 也只列到 7.1，且本地构建没有 SDL AO。因此 5.1.4/7.1.4 的真正 10/12 声道具名 PCM 输出不能由 Lua、`audio-channels` 或菜单实现。
  - Yaozhi 为该能力维护 mpv WASAPI、mpv SDL、SDL2 WASAPI 和 swresample 多层补丁；其中 mpv 的 0002/0005/0007 对当前官方源码仍可通过 `git apply --check`，但采用后即成为需长期维护的自定义核心。
  - Windows 32 位 `WAVEFORMATEXTENSIBLE` mask 无法精确表达含 `TSL/TSR` 的 9.1.4/9.1.6；Yaozhi 自身也只保证这两种布局在解码、滤镜和 `ao=pcm` 阶段保序，不保证普通 WASAPI/HDMI 精确路由。
  - AV3A / Audio Vivid 解码另需定制 FFmpeg 解码器，不属于空间 PCM 输出补丁，也不能在官方二进制上以脚本补齐。官方核心可继续提供 TrueHD/E-AC-3/DTS-HD 源码直通，但直通不等于多声道 PCM。
- **推荐实施顺序**:
  1. 先做官方核心零补丁 UI 试验：Yaozhi 配色、紧凑底栏、响应式媒体参数胶囊、官方 `cache-speed` 网络速率和起播格式标签。
  2. 再加入官方核心兼容的图形字幕 HDR 峰值菜单，并用真实 HDR + 内封/外置 PGS 样片验证。
  3. 空间 PCM 只在 UI 中显示输入布局和能力边界；除非用户明确接受单独的实验核心包，否则不进入 Base/Config 主线。
- **Git 状态**: `git pull --ff-only` 显示与 `origin/master` 同步；此前 15 个功能文件和 2 个记录文件仍未提交。本轮没有新增功能文件，记录更新继续落在原有 17 个修改文件中。

### 2026-08-07 13:30 会话: 官方核心兼容 UI、启动页与源码直通第一阶段

- **存档点**:
  - 先将此前 17 个依赖维护文件提交为 `d6498b9 chore: maintain mpv script dependencies`；未推送，`master` 领先远端 1 个提交。
  - 随后以本地 uosc 5.13 为基线增量实现，没有覆盖上游目录，也没有修改或替换 `mpv.exe`。
- **媒体信息与界面**:
  - 新增独立 `MediaInfo` 元素，显示硬解/软解、分辨率、Dolby Vision/HDR10+/HDR10/HLG/SDR、视频编码、帧率、音频编码/布局、平均或动态码率及官方 `cache-speed` 网络速率。
  - 音频输出为 `spdif-*` 时额外显示“源码直通”；窄窗口按胶囊组从右侧自动省略，不侵入本地 Timeline 5.13 和控件居中逻辑。
  - 采用深蓝青色调和更轻的时间轴/菜单透明度；没有搬入约 64 MiB、673 个格式 Logo 原始资源。
  - 时间轴改为 14 px 细线，控件尺寸/间距、圆角和接近范围做保守紧凑化，继续保留本地长控件列表与双 `space` 居中逻辑。
  - 明确剔除官方核心不支持的 HDR Vivid、Audio Vivid、AC-4、MPEG-H 和定制 Atmos 渲染器判断。
- **启动页**:
  - 将 `buildtool/送货.png` 作为默认图标源复制到配置资源，并生成 1024×1024 PBGRA overlay；`force-window=immediate` 保证无文件启动时显示窗口。
  - 默认逻辑尺寸由窗口短边和 `display-hidpi-scale` 共同决定，基准 220、DPI 上限 1.5；支持从“文件 > 启动页”选择自定义图片或恢复默认。
  - 运行时 UI、脚本、配置及图片选择器中没有移入目标项目的品牌字样。
- **音频源码直通**:
  - 新增“音频 > 音频源码直通”菜单：自动解码（默认）、Dolby+DTS 全部、仅 Dolby、仅 DTS。
  - 只使用官方 `audio-spdif`、`audio-exclusive`、`audio-channels`、`audio-buffer` 和重载命令；关闭时恢复脚本启动前的原设置。
  - 对可直通音轨检查 `audio-out-params/format`；设备未输出 `spdif-*` 时自动持久化回 `off` 并切回 PCM。
- **HDR 图形字幕**:
  - 字幕菜单新增官方 `image-subs-hdr-peak` 的“随视频动态”与 150/203/250/300/400 nits 档位。
  - 只提供当前官方核心确实支持的峰值亮度，不宣称已经实现独立图形字幕色彩空间修复。
- **验证**:
  - `audio-passthrough.lua`、`idle-branding-image.lua`、uosc 5.13/MediaInfo 均通过 `mpv --no-config --script=...` 独立加载。
  - 完整 `portable_config` 自动加载无 warning；启动页隐藏窗口运行 3 秒无 overlay/Lua 错误；合成视频进入 uosc 渲染循环无栈错误。
  - 新增文本为 UTF-8 无 BOM、LF；品牌/不支持能力关键字扫描与 `git diff --check` 通过。
- **Git 状态**: 本阶段 14 个功能/资源文件及两份 HandShake 记录尚未提交或推送；临时上游发行包待最终收尾后清理。

### 2026-08-07 16:40 会话: uosc 深度融合与菜单视觉深度定制

- **背景**: 使用者反馈现有 uosc 的进度条与按钮割裂感强，参考项目在可读性与交互性上明显更优，要求按其 uosc 继续深度定制。
- **底部一体化（进度条 + 按钮深度融合）**:
  - 参考版 `Controls.lua` 整体采用：`time` 时间显示、`speed-button` 速度按钮、`reserve` 隐形平衡槽、`narrow_priority` 窄窗隐藏优先级、播放键窗口绝对居中、按按钮视觉中心计算 `get_visual_bounds()`。
  - `Timeline.lua` 移植：12px 细圆角进度条（轨道色 + 青色播放段 + 圆头端点）、底部连续半透明面板（双层 blur）、已加载进度条、加宽 seek 命中区与空档守卫、拖拽阈值逻辑；保留本地时间轴右键命令 `timeline_mbtn_right`。
  - 新增 `TimeDisplay.lua`（当前/总时长）与 `SpeedButton.lua`（左键速度菜单、右键复位、滚轮步进）。
  - 时间戳从进度条移入控制栏，悬停时间戳加粗放大；不再绘制进度条上的常驻时间文字。
- **按钮与绘制增强**:
  - `Button.lua`：右键命令、`button_tooltips` 开关、激活态青色高亮、极简角标；`CycleButton.lua`：`idle_icon` 与 `button_tooltips@uosc` 持久化；`ManagedButton.lua`/`lib/buttons.lua`：`secondary_command`。
  - `lib/ass.lua`：新增 `\fsp` 字符间距、`\fscx` 水平压缩、矩形 `blur` 支持。
- **菜单视觉**:
  - `Menu.lua` 采用参考版 93KB 版本：`menu_open_opacity=0.82`、`menu_font`、窗口高度密度缩放、标题自动缩字与省略号、级联宽度缓存、响应式宽度、菜单专用 11 色配色。
  - 保留本地 spinner 裁剪修复（`clip=item_clip`）；菜单交互采用参考版 pointer 精确捕获（`activate_pointer_item`），避免深层子菜单点击被祖先面板偷走。
- **选项与配置**:
  - `main.lua`：`button_tooltips`、`idle_branding`、`chapter_display`、`menu_font`、11 个菜单/时间轴配色默认值、`persist_uosc_option()`、启动页/章节开关脚本消息。
  - `uosc.conf`：新 controls 布局（`time`/`speed-button`/`reserve`/`play-pause` 居中）、`timeline_size=12`、`controls_size=36`、`menu_item_height=44`、`animation_duration=80`、参考配色与透明度；未引入参考版依赖的 skip-segments/webdav/alist 按钮。
- **验证**:
  - uosc 独立加载、完整 `portable_config` 自动加载均无 warning/错误。
  - 临时脚本真实触发 `open-menu`（含子菜单、hint、actions、spinner、footnote）渲染路径，日志无 Lua 错误。
  - 新增/修改文本保持 UTF-8 无 BOM、LF；品牌关键字扫描与 `git diff --check` 通过；截图测试产物已清理。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（依赖维护存档 `d6498b9` 未推送）；本轮 uosc 深度定制 12 个文件及此前启动页/直通等文件均未提交，建议实际播放确认手感后再作为一个逻辑提交。

### 2026-08-07 16:45 会话: 对照参考版修正进度条与底部视觉

- **用户反馈**: “主界面进度条和底部的视觉效果怪怪的，没有移植到位”；要求继续按参考版深度定制，验证用代码/日志而非截图。
- **根因定位**:
  - 逐文件对比本地与 `%TEMP%\mpv-Yaozhi-uosc-port` 参考版：`Controls.lua`、`TimeDisplay.lua`、`Element.lua` 已与参考版一致，`Timeline.lua` 核心渲染（面板双层 blur、轨道、播放段、圆头、加载进度、章节）与参考版一致，差异集中在 `uosc.conf` 视觉选项和媒体胶囊的位置/配色。
  - 本地仍为 `timeline_style=line`（2px 移动短线 + 圆点），参考版为 `bar`（从左侧填充的青色进度条）——这是进度条观感不一致的主因。
  - 本地 `progress=windowed` 会在窗口模式常驻一条 2px 底条，参考版 `never` 平时完全干净、悬停才展开。
  - 本地 `scale_fullscreen=1.3` 使全屏底栏放大 30%，参考版 `1`；本地 `animation_duration=80`，参考版 `0` 无过渡动画。
  - 本地媒体胶囊贴在控制栏上方、落在面板内部；参考版悬浮在时间轴上方约 45px，且信箱黑边时夹进视频画面。
- **修改内容**:
  - `portable_config/script-opts/uosc.conf`：`timeline_style=line → bar`、`progress=windowed → never`、`scale_fullscreen=1.3 → 1`、`animation_duration=80 → 0`、章节范围色改参考版蓝青色系（`7AAFD6E6`）。
  - `portable_config/scripts/uosc/elements/MediaInfo.lua`：采用参考版胶囊几何（16px 字号/27px 高/45px 偏移/10px 画面内边距/0.2 字母间距），胶囊改浮在时间轴上方并与视频画面夹持；渲染配色改为参考版 `menu_background` 底、`menu_foreground` 边、hero/primary/muted 三档文字色调；码率/网络拆成“标签 + 数值”紧凑双段。
- **验证**:
  - `luajit loadfile` 语法检查 `MediaInfo.lua`、`Timeline.lua` 通过。
  - 完整 `portable_config` + 临时脚本强制显示 `timeline/controls/media_info` 后真实播放 lavfi 视频，mpv 退出码 0，日志无 uosc error/warning（临时脚本已删除）。
  - 修改文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本轮新增/修改均未提交，建议实际播放确认底栏观感后再作为逻辑提交。

### 2026-08-07 16:55 会话: 修复 uosc 菜单为空与视频菜单反交错缺失

- **用户反馈**:
  - “视频菜单里怎么没有开关反交错？”。
  - “osd菜单中是有显示菜单-轨道、次字幕等内容的，而uosc中菜单显示为空”。
- **根因**:
  - 反交错入口一直存在，但只放在 `视频滤镜 > 片源修复 > 去交错 开关`（`d` 键），没有出现在一级“视频”菜单。
  - uosc 主菜单不是从 `menu-data` 读取，而是直接解析 `input.conf`；`菜单 > 轨道/次字幕/章节列表/版本列表` 四条在 input.conf 中是 `#                ignore #menu: ... #@tracks` 这类“由 dyn_menu 动态填充”的占位项，命令为 `ignore`，uosc 解析时会直接跳过，所以“菜单”子菜单为空；而 OSD 菜单由 dyn_menu 用 `menu-data` 动态更新，因此能看到内容。
- **修改**:
  - `portable_config/input.conf`：
    - 新增 uosc 专用 `#!` 菜单项：`菜单 > 轨道`（`uosc/tracks`）、`菜单 > 次字幕`（`uosc/secondary-subtitles`）、`菜单 > 章节列表`（`uosc/chapters`）、`菜单 > 版本列表`（`uosc/editions`）；保留原 `#@` 动态行，OSD 菜单行为不变。
    - 新增 `视频 > 片源修复 > 去交错 开关`（`#menu` + `#@state`），同时进入 OSD 与 uosc，原 `视频滤镜 > 片源修复` 入口保留。
  - `portable_config/scripts/uosc/lib/menus.lua`：新增 `create_tracks_menu_opener()`，把视频/音频/字幕轨合并为一个 uosc 轨道总览菜单，支持当前轨勾选、点击已选轨关闭。
  - `portable_config/scripts/uosc/main.lua`：注册 `uosc/tracks` 与 `uosc/secondary-subtitles`（次字幕轨列表，带加载/在线搜索动作）。
- **验证**:
  - `luajit loadfile` 检查 `lib/menus.lua`、`main.lua` 通过。
  - 完整 `portable_config` 真实播放 lavfi 视频，依次打开 `uosc/menu`、`uosc/tracks`、`uosc/secondary-subtitles`，日志显示 `menu`、`tracks`、`sub` 三类菜单依次打开且无 uosc 错误。
  - 运行时调试输出确认 uosc 主菜单“菜单”子菜单现有 4 项（轨道/次字幕/章节列表/版本列表），“视频”子菜单现有“片源修复 > 去交错 开关”；调试代码已移除。
  - 修改文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过；临时测试脚本已删除。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本轮 uosc/输入配置及此前 UI 改动均未提交。

### 2026-08-07 16:58 会话: 右键默认打开 uosc 菜单

- **用户需求**: “现在可以右键默认显示uosc菜单了”。
- **修改**: `portable_config/input.conf` 的 `MBTN_Right` 由 `script-message-to context_menu open`（OSD 版）改为 `script-message-to uosc menu-blurred`；原 OSD 菜单保留到 `Shift+MBTN_Right`，中键 `context-menu`（GUI 版）不变。
- **验证**:
  - `--no-config --input-conf` 与完整配置下均确认 `MBTN_RIGHT` 实际绑定为 `script-message-to uosc menu-blurred`。
  - 完整配置中用 `keypress mbtn_right` 模拟右键：`user-data/uosc/menu/type` 变为 `"menu"`，`user-data/mpv/context-menu/open` 未触发，确认默认右键打开的是 uosc 菜单而非 OSD/GUI 菜单。
  - 文件保持 UTF-8/LF；临时验证脚本已删除。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项改动与之前未提交的 UI/启动页/音频直通改动均在工作区。

### 2026-08-07 17:07 会话: 右键菜单跟随光标 + 点击关闭不对称修复

- **用户反馈**:
  - 右键打开的菜单始终在同一位置，不跟随鼠标右键点击位置。
  - 要关闭菜单时，必须点击菜单左边的屏幕；右边屏幕左键点击关不掉。
- **根因**:
  - 菜单绘制位置由 `cascade_x = clamp(self.ax, ...)` 决定，而元素坐标/命中区由 `update_coordinates()` 按“水平居中”计算；两者不一致。当级联链预留宽度超出屏幕时，绘制位置被压到屏幕左缘，但点击判定仍按居中的虚拟矩形计算，导致可见菜单和可点击关闭区域错位。
  - `update_dimensions()` 的 `menu.top` 只允许在“顶部边距 ~ 垂直居中”之间取值，右键菜单无法落到屏幕下半区。
  - uosc 没有“菜单跟随右键位置”的逻辑：`open_command_menu(..., {mouse_nav=true})` 只改变鼠标导航，位置仍固定居中。
- **修改**（`portable_config/scripts/uosc/elements/Menu.lua`）:
  - 新增 `anchor_x/anchor_y`：鼠标导航（右键 `menu-blurred`）打开时记录光标位置，并在 `Menu:init` 中重新计算尺寸，使根菜单以光标为锚点打开。
  - `update_coordinates()` 在根菜单有锚点时，用“光标 x - 10px”计算水平位置，并夹在屏幕内、保证整条级联链不超出屏幕；无锚点（键盘 MENU 键）仍居中。
  - `update_dimensions()` 根菜单有锚点时允许 `menu.top` 落到屏幕下半区（上限改为“不超出底边”），无锚点保持原垂直居中行为。
  - 元素坐标与绘制坐标现在一致：点击可见菜单外的左右两侧都会触发关闭；点击菜单行仍激活对应项。
- **验证**:
  - `luajit loadfile` 检查 `Menu.lua`、`cursor.lua`、`main.lua`、`lib/menus.lua` 通过。
  - 临时在 uosc 内注入光标移动/点击模拟：光标放在右侧打开菜单后，左侧外部点击不再误触发菜单行，右侧外部点击正常关闭；坐标日志确认绘制位置与命中区一致。临时注入与全部调试日志已移除。
  - 完整配置右键打开 uosc 菜单烟测：菜单类型为 `"menu"`，无 uosc error/warning；文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 uosc 深度融合/启动页/音频直通等改动均在工作区。

### 2026-08-07 17:12 会话: 修复右键菜单横向不跟随

- **用户反馈**: 竖直方向已跟随右键位置，但横向仍总是出现在同一个地方。
- **根因**:
  - 菜单绘制位置 `cascade_x` 与元素坐标都按“保证整条级联链不超出屏幕”夹取，上限为 `display.width - padding - cascade_width`。
  - 本配置主菜单的子级联链（如“着色器 > 专家库 > …”）预估宽度超过屏幕，`cascade_width` 约等于屏幕宽，导致 `max_x <= min_x`，根菜单恒被压到最左缘（`x=1`），横向锚点因此失效。
- **修改**（`portable_config/scripts/uosc/elements/Menu.lua`）:
  - `update_coordinates()` 与 `render()` 的根菜单锚点分支增加退化逻辑：当整条级联链放不下时，不再按 `cascade_width` 夹取，改为只保证根菜单自身留在屏幕内（上限 = 屏幕右缘 - 根菜单宽）。
  - 级联链能放下时仍保持“整条链不超出屏幕”的原逻辑；键盘 MENU 键（无锚点）仍居中。
- **验证**:
  - 临时注入光标移动：光标 x=700 打开时根菜单 `ax=690.5`，x=120 打开时 `ax=110.5`，横向确实跟随；修复前两者均为 `ax=1`。
  - `luajit loadfile` 通过；文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过；临时注入与日志已全部移除。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 20:10 会话: 修复 OSD 菜单“窗口位置”不显示

- **用户反馈**: Shift+右键打开的 OSD 菜单里，“画面 > 窗口 > 窗口位置”看不到了。
- **原因判断**: “窗口大小”和“窗口位置”两个子菜单之间放了独立分隔线（`#menu: 画面 > 窗口 > ---`），OSD 版 context_menu 渲染时后续的“窗口位置”入口没有正常显示。
- **修改**（`portable_config/input.conf`）: 删除“窗口”层级两条独立 separator 行，让“窗口大小”“窗口位置”两个子菜单直接相邻；两个子菜单内部的“---”（记住开关前）保留。
- **验证**: 重新转储 menu-data：`画面 > 窗口` 下仅“窗口大小”（9 项）与“窗口位置”（6 项）两个子菜单；窗口位置含 自动/居中/左+0，上+220/自定义…/分隔线/记住上次窗口位置，完整无缺。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 20:15 会话: 窗口设置移到自动 ICC 校色上方

- **用户需求**: 把“画面 > 窗口”整组设置移到“开/关 自动 ICC 校色”的上面。
- **修改**（`portable_config/input.conf`）: 窗口大小/窗口位置 15 行从文件尾部“其它”分组区移动到画面菜单“重置以上画面操作”分隔线之后、“开/关 自动 ICC 校色”之前；原位置已删除。
- **验证**: 转储 menu-data，画面菜单顺序为 …重置以上画面操作 → 窗口（窗口大小 9 项、窗口位置 6 项）→ 开/关 自动 ICC 校色 → 调色 → HDR 相关；OSD/原生/uosc 共用同一份数据，顺序一致。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 20:25 会话: 窗口置顶状态持久化

- **用户需求**: 窗口置顶设置也应该持久化，重启后保持上次切换的状态。
- **修改**（`portable_config/scripts/window-size-position.lua`）:
  - `window_size_position.conf` 新增 `ontop=yes/no` 字段（默认不干预，首次未配置时跟随 mpv.conf 的 `ontop`）。
  - 启动时若配置中已有显式 `ontop`，自动恢复；运行中观察 `ontop` 属性，任何方式切换（ALT+t、uosc/OSD/原生菜单）都会自动写回配置。
  - 原“文件 > 开/关 置顶状态”快捷键与菜单勾选逻辑不变。
- **验证**:
  - 注入切换 ontop=false → conf 写入 `ontop=no`；重启后日志“已恢复窗口置顶：关”、属性为 false。
  - 再切换 true → conf 写入 `ontop=yes`；重启后恢复为 true（与 mpv.conf 默认置顶一致）。
  - `luajit loadfile` 通过；文件保持 UTF-8 无 BOM、LF；测试脚本/日志已清理。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 20:26 会话: 建立强制发布流程

- **用户需求**: 创建《发布流程.md》，以后 agent 严格按该流程检查并发布；改动较大影响发布内容时先向用户汇报，由用户决定是否修正发布流程。
- **新建**（仓库根目录 `发布流程.md`）:
  - 唯一权威发布流程：前置检查（Git 状态、大改动 Gate、文档记录、功能验证）→ 构建（`build-all-packages.ps1 -Version X.Y.Z`）→ 构建后验证（7z t、SHA-256、门禁）→ 提交与标签 → GitHub Release（正式发布、五个公开资产、禁止上传个人全量包）→ 发布后收尾。
  - 大改动 Gate 判定标准：包结构/编号/覆盖顺序变化、构建脚本修改、核心运行时/依赖升级、大型资源增删、安装方式变化、版权边界变化、分卷规则变化、需修改本流程等；命中即停止发布并汇报，agent 不得自行修改流程。
  - 历史发布参考表（v1.0.0～v1.3.2）。
- **修改**（`AGENTS.md`）: 新增“发布流程（强制）”一节，要求 agent 发布前完整阅读《发布流程.md》并逐项检查，检查结果写入 STATUS.md；大改动 Gate 由用户决策；个人全量包禁止上传。
- **验证**: `git diff --check` 通过；文档 UTF-8 无 BOM、LF。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；大量功能改动与发布流程文档均在工作区，未提交。
### 2026-08-07 20:02 会话: 统一 uosc / Windows 原生 / OSD 三个菜单架构

- **用户需求**: 检查 uosc、Windows 原生等三个菜单，确认选项统一；原生菜单中点击不应再点出 uosc 选项。
- **架构梳理**:
  - 三个菜单入口：右键 = uosc 菜单（解析 input.conf 的 `#menu:` 与 `#!`）；中键 = Windows 原生 GUI 菜单（context-menu + menu-data）；Shift+右键 = OSD 菜单（context_menu open，同一份 menu-data）。
  - menu-data 由 dyn_menu.lua 从 input.conf 的 `#menu:` 生成（跳过 `#!`），原生 GUI 与 OSD 天然同源；uosc 另解析 `#!`。
- **问题**: 原生 menu-data 中残留 7 个“打开 uosc 界面”的命令项（打开内置浏览器/播放菜单/章节菜单/版本菜单/其他音轨/其他字幕/音频源码直通…），在 Windows 原生或 OSD 菜单点击会点出 uosc 界面。
- **修改**（`portable_config/input.conf`）:
  - “打开 > 打开内置浏览器”：保留 `o` 真实按键绑定，菜单项改为 `#!`（仅 uosc）。
  - “打开 > 播放菜单/章节菜单/版本菜单/其他音轨/其他字幕”：各拆为两行——`#menu:` 动态等价项（`#@playlist/chapters/editions/tracks/audio/tracks/sub`，原生直接展开列表）+ `#!` uosc 界面入口，同名统一。
  - “音频 > 音频源码直通…”：`#menu:` 改 `#!`（仅 uosc）。
  - 保留不打开界面的 uosc 功能调用（flash-speed、show-in-directory、open-config-directory、uosc_danmaku）；音频设备列表保持 `#@audio-devices`（原生动态列表 + uosc 设备界面，同名）。
- **验证**:
  - 转储 menu-data 与忠实复刻的 uosc 菜单对比：原生 menu-data 中“打开 uosc 界面”命令为零；uosc 菜单关键项全部存在（其他字幕/音频源码直通/打开内置浏览器/播放菜单/章节菜单/版本菜单/其他音轨/记住上次窗口大小/位置）。
  - 顶层 14 个一级菜单完全一致，无 uosc-only / native-only 顶层；其余差异仅为 uosc title 尾部空格（无害）与设计性差异（动态列表 `#@` 在原生展开、`#!` 在 uosc 打开自身界面，名称相同、行为不交叉）。
  - 附带确认：uosc 的 `---` 分隔符是给前一项加 separator 标记（标题保留），与原生独立 separator 项位置一致，不会丢选项。
  - `luajit loadfile` 通过；`git diff --check` 通过；完整配置真实播放无错误；临时审计脚本/日志/运行时状态已清理。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 19:47 会话: 记住开关改为菜单直接切换

- **用户反馈**: 记住大小/位置两个选项不要进下一级菜单选开/关，直接按一下开、再按一下关，并加 OSD 提示。
- **修改**:
  - `window-size-position.lua`：新增 `toggle-remember-size` / `toggle-remember-position` 脚本消息，点击时翻转对应开关，写入 conf、更新 user-data 属性并显示 OSD（“记住上次窗口大小：开/关”）。
  - `input.conf`：删除两个“开/关”子菜单项，改为直接项“画面 > 窗口 > 窗口大小 > 记住上次窗口大小”“画面 > 窗口 > 窗口位置 > 记住上次窗口位置”，带动态勾选状态。
- **验证**:
  - 实测 toggle 连续点击：size true→false→true、position true→false，user-data 属性与 conf 同步更新，最后恢复默认 yes/yes。
  - menu-data 确认两项均为直接菜单项（命令 toggle-remember-*，勾选表达式生效），不再有子菜单。
  - `luajit loadfile` 通过；`git diff --check` 通过；测试状态与临时脚本已清理。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 19:45 会话: 记住开关拆分为大小/位置并移入窗口菜单

- **用户反馈**: 记住窗口大小和位置分别做进窗口大小和窗口位置里；窗口设置从“其它”移到“画面”。
- **修改**:
  - `window-size-position.lua`：`remember` 拆为 `remember_size` / `remember_position` 两个独立开关；恢复时按开关分别组合“保存的尺寸/位置”与默认值，只记大小时位置回默认（居中），只记位置时大小回默认（1280x720）。
  - 菜单明确选择尺寸/位置时直接应用所选默认值（`apply_defaults`），不再被记住状态覆盖；启动时才用记住状态覆盖默认。
  - `window_size_position.conf`：改为 `remember_size=yes` / `remember_position=yes`。
  - `input.conf`：窗口菜单从“其它 > 窗口”移到“画面 > 窗口”；“记住上次窗口大小”“记住上次窗口位置”分别并入“窗口大小”“窗口位置”子菜单（各自开/关+勾选状态），移除原独立“记住上次窗口大小和位置”子菜单。
- **验证**:
  - menu-data：`画面 > 窗口 > 窗口大小/窗口位置` 及两个“记住上次…”开/关项均存在且勾选正常；`其它 > 窗口` 已无残留。
  - 双开：保存 1000x650@(120,80) 后重启恢复 `geometry=1000x650+127+80`，逐秒稳定。
  - 只记位置：关闭 remember_size 后重启为 `1280x720+127+80`（默认大小+保存位置）。
  - 只记大小：关闭 remember_position 后重启为 `1000x650+50%+50%`（保存大小+居中）。
  - 记住开启时菜单选 1380x776 → 立即变为 `1380x776+50%+50%`。
  - `luajit loadfile` 通过；`git diff --check` 通过；测试状态与临时脚本已清理。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 19:36 会话: 记住上次关闭时的窗口大小和位置

- **用户需求**: 让 mpv 记住关闭时窗口大小和位置。
- **实现**:
  - `window-size-position.lua` 新增 `remember=yes/no` 开关（`window_size_position.conf`），默认开启；正常窗口状态写入 `script-opts/window_state.conf`（rect/client/dpi，已加入 .gitignore），下次启动自动恢复。
  - 用 LuaJIT ffi 直接调用 Win32 API（GetWindowRect/GetClientRect/DwmGetWindowAttribute/GetDpiForWindow），每 2s 采样并在 shutdown 时精确保存；全屏/最大化/最小化时跳过，避免覆盖正常窗口状态。
  - 恢复时动态测量“可见框 vs GetWindowRect”差值换算 geometry（`WxH+X+Y`），并按 DPI 缩放；屏幕布局变化导致原位置完全不可见时只恢复尺寸并居中。
  - `input.conf` 新增 `其它 > 窗口 > 记住上次窗口大小和位置 > 开/关` 菜单（带勾选状态）。
- **验证**:
  - 保存 `rect=120,80,1136,739 client=1000,650` 后重启，自动恢复 `geometry=1000x650+127+80`，实际矩形逐秒保持 `120,80,1136,739`、客户区 `1000x650`。
  - 关闭开关后重启不再恢复、改用默认 1280x720 居中；重新打开后立即恢复上次状态。
  - 全屏时退出，状态文件保持上次正常窗口数据不变。
  - menu-data 确认“记住上次窗口大小和位置 > 开/关”存在且勾选表达式生效；`luajit loadfile` 通过；`git diff --check` 通过；临时测试脚本/日志/状态文件已清理。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 17:20 会话: 修复中键原生菜单“菜单”子菜单重复 8 项

- **用户反馈**: 中键打开的原生 Windows 菜单中，“菜单”子菜单出现 8 项：上面 4 项（轨道/次字幕/章节列表/版本列表）是原生界面，下面 4 项同名项会打开 uosc 界面。
- **根因**:
  - `script-opts/dyn_menu.conf` 设置了 `uosc_syntax=yes`，dyn_menu 会同时解析 `#menu:` 与 `#!` 两种注释并全部写入 `menu-data`（原生上下文菜单的数据源）。
  - 之前为 uosc 新增的 4 条 `#! 菜单 > 轨道/次字幕/章节列表/版本列表` 因此也进入了原生菜单，与原有 4 条 `#@` 动态条目重复。
- **修改**（`portable_config/scripts/dyn_menu.lua`）:
  - `parse_input_conf.parse_line()` 增加过滤：行内带 `#!` 菜单注释（uosc 专用语法）时直接跳过，不写入 `menu-data`。
  - 原生菜单（中键/GUI）继续只显示 `#@` 动态条目；uosc 菜单继续从 `#!` 条目构建，两者不再混在一起。
- **验证**:
  - 转储 `menu-data`：修复前“菜单”子菜单 8 项，修复后 4 项（轨道/次字幕/章节列表/版本列表，均为原生动态条目）。
  - uosc 菜单仍为 4 项（轨道/次字幕/章节列表/版本列表），打开正常，无错误。
  - `luajit loadfile` 通过；文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过；临时验证脚本与调试日志已移除。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 17:24 会话: 速度控件恢复居中滚动滑块并适配配色

- **用户反馈**: 播放速度还是喜欢之前居中的滚动样式，只需改配色和透明度以适应当前 UI。
- **修改**:
  - `portable_config/script-opts/uosc.conf`：controls 布局中 `speed-button` 换回 `speed`（居中刻度滑块，拖动/滚轮调速、右键复位）；`opacity=speed=0 → 0.5`，滑块背景从全透明改为半透明。
  - `portable_config/scripts/uosc/elements/Speed.lua`：背景使用深色 `bg` + 细灰蓝边框（`timeline_track`）；刻度分三档配色——普通刻度 `time_muted` 灰蓝、0.5 步进刻度 `time_current` 亮白、1.0 步进主刻度与中心三角用 `match` 青色；速度数值用 `time_current` 亮白，与当前底部面板/菜单的蓝青色调一致。
  - 删除不再使用的 `SpeedButton.lua`（未跟踪文件）。
- **验证**:
  - `luajit loadfile` 检查 `Speed.lua` 通过；完整 `portable_config` 真实播放并强制显示 controls/speed，退出码 0，无 uosc error/warning。
- 文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过；临时验证脚本已删除。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 17:27 会话: 修复 uosc 整体消失

- **用户反馈**: “整个uosc都不见了”。
- **根因**: 上一轮删除 `SpeedButton.lua` 时，`Controls.lua` 顶部仍有无条件 `require('elements/SpeedButton')`，导致 uosc 加载即失败（日志：`module 'elements/SpeedButton' not found`），整个界面不渲染。
- **修改**（`portable_config/scripts/uosc/elements/Controls.lua`）: 移除 `SpeedButton` require 及 `kind == 'speed-button'` 分支；当前 controls 布局已全部使用 `speed`，不再需要该模块。
- **验证**:
- 完整 `portable_config` 真实播放 lavfi 视频：uosc 正常加载渲染，日志无 Lua error/`SpeedButton` 引用，退出码 0。
- `luajit loadfile` 通过；`rg SpeedButton` 全仓库 uosc 目录无残留；文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 17:31 会话: 速度滑块移至时间轴上方居中

- **用户反馈**: “速度控件滚动滑块不要放在进度条底栏里了，居中放置于进度条上方几个px的位置”。
- **修改**（`portable_config/scripts/uosc/elements/Speed.lua`）:
  - 新增 `Speed:update_position()`：滑块改为水平居中，垂直位于 `timeline.ay` 上方 `height + 6px` 处；时间轴不可用时返回 false 且不渲染。
  - `render()` 开头先调用 `update_position()`，绘制与点击命中区都使用独立坐标。
  - Controls 布局中的 `speed` 占位保留，因此播放键/底栏视觉居中不变；底部不再绘制滑块本体。
  - 保留时间轴 hover 时隐藏滑块的逻辑，避免悬停进度条时互相干扰。
- **验证**:
  - 运行时坐标日志：`timeline.ay=456` 时滑块 `ay=404`（上方 46px 高 + 6px 间距）、水平居中 `ax=401`（宽 157.8，窗口 960）。
  - `luajit loadfile` 通过；完整 `portable_config` 真实播放退出码 0、无 uosc error/warning；文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过；临时调试日志已移除。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 17:33 会话: 速度滑块高度对齐媒体信息胶囊

- **用户反馈**: 速度滑块纵向高度太大，建议对齐左侧的 media info 块。
- **修改**:
  - `portable_config/scripts/uosc/elements/MediaInfo.lua`：新增 `MediaInfo:get_height()`，返回胶囊高度 `27 × scale`。
  - `portable_config/scripts/uosc/elements/Speed.lua`：`update_position()` 改为优先使用 `media_info:get_height()` 作为滑块高度（缺失时回退 controls_size），仍水平居中、位于时间轴上方 6px。
- **验证**:
- 运行时坐标日志：`speed height=27 media_h=27`，`timeline.ay=456` 时 `ay=423`（27px 高 + 6px 间距），滑块与媒体胶囊同高。
- `luajit loadfile` 通过；完整 `portable_config` 真实播放退出码 0、无 uosc error/warning；文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过；临时调试日志已移除。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 17:35 会话: 速度滑块与媒体胶囊垂直中心对齐

- **用户反馈**: 速度滑块在屏幕上的高度和左侧 MediaInfo 胶囊不一致，显得很不整齐。
- **根因**: 上一轮只把滑块高度改成与胶囊相同（27px），但垂直位置仍按“时间轴上方 6px”计算，导致滑块整体比胶囊低一截，视觉上不成一行。
- **修改**:
  - `portable_config/scripts/uosc/elements/MediaInfo.lua`：新增 `MediaInfo:get_center_y()`，返回胶囊中心 y（与 render 相同的 `bay - 45×scale` 计算，并包含信箱黑边夹持逻辑）。
  - `portable_config/scripts/uosc/elements/Speed.lua`：`update_position()` 以胶囊中心为滑块垂直中心（`ay = center_y - height/2`）；胶囊不可用时回退到时间轴上方 6px。
- **验证**:
  - 滑块与胶囊同为 27px 高，且中心 y 完全一致，任何画幅（含信箱黑边）下都保持同一行。
- `luajit loadfile` 通过；完整 `portable_config` 真实播放 `--length=1` 退出码 0、无 uosc error/warning；文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 17:36 会话: 媒体胶囊与速度滑块整体下移贴近进度条

- **用户反馈**: 速度滑块和左侧 MediaInfo 胶囊离进度条太远，希望整体下移一点。
- **修改**（`portable_config/scripts/uosc/elements/MediaInfo.lua`）: `MEDIA_INFO_TIMELINE_OFFSET` 从 `45` 改为 `30`，胶囊中心从进度条上方 45px 缩到 30px；速度滑块通过 `get_center_y()` 跟随同一中心，两者保持同一行并一起贴近进度条。
- **验证**:
  - `luajit loadfile` 通过；完整 `portable_config` 真实播放 `--length=1` 退出码 0、无 uosc error/warning；文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 17:39 会话: 速度数字移至滑块视觉范围上方

- **用户反馈**: 把速度滑块的 1x 倍数数字居中移到速度滑块视觉范围的上方；不改变原速度滑块视觉范围大小，让滑动条占满原速度滑块视觉范围。
- **修改**（`portable_config/scripts/uosc/elements/Speed.lua`）:
  - 速度数字渲染位置从滑块内部改到滑块 `ay` 上方 4px 处（`text_y = ay - 4×scale - font_size/2`），仍水平居中。
  - 刻度起始位置从原来的“顶部预留数字空间”（`ay + font_size*1.1`）改为顶部仅留 2px 内边距，刻度、中心三角和底部导引现在铺满整个 27px 滑块视觉范围。
  - 元素自身尺寸、位置、背景框和交互命中区不变，媒体胶囊对齐关系不变。
- **验证**:
  - `luajit loadfile` 通过；完整 `portable_config` 真实播放 `--length=1` 退出码 0、无 uosc error/warning。
  - 文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 17:43 会话: 速度数字字号与 UI 显隐速度调整

- **用户反馈**: 速度数字字号调大一点，和 mediainfo 字号一致；进度条等状态鼠标移开时消失太快，减慢一点。
- **修改**:
  - `portable_config/scripts/uosc/elements/MediaInfo.lua`：新增 `MediaInfo:get_font_size()`，返回胶囊字号 `16 × scale`。
  - `portable_config/scripts/uosc/elements/Speed.lua`：速度数字字号改为使用 `media_info:get_font_size()`（16px），与胶囊一致。
  - `portable_config/script-opts/uosc.conf`：`animation_duration=0 → 150`，进度条/底栏等元素移开鼠标时以 150ms 淡出，不再瞬间消失。
- **验证**:
  - `luajit loadfile` 通过；完整 `portable_config` 真实播放 `--length=1` 退出码 0、无 uosc error/warning。
  - 文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 17:46 会话: UI 显隐位置阈值调整（proximity）

- **用户反馈**: 鼠标向上移到屏幕下 1/6 时进度条/底栏开始消失，希望改到屏幕下 1/4 才开始消失；上一轮只改动画时长“没改到要害”。
- **根因**: uosc 控制 UI 何时淡出的是 `proximity_in/proximity_out`（鼠标离开元素多少像素后开始/完全淡出），不是 `animation_duration`（只控制淡出过程快慢）。原值 36/96 太小，底栏在鼠标离开约 36px 后就开始淡出。
- **修改**（`portable_config/script-opts/uosc.conf`）: `proximity_in=36 → 60`、`proximity_out=96 → 140`，UI 保持完全可见的距离更远，淡出起点相应延后。
- **验证**:
  - 临时测量（540 高窗口）：`y=450/430` 时 controls/timeline 均为 1（完全可见）；`y=405`（屏幕下 1/4）controls=0.756（刚开始淡出）、timeline=1；符合“下 1/4 处开始消失”的目标。
  - `luajit loadfile` 通过；完整 `portable_config` 真实播放退出码 0、无 uosc error/warning；文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过；临时调试代码与脚本已移除。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 17:48 会话: 速度数字字号与格式微调

- **用户反馈**: 速度数字字号比胶囊字号再大 4px；倍数数字和 x 之间加空格，例如 `1 x`。
- **修改**（`portable_config/scripts/uosc/elements/Speed.lua`）:
  - 速度数字字号 = 胶囊字号（16 × scale）+ `4 × scale`，比胶囊再大 4px（DPI 缩放时同步放大）。
  - 速度文本由 `1.00x` 改为 `1.00 x`（数字与 x 之间加空格）。
- **验证**:
  - `luajit loadfile` 通过；完整 `portable_config` 真实播放 `--length=1` 退出码 0、无 uosc error/warning。
  - 文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 17:56 会话: 轨道菜单信息截断修复 + 底栏统计按钮开关化

- **用户反馈**:
  1. uosc 部分信息显示不全，如 “eng, truehd, 6 声道, 96 kH...”。
  2. 底栏统计信息做成开关而不是现在的延时关闭；并纠正：底栏已有统计信息按钮，不应新增配置选项/脚本消息。
- **问题 1 修复**（`portable_config/scripts/uosc/elements/Menu.lua`）:
  - 根因：音频/字幕轨列表菜单（`uses_uniform_title_size` 且有 hint）最大宽度被限制在窗口 56%/600px，长 hint（语言+编码+声道+采样率）会被省略号截断。
  - 修改：该类型菜单宽度上限放宽到窗口 78%/980px、下限 520px，长 hint 可完整显示。
- **问题 2 修复**（`portable_config/script-opts/uosc.conf`）:
  - 根因确认：底栏“统计信息”按钮（analytics）原本左键是 `stats/display-stats`（临时显示、延时关闭），右键才是 `stats/display-stats-toggle`（常驻切换）。
  - 修改：按钮左键命令改为 `script-binding stats/display-stats-toggle`，点击一次显示常驻统计、再点一次关闭，即真正的开关；未新增任何配置选项或脚本消息。
- **撤销**: 之前误加的 `media_info_pinned` 选项、`media-info-toggle` 脚本消息、`其它 > 底栏统计信息 开关` 菜单行和 MediaInfo 固定显示逻辑已全部移除；临时 hint 测试脚本与调试日志已清理。
- **验证**:
  - `rg` 确认 `media_info_pinned`/`media-info-toggle` 无残留；`luajit loadfile` 通过。
  - 完整 `portable_config` 真实播放 `--length=1` 退出码 0、无 uosc error/warning；文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 18:03 会话: uosc 菜单紧凑化

- **用户反馈**: uosc 菜单能否紧凑一些，字号减小 2px；窗口较小时内容显示不全。
- **修改**:
  - `portable_config/scripts/uosc/elements/Menu.lua`：菜单基础字号在默认比例基础上再减 `2 × scale`（随 DPI 缩放），下限 8px。
  - `portable_config/script-opts/uosc.conf`：`menu_item_height=44 → 40`、`menu_min_width=260 → 240`，行高与最小宽度同步收紧。
- **验证**:
  - `luajit loadfile` 通过；完整 `portable_config` 真实播放 `--length=1` 退出码 0、无 uosc error/warning。
  - 文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 18:07 会话: 菜单字号回调 + 行间距收紧

- **用户反馈**: 字号加大 1 号（相对上次减 2px 后），菜单行与行之间的空隙减小一点。
- **修改**（`portable_config/scripts/uosc/elements/Menu.lua`）:
  - 字号从“默认比例减 2px”回调为“减 1px”（净效果：上次紧凑化后加大 1px，随 DPI 缩放）。
  - `item_spacing` 从 1 改为 0，行与行之间不再留额外空隙（行高仍为 40px，含选中高亮与分隔线，不影响可读性）。
- **验证**:
  - `luajit loadfile` 通过；完整 `portable_config` 真实播放 `--length=1` 退出码 0、无 uosc error/warning。
  - 文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 18:16 会话: 实现轻量级起播格式标识

- **用户反馈**: 之前研究的“起播格式标识”怎么没有效果。
- **事实澄清**: 该功能此前只完成了方案评估，一直挂在“待评估”TODO 中，从未实现，因此播放时自然没有效果。
- **实现**（新增 `portable_config/scripts/startup-format-badge.lua` + `script-opts/startup_format_badge.conf`）:
  - 文件加载后等待首帧与画面边界稳定（`osd-dimensions` + `video-params` 就绪，最长约 6.5s 重试），在真实视频画面右上安全区显示约 3.5s。
  - 内容复用 `media-format-info.lua`：第一行画面标准（分辨率/帧率/HDR 或 SDR/编码，HDR 高亮青色），第二行当前选中音轨（语言/编码/布局）。
  - 通过 `osd-dimensions` 的 ml/mr/mt/mb 换算真实画面边界，上下黑边（letterbox）与左右黑边（pillarbox）场景都会把标识夹在画面内。
  - 观察 `aid` 属性，音轨切换时自动重新显示；文件结束自动清除。
  - 菜单新增“其它 > 起播格式标识 开关”（运行时切换，不持久化），独立脚本实现，不依赖 uosc 改动。
- **验证**:
  - `luajit loadfile` 通过；完整配置真实播放：日志确认标识已显示（`起播格式标识已显示 bounds=...`）。
  - 左右黑边：640×480 视频在 960×540 窗口 → `bounds=120,0,840,540`，标识位于画面内右侧。
  - 上下黑边：960×540 视频在 720×540 窗口 → `bounds=0,67,720,472`，标识夹在画面顶部内。
  - 音轨切换：静音 WAV 外挂音轨下 `aid=no` 与 `aid=1` 均触发重新显示（`shown=yes`）。
  - 文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过；临时测试脚本与 WAV 已删除。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 18:39 会话: 历史恢复提示 OSD 下移

- **用户反馈**: “是否恢复当前目录的上次播放文件?”这个提示挡住标题了，要往下移。
- **根因**: `history-bookmark.lua` 的 `show_message()` 直接写 `message_overlay.data = text`，没有 ASS 定位标签，提示显示在屏幕顶部中央，压住 uosc 顶栏标题。
- **修改**:
  - `portable_config/scripts/history-bookmark.lua`：`show_message()` 现在显式加 `{\\an8\\pos(屏幕宽度/2, 90)}` 定位，提示下移到顶部下方 90px 并保持水平居中；新增 `message_offset=90` 选项。
  - `portable_config/script-opts/history_bookmark.conf`：新增 `message_offset=90` 配置项（像素，可调）。
- **验证**: `luajit loadfile` 通过；完整 `portable_config` 真实播放退出码 0、无 history_bookmark error/warning；文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 18:43 会话: 历史恢复提示恢复原位并关闭功能

- **用户反馈**: “还是调回原位然后关闭该功能吧”。
- **修改**:
  - `portable_config/scripts/history-bookmark.lua`：撤销上一轮的定位改动，`show_message()` 恢复原始行为（直接 `message_overlay.data = text`，显示在原位），`message_offset` 选项一并移除；该文件与 Git 基线一致。
  - `portable_config/script-opts/history_bookmark.conf`：`enabled=yes → no`，关闭目录上次播放恢复询问功能；`message_offset` 配置行删除。
- **验证**: `luajit loadfile` 通过；完整 `portable_config` 真实播放退出码 0、无 history_bookmark error/warning；文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 18:46 会话: 修复起播格式标识绘图乱码

- **用户反馈**: 顶部起播时显示 `mw1458|523l01772 52 b 1779 52 ...` 一串坐标文本，询问是否为起播标识。
- **根因**: `startup-format-badge.lua` 把 ASS 背景圆角矩形拆成三个独立事件：第一行只有 `{\p1}`，第二行是裸绘图路径（`m/l/b` 坐标），第三行 `{\p0}`。libass 把第二行的裸路径当普通文本渲染，于是屏幕上出现坐标乱码。
- **修改**: 将 `{\p1}` + 绘图路径 + `{\p0}` 合并到同一个 ASS 事件（同一行），libass 正确按矢量绘制处理。
- **验证**:
  - 运行时检查生成的 ASS 首行：`{\an7\pos(0,0)\blur0\fad(150,350)\bord1.1\3c&HF2E655&\1c&H221507&\1a&H2E&\p1}m 735 52 l ... {\p0}`，绘图命令已正确包裹在 `\p1...\p0` 内。
  - `luajit loadfile` 通过；完整 `portable_config` 真实播放退出码 0、无 uosc/startup_format_badge error/warning；调试日志已移除；文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 18:54 会话: 移植 Yaozhi 完整起播格式 Logo 方案

- **用户反馈**: 轻量版起播标识根本不显示；不做轻量化了，要求直接移植 mpv-Yaozhi 的那套起播标识方案。
- **移植内容**（全部取自 `%TEMP%\mpv-Yaozhi-uosc-port\Yaozhi-mpv-8.7+.7z` 参考发行包）:
  - `portable_config/scripts/startup-format-logos.lua`（参考版 46KB 原脚本，未改动）。
  - `portable_config/script-opts/startup_format_logos.conf`（参考版完整配置：开关/样式/位置/黑边定位/编码黑边检测/优先级/时长等）。
  - `portable_config/script-assets/startup-format-logos/runtime/`（672 个 BGRA 徽标 + manifest.json，共约 64MiB，覆盖 28 种格式 × 彩色/白色 × 6 档透明度）。
  - 删除轻量版 `startup-format-badge.lua`、`startup_format_badge.conf` 及菜单行。
  - `portable_config/input.conf` 菜单替换为：`其它 > 起播格式 Logo > 开关 / 图标样式 > 彩色徽章 / 透明白图标`（OSD 菜单带动态勾选，uosc 菜单可见可点）。
- **功能能力**（参考脚本自带）: 首帧与画面边界稳定后显示、上下/左右黑边安全区定位、编码黑边（蓝光 ISO）检测、多音轨切换刷新、彩色/白色两套图标、28 种画面/音频格式识别、淡入淡出与停留时长可调。
- **验证**:
  - `luajit loadfile` 通过；完整配置真实播放 lavfi 视频：日志 `assets loaded: 28 logos, 6 opacity levels`、`script loaded`，无 overlay/Lua 错误。
  - 画面识别：无音轨时 `visible=yes video=sdr`；外挂 WAV 音轨时 `visible=yes video=sdr audio=pcm`，双徽标显示。
  - 菜单状态属性：`user-data/startup-format-logos/enabled`（bool）、`/style`（color/white）由脚本发布，OSD 勾选表达式已按 bool 类型修正。
  - 文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过；临时验证脚本与 WAV 已删除。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 19:04 会话: 修复音频直通导致播放卡住

- **用户反馈**: 开了音频源码直通之后直接放不了了。
- **复现**: 用 ffmpeg 生成带 AC3 音轨的测试 MKV，完整配置以 home 模式播放：
  - mpv 将 AC3 封装为 spdif-ac3 交给 WASAPI 独占输出；当前 Windows 默认设备（kX Wave Out 2/3）不支持 spdif-ac3，ao/wasapi 报 unsupported，mpv 自动 fallback 到 PCM。
  - 脚本检查 audio-out-params/format 时该属性持续为空，旧逻辑只重试 4 次后静默 return、不回退；mpv 卡在直通状态，播放结束后也不退出。
- **修复**（audio-passthrough.lua）: output_format 为空且重试超过 4 次后调用 fallback_to_pcm(codec, 'unavailable')，恢复启动前配置并重载音频链。
- **验证**: 修复后同场景日志显示 switched to PCM → 音轨重载 → WASAPI PCM 输出 → 播放正常、退出码 0；luajit 通过；文件保持 UTF-8/LF；测试 MKV 已删除。
- **说明**: 当前默认设备不支持 spdif 直通；真正直通需在“音频设备列表”选择 HDMI/eARC 或 SPDIF 端点，不支持时脚本自动回退 PCM 并提示。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 19:14 会话: 新增窗口大小与窗口位置菜单

- **用户需求**: 菜单加两个设置：
  - 窗口大小：自动 / 1280x720（小窗）/ 1380x776 / 1463x822 / 1600x900 / 1920x1080 / 自定义。
  - 窗口位置：自动 / 居中（自动测算）/ 左+0，上+220 / 自定义。
- **实现**:
  - 新增 `portable_config/scripts/window-size-position.lua`：通过运行时 `set geometry` 调整窗口；保存启动时 geometry 用于“自动（恢复默认）”；“居中”按 `display-width/height - osd-width/height` 自动测算左上角；“自定义”使用 mp.input 文本框输入任意 geometry（如 `1280x720`、`1280x720+100+50`、`+0+220`、`50%:50%`）。
  - `portable_config/input.conf` 新增 `其它 > 窗口 > 窗口大小 / 窗口位置` 子菜单，全部为 uosc/OSD 通用菜单项。
- **验证**:
  - `luajit loadfile` 通过；完整配置真实播放：
  - `set-size 1280x720` → `geometry=1280x720`；`set-position +0+220` → `0x0+0+220`；`set-position center` → `0x0+480+270`（960×540 窗口在 1920×1080 屏精确居中）；`set-size/position auto` → 清空恢复系统默认。
  - menu-data 转储确认“其它 > 窗口”下“窗口大小”“窗口位置”子菜单均存在。
  - 文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过；临时测试脚本已删除。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 19:19 会话: 窗口设置改为持久化默认

- **用户反馈**: 这两个设置应该是持久化生效的默认设置，而不是临时调整。
- **修改**:
  - `portable_config/scripts/window-size-position.lua` 重写：选择尺寸/位置后写入 `portable_config/script-opts/window_size_position.conf`（`size=...` / `position=...`），下次启动时脚本读取并自动应用。
  - 新增 `portable_config/script-opts/window_size_position.conf`（默认 `size=auto`、`position=auto`）。
  - “居中（自动测算）”持久化为 `center`，启动时用 mpv geometry 百分比 `+50%+50%`（实测 mpv 支持，随窗口/屏幕自动居中）；`auto` 恢复为启动前 mpv.conf 的 geometry（当前为空 = 系统默认）。
  - 自定义尺寸输入只接受纯尺寸（拒绝带坐标）；自定义位置支持 `+x+y`、`center`、`auto` 等。
- **验证**:
  - 完整配置真实播放：`set-size 1280x720` + `set-position center` → conf 写入 `size=1280x720`/`position=center`，`geometry=1280x720+50%+50%`。
  - 重启 mpv：脚本自动应用，`geometry=1280x720+50%+50%`、`osd=1280x720`，默认设置生效。
  - `set-position +0+220` → `geometry=1280x720+0+220`；`set-size/position auto` → geometry 清空、conf 恢复 `size=auto`/`position=auto`。
  - `luajit loadfile` 通过；文件保持 UTF-8 无 BOM、LF；`git diff --check` 通过；临时测试脚本已删除。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本项与之前未提交的 UI/启动页/音频直通等改动均在工作区。

### 2026-08-07 20:31 会话: 04 包内置 Lossless.dll

- **用户决策**: 04 公开包改为内置 `Lossless Scaling\Lossless.dll`（项目所有者已确认的既定发布内容）；不打包 Steam 应用的其他文件；发布文案不包含授权声明原文，仅提示商业软件与支持正版。
- **修改**（`build-lsfg-public.ps1`）:
  - 新增必填文件检查 `Lossless Scaling\Lossless.dll`，打包时复制到 04 包 `Lossless Scaling\Lossless.dll`。
  - 删除“请从Steam复制Lossless.dll到此目录.txt”，改为 `内置说明.txt`（说明已内置、支持正版）。
  - README-LSFG 文本更新：不再要求用户自备；列出内置文件；保留包边界说明。
  - 门禁更新：允许且仅允许两个 DLL（LSFG GPL Layer DLL + Lossless.dll）；Lossless Scaling 目录只允许内置说明与 Lossless.dll；仍禁止任何 EXE。
- **修改**（`README.MD`）: 04 行表格、公开分发说明、构建前置文件说明同步更新（内置 Lossless.dll、解压即用、支持正版提示）。
- **修改**（`发布流程.md`）: 04 包产物说明、构建后验证门禁、3.2 大改动 Gate 均注明“04 内置 Lossless.dll 为项目所有者已确认的既定发布内容，不视为新增版权文件”。
- **修改**（`AGENTS.md`）: 发布流程强制节补充 04 既定内容说明。
- **验证**:
  - 用 `-Version 9.9.9 -OutputDir tmp/lsfg-test` 实测构建 04 包：门禁通过、7z t 通过。
  - 包内 DLL 仅两个（lsfg-vk-layer.dll + Lossless.dll），无 EXE；Lossless Scaling 目录仅含 Lossless.dll（7,521,280 字节）与内置说明.txt。
  - 解压验证说明文件内容正确；临时构建目录、验证目录与 build 暂存已清理。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本次 04 边界改动与之前所有功能改动均在工作区，未提交。

### 2026-08-07 20:38 会话: 包边界确认（启动 Logo 归 Base、窗口默认重置、状态文件排除）

- **用户决策**:
  - 启动 Logo 素材（启动页 + 起播格式 Logo，676 个文件 64MB 原始 / 2.6MB 压缩）归 01 Base 包；05 Config 不再携带。
  - 窗口默认设置重置为 `size=auto` / `position=auto` / `ontop` 跟随 mpv.conf（删除 conf 中显式 ontop 行）。
- **修改**（`build-release.ps1`）: 01 Base 保持 script-assets 随包；新增排除个人运行时状态 `script-opts/window_state.conf`。
- **修改**（`build-config-public.ps1`）: 05 Config 新增排除 `script-assets/`（Logo 归 Base）与 `script-opts/window_state.conf`。
- **修改**（`portable_config/script-opts/window_size_position.conf`）: 重置为 `size=auto`、`position=auto`，删除 `ontop` 行（跟随 mpv.conf）；remember 开关保持默认开。
- **修改**（`README.MD` / `发布流程.md`）: 01/05 包内容说明与构建后门禁同步更新（01 必含 script-assets、05 必排除；01/05 均不得含 window_state.conf）。
- **验证**:
  - 用 `-Version 9.9.9 -OutputDir tmp/pkg-test` 实测构建 01（-SkipExtras）与 05：7z t 全部 Everything is Ok。
  - 01 含 script-assets 680 项、无 window_state.conf；05 无 script-assets、无 window_state.conf。
  - 05 内 `window_size_position.conf` 为 auto/auto、无 ontop 行；01/05 均含该 conf。
  - PowerShell 语法检查通过；临时构建目录、验证目录已清理。
- **Git 状态**: `master` 仍领先 `origin/master` 1 个提交（`d6498b9` 未推送）；本次包边界改动与之前所有功能改动均在工作区，未提交。

### 2026-08-07 20:42 会话: 核验发布脚本覆盖 mpv 全构建

- **核验范围**: build-release.ps1（01/02）、build-fasterwhisper-public.ps1（03）、build-lsfg-public.ps1（04）、build-config-public.ps1（05）、build-full-private.ps1（全量），对照仓库根目录实际文件。
- **01 Base**: mpv.exe/mpv.com、全部 16 个运行时 DLL、luajit、yt-dlp、lua/mime/socket、mpv/、doc/、installer/、updater.bat、umpv、7z、portable_config（含 script-assets、排除 window_state.conf）——全部存在，已实测构建。
- **02 Extras**: shaders/vs、vs-plugins/vs-coreplugins/vs-scripts、VSPipe/VSScript/VSVFW/AVFS/pfm/portable.vs、sdk/vsgenstubs4/vsrepo.py/MANIFEST.in、Python 运行时全套、Lib/Scripts、TorrServer/alass/get-pip.py——源路径全部存在；本轮未完整打包（约 4GB+），v1.3.2 曾完整构建通过。
- **03/04/05**: FW 运行时存在；04 已实测构建（含 Lossless.dll）；05 已实测构建。
- **Private**: 01→05 合并 + Lossless Scaling 完整目录，逻辑无新增需求。
- **结论**: 发布脚本覆盖 mpv 全构建，无发现缺文件；settings.xml 不入包但 updater.ps1 会自动生成，非缺口。正式发布前建议跑一次完整 `build-all-packages.ps1 -IncludePrivate` 验证大包。
- **Git 状态**: 只读核验，无新文件改动；工作区仍为未提交状态。

### 2026-08-07 20:52 会话: v1.4.0 构建与验证

- **版本确认**: 用户确认 v1.4.0。
- **提交**:
  - `e87365b` feat: uosc 深度融合与官方核心兼容功能（706 文件，含 676 个 Logo 素材）。
  - `d911760` docs: 建立强制发布流程并调整发布包边界（6 文件）。
- **构建**（按《发布流程.md》第 4 节，顺序执行）:
  - `build-release.ps1 -Version 1.4.0` → 01 Base（95.5MB）+ 02 Extras 分卷（1900MB / 745.4MB），7 分 29 秒。
  - `build-fasterwhisper-public.ps1` → 03（1408MB）。
  - `build-lsfg-public.ps1` → 04（3.1MB，内置 Lossless.dll）。
  - `build-config-public.ps1` → 05（33MB）。
  - `build-full-private.ps1` → 个人全量包（4187MB，仅本地）。
- **验证**:
  - 六个归档 7z t 全部 Everything is Ok。
  - 门禁：01 含 script-assets（680 项）、无 window_state.conf；05 无 script-assets、无 window_state.conf；04 仅两个 DLL（lsfg-vk-layer.dll + Lossless.dll）、0 EXE、无 LosslessScaling.exe/语言资源；02 的 `operations/build/` 匹配为 Python pip 正常路径，非构建目录泄漏；03 无违规项。
  - 分卷大小符合 GitHub 限制。
  - SHA-256 已写入 `version/版本迭代记录.md`。
- **Git 状态**: `master` 领先 `origin/master` 3 个提交（d6498b9 + e87365b + d911760，均未推送）；构建记录待提交。

### 2026-08-07 21:22 会话: v1.4.0 正式发布

- **提交与推送**:
  - `60a157b` docs: record v1.4.0 build, checksums and release plan（构建记录/校验和）。
  - 打标签 `v1.4.0`（annotated）并推送；远端 tag 确认 `2e171d5...`。
  - `master` 与 `origin/master` 同步。
- **Release**:
  - https://github.com/maxzrb/mpv-portable/releases/tag/v1.4.0
  - 状态：正式（非草稿、非预发布）。
  - 6 个资产全部上传：01、02.001、02.002、03、04、05；远端 SHA-256 与本地一致；未上传个人全量包。
  - 文案已包含 uosc 界面设计源自 mpv-Yaozhi 的说明（用户要求补充）。
- **中断恢复**: 首次 gh release create 被中断留下草稿（3 资产），已删除草稿后重新创建并完整上传。
- **清理**: build/ 暂存目录（03/04/05/private）与临时 release notes 已删除；release/ 保留 6 个公开包 + 全量包 + 校验记录。
- **Git 状态**: 发布结果记录待提交；提交后 master 仍与 origin 同步。

### 2026-08-07 21:30 会话: 清理过期构建产物

- **用户需求**: 顺便清理过期构建产物。
- **清理**:
  - `release/` 删除 v1.3.2 全套 7 个包（01~05 公开包 + 个人全量包，约 8.5GB）：01、02.001、02.002、03、04、05、mpv-full-private-v1.3.2.7z。
  - `tmp/` 删除 6 个调试/审计临时文件：list_scripts.log、menu_dump.json、menu_dump.log、menu_dump.lua、menu_dump2.log、menu_dump3.log。
- **保留**: `release/` 仅保留 v1.4.0 七个包（01~05 + 分卷 + 个人全量包）；`build/` 已空；旧版本校验和仍在 `version/版本迭代记录.md` 历史节。
- **Git 状态**: 先前补充的发布流程提交 `229892d` 已推送，`master` 与 `origin/master` 同步。

### 2026-08-07 21:40 会话: 修复启动页图片大小不生效

- **用户反馈**: 修改 `idle_branding.conf` 的 `display_size` 没有反应。
- **根因**（实测确认）:
  - 脚本原先 `target_size = clamp(72, 窗口短边 * 0.21, display_size * DPI)`，窗口短边 × 0.21 形成硬上限。
  - 当前窗口 1728×972 时上限约 204；display_size 已设 320，实际始终显示 204，220→320 看不出区别。
  - `options.read_options` 只在 mpv 启动时读取，运行中改 conf 需重启。
- **修改**:
  - `idle-branding-image.lua`：改为 `clamp(72, display_size * DPI, 窗口短边 * 0.5)`，display_size 优先，仅以窗口短边 50% 防溢出。
  - 同步更新脚本内持久化注释与 `idle_branding.conf` 注释。
- **验证**: 完整配置 idle 启动，`user-data/idle-branding-image/display-height=320`（此前为约 204），active=yes。
- **Git 状态**: 修复未提交（v1.4.0 已发布，此修复随下版发布）；`master` 与 `origin/master` 同步。

### 2026-08-07 21:46 会话: 修复打开 uosc 菜单时启动页消失

- **用户反馈**: 一右键打开 uosc 菜单，启动页图片就消失。
- **根因**: `idle-branding-image.lua` 的隐藏条件把 `user-data/uosc/menu/type ~= nil` 视为“前台覆盖层打开”，菜单一开就 `overlay-remove` 启动页。
- **修改**: `foreground_overlay_open()` 改为 `file_browser_open()`，仅文件浏览器打开时隐藏启动页；uosc 菜单打开不再触发隐藏。保留 `user-data/uosc/menu/type` 观察器（重渲染无副作用）。
- **验证**: 完整配置 idle 启动，注入 `user-data/uosc/menu/type=standard` 后启动页仍 active=yes、height=320。
- **Git 状态**: 修复未提交（随下版发布）；`master` 与 `origin/master` 同步。

### 2026-08-07 21:58 会话: 移植 uosc 音量条样式

- **用户反馈**: mpv-Yaozhi 的音量条样式没有移植过来。
- **参考**: 用户提供 `tmp/Yaozhi-mpv-8.7+.7z`，提取其 `uosc/elements/Volume.lua` 对比。
- **差异**: 本地为标准 uosc 5.13 样式（nudge 路径滑块、无面板、数字内嵌滑块）；参考版为竖直圆角轨道 + 青色填充 + 圆形把手 + 底部大号加粗数字 + 半透明悬浮面板 + 静音状态变色图标。
- **修改**（`portable_config/scripts/uosc/elements/Volume.lua`）:
  - 滑块改为竖直细轨道（宽 10%）、轨道底色 fg + 填充 config.color.match、圆形把手（match 色）。
  - 音量数字移到轨道下方保留区，加粗、白字黑边、字号 width×0.44。
  - 音量面板高度改为 size×6，边距改为 size + border，形成悬浮面板。
  - 面板背景：bg 82% 透明度圆角矩形；静音图标单图标（去 underlay），静音时用 menu_active 色。
  - 静音点击改 primary_click + toggle_mute 方法；保留右键重置音量。
  - 未引入品牌字样；依赖（ass:rect/circle/txt、config.color.match/menu_active、state.radius、cursor primary_click）均已在本地 5.13 存在。
- **验证**: luajit 语法通过；完整配置真实播放，触发 音量42→静音→88 过程无任何 uosc Lua 错误，正常退出。
- **Git 状态**: 修改未提交（随下版发布）；`master` 与 `origin/master` 同步；用户提供的 7z 保留在 tmp/。

### 2026-08-07 22:10 会话: 音量条 100 刻度标记

- **用户需求**: 在音量 100 处用两个小三角形做标记，并尝试点击标记快速调到 100。
- **修正**（`portable_config/scripts/uosc/elements/Volume.lua`）:
  - 最初实现误把标记放在轨道顶部（即 volume_max=130 处）；用户指出最大音量为 130，100 刻度应在轨道 100/130≈76.9% 处。
  - 标记位置改用 `marker_fraction = clamp(0, 100 / state.volume_max, 1)`，两个三角形尖端指向轨道中心线，位于 100 刻度处。
  - 点击标记改为 `set volume 100` + 取消静音（不再设 volume_max）；点击区域随 100 刻度位置移动。
- **验证**: `volume-max=130` 实测确认（mpv.conf 默认，未显式设置）；标记分数 0.7692；真实播放音量 42→100 渲染无错误，RENDER-DONE。
- **说明**: 前一轮测试日志提前退出是用户手动关闭窗口，非脚本问题。
- **Git 状态**: 修改未提交（随下版发布）；`master` 与 `origin/master` 同步。

### 2026-08-07 22:35 会话: v1.4.1 构建与验证（发布前）

- **版本确认**: 用户确认 v1.4.1。
- **提交**:
  - `9ca1673` feat: 移植 Yaozhi 音量条样式并修复启动页显示（6 文件：Volume.lua、idle-branding-image.lua、idle_branding.conf、发布流程.md、两份进度记录）。
- **发布前验证**: luajit 语法通过、git diff --check 通过、完整配置真实播放 SMOKE-V141-OK 无 [e] 错误。
- **构建**（按《发布流程.md》第 4 节）:
  - `build-release.ps1 -Version 1.4.1` → 01 Base（95.5MB）+ 02 Extras 分卷（1900MB / 745.4MB）。
  - `build-fasterwhisper-public.ps1` → 03（1407.6MB）。
  - `build-lsfg-public.ps1` → 04（3.0MB，内置 Lossless.dll）。
  - `build-config-public.ps1` → 05（32.3MB）。
  - `build-full-private.ps1` → 个人全量包（4186.5MB，仅本地）。
- **构建后验证**:
  - 七个归档 7z t 全部 Everything is Ok。
  - 门禁：01 含 script-assets（680 项）、无 window_state.conf；05 无 script-assets、无 window_state.conf；04 仅两个 DLL（lsfg-vk-layer.dll + Lossless.dll）、0 EXE。
  - 分卷大小符合 GitHub 限制。
  - SHA-256 已写入 `version/版本迭代记录.md`（v1.4.1 一节）。
- **Git 状态**: `master` 领先 `origin/master` 1 个提交（`9ca1673` 未推送）；构建记录待提交；按用户要求停在 Release 创建之前。

### 2026-08-08 00:19 会话: v1.4.1 正式发布（合并 v1.4.0）

- **用户指令**: 删除原 v1.4.0 GitHub Release，合并到 v1.4.1 发布。
- **执行**:
  - 推送 `master`（`9ca1673` + `909dede`）至 `origin/master`。
  - 创建并推送 annotated tag `v1.4.1`（`f190ee4`）。
  - 删除 v1.4.0 GitHub Release（6 资产）及远端/本地 tag `v1.4.0`。
  - 创建正式 Release v1.4.1（非草稿、非预发布），上传 6 个公开资产：01、02.001、02.002、03、04、05；个人全量包未上传。
  - Release 说明合并 v1.4.0 + v1.4.1 更新内容，注明 uosc 源自 mpv-Yaozhi。
- **验证**: 远端 6 资产全部 uploaded，SHA-256 与本地记录一致；`git ls-remote --tags origin v1.4.0` 无结果、`v1.4.1` 存在；`master` 与 `origin/master` 同步。
- **清理**: build/ 暂存目录已清空；tmp/ 删除中断下载的重复 Yaozhi 包（保留用户提供的 `Yaozhi-mpv-8.7+.7z`）；临时 release notes 已删除。
- **Git 状态**: 发布结果记录待提交。

### 2026-08-08 10:58 会话: v1.4.1 重建覆盖（media info 更新合并，发布前检查）

- **用户指令**: 将 media info 更新合并到 v1.4.1，重建覆盖 v1.4.1；个人全量包照常生成（仅本地保留，禁止上传）。
- **本次改动**（3 个文件，未提交）:
  - `portable_config/scripts/uosc/elements/MediaInfo.lua`: 实时码率=视频+音频；码率胶囊点击在实时/平均码率间循环；两级 EMA 平滑（短期平均+自适应时间常数+滞回）解决高频横跳。
  - `portable_config/scripts/uosc/main.lua`: 新增 `media_info_bitrate_smoothing=0.6`、`media_info_bitrate_deadband=0.01` 默认值。
  - `portable_config/script-opts/uosc.conf`: 新增上述两个可配置项。
- **发布前置检查（《发布流程.md》3.1-3.4）**:
  - 3.1 Git: `master` 与 `origin/master` 同步；仅上述 3 文件未提交；`git fetch origin` 无远端新改动。
  - 3.2 大改动 Gate: 不触发（普通功能/配置/脚本改动，不涉及包结构、构建脚本、核心运行时、版权边界）。
  - 3.3 文档: 本次功能清单与验证写入本 STATUS.md；`version/版本迭代记录.md` 校验和将在构建后重写；`version/工作进度.md` 构建后追加。
  - 3.4 功能验证:
    - `luajit loadfile` 通过: uosc/main.lua、MediaInfo.lua、media-format-info.lua。
    - `git diff --check` 通过；三个文件 UTF-8 无 BOM、LF 换行。
    - 完整配置真实播放测试（WAV + `--vo=null --ao=null`）: 1431 行日志 **0 个 [e]/[f] 错误**；uosc 正常加载并读取 `script-opts/uosc.conf`。
    - 仿真验证: 高频横跳最后 1 秒 0~2 次变化；趋势跟随正常。
- **计划**: 提交功能改动 → 构建 v1.4.1 全包（含全量包）→ 构建后验证 → 更新校验和 → 删除旧 v1.4.1 标签/Release → 重建正式 Release（5 公开资产）→ 收尾。

### 2026-08-08 11:22 会话: v1.4.1 重建构建与验证完成

- **构建**（`build-all-packages.ps1 -Version 1.4.1 -IncludePrivate`）:
  - 01 Base 95.5MB；02 Extras 分卷 1900MB / 745.4MB；03 FW 1408MB；04 LSFG 3.1MB；05 Config 33MB；全量包 4187MB（仅本地）。
- **构建后验证（第 5 节）**:
  - 6 个归档（含全量包）`7z t` 全部 Everything is Ok。
  - 门禁：01 含 script-assets、无 window_state.conf；05 无 script-assets、无 window_state.conf；04 0 EXE、仅 Lossless.dll + lsfg-vk-layer.dll；各公开包无 `^build|release|tmp|.git`、`__pycache__`、`.pyc`、`.log` 顶层禁入项。
  - 分卷 02 .001 1900MB / .002 745.4MB，符合 GitHub 2GB 限制。
  - 新 SHA-256 已写入 `version/版本迭代记录.md`。
- **提交**:
  - `be3447b` feat: media info 码率胶囊点击切换实时/平均码率并支持平滑滤波。
  - `f19644a` docs: 发布流程 Release 说明检查项移除已知限制要求（用户修订）。
- **下一步**: 删除旧 v1.4.1 标签与 Release，重建标签指向发布提交，创建正式 Release 上传 5 个公开资产（不传全量包），然后收尾。

### 2026-08-08 11:45 会话: v1.4.1 重建发布完成（收尾）

- **标签/Release 重建**:
  - 删除旧本地 tag v1.4.1（f190ee4）与远端 Release v1.4.1（--cleanup-tag 同步删除远端 tag）。
  - 创建新 annotated tag v1.4.1（fb4f49a）指向发布提交 `c322b09`，推送 master 与 tag。
  - `gh release create v1.4.1`：正式发布（非草稿、非预发布），上传 6 个公开资产（01、02.001、02.002、03、04、05）；个人全量包未上传。
- **资产核对**: 远端 6 资产名称与字节大小和本地完全一致；Release: https://github.com/maxzrb/mpv-portable/releases/tag/v1.4.1
- **清理**: `build/` 暂存目录已删除；`tmp/release-notes-v1.4.1.md` 已删除；`release/` 保留本地产物与全量包（仅本地）。
- **Git 状态**: 待提交发布结果记录；随后确认 master 与 origin/master 同步、工作树干净。

### 2026-08-08 16:20 会话: v1.4.2 发布前置检查

- **用户指令**: 按发布流程发布 1.4.2（个人全量包照常生成，仅本地）。
- **本次发布功能**（9 个文件未提交）:
  - 进度条章节标记：两个暗夜蓝色小三角形（替代原菱形）+ `chapter_display=yes` 默认开启 + `CTRL+SHIFT+C` 切换快捷键。
  - 进度条悬停渐隐：速度滑块与 media info 胶囊按鼠标 Y 距离平滑淡出（`utils.lua` 新增 `get_timeline_hover_fade`）。
  - uosc 菜单：级联方向一致性与重叠检测（两阶段绘制保证 z-order）、子菜单 hover 延迟展开（`menu_submenu_delay=0.5`）、毛玻璃伪效果（`menu_frosted=yes`）、1px 边缘条与重叠兜底不透明。
  - 打开方式：打开文件菜单顶部的「替换当前实例 / 新实例」单选选项，持久化 `menu_open_file_mode`。
- **发布前置检查（《发布流程.md》3.1-3.4）**:
  - 3.1 Git: `master` 与 `origin/master` 同步；9 个文件未提交；`window_size_position.conf` 运行时自动写回已还原（非有意改动）。
  - 3.2 大改动 Gate: 不触发（全部为 uosc 脚本/配置/菜单改动，不涉及包结构、构建脚本、核心运行时、版权边界）。
  - 3.3 文档: 本 STATUS.md 记录；构建后更新 `version/版本迭代记录.md`（新增 v1.4.2 一节）与 `version/工作进度.md`。
  - 3.4 功能验证:
    - `luajit loadfile` 通过全部 7 个改动 Lua 文件。
    - `git diff --check` 通过；9 个文件 UTF-8 无 BOM、LF 换行。
    - 完整配置真实播放（WAV）：1431 行日志无 [e]/[f]（排除环境 IPC）、无 Lua/uosc 错误。
- **计划**: 两个功能提交 → 构建 v1.4.2（含全量包）→ 构建后验证 → 更新记录并提交构建结果 → 创建标签与正式 Release（5 公开资产，不传全量包）→ 收尾。

### 2026-08-08 16:35 会话: v1.4.2 构建与验证完成

- **提交**（功能 → 文档）:
  - `d7c493d` docs: record v1.4.2 pre-release checks。
  - `47ef8ef` feat: 进度条章节三角形标记与悬停渐隐。
  - `2a77fec` feat: uosc 菜单级联定位、毛玻璃、子菜单延迟与打开方式开关。
- **构建**（`build-all-packages.ps1 -Version 1.4.2 -IncludePrivate`）:
  - 01 Base 95.5MB；02 Extras 分卷 1900MB / 745.4MB；03 FW 1408MB；04 LSFG 3.1MB；05 Config 33MB；全量包 4187MB（仅本地）。
- **构建后验证（第 5 节）**:
  - 6 个归档（含全量包）`7z t` 全部 Everything is Ok。
  - 门禁：01 含 script-assets、无 window_state.conf；05 无 script-assets、无 window_state.conf；04 0 EXE、仅 Lossless.dll + lsfg-vk-layer.dll；各公开包无顶层禁入项。
  - 分卷 02 .001 1900MB / .002 745.4MB，符合 GitHub 2GB 限制。
  - SHA-256 已写入 `version/版本迭代记录.md` v1.4.2 一节；v1.4.1 已移入历史。
- **下一步**: 创建标签 v1.4.2 → 正式 Release（5 公开资产，不传全量包）→ 收尾。

### 2026-08-08 16:55 会话: v1.4.2 发布完成（收尾）

- **标签/Release**:
  - annotated tag v1.4.2（d5f4fea）指向 `b2fc557`；master 与标签已推送，`master` 与 `origin/master` 同步。
  - `gh release create v1.4.2`：正式发布（非草稿、非预发布），上传 6 个公开资产（01、02.001、02.002、03、04、05）；全量包未上传。
  - Release: https://github.com/maxzrb/mpv-portable/releases/tag/v1.4.2
- **资产核对**: 远端 6 资产名称与字节大小和本地完全一致。
- **清理**: `build/` 暂存目录与 `tmp/release-notes-v1.4.2.md` 已删除；`release/` 保留本地产物与全量包（仅本地）。
- **Git 状态**: 发布结果记录待提交；随后确认工作树干净。

### 2026-08-08 17:30 会话: v1.4.2 重建覆盖（右键菜单定位修复，发布前检查）

- **用户指令**: 提交 Menu.lua 右键菜单定位修复，合并到 v1.4.2 重新发布（重建覆盖）；全量包照常生成（仅本地）。
- **本次改动**（1 个文件未提交）:
  - `portable_config/scripts/uosc/elements/Menu.lua`: 根菜单跟随右键光标时不再用 `cascade_width` 预留整条子菜单链宽度（否则根菜单被压到左侧、脱离光标）；只按根菜单自身宽度 clamp 到屏幕内；子菜单展开空间由展开期级联定位处理；删除死代码 `cache_cascade_width`。
- **发布前置检查（《发布流程.md》3.1-3.4）**:
  - 3.1 Git: `master` 与 `origin/master` 同步；仅 Menu.lua 未提交；`git fetch origin` 无远端新改动。
  - 3.2 大改动 Gate: 不触发（普通脚本功能修复，不涉及包结构、构建脚本、核心运行时、版权边界）。
  - 3.3 文档: 本次功能清单与验证写入本 STATUS.md；构建后重写 `version/版本迭代记录.md` v1.4.2 校验和并追加调整记录。
  - 3.4 功能验证:
    - `luajit loadfile` 通过；`git diff --check` 通过；Menu.lua UTF-8 无 BOM、LF。
    - 完整配置真实播放（WAV）：1432 行日志无 [e]/[f]（排除环境 IPC）、无 Lua/Menu 错误。
    - 边界仿真：右键任意位置（含贴边）根菜单不越界，子菜单展开仍走级联定位。
- **计划**: 提交功能修复 → 构建 v1.4.2 全包（含全量包）→ 构建后验证 → 重写校验和 → 删除旧 v1.4.2 标签/Release → 重建正式 Release（5 公开资产）→ 收尾。

### 2026-08-08 17:58 会话: v1.4.2 重建构建与验证完成

- **提交**: `2bb3bfe` fix: 右键菜单根菜单定位不再被级联预留宽度挤到左侧。
- **清理**: 按用户要求先清空 release（删除全部旧 v1.4.2 产物 + 中断残留 `.001.tmp`），并终止中断构建残留的 7z 孤儿进程；build 暂存同步清理。
- **构建**（`build-all-packages.ps1 -Version 1.4.2 -IncludePrivate`）: 01 Base 95.5MB；02 分卷 1900MB / 745.4MB；03 FW 1408MB；04 LSFG 3.1MB；05 Config 33MB；全量包 4187MB（仅本地）。
- **构建后验证（第 5 节）**:
  - 6 个归档（含全量包）`7z t` 全部 Everything is Ok。
  - 门禁：01 含 script-assets、无 window_state.conf；05 无 script-assets、无 window_state.conf；04 0 EXE、仅 Lossless.dll + lsfg-vk-layer.dll；各公开包与全量包无顶层禁入项。
  - 分卷 02 .001 1900MB / .002 745.4MB，符合 GitHub 2GB 限制。
  - 新 SHA-256（7 个）已替换 `version/版本迭代记录.md` v1.4.2 一节，并追加右键菜单定位修复记录。
- **下一步**: 删除旧 v1.4.2 标签与 Release，重建正式 Release（5 公开资产，不传全量包），收尾。

### 2026-08-08 18:10 会话: v1.4.2 重建发布完成（收尾）

- **标签/Release 重建**:
  - 删除旧本地 tag v1.4.2（d5f4fea）与远端 Release v1.4.2（--cleanup-tag 同步删除远端 tag）。
  - 创建新 annotated tag v1.4.2（5a4dae5）指向发布提交 `521273e`，推送 master 与 tag。
  - `gh release create v1.4.2`：正式发布（非草稿、非预发布），上传 6 个公开资产；个人全量包未上传。
- **资产核对**: 远端 6 资产名称与字节大小和本地完全一致；Release: https://github.com/maxzrb/mpv-portable/releases/tag/v1.4.2
- **清理**: `build/` 暂存目录与 `tmp/release-notes-v1.4.2.md` 已删除；`release/` 保留本地产物与全量包（仅本地）。
- **Git 状态**: 待提交发布结果记录；随后确认 master 与 origin/master 同步、工作树干净。


---

## 2026-08-10 · 发布前检查（v1.4.2 附装 Installer）

### 任务
按项目所有者指示：mpv 本体 01~05 包（v1.4.2）已构建且保持不变；新增并附加 VantaInstaller 作为 v1.4.2 Release 资产。

### 检查清单
- [x] git 状态：master 与 origin/master 同步（`## master...origin/master` 无 ahead/behind）
- [x] 大改动 Gate：本次为**新增安装辅助工具 VantaInstaller 并作为 Release 附加资产**，命中 3.2 中"安装方式变化"条目；
      项目所有者（用户）已明确拍板执行，不修改《发布流程.md》本身。
- [x] 产物：01~05 包保持 v1.4.2 原样，不重新构建；私用全量包不上传。
- [x] VantaInstaller Release 单文件自包含压缩 exe 构建成功（v0.2.0，win-x64，64.3MB），启动验证通过。
- [x] SHA-256：`2BB37136CFC9B976BB68E633393C3EAAA6B0D4F640CE1FFAB9E294EB528C7157`
- [x] git diff --check 通过；无构建产物（bin/obj/publish）混入提交。
- [x] gh CLI 可用（2.95.0），用于 Release 资产上传。


---

## 2026-08-10 · 发布结果（v1.4.2 附装 VantaInstaller）

- 推送：master 与 origin/master 同步（含 3 个新提交：feat VantaInstaller / docs 记录 / style 字号统一；rebase 合并远端 2 个 README 提交）。
- Release：`v1.4.2`（正式，非草稿/预发布）新增资产 `VantaInstaller-win-x64-v0.2.0.exe`（64.3MB）。
- 远端资产核对：7 个资产全部在位；VantaInstaller 远端 SHA-256 `2bb37136...` 与本地完全一致。
- Release 说明已追加 VantaInstaller 一节（用途、免运行时、校验和）。
- 未上传私用全量包；mpv 本体 01~05 未重新构建。


---

## 2026-08-10 · v1.4.2 base 补 Vanta 安装标记

- 需求：让已发布/新装 base 包带 `.vanta-version` 标记，安装器据此区分 Vanta 安装与任意 mpv。
- 改动：`build-release.ps1` base 打包自动写入 `portable_config/.vanta-version = 版本号`；`build-config-public.ps1` 05 打包排除该标记（防止 05 覆盖）。
- 重打：`01-mpv-base-v1.4.2.7z`（含标记，95.5MB），已重传 v1.4.2 Release（--clobber），远端 hash 核对一致。
- 新 SHA-256：`535E7A1990F45D4619D50BF850223C8CA799E48EDD3028FDD672A675BAA8426D`
- 02~05 未重打（内容不变）；02 沿用上次分卷。

### 2026-08-11 13:16 会话：本机核心切换到 shinchiro 20260811

- **Git 起点**：`git pull --ff-only` 返回 Already up to date；`master` 领先 `origin/master` 1 个提交（`5335a39`）；保留用户未提交的 `portable_config/script-opts/window_size_position.conf`，未纳入本次核心操作。
- **切换内容**：
  - `mpv.exe` / `mpv.com`：`v0.41.0-860-gc8c7d91a8`（dyphire，FFmpeg N-125480）→ `v0.41.0-922-gf4d13e1c2`（shinchiro 20260811，FFmpeg N-126056）。
  - 安装 shinchiro 随包的 `d3dcompiler_43.dll`；dyphire 随包的 `vulkan-1.dll` 已移出根目录，避免形成混合核心。
  - shinchiro 包内的注册、反注册和更新批处理未复制，继续使用本项目自己的安装与关联流程。
- **回滚点**：旧 `mpv.exe`、`mpv.com`、`vulkan-1.dll` 保存在 `tmp/core-backup-dyphire-c8c7d91a8-20260811/`。
- **验证**：
  - `--version` 正确报告新版本；D3D11 gpu-next、Vulkan winvk、P7 FEL `format=enhancement-layer=yes` 测试均正常退出，日志无 error/fatal。
  - 完整配置使用 2.39:1 黑边演示素材播放 120 帧，D3D11VA-copy 硬解、起播格式徽章覆盖与退出均正常，日志无 error/fatal。
  - 新旧视频解码器列表一致。音频侧 shinchiro 不含可选 `libfdk_aac` 解码器，但保留 FFmpeg 原生 AAC/AAC Fixed，并新增 `pcm_dvda`；常规 AAC 播放能力未缺失。
  - 测试日志保存在 `tmp/core-switch-test/`；新 `mpv.exe` SHA-256 为 `786E8A92CB316B6FB34661BD8086B56D56D92D2B222A7E0FA0B23E566CFD4B90`。
- **发布 Gate**：本次仅切换 gitignore 内的本机核心，未打包、未发布。核心运行时更换命中《发布流程.md》3.2；未来把 shinchiro 核心纳入公开包前，必须停止发布并由项目所有者确认流程修订或豁免。
- **下一步**：用户日常播放观察稳定性；如遇兼容问题，可从上述备份目录原样回滚。状态记录尚未提交。

### 2026-08-11 13:40 会话：VantaInstaller 当前用户文件关联重构

- **决策**：不直接采用 shinchiro 的 BAT 包装器；由 VantaInstaller 自己管理注册表，但采用 mpv 上游 `Applications + Capabilities + RegisteredApplications` 结构。用户追加确认接管常见音频格式；图片、播放列表和压缩包暂不接管。
- **核心改动**：
  - `AssociationService.cs` 从 BAT 路径选择器重构为 HKCU 注册表服务，不再要求管理员权限或 UAC。
  - 多实例 `mpv.exe` 与单实例 `umpv.exe` 使用独立 RegisteredApplications 名称、Clients/Media Capabilities 和 ProgID（`MPV.Vanta.Multi.File` / `MPV.Vanta.Single.File`），注册或取消一方不再覆盖、删除另一方。
  - 声明 100 个去重后的音视频扩展名；继续由 Windows“默认应用/打开方式”决定默认播放器，不直接写扩展名所有权。
  - 创建当前用户开始菜单快捷方式以辅助 Windows 系统媒体控制识别；注册失败会回滚本入口的部分写入，并通知 Shell 刷新关联缓存。
- **流程接入**：
  - 安装引擎、设置页和完成页全部改为直接调用 `AssociationService`，删除 BAT + `runas` + 固定等待 500ms 的旧路径。
  - 卸载引擎在删除安装目录之前调用 `UnregisterAll()`，修复旧逻辑先删掉 `mpv-uninstall.bat`、随后无法清理关联的问题。
  - README 和卸载页说明同步改为“当前用户、无需 UAC、视频与音频”。旧 BAT 保留为手工兼容入口，但 VantaInstaller 不再依赖。
- **旧版迁移**：只读检测到本机仍有 `HKLM\SOFTWARE\RegisteredApplications\mpv` 旧版系统级关联。新服务不会越权删除，并会提示只有确认属于旧版 Vanta 时才用旧卸载脚本管理员清理；本轮未执行任何注册或取消操作，注册表未被修改。
- **验证**：
  - `dotnet build Vanta.Installer -c Release`：0 警告、0 错误；`Vanta.ScanTool` Release 构建同样通过。
  - 按正式参数执行 win-x64 单文件自包含发布构建成功，临时产物 `tmp/vanta-association-publish/VantaInstaller.exe` 为 67,459,877 字节。
  - 反射结构检查：100 个扩展名全部去重、格式合法，包含 `.mp4`、`.mp3`、`.flac`；两入口身份和 ProgID 独立；根目录 `mpv.exe`/`umpv.exe` 均满足注册条件。
  - 源码扫描无 `InstallBatPath`、`RunBatElevated`、文件关联 `runas` 残留；关联写入只使用 HKCU，HKLM 仅只读检测旧项；`git diff --check` 通过。
- **发布状态**：仅完成功能实现与验证，未提交、未重建正式安装器、未发布；VantaInstaller 自身功能变化按《发布流程.md》3.2 豁免条款不触发大改动 Gate。

### 2026-08-11 13:55 会话：纯 01/全量包手动关联入口补齐

- **需求**：没有 VantaInstaller 时仍能使用新版当前用户双入口方案；原 `mpv-install/uninstall*.bat` 明确作为已验证的旧版系统级兜底保留。
- **新增入口**（均位于 `installer/`）：
  - `vanta-register-multi.bat` / `vanta-unregister-multi.bat`：注册或取消 `mpv.exe` 多实例入口。
  - `vanta-register-single.bat` / `vanta-unregister-single.bat`：注册或取消 `umpv.exe` 单实例入口。
  - 四个 BAT 统一调用 `vanta-associations.ps1`；逻辑与 VantaInstaller 一致：HKCU、无需 UAC、独立 Applications/Capabilities/ProgID、100 个音视频扩展、Shell 刷新与共享开始菜单快捷方式。
- **旧入口定位**：原四个 `mpv-install/uninstall*.bat` 每个只增加 5 行 `[LEGACY SYSTEM-WIDE FALLBACK]` 和新版入口提示；原 HKLM、管理员权限及清理逻辑未修改，继续作为兼容/旧关联清理兜底。
- **文档与打包**：README 增加纯包手动入口表。`build-release.ps1` 已确认递归复制整个 `installer/` 到 01；个人全量包由 01 合并生成，因此无需改构建脚本即可同时包含五个新文件。
- **兼容处理**：`vanta-associations.ps1` 使用 UTF-8 BOM + LF；BOM 是 Windows PowerShell 5.1 正确读取中文注释所必需的兼容例外。四个 BAT 保持 ASCII 可执行内容 + LF，避免旧 `cmd.exe` 误解析 UTF-8 中文注释。
- **验证**：
  - Windows PowerShell 5.1 直接 dry-run 通过；四个 BAT 经 `VANTA_ASSOC_DRY_RUN=1` 逐一调用全部退出 0，无 ParserError 或“not recognized”。
  - C# 与 PowerShell 扩展名集合均为 100 个、差异 0；多/单实例 ProgID、RegisteredApplications 名称和 `mpv-single` 标识一致。
  - VantaInstaller 清理生成缓存后 Release 全量重建通过（0 警告、0 错误）；首次增量失败确认为先前跨 RID publish 遗留的 WPF BAML 缓存，`dotnet clean` 后消失。
  - 新文件均为 LF、无尾随空白；`git diff --check` 通过。本轮仅 dry-run，未写注册表、未构建正式 01/全量包、未发布。

### 2026-08-11 14:04 会话：installer 文件关联入口分层整理

- **目录结构**：
  - `installer/associations/current-user/`：推荐入口 `register/unregister-multi/single.bat` 与共享 `vanta-associations.ps1`。
  - `installer/associations/legacy-system-wide/`：原四个 `mpv-install/uninstall*.bat` 及专用 `mpv-icon.ico`、`mpv-document.ico`。
  - `installer/associations/README.txt`：纯包用户可直接阅读的入口说明；`installer/` 根目录不再散落任何关联脚本或关联图标。
- **路径修正**：新版 PowerShell 从三级父目录解析播放器根目录；旧注册 BAT 同样改为三级回溯，图标仍与脚本同目录。旧 BAT 的 HKLM 注册/清理逻辑未改变。
- **文档**：README 手动入口表更新为新目录和简化后的 BAT 名称；`AssociationService.cs` 的同步维护注释指向新 PowerShell 路径。
- **验证**：
  - 移动后四个当前用户 BAT 在 Windows PowerShell 5.1 下 dry-run 全部退出 0，均正确解析根目录 `C:\Program portable\mpv2`、100 个音视频扩展和对应 ProgID。
  - legacy 目录三级回溯结果与仓库根目录一致；`mpv.exe`、`umpv.exe` 和两枚旧图标均命中。
  - VantaInstaller Release 构建通过（0 警告、0 错误）；C# / PowerShell 扩展集合仍为 100、差异 0。
  - 全部文本归一为 LF、无尾随空白；PowerShell 保留 UTF-8 BOM 以兼容 5.1；`git diff --check` 通过。
  - `build-release.ps1` 仍递归复制整个 `installer/`，所以 01 与由其合并的全量包都会保留新层级；未实际构建或发布。
- **发布 Gate**：本次改变了公开包内 `installer/` 路径结构，命中《发布流程.md》3.2“包结构变化”。后续正式打包/发布前必须停下，由项目所有者确认流程修订或明确豁免；本轮未修改《发布流程.md》。

### 2026-08-11 14:14 会话：根目录便捷入口与 VantaInstaller 圆角图标

- **根目录镜像**：在 `installer/` 根目录新增 `register-multi.bat`、`unregister-multi.bat`、`register-single.bat`、`unregister-single.bat`。四个文件仅转发到 `associations/current-user/` 的同名实现，方便纯包用户直接双击，同时避免复制和分叉注册逻辑。
- **文档同步**：根目录 `README.MD` 与 `installer/associations/README.txt` 均将根目录镜像标为推荐便捷入口，并保留 current-user 实现目录和 legacy-system-wide 兜底目录的说明。
- **图标替换**：废弃首版带尖锐 V 形延伸的生成方案；用户确认后采用规则圆角紫色方块与标准白色播放三角。透明源图保存为 `VantaInstaller/src/Vanta.Installer/assets/vanta-icon.png`，并生成包含 16/20/24/32/40/48/64/128/256 px 的 `vanta-icon.ico`。
- **图像处理**：使用内置 ImageGen 生成，色键背景经官方 `remove_chroma_key.py` 转为透明；随后清理绿色溢色并将主体占比调整到约 84%。PNG 为 1024×1024 RGBA，四角透明。
- **验证**：四个根目录 BAT 在 `VANTA_ASSOC_DRY_RUN=1` 下全部退出 0，正确识别多/单实例、HKCU 和 100 个音视频扩展，未写注册表；VantaInstaller Release clean/build 通过（0 警告、0 错误）；构建输出中的 ICO 与源文件 SHA-256 一致。
- **用户配置保护**：`portable_config/script-opts/window_size_position.conf` 仍为用户指定的 `size=1080x720`，未改动。
- **发布状态**：未打包、未发布。此前因 `installer/` 包结构变化触发的大改动 Gate 仍然有效。

### 2026-08-11 14:18 会话：文件关联按钮灰置修复

- **原因**：用户用 `bin/Debug/net10.0-windows/VantaInstaller.exe` 启动的是重构前残留的旧 Debug 产物；旧程序仍依赖根目录旧 BAT 判断可用性，脚本分层后四个按钮因此全部灰置。此前只重建了 Release，没有刷新用户实际运行的 Debug 目录。
- **界面修正**：文件关联说明从“管理员权限（弹 UAC）”改为“当前用户、无需管理员权限、由 Windows 打开方式选择默认播放器”。
- **启用条件**：原共享 `CanRegister` 拆为 `CanRegisterMulti` 和 `CanRegisterSingle`；多实例检查 `mpv.exe`，单实例检查 `mpv.exe + umpv.exe`。两个取消按钮不再依赖播放器文件，允许在播放器缺失时清理当前用户关联。
- **反馈修正**：确认原来的通用 `OperationMessage` InfoBar 位于整个长设置页最底部，当前文件关联视口看不到，导致有效点击也像“没反应”。关联卡片内现增加就地 InfoBar，并实时显示“多实例/单实例：已注册或未注册”；`AssociationService.IsRegistered()` 根据当前用户 RegisteredApplications 值读取真实状态。
- **验证**：关闭旧 Debug 进程后，Debug 与 Release 均执行 clean/build，全部 0 警告、0 错误；随后已从用户原命令对应路径重新启动新版 Debug。使用 Windows UI Automation 真实调用四个按钮：多实例与单实例注册均写入各自 HKCU Capabilities，取消均成功清除；状态文本即时切换。测试结束后两套测试关联均已取消。

### 2026-08-11 14:23 会话：文件关联阶段日志

- **服务回调**：`AssociationService.Register()` 与 `Unregister()` 增加可选 `Action<string>` 阶段回调；安装引擎、完成页等既有调用无需传入，原行为保持兼容。
- **卡片日志**：设置页关联卡片增加 `AssociationLog` 列表，每次操作先清空上一轮日志，再按真实执行阶段显示编号行；汇总 InfoBar 与实时已注册/未注册状态继续保留。
- **注册阶段**：检查播放器 → 清理旧入口 → 写入 Applications 与 100 个格式 → 写入 ProgID/Capabilities/命令 → 更新开始菜单入口 → 刷新 Shell → 完成。
- **取消阶段**：清理 Applications/ProgID/Capabilities → 检查共享快捷方式 → 刷新 Shell → 完成。错误也会作为最后一条阶段日志显示。
- **验证**：Debug、Release clean/build 均为 0 警告、0 错误。Windows UI Automation 点击新版 Debug 的多实例注册按钮，读取到 7 条可见阶段日志且 HKCU RegisteredApplications 写入正确；取消按钮显示 4 个阶段并清理成功。测试关联已取消，未留下测试注册状态。

### 2026-08-11 会话：启动页菜单遮挡与 HDR 参考白

- **启动页层级**：`idle-branding-image.lua` 使用 `overlay-add`，其图片会压在 uosc ASS 菜单之上。现在观察 `user-data/uosc/menu/type`：任意 uosc 菜单打开时移除启动页图片，菜单关闭后自动恢复；全屏文件浏览器的原隐藏逻辑继续保留。mpv 隔离加载通过，无 Lua 错误。
- **HDR 参考白**：用户确认 100 nit 参考白导致 DV/HDR→SDR 观感偏亮后，将 `[HDR]` 条件配置的 `hdr-reference-white` 默认值从 `100` 调整为 `203`。`mpv --show-profile=HDR` 已确认实际解析为 203。
- **实片诊断**：对《天气之子》P7.6 FEL 实际探测到 `el_pair` 与 `sh_dovi_compose_nlq`，输入为 Dolby Vision/BT.2020/PQ，显示目标为 SDR BT.709/Gamma 2.2；FEL 配对与 DV 合成链均已运行。
- **用户配置保护**：窗口设置仍为 `size=1080x720`；本轮未打包、未发布。

### 2026-08-11 会话：旧文件关联图标迁移

- **根因**：Windows `.mkv` 的 `UserChoice` 仍是旧系统级 `io.mpv.mkv`；其 `DefaultIcon` 指向已经因目录整理而失效的 `installer\mpv-document.ico`，旧单实例打开命令还缺少结尾引号。新版 `MPV.Vanta.Multi.File` 自身并未损坏。
- **稳定图标**：新增 `installer/associations/icons/mpv-document.ico`，内容与已验证的旧文档图标一致；新版多/单实例 ProgID 也优先使用该稳定资源，缺失时才回退到 `mpv.exe` 图标。
- **无 UAC 迁移**：C# 与 PowerShell 注册服务会枚举 HKLM `io.mpv.*`，仅对图标或命令确认属于当前安装目录的旧项创建带 `VantaLegacyCompat=1` 标记的 HKCU 覆盖；修复图标和引号，不修改受哈希保护的 Windows `UserChoice`，也不碰其他 mpv 安装。
- **清理规则**：取消最后一个 Vanta 入口时删除所有带上述标记的兼容覆盖；另一入口仍注册时保留共享兼容项。`UnregisterAll()` 同样清理。
- **实机迁移**：当前旧系统级集合共修复 37 个 ProgID；`.mkv` 合并结果已指向存在的稳定 ICO，命令恢复为 `"umpv.exe" "%L"`。`SHGetFileInfo` 实际取得正常紫色媒体文档图标。
- **验证**：PowerShell 5.1 dry-run/实际注册通过；VantaInstaller Debug、Release 均 0 警告、0 错误。进一步先取消再由 C# Debug UI 注册，迁移阶段日志显示“修复 37 个”，注册表与图标均正确；最终保持多实例已注册。
- **参考白说明**：mpv 官方允许 `hdr-reference-white=auto` 或 10–10000 nit 的任意值；项目 `Ctrl+T` 只是人为选择 100/203 两个常用预设。`mpv.conf` 注释已修正为当前官方范围和 auto 行为，`[HDR]` 默认仍为用户指定的 203。

### 2026-08-11 会话：Ctrl+T 与 mpv.conf 官方文档审计

- **快捷键**：`Ctrl+T` 的 `hdr-reference-white` 循环由 `100 → 203` 扩展为 `auto → 100 → 203`；保留小写 `Ctrl+t` 的 `target-trc` 绑定，两者按 mpv 键名大小写区分。
- **审计依据**：以本机 shinchiro `v0.41.0-922-gf4d13e1c2 --list-options/--help` 为实际构建基准，并对照 mpv 官方 master 手册；只更新注释和示例，不重置用户已启用参数。
- **明确修正**：
  - Dolby Vision：删除“gpu-next 不支持 EL”的旧说明，更新为当前默认 `format:enhancement-layer=yes` 可应用 P7 FEL。
  - Windows/窗口：修正 media-controls、border-background、idle、window-affinity、autofit、current-window-scale 等默认值、枚举或属性/选项区别。
  - 解码/文件：补齐当前 hwdec-codecs 默认集合、directory-filter-types 与 audio/sub 自动匹配扩展名。
  - ICC/HDR：重写 ICC 自动配置、转换意图、对比度覆盖和缓存清理说明；校正 target-prim/trc/peak、tone-mapping/param、gamut mapping、HDR 动态峰值、阈值范围和字幕 HDR 白默认值。
  - 脚本/截图：`load-osd-console` 更新为 `load-console`；移除不存在的 `ytdl-extract-chapters` 示例；修正截图目录、OSD 字号与字体目录说明。
  - 拼写：`dcale-antiring` 修正为 `dscale-antiring`。
- **静态验证**：从 `mpv.conf` 解析 352 行候选配置并与当前 `--list-options` 对照，未知选项 0、废弃选项 0；三个配置文件均为 LF、无尾随空白，`git diff --check` 通过。
- **运行验证**：用《天气之子》P7.6 FEL 完整配置实片启动，通过 IPC 读取到 `hdr-reference-white=203`、`video-target-params/max-luma=203.0`，并确认唯一参考白绑定为 `cycle-values hdr-reference-white auto 100 203`；运行日志无 error/fatal。
- **用户配置保护**：`size=1080x720` 保持不变；未打包、未发布。

### 2026-08-11 16:43 会话：uosc 章节标记复用进度条渐隐

- **实现方式**：`Timeline.lua` 不新增独立计时器或补间动画，直接复用进度条本体的 `visibility = self:get_visibility()`。
- **同步对象**：章节上下双三角、片段范围填充及起止刻度、A-B 循环标记均乘入同一可见度；原有章节悬停放大和点击跳转保持不变。
- **验证**：静态断言确认章节透明度不再直接使用固定 `config.opacity.chapters`；完整配置播放演示素材退出码为 0，日志无 error/fatal；`git diff --check` 通过。
- **用户配置保护**：`size=1080x720` 保持不变；未打包、未发布，安装结构大改动 Gate 继续有效。

### 2026-08-11 16:48 会话：章节边框渐隐与速度滑块同步

- **章节突现根因**：上一轮只把章节三角填充通道 `\1a` 接入可见度，但 ASS 的边框/阴影通道仍被 `\3a&H00&`、`\4a&H00&` 强制为完全不透明，因此视觉上仍像突然出现。
- **章节修正**：章节三角和 A-B 标记改用全通道 `\alpha`，填充、边框与阴影共同使用 `chapter_visibility`；片段范围和边界刻度继续乘入进度条 `visibility`。
- **速度滑块**：删除自身 `Element.get_visibility()` 与距离渐隐的二次计算，`Speed:get_visibility()` 直接返回 `Timeline:get_visibility()`；拖动状态也不再强制不透明，整块滑块与进度条严格同步。
- **验证**：静态断言确认章节两个 ASS 绘制入口均使用全通道透明度、速度滑块不再调用独立 hover fade；完整配置运行期间 uosc 无 Lua/error/fatal，测试进程已单独清理；`git diff --check` 通过。
- **用户配置保护**：现有用户播放进程未终止；修改需重启 mpv 后加载。`size=1080x720` 保持不变，未打包、未发布。

### 2026-08-11 16:49 会话：纠正速度滑块可见度复用对象

- **需求纠正**：速度滑块不应复用时间轴本体的可见度，否则鼠标落在时间轴时滑块不会像媒体信息胶囊一样避让隐藏。
- **最终实现**：`Speed:get_visibility()` 直接委托 `MediaInfo:get_visibility()`，因此速度滑块与胶囊共同保留“靠近时间轴隐藏、离开后渐显、位于胶囊/滑块所在高度时保持可交互”的行为；media info 不存在时回退自身基础可见度。
- **章节状态**：章节三角和 A-B 标记的 ASS 全通道渐隐修复保持不变。
- **验证**：静态断言确认速度滑块只委托 media info、不再自行调用 hover fade 或委托 timeline；`git diff --check` 通过。

### 2026-08-11 16:54 会话：章节标记钢蓝/灰蓝配色试版

- **配色**：章节三角填充从暗夜蓝 `#1E3A8A` 调整为低饱和钢蓝 `#2B5D7A`；ASS 边框从纯白调整为主题 `time_muted` 灰蓝 `#A1B4BE`。
- **范围**：仅调整章节三角；A-B 标记保持现有颜色，章节渐隐和速度滑块复用 media info 胶囊可见度不变。
- **验证**：静态颜色断言通过，`git diff --check` 通过；需重启 mpv 后进行视觉确认。

### 2026-08-11 16:55 会话：章节标记改为单三角

- **布局**：删除进度条上方朝下三角，仅保留下方底边在外、尖端朝上的单个章节标记。
- **交互**：章节悬停放大、提示、点击跳转和可见度渐隐保持不变；当前钢蓝/灰蓝配色保持不变。
- **验证**：静态断言确认每个章节只绘制一次三角且不存在上方三角坐标；`git diff --check` 通过。

### 2026-08-11 17:01 会话：恢复章节双三角

- **布局回退**：按用户视觉反馈恢复进度条上方朝下、下方朝上的双三角章节标记。
- **保持内容**：钢蓝/灰蓝配色、ASS 全通道渐隐、悬停放大、提示和点击跳转均未回退。
- **验证**：静态断言确认每个章节恢复上下两次三角绘制；`git diff --check` 通过。

### 2026-08-11 17:23 会话：uosc 共享十色主题与 VantaInstaller 入口

- **单一色号来源**：新增 `portable_config/script-opts/uosc-themes.json`，Lua 与 C# 均读取同一注册表；`uosc.conf` 仅保存 `theme=<id>`，避免各组件维护近似色号。
- **最终主题集合**：海湾蓝 `#56E5F1` 为默认，另含卡布里蓝、赤霞红、熔岩橙、靛石绿、流金粉、霞光紫、璀璨洋红、雅灰、珍珠白，共 10 套。
- **色值边界**：小米官方资料用于确认车色名称与视觉性格；除用户明确指定的海湾蓝外，其余 HEX 是为暗色 uosc 和屏幕对比度设计的“车漆观感映射色”，不宣称为小米官方色号。所有 accent/accentText 对比度均不低于 4.9:1。
- **uosc 接口**：新增 `lib/theme.lua`，把当前色板统一映射到 `accent`、`accent_text`、`accent_border`，并同步供应 `match`、heatmap、菜单选择/活动/标题和章节标记；旧 `color=match=...` 自动兼容为统一 accent 覆盖。
- **配置入口**：`uosc.conf` 新增 `theme=gulf-blue` 及完整 ID 注释；原 `color=` 保留中性色覆盖，不再锁死强调色。章节双三角不再硬编码色号，活动按钮文字使用当前主题 `accent_text`。
- **安装器入口**：设置页新增“界面配色”卡片，包含色块、名称、HEX、说明与“应用主题”按钮；C# 服务验证 ID/HEX、备份原 `uosc.conf` 后只写主题 ID，缺失或非法注册表会就地报错。
- **验证**：共享注册表实测 10 套且默认项正确；C# apply/read/backup/非法 ID 拒绝均通过；VantaInstaller Debug/Release clean build 均 0 警告、0 错误，隐藏启动通过；uosc 目录脚本正常加载注册表且无 Lua/error/fatal；`git diff --check` 通过。
- **用户配置保护**：`size=1080x720` 保持不变；未提交、未打包、未发布，安装结构大改动 Gate 继续有效。

### 2026-08-11 17:32 会话：主题色实心元素去深色描边

- **视觉规则**：主题强调色用于实心几何时不再叠加黑色/深色描边或阴影，避免彩色边缘发脏；文字和图标的可读性描边继续保留。
- **具体调整**：章节上下双三角改为 `bord0/shad0` 的纯 accent 填充；速度滑块刻度删除背景色边框，中心指示三角改为无描边。
- **接口收敛**：Lua 与新 C# 模型移除独立 `accent_border`；共享 JSON 暂保留 `accentBorder` 兼容旧 Debug 安装器，但其值强制与 `accent` 完全相同，从数据层杜绝深色强调边和色差。
- **用户现场状态**：检测到用户已通过 VantaInstaller 将当前主题切换为 `sunset-red`（赤霞红），本轮保留该选择及其自动生成的 uosc 备份。
- **验证**：静态断言确认章节与速度强调色几何无深色描边；Release 完整构建 0 警告、0 错误，共享注册表 10 套校验通过。Debug 重建仅因用户当前打开的 VantaInstaller PID 6068 锁定输出 DLL 而未执行，未强制关闭用户窗口；此前 Debug 构建已通过。

### 2026-08-11 17:37 会话：章节标记可选同色描边

- **配置接口**：新增 `chapter_marker_border`，默认 `0` 为无描边；在 `uosc.conf` 设置为 `1` 可启用 1 个逻辑像素、随 DPI 缩放的同色描边。
- **实现**：ASS 填充色和边框色都使用同一个 `CHAPTER_COLOR`，描边只加粗轮廓，不会形成黑边或近似色差；A-B 标记继续独立使用原 `timeline_border`。
- **当前状态**：保留用户 `theme=sunset-red` 与 `chapter_marker_border=0`，因此当前视觉仍是无描边赤霞红；静态断言与 `git diff --check` 通过。

### 2026-08-11 17:56 会话：media info 与速度滑块碰撞检测双行布局

- **碰撞检测**：`MediaInfo.lua` 记录本帧实际绘制的胶囊范围，不使用固定窗口宽度阈值；`Speed.lua` 用实际矩形与速度滑块正常位置做水平、垂直相交判断。
- **双行布局**：无碰撞时保持速度滑块居中并与 media info 同行；发生碰撞时按 6px（随 DPI 缩放）间距优先移到 media info 上方，顶部空间不足时尝试放到下方，并受视频画面纵向边界约束。
- **复用关系**：速度滑块继续复用 media info 胶囊的可见度；媒体信息提供画面边界接口，避免在 Speed 中重复实现信箱黑边计算。
- **验证**：LuaJIT 语法检查通过；`mpv --no-config --idle=once --script=portable_config/scripts/uosc/main.lua` 启动检查通过；完整配置下 16:9、方形柱状黑边、竖向柱状黑边演示素材均以 `vo=null` 播放退出码 0；`git diff --check` 通过。
- **用户配置保护**：`size=1080x720` 保持不变；未打包、未发布，安装结构大改动 Gate 继续有效。尚未做窗口实机视觉确认，需重启 mpv 后在小窗口观察两行切换。

### 2026-08-11 18:04 会话：排查双击视频无窗口

- **现象定位**：之前的无头运行验证使用了完整配置；配置中的 `input-ipc-server=\\.\pipe\mpvsocket` 与 `idle=yes` 让测试进程继续驻留且没有窗口。当前 `.mkv` 的旧兼容关联 `io.mpv.mkv` 走 `umpv.exe` 单实例入口，因此双击时文件被发送到这些无窗口进程，看起来像没有启动。
- **处理**：按命令行逐一核对并清理本轮创建的 7 个测试 mpv 进程，没有终止用户进程；清理后确认没有遗留 mpv/umpv 进程。
- **验证**：直接调用当前 `umpv.exe -foreground tmp/demo/normal-169.mp4` 成功拉起带窗口的 mpv；关联命令仍为存在的 `"C:\Program portable\mpv2\umpv.exe" "%L"`，未发现本次碰撞布局改动造成启动崩溃。
- **当前建议**：请重新双击原视频测试；若仍无窗口，再把具体扩展名和是否出现 mpv 进程告诉我。未修改注册表和用户配置，`size=1080x720` 保持不变。

### 2026-08-11 18:20 会话：内置 HarmonyOS Sans SC 字体

- **字体资产**：从 Huawei 官方 `huawei-fonts/HarmonyOS-Sans` 仓库提供的 `HarmonyOS Sans.zip` 中提取未修改的 `HarmonyOS_Sans_SC_Regular.ttf` 与 `HarmonyOS_Sans_SC_Bold.ttf`；字体内部家族名确认是 `HarmonyOS Sans SC`。
- **默认字体**：`mpv.conf` 的 OSD/纯文本字幕、uosc 的 UI/菜单、播放列表/画质菜单、Faster-Whisper 字幕和弹幕默认字体均改为 HarmonyOS Sans SC；统计/控制台等需要列对齐的等宽界面继续使用 Noto Sans Mono CJK SC。
- **回退策略**：Windows 使用 DirectWrite 自动回退；`F` 字幕字体循环把 Microsoft YaHei 放在最后，系统安装时作为最终手动/系统回退。未将微软雅黑字体文件复制进包，避免无授权复制 Windows 系统字体。
- **许可证**：原始 HarmonyOS Sans 字体授权文件随配置放在 `portable_config/licenses/HarmonyOS-Sans-SC-LICENSE.md`，字体目录不放文本文件，避免 mpv 把许可证误当字体加载。
- **验证**：字体 name 表解析通过；mpv 无配置字体加载检查成功，日志确认两套字体均被加载且无 `Error opening memory font`；输入配置解析和 `git diff --check` 通过；没有遗留 mpv 测试进程。
- **发布边界**：新增约 16.4 MiB 第三方字体属于《发布流程.md》3.2 大改动 Gate 的字体/第三方版权范围；本次未打包、未发布，后续公开 Release 前必须按发布流程由用户决定是否纳入公开包。`size=1080x720` 保持不变。

### 2026-08-11 18:42 会话：新增初音绿/安装器大葱绿主题

- **共享色板**：`portable_config/script-opts/uosc-themes.json` 新增 `miku-green`，强调色为初音未来常用代表色 `#39C5BB`，填充和边框保持同色，深色文字使用 `#071522`。
- **名称分层**：主题注册名保持“初音绿”；新增可选 `installerName` 字段，VantaInstaller 的下拉框、当前状态和应用结果显示为“大葱绿”，不影响 mpv/uosc 的主题 ID 与 Lua 读取。
- **安装器**：`UoscThemePalette.DisplayName` 对旧色板回退到 `name`，因此旧版注册表仍兼容；设置页统一绑定 `DisplayName`。
- **验证**：共享 JSON 校验通过，共 11 套色板；VantaInstaller Debug 构建 0 警告、0 错误；编码、LF 与 `git diff --check` 检查通过。
- **用户配置保护**：`size=1080x720` 未改动；未打包、未发布，字体/安装结构大改动 Gate 继续有效。

### 2026-08-11 19:00 会话：播放/暂停按钮接入主题色

- **按钮逻辑**：`portable_config/scripts/uosc/elements/Controls.lua` 的 `play-pause` 快捷配置把暂停状态 `yes=play_arrow` 标记为 active，行为与全屏按钮的 `yes=fullscreen_exit!` 对齐。
- **主题复用**：播放/暂停按钮直接复用 `Button.lua` 已有的 `config.color.match` 背景和 `config.color.accent_text` 图标颜色，因此会跟随海湾蓝、初音绿/大葱绿及其他主题切换，不新增第二套色号。
- **状态表现**：播放中显示普通按钮；暂停时显示当前主题强调色填充与主题文字色图标；悬停、提示和按钮尺寸逻辑保持不变。
- **验证**：静态断言确认播放/暂停和全屏均使用 active 状态语法；完整配置 mpv 以 `theme=miku-green` 无头播放演示素材退出码 0，未出现 Lua/error/fatal；`git diff --check` 通过。
- **用户配置保护**：`size=1080x720` 未改动；未打包、未发布。

### 2026-08-11 19:09 会话：修正统计 OSD 字体未跟随 HarmonyOS Sans SC

- **问题定位**：普通 mpv OSD 与 uosc 已从新启动日志确认使用 `HarmonyOS Sans SC`；用户可见的统计面板仍由 `portable_config/script-opts/stats.conf` 显式指定 `Noto Sans Mono CJK SC`，因此看起来不像默认 OSD 字体。
- **修正**：统计面板普通文本改为 `HarmonyOS Sans SC`；`font_mono` 继续保留 `Noto Sans Mono CJK SC`，仅用于数值/列对齐字段，避免破坏统计表格布局。
- **边界说明**：控制台补全和文件浏览器正文仍是有意保留的等宽字体；Material Icons 仍使用图标字体，不应替换成 HarmonyOS Sans SC。
- **验证**：新配置启动并触发统计面板切换退出码 0；确认 HarmonyOS Sans SC 字体文件被 DirectWrite 加载；`git diff --check` 通过。
- **用户配置保护**：`size=1080x720` 未改动；未打包、未发布。

### 2026-08-11 19:15 会话：确认“显示设备”统计标题字体

- **具体标题**：用户所指的“显示设备:”来自 `portable_config/scripts/stats.lua` 的默认统计页 `add_video_out()`，不是 uosc media info。
- **字体链路**：统计页先由 `text_style()` 写入普通字体，标题通过 `bold()` 使用同一字体的粗体；`stats.conf` 和 `stats.lua` 默认值均已固定为 HarmonyOS Sans SC。
- **实际验证**：GPU OSD 冒烟日志在切换统计页后显示 `fontselect: (HarmonyOS Sans SC, 700, 0) -> HarmonyOS_Sans_SC_Bold`；随后出现的 Noto Sans Mono CJK SC 仅对应数据列字体。无 Lua/error/fatal。
- **兼容兜底**：即使用户缺少 `stats.conf`，`stats.lua` 内置默认也会使用 HarmonyOS Sans SC；`font_mono` 仍用于数字/列对齐。
- **用户配置保护**：需完全重启 mpv 才能加载新的脚本配置；`size=1080x720` 未改动，未打包、未发布。

### 2026-08-11 会话：只读审计今日改动 + 发布前修正（未打包、未构建）

- **审计范围**：起播徽章多帧检测、uosc 主题/章节/速度滑块/碰撞布局、文件关联 C# 重写与旧项迁移、字体内置、安装器界面。未发现致命逻辑问题；历史旧入口、旧配置、旧关联均有兼容路径。
- **mpv.conf 去 BOM**：首行被写入 UTF-8 BOM（首行为注释时 mpv 可正常解析，但不符合仓库 UTF-8 无 BOM 约定，且会让 diff 首行噪声化）；已用字节级处理移除，全文件保持 LF、650 行不变。
- **FEL 注释修正**：删除不存在的 `format:enhancement-layer=yes` 选项说法（当前构建 `--list-options/--help` 无此选项）；改为“FFmpeg 解码器与 gpu-next 渲染链自动配对并应用 P7 FEL，无需配置项”。
- **截图设置**：`screenshot-format=jxl` 与 `screenshot-jpeg-quality=100` 为用户本人确认的有意修改，保留。
- **打包排除 backup**：`build-release.ps1`（01）与 `build-config-public.ps1`（05）新增递归删除 `portable_config/backup` 与 `portable_config/script-opts/backup`（个人 mpv.conf 备份 + 12 个主题应用备份不再进公开包）；PowerShell 5.1 查找匹配实测通过（两目录均命中），脚本 AST 解析通过。
- **05 排除字体**：`build-config-public.ps1` 排除 `fonts/` 与 `licenses/`，HarmonyOS Sans SC 及授权文件只由 01 Base 携带；`build-full-private.ps1` 按 01→05 解压合并，全量包自动从 01 获得字体，无需额外改动。
- **uosc.conf 注释补全**：主题可选列表补上 `miku-green（大葱绿）`。
- **画质菜单等宽字体**：`quality-menu.conf` 的 `style_ass_tags` 由 HarmonyOS Sans SC 改回 `Noto Sans Mono CJK SC`，保持多列对齐。
- **安装器版本**：`VantaInstaller.csproj` 由 `0.2.0` 提升到 `0.3.0`（本轮关联重写 + 主题功能），行尾统一为 LF。
- **编码/行尾**：本次涉及全部文件 UTF-8 无 BOM、LF；`git diff --check` 通过；未打包、未构建，字体/安装结构大改动 Gate 继续有效。

### 2026-08-11 会话：发布脚本重构——每子包独立构建（未打包、未发布）

- **背景**：原 `build-release.ps1` 把 01 Base 与 02 Extras 耦合在一个脚本，02 只能整体 `-SkipExtras`，无法单独构建任一子包；03/04/05 虽已独立但命名不统一。
- **新结构**（根目录，统一 `build-NN-*` 命名，全部 `-Version` 必填 + `-OutputDir` 可选，默认 `release`）：
  - `build-01-base.ps1`：01 播放核心 + 运行时 + 基础配置（含 `.vanta-version`、内置字体、排除 backup/window_state/script-assets 保留）。
  - `build-02-extras.ps1`：02 着色器 + VapourSynth + Python + 工具（保持 1900MB 分卷）。
  - `build-03-fasterwhisper.ps1`：由 `build-fasterwhisper-public.ps1` 重命名（git mv 保留历史），内容不变。
  - `build-04-lsfg.ps1`：由 `build-lsfg-public.ps1` 重命名（git mv 保留历史），内容不变。
  - `build-05-config.ps1`：由 `build-config-public.ps1` 重命名（git mv 保留历史），内容不变（含 fonts/licenses 排除、.vanta-version 排除）。
  - `build-full-private.ps1`：保留原名（合并包而非子包），逻辑不变。
  - `build-all-packages.ps1`：01→05 顺序调用子脚本 + `-IncludePrivate`；子脚本只清理各自暂存目录，总入口末尾统一删除 `build/`。
- **删除**：`build-release.ps1`（含其上轮未提交的 backup 排除逻辑，已完整并入 `build-01-base.ps1` 的 `Invoke-CopyConfig`）。
- **README**：`打包脚本`章节更新为 6 个独立脚本 + 总入口说明。
- **验证**：7 个脚本 PowerShell 5.1 AST 解析全部通过；全部 UTF-8 无 BOM、LF；`git diff --check` 通过。
- **实跑验证**：`build-01-base.ps1 -Version 9.9.9 -OutputDir tmp\buildtest-01` 实际构建成功（103.6 MB），包内 `.vanta-version=9.9.9` 无换行、`portable_config\fonts\HarmonyOS_*` 与 `licenses\HarmonyOS-Sans-SC-LICENSE.md` 均在、`backup/` 与 `window_state.conf` 均排除；验证后测试产物与 `build/` 已清理，未触碰 `release/`。
- **待用户处理**：《发布流程.md》第 78～86 行仍引用旧脚本名（`build-release.ps1` 等），按规则 agent 不修改该文件，需项目所有者同步更新。03/04/05 为重命名未实跑，建议正式发布前完整跑一次 `build-all-packages.ps1 -IncludePrivate`。

### 2026-08-11 会话：发布流程更新 + 全量构建测试（版本号 9.9.9，输出 tmp\buildtest-9.9.9）

- **《发布流程.md》更新（用户指示）**：第 4.1 节子包调用链改为 `build-01-base.ps1`（01）→ `build-02-extras.ps1`（02）→ `build-03-fasterwhisper.ps1`（03）→ `build-04-lsfg.ps1`（04）→ `build-05-config.ps1`（05）→ `build-full-private.ps1`（仅 `-IncludePrivate`）；补充各子包可独立构建及 `-OutputDir` 说明；`.vanta-version` 写入/排除段落同步更新脚本名。
- **五个公开包实跑**（`-Version 9.9.9 -OutputDir tmp\buildtest-9.9.9`，全部退出 0）：
  - 01 Base 108,585,306 B（103.6 MB）；02 Extras 分卷 1,992,294,400 + 781,608,366 B（1900 + 745.4 MB）；03 FW 1,476,001,985 B（1408 MB）；04 LSFG 3,197,543 B；05 Config 5,104,891 B（4.9 MB，字体已排除）。
- **包内容审计（防误排除）**：以 7z `-slt` 列表对三个公开包逐一断言——
  - 01：今天改动的 24 个 portable_config 文件（含 uosc-themes.json、theme.lua、startup-logo-bounds.lua）全部在包内；`portable_config\fonts\` 8 个文件（含 HarmonyOS Regular/Bold）、`licenses\` 1 个授权、`script-assets\` 679 个启动素材均在；`.vanta-version` 存在；`backup/` 与 `window_state.conf` 无。
  - 05：今天改动的 24 个文件全部在包内；fonts/licenses/script-assets/backup/`.vanta-version`/window_state 全部排除，无误含。
  - 04：`lsfg_control.lua`、`start-mpv-lsfg.ps1`、`Lossless.dll`、`lsfg-vk-layer.dll`、`research/UPSTREAM.md` 均在。
  - 02：着色器、VapourSynth、Python、工具、EXTRAS-README 关键项均在，未误含 fonts。
  - 01 包内 README.MD 与 .gitignore 已随根目录最新版复制。
- **解析注意事项**：7z 26.02 对 solid 归档的表格输出在文件行省略 Compressed 列、且 stdout 为 GBK 编码；审计改用 `7z l -slt` + Python 解析 `Path = ` 行（GBK 解码）最可靠。曾出现的“MISS”均为解析脚本问题，非包内容问题。
- **状态**：五个公开包已生成到 `tmp\buildtest-9.9.9` 供用户实测；未触碰 `release/`，未构建个人全量包，未发布。正式发布前建议按流程完整跑 `build-all-packages.ps1 -IncludePrivate` 并做 7z t / SHA-256 核验。

- **拆分无损复核（机械对比）**：取回 HEAD 的 `build-release.ps1`，用脚本提取新旧两侧全部“复制源”集合（Copy-IfExists / Invoke-CopyTo / 数组 / foreach / pyd 通配 / 目录整体复制）做差集——01 Base 丢失 0 项、02 Extras 丢失 0 项；helper 函数 `Invoke-CopyTo`、`Copy-IfExists`、`Remove-GeneratedArtifacts` 逐字一致；`Invoke-CopyConfig` 仅多出上轮有意新增的 backup 排除；`Invoke-Pack` 仅移除 `-Split` 开关（01 固定不分卷、02 固定 `-v1900m` 分卷，属设计调整）；EXTRAS-README 文本逐字一致；`.vanta-version` 写入、7z 检查、生成物清理均保留。结论：拆分未丢失任何应打包文件。

### 2026-08-11 会话：VantaInstaller v0.3.0 Release 构建（未发布）

- **命令**：`dotnet publish src\Vanta.Installer\Vanta.Installer.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true -o publish\win-x64`（dotnet 10.0.301），0 警告 0 错误，退出码 0。
- **产物**：`VantaInstaller\publish\win-x64\VantaInstaller-win-x64-v0.3.0.exe`（67,648,516 字节 ≈ 64.5 MB，单文件自包含压缩，免 .NET 运行时）；与 `VantaInstaller.exe` 的 SHA-256 完全一致（`575d3415…c32df7`）；旧 `v0.2.0` 产物保留在同目录未删除。
- **启动验证**：`Start-Process -WindowStyle Hidden` 启动 4 秒后进程存活（PID 5800），确认 Release 单文件版可运行，测试进程已关闭。
- **状态**：仅本地构建，未上传 GitHub Release，未触发发布流程；按 4.1 安装器独立构建，不提升 mpv 包版本号。

### 2026-08-11 20:28 会话：uosc 窄窗口自适应与播放列表计数字重

- **根因定位**：当前底栏由原 32px/8px/2px 调整为 36px/18px/10px，并加入更多常驻控件；尺寸只乘 DPI/全屏比例，不随窗口宽度变化。速度滑块已经在时间轴上方独立居中，但 `Controls` 仍为它保留最大约 164px 的横向占位；1172px 截图下两个弹性 `space` 被压为 0，播放键居中补偿不执行，理论偏移 -69.99px，与截图约 -68～-70px 一致。
- **浮动速度布局**：为 `Controls` 新增 `floating` sizing；速度滑块继续由底栏提供自适应宽高，但不再推进底栏横向流。当前 `uosc.conf` 删除 speed 后已失效的 `gap:0.12` 与 `reserve:0.20` 幽灵占位；`reserve` 解析能力保留，兼容其他自定义布局。
- **窄窗口缩放**：新增 `controls_compact_threshold=1280` 与 `controls_compact_min_scale=0.6`。按扣除 HiDPI 后的逻辑窗口宽度平滑缩放 controls size/spacing/margin，阈值为 0 时可关闭；HiDPI 与 `scale`/`scale_fullscreen` 仍正常叠加。
- **布局仿真**：当前全控件、章节与播放列表均存在时，1172px 为 33px 控件、播放键偏移 0；用户默认 1080px 窗口为 30px、偏移 0；960px 为 27px、偏移 0；800px 为 23px、偏移 0。640px 以下受最低点击尺寸约束，允许逐步隐藏外围控件。
- **左上角计数**：`TopBar` 的 `当前位置/总数` 改为左侧当前位置常规字重、右侧总数粗体，保留斜杠/总数 90% 字号；宽度测量补入此前遗漏的 `/`，避免两位数时胶囊过窄。
- **验证**：4 个 Lua 文件经 LuaJIT `loadfile` 语法检查通过；完整配置以两段视频组成播放列表实跑，退出码 0、无 Lua/runtime/fatal；`git diff --check` 无空白错误；涉及文件全部 UTF-8 无 BOM、LF。未构建、未打包、未发布。
- **Git 状态**：`master` 领先 `origin/master` 1 个提交，工作树仍含今日整批未提交改动；本次新增修改集中在 `uosc.conf`、`main.lua`、`Controls.lua`、`Speed.lua`、`TopBar.lua` 及 HandShake 记录。

### 2026-08-11 20:31 会话：uosc 全局渐隐距离按分辨率与窗口自适应

- **问题**：`proximity_in=80`、`proximity_out=160` 原本直接作为 OSD 坐标像素使用；1080p 全屏合适，但 1440p/4K 相对范围偏小，小窗口则相对覆盖区域过大、容易到处触发。
- **方案**：新增 `proximity_adaptive`、`proximity_scale_min`、`proximity_scale_max`。开启后把 80/160 视为 1920×1080 全屏基准，实际比例取 `min(窗口宽/1920, 窗口高/1080)`，默认限制在 0.35～2.0；同时使用宽高归一化可避免超宽屏或竖屏按单一边长过度放大。
- **实际距离**：1920×1080=80/160；2560×1440≈106.7/213.3；3840×2160=160/320；1080×720=45/90；用户截图 1172×658≈48.7/97.5；640×360 触及下限后为 28/56。
- **边界**：仅作用于 `Element:update_proximity()` 的全局渐显/渐隐范围；media info 与速度滑块靠近时间轴时的 2～9px 局部同步渐隐仍独立使用 `state.scale`，未被分辨率比例重复放大。
- **验证**：LuaJIT 语法检查通过；完整配置双文件播放列表实跑退出码 0、无 Lua/runtime/fatal；目标文件 `git diff --check` 通过。未构建、未打包、未发布。

### 2026-08-11 20:40 会话：播放列表计数统一粗体与左上角标题点击诊断

- **计数样式**：按用户反馈将左上角 `当前位置/总数` 的两侧数字、斜杠统一为同一字号和粗体；文本宽度测量同步使用 bold，避免粗体字符超出胶囊。
- **标题点击用途**：当前 `top_bar_alt_title_place=toggle` 会给主标题注册 `primary_click`，用途是在 mpv `title` 与 `media-title` 间切换。该文件两者相同或互相包含时，uosc 去重后备用标题为空，点击只翻转不可见状态，因此视觉上无效果。
- **拖动冲突**：uosc 光标框架规定 `primary_click` 区默认禁止 VO 窗口拖动，所以即使无备用标题，主标题点击区仍会抢占拖动；全局 `MBTN_LEFT` 绑定为暂停并闪烁暂停指示器，用户看到的重复暂停图标来自两套鼠标处理在该区域的交互，并非标题功能。当前章节行另有点击区，正常用途是打开章节菜单。
- **范围**：本轮只按明确要求改计数样式，未擅自改变标题点击/拖动行为；后续可选择仅在备用标题确实存在时注册切换区，或关闭 toggle 让主标题用于拖动。
- **验证**：TopBar LuaJIT 语法、目标 diff 空白检查和双文件播放列表实跑均通过，退出码 0、无 Lua 运行时错误。未构建、未打包、未发布。

### 2026-08-11 20:42 会话：关闭 WebUI 启动地址 OSD

- **来源定位**：`simple-mpv-webui/main.lua` 在首次 `file-loaded` 时通过 `mp.osd_message` 显示 `[webui] v3.0.0` 与监听地址，持续 5 秒；已有官方配置项 `osd_logging` 控制，无需修改第三方脚本。
- **配置调整**：`portable_config/script-opts/webui.conf` 将 `osd_logging=yes` 改为 `no`，并补充说明。WebUI 仍启用、端口仍为 8060、IPv4 监听保持不变；启动地址仍可写入控制台，仅不再覆盖播放器左上角标题。
- **验证**：完整配置单文件实跑退出码 0；配置 diff 空白检查通过，文件保持 UTF-8 无 BOM、LF。未构建、未打包、未发布。

### 2026-08-11 20:49 会话：恢复并下移 WebUI 启动地址 OSD

- **用户决定**：WebUI 的局域网访问地址提示有实用价值，恢复显示，但不能覆盖 uosc 左上角标题。
- **独立定位**：`simple-mpv-webui/main.lua` 新增 `log_startup_osd()`，通过 `osd-ass-cc` 与 ASS `an7/pos` 只定位“启动成功”提示；默认逻辑坐标为 x=20、y=72，并乘 `display-hidpi-scale`。普通 WebUI 错误继续使用原生 OSD 位置，避免严重信息被固定在较低位置。
- **配置接口**：`webui.conf` 恢复 `osd_logging=yes`，新增 `startup_osd_offset_x=20`、`startup_osd_offset_y=72`。用户可只改 y 为 84/96 继续下移，无需修改 Lua。
- **验证**：WebUI LuaJIT 语法、目标 diff 空白与 UTF-8 无 BOM/LF 检查通过；完整配置单文件实跑退出码 0、无 Lua/runtime/fatal。未构建、未打包、未发布。

### 2026-08-11 20:52 会话：微调 WebUI 启动提示纵坐标

- 用户实机确认 y=72 过低；`webui.conf` 与 WebUI 脚本内置默认同步调整为 `startup_osd_offset_y=42`，x=20 不变，避免配置缺失时位置回跳。
- WebUI LuaJIT 语法与目标 diff 空白检查通过；需重启 mpv 观察。未构建、未打包、未发布。

### 2026-08-11 20:57 会话：章节菜单加入进度条章节标记开关

- **菜单入口**：uosc `chapters` 自更新菜单首项新增“显示进度条章节标记”，带 bookmark 图标、已开启/已关闭提示、active 勾选/强调状态及下方分隔线；章节列表从第二项继续显示。
- **状态复用**：菜单项直接调用现有 `chapter_display` 切换函数，继续复用 `Ctrl+Shift+C`、`user-data/uosc/chapter-display`、时间轴 opacity 更新和 `uosc.conf` 持久化，不建立第二份状态。
- **交互优化**：`create_self_updating_menu_opener` 补齐对 Menu 已有 `keep_open` 字段的支持；开关点击后菜单保持打开并立即重建条目，勾选和提示同步变化。普通章节点击仍跳转并关闭菜单。
- **选中位置**：初次打开菜单时显式将选择定位到当前章节（考虑首项开关后的 +1 偏移）；无当前章节时定位到开关。
- **验证**：LuaJIT 语法、UTF-8 无 BOM/LF 和 `git diff --check` 通过；IPC 实测章节菜单打开成功，状态 `yes → no → yes`，首次切换后菜单仍为 `chapters`，最终恢复原配置 `chapter_display=yes`；测试进程已清理。未构建、未打包、未发布。

### 2026-08-11 21:06 会话：uosc DPI/固定像素只读审计

- **审计范围**：只读检查 uosc 的坐标、尺寸、边距、命中区、描边、拖动阈值和自定义组件；未修改播放器代码。主体控件、media info、速度胶囊位置、菜单基本尺寸、顶栏、音量、圆角和文字描边大多已使用 `state.scale`。
- **高优先级缺口**：
  - `Timeline.progress_size/min_progress_size` 直接使用 `options.progress_size`，未乘 DPI；200% 时细进度仍为 2px 而非 4px。
  - `Timeline.chapter_size=max(...,3)` 的最小值未缩放；当前 `timeline_size=12` 时 100% 与 200% 都落到 3px，章节双三角基本不随 DPI 增长。A-B 标记的最小半径 8、尖端 ±3 和边框也未缩放。
  - Timeline 纵向定位仍按 `controls_size/margin × state.scale` 计算，没有复用新增的小窗 `controls_compact_scale`；1080px 窗口实际 controls 为 30/15，但 Timeline 仍按 36/18 预留。
  - TopBar 点击区继续减原始 `options.proximity_in`，没有使用自适应后的有效距离；4K/小窗下可见范围与命中范围不一致。
  - 缩略图边框 `max(2,state.radius/2) × state.scale` 对已经缩放过的 `state.radius` 再乘一次 DPI，属于重复缩放；200% 下约 14px，合理值约 7px。
- **中优先级缺口**：时间轴 heatmap 高度 40/裁切 10、hover 水平容差 24、拖拽判定 5、Controls/Timeline 空间阈值 10；菜单滚动槽 `-2/+1`、最小滑块 40、标题内缩 2/3、提示字号差 1；Speed 刻度 1/1.5 和中心指针底边 2；BufferingIndicator 基础尺寸 30。以上应分别按 `state.scale`，其中菜单/速度的 1px 发丝线可保留物理像素。
- **应保留固定物理像素**：Timeline 的 0.5px 像素中心采样、部分 `+1` 防空矩形判断、真正的 1px 发丝边框、`min_width_px` 显式像素模式和鼠标历史时间阈值；这些不是 DPI 漏适配。
- **建议顺序**：先建立共享的 `controls_scale` 与 effective proximity 接口，再修 Timeline 章节/进度/A-B/缩略图，最后统一菜单与 Speed 的装饰常量；分两步实机验证 100%/150%/200% DPI，避免一次性放大所有细线导致界面变粗。
- **状态**：本轮仅报告，未构建、未打包、未发布；工作树仍含今日整批未提交修改。

### 2026-08-11 21:28 会话：提交基线并完成 uosc DPI 适配

- **基线提交**：将此前安装关联、VantaInstaller、发布脚本、主题、字体及 uosc 交互等已验证改动提交为 `0721fb6 feat: 完善安装关联、发布构建与 uosc 交互`；明确排除 `portable_config/backup/` 与 `portable_config/script-opts/backup/`。
- **共享缩放接口**：`lib/utils.lua` 新增底栏专用 `get_controls_scale()`，统一叠加 `display-hidpi-scale`、uosc scale/fullscreen scale 与窄窗口 compact scale；构造阶段无真实 OSD 尺寸时回退 `state.scale`。新增 `get_effective_proximity_distances()`，由 Element 与 TopBar 共同复用，避免渲染渐隐和点击命中采用不同距离。
- **时间轴 DPI 修复**：Timeline 的控件尺寸、边距和侧边距复用底栏缩放；细进度、闪现最小进度、章节双三角、A-B 柄宽、热力图高度/裁切、缩略图拖动阈值均按 DPI 缩放。修复缩略图边框对已缩放 `state.radius` 再乘一次 DPI 的问题（当前 border_radius=7 时 200% 从错误约 14px 回到 7px）。
- **次级组件**：菜单提示字号差、拖动阈值、滚动槽/滑块最小高度、标题与搜索框内缩改为逻辑像素；速度滑块无 media info 时的高度兜底复用底栏缩放；BufferingIndicator 的 30px 基准按 DPI 缩放。保留 Timeline 半像素中心、Speed 刻度、搜索光标偏移及 ASS 1px 发丝线等物理像素语义。
- **配置注释**：`uosc.conf` 明确 UI 配置值为逻辑像素并自动乘 `display-hidpi-scale`；章节标记说明由过时的“暗夜蓝”改为主题色。用户指定的 `window_size_position.conf size=1080x720` 保持不变。
- **DeepSeek 复核**：使用 DeepSeek v4 Flash 子代理只读复核固定像素、重复缩放、共享接口加载顺序和风险；确认接口加载顺序安全、旧 proximity 局部函数无残留，并据此完成全部 P0 项及一致性 follow-up。
- **验证**：独立 uosc 在 scale=1/1.5/2 下分别实跑，均退出 0、无 Lua/stack/script-opts 错误；数值矩阵覆盖 1920×1080@100%、2880×1620@150%、3840×2160@200% 与 1920×1080@200% 小窗，断言全部通过；UTF-8 无 BOM、LF 与 `git diff --check` 通过。未构建、未打包、未发布。
- **测试注意**：一次完整配置测试的通用进程清理误关闭了当时存在的 mpv 主实例及 thumbfast；随后测试全部改为 `--no-config`、`--player-operation-mode=cplayer` 并按测试 PID 回收，避免再次影响用户进程。

### 2026-08-11 22:22 会话：Media Info 与速度滑块统一底栏窄窗口缩放

- **目标**：此前 MediaInfo 的字体、胶囊高度、间距和垂直偏移只使用 `state.scale`，窗口低于 1280 逻辑像素时仍保持全尺寸；Speed 虽由 Controls 获得紧凑宽度，但随后又用未 compact 的 MediaInfo 高度/字号覆盖，导致两者与底栏缩放不一致。
- **MediaInfo**：渲染几何统一改用 `get_controls_scale()`；覆盖字体、胶囊高度/圆角/内边距、分组间距、字距、时间轴偏移、画面内缩及渐隐命中 padding。`get_height()`、`get_font_size()`、`get_center_y()` 与实际 render 复用相同比例，保证 Speed 碰撞检测拿到真实尺寸。
- **Speed**：字号增量、无胶囊兜底高度、时间轴备用间距、双行碰撞间距、刻度内缩和速度文字偏移统一改用 controls scale；速度宽度继续由 Controls 的 floating 尺寸提供，因此宽高都会跟随同一 compact 比例。
- **边界保留**：MediaInfo 文字描边与 Speed 文字描边继续按 `state.scale`，与底栏按钮一致，避免小窗口把描边压得过细；时间轴 bar height 继续复用 Timeline 的 `state.scale` 公式，物理发丝线未修改。
- **验证**：独立 uosc 在 960×540 窗口、scale=1/1.5/2 下均退出 0 且无 Lua/stack/script-opts 错误；数值矩阵覆盖 1080 默认窗口、100%/150%/200% 全屏、200% 小窗口和 60% compact 下限，全部断言通过。未构建、未打包、未发布。
- **工作树边界**：用户自行修改的 `uosc.conf`（`proximity_scale_min=0.8` 及其说明文字）保持未暂存、未改写；两个 backup 目录继续不跟踪。

### 2026-08-11 22:49 会话：统一窄窗口缩放下限为 75%

- **用户决定**：底栏、MediaInfo 与 Speed 不拆分下限，继续共用 `controls_compact_min_scale`；默认值与实际配置由 0.6 统一提升为 0.75。
- **实际曲线**：≥1280 逻辑像素为 100%；1080px 为 84.375%；≤960px 固定为 75%。最低状态下 controls 36→27px、MediaInfo 字号 14→11px、胶囊高度 27→20px，避免原 60% 下的 8px/16px 过小显示。
- **文件**：同步更新 `portable_config/scripts/uosc/main.lua` 内置默认值和 `portable_config/script-opts/uosc.conf` 实际配置，不新增 MediaInfo/Speed 私有选项。
- **验证**：尺寸矩阵覆盖 1280/1080/960/800/640px 与 200% DPI 小窗口，断言 compact 不低于 0.75；独立 uosc 在 800×450、scale=1/2 下退出 0、无 Lua/stack/script-opts 错误。未构建、未打包、未发布。
- **工作树边界**：用户写入 `uosc.conf` 的 `proximity_scale_min=0.8` 说明文字继续保留为未提交修改；backup 目录不跟踪。

### 2026-08-11 22:52 会话：音量条复用统一窄窗口缩放

- **实现**：Volume 容器宽度/高度、窗口边缘间距、悬浮背景外扩，VolumeSlider 的配置边框与 100 刻度命中 padding 均改用 `get_controls_scale()`；轨道、把手、数字和静音按钮继续由容器尺寸派生，因此整体与底栏、MediaInfo、Speed 同步缩放。
- **边界**：音量文字描边和全局圆角仍沿用 `state.scale/state.radius`，与底栏按钮一致，避免小窗口把发丝线压得过细；不新增音量专用下限。
- **尺寸**：volume_size=40 时，1280px=40、1080px=34、≤960px=30；200% DPI 的 960 逻辑像素小窗为 60px，统一受 75% compact 下限约束。
- **验证**：尺寸矩阵覆盖 1280/1080/960/800/640px 与 200% DPI 小窗口；独立 uosc 在 800×450、scale=1/2、volume=right 下退出 0，无 Lua/stack/script-opts 错误。未构建、未打包、未发布。
- **工作树边界**：用户的 `proximity_scale_min=0.8` 说明文字继续保持未提交；backup 目录不跟踪。

### 2026-08-13 00:15 · VantaInstaller v0.3.1 镜像更新收尾

- **修改**：`MirrorRegistry.All` 移除 `ghfast.top`、`mirror.ghproxy.com`、`ghproxy.homeboyc.cn`；补入 `gh.xxooo.cf`；列表末尾固定加入 `dl.loliland.cn`（AerithDream 下载加速，自建）。
- **验证**：针对 v1.5.1 Release 资产的 Range 测试中，官方、`gh-proxy.com`、`ghproxy.net`、`gh.xxooo.cf`、`dl.loliland.cn` 均返回 `206`、正确 `Content-Range` 与 `Accept-Ranges`；未将 DNS/TLS/403/404 或短窗口吞吐不完整的候选纳入注册表。
- **安装器**：`VantaInstaller` 版本提升至 v0.3.1，镜像探测与更新请求 User-Agent 同步；Release 单文件构建 0 警告、0 错误，最终产物 SHA-256 为 `04F43D321755F44DA8BC1CF834981FD4BCD74E9EB2A5AFA88C6EC83D2F1902B0`。
- **发布边界**：mpv v1.5.1 包和公开 Release 未改动；README 仍指向当前公开的 v0.3.0，v0.3.1 仅作为本地待附加安装器产物记录。
- **Git**：本次源码与记录改动待提交；`portable_config/backup/`、`portable_config/script-opts/backup/` 为既有未跟踪目录，继续排除。

### 2026-08-13 01:35 · VantaInstaller v0.3.2 下载体验与测速样本更新

- **下载队列**：修复下载中开始按钮因异步命令默认禁止并发而灰掉的问题；StartDownloadCommand 允许并发触发，下载进行中勾选新资产并再次点击即可追加队列。排队项可取消勾选，停止只清理当前选中/排队/活动项目的未完成残留。
- **实时速度**：Aria2Service 解析 aria2 摘要的 DL: 字段并发出速度事件；资产行展示单项速度，进度条右侧展示总速度，完成/失败/停止时清零。
- **测速样本**：ProbeMirrorsAsync 每次重新查询最新正式 Release，固定选择 05-mpv-config-*.7z；当前 API 样本为 05-mpv-config-v1.5.1.7z。用户最终确认采用最新 Release 的 05 包，不再使用 Base 包样本。
- **Aria2 调整**：加入 --no-conf、连接数/重试/超时/断点续传/无预分配及稳定输出参数；没有直接将 Aria2 Next 二进制加入包，避免未经确认改变运行时与许可证边界。Motrix Next 官方实现采用 Aria2 Next sidecar、持久会话和 RPC 管理，与当前按资产启动 aria2c 的轻量实现存在架构差异。
- **验证**：dotnet build -c Release --no-restore 与 dotnet publish -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true 均通过，0 警告、0 错误；启动探针 4 秒存活后按 PID 回收。VantaInstaller-win-x64-v0.3.2.exe 大小 67,652,806 字节，SHA-256 BC9E75147ADDA714193DA0AF24AA261570760BCA458961194A05643D7E2A781D。
- **发布边界**：未执行 mpv 包构建、未上传 Release；mpv v1.5.1 与公开安装器 v0.3.0 不变。源码/记录待提交；两个 backup 目录继续保持未跟踪。

### 2026-08-13 10:43 · VantaInstaller 下载核心替换为 Aria2 Next

- **故障根因**：复现旧 aria2 1.37.0 在 `--max-connection-per-server=64` 下立即退出；旧核心允许范围仅 1–16，因此此前对齐 Motrix Next 的 64 连接参数反而令所有下载失败。
- **核心替换**：内置 Aria2 Next 2.5.5 Windows x64 官方资产，首次下载时释放到 `%LOCALAPPDATA%\VantaInstaller\engines\aria2-next-2.5.5`；缓存复用和释放完成后均校验 SHA-256 `554F2F81CA53731DC9E01710CFB16081A34759F3276FF16EB4B12656C1B6E5B9`，不再搜索 PATH、旧 aria2 或在线拉取 1.37.0。
- **授权边界**：新增 `VantaInstaller/THIRD-PARTY-NOTICES.md`，GPL-2.0-or-later 全文作为资源嵌入并在引擎目录释放为 `COPYING.txt`；官方二进制未修改。
- **Motrix Next 对照**：采用其当前默认的单文件 64 分片、单服务器 64 连接，并将文件分配改为 `trunc`；保留 HTTP keep-alive。VantaInstaller 继续顺序处理资产队列，避免多个大包各自 64 连接并发争抢带宽；未引入对单文件持续吞吐无实质帮助的常驻 RPC 生命周期。
- **稳健性**：进程参数改用 `ProcessStartInfo.ArgumentList`，消除目录、文件名或 URL 中空格/特殊字符的二次解析问题；所有非零退出码均判定失败并附最近输出，不再把残留的部分文件误判为成功；诊断队列限制为最近 20 行。
- **实测**：最新 05 包完整下载成功（5,114,786 字节，退出码 0）；通过服务层下载 04 包到含空格目录/文件名成功（3,197,223 字节，SHA-256 与 Release 记录一致）；01 包 20 秒短测建立 64 连接，速度由约 1.5 MiB/s 上升至峰值约 7.5 MiB/s。
- **构建**：Release build 与自包含压缩单文件 publish 均为 0 警告、0 错误；启动探针 4 秒存活。最终复构建的 `VantaInstaller-win-x64-v0.3.2.exe` 大小 69,637,539 字节，SHA-256 `E031783BA5A30AA2A965FAB3F04168342917A156E40763A759630224D0B33E8C`。
- **发布边界**：未构建 mpv 包、未上传 Release、未改 mpv v1.5.1；本次安装器源码、二进制资源和记录待提交，两个 backup 目录继续保持未跟踪。

### 2026-08-13 11:22 · VantaInstaller 安装前 SHA-256 风险校验

- **用户规则**：每次安装必须先校验，但校验风险是软拦截；全部通过时直接继续，哈希不一致、文件不可读、文件缺失或无法取得可信摘要时必须提醒，默认取消，用户仍可明确选择忽略风险继续安装。
- **可信来源**：`UpdateService` 读取 GitHub Release API 资产的 `digest=sha256:...`，新增按包版本查询对应 tag 的能力；不维护易过时的内置哈希表。网络/API 不可用或旧 Release 无 digest 时记为缺少可信哈希，同样进入风险确认。
- **校验链路**：`PackageIntegrityService` 使用 4 MiB 顺序异步缓冲逐文件计算 SHA-256；校验位于目标目录创建、升级备份和 7-Zip 解压之前。核心层未提供确认回调时默认拒绝继续，避免命令行或未来入口静默绕过。
- **分卷修正**：修复 `PackageScanner` 的分卷 `Files` 未回写且入口分卷被临时列表重复加入的问题；02 现在准确列出 `.001/.002`，两卷均独立校验。
- **界面**：校验占整体进度前 10%，显示当前文件和文件内百分比；风险弹窗列出每个问题文件和原因，并明确建议重新下载，默认按钮为“否”。用户选“是”后日志记录 `[高风险继续]`。
- **验证**：本地 v1.5.1 的 02 两卷共约 2.6 GiB 均与 GitHub digest 一致，计算约 3.2 秒；字节损坏样本判定 `Mismatch`，无摘要样本判定 `MissingReference`；引擎级拒绝测试得到 2 个风险项，确认目标目录未创建且没有进入解压。
- **构建**：Release build/publish 均 0 警告、0 错误，最终单文件启动探针 4 秒存活；`VantaInstaller-win-x64-v0.3.2.exe` 大小 69,644,904 字节，SHA-256 `3550985CC380678239F28ACC7EC515E39F57E86D8111D600CCC8F504C8E2485F`。
- **边界**：此前 evafast 1.5×/3× 跳变只读确认是字幕限速设计，未修改；未构建/发布 mpv 包、未上传 Release，两个 backup 目录继续不跟踪。

### 2026-08-13 11:24 · 一键更新脚本与着色器功能去留评估

- **范围**：只读审计 `manager.lua`、`manager.json`、`manager-update.ps1`、`input.conf` 入口、构建脚本和现有 manager 缓存；未修改功能文件。
- **安全性**：当前更新器不是直接覆盖器。缺失文件不安装、上游删除不删除本地文件；首次本地/上游不同会保护本地，后续依赖旧上游基线三方合并，覆盖前有备份和冲突候选。uosc、uosc_danmaku、stats、起播 Logo和 Vanta 自定义脚本均不在更新源中。
- **当前实测**：发布构建明确排除 `portable_config/cache`，当前也无 manager state；DryRun 对 17 个源（15 个启用）得到 `UPDATED=0/MERGED=0/PROTECTED=5/ERROR=0`，保护 hdr-mode、trackselect、sub-fastwhisper 和 webui 两个文件。所有源均 `install_missing=false`。
- **风险与价值**：自动三方合并只能证明文本无冲突，不能验证高度定制后的语义、配置和菜单引用；着色器目录与 `input.conf` 菜单强耦合，单独更新同名 GLSL 无整体验证。该功能还依赖包外系统 Git，并会绕过 Vanta 的版本化发布、安装前哈希和回归验证，形成同版本不同内容。当前 DryRun 又无任何实际可更新文件，用户入口价值很低。
- **建议**：不再面向普通用户保留“工具 → 一键更新脚本和着色器”；保留 manager 源码作为维护者上游审计/候选合并工具，默认仅 DryRun，禁用着色器源或拆成独立审计入口。正式脚本/着色器更新只经人工复核后进入 Vanta 版本包。

### 2026-08-13 11:36 · 撤下用户更新入口并降级为维护者审计工具

- **普通入口撤下**：删除 `input.conf` 中 `M` 快捷键及“工具 → 一键更新脚本和着色器”菜单标记；全局检索确认不再存在旧 `manager-update-all` 消息和菜单文本。
- **退出播放器运行面**：原 `scripts/manager.lua` 移到 `script-modules/MAINTAINER-ONLY-WARNING-upstream-audit.lua`，因此不会被 mpv 自动加载；只保留无按键的 `maintainer-audit-upstreams-read-only` 显式消息供维护者按需加载脚本后调用。
- **明确警示命名**：原 `manager-update.ps1`、`manager.json` 分别改为 `MAINTAINER-ONLY-WARNING-upstream-audit.ps1`、`MAINTAINER-ONLY-WARNING-upstream-sources.json`；AGENTS/CLAUDE 结构说明同步更新。
- **默认只读门禁**：PowerShell 无参数时强制 DryRun，不写 state/report/baseline、不合并或覆盖；只有显式 `-ApplyReviewedChanges` 才可应用。`-DryRun` 与应用开关同时使用会报错。DryRun 临时 staging 自动清理，空缓存目录也删除。
- **验证**：LuaJIT 语法、PowerShell 解析通过；evafast 单源默认调用退出 0、`state_written=false/report_written=false/cache_exists=false`；完整 portable_config 播放两帧退出 0，日志无 dyn_menu/stack/load 错误，维护者 Lua 未自动加载，菜单引用为 0。模拟构建复制确认三个新文件会进入 01/05/全量配置，但旧文件均不存在。
- **边界**：未运行 `-ApplyReviewedChanges`，没有更新任何脚本/着色器或建立基线；未构建/发布 mpv 包，前序 VantaInstaller 工作树继续保留。

### 2026-08-13 11:40 · TAB 状态页补齐实际解码方式

- **根因**：`stats.lua` 已读取正确的 `hwdec-current`，但旧代码把 `no` 和空值都过滤，因此软解时整行消失，只剩 `current-gpu-context` 的“图形接口”，容易把渲染 API 误认为硬件解码状态。
- **修复**：视频区始终显示 `解码方式`；`hwdec-current=no` 显示“软件解码”，实际硬解显示“硬件解码（后端）”，初始化前显示“未知（解码器尚未初始化）”。该行不再依赖 codec-desc 是否存在。
- **消歧**：原“图形接口”改名“渲染接口”，明确它只代表 VO/GPU 上下文，不代表解码路径。
- **实测**：同一 H.264 文件在 `hwdec=no` 下属性为 `no`，`auto-safe` 为 `d3d11va`，显式 copy 为 `d3d11va-copy`；完整配置以 `d3d11va-copy` 播放通过，stats 无错误。LuaJIT 语法和 `git diff --check` 通过。
- **边界**：仅修改 `portable_config/scripts/stats.lua` 和记录，未改硬解配置、未构建或发布。
### 2026-08-14 12:57 · stats.lua 更换为 yosh-wang 汉化版（原版备份兜底）

- **需求**：用户提供 https://github.com/yosh-wang/mpv-stats.lua-zh-chinese-translation- ，要求换用其汉化版 stats.lua，原版不删、保留兜底。
- **兼容性核对**：GitHub 版是 mpv 内置 stats.lua（同步上游 de0f2f9，2026-02-10）的「自动翻译模块·全局替换版」，另集成 CPU/GPU 实时占用监控（PowerShell Get-CimInstance / nvidia-smi / typeperf 回退链，全部内置、无额外文件）；binding 名 `stats/display-stats`、`stats/display-stats-toggle`、`stats/display-page-*` 与 input.conf（i/I）及 osc_lazy.lua 底栏按钮联动一致；现有 `script-opts/stats.conf` 选项全部兼容，无未知选项警告。
- **改动文件**：
  - `portable_config/scripts/stats.lua`：GitHub 汉化版（112,050 字节 / 3002 行，UTF-8 无 BOM，CRLF→LF 对齐仓库规范）。
  - `portable_config/scripts/backup/stats-original-20260814.lua`：原版完整备份（68,978 字节，位于脚本目录下相对 backup，随 git 跟踪进包）。
  - `portable_config/mpv.conf` 第 526 行注释补充汉化版来源。
- **功能移植**：新版缺仓库自定义的 `user-data/stats/toggled` 状态同步（osc 底栏/lsfg_control.lua 依赖），已移植两处：`process_key_binding` 末尾按 `display_timer:is_enabled() and not oneshot` 写真实开关状态；启动时初始化为 false。
- **验证**：① 隔离加载 `--no-config --script=` 退出 0、无 Lua 错误；② 集成测试（临时 config-dir 含 `load-stats-overlay=no` + 真实 stats.conf）确认以 `stats` 名称加载、读取 stats.conf、无警告；③ bindlist 模式 stdout 输出中文按键页标题「活动按键绑定」；④ IPC 实测 `user-data/stats/toggled` 初始 false → toggle 后 true → 再 toggle 后 false，与 lsfg_control 预期一致。
- **差异说明**：README 所述 `toggle-stats-page-*`/`toggle-stats`/`close-stats` script-message 接口在当前 main 代码中不存在（本仓库仅用 script-binding，不受影响）；上游 `hwdec-current` 前缀由翻译表 `["HW:"]="硬解："` 覆盖，旧版内联「解码方式」行不再内联，功能等价。
- **边界**：未构建/发布 mpv 包、未上传 Release；仅配置目录改动，backup 目录与临时目录不跟踪。
### 2026-08-14 13:10 · 修复汉化版 stats 软解时解码方式被过滤

- **需求**：用户反馈更换为 yosh-wang 汉化版后，软解时 `hwdec-current=no` 仍被过滤，解码方式整行消失（与 2026-07-27/08-13 记录的旧版同源问题）。
- **根因**：新版保留上游 `append_property(s, "hwdec-current", ..., {no=true, [""]=true}, true)`，excluded 表把 `no`（软解）与空串一并过滤。
- **修复**：移植旧版已验证方案——视频区始终显示 `解码方式:`：`hwdec=no` 显示「软件解码」，有值显示「硬件解码（后端）」如 `d3d11va-copy`，未初始化显示「未知（解码器尚未初始化）」；该行不再依赖 codec-desc 存在，从 `if track and append(codec-desc)` 内移入 `if track` 内。
- **实测**：临时 config-dir + 日志钩子抓取 ASS 输出——软解 `hwdec-current=no` → `解码方式: 软件解码`；`--hwdec=d3d11va-copy` → `解码方式: 硬件解码（d3d11va-copy）`；加载无 Lua 错误。
- **边界**：仅改 `portable_config/scripts/stats.lua`（并记录），未构建/发布 mpv 包。
### 2026-08-14 13:30 · 新旧 stats.lua 同时打包 + 备份改放 scripts/backup

- **用户要求**：① 旧版 stats.lua 留在原文件夹（scripts/）内做相对 backup，不挪到项目根 backup；② 打包脚本确保新旧 stats.lua 都进包。
- **备份位置调整**：`portable_config/backup/stats-original-20260814.lua` → `portable_config/scripts/backup/stats-original-20260814.lua`（未忽略，随 git 跟踪）。
- **打包脚本**：`build-01-base.ps1`（Invoke-CopyConfig）与 `build-05-config.ps1` 在删除全部 backup 目录后，放行 `scripts/backup/stats-original-*.lua` 回构建目录，实现新旧 stats 同时进包；其它备份目录仍排除，不违背发布流程「backup 不进公开包」精神（stats 兜底是用户明确要求）。
- **实测**：临时 `-Version 9.9.9` 构建 01 与 05 包，`7z l` 均确认包含 `portable_config/scripts/stats.lua`（112,702 字节，新版）与 `portable_config/scripts/backup/stats-original-20260814.lua`（68,978 字节，旧版）；私用全量包为 01~05 合并，自动跟随。构建产物与 build/ 已清理。
- **边界**：本次仅提交功能/脚本改动与打包放行逻辑；未实际发布（未定新版本号、未建 Release）。
### 2026-08-14 13:45 · 备份目录两级约定：开发级 backup 随包保留，用户级不进包

- **用户设计**：项目根 `backup/` 为用户级备份（用户设置备份），不进包；`portable_config` 等 config 目录下的 `backup/` 为开发级备份（开发升级过程中淘汰但曾可用的脚本/配置，体积小），随包保留以便回滚。
- **打包脚本**：`build-01-base.ps1` / `build-05-config.ps1` 移除"删除全部 backup 目录"与"仅放行 stats"逻辑，改为保留 `portable_config` 下所有 backup（`backup/`、`script-opts/backup/`、`scripts/backup/`）进包；根 `backup/` 不在复制范围内，自然不进包。个人运行时状态 `script-opts/window_state.conf` 仍排除。
- **.gitignore**：取消忽略 `portable_config/backup/` 与 `portable_config/script-opts/backup/`（开发级备份可 git 跟踪、随版本化）；保留 `/backup/`（用户级）与 `/docs/worker*备份*.js` 忽略。
- **文档**：《发布流程.md》3.2 节新增"备份目录约定（既定发布内容）"说明（开发级进包不触发 Gate）、5 节新增备份约定核验项；AGENTS.md 重要约定新增第 7 条 Backup 两级约定。
- **实测**：临时 `-Version 9.9.9` 构建 01/05，`7z l` 确认包内包含 `portable_config/backup/mpvconf-*.conf`、`portable_config/script-opts/backup/uosc-theme-*.conf`（12 个）、`portable_config/scripts/backup/stats-original-*.lua`；私用全量包由 01~05 合并自动跟随。产物与 build/ 已清理。
- **边界**：本次为流程/脚本/约定修改，未实际发布（未定版本号、未建 Release）；《发布流程.md》按用户明确指示修改，仅补充 backup 约定，未改动既有流程规则。
### 2026-08-14 14:10 · VantaInstaller 暴露 uosc 子菜单弹出延迟（menu_submenu_delay）

- **背景**：用户反馈 uosc 菜单交互慢，定位为 `script-opts/uosc.conf` 的 `menu_submenu_delay`（保护性 0.3s 防误弹出）；用户已调至 0.1s，并要求在 VantaInstaller「mpv 调节」中暴露可调。
- **新增 `UoscConfigService.cs`**（Vanta.Core.Services）：读写 `uosc.conf` 的 `menu_submenu_delay`，保留注释与行序、缺失键追加、UTF-8/LF、目录自动创建；默认值 0.1。
- **SettingsViewModel.cs**：新增 `UoscMenuSubmenuDelay`（默认 0.1）、`UoscMenuModified`、`LoadUoscMenuSettings`、`RefreshUoscMenuModified`；`CanSaveMpvSettings` 纳入 uosc；`SaveMpvSettings` 一并写回 uosc.conf。
- **SettingsView.xaml**：mpv 调节卡片新增「菜单交互」分组（子菜单弹出延迟滑块 0~0.5s，步进 0.05s，显示秒数），说明文案：0 更跟手，调大避免快速扫过父菜单时误弹出。
- **uosc.conf**：`menu_submenu_delay` 0.3 → 0.1（用户实测值，与安装器默认一致）。
- **验证**：临时控制台单测 11 项全过（读取/替换键保留注释与其它键/0 整数格式/缺失键追加/缺失文件默认/自动建目录/重新加载）；`dotnet build -c Release` 0 警告 0 错误。
- **边界**：VantaInstaller 附属工具功能改动不触发发布 Gate；未递增安装器版本号、未 publish 重建、未上传。
### 2026-08-14 15:00 · uosc 底部迷你进度线（普通小窗口 1.2px 已播进度）+ 菜单开关

- **需求**：参考杳知 mpv 整合包 8.14「丝滑 Morph」的迷你进度线——普通小窗口播放时保留 1.2px 已播放进度，只显示主题色已播部分，不绘制未播放轨道/整宽底板；做成「其它」菜单开关，默认开启。
- **方案**：uosc 5.13 原生支持 `progress=windowed` + `progress_size` 迷你进度条，但仓库版 Timeline.lua 的 progress 绘制乘了 `visibility`（收起时=0 导致迷你线不显示），需移植杳知版的 `bar_visibility`/`track_visibility` 逻辑。
- **Timeline.lua**：`render` 新增 `has_minimized_progress`/`bar_visibility`/`track_visibility`——迷你进度时 progress 强制可见、轨道/加载条不绘制；`bar_height` 收起时跟随 `progress_size`（1.2px）、展开过渡到正常条高；圆形手柄仍跟随 visibility（迷你时不画圆点）。`decide_progress_size` 增加暂停（pause）、待机（is_idle）、播放结束（eof_reached）自动隐藏；新增 `on_prop_is_idle`/`on_prop_eof_reached` 钩子，`on_prop_pause` 触发重算。
- **main.lua**：新增 `mini-progress-toggle` script-message（切换 progress=windowed/never，持久化到 uosc.conf，发布 `user-data/uosc/mini-progress` 状态），参照 chapter-display-toggle 模板。
- **uosc.conf**：`progress=never` → `windowed`，`progress_size=2` → `1.2`（默认开启）。
- **input.conf**：`其它 > 底部迷你进度线 > 开/关`，快捷键 `CTRL+ALT+b`，带勾选状态。
- **验证**：luajit 语法通过；隔离环境端到端——初始 `user-data/uosc/mini-progress=yes` → `script-message mini-progress-toggle` 后变 `no` 且 uosc.conf 持久化为 `progress=never`，再 toggle 恢复 `windowed`；完整配置加载无 uosc 错误。测试中发现隔离环境缺 `script-modules/media-format-info.lua` 会导致 uosc 加载失败（测试环境问题，非代码问题）。
- **边界**：仅配置/脚本改动，未构建/发布 mpv 包；uosc 为仓库定制脚本，改动随包分发。
### 2026-08-14 15:30 · 修复迷你进度线位置与暂停行为

- **用户反馈**：① 迷你线与进度条同位置，悬浮在画面上而非播放器底部，影响观感；② 暂停时迷你线消失。
- **根因**：上一版只在 Timeline 收起位置（画面内 self.by，控制栏上方）显示迷你线；且加了暂停/待机/播放结束自动隐藏（用户不需要）。
- **修复（Timeline.lua）**：
  - `render` 中 `has_minimized_progress` 时，迷你线横向铺满窗口（bax=window_border, bbx=display.width-window_border），垂直贴到窗口底部（hit_bby=display.height-window_border）；进度几何改用 `bar_width = bbx-bax` 而非 `self.width`，展开时回到控制栏内嵌位置。
  - `decide_progress_size` 移除 pause/is_idle/eof_reached 隐藏条件，恢复仅按 progress 模式判断；移除 on_prop_is_idle/on_prop_eof_reached 钩子，on_prop_pause 恢复为 request_render。
- **验证**：隔离环境 + 真实 GPU VO + 渲染日志钩子——迷你线 `bax=1 bbx=1279 bay=717 bby=719`（窗口 1280x720），横向铺满、贴底 1.2px、progress 随播放推进、vis=0；暂停后迷你线仍显示且保持贴底。测试钩子未入库。
- **边界**：仅改 Timeline.lua，未构建/发布。
### 2026-08-14 16:00 · VantaInstaller 主题切换不再产生备份 + 清理历史堆积

- **问题**：`UoscThemeService.ApplyTheme` 每次应用主题都把整个 uosc.conf（约 18KB）复制到 `script-opts/backup/uosc-theme-<时间戳>.conf`，无数量上限——8/11 调试一次就积了 12 份，会无限增长。
- **修复**：主题切换只改 `uosc.conf` 的 `theme=xxx` 一行、不碰其它配置，色板注册表 `uosc-themes.json` 本身已版本化可随时换回，因此 **ApplyTheme 改为不再产生备份**（返回 void）；SettingsViewModel 提示文案去掉"备份：xxx"。
- **清理**：删除历史 13 份 `uosc-theme-*.conf` 残留（约 230KB，git 已跟踪 12 份 + 未跟踪 1 份），`script-opts/backup/` 现为空。
- **验证**：单测——应用主题前后 backup 文件数 0→0、theme 正确更新、`menu_submenu_delay`/`progress` 等其它行原样保留；Release 构建 0 警告 0 错误。
- **边界**：仅安装器逻辑与备份清理；mpv.conf 的 `MpvConfigService.Backup`（保存设置才触发、频率低）保持不变。uosc.conf `theme` 已为用户当前值 lava-orange（一并提交）。

### 2026-08-14 16:30 · 停止 LSFG 接入并改为四包结构

- **决策**：LSFG 深挖（10bit swapchain 格式转换、telemetry、present 节奏诊断）后仍无 SVP 的丝滑效果，用户决定整体放弃 LSFG 接入；SVP 方案本就通过 VapourSynth 接入 mpv，不受影响。
- **回退**：`git reset --hard e3813dd`（丢弃今天 7 个 lsfg 研究提交，保留 stats 汉化/迷你进度线/菜单延迟/备份约定/主题不备份等功能）。
- **废弃目录**：新建根 `trash/` 收纳全部 LSFG 相关文件（.gitignore 忽略、不进公开包）：build-04-lsfg.ps1、start-mpv-lsfg.ps1、lsfg_control.lua、research/lsfg-vk-win（183 文件）、lsfg-vk/、Lossless Scaling/、release/04-mpv-lsfg-addon-*.7z。
- **菜单/脚本**：input.conf 恢复 `CTRL+` `vf clr ""`、补帧菜单恢复「关闭补帧」+ mpv/VapourSynth 选项、移除 `user-data/lsfg` 状态条件；quality_status.lua 移除 LSFG 块。
- **打包**：04 LSFG 废除；`build-05-config.ps1` → `build-04-config.ps1`，公开包变为 01/02/03/04（04 = Config 最终覆盖层）；build-all-packages 构建四包；build-full-private 不再含 LSFG/Lossless Scaling。
- **流程/文档**：发布流程.md 改 01~04、移除 Lossless.dll 既定内容条款、新增根 trash 不进包约定；README、下载站 worker、.gitignore、AGENTS.md 同步。
- **验证**：全部 build 脚本 PowerShell AST 解析通过；quality_status.lua luajit 语法通过；git grep 确认跟踪文件无 lsfg 功能残留（历史记录保留）。
- **边界**：不构建、不发布；提交分三次（chore 回退/移除、build 打包脚本、docs 流程文档）。

### 2026-08-14 18:00 · 跟进杳知 8.13/8.14 起播徽章（新 SDR 徽章 + 位置稳定性修复）

- **素材**：对比杳知 8.14 包，差异仅 `logo-sdr-*` 24 bgra + manifest.json；替换为 8.13 新版 SDR 徽章（manifest v21→v23，body-only + 7 色彩虹框），旧素材 25 文件备份至 `script-assets/backup/startup-format-logos-sdr-v21-20260814/`。
- **脚本**：`startup-logo-bounds.lua` 移植 `merge_stable`；`startup-format-logos.lua` yaozhi 模式复检改为多次一致确认 + `bar_anchor_locked` 单文件锁定一次；后瞻稀疏复检吸收多次一致（两次黑边共识/两次无黑边共识，耗尽兜底）。
- **验证**：luajit 全过；merge_stable 单测通过；完整配置真实播放正常（SDR 徽章淡入、yaozhi 模式黑边样本无错误）；assets loaded 28 logos。
- **其他评估**：音轨/字幕策略本地已合理；AList 与 ASS 色彩模式不适用/已有。
- **边界**：仅配置/脚本/素材，未构建未发布。

### 2026-08-14 18:40 · VantaInstaller v0.3.3（四包跟进 + 放宽 Base 强制）

- **问题**：公开包改 01~04 后安装器仍按旧结构；且扫描强制要求 01 Base，Base 已装好的升级场景（只下载 04 Config）被卡住。
- **改动**：
  - `PackageScanner.Scan(directory, allowMissingBase=false)`：宽松模式缺 01 只警告、版本不一致降级警告（升级目录常混旧包）。
  - `InstallEngine`：扫描走宽松模式；新增把关——全新安装必须含 01（目标目录无 mpv.exe 时），覆盖升级可不带 01；本次选中包强制同版本；`.vanta-version` 按选中包版本写入。
  - UI：欢迎页/组件页文案改 01~04；组件页缺 Base 时显示黄色提示（覆盖升级可继续）。
  - 版本：今日统一锁定 v0.3.3（不递增）。
- **验证**：build 0 警告 0 错误；引擎三场景实测通过；ScanTool 严格模式不变；单文件 publish 成功，发布候选已放 release/。
- **边界**：附属工具，不触发 Gate；mpv 包未构建。

### 2026-08-14 19:10 · VantaInstaller v0.3.3（同编号多版本目录无法下一步）

- **问题**：同 Id 多版本（如 01×1.5.1/1.5.2）→ PackagesViewModel.Refresh 的 ToDictionary 重复键异常 → 向导卡住。
- **修复**：PackageScanner 同 Id 只保留最高版本（旧版警告忽略）；PackagesViewModel ToDictionary 改 GroupBy 容错。
- **验证**：build 0 警告 0 错误；扫描/引擎多版本场景实测通过；v0.3.3 发布候选已放 release/。

### 2026-08-14 19:30 · VantaInstaller v0.3.3（每个包带版本标签，多版本全保留）

- **需求**：多版本包目录不再自动丢旧版，每个版本独立显示可自选。
- **改动**：VantaPackage.Key（编号|版本）复合键；PackageScanner 移除去重、多版本降为警告；选择模型改 SelectedPackageKeys；组件页加版本标签胶囊。
- **验证**：build 0 警告 0 错误；扫描/引擎多版本场景实测通过；发布候选 v0.3.3 已更新（版本号未递增）。

### 2026-08-14 20:00 · 私包跳过 03 Faster-Whisper（占位目录 + 说明）

- **原因**：03 约 1.4GB，私包合并耗时明显，个人不用 AI 字幕。
- **改动**：build-full-private.ps1 移除 03 required 与解压，改为 Faster-Whisper-XXL 占位目录 + 03包解压后覆盖于此.txt；README 同步。
- **验证**：语法通过；最小包（无 03）实测构建成功、占位文件在包内；测试产物已清理。
- **边界**：仅私包脚本改动，公开包不受影响。

## 发布前检查清单（2026-08-14，未发布，等待用户 Gate 决策）

### 3.1 工作区与 Git 状态
- [x] `git status --short --branch`：`master...origin/master [ahead 16]`，工作区干净（无未提交/未跟踪）。
- [x] `git fetch origin`：远端无新改动。
- [x] 未提交改动已全部按逻辑整理为 16 个提交（今天全部功能/构建/文档改动均已提交）。
- [x] 本地领先 origin 16 个提交，尚未推送（发布前需推送或按流程处理）。

### 3.2 大改动 Gate 评估（命中 → 必须停止发布并汇报）
- [x] **公开包数量/编号/覆盖顺序变化**：01~05 → 01~04（04 LSFG 废除，05 Config 改为 04）→ **命中**
- [x] **构建脚本/产物生成方式修改**：build-04-lsfg 废除、build-05→build-04、build-all 改四包、私包跳过 03 → **命中**
- [x] **修改了发布流程文件本身**（7dc4b5c 改为四包结构、新增 trash 约定）→ **命中**
- [x] **大型资源增删/包体积变化**：LSFG 相关（Lossless.dll、lsfg-vk、research 183 文件）移入 trash 不再进包；私包不再合并 03（约 -1.4GB）→ 命中
- [x] **VantaInstaller 附属工具 v0.3.3**：功能/界面/版本迭代，按流程**不触发** Gate（但安装器构建产物形态无变化，沿用 publish 单文件流程）
- [x] **第三方版权边界**：公开包不再包含 Lossless.dll（商业软件）→ 原"04 内置 Lossless.dll 既定内容"条款已随流程修改移除
- **结论：命中大改动 Gate，停止发布，需用户决定豁免或调整后继续。**

### 3.3 文档与记录检查
- [x] `docs/codex/STATUS.md`：本清单即记录（当前）。
- [x] `version/工作进度.md`：今日 16 次改动均有条目（12:57~20:00）。
- [ ] `version/版本迭代记录.md`：仍为 v1.5.2 旧结构（01→05、含 LSFG），**新版本发布时须更新当前版本一节**（发布前待办）。
- [x] `README.MD`：已同步四包结构（四类包关系、安装顺序 01→04、打包脚本说明）。
- [ ] **`.vanta-version` 根目录本地副本仍为 `1.5.2`**：发布新版本时须由 build-01 按新版本写入（发布时自动更新，本地副本发布后同步）。

### 3.4 功能验证
- [x] 完整配置真实播放：修复后日志无 `[e]/[f]` 级别错误（此前发现并修复两处：① input.conf 补帧菜单 8 行 `#@state=` 结尾多余右括号；② scripts/backup 缺 main.lua 导致 mpv `Cannot find main.*`）。徽章脚本正常加载（assets loaded 28 logos）、SDR 徽章正常淡入、后瞻 ffmpeg 正常启动。
- [x] 涉及 Lua 脚本语法检查全部通过：startup-format-logos.lua、startup-logo-bounds.lua、quality_status.lua、stats.lua（luajit loadfile 退出码 0）。
- [x] 菜单表达式一致性：input.conf 全部 74 条 `#@state=` 表达式经 luajit 编译通过（0 失败）。
- [x] UTF-8 无 BOM / LF：今日改动脚本/配置全部无 BOM、无 CRLF。
- [x] `git diff --check` / `--cached --check` 通过。

### 其他核查
- [x] 完整构建实测（2026-08-14）：01/02/03/04 四包 + 全量私包全部构建成功（测试版本 9.9.9），产物内容核验正确（无 lsfg、backup 进包、script-assets 随 01、04 排除 .vanta-version/script-assets、02 分卷 1900MB/745MB 合规、私包含 v0.3.3 安装器）。
- [x] 安装器发布候选：`release/VantaInstaller-win-x64-v0.3.3.exe` 就绪（69.65MB）。
- [ ] **发布时待办**：确认新版本号 → 更新 `version/版本迭代记录.md` 当前版本 → 执行 `build-all-packages.ps1 -Version X.Y.Z -IncludePrivate` → 第 5 节构建后验证（7z t、SHA-256、.vanta-version 逐字节、门禁）→ 第 6~8 节提交/标签/Release/收尾。

## 二轮全面验证（2026-08-14，用户要求杜绝未检查出的用户可见 bug）

### 发布流程调整（用户已授权，提交 06ce29b）
- 4.2 私包产物描述：合并 01/02/04 + Faster-Whisper-XXL 占位（不合并 03）
- 第 5 节私包核验补充 03 占位说明文件
- 第 2 节补充：安装器版本号由用户锁定，agent 不得擅自递增/改名
- 第 10 节历史参考补 v1.5.1/v1.5.2（tag 已核实存在）

### 功能验证矩阵（二轮，全部通过）
- [x] **全量 Lua 语法**：portable_config/scripts + script-modules 共 137 个 .lua（不含 backup）全部 luajit loadfile 通过；backup 内 2 个备份文件作为可回滚备份不参与运行检查。
- [x] **input.conf 表达式**：74 条 `#@state=` 全部编译通过（0 失败）；关键快捷键完整（CTRL+` 清空滤镜、ALT+i 轻量插值、CTRL+ALT+b 迷你线、起播 Logo 开关、质量状态）。
- [x] **完整配置真实播放**（normal-169，240 帧，--idle=no 覆盖启动页）：正常退出码 0，无 [e]/[f]；quality_status/quality_menu/startup_format_logos/stats/uosc/uosc_danmaku/dyn_menu 全部加载成功；徽章素材加载（28 logos）、SDR 徽章淡入、mini-progress=yes、dyn_menu 菜单加载正常。
- [x] **起播徽章四模式**（黑边样本 cinema-letterbox）：current / yaozhi / parallel / none 均正常退出、0 错误；current/parallel 后瞻解析正常（bar lookahead resolved，锚点计算正确）。
- [x] **软解播放**（--hwdec=no，180 帧）：0 错误；日志确认 Using software decoding；stats.lua 软解显示路径（hwdec-current=no → "软件解码"）代码走查正确。
- [x] **backup 目录脚本包**：main.lua 空脚本包正常加载（无 Cannot find main.*），stats-original 不会被自动加载；无副作用。
- [x] **配置现状**：uosc.conf progress=windowed / progress_size=1.2（迷你线）、menu_submenu_delay=0.1、theme=gulf-blue（海湾蓝默认）；stats.lua 软解修复逻辑在代码中确认。
- [x] **无 LSFG 残留**：quality_status.lua 已无 LSFG 块；git diff 确认 lsfg_control.lua 删除（-304 行）。
- [x] **UTF-8 无 BOM / LF / git diff --check**：此前已通过。
- [x] **打包边界**：此前完整构建实测（01~04 + 私包）产物核验正确（无 lsfg、backup 进包、script-assets 随 01、04 排除 .vanta-version/script-assets、02 分卷合规、私包含 v0.3.3 安装器与 03 占位）。
- [x] **安装器**：此前引擎三/多版本场景实测通过；v0.3.3 发布候选就绪。

### 结论
- 今日全部改动经两轮验证：无已知用户可见 bug。
- 仍未发布；大改动 Gate 命中状态不变，待用户决定是否发布。

## 发布结果（2026-08-15，v1.5.3）

- GitHub Release：https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.5.3（正式版，非草稿/预发布）。
- 资产核对：6 个公开资产远端大小与 SHA-256 全部与本地一致（01/02.001/02.002/03/04/VantaInstaller-v0.3.3），无重复、无 diag 残留；私包未上传。
- 上传过程：曾遇 GitHub 上行线路波动（0.3~0.7MB/s）暂停；诊断确认非本地带宽（百度网盘正常、直连 GitHub 真实 IP 亦慢、走代理也慢）；线路恢复后（3MB/s+）并行上传完成。
- 收尾：版本迭代记录/工作进度/本文件已更新；master 与 origin/master 同步（发布提交 164c77f + 收尾提交）。

### 2026-08-17 12:17 · MediaInfo 胶囊编码识别逻辑核查

- `portable_config/scripts/uosc/elements/MediaInfo.lua` 只负责调用 `MediaFormatInfo.collect()` 并展示 `info.video_codec`；识别逻辑在 `portable_config/script-modules/media-format-info.lua`。
- `read_snapshot()` 读取 `video-codec`、`current-tracks/video` 等 mpv 属性；`build_context()` 又把视频轨道字段、`video-codec`、文件名、媒体标题和完整路径拼接，并经 `compact()` 去掉标点后用于子串匹配。
- `VIDEO_CODEC_RULES` 按顺序扫描，`AVC` 规则位于 `AV1` 之前；`contains()` 是无边界的纯子串查找。因此真实 `video_codec=av1` 时，只要标题、文件名或路径含 `avc`，就会先返回 `AVC`。模拟验证覆盖标题、文件名、目录和轨道字段组合，均复现该误判；仅标题写 `AV1` 也能在真实属性缺失时被识别为 AV1。
- 同一上下文污染也会影响动态范围/音频标签：标题中的 `Dolby Vision`、`HLG`、`Atmos` 可分别触发对应标签。此次未修改代码，待用户确认后再按“权威轨道属性优先、标题/路径仅作受限兜底”的方向修复。
- 验证命令：`luajit.exe -e ... media-format-info.lua`（合成快照测试）；`mpv.exe --version` 正常。记录前代码工作树为 `master...origin/master` 且干净；当前仅新增本次两份 HandShake 记录文件。

### 2026-08-17 12:27 · 核对杳知 mpv 8.17 编码识别修复

- 来源：GitHub Release `mpv-Yaozhi_整合包`，资产 `Yaozhi-mpv-8.17.7z`，发布说明明确声称视频格式只按当前真实轨道/解复用器/解码器识别。
- 包内活动链路：`scripts/uosc/elements/Timeline.lua` 加载 `script-modules/media-format-info.lua`，`build_media_info_segments()` 使用 `MediaFormatInfo.collect()`；`uosc/main.lua` 的独立 `elements/MediaInfo` 构造器仍被注释，实际胶囊走 Timeline。
- `media-format-info.lua` 新增 `detect_snapshot_video_codec()`，只检查 `video-codec`、选中视频轨的 `codec`/`demux-codec`/`codec-desc`/`decoder-desc`/`format`，不再把文件名、标题、路径用于基础视频编码判定。
- 发布包 LuaJIT 合成快照验证：真实 AV1 + 标题 AVC、文件名 x265/HEVC、目录污染均返回 AV1；真实 HEVC + 文件名 AV1 返回 HEVC；仅标题 AV1 且无真实视频属性返回空值。
- 保留风险：包内备用 `scripts/uosc/elements/MediaInfo.lua` 仍直接用 `video-params/codec` 加文件名判断，存在旧误判逻辑；但当前 `main.lua` 未启用该元素。动态范围/音频识别仍可使用标题/路径上下文，这是发布说明允许的补充元数据兜底范围。

### 2026-08-17 12:37 · 修复本仓库 MediaInfo 编码识别优先级

- `portable_config/script-modules/media-format-info.lua`：将视频编码识别拆为独立字段检测；按真实 `video-codec`、视频轨道 `codec`/`demux-codec`/`codec-desc`/`decoder-desc`/`format`，再按文件名，最后按媒体标题的顺序返回。路径不再参与基础视频编码判断。
- `portable_config/scripts/uosc/elements/MediaInfo.lua`：补充观察 `video-codec`、`filename`、`media-title`，切轨或属性变化后及时刷新胶囊。
- 边界修复：实际候选字段统一为空字符串，避免 Lua `ipairs` 在缺失字段处提前停止，导致跳过后续轨道属性。
- 验证：LuaJIT 语法通过；5 组合成快照优先级断言通过（真实轨道覆盖文件名/标题、文件名覆盖标题、标题兜底、路径忽略）；完整 `mpv.exe --config-dir=portable_config` 播放真实 AV1 样片 2 帧，uosc 与媒体模块加载正常，无 `[e]/[f]` 或 Lua 错误；`git diff --check` 通过（仅已有 LF→CRLF 警告）。

### 2026-08-17 12:50 · 新增进度条时间显示模式与统一时长格式

- `portable_config/scripts/uosc/main.lua`：保留默认 `playtime-remaining`，新增 `time-display-toggle` 消息，在播放时长/剩余时长与播放时长/总时长之间切换；切换后持久化 `destination_time`，并发布 `user-data/uosc/time-display` 供菜单状态使用。
- `update_human_times()` 改为先计算左右原始秒数，再用两者绝对值较大的时长统一调用 `format_time()`；总时长超过一小时且当前进度较短时，左侧会保留小时位（如 `00:15:01/01:15:55`）。
- `portable_config/input.conf`：新增 `CTRL+ALT+m` 和“其它 > 时间显示”菜单入口，当前为总时长模式时显示勾选状态。
- `portable_config/script-opts/uosc.conf`：补充模式切换说明；默认仍为播放时长/剩余时长。
- 验证：LuaJIT `main.lua`/`TimeDisplay.lua` 语法通过；完整配置默认启动发布 `time-display=remaining`；临时探针切换 `total` 后日志确认 `destination_time=total` 已持久化、状态发布为 `total`，随后恢复正式配置；`git diff --check` 通过。完整配置测试另有既存 `undoredo.lua`/`simplehistory.lua` 错误，与本次时间显示无关。

### 2026-08-17 13:00 · 时间区域支持鼠标点击切换

- `portable_config/scripts/uosc/elements/TimeDisplay.lua`：在可见的完整时间显示矩形上注册 `primary_click` 命中区，点击后向 uosc 发送 `time-display-toggle`。
- 点击、`CTRL+ALT+m` 和“其它 > 时间显示”菜单共用同一消息处理器，因此模式状态、OSD 提示与 `uosc.conf` 持久化行为完全一致。
- 验证：TimeDisplay LuaJIT 语法通过；完整配置真实 AV1 样片短启动无 uosc/TimeDisplay 错误；`git diff --check` 通过。

### 2026-08-17 13:11 · MediaInfo 与其它视频信息显示文本污染审计

- 本轮只审计，未修改识别代码。此前基础视频编码修复有效：真实 `video-codec`/轨道字段优先，文件名其次，媒体标题最后，路径不参与；合成快照确认真实 AV1 配合旧 H.265 文件名及 AVC 标题仍返回 AV1。
- MediaInfo 动态范围仍把轨道文本、文件名、媒体标题和完整路径混为同一上下文。复现：真实 SDR + 文件名 `DOVI` 返回 Dolby Vision；真实 PQ + 文件名 `HDR10Plus` 返回 HDR10+。Dolby Vision、HDR Vivid、HLG 等均存在同类文本触发路径。
- MediaInfo 音频格式仍会被文件名、媒体标题、路径及轨道标题误导。复现：真实 AAC + 文件名 `Atmos` 返回 Dolby Atmos；真实 AAC + 媒体标题 `DTS-HD MA` 返回 DTS-HD MA。
- 声道布局存在两处问题：候选数组首项为 `nil` 时 Lua `ipairs` 立即停止，后续真实布局可能不检查；文件名布局又先于真实声道数回退。复现：真实 6 声道 + 文件名 `2.0` 返回 2.0；真实 `7.1.4`/12 声道在首候选缺失时返回 `12ch`。
- 其它准确性边界：`hwdec-current` 空值被显示为软解；未知视频编码（如 FFV1）不显示，未知音频编码可回退为原始 `audio-codec` 大写；宽银幕分辨率按宽或高阈值粗分，`2560x1080` 显示 1440P QHD、`3840x1600` 显示 4K UHD。
- 独立起播 Logo 默认 `filename_fallback=yes`，视频 Dolby Vision/HDR Vivid/HDR10+/HDR10/HLG 会读取文件名、标题和路径；音频 Logo 已有限制，只允许单音轨且与真实 Dolby/DTS codec 家族兼容的文本兜底。`stats.lua`、dyn_menu/uosc 轨道菜单直接使用 mpv 轨道/参数字段，未发现文件名参与格式推断；quality-menu 展示 yt-dlp 的格式 JSON 字段，也不以媒体标题推断格式。
- 格式覆盖：视频明确映射 VVC、AVS3、AVS2、AVS+、HEVC、EVC、AVC、AV1、VP9、VP8、MPEG-2、MPEG-4、VC-1、ProRes、Theora、JPEG XL、WebP；MPEG-1、H.263、MJPEG、FFV1、HuffYUV、DNxHD/DNxHR、CineForm、Dirac、APV、rawvideo、WMV1/2、VP6、RealVideo 等无明确映射。音频覆盖 Dolby/DTS、Audio Vivid、AC-4、MPEG-H、AAC 系、FLAC/ALAC/WavPack/TAK/TTA/APE/WMA/Opus/Vorbis/MP3/PCM/MLP，未映射格式仍显示原始值。
- 验证：使用根目录 `luajit.exe` 调用 `MediaFormatInfo.from_snapshot()` 完成 10 组合成快照与 4 组分辨率测试；工作树仍包含此前 8 个未提交文件，本轮仅改动本状态文件和 `version/工作进度.md` 的审计记录。

### 2026-08-17 13:27 · MediaInfo 胶囊移除文件名/标题格式兜底

- `portable_config/script-modules/media-format-info.lua`：删除 filename、media-title、path、轨道 title 和任意 metadata 文本参与格式推断；视频/音频只读取当前轨道 codec、profile、demux/decoder 字段、video/audio params 和受限结构化元数据白名单。
- 动态范围仅接受 Dolby Vision profile/level、HDR Vivid、HDR10+/静态 HDR 元数据及真实 transfer/gamma；无可靠字段返回“动态范围未知”。视频/音频无法映射但存在真实 codec 时显示真实 codec 名称，完全缺失时分别显示“未知视频格式”“未知音频格式”。
- 声道布局移除文件名回退并修复空候选截断；无布局和声道数时显示“声道未知”。`hwdec-current` 为空时胶囊显示“解码未知”，不再误报软解；无音轨时不显示虚假的未知音频段。
- `portable_config/scripts/uosc/elements/MediaInfo.lua`：移除 filename/media-title 属性观察，增加 `video-frame-info` 观察；按 HW/SW/UNKNOWN 三态显示解码方式。
- 验证：LuaJIT 16 组合成快照断言、结构化元数据断言、目标脚本语法和 mpv 无配置单帧启动均通过；完整配置真实样片退出码 0。完整配置日志仍有既存 auto_profiles 条件警告，与本次改动无关；`git diff --check` 通过。

### 2026-08-17 14:41 · 8K VP9 60fps 硬解卡顿诊断

- 样片 `F:\演示片\DOLBY_VISION_CES\8K 秘鲁 HDR画质 60FPS FUHD Peru HDR 60FPS FUHD .webm` 的真实轨道是 VP9 Profile 0、7680x4320、59.9401fps、yuv420p、BT.709，平均码率约 68.7Mbps；文件名中的 Dolby Vision/HDR 不符合轨道参数。
- 设备为 AMD Radeon RX 6600，显示器 1920x1080 144Hz。完整配置日志确认初始 `auto-copy` 会先尝试 `vp9-d3d11va-copy`，随后 `[8k-fix]` 正确应用 `hwdec=auto-safe` 并重启为原生零拷贝 `d3d11va`，所以持续卡顿不是 8K 条件配置未生效。
- 无用户配置基线（原生 `d3d11va`、`video-sync=audio`、禁用插值/去色带、bilinear 缩放）播放 12 秒仍记录 526 次 `drop-vo`、仅 194 次视频绘制；`vo=gpu` 基线为 460 次 `drop-vo`、260 次视频绘制。`gpu-next` 有影响，但改用旧渲染器仍不足以流畅，说明 RX 6600 的 VP9 8K60 解码余量与 mpv 的呈现/驱动队列共同成为瓶颈。
- 完整配置另有启动阶段附加负载：起播 Logo 的编码黑边后瞻从约 3.17 秒启动独立 ffmpeg 软件解码 8K VP9 帧，到约 9.81 秒才返回，约持续 6.6 秒；这会放大刚起播时的卡顿，但不能解释禁用全部用户脚本后的持续丢帧。
- FFF Player 设置仅能确认“解码方式=2”，本地没有其后端映射或运行统计，不能据此断言它使用哪种硬解 API；更平滑的合理差异是不同的硬解后端、帧队列、丢帧策略或更直接的 D3D/Vulkan 呈现路径。
- 本轮只诊断并生成 `tmp/mpv-8k-*.log` 与 stats 临时记录，未修改任何播放配置。若继续修复，优先顺序应是：8K 时关闭起播 Logo 的 ffmpeg 黑边后瞻，再建立专用低负载渲染配置，最后对比 D3D11VA/AMF/Vulkan 可用路径。

### 2026-08-17 14:52 · uosc 菜单与隐藏时间轴缩略图交互穿透修复

- 根因：`Timeline:render()` 在时间轴不可见时仍按扩展 seek 命中区计算 `seek_hovered`，缩略图分支未检查菜单状态；菜单覆盖到该区域时，底层时间轴继续向 thumbfast 请求预览。
- `portable_config/scripts/uosc/elements/Timeline.lua`：菜单存在且未处于关闭动画时，立即清除缩略图、阻止 `seek_hovered`、停止注册时间轴的点击/滚轮命中区。菜单关闭后时间轴恢复原本交互。
- `portable_config/scripts/uosc/elements/Menu.lua`：菜单创建时主动调用 `Timeline:clear_thumbnail()`，避免菜单打开前一帧已经显示的缩略图残留。
- 验证：两文件 LuaJIT 语法检查通过；完整配置短启动日志无 uosc/Menu/Timeline Lua 错误，并确认菜单创建路径向 thumbfast 发送 `clear`；`git diff --check` 通过。实际窗口交互需人工打开菜单并将光标移到原问题区域复核。

### 2026-08-17 14:56 · uosc 底栏单轨计数显示

- `portable_config/scripts/uosc/elements/Controls.lua`：字幕、音频、视频控件的 badge 条件由 `sub/audio/video > 1` 改为 `> 0`。
- 结果：存在一条轨道时相应图标显示 `1`；不存在该类型轨道时不显示数字。播放列表、章节、版本仍保留“多于一项才显示计数”的原有规则。
- 验证：Controls.lua LuaJIT 语法通过；规则断言确认三个轨道均为 `>0` 且 playlist/chapters/editions 仍为 `>1`；`git diff --check` 通过。

### 2026-08-17 15:03 · MediaInfo 真实 codec 映射扩展

- `portable_config/script-modules/media-format-info.lua` 视频映射新增：MPEG-1、MS MPEG-4、H.263、WMV1/2、DNxHD/DNxHR、CineForm、FFV1、HuffYUV、Dirac、APV、HAP、MJPEG、JPEG 2000、VP6、RealVideo、RAW；已有常见编码规则不变。
- 音频映射新增：Dolby E、MPEG Layer I/II、泛 MPEG Audio、Musepack、Speex、AMR-NB/WB、ATRAC、ADPCM、G.711 A-law/mu-law。`mpa` 不再错误显示为 MP3，而是在真实 codec 无法细分层级时显示 MPEG Audio。
- 修复规则顺序边界：ATRAC3plus 的实际 codec 文本含 `ac3`，现优先匹配 ATRAC，避免误报 Dolby Digital。
- 所有新增识别仍只读取当前选中轨道、解码器及受限结构化元数据；合成快照额外验证真实 FFV1/MP2 不会被轨道标题 AV1 HDR/Dolby Atmos 覆盖。
- 验证：15 个视频与 13 个音频新增映射快照通过；三个目标 Lua 文件语法通过；完整配置日志确认 MediaInfo/起播 Logo 均加载共享模块，启动阶段未见 Lua 错误。`--frames=1` 受既有自动播放脚本影响持续加载后续文件，30 秒后人工停止测试进程，无遗留进程；`git diff --check` 通过。

### 2026-08-17 15:18 · 今日 MediaInfo 与 uosc 改动鲁棒性复核

- MediaInfo、共享格式模块与起播 Logo 的实际调用链已复核：编码、动态范围、声道布局、解码方式和起播格式 Logo 只使用当前选中轨道、解码器、视频/音频参数及受限结构化元数据；文件名和媒体标题不参与格式判定。轨道标题仅在真实字段缺失时作为受限兜底，且音频不得跨真实 codec 家族细化。
- `MediaInfo.lua` 的网络速度标签由路径协议文本改为 mpv `demuxer-via-network` 状态，并观察该属性刷新；避免本地特殊路径、伪协议或 URL 文本造成“网络”误报。
- `uosc.conf` 保持原默认“播放时长/剩余时长”；新增的“播放时长/总时长”仍可通过点击时间区、菜单和 `CTRL+ALT+m` 切换。
- 起播 Logo 内仍有一组未调用的旧识别辅助函数；运行时只走共享 `media-format-info.lua`，故不影响当前结果。后续重构时应删除该死代码，防止维护者误接回不受限的旧逻辑。
- 验证：今日 8 个修改 Lua 文件 `loadfile` 解析通过；合成快照确认真实 FFV1/SDR/AAC 覆盖伪造文件名、媒体标题及不兼容轨道标题，轨道标题只在真实信息缺失时兜底；`git diff --check` 通过（仅既有文档 LF→CRLF 警告）。

### 2026-08-17 15:31 · v1.5.4 发布前检查

- **3.1 工作区与 Git**：`git status --short --branch` 已核对 13 个待发布改动（MediaInfo、起播 Logo、uosc、记录文件）；`git fetch origin` 成功，`master` 与 `origin/master` 均指向 `71ebb3f`，远端无未合并改动。功能改动、构建记录、发布结果将按流程分提交。
- **3.2 大改动 Gate**：不触发。公开包仍为 01 Base → 02 Extras → 03 Faster-Whisper → 04 Config；所有今日运行时改动均在 `portable_config/`，`build-01-base.ps1` 与 `build-04-config.ps1` 递归复制该目录。未改构建脚本、运行时、安装方式、包边界或第三方版权内容。
- **发布覆盖核验**：01 复制全部 `portable_config`（仅既有的 shaders/vs/cache/files 排除）；04 同样复制本次文件，且按既有边界排除 `script-assets`、fonts、licenses、`.vanta-version`。故共享模块、uosc、input.conf 和 script-opts 均会进入 01/04；起播 Logo 素材继续仅进入 01。
- **3.3 文档**：STATUS 与工作进度已追加；版本记录已切换为 v1.5.4 发布准备中并归档 v1.5.3；README 的安装顺序与包结构无变化，无需更新。
- **3.4 验证**：139 个 `scripts`/`script-modules` Lua 文件逐个 `loadfile` 通过；11 个本次 Lua/conf 改动为 UTF-8 无 BOM、LF；`git diff --check` 通过（仅 STATUS/工作进度已有 LF→CRLF 警告）。完整配置以 8K VP9 实样片加载并呈现，MediaInfo/uosc/起播 Logo 均已加载，未见本次目标 `error/fatal`；单帧参数被既有自动播放脚本带入后续文件，测试已超时结束，无残留 mpv 进程。
- **安装器**：VantaInstaller 源码无本次改动，沿用 `release/VantaInstaller-win-x64-v0.3.3.exe` 候选（69,653,458 bytes），无需重建或提升其独立版本。

### 2026-08-17 15:52 · v1.5.4 构建与本地门禁

- **构建**：执行 `build-all-packages.ps1 -Version 1.5.4` 成功，生成 01 Base、02 Extras 两卷、03 Faster-Whisper、04 Config；构建暂存 `build/` 已清理。
- **完整性**：全部归档 `7z t` 通过；02 分卷大小为 1,900 MB / 745.4 MB，符合 GitHub 限制。
- **内容门禁**：今日修改文件均在 01/04；01 含 `script-assets/`、`ffmpeg/ffmpeg.exe`、`.vanta-version=1.5.4`；04 排除 `script-assets/`、fonts、licenses、`.vanta-version`、`window_state.conf`。公开包无顶层 release/build/tmp/.git、项目根 backup、日志、pyc、Lossless 专有文件。
- **校验和**：01 `85F6CF77304C1D90B747FDAB971C203D6E080772FBB71B0B0B7A862EDF94C5E7`；02.001 `13C16A8D45AF98F8C0668DE8817946E16FD2FEB0A1AE1CC8AF29A8DD6FB35496`；02.002 `5CAF3795E9207E85E4A7A0AE0C58A69A9DE8E0A349FE726A04FAC119E22F048C`；03 `A320E9966AF0985CB9B216CE7912588AAF476B5D790B3C760CCC9B7517C4CCB8`；04 `19F7CF212F44E7AF12BC53B53C262D561F1D5B058E51A0AE22ADC7B541736621`；安装器 v0.3.3 `CB75EDA922D68C82A320589C0F47224C09481A99D76D32B73749BC6A03527D58`。
- **安装器与运行验证**：沿用 v0.3.3 安装器启动 4 秒探针通过；完整配置 8K VP9 实样片加载并呈现，无本次目标 `error/fatal`。既有 `auto_profiles` 条件警告和自动播放脚本超时已知且无残留进程。
- **下一步**：提交构建记录，创建并推送 `v1.5.4` 标签，使用 `gh release create` 上传 6 个公开资产；禁止上传私用全量包。

### 2026-08-17 16:06 · 暂停上传并完成个人私包

- **上传状态**：GitHub v1.5.4 草稿已创建，但上传速度异常；已终止 `gh` 上传进程。草稿当前只有 `04-mpv-config-v1.5.4.7z`，状态仍为 draft、非正式发布；未继续上传其他资产，也未上传私用全量包。
- **个人私包**：执行 `build-full-private.ps1 -Version 1.5.4 -OutputDir release` 成功，生成 `release/mpv-full-private-v1.5.4.7z`（3,004,654,678 bytes）；包含 01/02/04、Faster-Whisper 占位说明和 v0.3.3 安装器，不合并 03 运行时。
- **私包验证**：`7z t` 为 `Everything is Ok`；SHA-256 `D56D8E9299E7E51C7A1F9D755783046B315485D71C7594DC8C2EA17FEBA0C9A5`。该文件仅本地保留，禁止上传 GitHub Release。
- **待办**：后续恢复发布前需决定是否保留/删除当前草稿并补传其余公开资产；当前不要将草稿标记为正式发布。私包构建脚本留下的 `build/mpv-full-private-v1.5.4` 暂存目录待下次发布收尾时清理。

### 2026-08-17 16:38 · v1.5.4 直连上传与正式发布完成

- **降速根因**：Steam++ 正在监听本机 `80/443`，并持续把 `github.com`、`api.github.com`、`uploads.github.com` 写入 `hosts` 指向 `127.0.0.1`；`gh` 的上传连接实际经过 Steam++ 本地转发，速度约 500 KiB/s。仅修改 `hosts` 时规则会被立即写回。
- **环境处理**：临时退出 `Steam++.exe` 与 `Steam++.Accelerator.exe`，注释三条 GitHub 映射并刷新 DNS；解析恢复为 `github.com=20.205.243.166`、`api.github.com=20.205.243.168`、`uploads.github.com -> 20.205.243.161`。系统目录保留 `hosts.v154-upload-20260817-161841.bak` 与 `hosts.v154-upload-20260817-161958.bak`；重新启用 Steam++ 的 GitHub 加速后可能再次写回规则。
- **速度验证**：`gh` 上传连接核实为本机 `192.168.0.12` 直连 `20.205.243.161:443`；10 秒网卡采样稳定约 6.75-6.97 MiB/s。五个待传资产批量上传用时约 12 分 22 秒，命令退出码 0。
- **远端校验**：6 个公开资产均为 `uploaded`，远端大小与 GitHub `digest` SHA-256 逐项匹配本地；无多余资产、无个人私包。Release 已由草稿转为正式发布，非预发布：https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.5.4 。
- **收尾**：删除 `build/mpv-full-private-v1.5.4` 暂存目录（11,747 个文件、约 5.0 GB）；`release/mpv-full-private-v1.5.4.7z` 仍仅在本地保留。本记录纳入发布收尾提交并推送。

### 2026-08-23 20:20 · VantaInstaller v0.3.4：ModelScope 魔搭镜像 + 自更新走镜像

- **镜像改动**：`DownloadMirror` 新增 `MirrorKind`（GitHubPrefix / ModelScopeDataset），注册表在自建镜像前新增 `modelscope`（`AerithDream/mpv-vanta-edition`）。映射规则：GitHub Release 资产 `{tag}/{文件名}` → `https://modelscope.cn/api/v1/datasets/AerithDream/mpv-vanta-edition/repo?Revision=master&FilePath={tag}%2F{文件名}`（URL 形状依据 ModelScope 官方 SDK v1.18 源码）。非 GitHub Release 地址不经该镜像，原样返回由调用方降级。
- **自更新改造**：`MainViewModel` 自更新按钮由浏览器直链改为镜像下载（`Aria2Service.DownloadWithMirrorsAsync` + `MirrorRegistry.All` 逐镜像降级，GitHub digest SHA-256 校验后启动新版并退出，全部失败回退浏览器兜底）；`InstallerUpdateInfo` 增加 `Sha256`，`PackageIntegrityService.ComputeSha256Async` 改 public 供跨工程复用；UA 统一升至 `VantaInstaller/0.3.4`。
- **验证**：Release 构建 0 警告 0 错误；`tmp/modelscope-resolve-test` 8 项断言全部通过；魔搭公开数据集（modelscope/chinese-poetry-collection）实测：匿名直链可用、Range 截断正常（200 + 截断正文，aria2 单连接降级不影响正确性）、百分号编码正确解码（`%2F` 子目录路径即官方 SDK 生产形态）、缺失文件返回 404（aria2 非零退出 → 自动降级下一镜像）；候选 exe 启动探针 3 秒存活（主窗口 Vanta Installer）。
- **候选产物**：`release/VantaInstaller-win-x64-v0.3.4.exe`（69,655,216 bytes），SHA-256 `A9E1C2718665739976662A50FAB1C48D3DA071117BD41F950254D0639AAF5736`；未创建 Release、未上传任何资产。
- **发布流程修订（经用户批准由 agent 代改）**：新增 7.1「同步上传 ModelScope 数据集（魔搭国内镜像）」检查项；第 8 节收尾新增 ModelScope 同步结果记录项；README.MD「方案二」增加魔搭下载渠道说明。
- **待办（用户侧）**：在魔搭创建公开数据集 `AerithDream/mpv-vanta-edition`，按 `v1.5.4/` 子目录上传六个公开资产（01、02.001、02.002、03、04、VantaInstaller exe）；首次上传时验证 02.001（1,900 MB）是否触及魔搭单文件上限，必要时改用 git/LFS 上传。数据集未就绪前安装器中该镜像显示「不可用」，属预期。

### 2026-08-23 21:05 · ModelScope 数据集创建与 v1.5.4 资产上传完成

- **命名空间更正**：本地魔搭登录账号为 AerithDream（非 maxzrb），`maxzrb` 命名空间创建 403；改用 `AerithDream/mpv-vanta-edition`。安装器 `MirrorRegistry`、README、发布流程 7.1、临时测试工程已同步改为该 ID；受影响的 GitHub 仓库引用已核对未被误改。
- **数据集**：已创建公开数据集 https://modelscope.cn/datasets/AerithDream/mpv-vanta-edition （visibility=5，license=other，描述注明为 GitHub Releases 同步镜像）。
- **上传**：v1.5.4 六个公开资产全部上传至 `v1.5.4/` 子目录（01、02.001、02.002、03、04、VantaInstaller v0.3.3 exe），单文件最大 1,992,294,400 字节的 02.001 上传成功，未触及魔搭单文件上限；上传脚本 `tmp/ms-upload.py`，日志 `tmp/ms-upload.log`。
- **核验**：SDK 文件列表逐一比对六个资产远端大小与本地一致；04（5,141,026 B）与 01（136,427,649 B）全量匿名下载回测 SHA-256 均与发布记录一致（04 `19F7CF21…621`、01 `85F6CF77…C5E7`）。无私用全量包上传。
- **候选重建**：数据集 ID 变更后重建 `release/VantaInstaller-win-x64-v0.3.4.exe`（69,655,226 bytes），SHA-256 `3C015888403BB52D1DE20A86D49B0F8C2898422E240292437B5F03AA45182934`，启动探针通过；仍未创建 Release、未上传。
- **注意**：现网已发布的 v0.3.3 安装器不含 ModelScope 镜像条目，该镜像随 v0.3.4 及后续版本生效；当前用户可经 README 的魔搭数据集链接手动下载。

### 2026-08-23 21:30 · 默认下载镜像改为 ModelScope

- **原自动机制（记录备查）**：设置页镜像下拉默认「自动检测（推荐）」且不持久化；下载时若仍为 auto，取最近一次「镜像检测」结果中可用且非官方的镜像按实测吞吐取最快，从未检测或全不可用则回落官方直连；测速仅在用户点击「镜像检测」时进行（逐镜像串行、8KB 预热 + 2 秒吞吐窗口、上限 32MB）。显式选中某镜像时单镜像下载、不自动降级。
- **本次改动**：`MirrorRegistry` 中 ModelScope 移至官方直连之后（自建镜像仍末尾），设置页默认选中 `modelscope`（下拉首项仍为自动检测，更名为「自动检测（测速择优）」）；自动机制本身未改。自更新走 `MirrorRegistry.All` 顺序降级，ModelScope 现为第二顺位。
- **验证与候选**：映射/顺序测试 8 项全过；重建 `release/VantaInstaller-win-x64-v0.3.4.exe`（69,655,231 bytes），SHA-256 `7F798AEFC327CB4E0F404612DD880231C51D90C22872E2F8A44F85912FE5E554`，启动探针通过；未创建 Release、未上传。

### 2026-08-23 21:55 · 移除镜像自动检测；自更新改为 ModelScope→GitHub 与关闭时替换

- **移除自动检测**：设置页镜像下拉删除「自动检测」选项（原默认项，从未测速时实际回落官方直连），`StartDownloadAsync` 删除 auto 分支，`_probedMirrors` 字段移除；下拉仅保留具体镜像，默认仍为 ModelScope。「镜像检测」按钮的逐镜像测速列表保留（供手动对比选择，不再参与自动选择）。
- **自更新降级顺序**：由全注册表顺序改为固定 `[modelscope, official]`——先 ModelScope 数据集，失败降级 GitHub 官方直连；两者皆失败仍回退浏览器直链。
- **关闭时替换升级**：下载并校验通过后不再立即启动新版退出，而是记录 `SelfUpdateReplacer.PendingNewExePath`、按钮显示「已下载·关闭后自动升级」；应用退出（OnExit）时调度隐藏 cmd 助手，以 `move /y` 重试循环（最多 30 次、waitfor 1s 延时）在进程解锁后把新 exe 覆盖到当前 exe 路径，脚本自清理。不依赖 tasklist/find 解析（规避非常规 PATH 环境下 find 被 GNU 工具遮蔽的问题）。
- **验证**：Release 构建 0 警告 0 错误；替换脚本隔离语义测试通过（目标 exe 运行期间 move 被挡、新文件原地保留；进程退出后 move 成功、哈希与新版一致、脚本自清理）；沙箱环境的挂起删除语义下最终态同样正确。候选重建 `release/VantaInstaller-win-x64-v0.3.4.exe`（69,655,720 bytes），SHA-256 `B0B7FE312114DE62641F5D18ED56CA2DC08F74EE3DB0C273C1B757AF3E481FA1`，启动探针通过；未创建 Release、未上传。

### 2026-08-23 22:20 · v0.3.5 发布：GitHub v1.5.4 与魔搭安装器资产替换（用户指定测试版）

- **版本**：应用户指定编译 v0.3.5（csproj、UA 字符串同步 0.3.5）；候选 `release/VantaInstaller-win-x64-v0.3.5.exe`（69,655,736 bytes），SHA-256 `12AA0706591045FC8B608A33D840CB404DCD83100A2C53562FE758E2395572C1`，启动探针通过。
- **GitHub v1.5.4 资产替换**：先按 REST 数字资产 ID 删除旧 `VantaInstaller-win-x64-v0.3.3.exe`（GraphQL 节点 ID 会 404），再上传 v0.3.5（`gh release upload --clobber`）。远端核对：恰好 6 个资产、单一安装器资产、state=uploaded、远端 digest `sha256:12aa0706…` 与本地一致；Release 说明中安装器文件名与校验和已同步更新（v0.3.5 / 12AA0706…）。
- **魔搭同步（发布流程 7.1）**：`v1.5.4/VantaInstaller-win-x64-v0.3.5.exe` 上传完成，匿名全量回测 SHA 与 GitHub digest 一致。注意：魔搭 API 禁止删除文件（10020301011 Deletion restricted to web console），旧 v0.3.3 仍留在数据集 `v1.5.4/` 中，不影响更新器（按 GitHub 文件名精确映射），如需完全对齐可在网页端手动删除。
- **文档**：README 安装器版本引用更新为 v0.3.5；`version/版本迭代记录.md` v1.5.4 节以带日期注记方式更新（保留 v0.3.3 历史 SHA）。
- **大改动 Gate**：不触发——VantaInstaller 附属工具版本迭代（发布流程 3.2 明确豁免），01~04 公开包未动。
- **测试提示（用户）**：运行本地 v0.3.4 候选即可见「有新版 0.3.5」徽标，点击应经魔搭下载（约 70MB）、SHA 校验后显示「已下载·关闭后自动升级」，关闭程序后 exe 应被自动替换；再次启动版本应为 v0.3.5 且徽标消失。

### 2026-08-23 22:50 · v0.3.6：自更新替换改为「规范新文件名落地 + 删除旧名」

- **问题（用户实测反馈）**：v0.3.5 自更新后内容已升级但 exe 文件名未变（替换为 move 覆盖到旧路径，文件名保留旧版本号）。
- **修复**：`SelfUpdateReplacer` 改为两段式——异名场景把新 exe 以自带版本号的规范文件名 move 到当前 exe 同目录，并在进程退出后 `del` 旧文件名的 exe；同名场景（当前 exe 已是规范新名）保持覆盖式 move 重试。重试/延时机制不变（move/del 失败即重试，waitfor 1s，上限 30 次）。
- **验证**：隔离语义测试六项全过（新名文件即时落地、旧名运行期间保留、退出后删除、内容哈希正确、源文件消费、脚本自清理；测试脚本汇总判定的 FAIL 为脚本自身在判定前删除了目录的顺序问题，不影响结论）。
- **发布**：v0.3.5 资产已从 GitHub v1.5.4 删除并上传 v0.3.6（远端 digest `sha256:da56b55b…` 与本地一致、单一安装器资产）；Release 说明、README、版本迭代记录同步更新；魔搭 `v1.5.4/VantaInstaller-win-x64-v0.3.6.exe` 已上传并匿名回测哈希一致。魔搭数据集中 v0.3.3 / v0.3.5 两个旧 exe 仍留存（API 禁删，网页端可清理）。
- **候选**：`release/VantaInstaller-win-x64-v0.3.6.exe`（69,655,892 bytes），SHA-256 `DA56B55B5BC511BA83E1557CB0B3B3BC7015D2A3D4C469E7BF240E69FC79F92B`，启动探针通过。

### 2026-08-23 23:25 · v0.3.7：首页自动检测 mpv 版本并显示更新建议

- **功能**：启动/回到首页时，检测到 Vanta 安装则读取 `portable_config\.vanta-version`，与 GitHub 最新正式 Release 比对（`UpdateService.CheckLatestAsync`）；有新版时首页「当前安装」卡片下方显示「MPV Vanta Edition 有可用更新」建议卡（含版本对比文本与「去更新」按钮）。非 Vanta 安装、无版本标记、网络失败均静默不显示。
- **实现**：`HomeViewModel.UpdateMpvUpdateSuggestionAsync`（会话内缓存 Release 查询，仅本地版本变化时重查）；`MainViewModel.GoSettingsForUpdate` 跳转设置页并自动执行 `CheckUpdateCommand`；`HomeView.xaml` 新增建议卡片（样式对齐现有 ui:Card/按钮规范）。
- **发布**：GitHub v1.5.4 资产 v0.3.6 删除、v0.3.7 上传（digest `sha256:fdabf457…` 与本地一致、单一安装器资产），Release 说明同步；魔搭 `v1.5.4/VantaInstaller-win-x64-v0.3.7.exe` 上传并匿名回测哈希一致。README/版本迭代记录同步更新。
- **候选**：`release/VantaInstaller-win-x64-v0.3.7.exe`（69,656,780 bytes），SHA-256 `FDABF457F1A5959D103838B35D5376932D0BC9F6AA8680FD63C0140DC3FEDA62`，启动探针通过。
- **说明**：魔搭数据集中 v0.3.3/v0.3.5/v0.3.6 旧 exe 留存（API 禁删，网页端可清理）；启动时首页建议与安装器自更新检查各自独立请求一次 GitHub API，互不影响。

### 2026-08-23 23:59 · v0.3.8：一键升级（自动下载全部增量包并执行覆盖升级）

- **功能**：首页更新建议卡新增「一键升级」。检测到 Vanta 安装时：查询最新 Release → 将全部增量包资产（01、02 两卷、03、04，排除安装器 exe）下载到 `文档\MPV Vanta Edition\packages\vX.Y.Z\`（ModelScope→GitHub 降级，已存在且大小一致的跳过，aria2 断点续传）→ 直接进入安装页自动执行覆盖升级（复用 InstallEngine 的配置备份、SHA-256 风险拦截、进度与完成页）。未检测到 Vanta 安装或网络异常回退设置页手动流程；升级不改动文件关联。
- **实现**：`Vanta.Core/Services/UpgradePackageDownloader.cs`（资产筛选 + 逐包下载，进度回调统一「已完成数/总数/当前百分比」口径）；`AppSession.UpgradeReleaseInfo` 触发安装页下载阶段（进度分段：下载 0~45%、安装 45~100%）；`MainViewModel.OneClickUpgradeAsync` 组装会话并直跳安装页自启。
- **验证**：Release 构建 0 警告 0 错误；映射/顺序/资产筛选测试 9 项全过（新增资产筛选断言）；候选启动探针通过。端到端升级需远端出现 v1.5.5+ Release 实测（当前 v1.5.4 已是最新，无法真实触发）。
- **发布**：GitHub v1.5.4 资产 v0.3.7 删除、v0.3.8 上传（digest `sha256:fe2c8b20…` 与本地一致、单一安装器资产），Release 说明同步；魔搭 `v1.5.4/VantaInstaller-win-x64-v0.3.8.exe` 上传并匿名回测哈希一致（首次回测传输中断，断点续传重试后完整）。README/版本迭代记录同步。
- **候选**：`release/VantaInstaller-win-x64-v0.3.8.exe`（69,658,983 bytes），SHA-256 `FE2C8B20D56F94B721C9067DEC69F89DE10C2A16244A901F65959EBA045865E7`。

### 2026-08-24 00:15 · v0.3.9：一键升级入口调整与下载目录改临时目录

- **入口调整（按用户要求）**：首页更新建议卡按钮恢复为「去更新」（跳设置页自动检查更新，文本相应更新）；「一键升级」按钮移至设置页「检查更新和下载增量包」卡片下方独立卡片，点击后全自动（下载 + 覆盖升级）。`SettingsViewModel` 新增 `MainViewModel` 引用透出命令（构造函数签名变更，仅 MainViewModel 一处调用）。
- **下载目录**：一键升级增量包下载目录由 `文档\MPV Vanta Edition\packages\vX.Y.Z\` 改为 `%TEMP%\VantaInstaller\upgrade\vX.Y.Z\`（按用户要求放 tmp；同版本重复升级仍可跳过已存在文件/断点续传，临时目录由系统清理策略回收）。
- **发布**：GitHub v1.5.4 资产 v0.3.8 删除、v0.3.9 上传（digest `sha256:5bbd5b79…` 与本地一致、单一安装器资产），Release 说明同步；魔搭 `v1.5.4/VantaInstaller-win-x64-v0.3.9.exe` 上传并匿名回测哈希一致。README/版本迭代记录同步。
- **候选**：`release/VantaInstaller-win-x64-v0.3.9.exe`（69,659,190 bytes），SHA-256 `5BBD5B791AEC0B22CACCAB59B9E055EB933D16035779F399D555380E13B58AC8`，Release 构建 0 警告 0 错误、启动探针通过。

### 2026-08-24 00:35 · v0.3.10：侧栏版本号/更新徽标布局微调

- **布局**：侧栏底部版本号/更新徽标整体右移 13px 与导航图标左缘对齐（原 Margin 0→13）；更新徽标由版本号右侧改为版本号正下方 4px（StackPanel 改纵向，徽标左对齐不拉伸）。
- **发布**：GitHub v1.5.4 资产 v0.3.9 删除、v0.3.10 上传（digest `sha256:b57191ef…` 与本地一致、单一安装器资产），Release 说明同步；魔搭 `v1.5.4/VantaInstaller-win-x64-v0.3.10.exe` 上传并匿名回测哈希一致。README/版本迭代记录同步。
- **候选**：`release/VantaInstaller-win-x64-v0.3.10.exe`（69,659,423 bytes），SHA-256 `B57191EFE4A2C2E188486942FDE62D12DB582B86D2B6E3A9B295A7E6311FAE44`，构建 0 警告、启动探针通过。（注：本次首次构建进程被取消后重建，最终产物为含完整布局调整的版本。）

### 2026-08-24 00:50 · v0.3.11：更新徽标恢复版本号右侧（仅保留右移）

- **布局回退（按用户要求）**：撤销 v0.3.10 的「徽标移至版本号下方 4px」纵向布局，恢复徽标在版本号右侧横向排列；仅保留整行右移 13px 与导航图标左缘对齐。
- **发布**：GitHub v1.5.4 资产 v0.3.10 删除、v0.3.11 上传（digest `sha256:dde403a1…` 与本地一致、单一安装器资产），Release 说明同步；魔搭 `v1.5.4/VantaInstaller-win-x64-v0.3.11.exe` 上传并匿名回测哈希一致。README/版本迭代记录同步。
- **候选**：`release/VantaInstaller-win-x64-v0.3.11.exe`（69,659,198 bytes），SHA-256 `DDE403A109C6F8F9673BF55A47E95D15374CB9291F744A671EA7E2611E928AAF`，构建 0 警告、启动探针通过。

### 2026-08-26 17:03 · uosc 进度条双向缓冲提示 + VantaInstaller 设置入口

- **uosc 状态**：`demuxer-cache-state/seekable-ranges` 的规范化结果新增为 `state.cached_ranges`；时间线取包含当前播放点的连续缓存区间，当前位置之前表达后向缓冲，之后表达前向缓冲，旧协议以 `cache-duration` 兜底前向范围。
- **绘制**：`Timeline.lua` 新增主题强调色缓冲层，默认透明度 0.18；缓冲层复用进度条 `bar_visibility`，因此展开时间线、窗口底部迷你进度线及渐隐动画保持同步。新增 `timeline_buffer` / `timeline_buffer_opacity`，保留原版 `timeline_cache=no` 避免纹理重复。
- **VantaInstaller**：`UoscConfigService` 统一读写菜单延迟、双向缓冲开关和透明度，保留注释/行序/UTF-8 LF；设置页新增开关与 5%～40% 透明度滑块，纳入既有“保存 mpv 设置”修改检测。
- **验证**：`dotnet build VantaInstaller/src/Vanta.Installer/Vanta.Installer.csproj -c Debug --no-restore` 通过（0 警告、0 错误）；配置服务 0.18→0.27 往返、布尔值和注释保留探针通过；完整 mpv 配置加载短 lavfi 视频时 uosc 无 Lua/加载错误；`git diff --check` 通过；目标文件均为 UTF-8 无 BOM、LF。
- **Git**：`git fetch --prune` 后 `HEAD...origin/master = 0/0`；工作树原先已有 VantaInstaller、README、发布记录等未提交改动，本次只增量修改 6 个功能文件及两份 HandShake 记录，未提交。

### 2026-08-26 17:12 · 双向缓冲可见性修正与本地缓存启用

- **用户反馈与根因**：本地文件看不到缓冲是因为 mpv 默认 `cache=auto` 通常不为普通本地文件启用 demuxer 缓存；`demuxer-readahead-secs=15` 只限制已启用缓存的预读，并不负责开启缓存。网络视频的后向范围已经进入 `state.cached_ranges`，但此前与不透明的已播放进度使用同一强调色整高叠加，视觉上不可辨。
- **修正**：`mpv.conf` 新增 `cache=yes`，本地与网络统一启用缓存，继续受现有 `demuxer-max-bytes=300MiB`、`cache-secs=15`、`demuxer-readahead-secs=15` 约束。`Timeline.lua` 改为后向缓冲用当前主题 `accent_text` 斜纹覆盖已播放实心段，前向缓冲用浅 `accent` 覆盖未播放轨道；两侧在播放点分界，并继续共用 `bar_visibility` 和 `timeline_buffer_opacity`。
- **安装器文案**：VantaInstaller 设置页说明同步为“左侧后向斜纹 / 右侧前向浅色”，现有开关与透明度滑块继续同时控制两侧。
- **验证**：120 秒本地测试视频在约 28.03 秒时，mpv IPC 返回包含播放点的 `seekable-ranges=0.00～119.97`，确认本地前后向缓存同时存在；完整配置 uosc 加载无 Lua 错误；VantaInstaller Debug 构建 0 警告/0 错误；`git diff --check` 通过。

### 2026-08-26 17:20 · VantaInstaller 暴露完整 mpv 缓存设置

- **设置组**：`MpvSettingsSchema` 新增“缓存”分组，暴露 `cache`（开启/自动/关闭）、`demuxer-max-bytes`（32～1024 MiB）、`demuxer-max-back-bytes`（0～512 MiB）、`cache-secs`（1～120 秒）、`demuxer-readahead-secs`（0～120 秒）。文案明确后向缓存按字节限制、对应时长随码率变化。
- **单位滑块**：`MpvOption` 新增 `Step`、`ValueSuffix`、`DisplaySuffix`；`MpvOptionItem` 使用 InvariantCulture 解析/量化滑块，界面显示 `300 MiB`，配置写回 `300MiB`，其它无单位滑块保持兼容；滑块值显示宽度增至 70。
- **默认配置**：`mpv.conf` 将后向缓存上限从注释示例改为显式 `demuxer-max-back-bytes=50MiB`，安装器读取确定值；缓存相关注释修正为前向/后向的真实含义。
- **验证**：VantaInstaller Debug 构建 0 警告/0 错误；真实加载 `mpv.conf` 后五项值为 `yes / 300MiB / 50MiB / 15 / 15`；MiB 滑块显示与序列化通过；隔离写回 `no / 384MiB / 64MiB / 20 / 12` 五项均正确且保留中文注释。

### 2026-08-26 17:23 · 缓冲斜纹不再侵入播放圆点

- **问题**：bar 样式为保证后向斜纹覆盖已播放实心段，缓冲层绘制在进度之后，也会覆盖播放圆点靠近缓冲边界的部分。
- **修正**：`Timeline.lua` 将实心进度和播放圆点拆分为两个绘制函数；缓冲层与热图完成后最后绘制圆点，确保圆点始终为完整主题色且处于最上层，前后向缓存范围本身不截断。
- **验证**：完整 mpv 配置短视频运行探针无 Lua/uosc 错误；`git diff --check` 通过。

### 2026-08-26 17:29 · 迷你进度线排除缓存 + 其它菜单持久化开关

- **迷你进度线**：`Timeline.draw_buffer()` 在 `has_minimized_progress` 时直接返回；普通窗口底部 1.2 px 迷你进度线只显示已播放进度，不绘制前向浅色或后向斜纹。展开时间轴行为不变。
- **运行时入口**：uosc 新增 `timeline-buffer-toggle` 脚本消息及 `user-data/uosc/timeline-buffer` 状态发布；`input.conf` 新增“其它 > 时间轴双向缓冲 > 开/关”，动态菜单根据 user-data 显示勾选状态。
- **持久化**：开关默认沿用 `timeline_buffer=yes`；运行时切换立即调用 `persist_uosc_option()` 写回 `uosc.conf`。VantaInstaller 开关继续读写同一配置项，文案明确仅作用于展开时间轴。
- **验证**：mpv IPC 实测 `yes → no → yes`，user-data 分别发布 `no/yes`，最终文件为 `timeline_buffer=yes`；VantaInstaller Debug 构建 0 警告/0 错误；`git diff --check` 通过。

### 2026-08-26 17:42 · v1.5.5 发布前置审计

- **版本确认**：用户确认 mpv 项目版本 `1.5.5`；VantaInstaller 因源码继续增加完整缓存设置和 uosc 缓冲入口，必要递增为独立版本 `0.3.12`。
- **3.1 Git**：已执行 `git fetch --prune`；`HEAD...origin/master = 0/0`。当前未提交改动按功能、安装器、配置、文档和记录归入本次发布；`.zcode/` 计划文件不纳入提交/包。
- **3.2 Gate**：不触发。包数量/编号/覆盖顺序、构建脚本、7-Zip 参数、mpv 核心/运行时、安装方式、版权边界和分卷规则均不变；VantaInstaller 功能/界面变化按流程明文豁免。
- **3.3 文档**：`version/版本迭代记录.md` 已建立 v1.5.5 当前版本和待补校验区；README 安装器名称更新为 v0.3.12；本条记录作为发布前清单，构建后补 SHA-256、资产和最终状态。
- **3.4 构建入口**：已审阅 `build-all-packages.ps1`、`build-01-base.ps1`、`build-02-extras.ps1`、`build-03-fasterwhisper.ps1`、`build-04-config.ps1`、`build-full-private.ps1`；均覆盖当前 portable_config/安装器候选/私包既定边界，无需修改发布流程或构建脚本。

### 2026-08-26 18:12 · v1.5.5 本地构建与归档验收

- **构建**：`build-all-packages.ps1 -Version 1.5.5 -IncludePrivate` 退出码 0；01 Base、02 Extras（`.001/.002`）、03 Faster-Whisper、04 Config、`mpv-full-private-v1.5.5.7z` 均生成，构建暂存 `build/` 已清理。
- **安装器**：VantaInstaller v0.3.12 的 Release self-contained single-file 发布候选启动探针通过；私包内置 exe 与 `release/VantaInstaller-win-x64-v0.3.12.exe` SHA-256 均为 `820010E22CD82A7AB1E3E9B78F5E9B0B5E6E6A1D8CFDA6CCAD7906F617492BFA`。
- **完整性**：五个归档逐一执行 `7z t` 并全部返回 `Everything is Ok`；02 分卷为 1,992,294,400 + 781,554,918 bytes，单卷低于 2 GB。
- **内容门禁**：01 含启动素材、随包 `ffmpeg/ffmpeg.exe` 和版本标记；02 含 shaders/VapourSynth；03 含 Faster-Whisper 运行时；04 含 uosc 配置且排除启动素材/fonts/licenses/版本标记/window state；私包含 Faster-Whisper 占位说明但不含 03 运行时。所有公开包和私包均无 release/build/tmp/.git、Python 缓存、日志、Lossless/Steam 专有文件。
- **版本标记**：根目录和 01 包内 `portable_config/.vanta-version` 均为 `1.5.5`（UTF-8、无 BOM、无换行）。
- **SHA-256**：01 `26DC2054870D8CBF5DB5CBF047C45C5933FF309D6F0E0C3B73C01F8E4F02DA34`；02.001 `728E4ABD722783378859A2454576EFE1C8B807BF351C55E4B8F8BA66379A67DA`；02.002 `B3FFEF6FA0378C2CFA8DE2BFE20987FB5A7C87BE15339C0AD3343EDFCB9937E5`；03 `D929EE669F8FCD8CBAD69D99D9CE5CC0D4CD9BA581C60D0A5387CEBC64AE06F0`；04 `B0106B0403605156A8B3014852C23B150EAF97AF7087FF45EADCCFBFE472B52B`；Installer `820010E22CD82A7AB1E3E9B78F5E9B0B5E6E6A1D8CFDA6CCAD7906F617492BFA`；私包 `2CCF6B2AAEA74DA491AE7493DC754230E89620CC5545A73FC7607045863CD67A`（仅本地）。
- **下一步**：提交本构建记录，创建并推送 `v1.5.5` 标签，随后上传 GitHub 6 个公开资产；私包不得上传。ModelScope 同步结果在远端发布后补录。

### 2026-08-26 18:42 · v1.5.5 正式发布与镜像收尾

- **GitHub Release**：标签 `v1.5.5` 已推送；Release `https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.5.5` 已正式发布，`isDraft=false`、`isPrerelease=false`，恰好 6 个公开资产，无重复/临时资产，无私用全量包。
- **远端核验**：6 个 GitHub 资产的大小与远端 digest SHA-256 逐项匹配本地：01 `26DC2054870D8CBF5DB5CBF047C45C5933FF309D6F0E0C3B73C01F8E4F02DA34`；02.001 `728E4ABD722783378859A2454576EFE1C8B807BF351C55E4B8F8BA66379A67DA`；02.002 `B3FFEF6FA0378C2CFA8DE2BFE20987FB5A7C87BE15339C0AD3343EDFCB9937E5`；03 `D929EE669F8FCD8CBAD69D99D9CE5CC0D4CD9BA581C60D0A5387CEBC64AE06F0`；04 `B0106B0403605156A8B3014852C23B150EAF97AF7087FF45EADCCFBFE472B52B`；Installer `820010E22CD82A7AB1E3E9B78F5E9B0B5E6E6A1D8CFDA6CCAD7906F617492BFA`。
- **Release Note**：已根据用户追加规范调整为只保留更新内容；每条变更单独一行，使用 `[新增]`、`[更改]`、`[移除]` 前缀，不再放安装顺序、校验和或安装器说明。
- **ModelScope**：`AerithDream/mpv-vanta-edition/v1.5.5/` 六个公开资产均上传成功；六条匿名直链 HTTP 200 且 Content-Length 与本地一致；01、04、VantaInstaller 下载回测 SHA-256 与本地一致。私包未上传。
- **流程更新**：按用户明确要求，《发布流程.md》已追加 Release Note 规则，并将旧的“说明包含安装顺序/校验和”要求改为“Release Note 只保留更新内容，其余信息写入版本记录或包内 README”。
- **收尾提交**：本条将与流程规范增量一并提交为 `docs: record v1.5.5 release results`；保留用户原有的《发布流程.md》其它未提交改动与 `.zcode/` 临时目录，不做清理或覆盖。

### 2026-08-27 17:43 · uosc MediaInfo 左上角误显问题定位

- **现象**：鼠标靠近播放器左上角时，底部 MediaInfo 媒体参数胶囊再次渐显。
- **根因**：`MediaInfo` 在 `Element:init()` 时继承默认坐标 `(0,0,0,0)`，实际绘制胶囊时只保存 `layout_x/layout_y/layout_width`，没有调用 `set_coordinates()` 更新自身命中矩形；因此接近左上角原点会被误判为接近 `media_info`。
- **历史**：`MediaInfo.lua` 随提交 `e87365b`（2026-08-07）首次加入；v1.3.2 及更早没有该文件，v1.4.1～v1.5.5 均包含同一遗漏，期间没有补上命中坐标同步。
- **交互核对**：胶囊中的硬解、分辨率、动态范围、视频编码、帧率、音频编码、声道布局和网络/码率均为状态展示；只有“实时码率/平均码率 + 数值”区域注册了点击，用于循环切换两种码率显示。
- **本次变更**：未修改运行代码或配置；仅记录诊断。后续若修复，应让 MediaInfo 的实际绘制范围参与自身 proximity 计算，同时保留胶囊的码率点击命中区。
- **Git 状态**：保留用户已有的 `发布流程.md` 未提交改动和 `.zcode/` 未跟踪目录，未做清理。

### 2026-08-27 17:58 · uosc 底部显隐链修复

- **显隐关系**：保留 `Controls → Timeline/MediaInfo → Speed` 的既有锚定关系；`Controls` 和 `Timeline` 的 proximity 改为只计算鼠标 Y 轴距离，`MediaInfo` 禁用自身 proximity，`Speed` 继续直接复用 MediaInfo 可见度。
- **左上角误显**：MediaInfo 不再让基类默认 `(0,0,0,0)` 参与显隐，鼠标靠近左上角不会再暴露底部胶囊。
- **悬停渐隐**：移除 `get_timeline_hover_fade()` 的水平范围门槛，并将速度区域保持可见判断改为仅检查 Y 轴；同一高度水平移动不改变底部组件显隐。
- **改动文件**：`portable_config/scripts/uosc/elements/Element.lua`、`Controls.lua`、`Timeline.lua`、`MediaInfo.lua`、`lib/utils.lua`。
- **验证**：139 个 Lua 文件 LuaJIT `loadfile` 全部通过；完整配置空闲启动 6 秒和短视频 3 帧启动均退出码 0，未发现 `[e]/[f]`、Lua error 或 `Cannot find`；目标文件 UTF-8 无 BOM/LF，`git diff --check` 通过（仅 Git 的 LF→CRLF 提示）。
- **Git 状态**：功能代码及两份 HandShake 记录为本轮改动；继续保留用户已有的 `发布流程.md` 改动和 `.zcode/` 未跟踪目录，未提交。

## 2026-08-27 18:25

### v1.5.6 发布准备与 02/03 复用规则

- **流程决定**：用户明确批准将“02/03 打包输入确认未变化后原样复用上一版本归档”的规则写入《发布流程.md》，用于节约大型资源包重复压缩时间；该流程文件变更已获授权，不再按 §3.2 阻断本次发布。
- **复用核验**：`portable_config/shaders`、`portable_config/vs`、`vs-plugins`、`vs-coreplugins`、`vs-scripts` 和 `Faster-Whisper-XXL` 均无 Git 跟踪改动，且相对 v1.5.5 产物时间点没有文件修改；来源 v1.5.5 归档 `7z t` 已通过，待复制后对新文件名再次测试。
- **发布构成**：01/04 因含本次 uosc 修复将重建；02 两卷和 03 计划逐字节复制为 v1.5.6 规范文件名；VantaInstaller v0.3.12 因源码无改动沿用；私用全量包本次不重建、不上传。
- **记录状态**：已建立 v1.5.6 版本记录占位；待完成构建、内容门禁、GitHub Release、ModelScope 同步和发布后收尾。

## 2026-08-27 18:53

### v1.5.6 本地构建与发布前验收

- **产物**：01 Base 和 04 Config 已用 v1.5.6 重建；02 两卷、03 Faster-Whisper 与 v1.5.5 来源归档逐字节一致后改名复用；VantaInstaller v0.3.12 因源码无改动沿用。
- **归档测试**：新文件名下 01、02（两卷）、03、04 均 `7z t` 通过；02 分卷分别为 1,992,294,400 和 781,554,918 bytes，均低于 2 GiB。
- **内容门禁**：01 的 `script-assets/`、`ffmpeg/ffmpeg.exe`、`.vanta-version` 存在；04 排除启动素材、fonts、licenses、`.vanta-version` 和 `window_state.conf`；公开包无根级 backup、构建/发布泄漏、缓存、调试产物或 Lossless/Steam 专有文件。
- **版本标记**：根目录和 01 包内 `.vanta-version` 均为 5 bytes 的 `1.5.6`，无 BOM、无换行；`build/` 暂存已清理。
- **运行验证**：139 个 Lua 文件语法通过；完整配置空闲 6 秒、短视频 3 帧（显式 `--idle=no`）和 VantaInstaller 启动探针通过。
- **校验和**：本地 SHA-256 已写入 `version/版本迭代记录.md`；待提交构建记录、推送 v1.5.6 标签、创建 GitHub Release 并同步 ModelScope。

## 2026-08-27 19:16

### v1.5.6 GitHub/ModelScope 发布收尾

- **GitHub**：v1.5.6 Release 已为正式、非草稿、非预发布状态，共 6 个公开资产；远端文件名、大小和 GitHub digest SHA-256 均与本地一致。
- **ModelScope**：`AerithDream/mpv-vanta-edition/v1.5.6/` 六个公开资产上传成功；匿名直链均 HTTP 200，`Content-Length` 与本地一致；私用全量包未上传。
- **提交与标签**：`master` 与 `origin/master` 已同步，`v1.5.6` 标签已推送；待将本次发布收尾记录提交为 `docs: record v1.5.6 release results`。
- **版本边界**：用户随后提出的 HDR 参考白亮度档位扩展属于下一次配置变更，未混入已发布的 v1.5.6。

## 2026-08-27 19:26

### v1.5.6 HDR 参考白亮度档位覆盖

- **用户决定**：将 `Ctrl+T` 序列从 `auto → 100 → 203` 扩展为 `auto → 50 → 80 → 100 → 203 → 300 → 400`，并明确覆盖现有 v1.5.6 Release。
- **代码改动**：已修改 `portable_config/input.conf`，仅增加 `hdr-reference-white` 的循环档位；mpv 支持范围和其它 HDR 参数不变。
- **资产范围**：配置进入 01 Base 与 04 Config，因此只需重建并覆盖这两个同名资产；02 两卷、03 和 VantaInstaller v0.3.12 保持原资产。
- **远端策略**：保留现有 v1.5.6 标签，待本地构建/验证通过后使用同名 `--clobber` 覆盖 GitHub 01/04，并覆盖 ModelScope 对应文件；Release Note 与版本记录同步增加本次更改。

## 2026-08-27 19:32

### v1.5.6 HDR 覆盖修订本地构建完成

- **包内配置**：01 Base 与 04 Config 均已重建，包内 `input.conf` 已核验包含 `hdr-reference-white auto 50 80 100 203 300 400`。
- **本地验收**：01/04 新归档 `7z t` 通过，内容门禁、根目录和 01 包内 `1.5.6` 版本标记、02/03 原样复用字节校验均通过。
- **功能验收**：完整配置空闲启动 6 秒、短视频 3 帧启动通过；02/03 和 VantaInstaller v0.3.12 未重新构建。
- **新校验和**：01 `8076F0B0591E0BEB1552B23BE3BAED5B5F3A75FC13A37F0D71367EC2A83C877C`（136,429,758 bytes）；04 `AA09A779B4D875ADBDF2F692571FA9DA129FAE423067821928013C314543AB45`（5,142,281 bytes）。
- **远端状态**：GitHub/ModelScope 仍需用新 01/04 覆盖；02/03/Installer 远端资产保持不变。

## 2026-08-27 19:46

### v1.5.6 HDR 覆盖与私包完成

- **GitHub 覆盖**：01/04 同名资产已使用 `--clobber` 覆盖；6 项资产无重复，新的本地 SHA-256 与 GitHub digest 全部一致，Release 保持正式非草稿状态，Release Note 已同步 HDR 档位说明。
- **ModelScope 覆盖**：01/04 同名文件上传完成；六项匿名直链均 HTTP 200、大小一致，覆盖后的 01/04 下载 SHA-256 与本地一致。
- **私包**：按用户要求在上传完成后生成 `release/mpv-full-private-v1.5.6.7z`；`7z t`、门禁、HDR 配置、`1.5.6` 标记、Faster-Whisper 占位说明和内置安装器 SHA-256 均通过。私包未上传。
- **私包校验**：3,004,610,217 bytes；SHA-256 `D84E2D8FFD5DB1FDC333AC22166AEFCC826715798F1C7E2C9CAB541E95047ECC`；构建暂存已清理。
- **记录状态**：待提交 HDR 覆盖及私包生成的最终记录；v1.5.6 标签保持原标签，不重新打标签。

## 2026-09-05 19:56

### HDR 参考白默认值与持久化

- **用户需求**：HDR 参考白亮度不应每次打开都回到 203；默认使用 `auto`，查询失败时以 203 兜底，并持久化用户通过 `Ctrl+T` 选择的值。
- **代码改动**：`portable_config/mpv.conf` 将 `hdr-reference-white=auto` 设为显式全局默认；`portable_config/profiles.conf` 移除 `[HDR]` 中的固定值，避免每次 HDR 文件载入覆盖持久化值；`portable_config/script-opts/persist_properties.conf` 将 `hdr-reference-white` 加入已有 `volume,vf` 持久化白名单。
- **持久化决策**：依赖 mpv 官方 `auto` 行为；当前配置注释已说明 Windows 显示器查询失败时回退到 `203 cd/m²`。不在条件 profile 中再次写入 203/auto，以免覆盖已恢复的用户选择。
- **验证**：`git pull --ff-only` 已是最新；LuaJIT 语法通过；`input.conf` mpv 解析退出码 0；`mpv --show-profile=HDR` 确认 profile 不再包含 `hdr-reference-white`；完整配置 `idle=no` 启动 smoke test 退出码 0；隔离 mpv 往返测试确认 `auto → 100 → 保存 100 → 下次启动恢复 100`；3 个修改文件均为 UTF-8 无 BOM、LF，`git diff --check` 通过。
- **未改动**：`portable_config/input.conf` 的 7 档 `Ctrl+T` 序列保持 `auto → 50 → 80 → 100 → 203 → 300 → 400`；项目版本和已发布资产不变，本次未执行打包或发布。
- **Git 状态**：`master` 与 `origin/master` 同步；本次修改的 3 个 HDR 配置文件未提交；用户原有 `portable_config/script-opts/window_size_position.conf` 修改及 `.zcode/` 未跟踪目录均保留。
- **下一步**：建议用户实际播放 HDR 片源，用 `Ctrl+T` 选择一个值并重启 mpv 确认；提交前可将本次 3 个配置文件单独 `git add`，不要误纳入用户已有改动。

## 2026-09-05 20:15

### 全局设置持久化审计与补充

- **审计结果**：窗口尺寸/位置/置顶、音频直通模式、启动页、idle 图片、uosc 界面状态和音量已有独立或统一持久化；GLSL 着色器按现有约束不跨启动恢复。
- **本次纳入统一白名单**：`audio-device`、`title-bar`、`tone-mapping`、`hdr-compute-peak`、`hr-seek-framedrop`，以及字幕字体、ASS 样式覆盖、视频信息传递、颜色兼容、时序修复、bidi 兼容和黑边输出等全局字幕偏好。
- **边界决策**：轨道选择、速度、延迟、画面变换、循环、逐文件滤镜和可见性等受 `reset-on-next-file` 约束的状态不持久化；`target-trc`、`target-colorspace-hint`、ICC、gamut、混合字幕、PGS 输出等会被 profile 改写的选项不纳入；声道/独占模式继续交由音频直通脚本管理。
- **profile 处理**：`HDR2SDR` 中的 `tone-mapping=auto` 和 `hdr-compute-peak=auto` 保留为启动默认，持久化脚本启动后恢复用户值；未发现条件 profile 对新增白名单的运行时覆盖。
- **验证**：新增白名单下临时隔离 mpv 完成“写入 JSON → 第二次启动读回”的往返测试；LuaJIT 语法、完整配置 `HDR` 启动、profile/输入配置检查及 `git diff --check` 均通过；测试临时目录和脚本已清理。
- **未改动**：项目版本、发布资产、`input.conf` 的 HDR 7 档快捷键序列和用户已有的 `window_size_position.conf`、`.zcode/` 均保持原状；本次未执行打包或发布。
- **Git 状态**：`master` 与 `origin/master` 同步；本次 3 个配置文件及 HandShake 记录未提交，用户已有改动继续保留。
- **下一步**：建议实际切换一次新增菜单项并重启确认体验；提交时只暂存本次配置与记录文件，避免带入用户已有改动。

## 2026-08-27 19:33

### v1.5.6 覆盖后生成私用全量包

- **用户追加决定**：先完成 GitHub/ModelScope 的 01/04 同名资产覆盖及远端核验，再生成私用全量包。
- **私包范围**：使用覆盖后的 v1.5.6 01、原样复用的 02、覆盖后的 04，加上 Faster-Whisper 占位说明和最新 VantaInstaller；私包只在本地保留，禁止上传。

## 2026-09-05 20:32

### v1.5.7 发布前置检查

- **版本确认**：用户确认 Z 版本号加 1；当前版本由 v1.5.6 提升为 v1.5.7，VantaInstaller 继续使用独立版本 v0.3.12。
- **3.1 Git**：已执行 `git status --short --branch` 和 `git fetch origin`；`master` 与 `origin/master` 同步。当前未提交项包含本次配置/记录改动，以及用户已有的 `portable_config/script-opts/window_size_position.conf` 和 `.zcode/`；后两者不纳入发布提交。
- **3.2 Gate**：不触发。本次为 `portable_config` 普通配置/脚本选项变更，不改包结构、构建入口、核心运行时、安装方式、版权边界或发布流程。
- **3.3 文档**：已建立 v1.5.7 当前版本记录；README 安装顺序、包结构和下载方式无变化，不需修改。
- **3.4 功能**：Lua 语法、完整配置启动、HDR profile、输入配置、持久化往返、UTF-8 无 BOM/LF 和 `git diff --check` 已通过。
- **构建覆盖**：`build-01-base.ps1` 和 `build-04-config.ps1` 会递归带入本次 `portable_config` 改动；02/03 输入目录无 Git 改动，计划按 4.1.1 核验后逐字节复用 v1.5.6；VantaInstaller 源码无改动，沿用 v0.3.12 候选。
- **发布计划**：完成 01/04 构建、02/03 来源归档下载/核验/复用、私用全量包本地构建与门禁后，提交功能/版本记录，创建并推送 `v1.5.7` 标签，发布 GitHub 六项公开资产，再同步 ModelScope 六项资产；私包禁止上传。
- **风险与待办**：当前 `release/` 为空，02/03 v1.5.6 来源归档和规范命名的 VantaInstaller 需从现有本地候选/远端补齐；完成后补写全部 SHA-256、资产大小和远端核验结果。

## 2026-09-05 21:18

### v1.5.7 本地构建与发布前门禁

- 01、02 两卷、03、04 均已从本地输入重建并通过 `7z t`、内容边界、版本标记和分卷大小检查；公开候选共六项，installer 沿用 v0.3.12。
- 147 个 Lua 文件语法检查、完整配置实际启动 smoke test 和 VantaInstaller 启动探针通过；完整配置退出码为 0，测试源仅出现既有 `auto_profiles` 元数据缺失警告。
- 私用全量包仅保留一份完整产物 `release/mpv-full-private-v1.5.7.7z`，已含 installer，不上传任何公开发布渠道；`build/` 临时目录已清理。
- 本地 SHA-256 与大小已写入 `version/版本迭代记录.md`；待提交构建记录、推送 `v1.5.7` 标签、创建 GitHub Release、同步 ModelScope 并补写远端核验结果。

## 2026-09-05 22:11

### v1.5.7 GitHub 与 ModelScope 发布完成

- GitHub `v1.5.7` Release 已正式发布，状态为非草稿、非预发布，恰好包含 6 个公开资产；文件名、大小和 GitHub digest SHA-256 与本地逐项一致。
- ModelScope `AerithDream/mpv-vanta-edition/v1.5.7/` 六项公开资产上传成功；匿名直链全部 HTTP 200，`Content-Length` 与本地逐项一致。
- 私用全量包 `release/mpv-full-private-v1.5.7.7z` 仍只保留本地一份完整产物，含 installer，未上传 GitHub 或 ModelScope；公开 `release/` 目录保留 6 项发布文件和该私包。
- `v1.5.7` 标签及 `master` 已推送；最终收尾记录已整理，提交后再次确认构建暂存目录、工作区和远端同步状态。

## 2026-09-06 11:19

### Hills 外部播放器 Emby 起播失败排查

- **用户问题**：Hills Windows 外部 mpv 播放 Emby 网络视频时，取链/缓冲等待期间看起来约 2–3 秒就停止。
- **已确认现象**：`portable_config/files/mpv.log:1` 的 mpv 命令行媒体参数已经包含 `.../embyhttps://cdn...`；`0.247s` 启动的 yt-dlp 预解析在 `4.343s` 以 HTTP 403 失败，随后 mpv 在 `4.383s` 请求同一个坏地址，`6.982s` 收到 HTTP 403，并在 `6.983s` 记录 `loading failed (reason 4)`。
- **责任边界**：Hills 注入的 `hills_external_reporter.lua` 仅监听并输出播放事件，不改 URL。坏 URL 在 mpv 启动参数阶段已经存在，优先级高于 mpv 缓存和网络超时配置，具体来源仍需在 Hills 外部播放器与 Emby/线路返回值之间确认。
- **mpv 配置审计**：本地 `mpv.conf` 已启用 `cache=yes`、`demuxer-max-bytes=300MiB`、`cache-secs=15`、`demuxer-readahead-secs=15`；本机构建 `--list-options` 显示 `network-timeout` 默认 60 秒、`cache-pause-initial` 默认关闭。故当前 2–3 秒停止不是 mpv 默认网络超时。`ytdl_hook.conf` 的 `try_ytdl_first=yes` 与只匹配 URL 末尾 `.mkv` 的排除规则，会让带签名查询参数的 `.mkv?...` 先额外触发 yt-dlp 探测。
- **验证命令**：`git pull --ff-only`（Already up to date）；mpv `--version`/`--list-options`；LuaJIT 模式检查；读取 Hills 1.3.1.0 外部报告脚本；日志时间线和脱敏 URL 形状检查；坏地址与截取出的 CDN 地址的 curl 状态探测均未产生可用媒体响应。
- **本次文件变化**：仅追加本状态记录和 `version/工作进度.md`；未修改 `portable_config` 配置/脚本、Hills 文件或用户已有的 `portable_config/script-opts/window_size_position.conf`，未更新版本号、未打包/发布。
- **下一步**：优先升级 Hills Windows 客户端并复测命令行 URL 是否仍出现 `/embyhttps://`；若 URL 修复后仍有额外等待，再单独调整 ytdl 预解析排除规则。项目版本保持 v1.5.7。
- **Git**：开始排查前 `master...origin/master` 同步；工作区原有 `window_size_position.conf` 修改和 `.zcode/` 未跟踪目录继续保留，本次状态/进度记录改动尚未提交。

## 2026-09-06 12:54

### Hills 1.4.1.0 内置与外部 mpv 网络路径对比

- **版本与组件**：本机 Hills Appx 已为 `Mountains.HillsLite 1.4.1.0`；安装包内同时存在独立的 `data/player/HillsPlayer.exe` 和 `libmpv-2.dll`，不是调用项目根目录的外部 `mpv.exe`。
- **内置播放器证据**：HillsPlayer 的 mpv 日志记录其通过 `http://<Emby>/emby/videos/.../original.mkv` 会话地址播放，并设置 `Hills Windows/1.0.1` User-Agent；该次打开约 0.15 秒完成，随后成功读流并以 `success` 结束。
- **外部播放器证据**：最新 `portable_config/files/mpv.log` 的启动参数已直接收到 `https://cdnfhnfile.115cdn.net/.../*.mkv?...`，不再有 `.../embyhttps://`；yt-dlp 约 3.176 秒收到 HTTP 403，mpv 随后在约 3.395 秒记录 HTTP 403 和 `loading failed (reason 4)`。
- **签名验证**：对当前外部 URL 做不下载媒体的 Range 探测，直连、显式 HTTP/SOCKS 代理、浏览器 User-Agent、Referer 和 HTTP/1.1 均返回 AliyunOSS `invalid signature`；因此不是 mpv 的 2–3 秒缓存/超时，而是 Hills 外部流程传出的直链签名或取链时机不正确。显式代理也未改变结果。
- **结论与边界**：内置播放器由 Hills 自己取得新鲜 Emby 会话流，外部模式只接收 Hills 已经生成的单个 CDN URL，且 reporter Lua 仍仅上报事件。外部修复应让 Hills 刷新并传递有效签名 URL，或改传 Emby 会话地址/中转地址；仅调大 `network-timeout`、`cache-secs` 或关闭 yt-dlp 不能修复 403。
- **本次文件变化**：仅更新本状态记录和 `version/工作进度.md`；未修改 `portable_config`、Hills 文件、用户已有 `window_size_position.conf` 或版本/发布资产。未记录签名 URL、API key 或请求 ID。


## 2026-10-04 12:59 · 播放与画质现代化、本机回归及杳知徽标更新（未发布）

- **范围与授权**：按用户已批准方案实施；追加跟进杳知起播徽标。Windows 10/11 为目标，不再受 Win7 约束。本轮不打包、不发布、不修改《发布流程.md》，版本仍 v1.5.7。开始时 `git pull --ff-only` 已同步；未创建提交／推送。
- **初始工作区**：既有 STATUS、工作进度、startup_format_logos.conf、window_size_position.conf 和 .zcode/ 已单独保留；两份用户选项与初始备份逐字节相同。初始备份及旧核心／工具在忽略目录 `backup/modernization-20261004/`。
- **组件**：验证官方资产 digest 后替换 shinchiro 20261004 整套核心（mpv/FFmpeg/libplacebo），升级 yt-dlp 2026.08.19、TorrServer MatriX.145.1；uosc 5.13.0 和 umpv 1.5.1 保留。17 项现有上游逐源审计，366 Shader 一致，定制差异保留，合并 hdr-mode 的失败恢复与轮询修复。
- **VS 决策**：R80 的 Python 导入通过，隔离直接 mpv 测试在初始化退出 1，证据 `tmp/modernization/vs80-test.log`；维持 Python 3.14.6＋R73＋K7sfunc 1.3.1 现有整套，10012 个文件及 Python 包元数据锁定。K7sfunc 新版 1.8.1 不单独交付；插件／模型无可靠版本时以 SHA-256 标识。未知来源／专有授权须在以后公开打包前补证。未改系统 PATH。
- **弹幕退役**：移除活动目录、专属配置、菜单／按键／审计入口；共享依赖与历史开发备份保留。新安装器检测退役标记后隔离到根 backup，保留目录内下载数据，拒绝跟随链接；真实迁移源码测试通过。旧公开安装器和手动解压不能自行清理残留，文档写明操作步骤。
- **增强**：新增 quality.lua／quality/probe.py、状态与模型准备菜单。默认 AI、Shader 超分、去色带与轻量时间插值关闭；固定降噪→AI 超分→AI 补帧顺序，推荐同类互斥，原分辨率无预缩小，720p 性能方案显式标注。只清理三项自有标签及自有 Shader；取消／超时／切片使旧回调失效，准备完成仍需用户手动启用。HDR／广色域推荐增强暂时封锁，AMD 不开放 NVIDIA 专用后端。
- **统计**：独立 Windows 原生 CPU／PDH GPU 指标模块；关闭停止采样、异步不重叠、切片失效、布局缓存／动态限频。修正覆盖层字体坐标尺度并重新做完整三轮测试。兼容查询关闭／切片取消测试通过。
- **色彩**：默认 gpu-next、d3d11va-copy、BT.709/sRGB 目标，不强制 scRGB／HDR，不自动叠加创意调整。状态分别显示原始／推断源参数、滤镜输出、目标与亮度标尺、ICC、交换链未知。3FP 仅参考能力与标尺／回退思路；不复制渲染器，不采用 T0 排名，不把源位深、中间 FP16、交换链和面板统称 16bit。
- **杳知徽标**：官方 1.0.6-2 资产 SHA-256 已核验，manifest v23→v24，新增 24 张 DRA 素材并保留 MIT 署名。视频徽标不等待迟到音轨、几何就绪触发已差异合并；保留本地真实格式优先、四种黑边模式、用户双路／白色选项。格式识别与 DRA 预览、双字幕截图复核通过；DRA 音频实际解码仍需素材。
- **验证**：131 个活动 Lua、23 个 Python/VPY 语法通过，Shader 引用零缺失、无活动弹幕入口；Windows PowerShell 5 解析与更新器官方资产选择／自更新失败回滚通过（UTF-8 BOM 兼容中文脚本）；Vanta.Core 构建 0 警告／错误。真实完整配置 HEVC 8/10bit、广色域 SDR、带静态标记 HDR10、HLG，原色／传递函数断言通过。早期丢标签的 H.264 结果作废。HEVC 10bit 硬解、WASAPI 初始化、双字幕、HTTP 文件播放、AI 24→48fps、重复选择、快进、组合顺序、取消、切片、失败回退均通过。
- **性能实测**：固定 1280×720 24fps，旧／新 stats 关闭／首次打开／反复开关／持续显示各 3×6 秒，共 24 次，未新增掉帧／错时／延迟；新版外部查询全部 0，旧持续三轮 18/22/18。主进程 CPU 未测得下降，不计旧子进程 CPU；新版文字尺度变化包含在测试中，不宣称总体降耗。额外 720p60／1080p23.976 无掉帧，2160p30 短起播窗口累计 1 帧，记录而非隐藏。
- **交付**：`docs/modernization/实施报告.md`、`升级和回退.md`、上游／新旧核心／逐次统计／播放／尺寸 JSON、`portable_config/components.lock.json` 与 tools 下复核脚本。运行时二进制、候选资产、日志、截图和备份受 Git 忽略；仅同步 Git 不能复现整个本地环境。
- **待验证／下次交接**：NVIDIA、Intel、HDR 显示输出、Dolby Vision P5/P7/P8、真实高负载长时段与仪器色准未验收，表已交付。R80 需整套隔离解决便携 VSScript 后再升级。将来发布必须按发布流程 3.2 提交核心／运行时／包内容 Gate，由用户决定，不自动豁免。建议保留本轮 Git 提交后再切设备；当前有未提交改动。


## 2026-10-04 13:02 · 最终差异与菜单校验

- 推荐增强和色彩入口已去重；完整 Shader 用途库／专家库保留。再次通过 131 Lua／23 Python 语法、引用／退役入口、用户选项逐字节、徽标素材完整性、发布流程未改和 git diff --check。更新器 Windows PowerShell 5 直接 ParseFile 与失败回滚测试通过。
- 本轮文件均为 UTF-8／LF；用户两份既有选项保留原始字节。新增 UTF-8 BOM 仅用于兼容 Windows PowerShell 5 解析中文的维护更新器／测试脚本。没有测试会话或后台准备进程遗留。
- 未创建提交／推送／新发布；当前仍保留用户既有修改及本轮未提交实现，切设备前建议先提交并另存忽略的运行时和备份。


## 2026-10-04 13:20 · 菜单架构规划（建议稿，未实施）

- 应用户请求审阅 input.conf 和 quality 动态菜单。问题为画面处理／窗口／导航入口分散、完整 Shader 双索引与旧配置组重复、重置范围和子页面标题不明确。
- 建议一级收敛为打开、播放、画面、音频、字幕、界面、工具；着色器提升为画面 → 着色器；保留完整算法库、常用组合和快捷键，移除第二套完整 Shader 重复展开。
- 规划、功能迁移表、关闭范围、状态规则及三阶段实施写入 docs/modernization/菜单架构规划.md。仅形成建议，未改 input.conf、脚本或快捷键，不视为用户已批准该架构。
- 现有现代化工作区保持未提交，不打包／发布；下一步依用户反馈定稿菜单再实施。


## 2026-10-04 13:32 · 菜单规划补充可选组件边界

- 用户指出着色器与 nv／滤镜组件在分发中可独立安装。规划改为画面下着色器、VS／AI 滤镜、内置处理分区；NVIDIA 后端额外检查显卡支持。
- 补充缺组件简洁灰色入口、逐方案依赖检查、实际准备结果、启用前复查、重新检测与非全量安装验收矩阵。不假设包标记等于组件齐全；不改变现有包编号／发布流程。
- 仅更新 docs/modernization/菜单架构规划.md 与记录，未改真实菜单／快捷键；旧高级入口能力检查仍是待实施要求。


## 2026-10-04 13:54 — 菜单架构实施（Asia/Shanghai）

- 用户已确认按前述规划更新实际菜单；使用 HandShake，阅读 AGENTS.md、STATUS 与规划；INDEX 不存在。git pull --ff-only 提示 Already up to date，master 与 origin/master 同步。
- input.conf 收敛为打开／播放／画面／音频／字幕／界面／工具；底部最小化／退出保留。原快捷键集合与原 Shader 组合效果保留；常用 Shader 快捷键接入同一动作目录；全部 VF 清空同步管理状态。
- quality.lua＋quality_shaders.lua＋quality/shaders.json：Shader 与 VS／AI 分区，387 个既有 GLSL 引用、34 类算法、完整预设链保留；缺文件置灰／启用复核，手动 Shader 与推荐超分／补帧互斥；来源查看／逐项移除／全部清空。Shader 不加载 VS，VS 首次打开才核查组件；NVIDIA 专用方案检查显卡。关闭菜单后异步结果不会重新打开旧页面。
- 模型／推理 DLL 最终能力仍在后台准备验证，VS 整套校验未放宽。不得将菜单「点击准备」等同于已完成推理；未改变手动高级项跨文件策略。
- 验证通过：tools/check-modernization.py（132 Lua、24 Python、用户既有选项字节保留、发布流程未改）；test-menu-architecture.py（真实全配置／基础／Shader 菜单树、快捷键集合与引用）；test-shader-menu.lua（缺包／缺文件／完整组合／启用复核／互斥／状态管理）；test-quality-state.lua（四种组件组合、异步故障、NVIDIA 拦截、清空状态同步）；test-quality.py（AMD DirectML 实际准备／启用／重复选择／快进／CCD→超分→补帧／切片清理）；git diff --check。真实截图 tmp/modernization/menu-shaders.png 与 menu-vs.png 已视觉检查。
- 变更说明见 docs/modernization/菜单架构规划.md 和 README。回退备份 backup/menu-architecture-20261004/input.conf 与 scripts/quality.lua 是本次改动前的版本，不覆盖此前现代化；临时测试配置与素材位于 tmp/modernization/。
- Git 工作区保留此前未提交改动及 .zcode/；本轮未提交、未推送、未打包、未发布，未修改发布流程与版本号。完成逻辑检查后建议分批 git add／git commit 保留里程碑；NVIDIA／Intel 实机仍待外部验证。


## 2026-10-04 15:22 — 回退菜单架构实施（Asia/Shanghai）

- 用户明确要求回退，仅撤销最近一次菜单架构改动。input.conf 与 quality.lua 从 backup/menu-architecture-20261004/ 恢复并逐字节核对。
- 新增 quality_shaders.lua、quality/shaders.json、两项菜单测试移入 backup/menu-architecture-20261004/reverted-152218/；此前 test-quality-state.lua 恢复原故障注入测试；README 恢复原菜单说明。规划文件标记为已回退，历史记录保留。
- 此前现代化组件、VS 锁定、统计、色彩、弹幕移除、徽标与用户既有设置保持原状。停止本轮架构实施，后续调整范围需依用户具体指示。
- 未提交、未推送、未打包、未发布；master 与 origin/master 同步，工作区仍有此前未提交改动。
- 回退验证通过：原配置／脚本与菜单前备份逐字节一致；原增强故障注入、131 Lua／23 Python 语法、Shader 引用、用户选项保留及 git diff --check 全部通过。


## 2026-10-04 16:13 — 用户要求暂停实施，调查两类菜单（Asia/Shanghai）

- 用户最终改用「着色器／视频滤镜」两个一级分类，窗口设置明确留在画面；此前「NV 独立包」是用户记忆误差。当前打包清单 Extras 同时包含 Shader／VS／Python，未发现独立 NV 包。
- 暂停前 input.conf 已局部迁移、合并重复 Shader 用途索引、保留快捷键，增加视频滤镜分区；quality.lua 已按 Shader／VS 菜单过滤、增加原预设依赖检查、允许保留手动 Shader 组合。Lua 故障注入与 check-modernization.py 在最后一组菜单入口新增之前通过；后续尚未做完整菜单／组合实机回归，不能宣称完成或稳定交付。
- 用户随后明确「先等等，调查和规划」，已停止配置／脚本变更。本轮仅只读调查与文档记录。此前现代化与既有用户设置保留；局部调整前基线在 backup/menu-local-adjust-20261004/，不自行回退或继续实施。
- 调查官方 mpv 手册、PlayKit GLSL／K7sfunc／FAQ 与 input_uosc 示例，建议一级分处理体系、二级按用途、三级具体方案，完整库保留额外算法目录；单项组合和完整预设必须区分。Shader 阶段在 vf 后且 HOOK 有固定约束，deband／interpolation 不应冒充 GLSL 或 VS。
- 最新规划附在 docs/modernization/菜单架构规划.md；替代早先七类一级架构建议。等待用户明确后续实施范围。未提交、未推送、未打包、未发布；工作区仍含此前未提交改动。
- 本轮 git diff --check 发现中间配置 input.conf 末尾多余空行；因用户要求停止实施，没有继续修改配置，后续验收时处理。

## 2026-10-04 16:46 — 局部菜单与公开精选方案完成

用户授权采用公开优质方案并以桌面 RTX 3050／4060／5060 Ti 作为低／中／高负载参考，允许合理时执行。保留熟悉一级入口，着色器／视频滤镜分开；窗口设置在画面，统计／截图归工具、速度／循环归导航。没有恢复此前已回退的七入口全面重构。

- 精选 Shader：低档 FSRCNNX 8＋Anime4K Fast A/B/C；中档 ArtCNN C4F16＋Anime4K HQ A/B/C；高档 ArtCNN C4F32＋HQ A+A/B+B/C+A（至少 2×）。每项是独立选择，不把同档方案自动叠加。依据 Anime4K 官方完整组合与 ArtCNN 作者说明；性能档位是规划参考，非上游实测型号映射。
- 常用单项按用途分组，完整算法库及原方案保留；相对于局部调整前备份，387 个 Shader 文件引用全部保留，绑定键无增删。整套 Shader 预设只替换本类链，VS 状态独立；分别清空含本类手动项。快速 Shader 与 VS 超分状态也独立保存，回归覆盖互不移除。
- 缺 Shader 阻止执行；VS 根据组件／后端／GPU／准备结果判断能力；渲染器轻量插值与 deband 不混入 VS 分类页。精选入口仍阻止未经验证的 HDR／广色域处理。
- 验证通过：131 Lua／24 Python 语法及现代化检查；test-quality-state.lua 故障与跨类状态回归；validate-quality-menu.py 真实 IPC 菜单、五种精选预设、十二组 Anime4K、2× 门禁、双类独立清空、缺文件、切片和广色域门禁。真实 VS 超分菜单截图检查后端提示及禁用状态。git diff --check 通过。报告在 tmp/modernization/validation/quality-menu-results.json。
- RX 6600 上 ArtCNN C4F32 首次切换观察到约 160 秒编译等待，入口已提示首次编译可能较慢。该观察不是持续播放耗时；320×180 功能回归不能代替 1080p／4K 性能、色准或 NVIDIA 代表型号验收，后者保留外部实机待测。
- README 与菜单架构规划同步；备份仍为 backup/menu-local-adjust-20261004/。保留所有本轮先前工作区修改和用户定制。没有提交、推送、打包、发布或修改《发布流程.md》。

## 2026-10-04 17:04 — 仅恢复着色器与视频滤镜原方案

用户反馈两类菜单更混乱，明确要求恢复原方案、其他整理保留。以当前已发布 HEAD 的原始两类菜单路径为基准，恢复着色器的推荐、用途分类、专家库与视频滤镜的补帧、超分、降噪、片源修复等；逐项比对 797 个着色器路径与 33 个视频滤镜路径完全一致。新增 3050／4060／5060 Ti 性能档位撤下，三个 Preset-* 配置移除，旧常规配置组回到其它。

窗口设置仍在画面；工具中的统计、截图／导出及导航中的速度循环、书签保留。快捷键恢复原着色器方案（Ctrl+0 清空 Shader、Ctrl+1/2/3 为原推荐预设），工具中的系统恢复／状态菜单保留但解除冲突绑定。没有整体回退 input.conf，也没有回退核心、弹幕移除、组件锁定、统计与徽标等先前工作。

底层保留缺文件检查、Shader／VS 独立状态和后台准备机制，VS 静态菜单首次选择可自行触发组件核查；未开放的 DRBA／SVP／NV ArtCNN 旧位置保持禁用，不恢复直接加载失败滤镜。README、菜单说明与验证工具同步。操作前备份：backup/menu-two-restore-20261004-170037/。

验证通过：Lua 131／Python 24 语法和现代化检查；test-quality-state.lua 包含静态 VS 首次核查与两类状态独立测试；实际 mpv IPC 验证原目录生成、旧推荐方案、十二组 Anime4K、分别清空、缺文件、切片及广色域门禁；原两类路径完全恢复，其他整理入口仍存在；git diff --check 通过。工作区仍有先前现代化及用户修改，未提交／推送／打包／发布，《发布流程.md》未修改。

## 2026-10-04 17:08 — 五组基础画面操作归入画面

按用户明确要求，将视频滤镜中的「片源修复、画面变换、修复错误标记、帧率改写、色彩调整」五组共 13 项移至画面，画面变换与现有去黑边入口合并同组。仅修改菜单路径和分组位置，命令、快捷键与状态表达式逐字保留；着色器及其他菜单不变。操作前 input.conf 备份：backup/menu-picture-groups-20261004-170835/input.conf。静态核查五组不再位于视频滤镜，十三项命令／绑定不变。未提交、打包或发布。

## 2026-10-04 17:17 — 三种菜单同步核查

确认右键 uosc 从 input.conf 解析，Shift+右键 OSD 与中键原生菜单共用 dyn_menu 从同一 input.conf 生成的 menu-data。实际 mpv IPC 核查五组均在画面，视频滤镜无残留；uosc 主菜单成功打开。未修改活动配置。已运行播放器需重启，避免继续使用启动时缓存的旧菜单。

## 2026-10-04 18:51 — 3FP 发行版与 HDR 色彩管线核查

静态拆解用户提供的 FFF.Player.exe（2026.9.30+15995b807bf8a27037d2697fcdb89d13064ee247；SHA256 4AEFD9FFFC007D17858A4C85E9EFEEC639A6FF10E97627928CA28D843CB17C1B）。使用临时 ILSpy 与系统 D3DDisassemble，七组内置 Shader 与固定提交预编译数组逐字节一致；区分常规浮点计算、FP16 存储与最终输出。标准托管入口未设置 SDRscRGB模式，保持零，不能概括为任意 10bit SDR 自动进入 FP16。

HDR 为核心核查对象。基础 PQ→scRGB 有绝对亮度、负通道与 nits/80 标尺；基础 HLG 按 RGB 独立幂变换，与 BT.2100 加权 OOTF 不同，数学复算显示灰阶一致而彩色通道比例不同，不冒充 GPU 回读或最终面板色差。指定 EXE 同目录及拆包清单无 FFF.DolbyVision.Test.dll，外部授权扩展与基础层回退需分别验收；没有分析或绕过授权。

本机 mpv 五类素材各比较默认与 FP16，共十个独立会话；匹配 linear 后五类 GPU 错误为零，实际 FP16 scRGB 链确认。目标仍 SDR，不能宣称 HDR 实机色准通过。首轮 auto 初始化色彩空间不匹配及后续恢复保留证据。报告：docs/modernization/3FP与mpv色彩精度核查.md，含二进制证据、HLG 公式对照、实验配置及 HDR 优先验收表。研究工具与原始证据仅位于忽略目录 tmp/modernization/3fp-audit/，未纳入分发。

公开 T0／第二档／不如 Windows 播放器的排名缺同机测量依据。HDR 显示器、NVIDIA／Intel、真实 DV 素材及仪器色差测量仍待外部验收。本轮未启动 3FP GUI、未修改活动配置、菜单或 Windows HDR；未提交、打包、发布或修改发布流程。

## 2026-10-04 19:12 — 完善 mpv 色彩准确优化路线

用户要求完善色彩优化路线。本轮审计 mpv.conf、profiles.conf、hdr-mode.lua／hdr_mode.conf、quality_status.lua 与色彩菜单，结合发行版核查及官方文档，新增 docs/modernization/mpv色彩准确优化路线.md，并与 3FP 核查报告互链。

明确 P0 准确基线、P1 HDR 协商与统一状态管理、P2 诊断及数学／GPU 回读、P3 HDR 面板／多 GPU／动态格式验收。发现全局 HDR2SDR 启用 hdr-contrast-recovery=0.30；旧 HDR 脚本读取 target_contrast 属性有误、按亮度阈值判断 HDR 且恢复 SDR 写死 203。这些列为优先待修项；脚本当前 hdr_mode=noth，未启用。区分参考 ICC 与本机校准、FP16 请求与实际输出、源信息补齐与已知目标能力、HDR 格式识别与动态元数据执行。

保留现有菜单，色彩目标在画面；SDR 默认保留，HDR 优先验证 FP16 scRGB，并规划 PQ 兼容与明确 SDR 回退。每类亮度标尺、显示信息来源、跨屏失效、异步回调、运行时不可写选项／VO 重建、映射责任、功能／GPU／仪器三层验收与回退条件均写入路线。

本轮仅文档规划和记录，未改变活动配置、菜单、Windows HDR 或发布流程，未运行新增播放验收、未提交／发布。既有工作区修改保留；活动修复与 HDR 实机测量尚未实施，不能宣称已经优化完成。

## 2026-10-04 19:32 — 8K AV1 HDR60 实素材掉帧排查

用户提供 Downloads 中 LG OLED The Wild 8K HDR60 视频，实际 7680×4320／59.94fps／10bit AV1／BT.2020 PQ。mpv 当前配置及最小／fast、复制／直接／零复制硬解、关闭 VSync、Vulkan、禁脚本与纯解码对照共 13 个独立 mpv 会话。全部关闭；源文件与活动配置不变。

当前 8k-fix 成功选择 d3d11va，Shader／vf 为空，插值／去色带关闭。最小与轻量路线仍丢帧，copy 更慢；Vulkan 与 vo=null 硬解请求回退软件，不能算有效硬解对照。PDH 单次播放器 Video Codec 引擎约 99.6%，低 CPU；预热后的两次禁脚本播放仍明显掉帧。独立 gyan FFmpeg 2026-08-09 工具纯硬解 GPU 帧输出 null，起始快进预解码等待单独剔除，末段约 45.3fps，低于59.94fps；不是所有显卡／驱动／8K素材的普遍硬件上限证明。

新增 docs/modernization/8K-AV1掉帧排查.md，列出实际时长、推进与掉帧差分、渲染 pass、方法限制和处理建议，与色彩路线互链。原始数据／日志位于 tmp/modernization/，不分发个人路径及历史信息。优先建议 4K HDR60 或离线单独转换；未转码、未改驱动／Windows HDR／默认渲染精度，未提交／打包／发布。

## 2026-10-04 19:45 — VS Renderer-Player 1.0.4 同步与观感调查

只读核查用户提供便携包文档和 player.ini：3FP 核心／解码、预解码开启，文档说明原画直通与 VS 增强不同，增强路径有最新目标帧调度／自动降载；不能直接套用到本次原画 8K。包使用修改的 API14 3FP，源码基点获取失败，未把其他版本阈值冒充其实际实现。未启动 VS GUI 或修改其 INI，实际 GUI 呈现帧率／节奏尚未测量。

随包 FFmpeg 对同一片源纯硬解末段约45.2fps，前轮工具约45.3fps；没有证据证明 CLI 解码器突破60fps。独立 mpv framedrop=no 为零掉帧但墙钟10.10秒推进7.56秒，内部 avsync3.59秒，测试ao=null不能当听感测量。发现8k-fix强制audio覆盖启动display-resample；作废首轮显示同步对照，加载后IPC重设再验证，实际display-resample、165Hz，10.89秒推进8.84秒、VO丢帧增502，吞吐问题仍在。

新增 docs/modernization/VS播放器同步策略对照.md，与8K报告互链；原始数据tmp/modernization/vs-player-audit/。解释均匀低帧率、缓冲、降载与完整60fps的区别，不断言VS观感必然来自不同步。后续拆开8K硬解选择与同步策略，实测GUI唯一帧呈现／时钟／间隔分布。活动配置及视频未改，全部测试播放器关闭，未提交／打包／发布，先前工作区修改保留。


## 2026-10-04 21:14 — 色彩准确路线软件实施与本机验证

- 用户授权「推进并完成色彩准确优化路线」，继续实施而非只读规划；保留原着色器／视频滤镜及画面分类，没有重新设计一级菜单。既有未提交改动不回退。
- 新增 color-target.lua／color-target.conf；菜单三种实现共享 input.conf 的五个色彩入口。SDR／可信系统 ICC、受能力门禁的 scRGB→PQ→SDR、有界协商、重复点击幂等、切片旧结果失效、跨屏重检、只恢复本系统拥有的值。HDR 状态仍标实机色准待测；不可定位流拒绝需要重建的 HDR 路线。
- profiles.conf 的 HDR2SDR 对比度恢复 0.30→0，观感值留作 HDR-Contrast-Optional；8k-fix 保留 auto-safe，删除强制 video-sync=audio。旧 hdr-mode 默认不启用观察器，手动启用时按 PQ／HLG／DV 检测并委托新管理器，暂停有界等待、切片取消、只恢复自行改变前的系统 HDR。状态页分源／有效输入／滤镜输出／实际渲染目标与系统报告，不能确认的交换链／动态 HDR 执行标未知。
- 调试发现直接逐项改 D3D11 选项会多次重建 VO，产生格式错配及 HEVC 参考帧错误；apply-profile 单次也不能避免参考帧丢失。已用暂停状态＋暂撤原视频轨＋目标写入＋恢复视频轨的事务修复，最终模拟能力协商日志无 GPU／解码错误。早期 .4 秒回退检查不稳定，改为有界状态等待，后续回归通过。真实 HDR 硬解与远程重建仍待覆盖。
- 验证通过：132 Lua／28 Python；test-color-state（含未知／不可定位门禁、重复点击、写入失败、两级超时、旧回调、所有权、状态提示保持、视频轨／暂停恢复）；test-hdr-lifecycle；五类编码素材 validate-color-target（原生菜单新入口、SDR／ICC／恢复、源标记保持、实际 SDR 门禁、模拟能力实际 F16 scRGB 与回退，日志无错误）；RGB16 GPU PNG 1024 灰阶保留、最大采样码误差 0；10bit full／limited 端点；PQ／HLG／负值／FP16 数学参考。现有增强菜单、普通 HEVC10 硬解／音频／双字幕／HTTP 文件回归通过；git diff --check 无空白错误，只有已有 autocrlf 提示。
- 夹具初版 FFmpeg 的隐式范围转换曾污染端点，已固定输入／输出标记并验证无损解码 Y 为 0、64、940、1023。范围结果 limited=0/0/65534/65535，full=50/4150/60268/65535；这是 GPU 截图结果，不是显示仪器或线性纹理回读。
- 交付 docs/modernization/色彩优化实施与验证.md、color-validation-results.json、color-upgrade-manifest.json，更新路线／3FP核查／实施报告／同步报告／升级回退与 README；components.lock 新增色彩本地策略及许可。快照 backup/color-accuracy-20261004-203559/，五个原文件可单独恢复，移出新增管理器／选项，组件锁只撤 color_management，不全仓库 reset。
- 完成范围：P0／P1 软件和本机功能完成；P2 按需诊断、数学／GPU 截图及范围工具完成，未取得原生线性纹理回读；P3 HDR 面板／仪器／NVIDIA／Intel／完整 DV、动态 HDR 仍待外部验收。未进行 3FP／Windows 播放器 HDR 同机色准排名；不把 SDR 或模拟能力结果认定为 HDR 色准通过。
- Git：本轮开始 git pull --ff-only Already up to date，master／origin/master 仍为 7e302f8（v1.5.7）；工作区含本轮及既有修改，未提交。无打包／发布、无《发布流程.md》修改。需要保存既有差异后再按逻辑提交；版本不升，不更新版本迭代记录。
- 下一步：按报告外部表取得 HDR 显示器和测量条件，先完成原生线性回读与 HDR10／HLG 亮度／色块，再测多 GPU／真实拒绝／远程硬解重建与完整动态格式；VS GUI 帧节奏仍待实测。发布必须另走发布流程及 Gate。


## 2026-10-04 21:23 — 简化 ICC 用户提示

- 按用户要求移除色彩选择后的 Windows ACM 核查／可信性长提示；ICC 仅显示「色彩目标：系统 ICC」，状态页不再要求用户确认可信，菜单简化为「SDR · 系统 ICC」。技术核查依据留在维护文档，色彩设置与能力门禁不变。
- 同步原有故障回归的 ICC 预期及配置校验值。工作区原有未提交修改保留，未提交／打包／发布。
- 验证：色彩状态故障回归 PASS；git diff --check PASS。


## 2026-10-04 21:44 — 暂停 VS 对比，清理归档与项目架构整理

- 用户确认顺滑表现来自作者内部测试版本，并非已下载的 VS Renderer-Player，取消当前性能测试；没有启动 VS GUI、没有新 GUI／性能采样。此前尝试 Computer Use 发现原生接口不可用，用户明确禁止后没有再使用；后续不借 GUI 数据推断内部版。对照报告追加暂停及版本边界。
- 本轮先读 AGENTS／STATUS／Git 与当前目录，git pull --ff-only 返回 Already up to date。既有现代化、用户窗口／徽标和 .zcode 差异保留，没有 reset／提交／发布。
- 检查引用与现有构建源确认 mpv/fonts.conf 与 shinchiro 原始包逐字节相同，是字体支持目录，不能清理；便携 Python／VS 和其锁定运行库、四种诊断 BAT 原编码、关联脚本、开发备份及 v1.5.7 release 保留。
- 使用 PowerShell LiteralPath 原生搬移，先验证所有源在工作区、目标在指定 backup／trash 归档内、无覆盖目标和根级目录链接。185 项归档：tmp 原先 131 文件＋50历史目录；误生成空 $gateDir、_nul 和个人 dxdiag 诊断；过时 installer/configure-opengl-hq.bat。没有永久删除。普通文件逐个搬移前后 SHA-256 相同；目录整体移动，未递归计算内容哈希。
- 用户级归档 backup/project-cleanup-20261004-213930/，含 archive-manifest.json；过时 BAT 到 trash/project-cleanup-20261004-213930/installer/。原报告中的旧 tmp 路径按清单映射到新位置。tmp 根仅保留 modernization，本轮研究／夹具／原始证据仍可用；不公开个人日志／诊断数据。
- 新增 docs/项目架构.md、tools/README.md，更新 README／AGENTS 目录职责与当前支持，强调根运行库保持加载路径，活动配置只有 portable_config，开发／用户备份分开，tools 与 docs 和 doc 各有职责。本轮没有挪动构建入口或修改《发布流程.md》。
- 验证 PASS：185 项源／目标存在性和文件校验、字体与 shinchiro 包一致、文档链接；check-modernization：132 Lua、28 Python、Shader／退役入口、统计／用户选项／徽标／发布流程；普通 HEVC10 硬解、静音音频设备、双字幕、DRA 预览、HTTP 文件；git diff --check 无空白错误。测试进程正常结束。
- Git 仍 master／origin/master 7e302f8（v1.5.7），工作区不干净，含此前未提交修改及本轮文档／旧 BAT 删除。未打包／发布，版本未变。后续发布须复核退役入口与前轮组件 Gate；性能对照恢复前需取得对应内部版本、明确用户授权继续测试。HDR／多 GPU 等原未测验收仍待设备。


## 2026-10-05 00:34 — ChouKaguya 8K AV1 软解回退修复

- 用户询问 Downloads/ChouKaguya432048-Part.mkv 为何回退。读取实际 mpv 解码信息：AV1 Main、7680×4320、47.952fps、YUV42010、limited、BT.709／BT.1886 SDR，容器 111.874 秒；不是 HDR。源文件未改。
- 首帧最小 d3d11va／copy 均成功，完整配置却在首帧后 8k-fix 改 hwdec 后出现 Invalid repeated frame header OBU／Failed to read packet，硬解失败后转软解。禁脚本短测和初始 auto-safe 不回退，体现时序竞态，不能把短首帧通过当完整功能通过。
- 首次尝试 current-tracks/video/demux-w 条件仍迟到，真实回归失败；on_preloaded 实测 current-tracks 空而 track-list 尺寸已知。最终新增 hwdec-select.lua（MIT），on_preloaded 按可确定轨道尺寸写 file-local-options/hwdec。保留主配置 copy；显式 no／其他后端、非 D3D11、普通视频、未知尺寸、多轨 auto 不覆盖。旧 8k-fix 保留手动配置组，移除自动条件。
- PASS：真实完整配置三次启动、30 秒精确快进、普通文件回到 d3d11va-copy、切回保持 d3d11va，日志无硬解错误／软件回退，选择发生在尝试硬解前；模拟作用域与用户后端保护；check-modernization 133 Lua／29 Python 与引用、用户选项、徽标、发布流程检查。
- 备份 backup/hwdec-startup-20261005-002656/profiles.conf。报告 docs/modernization/8K-AV1硬解回退修复.md 和 hwdec-upgrade-manifest.json；更新工具／架构／回退文档与 components.lock 本地时序策略、当前色彩清单哈希。根运行库／色彩／同步默认未改。
- 初始 ffprobe 在本机 ffmpeg 目录及旧 VS 路径不存在，未下载替代工具；改用 mpv 实际帧信息确认位深色彩。独立 FFmpeg 探测显示 pixel format 未指定，未据此误判不支持。没有使用 Computer Use，也没有恢复 VS 性能对照。
- git pull --ff-only Already up to date；master／origin/master 7e302f8，保留既有未提交改动，未提交／打包／发布。原始日志可能含目录播放列表，不公开。此修复只保证本机当前初始化回归，不宣称任意 8K 实时吞吐或全显卡支持。


## 2026-10-05 10:21 — VS 1.0.5 正式包与 mpv 性能研究

- 用户重新授权以正式包和 ChouKaguya 8K AV1 片段继续对照；未使用 Computer Use。隔离解压 tmp/modernization/vs105，未覆盖已安装播放器或正式 INI、未修改视频或播放／显示默认设置。读取 AGENTS、STATUS 与既有调查；本轮开始 git pull --ff-only Already up to date，master／origin/master 7e302f8。
- 原包 SHA256 f2c80dd377e667b5cc64d3a1801219d0d15ec5a5fbbef4bd4f4a93b74a7e7c9d；实际 FFF.Native.dll 094c19e0658235dafa0c5b5d46e59c211c9390632c71794aad45e4dcfe95de50／API16，区别包内后续文档 FF49CFC 构建。取得官方 GitHub 420dd3ee 源码的 perf-3fp／ThreeFpApi ABI 和 MIT 许可，只使用该实际 DLL。
- 新增 benchmark-playback-compare.py、benchmark-vs105-native.py、benchmark-vs105-abi.py，创建自有可见 HWND，真实音频时钟／DXGI Present，以 IPC／C ABI／PID 级 PDH 测试，未操作 VS GUI。基础客户区 1280×720；完整 mpv 保留窗口脚本约1238×696。每组3次、15秒位置起约20秒墙钟，共39次，全部探针已退出。
- 实测：完整 mpv 硬解基本实时，复测新增掉帧0/0/7（探索6/0/0）；基础硬解0/0/0；准确sRGB补测1280×720、三次0/0/0、进度约1.000、GPU passes约6.61ms。所有硬解样本 d3d11va，解码掉帧增量0，无软解回退。3FP默认Jinc净接受25.26fps、双线性25.73、D3D11原生30.65；请求tearing+pacing后Jinc26.65，未恢复实时。强制软解mpv约0.598倍／12.30核，3FP约0.612倍／12.50核、净接受14.71fps。
- 3FP Present等待约28–38ms，解码计数接近源fps而接受帧显著少；不能仅归因Jinc或同步选项，也不能凭计数定位驱动／DWM具体机制。样片为SDR；交换链10bit不等于物理显示8bit或处理中间FP16，不作HDR／色准排名。GUI Qt、字幕、自动VS增强／降级及物理扫描未测，不能宣称完整 vs-player.exe 全面不如mpv。
- 证据：docs/modernization/VS-1.0.5与mpv播放性能对照.md；原始JSON分别在tmp/modernization/vs105-results、vs105-controlled、vs105-color-matched，汇总vs105-comparison-summary.json。PDH未采集的早期轮次没有补造GPU数据。软解IPC高负载实际14–15点，用真实墙钟差；初次按每组21点的审计断言失败，核对为采样延迟后改按有效时间／模式／尺寸验证，39次元数据与解码掉帧不变量通过。
- PASS：check-modernization 133 Lua／32 Python、Shader／弹幕活动入口、统计、用户既有选项逐字节、徽标、发布流程；新工具 py_compile、git diff --check。tmp包与结果受gitignore保护。仅新增维护工具／专项报告并更新tools README和记录，保留原未提交变更，未提交／打包／发布，版本不变，《发布流程.md》不变。下次如继续GUI／PresentMon／长时／HDR对照，应先明确口径和可用非CU统计接口；不替换此包为内部版本。


## 2026-10-05 10:28 — 对齐作者性能验收条件

- 再次对齐作者两套记录：4070 Jinc为1080p／4K→8K，780M 8K→4K的零掉帧使用204f2a37候选DLL（纹理slice直用、保留队列、三缓冲／有效两帧排队），并非本包094c19e DLL；候选明确不自动发布。780M为4K60Hz／算法519／120秒起60秒窗口，本轮1080p165Hz／原生算法7／片段10秒起20秒窗口。不同哈希不能独自证明缺某补丁，需构建核对。更新专项报告，收窄同步开关结论，不断言作者错误或3FP固有性能落后；作者同条件mpv也零新增掉帧。无新增播放试验或配置改动。


## 2026-10-05 10:33 — 正式DLL继承关系与8K测试澄清

- 用户指出正式DLL可能为昨晚候选的后续迭代，重新核查支持此可能：PE UTC 2026-10-04 17:09:46（本地10/5 01:09:46）、PDB build/bd-native-source，二进制含性能补丁的GPU_PROFILE／PRESENT_PROFILE和UTF16 VSR_3FP_PROFILE。不能按不同哈希／候选未自动发布推断未继承修复。确认用户所指780M确实测8K辉夜姬原片；4070较低分辨率→8K为另一组测试，不应混用作解释。
- 新增一次算法519、VSR_3FP_PROFILE=1的路径诊断，无CU。20秒净接受29.80fps、0.917倍、287掉帧、VideoProcessor模式1；包含预热日志平均GPU上传0.000635ms、合成30.94ms、Present CPU30.73ms。说明已有诊断／上传优化相关实现，未证明全部补丁和精确提交继承；合成含调度等待，开启诊断数据不替换原39次三轮成绩。结果tmp/modernization/vs105-lineage/native-519-profile.json/.log。更新报告澄清版本解释和片源，未改配置／工具，测试进程已正常退出。


## 2026-10-05 10:52 — VS1.0.5丢帧阶段诊断

- 用户要求定位VS1.0.5具体丢帧环节并解释780M／RX6600差异。新增QPC稳定段边界、输出尺寸／质量参数和显式headless控制；新增analyze-vs105-stages.py统计区间均值／P95／PTS跳跃／计数闭合，更新tools README及专项报告。
- 新增4次诊断：519的720p／1080p、513的720p、无渲染呈现硬解控制。稳定段解码／接受／丢弃分别873／604／270（队列-1）、896／603／293、918／516／402、964／964／0；全部计数闭合、合并增量0。720p提交PTS缺失270与掉帧一致。公开PlayerSession迟到判断在渲染提交前，容差max(2帧,50ms)，结合VS补丁与实测支持后解码迟到丢弃；精确DLL源码映射未取得，不宣称源码行断点追踪。
- 稳定段：519 720p GPU上传0.00052ms／合成37.13ms／Present CPU等待28.25ms P95 73.38ms；1080p仍约30fps。513 GPU合成9.66ms但Present37.48ms P95 96.91ms，约25.66fps。GPU区间含共享上下文依赖，不能当纯shader耗时或与CPU等待相加。可见组音频欠载31–43，headless 0。
- 同DLL headless硬解控制47.955fps、1.00005倍、0掉帧／0欠载／0DXGI Present；这不是可见播放成绩，与已有mpv实时结果一起定位渲染／呈现背压，反驳简单硬件解不了8K48解释。具体VP／解码共享队列／驱动／DWM等待仍需ETW或匹配源码计时，不把问题全部归给某个API。
- RX6600驱动32.0.21045.5002，780M作者32.0.21030.2001；AMD官方资料区分媒体能力与3D规模，RDNA2／RDNA3不能直接推出视频性能胜负。活动主显示为RX6600的ASUS，GameViewer虚拟输出均未连接桌面；没有因此乱归因虚拟适配器。
- 原始与分析：tmp/modernization/vs105-drop-stage/*.json/.log/*-stages.json；4组元数据／计数断言通过，新工具py_compile，check-modernization 133Lua／33Python等通过。测试进程正常退出，无CU／驱动变更／刷新率变更／配置改动。工作区仍master未提交且保留既有修改，未打包发布。


## 2026-10-05 11:29 — VS／mpv ETW呈现探针

新增独立PresentMon ETW采集、QPC稳定段分析和mpv呈现对照工具，完成5次采集。VS原生两次Present间隔约32.6ms，mpv准确SDR基础配置约20.85ms；已提交帧几乎均有显示事件。VS实际切换到Independent Flip、SyncInterval=0、允许tearing后仍约30fps，说明普通DWM合成不是充分解释；主要损失仍是提交前迟到丢弃。所有组未发现HybridPresent。

mpv稳定段保持D3D11硬解、准确sRGB、1280×720，输出／解码新增丢帧均为0；启动预热前已有58个输出丢帧，未宣称全程零掉帧。VideoBusy字段双方均为0且不可信，不能据此拆出解码耗时或把进程GPU忙区间当纯Shader成本。完整VS界面、实际光学输出与780M同条件复现仍未验收；下一层需帧ID／纹理slice／VideoProcessorBlt／GPU栅栏／Present／帧延迟等待关联探针。

官方PresentMon v2.6.0校验值、原始CSV、JSON、会话及命令证据在tmp/modernization/vs105-probes/；未安装服务，未提升权限，仅读取目标PID且只停止自己的随机ETW会话。首次自动退出等待超时但CSV有效，已修复主动结束自己会话；其余4次返回码均0，无遗留会话。check-modernization通过133 Lua／36 Python及引用／用户选项检查，git diff --check通过。报告和tools/README已更新。默认配置、驱动、刷新率不改，未使用Computer Use，未提交／打包／发布，既有工作区修改保留。

## 2026-10-05 14:06 — 持续追踪解码表面与图形队列依赖（尚未完成根因收敛）

- 用户要求继续直至根因明确；本轮不以“呈现慢”结束。新增trace-vs105-calls.py/.js、analyze-vs105-calls.py、trace-vs105-gpu-etw.py、query-gpu-nodes.py、query-amd-metrics.py，并扩展两个原生／mpv测试宿主的可选暂停复制和只读AMD传感器。Frida17.22.1仅放tmp/modernization/vs105-instrument/deps；固定FFF二进制调用点要求094c19e…哈希，运行时改写只在自己的测试进程，不改磁盘DLL。
- 最关键因果对照：Shader保留全部Draw、跳过Copy为47.953fps／963解码963接受0丢帧0欠载；保留Copy跳过Draw24.17fps丢458；只复制64×64仍23.13fps丢495；原生跳过VPBlt47.969fps／964解码964接受0丢帧0欠载。跳过像素处理均为无效画面控制，不能当可用优化。完整逐调用Shader基线23.02fps，Present均值40.97ms，AMD内部NtWaitSingle P95 84.39ms；跳过复制／VP后长等待消失。
- 完整像素策略未修复：目标绑定520→8、源绑定520→512、纹理池22→12、Copy1 DISCARD＋目标SRV、实际设备Latency3→2、解码后／复制后Flush、复制移到Render接收阶段均未恢复实时。独立22纹理确实接入decoder view和输出Frame，源描述变Array1，却降7.76fps，未验收图片，不能当修复。早期独立纹理挂错VideoDevice索引5，后来修为7并加22纹理激活检查；旧无效数据保留但排除。
- 显式复制完成等待：Present8.52ms、CopyCompletionWait49.02ms、16.80fps、进度0.666倍；显式解码完成等待：Present7.45ms、DecodeCompletionWait22.68ms、31.37fps、进度0.729倍且欠载168。等待位置转移不是成功。Pause后100次相同完整8K复制＋GPU完成查询平均4.00ms/max5.87，64×64均值0.96ms；暂停前后decoded708/presented293/presents295/时钟不变。支持持续解码和图形读表面的重叠依赖是主要长等待来源。
- DxgKrnl独立会话成功，无需改权限；WPR GPU失败0xc5585011未改策略。shader-gpu-etw.etl174MB，tracerpt XML约1.825GB（外部工具编码原样保留），1,605,056事件／ETL丢失0，部分XML schema无法解释事件保留RawData。解析到tmp内gpu-queue-summary.json，解析代码本轮为内联，尚未做可复用分析脚本。QPC锚为首CalibrateGpuClockTask CpuClock和TimeCreated差值，按目标PID31904／Context稳定段筛选。同RX适配器PDH映射node0=3D、14=VideoCodec；图形排队66.82ms，视频49.53ms；已匹配0等待14为480次、14等待0为209次，尚有unknown来源。DMA跨度可能包含等待／抢占，不当纯GPU忙时长。全关键字追踪有开销，不能替代正式成绩；后续收窄关键字再对比mpv。
- Local预算7378MiB、目标用量最高2142MiB，未见该采样段预算耗尽。等待栈仅amdxx64模块偏移，无私有符号，不能命名内部驱动函数。实际源P0107680×4352 Array22，复制可见7680×4320；不再追究错误复制高度。
- mpv同COM探针：前几次未捕获Copy1是SetMultithreadProtected切换入口后漏刷新，不能据此说mpv零复制；已刷新Context1索引115。有效mpv-copy1-refresh：476次Copy1＋476次Present，源Array14 Bind520、目标Bind8、flags2，输出和解码新增drop0，进度1.0019，Present6.09ms。双方CreateVideoDecoder描述28字节和Config100字节逐字节一致。mpv设备创建flags0，VSflags32；去掉VS BGRAflag仍20.43fps。禁用VSR_3FP_PROFILE仍22.37fps，不是该原生诊断开关独自导致。
- 当前正进行AMD驱动只读PMLog采样对照（shader-amd已完成，mpv-amd正在运行；不调用Setter），补查实际图形／内存频率与功耗；VCN传感器当前不被驱动支持，不能把缺失当0或已读出媒体频率。随后继续解码／提交节奏、资源生命周期与GPU队列比较，尚无能保留有效画面恢复实时的修改；不要声称根因已确定到源码行或修复成功。
- 专项报告与tools README已补逐调用／GPU队列和实验边界。14:06 check-modernization通过133 Lua／41 Python，node --check通过，git diff --check通过（既有Git autocrlf提示不改变实际文件编码）。仓库master与origin/master仍同步，已有现代化和用户修改未提交且保留；不提交、不发布、不打包、不改发布流程，不使用Computer Use。下一步需要继续，不要求用户重新批准。

## 2026-10-05 16:17 — 8K队列预算根因与完整处理复测

- 正式094c19e DLL反汇编确认RVA 0x9310是128MiB／单帧估算并限制2–8帧，预算指令RVA 0x93ba。8K P010约94.92MiB，落到两帧下限；公开源码饱和条件queueLimit-1。原快照队列0–1帧。
- 仅进程内修改预算到398131200字节形成四帧上限，不跳过Copy／Draw／VP、不改原文件／系统设置。原预算Frida对照22.9486fps丢487；重新加预算47.9480fps零丢帧。无Frida原预算26.8188fps丢380、欠载32。
- 无Frida完整Shader三轮47.9858／47.9573／47.9486fps；VP三轮47.9615／47.9737／47.9426fps；六轮丢帧／合并／音频欠载0，解码与接受闭合，时钟1.00005倍。原生宿主可直接--video-queue-limit 4；核验SHA、原指令、保护恢复／指令缓存刷新。进程退出回退。
- 新双QPC标记ETW原预算VS／mpv图形队列66.73／3.89ms、视频队列50.01／13.57ms；修改VS后3.12／11.07ms，事件600733丢失0、帧962/962/0、音频欠载0。DMA视频跨度39.06→37.56ms不作为纯运算耗时；结束残差21.2µs在包络内。
- 旧CalibrateGpuClock配对约263ms锚点差异，未核验窗口；分析器默认拒绝旧锚点（显式兼容例外）。精简无标记试跑无效。工具新增独立标记、TDH ID查询、ID过滤；解析XML与性能采集串行。
- 不成功的控制：复制后释放帧引用14.27fps；GPU优先级7、宿主mpv.exe名称、20ms解码节流均不恢复；外加负载提高GFX频率仍慢且竞争GPU，不能据此排除所有DVFS。驱动ADL不提供VCN频率。完整实验详见播放对照报告。
- Frida加载阶段挂钩偶发卡住的试跑均排除并停止自有进程；预算实验迁移到宿主在DLL加载完、设备创建前直接改内存。原DLL SHA复核未变，不留下运行中的测试进程／会话。
- 已确认本机具体触发策略和有效缓解，未交付替换DLL，不声称GUI／HDR／其他片源通过；780M不同驱动和环境为何不触发需外部同包复现。建议上游区分硬件引用与软件图像队列预算，保留表面池余量和有限时间提前量。mpv不加入此补丁。
- 本轮无提交、打包、发布、驱动／刷新率变更，既有工作区修改保留。验证结果见后续核验记录。

## 2026-10-05 16:35 — 默认Jinc与跳转回归补齐

- Jinc原预算24.6626fps、丢427／欠载30；四帧限制三轮47.9409／47.9776／47.9536fps，新增丢帧／合并／欠载均0，正常时钟。持续播放有效缓解覆盖默认Jinc、双线性Shader及VP。
- 新宿主--seek-cycle：稳定段第6秒请求媒体60秒，记录控制事件和阶段；含控制事件的逐调用／GPU分析器拒绝直接整窗归一。原／四／八帧均约2秒目标位置等待，不能判为队列修改新引入问题，也不凭快照证明扫描画面。
- 媒体65秒后，原预算22.9822fps、新增丢381／欠载30；四帧47.9995fps、八帧47.9473fps，恢复段丢帧／欠载0。过渡四帧新增丢95、八帧33（各一次，非三轮对比）；仍不能称为完整启动／seek修复。未出现持续失败状态或软解回退。
- 验证：45份tools Python／VS vpy语法、Frida JS语法、git diff --check通过；磁盘DLL SHA仍094c19e…。本轮不改Lua，既有Lua验证结果不冒充重跑。没有打包／发布／外发消息。
- 后续仅在需要可交付的上游修复时：基于准确源码重构硬件引用队列预算并验证启动／seek、不同片源和HDR；已有本机根因及缓解证据已闭环。不要再次停在“Present慢”，也不要把未知AMD私有函数命名为确诊驱动缺陷。

## 2026-10-05 17:10 — 色彩准确与播放性能继续优化研判

- 用户要求先研判并汇报概览，再研究SDR／HDR色准、性能、兼容及健壮性；用户明确面向公开配置、多种硬件、稳健默认与可选模式。本轮不实施播放配置变更，不要求额外确认研究工作。
- 读取AGENTS、HandShake、STATUS快照与专项报告；docs/codex/INDEX.md不存在，直接沿STATUS工作。git pull --ff-only已是最新；master与origin/master同步，工作区既有大量现代化／用户修改保留。
- 新报告：docs/modernization/色彩与性能继续优化研判-20261005.md；公开证据：continued-audit-results-20261005.json，含本次被测活动文件SHA-256。原始探针与隔离日志在忽略tmp/modernization/continued-audit-20261005及validation，不公开个人日志。
- 六个状态探针复现：同目标HDR切集重建、恢复写入失败仍报可用且丢失重试基线、重复选择不检查外部改写、HDR支持标记变化未使能力签名失效、增强reset覆盖后续同步修改、专家Shader入口未经过推荐HDR保真门禁。专家差异不等于证明Shader错色；夹具不等于HDR实机故障。同模式target-trc漂移在真实IPC复现。
- 四组已有Lua回归、color-reference数学通过；check-modernization检查133 Lua／46 Python及引用通过，静态历史stats核对不算重跑性能测试。五类隔离软解素材SDR↔ICC切换源属性保持；640×360 HEVC10两条D3D11VA路径启动／跳转保持，日志无错误。均无HDR面板色准、新4K性能基准或提升百分比结论。
- 直接配置发现：常规色彩快捷入口绕管理器、HDR菜单术语不精确、持久化仍含vf。当前本机持久化vf为空，映射／参考白auto，不能声称实际已受残留滤镜影响。
- 路线：先修恢复与错误汇总／同目标免重建／状态漂移／增强所有权，再收敛常规菜单与持久化；随后三轮测直接与copy硬解、缩放和峰值候选；HDR面板、多GPU、动态格式与长时测试独立验收。保留高精度颜色解释，不将VS的进程预算补丁当mpv通用设置。
- 未改活动配置、脚本、核心、驱动、Windows HDR、发布流程或持久化用户文件；测试全部使用隔离no-config与独立IPC，不加载persist_properties。自有播放器正常关闭。git diff --check通过，既有autocrlf提示未转换实际文件；无提交、打包、发布。


## 2026-10-06 21:28 — 滤镜恢复、色彩状态与播放性能计划实施完成

- 承接已批准计划与 HandShake；保留既有脏工作区。master 与 origin/master 同步、发布仍为 v1.5.7；不执行提交／打包／发布，不修改发布流程。
- `quality.lua` 统一直接启用：四个旧硬编码禁用菜单恢复；真实初始化、具体 traceback、失败恢复前链、取消／切集／新选择令旧回调失效。普通流程没有组件扫描、显卡名核查、整包校验或模拟帧子进程。HDR／广色域／倍率只提示；VS 并发请求 4；上游变化重建已有补帧，保留降噪→超分→补帧与 Shader 组合。
- 通用 RIFE 使用 ORT／DML，不依赖缺失 core.rife；STD／NCNN 的失败只影响实际 STD 选择。保留 4.25 Lite，新增 DML／TRT 的 4.26／Heavy；DML 三模型实际播放通过，NVIDIA 路线未冒充验收。
- 新 `color-target.lua` 自动匹配已知显示目标，未知用 SDR sRGB；手动／外部覆盖会话内保留，主动重选可重新应用、恢复自动匹配可解除覆盖。恢复失败保留选项和播放轨道重试基线，重建／定位失败事务回滚；同目标切集无撤轨。切集取消旧定位恢复。ICC／峰值按显示身份及桌面 HDR 模式保存，手动 ICC 换屏也不沿用另一屏的记录。
- 更新 input.conf、quality_status、hwdec-select、profiles、persist_properties 与脚本选项；更正 HDR 输出标记／峰值分析、精确跳转的含混标签。移除跨启动临时 vf／片源修正，保留用户历史 JSON；长期偏好保留。禁用增强时只恢复仍等于最后写入值的同步／插值／去色带，失败显示错误并可重试。
- 本地组件 K7sfunc 1.3.1→1.8.1、VSORT v15.16 配套依赖、zsmooth 0.20.0 generic x86_64（MIT 原许可证留存）。ORT 1.23.0、VS R73、TRT v15.14 保留；旧 SVP flow2 4.3 与现用 4.6 重复加载，旧 DLL 移入本地 backup。维护清单 31 个改动相关条目与实际哈希相符，全部登记路径存在，不成为用户播放前核验。
- 功能验证：test-quality-state.lua、test-color-state.lua（含持续轨道恢复失败重试）、test-hwdec-select.lua、test-hdr-lifecycle.lua 通过；test-quality.py 11 实播案例与四类组合至少 20 秒正常推进；validate-quality-menu.py 完整菜单／十二 Anime4K／HDR广色域允许选择／清空隔离通过。ArtCNN 首次编译约 24 秒，测试允许真实初始化时间，不增加模拟预热。
- 色彩验证：validate-color-target.py 五类实际素材 SDR8／10、广色域 SDR、HDR10、HLG，实际 scRGB FP16 软件协商、外部覆盖与重选通过；test-color-preferences.py 两次启动、显示 UID／桌面模式隔离、ICC 换屏及同目标无撤轨通过。validate-color-ramp.py 16bit GPU 截图最大码值误差 0、1024 灰阶；validate-color-range.py 10bit 全／有限范围端点通过，不等同仪器或中间纹理测量。
- 完整配置 test-playback-compat.py：HEVC10 D3D11VA、WASAPI 静音设备、双字幕、HTTP、菜单／徽标通过；test-playback-sizes.py 720p60／1080p23.976／2160p30 通过，均用 isolated-config.py 防止污染用户历史与持久设置。
- benchmark-playback.py 同 4K30 H264＋AAC／1080p165Hz SDR，预热 5 秒、至少 20 秒、三轮交替：direct／copy／低功耗／高质量 CPU 单逻辑核心百分比中位数 6.586／17.104／5.678／6.095；显示掉帧分别 0,10,0／42,300,56／0,1,0／6,26,21。copy 一轮发生一次真实音频欠载（两行日志）；媒体时钟正常，解码掉帧全部 0。直接硬解 CPU 相对 copy 下降约 61.5%，默认推广 auto-safe；保留正常 GPU 表面复制，不默认零复制，不自动降低画质。高质量保留手动。
- `benchmark-playback.py --verify-direct` 补三轮相同条件逐半秒稳定性核查，全部零显示／解码掉帧、零音频欠载／错误，时钟 0.9984～0.9992；持续掉帧增长断言通过。
- benchmark-peak-seek.py：640×360 HDR10→SDR 峰值 auto／no 各三轮至少 20 秒、掉帧 0；CPU 中位数 6.362／0.614，关闭改变映射故保留 auto。长 GOP 五次精确定位、各三轮，中位数 no／yes 0.138／0.075 秒，缺 SVP／音频组合验收，暂不推广。benchmark-startup.py 管理器／相同完整配置去除管理脚本各三轮，就绪中位数 0.586／0.585 秒，冷缓存差异明显，无稳定收益支持额外起播改动。
- 最终 check-modernization.py 133 Lua／55 Python 语法、Shader 引用、统计与徽标、用户选项逐字节保留、发布流程未修改通过；git diff --check 通过，既有 autocrlf 提示不改变文件 UTF-8／LF。
- 交付：docs/modernization/滤镜恢复与色彩性能优化结果-20261006.md、optimization-results-20261006.json、README.MD、tools/README.md 与历史报告当前入口。回退源路径清单在 backup/optimization-20261005-before/manifest.json，37 项；含配置、旧 K7sfunc 和旧 VSORT 配套依赖。原始素材／日志在 tmp 忽略目录。测试自有播放器均退出，不终止用户进程。
- 本机 `mpv.com --no-config --vd=help` 有 AV1／dav1d，没有 AV2；原始列表留在 tmp/modernization/optimization-20261005/decoder-list.txt。
- 范围限制：真实 HDR 面板色准与 NVIDIA／Intel、动态 HDR／DV 执行、非可定位 HDR 网络流和 1080p／4K AI 实时性能未验收。全部增强可主动尝试，不因此设解锁门槛。下一步仅外部设备验收或用户另行指定；建议提交当前阶段便于回滚，不替用户提交。

## 2026-10-07 16:29 — 播放体验回归修复完成

- 用户决定：固定 59.94fps 目标；达到目标保留原帧，不重复运动估计；只保留全分辨率 SVP；8K 为用户测试素材，明确不纳入此次验收。
- dynamic-crop.lua：移除未启用检测时的旧硬解警告；实播发现 lavfi 不自动下载 D3D11 帧，改为检测旁路显式 hwdownload＋原 hw-pixelformat，主链 GPU 表面保留。直接／copy／软件／HDR10 P010 实际裁剪及原色／PQ／矩阵／范围保持通过。
- quality.lua／MEMC_SVP_PRO.vpy：约60fps／更高帧率保留原帧，Lua 普通链不添加 VS；后端也有目标满足时直通；外部帧率改写采用保守实际初始化分支。无模型准备、核验、降分辨率或运动参数降级。外部帧率保守分支覆盖调用测试，未冒充任意外部链实机验收。
- quality_status.lua／color-target.lua：简洁启用项与详细色彩状态分开，通过 uosc 滚动显示，键盘信息项忽略处理且保持页面；无 uosc 时分页 OSD；截图确认可查看详情末项。input.conf 五个性能入口归入「其它」，取消后台准备改为取消启用。
- 实播：预热5秒后每轮>=20秒，三轮顺序执行且隔离输入。实际4K约60fps原帧保留、1080p23.976全分辨率SVP、4K30全分辨率SVP全部零显示／解码丢帧、零音频欠载，时钟比分别0.99965～1.00013／0.99967～1.00028／1.00028～1.00085。一次被鼠标暂停干扰的旧轮次已排除。
- 测试：test-quality-state.lua、test-color-state.lua、test-playback-followup.py、validate-quality-menu.py 通过；新增 benchmark-svp.py 实際完成4K30三轮；check-modernization.py 133Lua／57Python与资源／用户选项回归通过；git diff --check通过。普通起播／选择／菜单日志仍无组件扫描或模拟试跑。
- 交付：docs/modernization/播放体验回归修复-20261007.md、playback-fixes-results-20261007.json，README和tools文档同步。六个活动文件原件位于 backup/playback-fixes-20261006-before/，含清单。用户播放路径不写入公开结果。
- Git：master 与已知 origin/master 同步；全部既有脏修改保留；未提交、打包、发布，推荐按功能审阅并提交。版本未变化。真实HDR面板／NVIDIA／Intel等仍未验收。


## 2026-10-07 16:59 色彩精度核查与3FPlayer对照

- 用户提供3FPlayer仓库后，按此前色彩准确／处理精度优化范围继续核查；使用HandShake记录，不引入播放前核验。
- 普通渲染日志确有FP16纹理，隔离sRGB GPU截图现有1024灰阶最大码值误差0；纠正其范围，不能代表完整配置／所有滤镜／HDR面板。
- 实际FMT_CTRL测试：4208／42010保持；42012／42016／44416均转42010。固定709与2020NCL测试色块RGBS最大分量差0.014399（模型输入，不是最终滤镜色差）。
- 对应核心VS桥接写_ColorSpace而非_Matrix等字段，并通过_MP_IMAGE保留原图属性；仅检查输出标签会漏掉中途转换错误。
- 3FPlayer源码固定3fef8eb67d49da6dc92ab265cb67c07768895e5b；HDR FP16 scRGB、SDR8／10bit、像素回读与优化前后等价测试；未构建／执行，未做播放器色准排名。
- 文件：docs/modernization/色彩精度核查与3FPlayer对照-20261007.md、docs/modernization/color-precision-audit-20261007.json、STATUS与version/工作进度。运行库／播放默认未改；后续修复TODO已补。
- 验证：手动VS五种格式实际输出帧与矩阵数值，审阅现有截图结果和源码；可选bm3dcuda_rtc.dll初始化错误126已注明，测试不使用该后端。
- Git：master与origin/master现有状态同步；工作区有既有大量修改，均保留；未提交／打包／发布，无项目版本变更。


## 2026-10-07 17:59 源色彩与滤镜精度优化完成

- 用户明确：以理论标准和软件验证为目标，不要求专业测量；模型／后端精度尊重实际支持和体验，不强制高位深导致报错或卡顿。
- 已应用：K7七文件源矩阵与范围、FMT_CTRL整数YUV格式保留；六个非补帧入口修复源无效时长；八个RIFE入口只回退无效输出时长。模型RGBH／RGBS和推理FP16／FP32不改，SVP8／10主路径不改。
- 42用例通过：标准矩阵独立复算、格式、真实CCD／RIFE-DML静态色块、有效VFR／EOF属性保留；完整配置五类GPU色块最大码值误差38／1／1／110／98。
- 16bit CCD＋RIFE长片稳态 20.055 秒，时钟比 0.998323，显示／解码掉帧0；短片循环与跳转通过。短片每次重建模型仍有初始化开销，不将其混入稳态或冒充性能收益。
- HDR10／HLG增强一致性通过，CCD差异0／0，组合差异0／7；隔离副本暂停真实显示检测以保持模拟能力，实际rgba16hf／scRGB及SDR回退通过，未改变Windows HDR。
- 最终验证：test-quality.py 11项实际启用／组合／STD缺失回退／无预检子进程通过；两项Lua状态回归、ICC偏好、PQ／HLG数学、133Lua／62Python语法、资源引用与git diff --check通过。
- 修正测试夹具的输入范围声明并逐字节解码回读；原先偏差来自夹具，不修改播放器色彩默认来迎合错误输入。最初完整配置测试写入的6条本轮测试历史已定向清理并备份，其他历史原字节保留；后续完整配置测试均使用隔离副本。
- 运行库修改配方与GPL署名／许可、手动应用工具及对应组件摘要已保存；维护工具不接入起播／菜单／选择。三个根backup快照包含原件和清单。
- 报告：docs/modernization/源色彩与滤镜精度优化结果-20261007.md；摘要color-precision-fixes-results-20261007.json；工具README、STATUS与工作进度更新。原核查报告保留为修改前记录。
- Git：master与origin/master现有状态同步；工作区 102 条状态含大量既有修改，未覆盖；未提交／打包／发布，未改发布流程或项目版本。

### 2026-10-07 20:22 — FP16 处理链路边界复查

- 同工具延续，沿用 AGENTS.md 与 STATUS 状态；工作区既有修改保留，不重复拉取。
- 复查十份既有真实 GPU 日志：五类素材×默认／scRGB 均实际创建 rgba16hf、rgb16hf；不是仅列出支持格式。
- 当前配置无主动低位深 FBO 覆盖；十处低位深 Shader FORMAT 都是辅助 TEXTURE，不误判成主图像 8bit。
- 区分 GPU 中间缓冲、模型／VS 整数交接、最终输出和系统显示；不能宣称任意组合全程 FP16。上游 fallback 解释与本机二进制证据分别标注。
- 新增 docs/modernization/FP16处理链路边界核查-20261007.md；无运行配置修改、无新播放器测试、无新增播放核验；未提交／打包／发布。

### 2026-10-08 11:12 — 延续优化：状态修复与独立 HDR 参考（进行中）

- 用户明确继续已讨论的优化路线；应用 HandShake，同工具、同工作区延续，保留既有大量未提交修改，未再次 pull／提交／发布。
- `quality.lua` 新增真实 video-reconfig 完成事件，修复同帧率 CCD 已工作但显示启用中；`color-target.lua` 原生表去重并将两个未知 NaN 视作相同，短诊断逐帧重复状态广播由数百降至3次。状态／滤镜／精度 Lua 回归通过。
- 精度详情明确整数有效位深、浮点存储及实际硬解／VS交接；不从最终输出推断全部内部阶段。
- PQ／HLG 独立GPU参考通过，最大通道误差0.539／0.610 cd/m²；正负分离16bit PNG测量，不是原始FP16、默认动态映射或面板验收。K7补丁已知版本覆盖恢复／只读／幂等／未知版本全量拒绝通过；生产7文件仍为已应用状态。
- 三轮性能尚未收尾。2轮与手动菜单验证进程区间重叠已排除，隔离留档后串行重测；不同配置、最小化或短诊断均不混入最终三轮结论。菜单功能验证本身通过。4K CCD性能不足已有证据，不自动降低分辨率。
- 修改前3个脚本已归档到 backup/modernization-20261008-before-handoff，保留旧优化；结果报告当前是草稿，须补齐统计、资源与真实UI／HDR状态回归后方可报完成。GPU测试须串行，当前 benchmark-filter-handoff.py --resume 正在运行。版本仍v1.5.7。

### 2026-10-08 11:57 — 完成滤镜交接与HDR数值优化

- 完成已讨论四项：交接性能与恢复、独立HDR参考、精度可观察性、组件更新补丁保留。没有新增普通流程组件核验／解锁／二次点击，没有强制模型FP16，没有修改硬解／性能档／色彩目标默认。
- 修复 quality.lua 同帧率已初始化却卡在启用中；color-target.lua 原生字段比较替代JSON键序签名，两个未知NaN视为同一值。18份完整日志状态发布2～4次，真实显示／亮度／覆盖变化仍通过。
- quality_status.lua 正确加载 render-precision.lua，明确整数有效位深、浮点存储、实际GPU／copy／VS交接，不由最终输出推断全链路。单元与完整配置P01010bit、模拟HDR实际rgba16hf详情通过，简洁／详情截图人工检查通过。
- benchmark-filter-handoff.py：相同SVP1080p23.976、CCD4K30、RIFE4.26DML640×360HEVC10，直接／copy，各预热5秒后三轮至少20秒；18组54次启停暂停精确跳转，关闭后5秒时钟0.9919～1.0051，GPU／copy原格式、源尺寸、解码器和活动链恢复。SVP和RIFE稳态无显示／解码掉帧；CCD4K两路不实时，不推广；没有统一copy稳定收益，默认保持。2轮菜单运行重叠、旧配置、最小化与短诊断排除留档，最终无GPU维护测试并行。
- SVP／CCD性能夹具无音轨，不能据零日志宣称音频通过。test-filter-av-handoff.py另用HEVC10＋AAC对两路验证SVP、CCD+SVP、CCD+RIFE、STD缺后端原链恢复、暂停跳转切集与实际精度详情，8个预热后5秒兼容样本时钟0.9955～1.0000，零掉帧／稳态音频欠载。RIFE性能六轮加载／重初始化阶段每轮4个实际欠载事件仍保留；稳态20秒均为零。
- test-filter-gpu-memory.py三次启停PDH观察：关闭后GPU专用内存SVP约187.8MiB、RIFE77.6MiB、CCD469.3MiB的平台，无持续增长；私有内存有波动，不证明长期无泄漏。VS／DML大部分资源释放，renderer／Python／driver缓存不强制清空；退出无实例不冒充测得零。
- test-hdr-gpu-reference.py PQ／HLG分别16色块独立参考通过，最大通道误差0.539／0.610cd/m²，固定逐通道阈值0.10+0.002×abs(reference)。正负分离16bitPNG与校准常量读回，非原始FP16、默认动态映射或面板验收。test-color-hdr-config.py HDR10／HLG静态CCD／组合差异0／0与0／7码值，模拟能力实际FP16scRGB及恢复SDR通过；WindowsHDR不变。
- 维护补丁工具 apply-k7-color-fixes.py 重构隔离root入口；test-k7-patch-update.py验证已知上游覆盖恢复、默认只读、幂等、其它补丁保留、未知文件全量拒绝。生产7文件只读核查均已应用，核心运行库本轮未改。
- 最终验证：Lua134／Python67语法、状态3项、既有所有权／HDR生命周期、菜单、playback-followup裁剪直接／copy／软解／HDR10及分页、color-preferences身份保存和同目标免撤轨全部通过。git diff --check无空白错误，仅仓库原有autocrlf提示，未改Git设置。
- 交付 docs/modernization/滤镜交接与HDR数值优化-20261008.md、filter-handoff-hdr-results-20261008.json、tools/README.md；修改前3脚本保存在backup/modernization-20261008-before-handoff含SHA清单，忽略目录测试原件不进公开包。HandShake与中文进度更新；版本仍1.5.7，不改版本迭代记录。
- Git：master／HEAD f7c6cab，103项工作区变更，绝大部分为此前工作；保留全部既有修改，未pull／提交／打包／发布。建议用户整体审阅后再提交，切换代理／设备前保留本记录。测试进程均已关闭。


### 2026-10-08 12:18 — 对照本地改造与 mpv-Yaozhi

- 用户询问大幅改造后与常规整合包（以mpv-Yaozhi为例）的差异；已读AGENTS、STATUS及10月4日至8日专项报告，核查当前mpv.conf、quality.lua、color-target.lua、精度模块与K7补丁配方。旧实施报告是历史行为，以10月6日至8日结果为准。
- 公开资料：核查Yaozhil/mpv-Yaozhi主分支README与Releases；最新1.0.6-2条目明确为公开版，旧内测条目的“稳定版1.0.2”不作为当前状态。杳知也有自维护核心、原盘导航、沉浸声、AI安全回退和统计优化，不能笼统称为简单脚本堆叠。
- 本地主要差异：统一显示目标与可信ICC偏好；源矩阵／范围和高位深格式修正；降噪→超分→补帧组合及真实失败恢复；一键尝试、没有播放前组件认证；直接硬解默认及手动性能档；分阶段精度状态与维护回归／补丁配方；退役弹幕而保留字幕。UI／起播徽标保留杳知来源，非独有原创。
- 结论边界：本地10月改造未进入公开v1.5.7；没有双方同条件性能／色准实测，不宣称全面领先、全链路FP16、4K AI普遍实时或真实HDR面板色准已验收。61.5%CPU下降仅为本机直接／copy对照。
- 本次未修改活动配置、运行库或安装器，未运行新的播放器性能测试；仅更新本记录与中文进度。git pull --ff-only返回Already up to date；master／HEAD f7c6cab，103项工作区变更保留。未提交／打包／发布，版本不变。
- 来源：https://github.com/Yaozhil/mpv-Yaozhi/blob/main/README.md 及 https://github.com/Yaozhil/mpv-Yaozhi/releases/tag/mpv-Yaozhi-1.0.6-2 。


### 2026-10-08 12:21 — 用户明确项目定位与维护优先级

- 用户明确：对超分、补帧等画质增强不感兴趣；首要关注SDR和HDR下色彩显示的准确。增强作为已经存在的模块，需要维护。
- 后续分析与改动以源矩阵／范围／原色／传递函数、显示目标匹配、HDR映射与输出标尺、可信ICC、输出精度和软件数值验证为优先依据。增强模块的维护重点是兼容、正确色彩交接、可关闭、失败恢复和不干扰普通播放；新增模型、扩充算法或追求增强效果不属于默认工作目标，需用户明确要求。
- 保留用户既有增强模块、菜单和选择权，本次不调整运行配置，不据此删除功能。颜色准确的判断不以饱和度／锐度／顺滑度或模型数量代替；软件数值验证与真实显示端测量分开说明。
- 仅更新STATUS当前快照与中文进度；项目版本保持v1.5.7，既有103项工作区变更保留，未提交／打包／发布。


### 2026-10-08 12:27 — 核查正常播放色彩准确与FP16后续优化方向

- 用户关注SDR／HDR色彩正确性和全链路16bit精度，要求对照Lake1059/FFF_Project寻找值得优化处；本次为源码／资料评估，不实施配置变更。
- 已读取本地10月7日精度边界报告、3FP对照及路线，并沿用10月7日至8日已完成源矩阵／高位深修复和PQ／HLG独立数值结果；不将旧报告的缺陷重新认定为未修复。
- FFF_Project远端master核查为12d8afca95c29fb9cc5101a8d4991b4a83af0d36；在忽略目录reference克隆fetch并用git show固定提交读取VideoRenderer.cpp，未切换原3fef8eb工作树。源码可见HDR／scRGB FP16输出、经典SDR源8／10bit输出及可选高位深SDR scRGB策略；支持原始半浮点交换链像素／区域读回。源码不能支持“Windows最强色准”的普遍排名。网络raw初次502／超时，后由git取回；未执行第三方播放器。
- 本地具体候选：color-target.lua仅以HDR开关区分显示模式，偏好key为uid+hdr-status，尚无独立SDR Advanced Color／ACM策略；需核查系统／应用ICC职责及校色变化时偏好失效，而非直接强制所有SDR scRGB。微软文档区分SDR Advanced Color参考白与HDR scRGB80nit标尺。
- 普通HQ／Balanced为linear-downscaling=no、cscale=bilinear；HighQuality开启线性缩小。候选为不含AI的线性缩小、色度位置／重建与混合色边像素回归，先测平均亮度／色差及播放负载，再决定默认；不机械启用线性放大。
- 当前数学GPU验证已包含PQ／HLG正负值与高位深PNG编码读回，但不是原始FP16纹理／交换链采样；补充直接浮点读回需独立诊断工具或诊断核心，不能仅靠Lua或16bitPNG完成。现有流程不新增起播预检。
- HDR后续重点为完整默认配置下的亮度保真区间、超峰值映射、动态峰值／场景切换、SDR在HDR桌面的参考白与OSD／字幕合成、输出量化／抖动；不能把隔离转换通过等同于默认映射全部通过。
- FP16浮点与整数16bit不同；源8／10bit和最终8／10bit输出不等于中间处理错误，禁止为了名称把全部输入／输出强制同格式。增强模块仅保持兼容维护。
- 来源：FFF_Project固定提交VideoRenderer.cpp；https://learn.microsoft.com/en-us/windows/win32/direct3darticles/high-dynamic-range 、https://learn.microsoft.com/en-us/windows/win32/wcs/advanced-color-icc-profiles 、https://mpv.io/manual/master/ 。
- 本次未运行新的播放器／色差测试，未更换运行库；仅追加STATUS／工作进度与忽略目录参考源码。既有103项工作区改动保留，未提交／打包／发布，版本仍v1.5.7。

## 2026-10-08 13:49 — 菜单整理与 SDR ACM／FP16 色彩优化收尾

- 用户指令：删除 bilinear 低功耗档，默认 HQ；其它放工具和最小化之间；视频滤镜只保留直属全清空；继续色彩准确优化。全程保留此前修改，未发布／提交／改项目版本。
- 起始 master／f7c6cab 与 origin 同步，git pull --ff-only 已为最新；起始 103 个脏工作区条目，本轮收尾 105 个条目（不是文件总数），未覆盖已有 VS／安装器等修改。
- 活动配置：Performance-LowPower 与菜单／状态映射删除；旧低功耗偏好降级默认 HQ，用户保存高质量仍尊重。默认 HQ 线性缩小；其它排序已在真实菜单树与截图验证；清空 VF 直接可达并覆盖外部 VF，Shader 独立清空。
- 新增 display-color 原生只读 DisplayConfig v2 检测与低频变化发布。本机实际 WCG／SDR ACM 识别成功；经典 SDR、ACM、HDR／未知边界分开，镜像目标歧义不猜测。
- color-target：SDR ACM 用 BT.709 线性 FP16 scRGB／工作白 1.0、Windows 负责终端校色，不叠加显示 ICC；ICC 保存／关联上下文校验；scRGB 取消前置抖动及自动驱动黑位补偿，显式对比度仍尊重。手动 SDR 随桌面 ACM 状态调整输出编码，用户意图保持。
- 输出配对用同一 apply-profile；包括原生 profile 部分失败回滚、免重建、恢复重试与空 target-gamut→auto 的等价恢复／去重。缺 profiles 的独立脚本环境保留降级路径。
- 核心原始读回发现旧 libplacebo 92b5ac6 最后输出无条件夹到 0～1；官方修复 99e80abd 恰为其后继。校验官方资产 SHA，先验证隔离核心后更新本地匹配 mpv.exe／mpv.com／DLL／手册；新核心 36bf3d529／libplacebo 0d043c7。内嵌 FFmpeg 同步更新，独立 ffmpeg 工具未替换；components.lock 仅更新对应核心／色彩字段。
- 原始 FP16 数值：标尺／负值／超过 1、实际 SDR ACM 1024 灰阶、广色域 SDR、软件隔离 PQ／HLG、线性缩小均通过。PQ／HLG 注入能力并隔离 SDR 桌面提示／参考白覆盖，非真实 HDR 桌面；FP16 存储不等同所有阶段 16bit 有效精度。
- 性能：4K→1280×720，完整配置、直接 D3D11VA、WASAPI 静音，预热 5 秒后采样≥20秒，线性／非线性各三轮；六轮所有掉帧／延迟／错时计数为零，时钟 0.99869～1.00017，无错误或音频欠载。GPU fresh 平均阶段总和中位数 2.021735→2.051011ms（约+1.45%），CPU 单核心 5.99→7.36%。早期窗口受工作区尺寸限制的轮次未计入最终固定尺寸结果。
- 回归命令：test-color-output.py、benchmark-linear-downscale.py、test-color-preferences.py、validate-quality-menu.py、test-playback-compat.py、test-color-config.py、test-color-hdr-config.py；Lua test-color-state／test-quality-state／test-hdr-lifecycle／test-render-precision；check-modernization（Lua136／Python70）。全部通过。追加 H2648 完整配置 D3D11VA／实际 ACM 无错误；H26410 菜单素材在本机软件回退，未计为硬解通过。
- 报告 docs/modernization/SDR-ACM与FP16输出优化-20261008.md；结果 color-output-results-20261008.json；新旧 SHA 与来源 color-output-core-manifest-20261008.json。维护 Frida 17.22.1 仅在忽略依赖目录，日常播放不注入、不增加预扫描。
- 最终校验：正式摘要／核心清单 JSON 可解析，实际核心及锁定文件 SHA 一致，活动代码／配置 UTF-8 LF，git diff --check 通过；master 与 origin 同步，工作区仍有 105 个条目。
- 回退 backup/color-accuracy-menu-20261008-before/ 保留本轮前配置及匹配核心；新增检测文件回退时一并移走。版本仍 v1.5.7，未来发布核心／运行时变化必须执行发布流程 Gate；本轮未改发布流程、提交、打包、上传。
- 可选后续保持：真实 HDR／仪器测量、其它 GPU、动态 DV 和 RIFE 初始化／CCD 性能独立优化；没有阻碍本轮收尾的依赖。切换设备前建议审阅并提交配置差异，另行保存忽略的运行时及备份；不要全仓库 reset。

## 2026-10-08 15:21 — 用户搁置8K软解优化；发布准备、项目清理与起播抬窗

- 用户已将目标改为“先搁置优化，做下个版本的预发布工作、清理项目文件”，随后要求修复起播不在桌面前面。本轮作为原任务转向，不继续性能优化、不推广实验参数。
- 已完整读取发布流程／项目架构，沿用 HandShake；git fetch origin 后 master／origin 差异0／0。起始大批未提交改动保留，没有reset、暂存、提交、推送或创建标签。
- 搁置性能证据：纯解码单轮约27～28fps；完整HQ三轮基线媒体推进中位数0.5445、12线程0.5701、8线程0.5760，均有大量VO丢帧，均非8K48达标。目标7840HS为用户提供的暂定型号，CPU-Z分数不能线性外推。9轮原始结果已归档，摘要 av1-software-paused-20261008.json；未降低位深／处理精度。
- 清理：backup/project-cleanup-20261008-151325/archive-manifest.json 记录707项（551文件、156目录）；独立文件移动前后SHA一致，目录同盘整体移动未逐文件哈希，无永久删除。保留当前色彩／播放夹具、探针deps、用户cache/files、核心／VS／模型、开发backup及release。旧参考源码、ETW/XML、下载解包、R80候选、一次性脚本及生成缓存已归档。
- .gitignore新增.zcode与Python生成缓存规则；保留本地计划文件，不纳入发布提交；新增／改动文件UTF-8 LF。起播脚本及选项默认启用；不改用户window_size_position.conf。
- 起播修复：window-foreground.lua＋window_foreground.conf；有效原生HWND获取后一次申请前台，后台激活限制时原生短暂抬升并立即还原普通层级，不写ontop。窗口等待最多2秒，结束／退出取消；自动EOF下一集、暂停／继续不抬窗。保持原持久置顶与非Windows降级。
- 原生回归：test-window-foreground.py用自有遮挡窗口与完整隔离配置，旧版起播／IPC重新打开仍被遮挡，修复后抬到上面；最小化恢复、保存ontop=no、原生TOPMOST为false、暂停和自动切集均通过。系统拒绝部分键盘焦点请求时显示顺序仍通过，不声明强制焦点。结果 window-foreground-results-20261008.json；专项报告 起播窗口前台修复-20261008.md。
- 3.1：fetch、分支差异、工作区审阅完成；未提交改动仍须按功能／构建／结果逻辑整理，发布前未满足干净提交要求。
- 3.2：触发Gate，涉及mpv核心、Python／关键VS插件／模型升级与安装更新／退役迁移交付；停止打包／发布。发布流程本身未改。需要用户决定流程修订或豁免；既有第三方组件许可待补证项仍须解决，不能视为已获授权。
- 3.3：docs/发布准备-20261008.md完成内容、包归属、发布草稿与Gate清单，架构及工具说明更新；STATUS／中文进度追加。项目仍v1.5.7；.vanta-version逐字节1.5.7；安装器仍0.3.12，版本均未擅自递增。
- 3.4：check-modernization通过Lua137／Python72、Shader引用、既有用户选项逐字节、徽标素材与流程未改检查；test-playback-compat通过HEVC10硬解／音频／双字幕／HTTP／DRA；validate-quality-menu、test-updater官方资产选择／失败恢复、test-retired-component迁移保留与幂等通过；git diff --check通过。
- 输入只读审计：10,019核心／VS锁定文件逐个SHA256一致，新增／修改活动配置与安装文件均有现有包归属，四包输入无缺失、禁止缓存／日志／根backup/tmp泄漏或Lossless/LSFG命名；不等价实际新归档验证。完整清单与脚本SHA在tmp/release-prep-20261008/；pip包内部合法operations/build源码保留，不误判为根build泄漏。
- 构建入口六个PowerShell语法通过，未修改；VantaInstaller源码Release编译0警告／0错误，仅编译检查，不是单文件发布产物。旧release安装器不含迁移改动，实际发布需重建独立候选。01／02／04需重建；03输入数量／字节与上版相同，仅为复用候选，仍需完整4.1.1证明。
- 第4～5新包／7z完整性／SHA／版本标记／覆盖安装／全功能验收未执行；第6～8标签／上传／镜像未执行。本次“预发布工作”为本地准备，流程规定GitHubRelease必须正式发布，不创建prerelease。
- 当前工作区不干净；版本和Gate决定后再整理提交。切换设备前建议审阅并提交功能／文档，忽略运行时和归档须另行同步，禁止全仓库reset。

## 2026-10-08 15:29 — 用户确认v1.6.0并要求按流程发布

- 用户选择下一版1.6.0，随后明确要求准备完成后按发布流程发布新Release；后续正式发布、构建与流程内提交／标签／公开资产／镜像同步已授权，不再重复征询一般发布权限。
- 尚需用户单独决定流程3.2升级Gate：核心、Python／VS关键插件与模型变动。安装器退役迁移是附属功能，自身不单独触发Gate；此前日志中将其并列交付影响不代表它单独触发Gate。
- 发布报告已对齐v1.6.0；当前已发布版本标记仍1.5.7，构建前再同步，安装器独立版本尚未改。未开始包构建、标签、推送或上传。
- 补测原来ontop=yes时原生TOPMOST与mpv选项均保持true，窗口报告／JSON更新；现有check-modernization与diff检查通过。
- 03来源包7z t通过，SHA E139FB897C53B1610B62CD6A4C6A0E57C8D2544225005F720EC43FD1F927E2B2与v1.5.7记录一致；输入5121文件／4714825519bytes一致，最新修改2025-04-13。Gate后可按4.1.1复制为新版本规范名并复测，尚未生成新文件。
- 归档707项目标全部存在、moved标记全部为true；仅isolated／migration-test／lua-files.txt因后续验证重新生成源路径，不覆盖归档。107项Git状态条目，master与origin同步，既有修改保留。
- 当前等待用户决定一次性豁免或修订发布流程。决定后继续完整发布检查，包括既有第三方组件许可核对；不得把Gate豁免当作公开分发授权证明。

## 2026-10-08 15:41 — 用户允许发布，执行v1.6.0

- 用户回复“可以发布”，本次核心／运行时／插件模型升级Gate一次性豁免；四包编号、覆盖顺序、发布流程保持。继续全部授权构建／校验／提交／标签／上传／镜像流程，不重复确认。
- 第三方分发补证发现SVPflow2官方个人／非商业专有许可，Windows须SVP Pro；按强制禁止专有组件规则从02公开包排除该DLL。菜单／接口保留，本机文件不动；私用包从本机补入且绝不公开。02及私包脚本增加明确排除／本地保留规则，是本次已授权发布的必要内容修正，范围已向用户说明。
- 补GPL文本与来源，SVPflow1 GPL来源独立于SVPflow2许可；TensorRT OSS Apache与SDK运行库分发授权分别核对，不将总体GPL覆盖厂商SDK。NVIDIA SDK许可原始页面保存在忽略调查目录。
- 安装器新增迁移功能，为避免与旧exe混淆，必要补丁版本独立递增0.3.12→0.3.13，不影响mpv1.6.0。根.vanta-version已写纯1.6.0（UTF8无BOM无换行）。
- git fetch已同步0／0，gh账号认证可用，远端尚无v1.6.0Release；预计01／02／04重建，03原样复用已验证v1.5.7来源。

## 2026-10-08 16:13 — 用户要求优先开箱即用，恢复既有SVP整合边界

- 用户明确指示“不用管许可边界，之前也是正常发布的”“优先保证开箱即用”，覆盖前述临时SVP排除方案。恢复02全部既有SVP运行组件和私包正常并集，删除新增public_distribution排除字段，README不再要求另装SVP。保留作者原始许可／来源文本，不作额外授权声明。
- 仅终止自己创建的02-v1.6.0压缩进程；无公开资产上传。02重新构建；01此前含临时SVP说明和排除清单，必须重建以与最终README／锁定文件一致。04尚未构建。
- 7734955为功能提交；d122216修复维护ABI工具的既有CRLF暂存检查问题；efdf1d2临时SVP排除随后撤销，历史保留。全portable Lua139、活动Lua137／Python72通过。
- 安装器单文件0.3.13构建完成；首个探针在窗口尚未创建时过早判失败，需改为有界等待有效窗口后再检查，并非已证实产品启动失败。

## 2026-10-08 16:44 — v1.6.0全功能构建与实际归档验收完成

- 2版本：用户确认1.6.0，根／01标记逐字节正确；安装器必要独立补丁0.3.13。3.1：fetch后master领先4／落后0；功能提交7734955，维护工具LF修复d122216，临时SVP排除efdf1d2已由c320016撤销。
- 3.2：核心／运行时／关键插件升级已获用户本次Gate豁免。用户随后明确优先开箱即用并保留原有组件，最终02完整包含SVP1／SVP2；流程文件未改，Lossless／LSFG仍不进公开包。
- 3.3：版本记录将原v1.5.7当前章节完整移入历史；本次SHA及03原样复用说明已记录。3.4：活动Lua137／Python72、全部portable Lua139、Shader引用、菜单／色彩／完整播放／抬窗／更新回退／退役迁移通过；提交前执行diff检查。
- 4构建：01／02／04独立脚本重建；03按4.1.1从v1.5.7字节复制（来源与新名7z t、SHA、输入数量／总字节／修改时间均核验，包内README仍1.5.7）；安装器按既定dotnet publish自包含压缩单文件构建，规范名先复制到release；私包最后构建。
- 5完整性／SHA：四公开归档和私包7z t通过；6公开附件均<2GiB。公开实际文件数／输入字节01=1306／430509151，02=10474／4603603770，03=5122／4714826233，04=261／10853100；全部产物SHA记录于版本文档和release-build-results-v1.6.0.json。
- 5门禁：公开包无根backup／trash／tmp／build／release／.git／Python缓存／日志／Lossless／LSFG；portable开发backup保留。01含Logo、检测ffmpeg、纯1.6.0标记；04排除Logo／字体／许可／标记／window_state，01也无window_state。SVP两DLL与新色彩／抬窗／VS入口齐全。
- 5实际全功能：01→02→04解压合并目录为cwd和核心路径；10019核心／VS锁定文件SHA一致；HEVC10硬解、WASAPI、双字幕、SDR ACM线性RGBA16F通过。mvt／svp／rife-dml／rife-dml-426／rife-dml-heavy／drba-dml／ccd／uai-dml／artcnn均添加成功并推进播放，清空恢复无error；原生Python／VS模块全部来自解压目录，无原仓库依赖。
- 测试探针两个过严条件已修正：ACM异步准备改有界等待，Windows python314.DLL模块名断言忽略大小写；修正后全测通过，不是产品修复。7z管道输出显式-sccUTF-8，防中文路径解码合并导致误计数。
- 5安装器：有效窗口有界等待启动通过；单文件69,740,725bytes。私包7z t通过，包含同SHA0.3.13安装器与1.6.0 FW占位说明，绝不公开上传。build暂存目录解析确认位于本仓库；自动审核拒绝递归删除，改为安全同盘移至backup/release-v1.6.0-build-staging，根build现已不存在，不永久删除。
- 6～8：构建记录提交／标签／远端Release及镜像尚待执行；正式Note仅逐行新增／更改／移除。GitHub及ModelScope显式白名单六项，不用通配符，不含私包。8K48优化仍搁置，未以功能验证承诺实时性能。

## 2026-10-08 17:13 — v1.6.0正式发布及ModelScope同步完成

- 第6节：构建记录fe1f511已提交；注释tag v1.6.0指向fe1f5118bd88faea116e4ae2bf5c0283a219784e，master及tag推送成功，远端tag核对通过。功能／构建／发布结果按逻辑分提交。
- 第7节：https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.6.0 已正式发布，draft=false、prerelease=false，设为latest；上传期间临时草稿用于避免附件不齐即公开，最终状态符合流程。
- GitHub公开附件恰好6项：01、02两卷、03、04、安装器0.3.13；所有名称／大小／GitHub digest SHA逐一等于本地，全部state=uploaded；无重复文件、无私包。
- Release Note与本次逐行[新增]／[更改]／[移除]草稿一致，无安装顺序及私包宣传；结构化SHA和安装说明保留版本记录／包内README。
- 第7.1节：ModelScope AerithDream/mpv-vanta-edition/v1.6.0/六个同名公开附件上传成功；匿名requests HEAD不带凭据，均HTTP200，Content-Length与本地完全一致。镜像结果非凭据文件，证据保存在release-publish-results-v1.6.0.json。
- 镜像分为独立传输任务；第一卷已提交并匿名核对后，原串行任务开始与第二卷独立任务重复上传，确认PID与证据后仅停止自己创建的重复进程。独立任务已完成第二卷；合并六项结果并再次匿名核对全部文件后收尾，控制脚本因主动停止返回非零不代表最终镜像失败。
- 第8节：release保留公开候选与本地私包，VantaInstaller/publish保留单文件产物；根build已安全归档至backup/release-v1.6.0-build-staging，删除操作被自动审核拒绝后使用可回退同盘移动，无绕过删除审核。
- README下载指引在结果提交更新为安装器0.3.13；归档内原README前段可能仍标旧0.3.12，新增迁移段已明确0.3.13要求，实际公开／私用附件安装器均为已验证0.3.13。该文档指引更新不改变已发布二进制或配置。
- STATUS快照／中文进度／当前版本更新；历史条目保留。发布结果提交并推送，收尾命令验证master／origin差异0／0、工作树干净、发布流程未改。用户要求开箱即用已由实际解压目录和九滤镜实播确认；不宣称未做的NVIDIA／Intel或真实HDR仪器验证，8K48优化继续搁置。
## 2026-10-10 20:06 — 群友 AV1 12-bit 4:4:4 软解性能评估

- 用户询问本项目能否满足 dav1d 增加帧并行的性能目标；本轮仅评估指定 OP-yuv444p12-SWTest.mkv，不恢复此前搁置的8K48优化、不改活动配置。读取根AGENTS、STATUS与既有基准工具，INDEX不存在；git pull --ff-only Already up to date，HEAD 0c9ca8e。开工已有8个跟踪修改／2个未跟踪工具，全部保留。
- ffprobe：AV1 Professional、3840×2160、yuv444p12le、约47.952fps、limited、92.09秒；本机i5-12600KF／10核16逻辑处理器、RX6600。mpv36bf3d529／FFmpeg5d4755f7d，日志dav1d1.5.4-31-g99f3354；按对应固定提交核对源码，默认16线程4帧／32线程6帧，max_frame_delay可通过vd-lavc-o配置。默认auto-safe日志出现硬解失败并转软件解码。
- 复用benchmark-av1-software.py，临时UTF8包装脚本位于忽略tmp，12组串行纯解码（每组上限960帧，两轮反序，vo=null／framedrop=no／不降低源格式）平均估算fps：16／默认23.75，16／8为32.73，16／16为42.60，32／默认29.11，32／16为42.83，32／32为46.63；对默认约+96.35%，对32线程默认深度约+60.19%。不能将null控制吞吐等同真实呈现帧率，未宣称全局最优。
- 4组约20秒完整HQ／ACM／WASAPI实播，1280×720窗口、4K12bit444源解码、静音／无字幕、无增强，隔离持久化配置：默认媒体推进比0.5716／0.5783，显示丢帧456／454；32／32推进比1.0079／1.0089，显示丢267／573，第一轮音频欠载1次。解码丢帧均0，实测段错误级日志均无；起播有既有截图不可用错误，报告据实列出。不能承诺本机本片稳定48fps，也不推断群友机器表现。
- 新增docs/modernization/AV1-12bit444软解性能评估.md，写明候选单次播放命令、延迟／内存取舍与测试边界。原始media/version/decode/play JSON和日志在tmp/modernization/op-swtest-20261010及validation；同参数纯解码底层日志第二轮覆盖第一轮，decode.json保留两轮详情。默认探针属性抓取较早、仅有w/h，回退结论以完整日志为证据。
- 核验12条纯解码／4条实播数据、纯解码无错误、实播稳态无错误、4组源pixelformat均yuv444p12；测试播放器已全部退出。仅报告／STATUS／中文进度纳入本轮修改，版本未改、未提交／推送／打包／发布；工作树非干净，建议完成既有改动审查后按主题分别提交。


### 2026-10-11 00:31 — 完成无降质播放性能优化

- 用户授权在画质和色彩准确性不妥协的前提下优化；沿用当前核心、HQ、线性缩小及 ACM／ICC／HDR 策略。新增 `decode-performance.lua`／同名选项：至少4K的AV1、硬解优先，确认dav1d回退后本地单视频保留选项重播；本机内存充足时32工作线程／32帧。明确软解直接在解码器创建前设置，用户显式参数不覆盖。
- 预算取8GiB／总内存三分之一／加载前可用内存一半的最小值，按实际格式估算深度；不是分配器硬上限。网络不额外重连、多视频／外挂主视频跳过。解码菜单走事务，原生空键值表用空字符串清除，避免误传专用参数；实际playlist-play-index第二参为Boolean。保留进度、播放列表、暂停、文件局部设置及运行时外部字幕／音轨，未占用CTRL+h色彩键。
- 起播徽标完整检测流程等到可显示首帧才开始，避免截图错误和兜底计时提前耗尽；繁忙AV1先用当前画面定位，黑屏／稀疏场景仍后瞻、探针单线程；生成4K黑屏短片的按需后瞻实机验证通过；其它播放保持预启动。后瞻控制组及停止／切换模式取消回归通过，保留用户模式、素材和此前修改。更多队列、优先级、DR关闭、48／64帧没有稳定收益，均未采用。
- 最终脚本两轮纯解码估算20.77／18.55→44.68／45.85fps。首帧修复后补跑完整配置，20秒观测媒体推进率 0.535／0.524→1.008／1.002，最大绝对A/V差 16.273／15.976→0.323／0.287秒；优化后呈现丢帧 437／444，音频欠载 1／2次，不能承诺本机稳定满48fps。进程峰值工作集 2.65～2.67→6.46～6.49GiB。先前23.75→46.63fps为另一组评估，未混为同轮数据。
- 两个精确时间点的源PNG和原始RGBA16F输出逐字节一致；明确软解及实际auto-safe回退均通过，源像素／色彩元数据保持。test-color-output.py重新通过FP16扩展值、真实SDR ACM灰阶／白点、广色域SDR、PQ／HLG独立数值参考及线性缩小；不是物理面板测量。
- 验证：luajit.exe tools/test-decode-performance.lua；python tools/test-decode-performance.py <样片>；python tools/test-logo-probe-lifecycle.py <8K样片>；全部通过。覆盖隔离／手动参数／低内存／空表清除、真实回退／seek／HEVC恢复／手动跨文件解码／播放列表外挂字幕暂停保留；无Lua、解码及不可截图错误。4K／8K AV1起播保持D3D11VA、无dav1d帧选项，仅短时兼容检查。
- check-modernization.py --options-baseline-ref=0c9ca8e通过138 Lua／75 Python语法、Shader引用、徽标与用户选项逐字节检查；历史备份已不在原位置，新增显式Git基线参数完成检查，未声称重跑旧统计性能实验。git diff --check通过。
- 报告：docs/modernization/无降质播放性能优化.md；本地数据tmp/modernization/performance-lossless-20261010/（final-results、pixel-proof、pixel-proof-auto、lifecycle、hardware、logo-lifecycle、color-output）；原用户文件备份backup/performance-lossless-20261010/。关闭自动调优设同名选项enabled=no后重启。
- Git：master／origin/master同步HEAD0c9ca8e；有原用户与本轮修改，无提交、打包、发布或版本号变化。原8个跟踪改动和2个未跟踪工具保留，原8K48软解专项仍搁置。建议审阅后单独提交，没有自动续测或发布任务。


### 2026-10-11 11:13 — VSPlayer 1.0.10软解思路核查与可选方案

- 用户提供的1.0.8Test活动包实际为1.0.10、相邻previous为1.0.9。克隆并固定VS-Renderer-GUI v1.0.10提交7042772f009e4fcfbbf2e570919ce9224b066e41；核对完整API18／差量／上传补丁及验收。两包avcodec-63.dll大小和SHA相同；32／32、持久异步dav1d线程、有界包与帧队列、R8／R16动态平面上传和字幕裁剪／静态缓存是主要思路。1.0.10关闭默认上传前降分辨率，未采用无收益实验。
- 作者近48fps的1.0.10完整GUI数据来自Ryzen9 7940HX＋RTX4070Laptop；1.0.9的7840HS记录尚未满帧，不能把硬件差异全算为软件升级。本机独立Native API18探针（按固定头文件生成112B配置／392B快照，Snapshot版本8）软件解码、Jinc、1280×720、无GUI字幕：20.196s中提交40.21fps、丢弃159帧、欠载0；最终显示10-bit，与本机mpv HQ／ACM FP16不同，未改低精度来比数字。
- 核对本机mpv36bf3d529059a947d6700adefeab3b421e537c19及libplacebo0d043c7f6f79cd3687c023454bdacbe615e4d96f源码：独立decoder thread／引用帧队列已存在，D3D11 CPU纹理上传用UpdateSubresource；动态Map上传需要核心实现实验，本轮没有重编译或替换核心。D3D11未声明映射缓冲支持，DR关闭单次结果不能视为有效上传改动。libass已有变化标记与位图打包，未照搬其它GUI的整屏透明画布假设。Raw GitHub HTTP超时后通过官方Git获取固定源码。
- 完整配置／HQ／线性缩小／SDR ACM FP16／FLAC＋ASS sid=1、明确软解32／32，媒体10秒开始，15秒后测20秒。三轮当前默认丢帧290／286／264、音频欠载1／1／0、峰值工作集6.64～6.71GiB；16帧／768MiB异步队列丢帧322／289／282、欠载0／0／0、内存7.24～7.39GiB。未证明视频吞吐提升，因此不默认开启；三轮短窗口也不承诺整片无欠载。8帧队列、DR关闭及P-only候选未采用；P-only掉帧840／欠载4，全部逻辑处理器对照224／1。
- 仅新增portable_config/profiles.conf中的AV1-SoftDecode-Async可选profile：hwdec=no、独立视频解码、16帧／768MiB；不改任何画质或色彩参数、没有播放中应用菜单。通过启动参数在播放前选择，正常重新启动恢复硬解优先；初始profile备份backup/vs110-study-20261011/profiles.conf。此前所有未提交修改保留。
- 验证：常规与profile在10.010／25.004秒精确跳转后的高位深PNG及原始RGBA16F有效像素逐字节一致；可选profile字幕选择、暂停跳转、停止后restore并恢复HEVC硬解／标准队列通过。profile下重跑SDR ACM参考白／1024灰阶、广SDR、PQ／HLG独立软件数值及线性缩小通过；仍非物理面板测量。
- 报告docs/modernization/VSPlayer-1.0.10软解优化借鉴.md；本地数据／测试脚本及固定源码在tmp/modernization/vs110-study/（packages、native20、queues、affinity、pixel-proof、profile-lifecycle、color-profile/results）。无用户媒体／依赖上传。Git启动pull --ff-only为Already up to date，master同步origin/master HEAD0c9ca8e，有原用户与本轮待提交修改；无提交／发布／版本变化，原8K48软解专项不自动恢复。建议审阅后按主题提交。

## 2026-10-11 12:05 — 不重编译的 Vulkan 软解优化与整片边界

- 用户要求继续研究播放性能，约束不损失画质／色彩、不重编译核心；从既有 HandShake／AGENTS 接续，git pull --ff-only Already up to date，HEAD 0c9ca8e，保留全部旧脏工作；未提交／发布。
- 修正 startup-format-logos.lua：以当前 AV1／≥4K／hwdec-current=no 判断繁忙软解，消除手动线程或调优关闭时依赖 userdata 的遗漏；亮场不额外后瞻，暗场仍单线程按需后瞻，停止／模式取消通过。修改前源码备份 backup/performance-followup-20261011。
- 资源变化使初轮自动深度24／28，作废其固定32／32比较用途。修正徽标后完整字幕／音频、HQ／线性缩小／FP16 SDR ACM 的32／32三轮D3D11掉帧548／579／636；Vulkan＋16帧／768MiB队列55／65／56，均无音频欠载，约7.3GiB。交换链8、删UI无稳定收益，未采用。
- 48／48＋Vulkan队列单短窗7掉帧、约9.5GiB；整片扩展被窗口退出按键打断，未计入、未推广48／48。首次整片受autoload连播进入其它文件，作废；随后副本禁用autoload、核对单条列表和路径。最终有效整片：默认D3D11固定32／32 93.112s／2974掉帧／10欠载／最大AV2.211s；实际新预设自动选择32／32 92.408s／1953掉帧／0欠载／最大AV1.483s，减少34.3%，两者解码跳帧0。仍未全片稳定48fps，不能用实时进度或短窗90%外推。
- color-target.lua 在SDR WCG下支持Vulkan协商FP16/scRGB，忽略无效D3D11输出配对，避免不必要VO重建；保留浮点协商失败回退及真实HDR的D3D11限制。profiles.conf新增AV1-SoftDecode-Vulkan（gpu-next／vulkan／hwdec=no／队列16与768MiB），播放前可选；并行仍使用内存预算，不全局切换。
- 新tools/gpu-readback-vulkan.py／.js仅附加自有暂停诊断进程，在表面允许时增加TRANSFER_SRC读回用途，不参与性能测试／日常播放。test-vulkan-sdr-output.py通过真实FP16标尺（负值／>1）、SDR参考白1024灰阶、广SDR独立参考、线性缩小；PQ／HLG源在真实SDR ACM的16色块对照D3D11误差0，非真实HDR桌面／物理屏测量。
- 新预设开启队列后的样片10.010／25.004s：软件高位深源截图一致，yuv444p12与ASS sid1保留；实际FP16输出跨后端不逐位一致，最大绝对差0.0009765625、RMS约1.83e-5／2.43e-5，数值参考通过。未降位深、未换缩放算法、未关闭色彩管理或解码跳帧。
- FFmpeg固定5d4755f7d源码确认libdav1d自己的AVBufferPool allocator，不调用get_buffer2_direct；不能称为Vulkan零复制解码，DR=no/auto差别未作为收益依据，缺少upload统计也不代表零成本。固定源码链接写入docs/modernization/Vulkan软解播放性能优化.md，并在此前两份报告追加后续链接。
- 验证：test-logo-software-budget.py亮场／暗场／手动32且调优关闭／停止与切模式；test-color-state.lua含Vulkan成功免撤轨与协商失败不误报；test-decode-performance.lua与test-startup-logos.lua通过；新profile暂停精确跳转／字幕／停止后restore恢复D3D11 HEVC硬解与队列关闭通过。check-modernization.py --options-baseline-ref 0c9ca8e：Lua138／Python78、Shader引用、既有统计记录校验、用户Logo/window选项逐字节保留、素材、发布流程未改通过。UTF-8/LF与原BOM状态保留、git diff --check通过。
- 证据在tmp/modernization/performance-followup-20261011（fixed-sweep.json／fullclip.json／vulkan-color.json／vulkan-pixels.json／vulkan-profile-lifecycle.json／logo-budget.json及日志）；维护依赖Frida沿用既有忽略目录，不新增播放器日常依赖。原8K48专项不恢复。

## 2026-10-11 13:11 — 通用性能研究，固定线程与跨片源验证

- 用户要求继续研究，后明确不再增加线程，兼顾应用广泛的 D3D11，要求通用方案而非 OP 样片过拟合。startup 已按 HandShake／AGENTS 接续，pull --ff-only Already up to date，master／origin HEAD0c9ca8e；旧待提交修改全部保留，无提交／发布／核心替换。
- 纯解码通过无校验和 showinfo 实际计数（含启动与定位预卷）：32／32 重场景1259帧／27.858s＝45.19fps，整片4415帧／95.507s＝46.23fps；不是可见呈现帧率，不宣称硬件绝对上限。用户限制之前的48／48重场景43.17fps未采用；此后无加线程实验。
- 完整可见32／32／ASS／原音轨静音／HQ线性缩小／FP16 SDR ACM：Vulkan96帧4608MiB/3s＋暂停12s，整片169掉帧、AV峰0.123s、11.15GiB；160帧7680MiB/4s＋暂停15s反而572、AV0.586s、14.05GiB；D3D11同96帧＋暂停8s为1557、AV0.980s、11.22GiB。均欠载0、92.2～92.4s原速进度，仍非同步零丢帧。不拿上轮1953作同轮因果基线；未写入大队列默认。
- D3D11呈现深度2/4/4/2短窗掉帧299/201/194/198，无稳定收益，未采用。暂停线程CPU：D3D11完整0.026核/无配置0，Vulkan完整0.513/无配置0.980；未栈采样，不定位到驱动函数，不能冒充播放吞吐。
- startup-format-logos.lua 的前台判断改为 hwdec-current=no 的真实视频，去掉AV1/4K条件，排除图片和封面。软解先用现有画面，暗场按需单线程后瞻，硬解保留四线程预启动；不改前台线程、视频像素、缩放、色彩、字幕或同步。备份 backup/general-performance-20261011。
- 独立D3D11原线程vd-lavc-threads=0对照：4K HEVC60旧探针4→0，丢帧840/833→825/827，提升小；1080p VVC24仍需后瞻4线程→1线程，两者0掉帧；4K HLG/DV P8.4 24fps探针1→0，两者0掉帧。8轮源格式、输出目标、缩放、滤镜、同步、线程选项一致；不宣称统计显著或大幅主吞吐提升。
- 独立小队列16帧768MiB，D3D11同新徽标策略、相同原线程，HEVC60按关/开/开/关：818/782/802/818掉帧，24.89/24.64/24.54/24.86s（20s内容），AV仍3.4～3.9s，不达标；VVC/HLG有队列仍0掉帧。未全局启队列，保留硬解适用边界。
- 新 tools/benchmark-av1-buffering.py 支持两后端、队列三上限、显式预缓冲、真实路径与色彩检查、低于1.5GiB可用内存仅终止自有测试进程。tools/test-logo-software-budget.py 增加HEVC跨后端与D3D11实际硬解回归；初次硬解测试错误禁止正常后续深探针，修正断言并完整重跑通过。临时对照属性的EOF/自动暂停读取竞态已修正，作废失败轮并重测，无用户按键导致暂停。
- 验证：AV1手动亮场、黑场单线程/停止/换模式、HEVC软件D3D11/Vulkan、HEVC真实D3D11硬解策略六例通过；test-startup-logos.lua通过；check-modernization.py --options-baseline-ref=0c9ca8e，Lua138/Python79、用户既有选项逐字节、Shader与既有统计记录、发布流程通过。统计性能与色彩数值本轮未重跑，只验证现有记录及保持同处理选项。
- 报告 docs/modernization/通用播放性能优化研究.md，并在既有 Vulkan 报告追加后续通用要求；原始数据 tmp/modernization/zero-drop-study-20261011（decode／q96／q160／d3d11-q96／depth对照／paused／general-policy／queue-general／logo-general-final）。本轮维护进程结束，未触动用户其它应用。通用大幅提速和OP同步零丢帧尚未实现；下一步需实际定位解码与上传／呈现耗时，不能借后台任务减少夸大主吞吐。原8K48专项不恢复。

## 2026-10-11 20:34 — 逐阶段软件色彩验证，保留失败并修正 709 scRGB 冗余映射

- 用户明确只要求软件层面证明路线准确性，不要求校色仪或真实 HDR 显示器。后续不得再次把硬件测量设为本轮完成条件。仍禁止继续加线程、重编译／替换核心；默认 D3D11 与 HQ 保留，8K48 专项继续搁置。
- 当前总软件验收 **FAIL**，不能宣传已完整证明所有片源准确。48 组（8/10/12/16bit × 601/709/2020 × full/limited × D3D11/Vulkan）所有源整数上传和同尺寸复制逐像素一致；42 组独立参考通过，6 组全范围 10bit 数值失败。已修改测试使其完整保存结果后返回 exit 1，不把 FAIL 日志当作成功退出。
- 实际 D3D11 Shader／DXBC 与 Vulkan SPIR-V 证明被测算术 FP32，主图像中间及 scRGB 交换链实际 RGBA16F；不是整链 FP32 或整数无损。Vulkan 无 RelaxedPrecision。成功 SetColorSpace1／实际 Vulkan colorSpace 与输出编码匹配；旧交换链读回器对照 65,536 RGBA 像素逐字节一致。源 R8/R16 与 RGB16 上传均原码值保持。
- 生产仅在 color-target.lua 的 SDR ACM／HDR scRGB 源色域白名单补入 bt.709，去掉重复 perceptual 3D LUT；新增 SDR/HDR 709 管理器回归。65,536 灰阶最大线性误差 D3D11/Vulkan 0.0015995/0.0015801→0.000488305；灰阶 ΔL* 0.06667→0.02955；不同输出值 9,387→10,870，仍有 FP16 量化。D3D11 色彩 Shader 80→13 指令槽，不能当作整播放器开销比。
- 无插桩 ABBA 各两轮，固定 AV1 32、HEVC 16 线程，1024×576：GPU 色彩末段 AV1 D3D11 0.33165→0.29780ms、Vulkan 0.33673→0.30174；HEVC D3D11 0.64212→0.61991、Vulkan 0.19128→0.17178。此段可能合并横向缩放，收益约3.46～10.39%，不是全片 FPS 或零丢帧证明。
- 全范围中点实际 GPU 常量：10/12bit 均用了 0.500007645，而正确整数中点分别 512/1023=0.500488759、2048/4095=0.500122100。8/16bit 对照正确；独立偏差模型复现输出。定位到 renderer 采样归一化改变 repr.bits 后再进入 decode；上游 d992 直接 decode 修正不能证明 renderer 路径正确。12bit 未越统一阈值也确有该偏差。核心未修。
- 单线程 lavfi zscale full→limited16 候选：12 个色块组、两个 API 的10bit全1,024码和12bit全4,096码（三平面）、全灰阶、709/2020的PQ/HLG八组通过。全码阶可逆，但最终FP16仍量化：12bit全范围灰阶4,096→4,001。已纠正候选逆算式为 MAX_CODE，穷举证明；没有因为色块通过而声称全码阶通过。
- 候选性能单独 FFmpeg 原始4K帧至null，96帧ABBA各两轮、解码/编码/滤镜线程均1：每帧总时长增加10bit1.19271ms/12bit0.76042ms，进程 user+system CPU增加7.0/7.81771ms。初轮与GPU诊断重叠的数据舍弃，后续独立重测入报告。非mpv滤镜精确计时或全播放器FPS；候选未加入生产，硬解／既有滤镜交接与真实播放代价仍待验证。
- 15组灰阶/RGB16/广SDR/PQ/HLG/线性缩小实测通过；实际12bit TV全3,505灰阶输出3,498，不能称整链不丢码。HDR是目标峰值覆盖源峰值、黑位0的受控数学验证，非默认自适应HDR→SDR完整算法验收。Vulkan当前管理器HDR未支持，不把SDR证据当HDR验收。
- 显式ICC Gamma2非恒等四组通过，709/2020两API色块平均编码误差约0.001217/0.001953。经典SDR709/601 RGB10+抖动通过；广2020纯矩阵与默认perceptual有约0.002078平均差，算法独立参考尚未建立，不能据此判默认perceptual错误或全面通过。
- OP首帧黑场不得充当色彩证明，改测5秒有颜色帧：独立FFmpeg vs dav1d GPU三个平面全24,883,200整数样本逐字节相同，两API缩小前矩阵/BT.1886最大误差0.000239753（线性工作单位203nit、受控白80nit，含80/203比例）；有限范围不触发中点缺陷。
- 新增主链读回 D3D11/Vulkan JS+Python、矩阵/HDR/经典SDR/ICC/插桩不变性/OP/中点/候选/全码阶工具、两种分段基准和结果汇总；旧Vulkan最终读回补RGB10。原始Shader/常量/清单/大图在忽略tmp目录，摘要和《色彩管线软件闭环验证-20261011》报告入docs/modernization，含核心二进制与源结果SHA256。
- 验证：test-color-state.lua、test-hdr-lifecycle.lua、test-render-precision.lua通过；check-modernization.py --options-baseline-ref=0c9ca8e通过（Lua138/Python93，既有选项逐字节、Shader/徽标、历史统计记录、发布流程检查）。git diff --check通过；无残留自建mpv/ffmpeg/python进程。历史统计结果是核查既有记录，未宣称本轮全片性能测试。
- 后续：默认perceptual及自适应HDR→SDR完整独立算法参考；全范围候选实际播放/硬解/已有滤镜交接，或上游renderer真正修正后的失败回归。当前不能签发全路线准确或OP整片零丢帧结论。所有既有修改保留，master/origin仍0c9ca8e；未提交、打包或发布，版本仍v1.6.0。

## 2026-10-11 22:10 — 全范围色度中点配置修复与实际交接验收

- 用户要求“能否修复／继续”，按已确认软件缺陷继续实现。HandShake及AGENTS接续，startup git pull --ff-only为Already up to date；master/origin/master仍0c9ca8e，所有此前脏工作保留。未重编译、更换核心、增加解码线程、提交、打包或发布；版本仍v1.6.0，8K48专项不恢复。
- 新增 portable_config/scripts/color-range-fix.lua 和 script-opts/color-range-fix.conf，默认enabled=yes；仅当前36bf3d529 gpu-next、full 10/12bit YUV420/422/444、601/709/2020NCL命中。实际滤镜输出符合格式时追加单线程lavfi zscale full→limited16；分辨率／色度采样／矩阵／原色／传递函数保留。有限范围／RGB／8/16bit及未验证格式旁路，OP为有限范围无需转换。
- 对硬解表面明确hwdownload+原表面format，保留硬解器；D3D11实际d3d11va、Vulkan实际d3d11va-copy通过。受影响硬解增加CPU下载／上传，不宣称零复制。外部滤镜保留；用户删除／禁用／改写自身标签尊重本文件决定，同名外部滤镜不删除。改链后重审实际输出，RGB48自动旁路。修正file-loaded旧VO参数竞态，等待新输出通知，full→limited→full及同文件三次重载通过；状态去重减少重复userdata广播。
- 自动脚本12组矩阵色块通过：full10最大线性误差0.000395062、full12为0.000460672，中性灰色块通道差0，全部3×65536源样本逆算可恢复。16组全码阶／灰阶／PQ／HLG通过，10/12bit每平面1024/4096原码阶均保留；FP16最终写回仍量化，12bit4096→4001不同灰值，未声称整链整数无损。
- 420硬解双API、422软解双API、非恒等ICC Gamma2四组通过；ICC709全10／2020全12平均编码误差0.001226085／0.001887504。真实外部null／RGB48改链、主动删除／暂停跳转／切片／重复重载通过。Lua所有权／故障回滚测试通过。D3D11读回重新钩住GetImmediateContext返回的新方法表；双API逐阶段与最终读回全部65536 RGBA像素逐字节一致。
- 无GPU插桩实际mpv 4K24 FFV1 full12，1024×576，固定16解码线程、校正滤镜1线程，1.5秒预热+2秒ABBA窗口各两轮：D3D11进程CPU毫秒/媒体帧204.838→213.346（+8.508）；Vulkan187.475→199.219（+11.744）。CPU是所有线程总时间，短窗波动明显，不是单帧延迟／通用恒定代价。八窗口呈现及解码丢帧均0，非OP整片零丢帧证明；有限范围旁路，不施加此转换成本。
- 新工具 test-color-range-fix.py／dense.py／integration.py／formats.py、test-color-range-lifecycle.lua、benchmark-color-range-fix.py、summarize-color-range-fix.py；既有test-gpu-pipeline.py增加独立OUT／硬解／实际校正状态，gpu-pipeline-readback.py增加诊断重绘，原历史工具默认排除此修复，保留修复前失败可复现性。
- 运行上述新测试、test-gpu-readback-invariance.py及色彩状态／HDR生命周期／渲染精度Lua回归均通过；check-modernization.py --options-baseline-ref 0c9ca8e通过（Lua139/Python99，用户选项逐字节、Shader/素材与发布流程检查）；git diff --check通过。原始证据 tmp/modernization/color-range-fix-20261011，结果摘要含SHA256，核心与旧审计SHA256相同；维护探针不参与日常播放。
- 文档 docs/modernization/全范围色度中点配置修复-20261011.md、color-range-fix-results-20261011.json；原审计报告顶部加后续链接，历史FAIL JSON不重写。默认perceptual／自适应HDR→SDR完整独立算法参考仍未完成，整体色准验收不能签全面通过。重启mpv载入新脚本；回退conf enabled=no后重启。Git有未提交变更，跨设备前建议按主题审阅并提交，本轮不擅自提交。

## 2026-10-12 17:55 — 3FP精度对照与默认映射独立数值验证

- 接续用户“整体管线高色彩准确度／3FP要求是否达标／继续”。软件层面验证，不要求硬件；不重编译／替换核心、不增解码线程，默认D3D11/HQ、此前范围修复及所有脏工作保留；8K48仍搁置。HandShake已读取，startup git pull --ff-only为Already up to date；master/origin/master仍0c9ca8e，未提交／发布，版本仍v1.6.0。
- 新固定3FP源码20bcc001b24f6b6de4575bddf9b93ec452795b0d，忽略目录tmp/modernization/3fp-current-20261011；反汇编10组公开DXBC，常规SM5 FP32运算，无min16/min10。3FP缩放R16F/RG16F/RGBA16F、HDR/scRGB交换链RGBA16F，动态曲线R32_FLOAT；没有全程RGBA32F要求。我们的实际主图像精度等级相同。公开kernel对照检验优化前后等价，未给绝对整链ΔE合格线，float32导出不等于32位纹理。
- HLG同源16bit有限范围BT2020、黑位0、峰值1000nit，mpv实际GPU与BT2100独立公式参考通过。红色(.75,.25,.25)最大等效BT2020通道误差0.0883895nit；3FP公开基础Shader逐通道pow(scene,1.2)*1000复算41.3315851nit，后者不是3FP实播。mpv16块全体最大0.570021nit。不得用此反例宣布所有3FP路径排名。
- 独立float64模型补PQ/IPT、perceptual连续和离散表、整数峰值统计、虚拟目标曝光、spline膝点及LMS film响应。PQ1000/PQ4000灰阶、PQ4000彩色、HLG目标80nit适配×两API×256/1024节点，共16组通过，最大线性scRGB误差0.000672304。默认256点各场景最大0.000482347/0.000485650/0.000654481/0.000488301。1024没有一致改善，未启用。
- 初版参考漏掉编码域FP16向零写回、HLG误用固定1000nit，纠正模型后重跑16组完整通过。PQ中间16块实际向零结果与源码整数推导的半精度预测完全一致，未拿实测值拟合曲线；HLG80nit使用低亮度系统gamma、无额外spline。保留表示损失事实，不将分项PASS称源信号无损。
- 默认perceptual48×32×256独立表模型与实际输出最大编码差0.00114767，加密96×64×256为0.00131086，四组按预设0.002容差通过。相对连续算法默认最大sRGB差0.0420323/ΔE76 2.21835、平均0.20640；加密为0.0191828/0.94610、平均约0.1235。D65 Lab的ΔE76，非ΔE00/面板/源2020原色比较。表约3→12MiB，性能未量测，未改默认。tricubic产生灰色偏差拒绝；ICC上限128³八组最大误差未改善，拒绝。
- 彩色PQ4000→经典SDRRGB10的HDR/perceptual组合四组通过，默认表最大编码差0.000831504、加密0.000649819，两API相同；参考包括所选离散表，不冒充相对连续算法零误差。仍非场景切换IIR／延迟峰值时序或全部颜色阶梯验证。
- Vulkan检测模块2个RelaxedPrecision逐ID确认为整数；gpu-pipeline-vulkan.js增加完整类型分类及执行阶段，浮点32位且浮点/未知降精度数必须0。历史无任何RelaxedPrecision仅对历史样本适用。test-gpu-pipeline.py增加后置目标控制及读回后实际目标刷新。重新运行双API读回不变性，65,536 RGBA像素全部逐字节相等。
- 新工具audit-3fp-precision.py、color-map-reference.py、test-3fp-hlg-comparison.py、test-color-lut-accuracy.py、test-gamut-continuous.py、calibrate-gamut-reference.py、test-hdr-adaptive-reference.py、test-hdr-gamut-composition.py、summarize-color-accuracy.py。报告docs/modernization/3FP精度对照与映射数值验证-20261012.md及color-accuracy-results-20261012.json（含原始证据与工具SHA），3fp-precision-comparison-20261011.json、gamut-reference-calibration-20261012.json；原始大图/Shader/源码保留忽略tmp；历史FAIL审计不重写。
- check-modernization.py --options-baseline-ref 0c9ca8e通过（Lua139/Python108，用户既有选项逐字节、Shader/素材、历史统计记录、发布流程未改）；统计只核查既有记录，不是本轮性能重测。核心SHA256仍172beb5f27cf8cbd663683380857d92103eea496b221a69de025a9dc8f828279。自建mpv/ffmpeg/python已退出。
- 后续：更多颜色/连续阶梯、动态峰值时序、加密表成本；不得回到“无独立默认映射参考”的旧状态，也不得签全部色彩算法全局通过或新增OP零丢帧结论。工作区有既有/本轮未提交内容，跨设备前建议按主题审阅提交。


## 2026-10-12 19:45 — 广覆盖精度／缓存性能验收与加密色域表默认落地

- 用户授权继续上轮下一轮计划。采用HandShake；读取AGENTS／STATUS，INDEX不存在；git pull --ff-only为Already up to date，master/origin/master仍0c9ca8e，保留此前所有修改，未创建分支／提交／推送／发布。
- 新工具：color-metrics.py（CIEDE2000作者34对自测）、gamut-study-fixture.py、test-gamut-general.py、benchmark-gamut-density.py、test-hdr-temporal-reference.py、test-gamut-unaffected.py、summarize-gamut-density.py。GPU读回器新增不seek的逐帧推进；旧色域／HDR组合工具显式固定历史48／32／256基线，防止生产新默认改变历史对照含义。
- 四夹具1646色，含257灰阶、84近中性、576HSV、729RGB；24组原／中／密表×双API＋8组无CLI覆盖的生产默认，GPU源整图整数精确，全部灰阶单调。最大ΔE00：SDR1.24244→0.71412，HLG0.84763→0.33294，PQ0.67913→0.41992，ICC1.19043→0.72660；最大局部误差增加0.15506，无>0.25增加。
- 独立参考补入HLG经典SDR1000nit源／95%母版软折返、峰值前后FP16编码量化，以及ICC真实S15.16 XYZ矩阵。ICC解析转换与其17阶四面体／黑点近似有0.12683ΔE00残差，采用物理色差门槛0.25；原0.004068编码残差继续记录，未把解析矩阵当逐节点ICC表等值证明。
- 双API各31帧PQ峰值时序：稳定／渐变／亮场突切／黑帧／恢复，源整图整数一致，独立IIR／滞回及当帧映射最大线性误差0.00077689。突切使用上一帧峰值模型会错0.73950，实际同帧约0.00064；实际编译浮点FP32核对通过。
- 48轮无GPU读回插桩ABBA：FFV1网格、4K24 HEVC10软／硬解、独立4K HLG、1080p VVC、4K60 HEVC，固定线程16且禁解码脚本改写。672秒窗口；前40轮计数增量0，4K60八轮仍丢帧且无一致改善（该片和VVC无色域表）。CPU有波动，未宣称吞吐提速。
- 色域所在融合GPU阶段的最大平均增量3.15微秒。表逻辑资源3→12MiB，冷生成约22～52→64～87ms，部分起播两张表；热缓存成功复用12MiB，热就绪最大正差约0.076秒。4K／HLG私有提交差约27～44MiB，不能只说额外9MiB。采样环256并非累计计数；最终使用长片窗口覆盖，弃用早期短片循环负计数结果。
- 生产mpv.conf新增libplacebo-opts=lut3d_size_I=96,lut3d_size_C=64,lut3d_size_h=256，保留三线性、HDR曲线、默认D3D11／HQ；核心哈希172beb5f27cf8cbd663683380857d92103eea496b221a69de025a9dc8f828279未变，不再加线程。回退只移除这一行。
- 六组非压缩路线（709经典SDR、709／2020源色域scRGB×双API）每组430080 RGBA像素整帧逐字节相同；读回不变性每API65536 RGBA相同。完整脚本配置起播D3D11VA及HQ／线性缩小通过。Lua139／Python115、Shader／既有选项字节保留／徽标／发布流程未修改检查通过。两个测试工具适配错误（Vulkan像素步长字段、gpu-api原生节点数组类型）修正重测，非生产问题。自有播放器／编码器／Python均已退出。
- 报告docs/modernization/色域表通用精度与性能验收-20261012.md；结构化gamut-density-results-20261012.json保存所有测量向量、48轮分段及时序和输入文件哈希。历史报告不覆写，临时数据在tmp/modernization/gamut-general-20261012。建议按逻辑整理本轮改动单独提交，工作区仍含此前待提交内容。
- TODO：继续分离CPU上传和解码的独占时间，再选减少复制／同步等待的通用候选；扩展更多黑点／输出目标与HLG／DV动态元数据。OP原速同步整片零丢帧仍未达成，8K48保持搁置；不签所有算法和场景的全局色准认证。

### 2026-10-12 20:45 — 标准／HQ色彩主模式与首次默认

- 用户明确要求原整合包继承色彩模式作为首次默认、当前管线作为HQ高色准；读取AGENTS与HandShake、STATUS，git pull --ff-only为Already up to date，保留全部此前未提交工作。
- 历史92085e5核查：gamma2.2原为注释，有效值auto；标准恢复auto目标／输出、48／32／256及hdr-contrast-recovery=0.30。HQ保留当前自动分工与96／64／256，存储主模式偏好独立于ICC／峰值。缩放、线程、范围错误修复、核心保留。
- 修改color-target.lua/conf、profiles.conf、mpv.conf、input.conf、quality_status.lua与README；新增两项模式/静态输出工具和报告JSON。既有HQ验证／基准工具明确选择HQ，避免首次默认改变测试含义。Vulkan不写D3D选项，避免设备重建；主模式失败回滚、重复选择免撤轨、其他libplacebo选项与显式表尺寸覆盖保留。
- 验证：双后端各三次全脚本启动与菜单勾选；十组标准输出与继承参数静态基线整帧字节相同；四类双后端13168色HQ向量与19:45冻结结果逐值相同；Lua事务故障注入及ICC／峰值持久化回归通过。check-modernization（0c9ca8e）139 Lua／117 Python、用户选项、资源和发布流程检查通过；git diff --check通过。
- 结果：docs/modernization/标准与HQ色彩模式-20261012.md及color-mode-results-20261012.json；原色域表报告添加后续模式说明。工作区仍有此前及本轮未提交改动，未提交／推送／打包／发布，版本不变。

### 2026-10-12 21:00 — 色彩菜单合并与文案简化

- 用户要求合并色彩模式和色彩目标菜单，去掉“继承设置”“首次默认”等设置标签。统一为画面 > 色彩：标准、HQ 高色准、自动匹配、SDR · sRGB、SDR · 系统 ICC、HDR、恢复切换前设置、查看状态；标准状态及OSD同样简化。
- 修改input.conf、color-target.lua、既有菜单回归匹配及README／模式说明；未改色彩参数、切换逻辑及偏好格式。既有test-color-pipeline-modes.py双后端六次全脚本启动通过；实际menu-data确认仅一个色彩菜单、八项顺序和无旧菜单。git diff --check通过。
- 保留全部此前未提交工作，未提交／推送／发布。

### 2026-10-12 21:02 — WebUI 起播提示上移

定位8060端口WebUI提示，将webui.conf的startup_osd_offset_y与脚本默认值由42改为37，左侧偏移20保持。按用户要求上移5个逻辑像素，沿用HiDPI缩放。Lua加载语法／UTF-8 LF／git diff --check通过；未改网络服务或其他OSD。未提交／发布。

### 2026-10-12 21:08 — 色彩去重与工具画质入口移除

按用户截图将色彩菜单收敛为标准、HQ 高色准、系统 ICC、查看状态；删除自动匹配／SDR／HDR／恢复重复项，HQ覆盖自动目标。HQ与显式／实际ICC勾选互斥。工具中的画质处理三项整组移除，处理入口保留在着色器／视频滤镜。

- 修改input.conf、README、模式说明与既有静态／菜单回归要求，没有修改色彩参数及管理器逻辑。实际原生menu-data检查四项顺序、三项互斥勾选和无重复工具子菜单通过；check-modernization（139 Lua／117 Python）、git diff --check通过。双后端六次启动回归通过；首次即时源参数比较曾失败，增加比较值诊断后重跑未再现，本轮未改源处理参数，暂不推断原因。
- color-mode-results更新菜单结果，保留之前数值等值结论；保留全部既有未提交工作，未提交／推送／发布。


### 2026-10-12 23:16 — 菜单磨砂匹配标准观感

- 用户偏好标准下的菜单噪点；保留标准材质原参数，在 HQ 的 BT.709线性输出校正 ASS 面板、噪点、高光和遮罩。仅 UI 图层，不修改视频色彩目标／精度／线程／核心。
- 新增 uosc/lib/frosted.lua 与工具 test-menu-grain.py；调整 Menu.lua、Curtain.lua、main.lua 和 uosc.conf，默认 menu_frosted_noise=0.05、menu_frosted_match=yes；可设 no 回退。未知／非线性参考保留原材质。
- 中途实际菜单热切换发现标准参考被 HQ过渡输出覆盖；核对当前输出选项与已发布标准设置后修正。D3D11／Vulkan 实际级联菜单均通过往返字节一致和即时匹配检查。
- 72次静态诊断覆盖双后端四种灰背景及本机系统 ICC（实际 SDR ACM/scRGB）。标准16帧640万 RGBA像素逐字节不变；18组无菜单视频比较通过。黑背景 HQ噪点 RMS／标准由3.998降至1.004；亮背景校正后0.859／0.613／0.490，不声称全场景材质精确等值。
- 1728组材质边界有效，缓存微基准1.070µs／对。全脚本双后端六启动模式记忆／源参数／缩放／外部覆盖回归通过；check-modernization（基线0c9ca8e）140Lua／118Python与保护项通过。
- Vulkan早期完整无菜单帧包含动态页脚，未沿用其整帧相等假设；改为700×400实际视频区域并复核。报告 docs/modernization/菜单磨砂噪点匹配-20261012.md 与 menu-grain-results-20261012.json 保存范围、量化差异及哈希。
- 保留全部此前未提交工作；未提交／推送／发布。OP原速整片零丢帧仍未达成，8K48继续搁置。

- 收尾复核：本轮11文件UTF-8／LF、git diff --check及最新140Lua／118Python检查通过；实际菜单诊断日志无Lua错误，诊断播放器均已关闭。


## 2026-10-12 23:29 — v1.6.1 发布准备

用户明确指定1.6.1、批准发布Gate，并授权发布核验全部完成后关机。完整阅读《发布流程.md》、AGENTS及HandShake；发布流程不修改。沿用01～04结构和安装器0.3.13；01／04重建，02／03需先核验全部输入再按4.1.1复用，否则重建。功能含标准／HQ与加密表、全范围色度修复、启动检测预算／取消回调、AV1解码任务管理、菜单材质与入口整理；不宣称OP原速整片零掉帧。Git fetch＋pull ff-only确认master与origin/master同步，基线0c9ca8e；v1.6.1不存在。工作区此前改动将逐项审阅整理为功能提交，记录与构建／发布结果分阶段提交。完整包覆盖、真实播放、归档门禁、SHA、远端六资产与ModelScope匿名直链核验后才执行关机。私包本次不另行生成，现有私包不上传。

### 2026-10-12 23:41 — v1.6.1 前置核验

- 3.1 Git fetch／pull ff-only通过，无远端新改动；功能改动已审阅，按功能／构建／结果顺序提交。
- 3.2 用户本轮明确批准发布Gate，沿用既定包结构与入口；核心SHA172beb5f27cf8cbd663683380857d92103eea496b221a69de025a9dc8f828279与1.6.0相同。
- 3.3 STATUS／进度／版本记录已建立1.6.1准备记录，README已覆盖功能；发布流程不改。
- 3.4 140Lua／118Python语法及保护检查、范围所有权／解码任务生命周期、git diff --check通过。D3D11完整SDR／PQ／HLG实际播放正常。Vulkan初测无配置也出现GetPhysicalDeviceSurfaceCapabilities2KHR初始化错误；随后同媒体基线1.6.0与候选均正常、日志无error，重跑最终六组真实播放以检查环境恢复，不把音频进度当视频成功。
- 4.1.1 02的10473文件／4603603173bytes逐一与旧归档解压内容比SHA，全部相同且无新增输入；03为5121文件／4714825519bytes、最新2025-04-13，与旧版记录相同。拟原样复用1.6.0，README保留02=1.6.0、03=1.5.7；来源与新名分别7z t／SHA核验。安装器源码无改动，沿用0.3.13。临时维护SDK仅安装到tmp，不改变公开Python运行时。

### 2026-10-12 23:54 — 发布故障排查与严格回归

用户追加要求有bug先解决，禁止发布有已知问题版本，故暂停标签与上传。用户确认测试期间切换了远程连接／显示设置；失败日志报告1920×1080，后续系统实际主屏2736×988，ACM状态同时改变。Vulkan无配置也曾初始化失败；状态稳定后1.6.0与候选基线都正常、无error，不能把此前音频时钟前进当视频成功。没有擅自改核心或视频精度来掩盖初始化异常。

新增tools/test-release-playback.py修正诊断：实际VO及video-out-params存在、非暂停／非定位且连续时钟前进才通过，不再用起播后固定一秒阈值。完整配置双后端SDR／PQ／HLG六次独立启动、标准→HQ→标准、窗口大小改变和暂停恢复均通过、日志无error；追加Vulkan六次独立冷启动复核当前稳定显示环境。依据真实通过记录继续本地构建，上传仍须实际包验证和全部Gate通过。


## 2026-10-13 00:04 — v1.6.1 构建核验全部通过

- 3.1 前置Git同步、清单审阅完成；功能提交12b5dcc、发布诊断修正83c38b6已本地提交，构建记录待提交推送。
- 3.2 用户Gate批准有效，未改发布流程／包结构／核心／运行时。用户“禁止发布已知问题”优先：显示切换异常已核对、诊断误判已修正，稳定环境无发布阻断错误后才继续。
- 3.3 STATUS／中文进度／版本记录／README同步；日期跨日2026-10-13。
- 3.4 源配置与实际包双后端各6组SDR／PQ／HLG真实播放及模式往返／窗口变化／暂停恢复无error，Vulkan6独立冷启动无error；语法及UTF8／LF／diff门禁收尾复核。
- 4 01／04由既有入口重建；02／03按4.1.1从1.6.0逐字节复用，来源／新名分别7z t及SHA核验。安装器源码无改动，0.3.13同SHA候选实际启动有效窗口通过。
- 5 四归档7z t通过、6附件SHA齐全且<2GiB；01=1311文件／430547890bytes，02=10474／4603603770，03=5122／4714826233，04=266／10891839。实际合并1415个配置／资源逐字节覆盖；所有新模块和核心／FFmpeg／Python／VS运行时完整。
- 5 公开归档无根backup／trash／tmp／build／release／缓存／日志／Lossless／LSFG；portable开发backup保留。01含素材／ffmpeg／纯1.6.1标记，04排除素材／字体／授权／版本标记／个人窗口状态；本地标记同字节。私包本次不生成，私包检查为不适用，绝不上传既有私包。
- 6～8 计划提交构建记录、v1.6.1标签，先草稿上传六白名单资产并核对后转正式；再同步ModelScope及匿名直链核验、结果提交、清洁Git收尾，最后依用户授权关机。
- 证据release-build-results-v1.6.1.json；本地release保留产物，build暂存目录核对绝对路径后安全移入根backup归档。


## 2026-10-13 00:28 — v1.6.1正式发布与镜像核验完成

- 第6节：功能12b5dcc、诊断83c38b6、构建012d5f3均推送；v1.6.1远端tag与本地构建提交完全一致。
- 第7节：先草稿上传六白名单附件，再按发布ID核对所有大小和SHA，转正式／latest；无重复资产、无私包。Note只有本次更新逐行新增／更改，采样密度表述已明确。
- 第7.1节：ModelScope六同名附件同步完成，匿名HEAD均200／Content-Length一致。新SDK显式GitToken不适用于会话认证，改为沿用有效缓存登录会话后通过；草稿按tag的404改用发布ID读取，没有豁免这些失败核验。维护SDK和临时驱动不进公开Python／仓库，凭据未输出或保存到记录。
- 第8节：build已安全移入根backup归档，release与installer publish保留；私包不上传。版本记录、中文进度、STATUS及release-publish-results-v1.6.1.json更新，结果提交推送后核验清洁Git。
- 用户要求“有bug先解决”已执行：环境切换及诊断误判核对完成；当前源配置和实际包检查无发布阻断错误。源码／配置各双后端6组＋Vulkan6冷启动、真实视频与恢复验证通过；140Lua／119Python与UTF8／LF／diff保护检查通过。
- 用户授权发布核验完关机：仅在镜像、远端资产、Git推送与清洁工作树最终检查全部通过后启动延迟正常关机，不使用强制关闭参数。OP原速整片零掉帧未达成仍保留原结论，8K48继续搁置。

## 2026-10-13 本轮功能与审计日志

### 2026-10-13 09:42

读取 HandShake 技能并检查项目配置、脚本、运行进程、原始日志；没有已有项目记录。官方手册核对 force-window=immediate 行为。复制原始日志，建立独立 config 和 2 秒退出脚本，运行三组诊断。首轮 --no-config 导致 ~~ 路径不解析、未读到保存偏好，因此作废；改为明确 --config-dir 和独立 mpv.conf 后重新运行，最终 results.json 为有效对照。结论及建议见排查报告；没有启动仍存活的诊断 mpv，没有应用正式修复。

### 2026-10-13 09:55

用户授权修复。读取既有 STATUS 与配置、脚本，核对官方 mpv 初始化流程后应用上述四个文件的修改；保留原文件 UTF-8 BOM 状态及换行。独立验证旧记录迁移与新记录一次恢复、标准／HQ 媒体；再用独立可写配置及指向正式资源的目录联接验证完整配置的启动页和媒体。所有诊断进程退出，正式历史、偏好、IPC 未用于测试。完整配置测得原保存矩形／客户区／DPI 一致，将实际边框偏移补入正式状态以消除首次迁移的位置调整。结果、差异和中文报告已保存，无新版本发布。

### 2026-10-13 10:00

用户询问起播时间代价。用原版备份与修复版完整配置对同一视频交替两轮计时，统一 HQ／起点／日志级别，首帧实测更早，窗口提前反馈可能变晚。四次正常退出、日志无 error/fatal。保存 timing-results.json 和日志，补充中文报告及进度；正式配置未再修改。

### 2026-10-13 10:18

用户要求进一步加速，明确选择保留画质和功能、接受较小提速。检查起播日志确认多个 OSD 库重复加载约 61 MiB 字体，以及文件浏览器同步 fsutil 盘符查询。独立试验缩小字体目录并原生枚举盘符；总首帧受 GPU 初始化波动影响，未观察到稳定整体收益，但字体准备开销下降约 0.1 秒。另试验提前预设输出并 force-window=immediate，首帧不稳定变快，未应用。最终仅应用上述字体／盘符减负，原文件备份，Lua 语法、盘符等价、正常退出、一次窗口初始化验证通过；截图查看中英数字字幕和顶部图标，字幕完整字体加载保持。已写中文报告、字体清单及源码差异，没有版本发布。

### 2026-10-13 10:39

用户反馈远控虚拟显卡混入整机 GPU 占用且 LUID 不直观。检查本机 DXGI 和驱动身份，确认间接显示设备可能同名 AMD Radeon，因此用设备标志过滤，新增原生身份模块与进程／整机统一聚合。用户进一步要求只显示名称，已去掉显卡类别，不依赖型号匹配。实际原生、兼容采样都只保留实体显卡；补齐采样后立即刷新及兼容结果发布，面板关闭后停止采样。完整配置截图已检查，进程正常退出、无日志错误，备份和报告已保存。没有版本发布。

### 2026-10-13 11:03

用户担心信息面板纵向空间随参数增加而溢出，明确选择尽量同屏、自动缩小字号。采用完整 ASS 内容边界测量，统一缩放覆盖层并缓存布局；内容能容纳时保持原字号，恢复内容后恢复原比例，同时监听窗口宽度和高度。原有数据、分页和采样逻辑保持。独立完整配置验证普通内容、额外 50 行、小窗口及恢复；诊断脚本两处状态读取问题已修正，最终结果和截图通过。脚本原件备份，UTF-8 和换行保留，所有测试进程退出。未发布新版本，当前目录无 Git。

### 2026-10-13 11:12

用户截图澄清希望压紧 CPU／GPU 区域，释放纵向空间以增大整体字号。合并 CPU 与 GPU 口径标题，使用既有实际边界测量缓存按可容纳宽度并排显卡，保持完整名称、顺序及百分比口径；宽窗口四行变两行，窄窗口自动拆行。stats.conf 字号改 24，自动缩放保留。完整配置宽／窄窗口截图检查、数据及关闭状态验证通过，原文件编码／换行保留，备份和差异已记录。测试进程全部退出，当前目录无 Git，未发布新版本。

### 2026-10-13 14:41

用户要求拉取远端并检查打包脚本与发布流程是否匹配。采用项目内独立浅克隆，完整读取远端 AGENTS、发布流程和六脚本，避免覆盖本地未入库修复。Git 目录补展网络卡住后停止，清理遗留锁的动作被自动审批拒绝，转为 GitHub API 按提交读取必要安装器／配置源码；远端 STATUS 超时未取回。完成包边界、顺序、标记、分卷、清理、私包安装器、README 和本轮变更覆盖对照；语法与编码样本验证，结果及逐条门禁状态见报告。未修改发布流程或构建脚本，未正式打包／定号／推送／上传。未来脚本或包边界修正按流程 3.2 由所有者决定。

## 2026-10-13 15:05 — 用户授权同步今日源码，供换机发布

仅整理今日源码、可复现字体准备清单与交接记录，不定号／打包／上传 Release。远端旧进度历史完整保留；个人窗口状态和研究目录不入提交。认证已确认，功能文件与当前远端基线核对，完成本地校验后推送 master。

## 2026-10-13 15:23 — 今日源码上传与换机交接完成

- 用户明确授权上传今日修改，功能提交 `6ab81a6af7bfe61e235745faba918aa7fea7bee7` 已推送到 master；git ls-remote 和 GitHub commit API 均确认。
- 14 个文件；八个功能文件（七个既有文件＋新模块）、字体准备脚本／清单、两份交接／审计文档、STATUS／工作进度。远端历史保留，不混入个人窗口状态、研究目录、运行时或字体副本。
- Lua 语法、字体生成＋精确哈希校验、PowerShell 解析、UTF-8／提交范围及 git diff --check 通过；原始功能验证见交接文档。
- 独立同步克隆 master 与 origin/master 同步，代码提交后的工作树干净；本条收尾记录另作 docs 提交。旧审计克隆的锁未清理，使用新独立克隆完成同步。
- 换机先同步源码、准备完整原运行库，再运行 tools/prepare-osd-fonts.ps1；当前正式版本仍为 v1.6.1，发布前按原流程处理审计事项并由用户定号。

## 2026-10-13 17:36 — 本机拉取今日远端更新与基础复核

- 用户要求拉取并查看今日远端更新；读取 AGENTS、CLAUDE、HandShake 及 STATUS，INDEX 不存在。拉取前工作树干净，fetch 后以 pull --ff-only 快进 cdc90c9→cc67ad9；功能 6ab81a6、交接 cc67ad9，共 14 文件。
- 已查看全部功能差异及两份发布准备报告；包括黑闪／窗口状态一次恢复、OSD 精简字体与原生盘符、实体 GPU 身份及本进程／整机采样、统计面板自动缩放与紧凑排列。
- 执行 tools/prepare-osd-fonts.ps1 与 -VerifyOnly，全部七个源／目标字体 SHA-256 通过；字体为忽略的本地副本。
- check-modernization.py --options-baseline-ref=cdc90c9 通过 141 Lua／119 Python、Shader 引用、既有统计证据、用户选项逐字节保留及徽标资源检查；既有统计结果检查不视为本轮重新性能测量。GPU 原生身份实查保留 RX 6600，排除软件及同名虚拟设备。
- 双后端完整隔离配置 SDR 实播、stats 实际 GPU 采样／布局、700×450 窄窗适配、关闭采样、HQ→标准往返与正常退出通过，日志无 error/fatal/Lua error。结果 tmp/modernization/remote-sync-20261013-results.json，个人历史及偏好未用于测试。未复测 HDR／多屏黑闪，也未量化起播速度。
- git diff --check cdc90c9..HEAD 通过。核心／运行时未升级，版本仍 v1.6.1，未打包／发布／创建标签或提交推送。本轮两份交接记录待提交，分支提交差异 0/0；发布审计事项沿用原文，后续发布前仍需处理，不自动改发布流程。

## 2026-10-13 17:58 — 修复本机 ACM 起播闪烁与窗口退后台

- 用户报告起播闪一下后到后台播放，授权本机修复；保留本轮此前两份未提交交接记录。原正式日志确认 HQ 先 sRGB、后 ACM 撤轨重建；完整隔离配置＋自有遮挡窗口基线复现 2 个窗口、最终位于遮挡后面。
- 修改 display-color-native.lua、color-target.lua、window-foreground.lua，新增 tools/test-startup-acm-window.py 及专项报告；UTF-8 无 BOM／LF 不变。窗口前只读预查目标屏，预加载时再次确认；实际 HWND 通知空档同步查证；仅主动起播两秒内补抬升重建窗口。原 user ontop=no、HQ 及个人历史偏好保持。
- 初次启动页补测发现三次上下文初始化，定位 HWND／显示信息通知空档误判 ACM 关闭；增加同步确认后最终两 API 启动页→媒体各一窗口。未将失败检查计作通过。
- 冷启动双后端×标准／HQ、重复 D3D11 HQ、实际用户 AV1、仅前台补丁强制旧色彩重建、最终冷启动及双后端启动页→媒体通过。最终 1 窗口／1 上下文，位于遮挡之前；旧版最终 video-target-params 与最终修复全字段一致，FP16/scRGB 保留，不冒称像素全验收。
- test-window-foreground：重新打开／最小化／置顶偏好／暂停及自动切集不抬升通过；test-color-pipeline-modes 双后端六次启动通过；test-release-playback 双后端 SDR／PQ／HLG 六组实际播放、模式往返／窗口改变／暂停恢复通过。无诊断 error/fatal/Lua error，进程正常退出。
- check-modernization --options-baseline-ref=cc67ad9 通过141 Lua／120 Python、引用及素材／原用户选项；既有统计证据不作新性能测量。git diff --check 及改动UTF8／LF通过。
- 证据 tmp/modernization/startup-acm-20261013/，回退文件及原日志 backup/startup-acm-flicker-20261013/，均忽略、不进包。报告 docs/modernization/ACM起播闪烁与后台窗口修复-20261013.md 说明命令、来源、失败修正和边界。未实测HDR桌面／多屏／所有远控驱动，未测起播速度；原日志另有Python Scripts .exe误加载，已独立记TODO。
- Git master与origin/master仍cc67ad9、0/0；本轮3活动Lua＋新工具／报告＋两份交接记录待提交。核心／运行时／发布流程／版本不改，未推送／打包／发布。下次启动生效；跨设备前建议审阅提交本轮修复。

## 2026-10-13 18:36 — OSD 字号自动缩放持久化菜单开关

- 用户要求在其它菜单加入详细信息面板字号自动缩放的持久化开关；明确指定菜单名称“OSD字号自动缩放”，禁止改动 I 键绑定。已保留全部此前未提交 ACM 修复及交接记录。Git pull --ff-only 为 Already up to date，master／origin 均 cc67ad9。
- 修改 stats.lua、stats.conf、input.conf；菜单“其它 > OSD字号自动缩放”直接切换现有 auto_fit，默认 yes。菜单勾选同步 user-data/stats/auto-fit；保存成功后立即刷新可见面板，保存失败报错并保持运行选择。只替换 stats.conf 中该键，保留其它选项／注释／原 UTF-8 BOM 与换行；关闭后 canvas_height=288，不按内容额外缩小，原 mpv 基础字号缩放方式保留。
- 双后端各三次完整隔离启动：开启→关闭→重启保持关闭→开启→重启保持开启。实际原生菜单勾选、命令、I 键打开／关闭面板、可见面板即时刷新与配置持久化通过。500×280 窗口缩放从0.7875切至1，再切回0.7875；除 auto_fit 的其它 stats.conf 字节均保持。原 i／I 绑定与修改前备份逐字节相同。
- 首轮验证误把包含 #menu 注释的菜单 cmd 当作纯命令，断言失败；解析注释后完整重跑通过，未改 I 键或实际菜单执行逻辑来绕过检查。两张实际窗口截图已查看，固定字号更大，自动模式缩小以容纳面板。
- 结果 tmp/modernization/stats-autofit-menu-20261013/results.json，截图 fixed-size.png／auto-fit.png，修改前备份 backup/stats-autofit-menu-20261013/。所有诊断进程正常退出、日志无error/fatal/Lua error；个人配置与历史仅在隔离副本切换。
- check-modernization --options-baseline-ref=cc67ad9 通过141 Lua／120 Python及引用／素材／用户选项检查；三个功能文件UTF-8无BOM／LF与git diff --check通过。未扩大其它功能测试，未改版本／核心／发布流程，未提交／推送／发布。当前分支0/0，工作树有此前与本轮改动；切换设备前建议审阅提交。重新启动mpv可见新菜单，菜单切换即时生效。


## 2026-10-13 18:53 — v1.6.2 发布前置核验（进行中）

- 3.1：status及fetch通过，master／origin均cc67ad9；v1.6.2标签尚不存在；既有改动逐项审阅，计划功能→构建记录→发布结果提交。
- 3.2：用户本轮明确批准Gate。沿用01～04包结构／编号／顺序及核心／运行时。改动包括字体依赖说明、01无BOM写法、04生成文件清理及活动脚本加载入口；批准适用于本轮所需修复，不自行修改发布流程。
- 3.3：版本记录新增1.6.2准备并完整保留1.6.1历史；README明确01字体／授权边界和升级路径，私包只合并01／02／04；ReleaseNote只逐行新增／更改，不放结构化安装信息。
- 3.4：142Lua／120Python与保护项通过；新加载入口完整配置ACM实播仍单窗口且位于前台。字体七SHA已校验；完整功能和实际包验证待完成。
- 审计处理：03本次预计原样复用且旧归档1.476GB，小于限制，不触发未来自动分卷缺口；私包本次不生成，缺安装器私包问题不适用。独立构建暂存目录按绝对路径检查后归档；运行时必需输入和全部配置覆盖需实际验证。不将这些未来脚本问题写成通用修复已完成。
- 已查明根Scripts的EXE误加载来自mpv扫描全部配置搜索路径；新增只发现活动配置脚本的入口，保留Lua／JS／DLL与脚本包及用户后续新增脚本。不移动Python运行库，后续用实际包无config-dir普通启动验证。
- 前置补验：双后端SDR／PQ／HLG六组完整源配置实播、标准→HQ→标准、窗口变更与暂停恢复全部通过，日志无error／fatal；六个构建脚本AST、142Lua／120Python、七个字体SHA和diff检查通过。

## 2026-10-13 19:04 — v1.6.2 构建门禁完成／待发布

- 第3.1～3.4节已通过，功能提交 f87d24f；Gate已批准，master暂领先origin一个提交，待构建记录提交和精确标签推送。
- 第4.1／4.1.1／5节：- 01／04 已重建；02／03 原样复用 v1.6.1，所有输入集合和 SHA、数量／字节／最新修改时间未变。02 内 README 保留 v1.6.0，03 内 README 保留 v1.5.7。
- 来源及候选四归档完整性全部通过，六个附件均小于 2GiB；安装器 0.3.13 沿用相同 SHA，实际显示应用窗口并正常退出。
- 实际 01→02→04 合并包逐字节覆盖 1424 项配置／资源，七个 OSD 字体及核心／运行时齐全；01 与本地版本标记精确为 1.6.2，04 排除标记／字体／授权／Logo 及个人窗口状态。
- 包门禁无根 backup／trash／缓存／日志／编译产物／Lossless／LSFG；开发级配置备份按既定规则保留。本次不生成私包，既有私包不上传。
- 源及包各六组双后端 SDR／PQ／HLG 实播、模式往返、窗口变更和暂停恢复通过；普通启动不指定 config-dir，全部活动脚本加载，无 Python EXE 误加载或 error／fatal。双后端各两次启动验证 I 面板、字号切换及重启记忆，仅一个 GPU 上下文，无起播撤轨。
- 142 Lua／120 Python、六个构建脚本 AST、UTF-8／LF及 diff 检查通过；原 i／I 绑定保持。HDR 桌面／多屏等既有未实测边界继续保留。
- 构建报告：docs/modernization/release-build-results-v1.6.2.json；原始验收位于 tmp/release-v1.6.2，不进包。

| 资产 | 字节 | SHA-256 |
|---|---:|---|
| 01-mpv-base-v1.6.2.7z | 136911296 | `53044805017293d2de50f655cbebed75cf8ec29e82bf1d7e6b3f651025825004` |
| 02-mpv-extras-v1.6.2.7z.001 | 1992294400 | `ff2d0b0c3e70253aa23a9996f5c65602091100f472a3a79797388f3c3ded08f5` |
| 02-mpv-extras-v1.6.2.7z.002 | 830172768 | `8b3a5cb602e725155e082f8323e6a78721dfc765d66a64569e3da1680246b3f9` |
| 03-mpv-fasterwhisper-addon-v1.6.2.7z | 1476001942 | `e139fb897c53b1610b62cd6a4c6a0e57c8d2544225005f720ec43fd1f927e2b2` |
| 04-mpv-config-v1.6.2.7z | 5368071 | `fddee3ceb7c173464ec7004b961e1896f979de95f0d2ab547748921ca5abf33d` |
| VantaInstaller-win-x64-v0.3.13.exe | 69740725 | `f7a37b450d9cc7725497fc0238ad089719b0f13404a2b10db8fb5df07163453a` |

- 独立构建暂存目录已按核验绝对路径移至根backup，build不存在；release及安装器publish产物保留。
- 第6～8节待执行：构建记录提交、v1.6.2标签及master同步、六白名单附件远端SHA、转正式Latest、ModelScope六附件匿名直链、结果提交及干净工作树。

## 2026-10-13 19:19 — v1.6.2 正式发布／镜像与收尾

- 第6节：功能f87d24f→构建c498aef；annotated v1.6.2及master已精确推送，远端标签对象／剥离提交一致，不推无关标签。
- 第7节：六白名单附件先传草稿，远端名称／数量／大小／SHA与本地全部匹配后转正式Latest；ReleaseNote与本地逐字一致，仅逐行新增／更改，无重复安装器或私包。链接 https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.6.2。
- 第7.1节：ModelScope v1.6.2/ 六附件完成，逐项匿名HEAD重定向后HTTP200及Content-Length匹配；未输出SDK凭据或签名地址，未上传整个release目录。
- 第8节：构建目录经绝对路径核验移入backup/release-v1.6.2-build-staging，build不存在；release保留四包／02两卷／安装器及SHA清单，VantaInstaller/publish保留。版本记录／工作进度／结果JSON已更新。
- master同步／干净工作树及远端Latest的最终校验另存tmp/release-v1.6.2/final-git-check.json；当前正式版本标记精确1.6.2。当前请求未要求关机，未沿用上轮关机操作。

## 2026-10-13 19:26 — 补打 v1.6.2 个人私包及发布顺序纠正（进行中）

- 用户指出漏打个人私包，并要求今后先打分包及私包后开始上传。本轮直接补打已发布01→02→04，保留Faster-Whisper占位与安装器0.3.13；不上传私包，不重传正式资产，不移动v1.6.2标签。
- Git pull --ff-only已同步，master／origin均27647c8、工作树原干净；已读AGENTS、发布流程和HandShake。原发布流程保持，用户新偏好是额外必做要求，不能再以未单独指定私包为由跳过。
- AGENTS固化默认分包＋私包全部构建／验收后再上传，README发布入口使用-IncludePrivate，保留公开分包独立构建用途。未修改构建参数／包结构／运行时或I键绑定。
- 构建暂存绝对路径已检查在根build内，且1.6.2私包及暂存先前不存在；正在运行build-full-private。完成后核验完整性、安装器SHA、版本标记、全部并集和占位目录，归档暂存并更新结果记录。

## 2026-10-13 19:35 — v1.6.2 私包补齐／顺序要求落地

- `release/mpv-full-private-v1.6.2.7z`构建和7z t通过，3038086699字节，SHA256 e2396d395677d8061bef438fc85ed27ba4d2e9a002a8cdbc6c8c8adcb7576947；校验清单release/SHA256SUMS-private-v1.6.2.txt。
- 01→02→04完整并集11795项大小／CRC一致，无根备份／缓存／日志／调试或专有文件；新增安装器及两份私包说明。Faster-Whisper仅占位，未合并03运行时；空files目录已加入私包和build-full-private，首次启动不再抢建。
- 首轮全新解压实播暴露SimpleBookmark并发创建files目录的旧竞争，日志报目录已存在；失败夹具归档backup/private-first-start-failure-v1.6.2。私包入口预建空files，不携带任何个人历史；当前候选仅更新空目录元数据，文件内容与公开包并集不变，完整重测通过。发布流程及公开分包保持；公开分包全新安装的目录竞争留待后续修复，不把预建files的早期隔离验收当作该边界已覆盖。
- 实际解压版本标记1.6.2、安装器SHA、七字体及六核心运行时SHA通过；D3D11普通启动持续播放、I键打开关闭统计面板通过，日志无error／fatal。
- 构建暂存经绝对路径核验归档至backup/release-v1.6.2-private-staging，根build清空；release与publish保留产物。本轮仅补本地私包，不上传／不替换公开资产，不改发布标签或发布流程原件。
- 用户持久要求已写入AGENTS和README：默认分包＋私包全部构建验收成功后，才开始任何GitHub／ModelScope上传；沿用02／03也须先补私包。除用户当轮明确取消，agent不得自行跳过。
- 本轮偏好说明和补打结果提交后推送master，最终同步／干净工作树检查另存tmp/release-v1.6.2/private-final-git-check.json。

## 2026-10-13 20:35 — 项目归档清理完成

- 用户授权归档和清理213GB项目，把可删除缓存移至根trash由用户随后整体删除；本轮没有永久删除。HandShake／根AGENTS／目录架构已核对，git pull --ff-only同步于b90b87e，起始工作树干净，无mpv／VSPipe或安装器测试进程运行。
- 初始盘点213.25GiB、846495文件，无扫描错误或重解析点；tmp 176.80GiB，其中522份isolated副本138.64GiB。保留数据范围及原文件完整盘点在backup/project-cleanup-20261013-200903。
- 先归档92446个文本配置／诊断文件（2.526GiB输入→16.85MiB），7z t和集合相同通过，SHA 201f1dc3cac54a3fd8ff0bb695e762b5795e8f30ad5506e11234a440f256fb95；不把纯资源副本当成用户数据，不公开上传含个人日志的归档。
- 原路径和最终目标逐项检查在工作区及指定trash／backup内，拒绝跟踪文件、重解析点、已有目标覆盖；全程PowerShell LiteralPath同盘搬移，未组合跨shell删除／移动。864项无失败，本轮trash 181.72GiB；旧v1.5.7六包6.89GiB归档保留。
- 827045个非Git内部原文件逐项大小／mtime／源目标映射通过，784323个原有文件搬移；2031个配置／关键运行库／当前私包／用户历史与进度SHA不变。mpv --version、VS原生模块导入、diff检查通过，不冒称重跑GUI全功能实播。
- 保留portable_config/files、cache/watch_later、window_state.conf、settings.xml、当前01～04和1.6.2私包、运行库／模型、原始素材／数值读回、研究源码／依赖、ModelScope deps和VantaInstaller/publish。旧1.6.0 03包仅在与当前包SHA相同后移入trash。清理installer bin／obj、pycache、GPU Shader／ICC计算缓存。
- 完整盘点原文压缩为inventory.json.gz／file-inventory.json.gz，往返SHA相同；原文缓存移入trash，详细move-manifest、verification及说明留在trash外backup。trash总量约181.94GiB；同盘移动不立即释放，用户删除整个trash后项目预计31.49GiB（逻辑大小）。
- 历史报告原tmp路径需按清单映射，trash删除后测试／解压副本从保留分包或工具重建；只读诊断配置可由测试配置与诊断记录.7z提取。后续阶段回归收尾及时移除isolated／包验收副本，防止再堆积。
- 本轮仅本地记录变动：docs/项目架构.md、docs/项目清理-20261013.md、STATUS及工作进度；版本／发布流程／活动代码未改，未提交／推送。切换设备前建议提交清理记录。

## 2026-10-17 12:15 — 本地时间轴精确跳转延迟优化

- 已读根 AGENTS、HandShake、STATUS；INDEX 不存在。`git pull --ff-only` 显示已同步，master／origin/master 无分歧；起始存在上轮清理记录四文件改动，全部保留。
- 时间轴点击和松手均走 `absolute+exact`，拖动中已有关键帧定位。原 `hr-seek-framedrop=no` 要求处理目标前中间帧；官方默认 yes。未将普通点击改成关键帧跳转，未减少画质、调整线程或缓存。
- 最近原始播放日志四次杜比实片点击约90～180ms，无缓存等待。隔离完整配置复测杜比片段开关无稳定收益；1080p 长 GOP 合成片三轮中位162→93ms，不能代替用户片源结论。
- 用户随后指定下载目录中的 Happy Halloween 4K UHD MP4。FFmpeg 读取为3840×2160、60fps、8bit HEVC Main＋AAC，时长244.57秒，约30.7Mbps。用实际完整配置副本、D3D11VA硬解、960×540窗口、WASAPI静音，每组三轮交替顺序，五个前后向目标15.3／68.4／125.6／183.2／221.7秒。
- 以核心 `playback-restart` 事件计时，排除只读到目标属性的竞态；旧设置15次中位0.598437秒、最大1.363420秒，新设置15次中位0.319573秒、最大0.690271秒，全部落点误差0，无paused-for-cache。跳转后音频和视频继续前进，AV同步观测绝对值≤0.000019秒；该短测不替代长期同步验收。
- 生产仅修改 `portable_config/mpv.conf` 默认 `hr-seek-framedrop=yes` 并补中文说明。Ctrl+Y及原菜单仍可关闭，供增帧／改时间戳滤镜出现精确定位问题时回退。SVP＋HEVC10／AAC小样两组各三次跳转／恢复通过，未宣称覆盖RIFE、所有滤镜或全部片源。
- 修改后刷新隔离配置、不传该选项覆盖值，确认实际默认true；五次跳转中位0.317504秒、最大0.685917秒，落点准确，日志无error／fatal／Lua error。对照数据及方法保存 `docs/modernization/seek-latency-20261017.json`，原始脚本／结果在 `tmp/seek-20261017`，日志在 `tmp/modernization/validation/seek-20261017-*`。
- UTF-8／LF及 `git diff --check` 验证；沿用Git对历史记录的LF→CRLF提示，不改全局Git配置。测试使用独立配置副本，未覆盖用户播放历史／窗口／持久化偏好；递归清理命令被执行策略拦截后改为将副本移入根trash保留可恢复性，结果与小型测试素材仍留tmp。
- 当前版本仍v1.6.2；不打包、不发布、不改发布流程，不自动提交／推送。工作区保留上轮清理记录并新增本轮mpv.conf、结果JSON及HandShake记录，建议验证体验后提交。

## 2026-10-17 12:30 — 缩放算法与色彩／播放性能菜单分工

- 用户指出“其它 > 播放性能”与“画面”重复。`git pull --ff-only`已同步，保留前轮本地跳转优化及原有清理记录。核查两个Performance profile算法数值仅cscale=bilinear／spline36不同，原“HQ · 默认／高质量 · 色度与线性缩小”与“HQ 高色准”是不同功能，命名却容易混淆。
- `input.conf`将上述两项移至“画面 > 缩放算法 > 默认／精细色度”，每个命令仅一个入口，新增当前档位勾选。“画面 > 色彩”继续处理标准／HQ高色准／系统ICC；“其它 > 播放性能”仅保留D3D11VA零复制、精确跳转跳过中间帧，Ctrl+Y保持。
- `quality.lua`与`quality_status.lua`同步OSD、当前启用项、色彩与播放详情及错误提示为“缩放算法：默认／精细色度”。脚本消息名、Performance profile数值、保存文件与performance键不改，保留旧偏好兼容。
- 更新`tools/validate-quality-menu.py`原有菜单文字断言；本轮只运行针对本次改动的真实菜单回归，未重跑其中全部超分／Shader广覆盖流程。
- `python tmp/menu-layout-20261017.py`通过：隔离完整配置、真实mpv菜单树、两个缩放档路径唯一、性能菜单仅两项、spline36↔bilinear切换、互斥勾选；色彩模式／目标TRC与prim／VF／Shader／hr-seek-framedrop完全保持；两个详情视图都使用新用语，最终日志无error／fatal／Lua error。测试使用软解，避免菜单验证被旧H26410夹具的自动硬解探测报错干扰；不把该边界写成硬解修复。
- 两个Lua文件语法、Python AST、修改文件UTF-8／LF与`git diff --check`验证；原始结果在`tmp/menu-layout-20261017/results.json`，日志在`tmp/modernization/validation/menu-layout-20261017.log`，隔离副本移至根trash避免重复堆积。
- 新增本轮改动为input.conf、quality.lua、quality_status.lua、现有菜单回归断言及HandShake记录。版本仍1.6.2，未提交／推送／发布；切换设备前建议将已确认的功能与记录一并提交。

## 2026-10-17 12:33 — 色度重建归入色彩子菜单

- 用户指出“缩放算法”仍会与Lanczos等采样算法混淆，明确要求放入色彩下一级。最终路径调整为“画面 > 色彩 > 色度重建 > 默认／精细色度”；同步quality.lua、quality_status.lua的OSD、状态详情和错误提示，沿用原消息、profile、算法参数和持久化键。
- 更新现有菜单断言，要求存在色度重建且没有独立缩放算法。针对新路径运行真实隔离菜单回归`python -X utf8 tmp/menu-color-20261017.py`通过：两个入口唯一、四层路径、双向切换与勾选正确，色彩模式／VF／Shader／跳转选项不变，两种状态详情使用新名称，最终日志无error／fatal。
- 两Lua语法、Python AST及diff检查通过，文件继续使用UTF-8／LF。结果`tmp/menu-color-20261017/results.json`，日志`tmp/modernization/validation/menu-color-20261017.log`；隔离副本移至根trash。保留既有未提交改动，未发布／推送。

## 2026-10-17 12:43 — 旧ICC开关发白与小窗菜单溢出提示

- 用户询问截图中的自动ICC／非线性色彩转换开关是否仍有价值，并指出小窗右键菜单底部选项被吞；随后补充自动ICC开启后偏白。已核查真实脚本、预设及官方ICC／sigmoid文档。
- 原portable_config/files/mpv.log记录43.633秒：HQ、sdr-acm、Windows advanced_active=true／mode=wcg、系统通用sRGB描述文件；直接打开icc-profile-auto后，管理器标记“外部覆盖”，target-trc仍scrgb、D3D11交换链rgba16f／linear，但actual_target.gamma变为srgb。48.956秒再次关闭后actual gamma恢复scrgb。该混用可解释用户的亮度抬高，不泛称所有ICC都会发白，不将通用sRGB描述文件当屏幕校准。
- input.conf撤去两个旧菜单入口；Ctrl+I合并到既有“画面 > 色彩 > 系统 ICC”，执行color-select icc事务，避免直接cycle底层选项。ICC功能保留，当前ACM场景交由受管路径处理。sigmoid-upscaling是放大抗振铃，不是通用非线性色彩开关；其默认预设yes保留，不改变画质默认值。
- 640×360实复现根菜单13项只显前9项；旧滚轮能到最后4项，但滚动条平时隐藏，无下方内容提示。Menu.lua对溢出面板常显细滚动条与上下方向标记，交互时加亮；在行内容之后绘制避免被高亮覆盖。on_display改为重算内容尺寸，以适配窗口高度变化时行高和字体密度。
- 实际隔离完整配置回归：根菜单13项、画面子菜单15项滚轮上下往返，最终“退出程序／色彩调整”均可见；根菜单贴近底边仍完整处于窗口内。640×360行高34，1600×900行高40且全部内容不溢出，480×270恢复34且视口完整。逐张检查root-top-after及picture-bottom-after截图，滚动提示可见、底部完整行可达；极小窗仍需滚轮，不宣称能同时展示全部菜单。
- 真实keypress Ctrl+I确认requested=icc、状态非外部覆盖，当前ACM路径icc-profile-auto=false、output-csp=linear、actual gamma=scrgb。测试日志无error／fatal／Lua error；非物理屏幕校色，也未重跑全部HDR／其他平台ICC路线。
- 更新现有菜单回归断言，要求两个旧标签和直接cycle命令消失；针对回归脚本`tmp/menu-overflow-check.py`通过。Lua语法、Python AST、UTF-8／LF与diff检查通过。证据报告`docs/modernization/menu-legacy-and-overflow-20261017.json`，原始结果及截图`tmp/menu-overflow-20261017`，运行日志`tmp/modernization/validation/menu-overflow-after.log`。
- 隔离副本移至根trash，原用户历史／持久化／窗口偏好不改，所有前轮未提交改动保留。本轮修改input.conf、Menu.lua、现有菜单断言和记录；版本仍1.6.2，未提交／推送／发布。Ctrl+I语义已由旧底层开关统一到系统ICC选择，重启后生效；建议确认体验后提交。

## 2026-10-17 12:47 — v1.6.3 发布准备与逐项检查

- 已完整阅读《发布流程.md》，用户明确确认版本v1.6.3；不修改流程原件。3.2逐项评估：公开包数量／边界／命名／覆盖顺序、构建脚本、核心／运行库、大资源、安装／启动方式、版权边界和分卷均不变，无Gate命中。
- 3.1：master／origin/master均b90b87e，git fetch完成，无远端未合并提交。审阅本轮配置／菜单及上次清理文档变更，后者仅记录归档，不改发布内容；所有改动按功能／构建／结果整理提交，禁止混入未知改动。
- 3.3：新版本准备章节已创建并将1.6.2完整移入历史；工作进度及本状态追加记录。README安装方式／结构不变，无需修改。ReleaseNote仅使用逐行更改／移除条目。
- 3.4：跳转实片、菜单／ICC针对验证已通过；发布前全Lua／Python、构建AST、配置保留与完整配置双后端实播待补齐。
- 4.1／4.1.1：计划01／04重建；02／03从1.6.2归档重新提取并与全部实际输入SHA／集合／数量／字节／mtime对照，无法证明则重建；安装器0.3.13沿用。复用例外允许子包入口，私包build-full-private必做。
- 第5节完整性、SHA、内容门禁、Logo／ffmpeg／版本标记／窗口状态、全功能覆盖、实际包及安装器实启、私包并集及占位目录均待完成；第6～8节提交标签／上传／远端验证／镜像／收尾均未开始。

## 2026-10-17 12:51 — v1.6.3 发布前功能验收通过

- 3.1：上轮清理文档已单独提交5c60cc1；本轮功能、版本标记、记录及两个结果JSON已审阅，接下来创建功能提交，不夹带tmp／缓存或用户状态。
- 3.2：额外解压v1.6.2 Base核对Git忽略输入，304项非配置文件SHA未变。README与旧包差异仅b90b87e中用户已要求的私包先验收后上传说明；不涉及安装方式／包边界，无Gate命中。
- 3.4全部通过：142 Lua、120 Python、六个构建脚本AST、Shader引用、徽标素材完整性、用户选项逐字节保留、发布流程未修改、diff检查。完整源配置D3D11／Vulkan×SDR／HDR10／HLG六组真实视频持续播放、标准→HQ→标准、窗口缩放和暂停恢复均无error／fatal。
- 完整菜单回归七组通过：新色度重建／HQ／滤镜入口、旧ICC及sigmoid开关消失、Shader与VF独立清空、十二Anime4K、VS菜单与换片清理等。前轮小窗菜单／ICC快捷键及用户指定实片跳转证据继续有效，生产代码未再改动。
- 第4／5节输入核验及全部构建验收继续进行，未上传。结果`tmp/release-v1.6.3/preflight.json`、source-playback.json、base-input-audit.json。

## 2026-10-17 13:04 — 用户暂停v1.6.3发布，评估DV信息显示

- 用户在上传前明确叫停并引用Yaozhi V1.0.7内测10.15更新，希望评估杜比视界细分信息。本轮未启动任何上传、推送、打标签或远端Release创建；原发布任务必须保持暂停，不能在评估结束后自行恢复。
- 原任务进展：公开01／04重建，02／03原样复用来源及候选完整性测试通过；实际合并1424项配置逐字节覆盖。源及实际包各六组双后端实播、四轮普通启动／脚本／I键／受管Ctrl+I及字号记忆通过，安装器窗口／退出通过。私包已完成构建3037921776字节，尚未运行verify_private.py，不记成已完整验收。功能提交b451109，清理文档5c60cc1，仅本地，master领先origin两个提交。
- v1.6.3后续发布脚本在tmp/release-v1.6.3：build-results、source-playback、package-playback、ordinary-startup、installer-startup均已保存；record_build／verify_private／publish_github／finalize_github／publish_modelscope尚未执行。版本记录有一条升级说明的本地未提交修订。新增DV范围若落地需先审阅并重建01／04及私包，不得沿用已压缩包冒称包含新功能。
- 评估已核查Yaozhi官方公告与main文件树，未找到该内测实现；核查本机核心对应上游36bf3d529固定源码和本地真实DV片源。当前Lua导出Profile／Level不完整覆盖该封装，内部EL／DOVI帧数据未完整暴露；单独FFmpeg基础流showinfo缺RPU信息不代表片源无RPU。不能按P7或文件名猜MEL／FEL，也不能把片源层结构等同于实际增强层应用。
- 详细报告docs/modernization/DV信息显示评估-20261017.md；只读源码／属性及FFmpeg帧检查证据在tmp/dv-info-20261017。生产代码未因DV评估改变，核心未更换；若后续需要更换核心，须重新按3.2 Gate汇报。
- 本轮仅追加研究与暂停记录，不清理正在评估所需的候选目录，不提交／推送；用户恢复前不继续发布。


## 2026-10-17 13:14 — Yaozhi拉取与DV有限后台读取原型

- 公开仓库固定f4f18cd已拉取为稀疏研究副本；内测功能源码未公开，GitHub内测Release无附件，未执行其二进制。
- 研究原型在首个playback-restart后500ms异步读取最多1MiB，随包FFmpeg流拷贝检查两路／各8包，CRC及NLQ分类；实片8个RPU一致P7 FEL。
- 8次完整隔离配置D3D11启动，基线中位484ms／原型464ms，不宣称加速；后台218–239ms，零decoder/VO丢帧，无缓存等待。7个上游小样、截断／CRC反例、MKV／MP4重封装夹具、SDR／无文件／URL／UNC未知、换片隔离及10ms超时终态通过。
- 已固化DV评估报告及JSON汇总。原型仅tmp，不是生产功能；缓存、正式DV触发筛选、BL/EL关联证据与UI尚待接入。先出画面再补标签可行，但有限读取不能保证全部文件可识别，更不能证明FEL已用于渲染。
- v1.6.3继续按用户要求暂停，原候选未变；不推送、打标签或上传。master仍较origin/master领先2提交，本轮研究报告与既有发布准备记录尚未提交，切换前建议一起核对提交。

## 2026-10-17 13:17 — 按用户最新指令恢复原路线v1.6.3发布

- 用户明确“算了，这个功能意义不大。按原路线发布”，搁置DV细分信息功能，不接入后台探测、缓存或新UI；此前发布暂停解除，版本仍按已确认v1.6.3。
- 已完整重读《发布流程.md》并fetch；远端无新提交，master领先2提交。生产配置和构建入口自功能提交b451109没有变化，不触发3.2 Gate。
- 复核原实际合并候选，1424项应分发配置／资源仍与活动源逐字节一致。原有源／包实播及普通启动证据继续有效，研究原型仅tmp，没有进入包。
- 公开分包已完成构建验收，继续完成同版本私包独立验收，全部通过后才创建标签及上传六项公开资产；个人私包仅本地。

## 2026-10-17 13:18 — v1.6.3 全部构建与验收完成／待上传

- 第3节已通过，功能提交b451109；第4.1／4.1.1及第5节全部通过。复用允许子包入口，实际先构建公开分包和同版本私包并完成验收，没有跳过私包。
- 01／04已重建；02／03全输入集合及SHA证明未变，原样复用v1.6.2。02内README仍为1.6.0，03内README仍为1.5.7；安装器沿用0.3.13。
- 来源／候选全部公开归档及同版本私包7z t通过，六个公开附件均小于2GiB；私包仅本地。
- 公开归档门禁通过：无根backup／trash／缓存／日志／编译产物或Lossless／LSFG；开发级备份保留。01含ffmpeg／Logo／字体及精确1.6.3标记，04排除版本标记／Logo／字体／授权，两包排除个人窗口状态。
- 实际01→02→04合并目录逐字节覆盖1424项配置／资源，核心与运行时一致。完整源及实际包双后端SDR／HDR10／HLG实播、模式往返、窗口变化和暂停恢复通过。
- 普通启动四轮确认全部活动脚本、I键面板及字号记忆、单GPU上下文；安装器可见窗口／退出通过。原用户状态未动。
- 私包包含01／02／04完整并集11795项，大小及CRC一致；安装器SHA相同、版本标记正确、空files目录、Faster-Whisper仅占位，实际普通启动／持续视频／I键通过。
- 全部构建及验收先于任何上传；当前尚未创建远端Release。报告docs/modernization/release-build-results-v1.6.3.json。

| 资产 | 字节 | SHA-256 |
|---|---:|---|
| 01-mpv-base-v1.6.3.7z | 136910541 | `d0016b32b6d7b835baa95c51090edf06142066bd3aed062a559beb53d7ef6bee` |
| 02-mpv-extras-v1.6.3.7z.001 | 1992294400 | `ff2d0b0c3e70253aa23a9996f5c65602091100f472a3a79797388f3c3ded08f5` |
| 02-mpv-extras-v1.6.3.7z.002 | 830172768 | `8b3a5cb602e725155e082f8323e6a78721dfc765d66a64569e3da1680246b3f9` |
| 03-mpv-fasterwhisper-addon-v1.6.3.7z | 1476001942 | `e139fb897c53b1610b62cd6a4c6a0e57c8d2544225005f720ec43fd1f927e2b2` |
| 04-mpv-config-v1.6.3.7z | 5368490 | `6439160f1382a02701cc9a531a06ee3b2097a757efaf45ffbbe55aeb9b19aa4a` |
| VantaInstaller-win-x64-v0.3.13.exe | 69740725 | `f7a37b450d9cc7725497fc0238ad089719b0f13404a2b10db8fb5df07163453a` |
| mpv-full-private-v1.6.3.7z | 3037921776 | `a97fc173ea1fe157451b00a37c30d8cf8a319c4ae02d62417b8f5a7990ff6cf3` |

- 六公开资产名称已固定，私包白名单排除；原始证据保留tmp/release-v1.6.3。第6～8节仍待提交标签／上传／远端SHA／镜像／结果收尾。

## 2026-10-17 13:24 — 标签已推送，GitHub公开附件上传中

- 私包独立验收全部通过；全部构建先于上传。构建记录819a15f与v1.6.3标签远端一致。草稿已创建，publish_github.py仍等待大附件传输；01／04／安装器已收到，等待02两卷及03。完成后须核对digest并转正式Latest，再运行国内镜像上传和结果收尾。

## 2026-10-17 16:42 — 发布草稿追加统一跳转方式，重新构建验收

- 用户明确要求本次v1.6.3加入精确／关键帧切换并保存选择，且包括方向键短时跳转。菜单为“导航 > 跳转方式”；时间轴点击／松手、普通滚轮及普通四向方向键统一，默认精确；显式精准快捷键仍强制精确。
- 本机实片测试方向键四向、点击／拖拽松手、滚轮标记、Shift+RIGHT及精确／关键帧双向重启记忆通过；精确落点误差为0，快速模式按实际关键帧偏移。发现并修复undoredo退出时time-pos为空的旧回调错误。
- 原六资产仅在GitHub草稿，尚未正式Latest，ModelScope未上传。原01／04／私包及SHA清单已移入backup/release-v1.6.3-pre-seek-modes；新候选必须重建01／04／私包并重新验收，02／03与安装器可沿用不再上传。
- 不修改发布流程或构建脚本，不升级运行时，不触发3.2 Gate。旧标签构建819a15f只关联未发布草稿，正式发布前将以带旧对象租约的精确推送更新本次标签；避免覆盖其他人更改。证据改用tmp/release-v1.6.3-r2。

## 2026-10-17 16:54 — v1.6.3 全部构建与验收完成／待上传

- 第3节已通过，功能提交d46a4f9；第4.1／4.1.1及第5节全部通过。复用允许子包入口，实际先构建公开分包和同版本私包并完成验收，没有跳过私包。
- 01／04已重建；02／03全输入集合及SHA证明未变，原样复用v1.6.2。02内README仍为1.6.0，03内README仍为1.5.7；安装器沿用0.3.13。
- 来源／候选全部公开归档及同版本私包7z t通过，六个公开附件均小于2GiB；私包仅本地。
- 公开归档门禁通过：无根backup／trash／缓存／日志／编译产物或Lossless／LSFG；开发级备份保留。01含ffmpeg／Logo／字体及精确1.6.3标记，04排除版本标记／Logo／字体／授权，两包排除个人窗口状态。
- 实际01→02→04合并目录逐字节覆盖1424项配置／资源，核心与运行时一致。完整源及实际包双后端SDR／HDR10／HLG实播、模式往返、窗口变化和暂停恢复通过。
- 统一跳转方式实片测试：普通方向键四向、时间轴点击／拖动松手、滚轮标记、精准快捷键及双向重启记忆通过；实际解压包方向键落点与菜单勾选同步通过，默认精确。
- 普通启动四轮确认全部活动脚本、I键面板及字号记忆、单GPU上下文；安装器可见窗口／退出通过。原用户状态未动。
- 私包包含01／02／04完整并集11795项，大小及CRC一致；安装器SHA相同、版本标记正确、空files目录、Faster-Whisper仅占位，实际普通启动／持续视频／I键通过。
- 本轮追加统一跳转方式后的全部构建及验收先于替换上传；此前原候选只在未发布草稿，尚未正式发布。报告docs/modernization/release-build-results-v1.6.3.json。

| 资产 | 字节 | SHA-256 |
|---|---:|---|
| 01-mpv-base-v1.6.3.7z | 136909928 | `07a3a7aff0f756f3b815ab893e7e811292f0bb161680aac1f8bd1fb78d07497a` |
| 02-mpv-extras-v1.6.3.7z.001 | 1992294400 | `ff2d0b0c3e70253aa23a9996f5c65602091100f472a3a79797388f3c3ded08f5` |
| 02-mpv-extras-v1.6.3.7z.002 | 830172768 | `8b3a5cb602e725155e082f8323e6a78721dfc765d66a64569e3da1680246b3f9` |
| 03-mpv-fasterwhisper-addon-v1.6.3.7z | 1476001942 | `e139fb897c53b1610b62cd6a4c6a0e57c8d2544225005f720ec43fd1f927e2b2` |
| 04-mpv-config-v1.6.3.7z | 5369114 | `33a45d52bc06fcc07a0aea74ab2985886eacac587bb632c23dd4e5385040d12d` |
| VantaInstaller-win-x64-v0.3.13.exe | 69740725 | `f7a37b450d9cc7725497fc0238ad089719b0f13404a2b10db8fb5df07163453a` |
| mpv-full-private-v1.6.3.7z | 3037964562 | `4dc461049b0c16d7593e980e932f379ef2e6d87db0ae51e629cd2861cd32bc9a` |

- 六公开资产名称已固定，私包白名单排除；原始证据保留tmp/release-v1.6.3-r2。第6～8节仍待提交标签／上传／远端SHA／镜像／结果收尾。

## 2026-10-17 16:56 — v1.6.3 正式发布／镜像及收尾

- 第3节：用户版本与恢复授权明确，git fetch无未合并提交；生产配置未改变，Gate不触发；语法、编码、菜单、源与包实播及diff检查通过。
- 第4～5节：01／04重建、02／03依据4.1.1原样复用、安装器沿用0.3.13；六公开附件及本地私包全部在各自候选的公开上传前构建验收通过，七项SHA记入版本记录。
- 第6节：功能d46a4f9→构建7f8525f，annotated v1.6.3及master精确推送，标签对象与剥离提交远端一致。
- 第7节：原六白名单资产先传草稿，本轮验收后更新01／04及说明，六项大小及远端SHA全部匹配后转正式Latest；Release Note只含本次逐行更改／移除条目，无私包或重复资产。https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.6.3。
- 第7.1节：ModelScope v1.6.3/六项完成，匿名直链逐项HTTP200／大小匹配，不上传私包或整个release目录。
- 第8节：构建暂存经绝对路径核验移入backup/release-v1.6.3-r2-build-staging，build不存在，release及安装器publish保留；三类记录与结果报告已更新。结果提交推送后的master同步／干净工作树凭据存tmp/release-v1.6.3-r2/final-git-check.json。

## 2026-10-17 17:01 — 用户要求v1.6.3同版本覆盖：跳转方式收进跳转菜单

- 用户明确“把跳转方式直接做进跳转里的次级菜单，覆盖发布”。最终路径为“导航 > 跳转 > 跳转方式 > 精确／关键帧快速”，只改input.conf菜单层级及配置注释，跳转行为／记忆逻辑不变；版本沿用v1.6.3，不触发3.2 Gate。
- 已完整重读发布流程、pull及fetch；master与远端同步。发现本地uosc.conf的seek_mode=keyframes是用户运行偏好，保留，不提交为公开默认值；发行包仍为exact。
- 01／04及同版本私包须重建并全部验收后才替换GitHub同名公开资产；02／03及安装器输入未变沿用。旧产物保留backup/release-v1.6.3-pre-menu-nesting。
- 用户明确授权已发布v1.6.3覆盖，因此构建记录完成后同步更新同名标签，先核对旧对象，再以精确租约推送，保留旧提交／校验记录；GitHub继续保持正式Latest，随后同步国内镜像。私包始终仅本地。
- 第3.1～3.3已核对；第3.4及第4～8节继续执行。新证据tmp/release-v1.6.3-r3，默认精确与本地偏好隔离记录在此。

## 2026-10-17 17:12 — 菜单层级覆盖构建验收完成

- 第3节：pull／fetch与Git范围审阅、用户v1.6.3覆盖授权、无Gate、UTF-8／LF、真实菜单／播放和diff通过；个人偏好明确排除。
- 第4～5节：沿用既有子包与私包入口，所有新构建在覆盖上传之前完成验收。
- 本轮只将跳转方式移至“导航 > 跳转 > 跳转方式”，原时间轴／方向键／滚轮与记忆行为保留，默认精确；本地用户keyframes选择已恢复，不入公开包。
- 01／04及同版本私包重新构建，02／03与安装器SHA和完整性复核后原样沿用；来源02／03与v1.6.2相同，包内README02=1.6.0／03=1.5.7。
- 四公开归档及私包7z t、公开内容门禁、版本标记／Logo／ffmpeg／字体边界通过；实际合并1424项配置资源与发行默认逐字节一致，仅排除用户个人seek_mode偏好。
- 源及实际包D3D11／Vulkan×SDR／HDR10／HLG实播、普通启动四轮／全部脚本／I面板／字号记忆及安装器窗口通过；源与实际包层级、原撤销／重做保留、双向勾选与实际播放通过，实际包方向键落点复验通过。
- 私包11795项并集大小／CRC匹配，安装器SHA、空数据目录、FW占位、普通启动／实际播放／I键通过，只本地保留。全部新构建验收完成后才覆盖上传。
- UTF-8无BOM／LF与diff检查通过；Lua及核心未改，沿用此前语法与行为验收；本轮无3.2 Gate，发布流程未修改。

| 资产 | 字节 | SHA-256 |
|---|---:|---|
| 01-mpv-base-v1.6.3.7z | 136913378 | `09a03de629a2ed60288be4b7697e3ac288fb87094913203005dbcfbb556cc9c3` |
| 02-mpv-extras-v1.6.3.7z.001 | 1992294400 | `ff2d0b0c3e70253aa23a9996f5c65602091100f472a3a79797388f3c3ded08f5` |
| 02-mpv-extras-v1.6.3.7z.002 | 830172768 | `8b3a5cb602e725155e082f8323e6a78721dfc765d66a64569e3da1680246b3f9` |
| 03-mpv-fasterwhisper-addon-v1.6.3.7z | 1476001942 | `e139fb897c53b1610b62cd6a4c6a0e57c8d2544225005f720ec43fd1f927e2b2` |
| 04-mpv-config-v1.6.3.7z | 5369064 | `983c777f79c6fc0501551a939edc47b407176c545682d881c0a08f369f3c008c` |
| VantaInstaller-win-x64-v0.3.13.exe | 69740725 | `f7a37b450d9cc7725497fc0238ad089719b0f13404a2b10db8fb5df07163453a` |
| mpv-full-private-v1.6.3.7z | 3037933024 | `3210c4e7ccab2e9d19271f698ed06bfdfa8793ad3fb4e9c76e5c9ae6cda35177` |

- 第6～8节待更新标签与同名资产、远端SHA、国内镜像及收尾。

## 2026-10-17 17:15 — v1.6.3菜单层级覆盖完成／收尾

- 第3节：用户版本与同版本覆盖授权明确，pull／fetch无未合并修改，个人偏好隔离；仅菜单和说明不触发3.2 Gate，UTF-8／LF、真实菜单和diff检查通过。
- 第4～5节：既有01／04及私包入口重新构建，全部验收先于本轮上传。02／03／安装器SHA与归档完整性复核，源及实际包6组实播、4轮普通启动及菜单层级／勾选／方向键通过，私包7z t／11795项并集／标记／安装器／空数据／FW占位／实播及I键通过。
- 第6节：功能0925dc1→构建6359153；依据用户覆盖授权，以旧对象租约更新发布标签和master，旧对象记录保留。
- 第7节：GitHub正式Release同名覆盖01／04并更新说明，六资产集合／大小／SHA一致，无重复或私包，保持Latest。
- 第7.1节：ModelScope六项同步完成，逐项匿名HTTP200／大小匹配，未上传私包。
- 第8节：build经绝对路径核验移入backup/release-v1.6.3-r3-build-staging，release及安装器publish保留，三类记录及结果报告更新。最后提交推送后核对master同步，唯一允许差异为用户uosc.conf的keyframes选择；凭据tmp/release-v1.6.3-r3/final-git-check.json。


## 2026-10-18 20:52 — v1.6.4 发布前置检查与构建记录

- **3.1 Git**：完整阅读《发布流程.md》210行；`git fetch origin`通过，基线a0fd989，master与origin/master同步（0／0）。功能提交b6f6c82仅含6个发布功能文件；用户个人uosc.conf（seek_mode=keyframes）与window_size_position.conf（remember_size=no）保持未提交，构建时排除并在验收后恢复。
- **3.2 Gate**：仅配置、脚本、菜单及窗口偏好改动；公开包结构、构建脚本、核心／运行时、安装方式和版权边界均未变化，不触发Gate，流程文件未修改。
- **3.3 文档**：新增v1.6.4版本记录、工作进度条目、本STATUS检查项及构建报告；安装顺序未变化，README无需改。
- **3.4 功能验证**：`dv-map.lua`与`window-size-position.lua` LuaJIT编译通过；目标文件UTF-8无BOM／LF；`git diff --check`通过；`dyn_menu`解析画面菜单及状态表达式无错误；源完整配置真实播放通过，日志无Lua／目标error。
- **4 构建**：`build-01-base.ps1 -Version 1.6.4`、`build-04-config.ps1 -Version 1.6.4`成功；02／03输入10473／4603603173字节、5121／4714825519字节及最新时间与v1.6.3记录一致，来源与新文件`7z t`及SHA通过后逐字节复用；`build-full-private.ps1 -Version 1.6.4`成功。安装器源码未改，沿用v0.3.13。
- **5.1 完整性**：01／02／03／04及私包全部`7z t`通过；六公开资产均小于2GiB；私包仅本地。
- **5.2 版本标记**：01包内`.vanta-version`逐字节为`1.6.4`（无BOM／换行／尾空格），根目录副本同值；04不含该文件。
- **5.3 内容门禁**：01含`ffmpeg/ffmpeg.exe`与`script-assets/`；01／04不含个人`window_state.conf`和`files/`；04排除字体、授权、Logo；公开包无根backup／release／build／tmp／缓存／日志／Lossless／LSFG；开发级备份按约定保留。
- **5.4 默认与个人偏好**：04内`seek_mode=exact`、`remember_size=yes`；实际合并包264项配置／脚本与发行默认逐字节一致（个人两项单独核验为发行默认）。私包含v0.3.13安装器、FW占位，不含03运行时；私包内安装器SHA与release一致。
- **5.5 实际包播放**：D3D11／Vulkan×compat-hevc10／HDR10／HLG六组，标准→HQ→标准、窗口尺寸变化、暂停恢复全部通过；报告release-playback-v1.6.4.json。
- **5.6 安装器**：v0.3.13以最小化窗口启动，主窗口`Vanta Installer`出现后正常关闭，候选SHA未变。
- **6～8 待执行**：提交构建记录与版本标记，创建并推送v1.6.4标签，上传GitHub六白名单公开资产，同步ModelScope `v1.6.4/`六项并做匿名HTTP200／大小核验，最后提交发布结果并恢复个人偏好。


## 2026-10-18 22:17 — v1.6.4 发布中断恢复与正式发布

- 第1～5节：发布前检查、构建与包级验收记录已在前一条完成；恢复后完整重读《发布流程.md》并复核标签、草稿与本地SHA，无需重建产物。
- 第6节：功能b6f6c82→构建be98e40，v1.6.4为lightweight标签，远端标签引用与本地提交一致。
- 第7节：草稿原有01／02.002／04／安装器四项SHA通过；补传02.001与03后六项名称／大小／远端SHA全部匹配，转正式Latest，非草稿／非预发布，无私包或重复资产。https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.6.4。
- 第7.1节：ModelScope v1.6.4/六项完成，匿名直链逐项HTTP200／大小匹配，未上传私包。
- 第8节：build经绝对路径核验移入backup/release-v1.6.4-build-staging，release与安装器publish保留；三类记录及结果报告更新；用户个人偏好未改动。
- 私包7z t、安装器SHA与FW占位核验通过；本轮未单独复测私包实播，不将公开合并包结果冒充私包播放验收。

## 2026-10-24 12:16 — 修复安装器下载后扫描不刷新

- 用户反馈全新安装时内置下载完成仍找不到包，重新扫描无效，重启后能识别；本轮按新会话接手，读取 AGENTS.md／STATUS.md（INDEX.md 不存在）。`git pull --ff-only` 已为最新；原有唯一差异是用户 window_size_position.conf，保留未改。
- 修改 `WelcomeView.xaml` 的扫描命令绑定；`MainViewModel.StartInstall` 激活欢迎页时调用刷新；`SettingsViewModel` 每项下载成功后把实际下载目录交接给会话；`WelcomeViewModel` 刷新目录和结果，扫描中禁用下一步并清空旧结果，目录切换或重入时补扫。
- 新增独立回归入口 `VantaInstaller/tests/RescanRegression/`，无需测试框架依赖；使用真实 WPF 资源／按钮命令、真实 Main／Settings／Welcome 视图模型及内置 aria2。小型占位包只验证下载和扫描，不执行归档解压或安装，不替代正式发布验收。
- 首次普通 build 遇到已有 WPF obj 缓存缺失生成文件（CS2001），执行 `dotnet build VantaInstaller/VantaInstaller.slnx --no-restore -t:Rebuild -v minimal` 后成功，0 警告、0 错误。真实绑定回归最初因脱离窗口的绑定尚未经过 Dispatcher 而失败，等待 ApplicationIdle 后验证通过。
- `dotnet run --project VantaInstaller/tests/RescanRegression/RescanRegression.csproj` 全部通过：初始无包；真实按钮绑定；同进程默认目录下载后进入安装即可识别；按钮重扫新增包；自选中文／空格目录下载后自动交接并识别；扫描期间切换目录补扫且路径一致；无效目录禁用下一步，未沿用旧成功结果。
- 代码及记录统一 UTF-8／LF；`git diff --check` 通过。未更新版本号、未执行发布打包或上传；已发布 0.3.13 二进制未替换。工作区未提交，切换设备前建议单独提交本轮修复和测试，排除用户偏好。

## 2026-10-24 12:54 — 他人首次安装后打开方式无响应，重新注册后恢复

- 查看用户提供的 `C:\Users\maxzr\Downloads\下载.png`：Windows 打开方式中存在两个同名 MPV Vanta Edition 入口，不能仅据此认定旧版本残留或冲突。
- 用户确认直接拖入同一个视频可以播放，而选择 MPV 打开方式不能播放；在安装器“设置 → 文件关联”重新注册多实例入口后，用户确认“恢复了”。
- 只读核查 AppSession 默认多实例注册、组件选择页会话同步、InstallEngine 安装末尾调用 AssociationService.Register，以及 Applications／ProgID 两条打开命令，当前源码均使用带引号的安装绝对路径和 `%L` 参数。安装引擎把注册失败记为日志警告，仍显示安装完成，存在反馈不够明显的观察点，但未取得本例失败日志，不能认定为根因。
- 本例现象已恢复；原路径是否失效、首次注册是否完整、Shell 缓存是否刷新，缺少修复前证据，尚不能区分。没有针对未证实原因改写关联逻辑，未改用户本机注册表，未提交／发布。
- 后续若复现，应在重注册之前采集自动注册日志、实际安装目录、当前用户／系统级 Applications\mpv.exe 与 MPV.Vanta.Multi.File 打开命令及其目标存在状态，并区分首次安装和安装后移动目录。此前扫描修复与 RescanRegression 验证记录继续有效。

## 2026-10-24 12:59 — 安装目录权限预检与首次失败线索

- 用户补充“他好像第一次是因为选了 program files 文件夹所以安装失败了”，这是未经原始日志确认的线索。源码 asInvoker 不主动提权；LocationViewModel 原来只检查目录存在和可用空间，不检查创建／写入权限；受限新目录因此可能显示可继续。
- 审阅 InstallEngine／SevenZipService：创建目录或 7z 非零退出会进入失败返回，不会执行安装末尾的 AssociationService.Register。解压失败可能留下已解出的部分文件，但本例没有失败前后目录或日志，不能断定关联已由失败流程生成。重新注册后恢复的结论保持，具体历史原因仍未知。
- 新增 `Vanta.Core/Services/InstallDirectoryAccess.cs`：已有目录用随机临时文件验证写入；不存在的目标在最近已有父目录创建随机临时子目录并验证文件写入，随后清理探针，不创建实际安装目录；同名文件、无磁盘／父目录、拒绝访问等给出明确提示。按实际权限判断，不硬编码 Program Files，不改变 manifest／安装提权方式。
- LocationViewModel 在返回可继续之前调用检查，权限失败禁用下一步；InstallEngine 在定位工具／扫描／哈希／备份／解压之前独立调用检查，防止非向导入口绕过位置页。目录权限可能在检查后改变，实际创建／解压异常仍由原有失败路径处理；该预检不等同全部已有文件均可覆盖的保证。
- 修正 LocationView 的“全程免管理员、不写注册表”旧说明，以及 PackagesView／DoneView 的“关联需 UAC”旧提示：安装目录需当前账户可写；当前用户关联本身无需管理员权限。
- 扩展 `VantaInstaller/tests/RescanRegression/Program.cs`：已有可写目录、可写父目录／未创建目标、探针清理、同名文件阻挡、现有受限目录、受限父目录新装、位置页禁用／换可写目录恢复、独立引擎提前失败均通过。拒绝写入 ACL 仅设置在本次唯一临时夹具，finally 恢复原 ACL；未修改 Program Files 或用户系统关联。
- 首次普通 build 再次遇本地 WPF 生成缓存 CS2001；`dotnet build VantaInstaller/VantaInstaller.slnx --no-restore -t:Rebuild -v minimal` 成功（0 警告、0 错误）。`dotnet run --project VantaInstaller/tests/RescanRegression/RescanRegression.csproj` 新增权限回归及原真实 WPF／aria2 下载／重扫回归全部通过。
- `git pull --ff-only` 已为最新；UTF-8／LF与 `git diff --check` 通过。仍未提交／发布／更新版本号；用户 window_size_position.conf 原偏好未动，切换设备前建议排除该偏好、提交本轮安装器修复与记录。

## 2026-10-25 14:53 — VantaInstaller 0.3.14 独立发布前置检查

- 用户明确要求“推送 0.3.14 更新包，撤 13 更新包”；本轮只升级附属安装器，不提升播放器 v1.6.4，不改已有 01～04 公开归档。当前 v1.6.4 正式 Latest 仍挂 0.3.13，先完成全部本地构建／验收，再上传新包并撤回当前更新入口的旧包；历史播放器 Release 不批量改写。
- 已完整阅读《发布流程.md》；3.1：pull／fetch 通过，master 与 origin/master 同步；本轮只审阅和提交安装器相关改动及记录，排除用户原有 window_size_position.conf。
- 3.2：扫描刷新、目录权限检查、说明及独立版本迭代，不改构建／产物形式、运行时、公开分包边界或版权，不触发 Gate；流程文件未改。
- 3.3：安装器版本提升 0.3.14，README 推荐同步；版本记录和工作进度随本轮更新。3.4：待本轮重编译／真实 WPF 与 aria2／拒绝写入 ACL 回归及完整配置播放复验。
- 4～5：使用流程 4.1 原有单文件自包含压缩 publish 命令；候选规范名先置 release/。01～04 无改动原包保留并核对 SHA；用 build-full-private.ps1 -Version 1.6.4 重建包含 0.3.14 的同播放器版本私包，必须在首次上传前完成验收，旧私包保留本地备份。
- 6～8：待功能提交、构建记录、推送及 v0.3.14 源码标签；不创建影响 /releases/latest 的独立安装器 Release，更新现有 v1.6.4 附件与说明；核对新附件 SHA 后撤当前 v1.6.4 的旧 0.3.13，同步 ModelScope v1.6.4/ 并撤该目录旧包，最终验证 0.3.13 自动检测到 0.3.14，提交发布结果。

## 2026-10-25 15:02 — VantaInstaller 0.3.14 本地全部构建验收完成

- 3.1：pull／fetch 无远端新增，功能提交 1ea7f50；原有用户偏好单独保留。3.2：独立安装器功能／版本迭代，未修改发布流程、构建脚本、产物形态或公开分包，Gate 不触发。
- 3.3：README 推荐安装器更新至 0.3.14；本 STATUS、工作进度及版本记录更新。3.4：Rebuild 0 警告／0 错误，真实 WPF／aria2／ACL 全套回归及 D3D11／Vulkan×三类视频完整配置实播通过；Lua 未改；UTF-8 无 BOM／LF及 diff 检查通过。
- 4：执行原有 dotnet publish 自包含压缩单文件命令，候选规范命名后置于 release/；01～04 沿用当前正式原件，归档测试与五文件大小／SHA 和远端一致。build-full-private.ps1 -Version 1.6.4 已重新构建，全部本地构建验收先于首次 GitHub／ModelScope 上传。
- 5：候选有效窗口／正常退出、外部 DOTNET_ROOT 隔离通过；不是独立无 .NET 机器测试。私包 7z t、11743 文件并集大小／CRC、新安装器 SHA、精确 1.6.4 标记、FW 占位与发行默认通过。公开包已有 ffmpeg／Logo／版权／根备份等边界按原件维持；无新增第三方文件。
- 新安装器 SHA `10754fa478c23390fc67f5b4fe7e1f9721ddc9c90c2ba5b31e11690bb9ca07a8`；私包 SHA `4c04a9c457fefc8dea91915d3e6094e110ca0397eec3f7c526c890ce8d9059ca`。校验表见版本记录及 release/SHA256SUMS-v1.6.4.txt、SHA256SUMS-private-v1.6.4.txt；旧私包和校验单已备份 backup/installer-v0.3.14-before-release。
- 6～8 待执行：构建提交／源码标签推送；当前 v1.6.4 正式 Latest 换装 0.3.14 并撤 0.3.13；国内镜像相同路径同步；自动检测／真实下载 SHA、远端集合和 Git 同步验证；私包暂存归档和发布结果提交。历史 v1.6.4 标签不移动。

## 2026-10-25 15:09 — VantaInstaller 0.3.14 已发布并撤当前更新入口 0.3.13

- 3～5：前条已记录所有本地前置检查、原有单文件发布命令、公共包 SHA／归档完整性、私包构建和验收；全部构建验收均先于首次上传，无 Gate／无流程修改／无 GitHub Actions。
- 6：功能 1ea7f50 → 构建 836c259，master 与 annotated v0.3.14 标签已推送并核对远端标签对象；v1.6.4 标签仍为 be98e40，不改播放器发布版本。
- 7：从 release/ 上传规范名 VantaInstaller-win-x64-v0.3.14.exe，远端 69776451 字节／SHA `10754fa478c23390fc67f5b4fe7e1f9721ddc9c90c2ba5b31e11690bb9ca07a8` 通过后，删除当前 v1.6.4 的 0.3.13 附件，并追加四条安装器更新说明。最终正式 Latest 仍 v1.6.4，非草稿／非预发布，恰好六公开附件，无重复安装器或私包，各 SHA／大小全部匹配，旧安装器直链 HTTP 404。
- 7.1：ModelScope v1.6.4/ 新安装器同步并撤同目录旧包；删除后首次 HEAD 仍返回缓存 200，短暂传播后两次检查均为 404。最终六项匿名 HTTP 200／大小一致，真实内置 aria2 从 ModelScope 下载 0.3.14，SHA 与候选／GitHub一致。未修改历史目录、未上传私包。
- 更新检测：真实 UpdateService.CheckInstallerUpdateAsync("0.3.13") 返回 0.3.14／正确 SHA；参数 0.3.14 返回 null；播放器 CheckLatestAsync 仍为 v1.6.4。没有执行真实用户安装器的就地替换。
- 8：私包本地保留，SHA `4c04a9c457fefc8dea91915d3e6094e110ca0397eec3f7c526c890ce8d9059ca`；含空文件的完整公开包并集 11796 项匹配。旧私包／旧安装器／旧校验表已备份，新 build 暂存归档，publish／release 保留；三类记录及 installer-release-results-v0.3.14.json 更新。
- 自动审批曾拦截组合归档／清理命令（仅返回 blocked by policy，无细分原因）；改为核对绝对路径后仅用原生 Move-Item 归档明确目录，未删除文件，已完成且无待审批步骤。Python requests 对 GitHub 旧地址检查遇本机证书链错误，改用保留证书验证的 Windows TLS 请求得到 404，未跳过 TLS 验证。
- Git 收尾：发布结果记录提交推送后核对同步；用户 window_size_position.conf 保留原始 remember_size=no，除此之外不应有工作区差异。源码及构建记录已推送，建议切换设备前保留该个人偏好或另行备份。

## 2026-10-31 19:54 — 补齐 uosc 自动连播开关并默认关闭

- 用户要求解决持续自动播放下一集及找不到管理入口的问题；按现有配置直接修复。已读取 AGENTS.md／STATUS.md、确认 INDEX.md 缺失，pull 为最新；只保留用户原有窗口设置差异，不改其值。
- `portable_config/scripts/uosc/main.lua` 增加 `auto_next=false` 默认与 `auto-next yes/no/toggle` 消息；关闭时核心 keep-open=always、keep-open-pause=yes，开启恢复列表连播，目录续播开启时保留其所需 EOF 处理；原随机／目录临近末尾定时器也受统一开关约束。复用现有持久化函数保存选择。
- `portable_config/input.conf` 在导航首部加入“自动连播 → 关闭（播完本集暂停）／开启（自动播放下一集）”并绑定实时勾选状态；`script-opts/uosc.conf` 显式 `auto_next=no` 并解释其与 autoload 的关系。
- 新增 `tools/test-auto-next.py`：在忽略的 tmp 下生成中文文件名两集 2 秒 WAV，复制真实 uosc／dyn_menu／autoload 及所需模块，执行实际生成菜单中的命令。真实 EOF 验证默认暂停／开启跳集／关闭立即生效、勾选同步、yes/no 重启持久化、手动下一集、单集循环、随机和目录续播开关，另以完整活动配置的独立副本检查交接，九项通过。
- 首次最小测试配置遗漏 media-format-info 模块导致测试副本 uosc 加载失败；补齐原 script-modules 后重新执行全部测试通过。测试日志无 [e]／[f]／Lua error，生产历史与配置未被测试修改。结果在 tmp/auto-next/result.json；测试日志在 tmp/modernization/validation/auto-next-*.log。
- `.\luajit.exe -e "assert(loadfile('portable_config/scripts/uosc/main.lua'))"`、`.\python.exe tools/test-auto-next.py` 和 `git diff --check` 通过；修改文件保持 UTF-8／LF。没有更新版本、构建公开／私包或上传；本轮差异未提交，切换设备前建议单独提交并排除窗口偏好。

## 2026-10-31 19:59 — 自动连播菜单改为直接切换

- 用户明确要求只需点击切换，不要展开三级菜单选择。已将 input.conf 的两个单选子项合并为“导航 → 自动连播”，直接发送现有 auto-next toggle；勾选表示开启，取消勾选表示关闭。
- 更新 tools/test-auto-next.py，检查该项没有 submenu，执行实际菜单中的 toggle 指令并核验双向勾选状态、持久化和 EOF 行为；原九项真实 mpv／完整配置副本回归再次全部通过，日志无错误；git diff --check 通过。
- 默认关闭及既有连播逻辑保持；未改用户窗口偏好，未提交／发布。本轮工作区仍有之前功能和记录差异，切换设备前建议一并提交并排除用户偏好。

## 2026-10-31 20:05 — 对照 Yaozhi 近期更新的借鉴价值（只读评估）

- 用户询问后续有哪些值得学习的地方。本轮读取既有8月／10月对照和10.17 DV评估，通过网页核查最新Release，并使用GitHub连接器读取main说明、scripts目录说明、核心补丁分支及patches/README、0008实际补丁；未下载或执行对方发行二进制，未修改本地播放功能。
- 截至10.31，公开Latest为1.0.8-3，公告日期10.28；内测1.0.8条目含10.27等后续记录。公开仓库main/scripts只有README，不能仅按发行说明宣称已完成新实现源码审计、移植可用或性能优于本地。
- 优先建议：可靠持久化（临时写入、校验、替换失败保留旧数据、并发按实际修改合并）；本地recentmenu.lua仍直接io.open(w)，simplebookmark多处w+，uosc persist_uosc_option直接wb且未检查write/close，auto-next调用方沿用旧函数。此为已看到的代码薄弱点，未人为破坏文件或声称故障已复现。
- 其次建议：缩略图退出与后台任务归属、状态刷新去重及大目录构建；本地thumbfast已有shutdown发送quit，不能据此认定无退出处理或确定存在残留，宜补正常关闭／快速退出／多实例实际回归，再按证据修复。
- 日常功能候选：统一Assrt／迅雷／字幕猫搜索与取消／切片任务隔离；本地已有sub-assrt及字幕菜单，缺的是多源统一体验。网盘多连接与网络异常片尾恢复按实际使用频率排优先级；现有simple-mpv-webui说明我们已有网页遥控基础，家庭影院整套不属于立即照搬项。
- 色彩候选：Yaozhi图形字幕补丁实际增加image-subs-colorspace=video/sdr/auto，仅作用gpu-next图形字幕overlay；PGS缺可靠色彩元数据，自动判断仍是策略，应保留手动覆盖。本地mpv.com --no-config --list-options退出0，仅有image-subs-hdr-peak，没有image-subs-colorspace；现有input.conf已提供图形字幕峰值菜单，不能把峰值调整称作完整字幕色彩空间修复。接入需要核心能力，维持用户此前不默认自编译核心路线。
- 弹幕高刷／布局缓存可按使用需要研究，Native ASS独立刷新涉及对方定制核心，不能作为Lua即插即用优化。AI扩充、空间音频／原盘菜单不是当前色彩正确与普通播放优先目标；DV MEL/FEL标签按10.17用户决定继续搁置。
- 来源：公开版 https://github.com/Yaozhil/mpv-Yaozhi/releases/tag/mpv-Yaozhi%EF%BC%881.0.8-3%EF%BC%89 ；内测 https://github.com/Yaozhil/mpv-Yaozhi/releases/tag/v1.0.8-internal ；核心 https://github.com/Yaozhil/mpv-Yaozhi/blob/codex/hdr-pgs-core-fix/patches/README.md ；脚本公开范围 https://github.com/Yaozhil/mpv-Yaozhi/blob/main/portable_config/scripts/README.md 。
- 只更新研究记录与快照，未新增功能、变更版本或发布；之前自动连播修复及用户窗口偏好差异保留，工作区仍未提交。切换设备前建议单独提交本轮功能与记录并排除窗口偏好。

## 2026-10-31 21:02 — 基于 Yaozhi 实际发行源码完成可靠性和字幕适配

- 用户“可以参考着做”，随后强调必须拉取核验实现。重新读取AGENTS／HandShake／STATUS；根pull第一次HTTP502，重试已为最新；未覆盖原自动连播修改或窗口偏好。参考仓库fetch固定两个分支，稀疏检出main；git合并后的展示统计遇缺失图像blob网络502，HEAD已在8cbcdc9，实际功能核验以完整发行包提取源码为准。
- 下载公开Yaoplayer-1.0.8-3.7z并比对GitHub digest，7z t通过；只提取文本代码、配置与许可，不运行参考exe。实际源码／哈希和逐项采用方式已固化到核验报告与JSON，notes与实现不一致的recentmenu写盘路径明确记录。
- 新safe-file.lua为本地独立可靠保存实现：Windows UTF-8路径、规范路径命名互斥量、最新读取上的变换、同目录临时写入和Flush、提交前变化检查、MoveFileExW替换；失败不删除原件，保留BOM与换行。早期DeleteOnClose旁路锁并发实验出现一次增量丢失，改内核互斥量后连续五轮双进程60次更新通过，未把实验版接入用户状态文件。
- uosc持久化接入共用模块，保存失败显示“已生效但未保存”；recentmenu以待提交动作合并最新JSON、按实际影片身份删除、退出仅刷新未提交操作、显示裁剪不改原记录，损坏历史拒绝覆盖，暂时离线不自动删记录；原长度和ignore_same_series偏好保留。simplebookmark从实际同上游脚本适配整次事务、嵌套槽位／分组、条目身份和提交后提示，接入本地模块并保留原设置。
- thumbfast仅借鉴worker请求ID／generation与stop_worker，换片／尺寸变化／退出取消旧子进程并隔离迟到回调；未照搬其整套色彩继承／预热策略。修改前本地三组退出基线也已通过，不能声称曾稳定复现泄漏。MediaInfo借鉴Timeline的失效缓存，静态格式不每次重绘查询，码率／网速保持实时；Search Delete修正UTF-8首字符边界，外部搜索空框保持打开。
- sub-assrt及五模块根据实际发行实现适配桌面三源聚合、独立客户端／会话代次、关键字与来源切换、取消／换片隔离、暂存下载／错误网页拒绝／替换失败保留原文件／主副字幕分工。移除影院手机遥控依赖及对应定时器，保留原Assrt凭据与proxy选项，default_source=all，Ctrl+f入口标为“搜索下载字幕”；许可与原署名保留。发现本地uosc update-menu保留旧搜索框，新增按关键词区分更新与重建，实测修复。
- 测试：python tools/test-safe-file.py、test-state-storage.py、test-auto-next.py、test-thumbfast-lifecycle.py、test-uosc-refresh.py、test-subtitle-search.py全部通过；覆盖真实替换占用、并发合并、过期删除、损坏数据、正常与原生IPC回收、缓存失效、中文emoji编辑、三源选中／详情／下载／副字幕、HTTP失败／取消／换词／换片等。初期字幕测试夹具URL百分号编码错误及同一轨同时设主副字幕的无效测试已修正，最终完整测试日志无Lua错误；故障注入保存测试保留预期错误提示。
- 实网探针：迅雷返回11项；Assrt／字幕猫本机curl35（TLS重置），明确不把HTTP夹具通过当作外部站点可用性认证。完整配置副本D3D11／Vulkan正常窗口实际时钟推进、暂停和统一字幕菜单通过；初次最小化Vulkan窗口surface extent 0x0失败，保留日志并改正常窗口复测，未改核心。无整体FPS／色彩算法性能提升宣传。
- 新代码及记录UTF-8／LF；141个活动Lua loadfile、git diff --check通过。无版本提升、构建／打包、GitHub Actions、远端提交或上传；本轮全部本地差异未提交。建议提交前排除用户窗口偏好，切换设备前保存本轮实现和核验资料。

## 2026-10-31 21:19 — 按用户要求移除全部联网字幕搜索下载

- 用户先说不需要三源字幕搜索，随即明确“不要这个联网搜字幕”；本轮按整个联网字幕功能移除，不恢复旧Assrt单源。开始读取AGENTS／STATUS并沿用HandShake记录，保留其他未提交改动。
- 将sub-assrt脚本／原配置、五个新字幕模块与test-subtitle-search.py原样归档到根backup/removed-online-subtitles-20261031-211548；移动前核验所有源／目标绝对路径都在项目及预定归档目录内，使用原生Move-Item，移动后逐项SHA匹配。没有删除用户凭据或私人记录，归档不跟踪不打包。
- input.conf撤下Ctrl+f字幕联网绑定；uosc main移除download-subtitles绑定、主／副字幕下载命令、OpenSubtitles凭据／agent配置和下载目录默认项；lib/menus移除整个内置下载器、在线搜索动作及相关参数，保留本地加载。uosc.conf撤去下载目录说明／配置；维护者上游审计源移除sub-assrt条目，避免把退役功能当成维护对象。
- 活动scripts／script-modules／script-opts／input与审计JSON搜索未发现sub_assrt、download-subtitles、open_subtitle_downloader、opensubtitles.com、五模块依赖或subtitles_directory残留；旧翻译文案和历史报告不属于活动功能。通用菜单UTF-8编辑、空搜索保留等改进保留。
- 真实完整配置独立副本验证通过：未加载sub-assrt；没有联网字幕输入命令；本地SRT可加载；主／副字幕菜单均保留本地加载而没有download动作；本地浏览器可打开；自动连播默认关闭；日志无Lua／播放器错误。结果tmp/yaozhi-1.0.8-3/remove-online-subtitles-results.json，test-uosc-refresh.py继续通过。
- 初次组合apply_patch的uosc.conf注释上下文不匹配；随后读取现状并按明确目标逐项修改，最终语法／引用扫描／diff检查通过。现有可靠保存、书签／历史、缩略图和缓存代码未回退。报告／JSON及中文进度同步标明联网功能已撤销，保留原核验历史。
- 135个活动Lua文件loadfile通过，修改文件UTF-8／LF，git diff --check通过。未提交或发布；工作区仍有先前功能改动和原用户窗口偏好，提交／切换设备前应按逻辑整理并排除个人偏好。

## 2026-11-01 13:21 — v1.6.5发布准备

- 用户授权“发布Z+1release”；GitHub正式Latest为v1.6.4，因此明确目标v1.6.5。已完整阅读《发布流程.md》，沿用HandShake记录；fetch后master与origin/master均无领先／落后。
- 本次仅普通脚本、配置和菜单改动；01～04边界、核心／运行时、安装方式、构建脚本和入口不变，不触发3.2 Gate。Yaozhi许可为现有脚本适配的MIT署名，保留原BSD／MPL头并随01现有licenses目录分发，不引入专有文件或改变许可边界。
- 发布内容：自动连播单项切换默认关闭、可靠保存／历史书签并发保护、缩略图生命周期、媒体信息缓存、UTF-8编辑修复、移除全部联网字幕。补充加载器退役名单，防止旧版覆盖升级留下sub-assrt.lua后重新加载；README撤下旧联网字幕描述。
- 关键帧跳转仍在“导航→跳转→跳转方式”，当前exact；本次增加实播回归，不删除或改变原跳转功能。
- 计划重建01／04与同版私包；02／03仅在全输入核验、来源7z t和SHA通过后按4.1.1复用；安装器0.3.14未改源码，沿用候选。所有产物验收前不上传。用户remember_size=no本地差异排除提交／发行，构建后逐字节恢复。
- 3.3记录已开始；3.4功能／语法／编码检查、构建后门禁、实际包实播、私包并集、GitHub及ModelScope上传核验待逐项执行。工作区尚未提交，非发布完成状态。

## 2026-11-01 13:43 — 按使用场景重组菜单并纳入v1.6.5

- 用户在v1.6.5发布准备阶段要求整理除着色器／视频滤镜外全部菜单；已纳入同轮发行，尚未上传。已完整阅读发布流程，仍为普通菜单／脚本功能变更，核心／运行时／分包／安装／构建入口未变，不触发3.2 Gate。
- 导航按常用顺序排列暂停、切集、播放列表、自动连播；关键帧跳转为二级直接切换；跳转／章节／书签集中各自操作，播放速度与循环分开。播放性能移入视频，与解码／同步／预设相邻；其它改为界面，收纳时间轴、标识、封面和列表面板。打开／文件／画面／音频／字幕／工具同步按用途重组与简化标签。
- 着色器797条与视频滤镜23条菜单行原文及顺序完全一致；所有实际生效快捷键命令一致。原生和uosc结构实测通过，800×500及1280×720菜单截图已人工检查。移除非用户用途的括号防御文字，维护说明改为配置注释。
- uosc原先不呈现#@state勾选，现复用dyn_menu求值结果，开启状态显示独立勾号，避免和悬停行高亮混淆；受保护的两套菜单不参与此轮呈现更改。自动连播／关键帧直接开关、原生／uosc状态及跨启动保存实测通过。用户本地keyframes／remember_size=no保留。
- 菜单、跳转真实控制／重启、连播、uosc刷新、画质菜单回归及135 Lua通过；状态保存补充区分读取大小API失败与超限诊断，回归核验中。02／03全输入核验／来源及新归档测试和SHA已通过并按4.1.1原样复用v1.6.4；01／04及私包待构建，安装器沿用0.3.14。未提交或上传。

## 2026-11-01 13:43 — v1.6.5前置验收

- 3.1 fetch后无远端差异；3.2普通脚本功能不触发Gate；3.3已记录发布准备、README移除退役功能；3.4 safe-file／状态存储／连播／thumbfast／uosc刷新五组回归通过，关键帧四向键、时间轴点击与松手、滚轮标记、强制精确和双向重启记忆均通过。完整配置旧sub-assrt残留隔离及真实菜单检查通过，Lua语法和diff检查通过。
- 用户查询关键帧入口，初次核对位于导航→跳转→跳转方式，随后按菜单整理要求改为导航内关键帧跳转直接开关；期间本地uosc.conf变为keyframes，按个人偏好保留，提交及发行默认仍exact。最初隔离跳转测试预设exact但复制了个人keyframes导致断言失败；改为只在隔离副本明确设置exact后复测通过，未改生产跳转逻辑。
- 02／03已逐文件集合、大小、CRC与来源归档核验且文件数／总字节／最新时间同前版，来源／新文件7z t与逐字节复制SHA通过；安装器0.3.14同SHA沿用。功能提交排除个人remember_size=no，uosc索引仅包含功能改动，不纳入个人keyframes选择。

## 2026-11-01 13:53 — v1.6.5构建与验收完成

- 流程3.1：fetch无未合并远端差异，功能／许可提交7a8106c、5613393；个人偏好不纳入提交。3.2：普通配置／脚本／菜单改动，无Gate内容；流程原件未改。3.3：STATUS、中文进度、版本历史、README均同步。3.4：135 Lua、UTF-8／LF和diff、功能及实际完整配置通过。
- 流程4：按4.1.1核验后复用02／03并保持上版归档字节；现有build-01、build-04及build-full-private构建1.6.5，安装器0.3.14同SHA候选沿用；全部完成后才允许上传。流程5：全归档7z t、全部SHA、公开门禁／开发备份边界、无专有LSFG、Logo／ffmpeg、纯版本标记、04排除项、窗口状态排除、分卷大小、私包安装器／占位与完整并集均通过；构建暂存待发布收尾归档。
- 实际公开合并包1425个配置／资源逐字节完整，D3D11／Vulkan×SDR／HDR10／HLG六组及私包普通启动持续播放均无目标错误。私包11796文件完整并集（含空文件）一致。用户两项偏好已逐字节恢复。
- 菜单中途一次测试夹具的括号语法错误和uosc标题尾空格严格断言已修正；源关键帧实播曾遇recentmenu文件大小读取失败，补充分离API失败诊断与超限诊断，随后完整关键帧／状态存储及实际包复测通过；不宣称已定位该次瞬时系统读取失败根因。
- 流程6～8：构建记录提交／标签／推送、GitHub正式Latest及六SHA、ModelScope匿名直链、收尾同步待执行。报告docs/modernization/release-build-results-v1.6.5.json。

## 2026-11-01 14:11 — v1.6.5正式发布及收尾

- 发布流程6：构建记录提交2c3606e、v1.6.5标签及master推送完成，远端标签一致。流程7：草稿上传六项并逐项验证服务端SHA，之后转正式Latest，Release Note仅本轮更新且逐行使用新增／更改／移除格式；无重复资产或私包。草稿按标签API一次404，改为Release列表读取后继续，未创建重复Release。
- 流程7.1：ModelScope v1.6.5/六公开资产全部上传，匿名直链HTTP200／字节数一致。流程8：build原生Move-Item归档到已验证根backup路径，release／安装器publish保留；私包仅本地。中文进度、版本历史及结果JSON同步，本收尾提交推送后复核master与origin/master一致，工作区只保留用户两项偏好。
- 联网字幕移除、菜单重排及受保护两菜单原文／顺序和所有有效快捷键均随实际发行包核验；本地应用需完全退出再开以加载新脚本与菜单。已完成当前授权，无发布待办。

## 2026-11-01 15:16 — 播放偏好持久化与解码菜单补齐

- 用户在v1.6.5正式发布后反馈硬件解码重启重置，并要求整理／补齐解码菜单，随后要求“复制回传”统一改成copy。本轮已完成本地修改，未提交／打包／发布；上次正式发布仍为v1.6.5，master与origin/master基线4a95962同步。
- 硬解原先只在decode-performance.lua的user_policy内存中跨文件保留；现经preference-store.lua把明确的菜单／绑定选择立即可靠保存到files/playback-preferences.json，并在启动时恢复。菜单勾选表示用户请求策略；自动CPU滤镜复制、AV1局部软解、实际hwdec-current均不写回。命令行与显式文件配置优先。
- 新playback-preferences.lua通过显式菜单消息保存video-sync、hr-seek-framedrop、d3d11va-zero-copy，会跨文件／启动恢复；quality-interpolation临时同步调整不写回。脚本目标名必须为playback_preferences（mpv将文件名连字符规范为下划线）。原Ctrl+h已绑定HDR色彩空间标记，未占用或改动；现有可调用硬解切换绑定也支持保存。
- 重写persist_properties保存路径：首次变更立即进入pending、五秒去抖及shutdown刷新；只合并变更字段，支持多行JSON／BOM／未知字段，双实例退出不覆盖另一实例。损坏数据拒绝覆盖，失败保留待保存内容。原持久化白名单不扩大到片源临时状态。safe-file增加状态目录创建及父目录不存在的缺省读取。
- 解码菜单按自动、D3D11、NVDEC、Vulkan、其他后端、软件顺序组织，同一后端直出／copy相邻。主层10项，其他后端13项，共22个去重策略入口；补齐D3D12、QSV、AMF、DXVA2、CUDA/CUVID、VAAPI-copy及扩展自动策略。按当前核心--hwdec=help全部注册项对照，排除官方文档限定Linux的VAAPI直出；Windows复制入口保留，别名不重复。所有菜单显示已统一为copy，着色器／视频滤镜原文与顺序不变。
- test-playback-preferences九组通过：快速退出、四类解码请求恢复、自动／局部回退隔离、可调用绑定、性能偏好、CLI、双实例合并、BOM多行与坏文件保护。22项逐项保存／重启／唯一勾选通过，完整配置实际菜单及quality临时同步通过；copy仅改标签后复用先前22项存取结果并重新核验双菜单和实机截图。safe-file／state-storage及12-bit444AV1生命周期回归通过，145个脚本／模块／主题Lua语法、UTF-8／LF和diff检查通过。
- 可用性边界：22项存取恢复在无片源状态逐项核验；真实视频验证软件、自动、D3D11-copy及AV1回退。当前测试环境NVDEC请求因缺nvcuda.dll回退，预期错误单独记录，不把恢复选择称为全部GPU后端解码认证。源码清单／官方来源／结果见docs/modernization/playback-preferences-20261101.json。
- 根uosc.conf的keyframes与window_size_position.conf的remember_size=no两项原个人偏好逐字节保留。新版设置需完全退出mpv再打开并重新选择一次解码方式，之后持久化；是否发布由后续用户指令决定，当前不改版本记录。

## 2026-11-01 15:50 — VS Player／mpv 8K AV1软解对照收尾

- 完成上述完整配置、无配置、关闭音频、线程32及纯解码对照，实际原程序追赶开关对照，原包核心帧PTS／音频电平／静音计数对照，以及仅关闭视频解码的音频控制组。
- 新增中文实测报告与精简JSON结果，记录软件输出证据边界；没有computer-use、没有按notes推测或修改性能默认值。原D:/tmp/player.ini字节不变校验通过。
- Git仍有上一轮持久化／解码菜单及个人偏好差异，本轮仅增加诊断报告并更新记录。未提交／推送／改版本；建议切换设备前分别提交功能和诊断记录，排除个人设置与tmp原始材料。

## 2026-11-01 15:59 — mpv过载追赶可行性核验

- 完成原生vo／decoder+vo两组及nonref→default→nonref三阶段实际播放；记录AV差改善与动态重建OBU错误／音频欠载，未把实验参数推广为默认值。
- 核验原生源码的初始化限制，记录分层实现建议；报告及JSON、UTF-8和diff检查完成。未使用computer-use，未改用户播放配置、未提交／推送／打包；工作树仍有此前菜单／持久化及诊断记录差异。

## 2026-11-01 16:04 — 1.6.5同版本本地重打包准备

- 用户明确要求重新发布1.6.5但暂不上传，本轮目标为同版本本地候选，禁止GitHub／ModelScope上传、Git推送或改动现有v1.6.5标签。原线上正式版保持现状。
- 已完整阅读发布流程／AGENTS／HandShake，fetch后master与origin/master同为4a95962，领先落后0／0。待发布改动为硬解／播放性能偏好可靠保存、通用偏好快速退出／并发修复、解码菜单补齐与copy文案；过载追赶只有诊断报告，不接入生产。
- 3.2：核心、运行库、分包结构／边界、安装方式、构建入口、许可范围均未变，普通脚本／配置变更，不触发Gate；流程与build-*.ps1不修改。
- 3.1：功能提交将在验证后本地整理；用户暂不上传覆盖远端同步步骤，最终本地ahead是预期，原发布标签不移动。3.3：当前记录与中文进度已开始，版本记录保留线上历史、另列本地重打包候选；README安装说明无需变更。
- 3.4待完成：新偏好／22项菜单／可靠保存／AV1生命周期回归、Lua／UTF-8／LF／diff和完整配置实播。4.1.1：02／03全输入集合、大小、CRC、最新时间及源归档测试通过后，从1.6.4原样复制同名1.6.5候选；01／04及同版私包全部重建，安装器0.3.14同SHA沿用。按允许复用规则调用原子包入口，不改构建脚本。
- 5待完成：每个归档7z t、SHA、公开门禁、全功能覆盖、版本标记、ffmpeg／Logo边界、私包并集及实际包视频。旧本地1.6.5全部归档与SHA清单先移入根backup；两项个人偏好和files内运行状态不进包，构建后原样恢复。
- 6～8远端标签／上传／镜像步骤按用户本轮指令暂缓；本地构建／验收／记录与暂存清理继续完成，不称为已重新上线。

## 2026-11-01 16:23 — 1.6.5本地重打包完成，上传暂缓

- 用户指定同版本1.6.5重新打包且暂不上传，已完成六项公开资产及同版私包的本地准备／验收；release保留新候选和公开／私包SHA清单，旧本地产物保留在backup/release-v1.6.5-before-repack-20261101-1604。
- 本地候选包含硬解／播放性能持久化、通用保存修复和22项解码菜单整理／copy文案；功能提交bb066e1。过载追赶仅诊断报告，不接入生产；正式线上v1.6.5、远端资产和原标签2c3606e均不改变。
- 流程3.1：fetch基线4a95962同步，功能／诊断及构建记录分别本地提交；按用户暂不上传指令不push，master本地ahead属于预期。3.2：脚本／配置普通改动，无Gate；流程和build-*.ps1未改。3.3：STATUS／中文进度／同版本候选和SHA记录已更新，原线上历史保留，README安装说明无需变更。
- 流程3.4：safe-file、state-storage、偏好9组、22项菜单及AV1生命周期通过；145个Lua语法、UTF-8／LF、diff和完整配置实播通过。4：原脚本重建01／04／私包；02／03按4.1.1全输入及来源／新归档测试与SHA后原样复用1.6.4；安装器0.3.14同SHA候选沿用已通过启动验证。
- 流程5：全部归档7z t及SHA、分卷限制、门禁／版权／备份边界、ffmpeg／Logo、1.6.5纯版本标记、04排除标记、个人窗口状态排除、私包安装器／Faster-Whisper占位和完整并集全部通过。1427个配置资源逐字节覆盖、11798个私包合并文件大小／CRC一致。个人keyframes／remember_size=no原样恢复。
- 实际包六组D3D11／Vulkan×SDR／HDR10／HLG持续视频、模式往返、窗口变化及暂停恢复，新偏好跨重启与私包默认真实启动均通过，无目标错误。结果见docs/modernization/repack-build-results-v1.6.5-20261101.json及repack-playback-v1.6.5-20261101.json。
- 附加探针保留：首次在首帧未呈现时注入硬解切换产生HEVC参考错误；无配置正常播放中切换未复现，修正测试为等待真实视频推进后同样切换／重启全部通过。原日志在tmp同轮目录保留，本轮未改初始化阶段切换，不宣称无缝切换认证。
- 流程6／7／7.1：原标签不移动，Git推送／GitHub上传／ModelScope同步均按本轮指令暂缓，不能称为已重新上线。8：本地构建及验收记录完成，build暂存归档后本地提交收尾；后续需用户明确恢复上传再处理同版本远端覆盖与标签策略。

## 2026-11-01 16:27 — 复核HEVC切换错误的实际影响

- 用户追问HEVC参考帧错误影响。复核原始日志后纠正之前“只在首帧前、属于测试过早”的过窄说明：choose组0.827s切换、1.609s重新显示画面；restart组1.073s已显示画面、1.794s切换后同样有参考错误。
- 影响为切换时新解码器缺少HEVC参考画面，可能跳过无法重建的帧并造成黑屏／停顿／跳画面；首组约0.8秒后重新显示画面，不能据此保证其它文件恢复时长或必然自动恢复。未观察到该两组崩溃。
- 正常画面推进后的三阶段选择／重启及六组持续视频复测通过，这不等于已经修复切换竞态，也不能证明全部解码切换安全。无配置中途切换基准未复现，问题归因与完整触发范围尚待进一步核验。
- 已修正候选报告JSON及版本记录的边界说明；本轮不改代码、归档或SHA，1.6.5本地候选仍未上传，原线上版本和标签不变。

## 2026-11-01 16:54 — 修复解码器安全重建与重新定位

- 用户要求修复 HEVC 切换解码器问题，并排查其他解码器。读取 AGENTS／STATUS 和现有 AV1 重载逻辑后确认：旧 `Hardware()` 在普通视频上直接 `set_property('hwdec')`，只有高分辨率 AV1 分支走重载。
- `decode-performance.lua` 统一在活动视频且可定位时执行安全重建：保存 `time-pos`、暂停状态、`vid`／`aid`／`sid`／`secondary-sid`、外挂音频／字幕文件，使用 `playlist-play-index current true` 重开当前项，并在 `on_load` 设置新 `hwdec`、原解码参数、原位置、暂停状态和轨道选择后恢复。
- 快速连续切换不再并发重建；最新请求排队到当前事务完成后执行。快捷键切换基于最近用户请求而非尚未完成重载的实际属性。不可定位流不直接破坏当前解码器，选择保留到下一个可定位文件。
- 新增 `tools/test-decoder-switch.py` 与 `tools/test-preference-store-stub.lua`，扩展 `tools/test-decode-performance.lua`。多组完整配置旧直切三轮中，各编码单次错误范围为 HEVC 0～228、H.264 0～1、AV1 0～3、VP9 0～3、既有 HEVC10 样片 0～402；每种编码均至少复现一次，证明问题不限于 HEVC且存在时序竞态。
- 新安全路径覆盖生成 HEVC10、H.264、AV1 10-bit、VP9 10-bit 及既有 HEVC10 样片：硬件→软件、软件→自动硬件、HEVC播放中切换、外挂字幕选择和位置恢复全部通过，目标错误为 0。完整配置原失败场景 `no -> d3d11va-copy` 安全重载后实际 `d3d11va-copy`、位置 0.0、无错误。
- `tools/test-playback-preferences.py`、`tools/test-hwdec-menu.py`（22项）、`tools/test-decode-performance.py`（4K AV1）、Lua loadfile、Python 编译、UTF-8／LF 和 `git diff --check` 均通过。结果见 `docs/modernization/decoder-switch-safety-20261101.json` 与中文报告；未构建、上传或移动原标签。
- 当前工作区保留用户 `uosc.conf` 的 keyframes 与 `window_size_position.conf` 的 remember_size=no，未改其值。源码修复尚未进入本地 v1.6.5 候选归档；如后续发布，必须先重建 01／04／私包并重新执行包级验收。

## 2026-11-01 17:18 — 1.6.5解码切换修复候选重新打包

- 发布流程3.1：完整阅读210行流程；fetch后远端无新提交；功能提交后master本地领先5个提交（含4个既有提交）。功能提交`a7234b0`仅含解码切换脚本、测试及专项报告；用户keyframes／remember_size=no排除。3.2：普通脚本修复，无Gate，流程与build脚本未改。
- 3.3／3.4：README安装结构未变；源码安全切换矩阵、偏好、22项菜单、4K AV1、Lua语法、UTF-8／LF及diff均通过。3.1不允许发布夹带未审阅改动，故先完成独立功能提交再构建。
- 4.1.1：02输入10473文件／4603603173字节，03输入5121文件／4714825519字节，最新时间与上轮一致；1.6.4与1.6.5的02两卷／03 SHA逐字节相同，7z t通过。4：重建01／04及私包，私包11798文件并集；安装器0.3.14同SHA沿用。
- 5：全部归档7z t、SHA、公开门禁、分卷大小、1.6.5纯版本标记、01 script-assets／ffmpeg、04排除项、默认exact／remember_size=yes、私包安装器／FW占位及完整CRC并集通过。1427个包内配置与源配置逐字节一致，源码decode-performance CRC `93DA2F08`在01／04／私包一致。
- 实际包六组视频和HEVC包内 `no -> d3d11va-copy -> no` 安全切换通过，位置均为0.0，无参考帧错误；安装器进程启动、主窗口句柄、正常关闭和退出码0通过。用户原偏好SHA恢复为uosc `dfa6a345…a545`、window `e753633f…bfd1`。
- 6～8：按用户“暂不上传”要求未push、未改远端标签、未上传GitHub或ModelScope，私包仅本地。release保留六公开资产、私包及SHA清单；旧候选在根backup。build暂存已归档到`backup/repack-v1.6.5-decoder-fix-build-staging-20261101-1718`，三类记录和构建报告已更新。

### 2026-11-01 19:27 — 1.6.5重载异常收尾修复与重打包准备

- 用户授权修复解码重载失败／取消后的状态清理，重打1.6.5公开分包及个人私包，暂不上传。已完整阅读AGENTS、HandShake与发布流程，INDEX不存在。
- 3.1：fetch后master领先origin/master 6条、落后0；仅两项个人偏好为原差异。新增脚本／测试会单独提交，禁止push、GitHub／ModelScope上传和修改现有v1.6.5标签。
- 3.2：普通Lua／测试修复；不改核心、运行时、构建脚本、包结构或版权边界，不触发Gate。3.3：STATUS与中文进度已记录；同版本候选验收后追加版本表，保留线上历史。
- 修复区分旧文件正常卸载与新加载失败，清除异常事务并隔离过期回调。真实回归发现关键帧偏好使恢复位置偏移，已增加仅重载期间的精确定位，恢复后还原原偏好。
- 3.4待验证：Lua模拟／真实加载失败／停止／换片、多编码切换和偏好回归；4.1.1复核全部02／03输入集合／CRC／大小／最新时间后复用1.6.4，重建01／04／私包；安装器0.3.14沿用。
- 5待完成：所有归档7z t及SHA、公开边界、纯版本标记、全配置覆盖、私包并集与安装器／FW占位、实际包六组视频与重载异常恢复。旧候选归档、个人偏好逐字节备份，打包后还原。
- 6／7／7.1按用户暂不上传指令跳过远端步骤；8本地验收／记录／暂存归档继续执行，不能称为已重新上线。

### 2026-11-01 19:32 — 重载收尾源码验收通过

正常／失败／停止／换片四类真实mpv回归、HEVC／H.264／AV1／VP9及既有HEVC样片切换、偏好保存、22项解码菜单和12-bit444 AV1参数恢复均通过；145个Lua语法与源码UTF-8／LF检查通过。02／03全部输入集合、CRC、大小、最新时间及来源／新归档7z t和SHA均通过，已逐字节复用1.6.4。此前功能测试全部已返回0，末尾diff仅因本轮记录多余空行失败，已修正，仅重跑语法／编码／diff收尾检查。准备提交实现并调用原脚本重建01／04／私包，暂不上传。

### 2026-11-01 19:43 — 1.6.5重载收尾本地候选构建验收完成

- 用户授权的重载失败／取消清理与精确恢复位置修复已完成，功能提交`ee41c2a`。已使用原脚本重建01／04及同版私包，02／03按4.1.1全输入CRC等核验后复用1.6.4，安装器0.3.14同SHA沿用。
- 3.1：fetch无远端新增，按功能／构建记录本地提交；暂不上传指令下不push、不移动原v1.6.5标签，master本地领先为预期。两项个人偏好逐字节恢复，未纳入提交或发行。
- 3.2：只改普通脚本／测试，不改核心、运行时、构建脚本、包边界或许可范围，不触发Gate；发布流程原件未改。3.3：STATUS／中文进度／版本同版候选记录已更新，README安装说明无需更改。
- 3.4：Lua模拟、真实正常／失败／停止／换片、多编码切换、偏好、22项解码菜单、AV1参数恢复均通过；145个Lua语法、源码UTF-8无BOM／LF及diff检查通过。旧文件正常卸载不提前清锁，过期回调不覆盖新选择；关键帧偏好下恢复1.000秒且还原hr-seek=no。
- 4／4.1.1：02的10473文件4603603173字节、03的5121文件4714825519字节，全输入集合／大小／CRC／最新时间未变；来源和新文件名7z t与SHA通过。包内README仍保留来源1.6.0／1.5.7，内容未重压。
- 5：全部逻辑归档7z t、SHA、公开门禁／分卷／备份／版权边界、版本纯标记、01 ffmpeg／Logo、04排除项、1427配置资源逐字节覆盖、11798私包并集／CRC、安装器SHA／有效窗口／正常退出、FW占位全部通过。
- 实际归档解压后D3D11／Vulkan×SDR／HDR10／HLG六组持续视频／模式往返／暂停恢复／窗口变化，以及正常重载／加载失败／停止／换片四类生命周期均通过。故障注入的缺失文件错误属预期，恢复阶段无新增目标错误；不作所有硬解后端实机认证。
- 6／7／7.1：GitHub／ModelScope未上传、Git未推送，原线上v1.6.5及标签`2c3606e`保持不变，私包严格仅本地。8：旧候选与build暂存已归档，根build不存在，release保留本轮产物和公开／私包校验单。
- 汇总：`docs/modernization/repack-build-results-v1.6.5-reload-cleanup-20261101.json`；私包逻辑解压体积5140982235字节（4.787913GiB），无新增大型依赖。

### 2026-11-13 19:48 — 《沙丘》同镜头亮度突变诊断

- 用户反馈《沙丘》DoVi P8 在同一镜头中无固定规律地整体亮度突变；本轮只诊断，没有修改播放脚本、配置或持久偏好，未使用 computer use。
- ffprobe 实取本地 26,598,334,964 字节片源：3840×1604、HEVC 10-bit、24000/1001fps、BT.2020/PQ，DoVi Profile 8 / compatibility ID 1（HDR10 兼容底层），RPU 有、增强层无；抽样帧静态元数据 MaxCLL=787、MaxFALL=239、母版峰值4000 nits。
- 最近播放日志为《沙丘》5914秒起播会话，显示 ASUS VG249Q1A、HDR unsupported、HQ sdr-acm、scRGB 80 nits；播放中目标峰值与传递函数未反复切换。dv-map 当前 dynamic，未见切换静态滤镜。
- 日志含190条 Dynamic tone map target 曝光变化记录，例如进程14.985秒 exposure=0.962x / scene avg=1.3 nits，18.479秒 exposure=0.629x / scene avg=217.7 nits，28.821秒0.706x；直接证明当前渲染路径会按场景统计/元数据改变全图曝光。不同日志点可能跨镜头，不把这些点冒充用户所见同镜头故障复现；尚无精确影片故障时间与同步帧证据。
- profiles.conf 的 HDR2SDR 启用 tone-mapping=auto、hdr-compute-peak=auto、decay=20、scene threshold=1/3。RPU 动态元数据与逐帧峰值分析都是后续对照变量；不能单凭这些选项认定GPU峰值分析始终实际运行，不能保证只关 hdr-compute-peak 就停止全部动态亮度调整。
- 现有 ALT+d / 画面→HDR→杜比视界映射 可切静态（忽略RPU）；该选项会保存偏好。无窗口/无配置、vo=null、软件解码、同片5914秒两帧对照均exit=0：默认输出dolbyvision/bt.2020/pq；format=dolbyvision=no输出bt.2020-ncl/bt.2020/pq，确认本片可用HDR10底层作对照。此对照只验证路径与滤镜，不是GPU亮度故障视觉复现。
- 建议用户先用现有静态入口对照同片；若仍跳，再临时 set hdr-compute-peak no，进一步排查场景分析/核心动态曝光。代价是失去相应动态亮度适配，不应当作所有HDR内容的全局默认修复。
- Git pull --ff-only 返回 Already up to date；master领先origin/master 8条。保留既有STATUS、架构文档、uosc/window_size_position个人偏好等修改；仅新增本轮HandShake诊断记录，无提交、推送、发布或构建。原日志证据已存本地backup，避免后续播放覆盖。
- 原日志备份：`backup/dune-brightness-diagnosis-20261113-194855/mpv-original.log`。

### 2026-11-13 20:04 — 澄清80 nits来源与动态跳变机制

- 80的单位是nits，不是bit。color-target.lua:408–414 的 SDR ACM 分支明确固定 target-peak=80、hdr-reference-white=80，未按面板报告的270 nits自适应；此值用于规范化SDR scRGB工作空间，Windows在SDR Advanced Color下将线性1.0解释为显示参考白，不代表物理面板仅能或实际输出80 nits。微软Advanced Color文档支持此区分。
- 原生检测脚本另读系统SDR白位，换算公式level/1000*80；该检测值与SDR ACM分支固定80是两件事。固定80有色彩空间依据，但这不能单独证明HDR→SDR观感或物理亮度标定已最优。
- 核对libplacebo 0d043c7源码：测量值经IIR平滑后可由scene threshold加速至直接采用当前值；color_map优先保留作者动态元数据，仅用测量值补缺。动态target按scene_avg直接计算曝光，未在该计算块另设时间限速。因此测量平滑不保证所有RPU/曝光变化都平滑，不能把“动态”理解为必定缓变。当前二进制含dirty标记，源码用于解释机制，具体用户事件仍须同步帧/参数捕获。
- 未修改生产配置或代码，仅补充问答诊断记录。

### 2026-11-13 20:13 — 实际GPU四组对照定位SDR动态曝光

- 用户追问80跨设备的依据，并要求确定动态调整触发环节。保持同一本地《沙丘》5914–5959秒、D3D11/auto-safe、HQ SDR ACM等价输出（scRGB、target-peak/reference-white=80、contrast=inf、contrast-recovery=0）、无配置/声音、最小化force-render/untimed，仅改变RPU和hdr-compute-peak开关；四组均exit=0，未使用computer use。
- 对照：RPU+auto，118条曝光记录，0.629–0.962；RPU+no，3条，0.942–0.944；去RPU+auto，116条，0.630–0.962；去RPU+no，0条动态target日志。实际输出矩阵/峰值Shader与reference.txt完全相符；源元数据内容序列四组相同，观察回调时间最多相差0.042秒（一帧），不宣称逐帧回调完全同步。
- 定位现有日志的大幅变化主路径为GPU逐帧亮度分析→动态target全图曝光。只关RPU不能消除这一变化，后续排查优先峰值分析/阈值，不再优先只关RPU；RPU仍会影响映射曲线，不能说毫无作用。
- 进一步RPU/auto下对照场景阈值1/3和0/0：前者118条、后者217条；起播0.962→0.629的直跳变为0.962、0.960、0.958、0.956…渐变，确认场景快速响应会加快曝光调整。更多日志不代表更多闪烁。最大跳变在初始化，不能冒充用户播放中同镜头事件；用户未提供具体异常时间，尚无那一帧视觉/光度复现。
- 80结论：当前脚本固定80有scRGB/SDR ACM参考归一化依据，可以在相同输出语义下跨设备使用；不是显示器实测峰值，也不能单凭标准保证HDR→SDR映射对所有屏幕最优。HDR或无ACM需另分支，不可将80当所有模式的普适物理峰值。
- 样本命令、原始日志、reference.txt、actual.txt、summary.json在backup/dune-brightness-isolation-20261113。四组初始化重复RPU警告均53条，不能作为本次差分原因；自动profile hook失败为verbose日志，不是渲染error。只增加本地诊断与HandShake记录，未改生产代码/配置/偏好，无提交/推送/发布。

### 2026-11-13 20:42 — HQ 系统参考白与逐帧曝光修正完成

- 用户授权修正高色准管线，并提出80可作信息缺失兜底。保留输出所需的scRGB语义，SDR ACM改为读取有效Windows系统SDR参考白（10–10000、排除NaN/无穷/无效值），将同一来源显式传入target-peak与hdr-reference-white；缺失时才回退80。EDID/驱动最大亮度不是当前SDR参考白，不自动用270替代。当前实机系统仍报告80，因此使用系统80、没有走兜底。
- HQ统一默认hdr-compute-peak=no，继续使用片源元数据；该参数纳入原有事务/外部覆盖/恢复逻辑。标准模式仍为auto；用户临时手动开启被识别为会话覆盖，重选HQ恢复默认。没有关闭RPU、改动片源、核心或标准模式默认画质。
- quality_status区分渲染目标元数据、系统参考白与显示器峰值报告，显示系统/80兜底来源；不再把80描述成面板物理峰值。仅修改color-target.lua、quality_status.lua、color-target.conf及相应回归。
- 新增FATE风格固定样本tools/fate/samples/hq-sdr.json、参考输出tools/fate/ref/hq-sdr、说明和真实mpv测试tools/test-hq-sdr-fate.py。复用既有D3D11/Vulkan原始FP16交换链读回，无测试应用、无computer use。两后端各4项（独立sRGB EOTF灰阶、固定PQ灰块/周围20→1000nits稳定性、白位有效/缺失和显示身份切换、手动覆盖/标准恢复）均PASS，actual与ref逐字一致；像素容差0.002，读回标尺0.0001。
- 既有色彩状态故障注入测试补齐mock API并加入120系统白/无效值/兜底恢复/模式策略检查，原生mpv执行通过；HDR生命周期、Lua语法和UTF-8/LF检查通过。
- 原《沙丘》5914–5959秒同片段，以新color-target +真实display-color/display-info实取系统报告，sdr-acm成功、无峰值分析Shader，曝光仅0.944→0.942→0.944；之前baseline范围0.629–0.962。保留作者元数据的小变化，不宣称关闭所有电影明暗变化，仍无用户未提供时间点的那次异常帧一对一复现。
- 重要纠正：调试期间截图路径产生约2.54倍差异，后续原始交换链auto对照未复现；不把截图的独立重渲染当作日常播放/auto必然过曝的证据。最终显式查询方案以来源清晰为依据，输出由原始GPU数值验收。未采用相对linear切换或额外归一化Shader，避免改变协商与字幕输出。
- 原始记录/已校验临时Frida wheel与隔离依赖在backup/hdr-sdr-fix-20261113，不进入播放器运行目录/公开包。验证汇总verification.json，实际FATE夹具在tmp/modernization/hq-sdr-fate。没有物理面板光度/ICC校准，不保证未测试设备实测色准。
- git pull --ff-only为Already up to date，master仍领先8；保留已有个人配置/架构文档改动。未提交、推送、打包或发布；本轮无版本变更。

### 2026-11-13 20:58 — 追溯GPU分析默认值并确认RPU动态数据实际参与

- 用户质疑为何已有杜比动态元数据仍开GPU峰值分析、是否负收益。git blame确认hdr-compute-peak=auto/99.995/20/1–3在最早可追溯基线92085e5（2026-07-20）已存在。2026-10-06报告以640×360 HDR10开关性能/亮度变化为由保留auto；2026-10-12的16组独立数值参考验证了算法实现一致性，没有证明真实DV内容采用额外GPU分析更接近作者意图。不得把沿用默认值说成已针对本片证明色准收益。
- 固定libplacebo 0d043c7源码核对：libav_internal.h:1054–1056将DV L1 max_pq/avg_pq映射为max_pq_y/avg_pq_y。renderer.c:1231–1233仅在两类动态统计同时完整时跳过分析；colorspace.c:1862–1871按字段保留作者值并用GPU统计补缺。后续1956–1958的全图曝光优先scene_avg、缺失才回退PQ平均。RPU提供的PQ统计未被删除，但GPU补出的线性scene_avg可主导额外曝光。曲线的nominal_luma选择仍优先使用有效PQ动态数据（colorspace.c:865–869）。因此“杜比完全未利用/GPU必然算错”均超出现有证据；已证实策略对当前片源不合适。
- 同帧实证：实际本地影片5915.535秒，HQ/hdr-compute-peak=no，RPU保留；D3D11原始GPU源平面SHA、PTS完全一致，仅将libplacebo tone_map_metadata依次设any/hdr10/any。输出最大线性差0.4833984375，恢复any后差0.0且输出哈希一致。证明杜比动态亮度数据确实参与曲线映射；此差值不是色差/物理准确度指标，切换hdr10选择也没有删除RPU色彩重建或关闭其所有其他影响。
- 固定样本manifest、结果、reference.txt/actual.txt在backup/dovi-metadata-consumption-20261113，输出逐字匹配。首轮含真实display-info DLL的附加探针初始化未完成，已核对自有PID后终止；最终使用同一已知SDR条件注入的隔离进程成功验证，不把未完成探针算通过。未使用computer use，不附加用户播放进程。
- 当前实现保持上一轮HQ元数据优先/禁额外峰值分析策略，GPU分析仅留手动兼容入口；没有为本次问答额外改渲染代码或强制丢弃RPU。标准模式仍保留原auto。仅补充记录，未提交/推送/发布。

### 2026-11-13 22:30 — 本地mpv核心升级完成，采用通过双后端回归的20261110

- 用户明确要求升级mpv核心。按HandShake/AGENTS/当前STATUS读取基线；git pull --ff-only为Already up to date，保留今天HQ修正及此前个人配置/架构文档等差异。旧版为shinchiro20261008，mpv v0.41.0-1107-g36bf3d529 / libplacebo7.374 / FFmpeg5d4755f7d。
- GitHub连接器与上游API核实latest为20261111；直链/资产接口下载超时，改用安装器已内置gh-proxy.com通道，所有归档与GitHub发布资产SHA-256一致。只下载已有预编译构建，没有触发GitHub Actions或自行构建。
- 20261111 mpv v0.42.0-38-gbcde6b93c / libplacebo7.391在本机Vulkan输出黑帧，原始交换链、未附加探针的截图、持续播放/关闭异步均复现；D3D11通过。该构建未保留为活动核心。
- 最终采用shinchiro20261110 x86_64：mpv v0.42.0-19-ga61f6c3ab、libplacebo v7.387.0 (v7.387.0-21-gba9cf89-dirty)、FFmpeg N-128718-gb2b543c07。归档34140764字节，SHA256=143a2e810cbe36d556d5c7040f08940472bb76b4873829e865ee883de64841b5；7z解压成功、完整输入hash通过。
- 成套备份/替换6项：mpv.exe、mpv.com、d3dcompiler_43.dll、mpv/fonts.conf、doc/manual.pdf、doc/mpbindings.png。旧版完整保留backup/core-upgrade-20261113/old，原/新/被拒候选SHA见replacement-manifest.json。项目installer/updater、用户配置、HQ策略、独立FFmpeg/Python/VapourSynth运行库未被上游包覆盖。
- D3D11/Vulkan HQ原始FP16输出FATE共8项与ref逐字匹配；状态事务、HDR入口生命周期通过。最终根目录文件与通过验收的stage-fallback逐字节SHA一致。完整活动配置的隔离副本（资源目录只读复用，files/cache/script-opts隔离）中，两后端均真实播放原沙丘片段，1秒内PTS推进1.001秒，输出sdr-acm，RPU max-pq=0.60928 / avg-pq=0.300122，GPU峰值分析关闭，暂停恢复和standard/HQ往返通过，无Lua/配置解析目标错误。
- README本地核心说明已更新，项目版本仍1.6.5，已有release归档没有重建或替换。已完整阅读发布流程；核心运行时变化属于3.2 Gate，本轮仅本地升级，不执行发布/打包/推送，不修改发布流程；未来发布须按Gate由用户决定流程修订/豁免。
- 结果backup/core-upgrade-20261113/upgrade-result.json；原/新version、归档、候选及清单均保留，可按old目录逐路径回退。本轮未使用computer use，未提交/推送/发布。

### 2026-11-13 22:37 — 核对核心升级后的字幕组件变化

- 用户反馈字幕观感似乎变化，询问升级内容。本轮只核对，不改字幕样式或回退组件。旧/新真实二进制日志确认：libass 0.17.5-11-gf61db567→0.17.5-24-gfada3a69；HarfBuzz14.6.0→15.1.0；FriBidi1.0.17→1.0.18。字体提供器两版均DirectWrite(with GDI)。
- 两版--no-config --list-options的sub-*、blend-subtitles、image-subs-hdr-peak逐项比较无差异；不能把0.42发行说明中早已包含于旧开发构建的默认值变化再算成本次变化。项目mpv.conf字幕字体/字号/描边未修改。
- mpv/fonts.conf仅移除弃用~/.fonts与~/.fontconfig两条路径，当前DirectWrite字体选择不走Fontconfig，未由此替换字体。新日志仍选HarmonyOS_Sans_SC与Bold。
- libass固定提交比较共13条提交，其中shaper复用字体/shape plan及只使用OpenType HarfBuzz shaper，另有边界检查与CI更新；不将CI提交作为主动构建/执行。具体用户观感是否来自文字排版、缩放、亮度或字幕轨仍需同帧/同轨信息，不以组件升级直接断言特定变化原因。报告backup/core-upgrade-20261113/subtitle-components.json。

### 2026-11-13 23:56 — v1.6.6发布请求与强制Gate检查

- 用户授权Release、Z+1，目标1.6.6；发布流程第2节版本号已由用户递增规则明确，无须再确认版本号。
- 3.1：git status清单已核对；git fetch origin成功，master领先8/落后0，无远端未合并改动。功能/构建/结果提交、同步与标签待Gate后执行；不夹带个人偏好及无关未跟踪目录。
- 3.2：命中mpv核心升级Gate（旧v0.41.0-1107-g36bf3d529→v0.42.0-19-ga61f6c3ab，libplacebo7.374→7.387，FFmpeg更新；字幕libass/HarfBuzz/FriBidi随核心更新）。按明确条文停止打包/发布，待用户决定本次豁免或流程修订；未自行改发布流程。
- 3.3：本次方案/检查写入STATUS与中文进度；版本记录、README发布内容和纯版本标记待Gate后更新，当前仍1.6.5。
- 3.4：引用已完成的双后端8项FATE、Lua状态/生命周期、完整配置沙丘持续播放/模式切换验收（backup/core-upgrade-20261113/upgrade-result.json）；不将其冒充尚未构建的1.6.6归档验收。字幕观感原因尚未同帧确定，不宣称字幕修复。
- 4：只读审核01/04脚本覆盖：mpv.exe、mpv.com、d3dcompiler_43.dll、mpv/fonts.conf、doc/manual.pdf、doc/mpbindings.png均由原01脚本覆盖；HQ两Lua脚本/配置由01/04原配置复制覆盖。无需为这些修改改变打包脚本/包边界。02/03复用核验尚未开始；安装器沿用0.3.14须复核。旧1.6.5私包缺失不作复用，本次必须新建1.6.6私包。
- 5：未构建1.6.6，归档完整性/SHA/公开门禁/全功能覆盖/版本标记/分卷/实际包播放/私包并集等均待执行，不能记为通过。
- 6/7/7.1：未提交、打标签、推送、创建Release或上传GitHub/ModelScope；待Gate获准且全部公开/私包构建验收完成后执行。目标公开资产仍六项，私包禁止公开上传。
- 8：发布尚未执行，结果提交/镜像核验/暂存收尾待后续完成；本轮仅记录检查与明确阻塞。发布流程原件保持不变。

### 2026-11-14 00:08 — 用户豁免核心升级Gate，继续v1.6.6发布

- 用户明确回复“豁免，继续发布”，本次3.2 Gate已获豁免，后续构建/上传/推送获得授权；发布流程原件不变。
- 02/03全输入集合、大小、CRC和最新时间与上次验收相同，来源/新归档7z t及SHA通过，逐字节复用1.6.5（包内README保留1.6.0/1.5.7）。安装器0.3.14源码无变化，沿用既有候选。
- 构建前新增Vulkan像素复测发现根路径黑帧、同hash干净路径正常；正在排查AMD Vulkan可再生驱动缓存，不把尚未通过的复测记为通过。

### 2026-11-14 00:16 — v1.6.6实际包播放及核心复核通过

- 实际01/02/04解压包的双后端8项FATE与固定参考逐字一致；六组真实视频及四种解码重载生命周期均通过。根路径缓存故障排除后源核心同样通过FATE，不以仅PTS推进替代像素检查。
- 147 Lua语法、修改源码UTF-8/LF、色彩事务/HDR生命周期及播放偏好九组通过。初次Lua语法命令误将路径作为待执行脚本，已改为只loadfile解析并全部通过；未将诊断命令失败算代码失败。
- 01约130.8MiB、04约5.1MiB生成；私包尚在压缩，归档门禁和SHA未完成，尚未上传。安装器0.3.14同SHA真实启动及正常退出码0。

### 2026-11-14 00:21 — v1.6.6流程3～5全部验收通过，准备6～8

- 3.1：fetch无远端未合并改动，功能提交08e50c2已审阅；既有8条本地提交纳入本次发行。个人偏好已恢复，不关本次的架构/清理文档及.workbuddy-ai保留原样。
- 3.2：用户明确“豁免，继续发布”，本次核心升级Gate获豁免；发布流程原件未改。3.3：STATUS/中文进度/当前1.6.6版本记录及README更新，旧版本历史保留；纯版本标记1.6.6。
- 3.4：147 Lua语法、修改源码UTF-8/LF、diff、色彩状态/HDR生命周期、偏好九组通过；实际包FATE八项、双后端×三类视频六组、四类解码生命周期和私包默认启动无目标错误。
- 4：使用原子包入口重建01/04/私包；02/03按4.1.1从1.6.5原样复用，全输入集合/大小/CRC/最新时间及来源/新7z测试/SHA均通过。内部README来源1.6.0/1.5.7已说明。安装器源码无改动，沿用0.3.14同SHA且本次窗口/退出通过。
- 5：每个逻辑归档7z t、全部资产SHA、公开门禁/备份/版权/分卷限制、01 ffmpeg/Logo、04排除Logo/标记、版本标记逐字节正确、个人窗口状态排除、1427配置逐字节覆盖、私包11798并集大小/CRC和11801文件/安装器SHA/FW仅占位全部通过。SHA记录release/SHA256SUMS-v1.6.6.txt及私包独立清单，版本记录已录入。
- 6/7/7.1：下一步执行构建记录提交/标签/推送/六公开资产GitHub上传并核SHA/正式Latest/ModelScope同步。全部公开及私包构建和验收已经完成，未提前上传，私包禁止上传。GitHub连接器缺少Release及二进制资产上传能力，后续使用已登录gh CLI；不使用GitHub Actions或computer use。
- 8：发布结果、远端同步和build暂存归档待上传后收尾。报告release-build-results-v1.6.6.json、release-playback-v1.6.6.json、release-decoder-lifecycle-v1.6.6.json已写入docs/modernization。

### 2026-11-14 00:37 — v1.6.6发布完成，流程6～8收尾

- 6：功能08e50c2、构建记录c701e06已提交，v1.6.6标签指向c701e0683c944ab08ce61b4d938960cd401e6566；master/该标签已推送并核对，未移动旧标签。此前8条本地功能/记录提交随master同步；无关原有改动未纳入。
- 7：GitHub六项公开资产先上传草稿，全部名称/数量/大小/SHA与本地一致后转正式Latest；非草稿/非预发布、无重复资产或私包。Release Note仅本次更新，每行严格[更改]格式；README随master同步，更新01+04说明及核心/HQ策略。
- 7.1：ModelScope AerithDream/mpv-vanta-edition的v1.6.6/六项公开资产已同步；每项匿名下载状态200或206，Content-Length/Content-Range总大小与本地一致。上传白名单仅六项，未上传私包；保持历史目录，不删除远端其它版本。
- 8：根build已按校验绝对路径移动至backup/release-v1.6.6-20261114/build-staging；release保留01/02两卷/03/04/安装器/私包及两类SHA清单，安装器publish原产物保留。STATUS、中文进度/版本表和release-results-v1.6.6.json更新，准备提交并推送结果收尾。
- 用户的keyframes、1600x900和remember_size=no已逐字节恢复；现有架构清理文档与.workbuddy-ai继续保留。工作树仅这些原有差异可保留，不将其误称本轮发布遗留或全树干净。
- 缓存处理补充：本机AMD VkCache的52个parc及旧portable_config/cache/shaders_cache保留在本轮backup；仅重建可再生缓存，未改系统HDR/驱动设置/播放历史。新核心及实际包D3D11/Vulkan像素FATE通过，不将早前根路径黑帧直接归为上游核心普遍回归。

### 2026-11-14 11:58 — 实施通用过载追赶与现有解码协调

- 用户要求尝试实现参考帧追赶，随后明确否定仅AV1的分阶段交付，要求通用、协调优化；已改为通用软件解码策略，并验证AV1/H.264/HEVC/VP9及D3D11/Vulkan。
- 开关默认关闭；开启后持续落后触发nonref，恢复完整解码采用迟滞/最短驻留/指数退避；与硬解菜单共用安全重载事务，保留位置、轨道、暂停、线程预算和参数所有权。仅保存用户开关，不保存临时nonref。硬解、不可定位、帧内编码和依赖完整输入的时域滤镜不主动降帧。
- 已加入纯策略固定输入/参考输出FATE、真实多编码往返测试；原解码事务模拟回归已通过，真实测试进行中。预编译核心不修改，不触发构建/发布；当前线上仍v1.6.6，本轮没有发布授权。
- git pull --ff-only已同步；保留原有架构/清理文档、两项个人偏好和.workbuddy-ai，不更改系统或用户播放进程。原生产文件基线保留backup/overload-catchup-20261114/before。

### 2026-11-14 12:48 — 通用过载追赶及跨脚本协调完成

- 用户“尝试给mpv做一下该策略”授权实现；后续“不要首版先支持…一步到位…协调优化”已落实为通用软件解码及共同事务，不限定AV1。现有并行优化预算不再增加，参考帧临时模式与用户解码策略分别持有，仅新增overload-catchup用户开关的可靠保存。
- 进入/恢复/退避判定拆到overload-policy.lua，固定快照/参考输出验证；decode-performance.lua共用硬解与参考帧串行控制，保留轨道/暂停/位置/文件选项及其原所有权，快速用户硬解可抢占自动事务。停止/换片/外部参数均有保护，文件专用/CLI参数优先；无音轨使用墙钟差。
- 原地直接set+seek在四种编码都产生参考帧错误，证据保存未采用。最终同一核心批次先暂停、撤视频、定位，再设置文件局部模式/恢复原视频并精确定位，以playback-restart确认；20秒无首帧时回退安全文件重载。手动关闭恢复完整解码，不持久化nonref。长GOP仍有重新预解码停顿，不包装成无缝切换。
- 实机边界发现并修复：画质撤轨时原先误清空临时模式所有权，现等待视频恢复后再还原；起播徽标在VO空窗screenshot-raw失败，现color-target发布输出重建状态，解码事务提前发布忙碌，徽标取消/延后截图并等待新帧。状态表只在值改变时发布，避免4Hz菜单重建。
- 真实FATE：AV1/H.264/HEVC/VP9×D3D11/Vulkan往返/暂停轨道保存/硬解隔离/换片与重启，加双后端快速关闭/硬解/停止/替换/显式跳帧/无音轨/HQ标准切换，共22用例，10行规范化输出与ref逐字一致；另针对存储关闭+CLI开启完成14边界复核。纯策略4行通过；所有相关源码148 Lua语法、UTF-8/LF及diff通过。
- 原偏好九组、正常/失败/停止/换片四种解码重载、色彩状态及HDR入口生命周期、HQ原始GPU FP16八项FATE，以及徽标亮场/暗场单线程/取消三组通过。没有把失败探针或错误计数排除后冒充通过。
- 自然过载最终采用默认线程预算与完整HQ：D3D11关闭/开启正常统计段末尾AV差13.257739/-0.000246s、开启最大0.079670s；Vulkan12.960273/-0.000008s、开启最大0.052451s。两后端两组日志音频欠载均0，解码error均0。开启组后30秒降低为0.25倍速确认恢复，这一恢复段不进入正常速度性能统计。源7680x4320/yuv420p10、HQ、rgba16hf/scRGB和线程选项在三种状态一致。
- 同步误差与停顿单列：进入/恢复D3D11 3.617/4.499s，Vulkan3.954/3.248s。固定32/32的早期对照更长预热并有音频欠载，保留原数据，未推广；真正生产策略不加线程/队列、不降低像素精度，通过省略部分非参考画面减少工作。
- README、配置注释、状态页、菜单、FATE说明/固定样本/参考输出、两测试驱动及自然对照工具均更新，专项说明和JSON结果落盘。回滚基线含原decode/偏好/菜单/色彩/徽标文件；个人偏好逐字节核验保留。版本/Release不变，无提交/推送/发布授权动作，建议功能审阅后再提交，不夹带原有无关改动。

## 2026-11-14 13:23 — 过载追赶跟进：默认本片保持与持续干预

- 默认改为 `catchup_recover=no`：进入后本片保持参考帧模式，避免低延迟被误判为全帧解码余量并反复重建；用户关闭、换片或明确选择硬解恢复。可显式配置自动恢复，仍保留原驻留／退避。
- 补齐完整解码持续掉帧触发：2秒至少3帧／5%，持续1.5秒且近期仍增加；只在完整模式判定。参考帧模式持续落后750ms达2秒，可在同模式限频重新定位，不撤轨／不改跳帧参数／不重建解码器；10/20/40/60秒间隔。状态区分模式切换／模式内同步次数。
- 策略FATE九行、真实核心24用例/12行通过，细化瞬态保护后以最终源码再跑双后端持续掉帧／保持／重复同步，解码器打开次数不增加。偏好九组、重载四种生命周期、色彩/HDR及140个scripts/modules Lua语法、Python AST与UTF-8 LF通过。
- 原OP 4K12-bit444/内封ASS/完整HQ/日常预算：双后端都进入并保持nonref，降到0.25倍后仍保持；自然未发生模式内同步，重复同步由固定快照真实核心验证。音频欠载关闭/开启D3D11=4/2、Vulkan=2/2，未解决音频稳定性。D3D11关闭组最大声画差285ms仍累计掉帧670，确认只看350ms声画差会漏检；不把掉帧单独等同CPU解码瓶颈。
- VSP固定commit源码核实：8K libdav1d CFR在独立关键包处落后>250ms进入、<75ms退出，DoSeek恢复完整解码；无本片保持记忆。切换替换上下文，不整文件重载或全局回溯定位，未测其具体停顿时长。
- 最近用户日志没有nonref（切换数全0），不能据此否定更早事件。关键帧跳转控制目标精度；hr-seek-framedrop控制精确跳转到目标前的中间解码，独立于播放过载追赶。保留用户关键帧偏好及overload-catchup=true/hwdec=auto-safe，不擅改。
- 报告及SHA已更新docs/modernization/overload-catchup-results-20261114.json；最终日志和样本在backup/overload-followup-20261114。HandShake沿用已读AGENTS/STATUS；INDEX不存在。git pull --ff-only无新增。仅本地修改，未提交/推送/打包/发布，线上仍v1.6.6；无computer-use/Actions，原无关差异保留。

## 2026-11-14 13:28 — 开关记忆与切换停顿澄清

- 只读复核源码及旧8K日志：用户保存overload-catchup=true会跨启动/换片启用自动监测，每个新视频仅reference=false从全帧开始，不需要重新打开菜单。
- 纠正“重建3～4.5秒”的口径：这是切换至播放恢复总耗时，包含全局精确定位/预解码/输出恢复。D3D11日志5.467s已选定新解码器、5.648s解码格式、8.954s输出重配、9.077s首帧；定位从5.986s关键位置跨至8.913s。未独立插桩，不把总时间归于上下文创建。
- VSP在当前独立关键包处打开新上下文再替换，不全局回溯/主动暂停整个播放，近无感体验有实现依据。当前Lua撤轨+定位比其成本高；核心内关键包切换才是直接优化方向，尚未实现。
- 说明/结构化报告已补充，无播放代码和偏好变更，无新增测试/提交/推送/发布。

## 2026-11-14 13:52 — 着色器缓存维护实现与installer分发

- 用户明确不改mpv核心，要求缓存清理机制；后续指定两个清理脚本放installer并随发布打包。实现installer/clear-shader-cache.ps1和installer/mpv-清理着色器缓存.cmd；portable_config/scripts/shader-cache.lua仅负责菜单和状态。工具→缓存维护提供普通清理、额外AMD Vulkan缓存重置、查看结果。
- 独立任务先预检，等待全部标准mpv/mpvnet实例及明确请求父进程退出，再重新枚举最后写入的缓存。只逐文件移动到根backup/shader-cache，含原路径/SHA清单；占用或重解析点子项跳过报告partial，根/祖先重解析点与越界路径拒绝。用户历史/进度/偏好/ICC/GLSL保留，不每次启动自动清理。
- AMD模式额外处理LOCALAPPDATA/AMD/VkCache根的编号parc，属于共享驱动缓存，菜单与离线入口明确影响其他应用。测试LOCALAPPDATA重定向到夹具，没有清空当前用户真实驱动缓存。自定义mpv缓存仅接受config/cache/shaders_cache及子目录，外部路径拒绝；不处理NVIDIA/Intel驱动缓存。
- 固定文件样本/参考输出11行通过；真实Windows文件锁/目录联接/多实例等待/退出新增缓存/重复请求/中文引号路径、旧0.41和当前0.42核心/无可选读取模块、D3D11/Vulkan实际清理后重建通过。141 Lua语法、PS解析、Python AST、UTF8 LF、原色彩/解码单元及diff通过。WindowsPS5.1以UTF8显式载入，避免系统代码页误解析；状态原子替换。
- 01既有installer递归复制收录两入口；04构建脚本已补显式复制及缺失检查，实际执行复制片段逐字节核验，私包既有01/04并集继承。已完整阅读发布流程，未改原件；04构建脚本变更将命中正式发布3.2评估，本轮不是发布任务，未构建归档/提交/推送/上传或提升版本，线上仍v1.6.6。
- 文档README、tools/fate/README、docs/modernization/着色器缓存维护-20261114.md和shader-cache-results-20261114.json；实际输出tmp/modernization/shader-cache-fate，日志已复制backup/shader-cache-maintenance-20261114。git pull --ff-only无新增，起始多项本地过载追赶/个人差异保留；无computer-use/Actions/核心变更。

## v1.6.7发布准备（2026-11-14 13:58，Asia/Shanghai）

- 用户授权发布Release、Z+1并“门禁通过”；当前正式1.6.6，目标1.6.7。根AGENTS、发布流程全篇、STATUS与HandShake已读，git pull --ff-only无新增；v1.6.7标签不存在。
- 3.1工作区：master与origin一致；本地过载追赶/缓存维护及文档待审阅提交；原架构清理文档、uosc/window个人差异和.workbuddy-ai保留，不夹带。待按功能→构建→结果分次提交。
- 3.2：04脚本新增两个installer文件显式复制，用户本轮明确放行；不改流程原件/核心/运行时/包数量与顺序，无Actions或computer-use。
- 3.3：标记与版本记录提升1.6.7，保留1.6.6完整历史；README已含新功能与01/04交付说明，STATUS及中文进度追加。
- 3.4：既有功能FATE通过，正在复核最终源码与实际归档；审阅发现同模式同步退避计数上限需由3调4，保证10/20/40/60秒，已补固定参考覆盖60秒封顶。
- 4/4.1.1：重建01/04及私包；02/03先全输入集合/大小/CRC/时间/来源完整性及SHA核验后才复用。5：所有归档边界/完整性/版本/完整覆盖/实际包播放与新功能/安装器/私包并集待执行。6～8：尚未提交、上传或发布，全部验收后推进。
- 偏好逐字节备份backup/release-v1.6.7-20261114/personal；临时构建发行默认后finally恢复。私包必须仅本地。

## 2026-11-14 14:13 — v1.6.7全部构建及验收完成

- 6：功能提交9e7d57f已包含源码、测试、installer入口和版本准备；构建记录将由独立提交承载。标签尚未创建，上传未开始。
- 5：全部归档、公开边界、版本/分卷、完整配置覆盖、私包并集/安装器/FW占位/SHA通过；实际公开包色彩/播放/解码/新功能与私包默认启动通过。
- 1.6.7私包3038059228字节、SHA 744d2974bdf96d2ded5f8c9fe7b2966bb68302926c4afae449eefd110d3ec433，仅本地。02/03 source 1.6.6 unchanged；核心与安装器沿用。无Actions/computer-use。
- 下一步仅在构建记录提交、标签/分支同步完成后上传；上传清单固定六项公开资产。

## 2026-11-14 14:29 — v1.6.7发布完成，流程6～8收尾

- 6：功能9e7d57f、构建记录6e0dd87已提交；v1.6.7标签指向6e0dd87c76ebbc5c1d82c42c1928158daefabe49，master/标签已推送并核对，旧v1.6.6标签未移动。无关架构/个人差异未提交。
- 7：六项公开资产先上传草稿，名称/数量/大小/SHA通过后转正式Latest；非草稿/预发布、无重复或私包。Release Note仅四条本次功能，格式符合[新增]/[更改]。
- 7.1：ModelScope AerithDream/mpv-vanta-edition的v1.6.7/六项同步，每项匿名HTTP 200/206且大小一致；上传白名单仅六项，历史版本未删除，无私包。
- 8：build已按校验绝对路径移动至backup/release-v1.6.7-20261114/build-staging；release保留六项公开资产、私包及两类SHA清单。STATUS、中文进度/版本表和release-results-v1.6.7.json更新，准备提交结果收尾。
- 个人关键帧、1600x900/remember_size=no及overload-catchup=true/hwdec=auto-safe逐字节恢复；无GitHub Actions/computer-use。

## 2026-11-14 20:44 — v1.6.7同版本替换发布完成

- 用户要求撤回未发布 Punch 路线并替换今天发布；功能提交16368dd、构建记录7fc6482已推送master，v1.6.7标签未移动。
- 01/04与同版私包重建，02/03/安装器0.3.14沿用；149 Lua、UTF-8/LF/diff、7z完整性、公开边界、1429配置逐字节覆盖、11802私包并集、HQ/实播/解码/过载/缓存FATE及私包实启通过。
- GitHub v1.6.7仍为正式Latest，01/04已同名覆盖；六项名称/数量/大小/SHA一致，无重复或私包。Release Note追加“杜比视界映射状态提示精简为动态/静态，移除防御性后缀”。
- ModelScope v1.6.7/01、04已替换，六项匿名HTTP 206及大小核验通过；私包仅本地，未上传。
- 旧01/04/私包硬链接留档backup/release-v1.6.7-defensive-replace-20261114/old-release；个人偏好逐字节恢复，原有架构文档和.workbuddy-ai未夹带。报告release-build/release-results同名替换JSON。
- 环境说明：实际包测试首次在GPU readback处发现临时Frida依赖目录缺失；随后用Python 3.12临时安装frida 17.26.3完成HQ FATE，未进入播放器、公开包或私包。后续维护测试仍应优先使用隔离依赖目录。

## 2026-11-14 22:33 — HQ HDR→SDR 偏暗静态审计

- 读取根 AGENTS、HandShake、STATUS 与色彩实现/既有 FATE；INDEX 不存在，git pull --ff-only 无新增。
- 记录 HQ 统一禁峰值检测、对比恢复差异和 ACM 白位/目标的待验证边界；明确缺少独立 HDR→SDR 亮度验收，不能将固定 PQ 灰块输出稳定当作亮度映射准确。
- 用户正在游戏且不可测试，未启动 mpv/FFmpeg/GPU 或性能测试；未改播放配置。仅新增静态审计报告并更新 STATUS/中文进度，未更改版本/发布资产，未提交推送。
- 同片根因及修复效果未验证；后续遵循固定输入/参考输出 FATE，用户允许测试后继续。

## 2026-11-14 22:35 — 接受 HDR→SDR 偏暗归因纠正

- 用户明确指出此前提及的逐帧峰值检测等不是原因；撤回先前主因排序。参数差异的静态存在不能证明图像偏暗的因果关系。
- 修正当前快照及审计报告；原22:33会话记录保留作为历史。仍未定位根因，未启动任何播放/GPU测试，未改播放配置、提交或发布。

## 2026-11-14 23:59 — HQ HDR→SDR 静态源峰值实测完成

- 用户“可以检查了”恢复运行授权；同片原帧/冻结FFV1/双API固定灰阶独立参考验证1000母版边界对比97内容边界的压暗差异。生产输出80及峰值检测/对比恢复均保持。
- 新增静态元数据FATE脚本/样本/ref及README、实测报告/结果JSON，更新静态报告与中文进度。新6项/原8项通过，后续完成Python AST/UTF8 LF/diff检查；没有改生产色彩脚本、主配置或用户偏好。
- VSP读取INI与随包DLL无窗数值探针，使用固定源码解释策略；未GUI操作或VSP交换链回读，未作物理色准结论。源峰值自动修复尚未实现，需要限定静态HDR→SDR并验证缺失/错误MaxCLL及动态HDR隔离。
- 首轮Frida detach等待只影响自有诊断，改为先退出播放器后脱离；最终诊断进程已结束。无提交推送/构建发布，原个人配置/架构文档等未夹带。

## 2026-11-15 00:11 — HQ MaxCLL 优先修复验收

- 新hdr-content-peak.lua/conf按用户指令优先动态读取MaxCLL；quality_status/主色彩注释/README同步。15项新固定参考、原8+6项和三组Lua回归通过，原片和完整脚本隔离实启及模式往返通过。
- 原始母版1000保留、自动渲染97、目标80、D3D11VA和暂停保持。原生显示检测与Frida回读分开验证，诊断进程均已结束；没有系统显示/核心/版本变更。
- 报告与JSON已写。148 Lua语法/Python AST/UTF8 LF/diff检查；真实动态HDR/HDR桌面端到端与面板测量未作本轮验收。未提交或发布，原有个人差异保留。

## 2026-11-15 00:16 — v1.6.8本地打包准备

- 用户授权Z+1公开分包及个人私包，明确暂不上传发布；完整流程逐项检查已写当前快照。普通脚本修复不触发3.2；核心/脚本/安装器/包结构不改。
- 版本1.6.8及中文版本表准备，原1.6.7历史保留。个人偏好备份，开始02/03输入及来源完整性核验；01/04和私包全部验收后停在本地待发布状态。

## 2026-11-15 00:30 — v1.6.8本地公开包及个人私包全部验收完成

- 01/04及同版私包新构建；02/03全输入/CRC/时间/来源与新文件完整性/SHA核验后原样复用v1.6.7；安装器0.3.14无源码变化同SHA沿用。
- 全部归档/门禁/版本/分卷/1431配置全覆盖、11804私包并集、安装器SHA及FW占位通过。实际包MaxCLL15/HQ8/完整实播6组、私包默认启动及持续视频通过，150 Lua与编码/AST/diff通过。
- 个人偏好逐字节恢复，build安全归档；release保留所有本地产物及两份校验单。报告与版本历史/中文进度同步，准备本地构建记录提交。
- 用户明确暂不上传发布：未创建标签、推送、创建GitHub Release、上传GitHub/ModelScope，线上仍v1.6.7。原个人/架构工作区差异未夹带；无Actions或computer use。

## 2026-11-18 23:16 — HQ HLG 暗边交换链复核

- 用户提出由 mpv 接管量化。原始交换链在 Windows 合成前已有 NaN，优先处理 HLG 着色器零亮度奇点，后续回归使用固定 HLG 黑色边缘样本和 FATE 参考输出。
- 临时 FFV1 样本字节核对失败后改用 FFmpeg 原始 YUV 冻结帧和显式源标记。Git `pull --ff-only` 显示已同步，本轮更新状态与进度记录，无提交或发布。

## 2026-11-18 23:40 — HQ HLG 黑边修复与本机核心切换

- 核对 `20b98c635a84...c2cf6e7` 比较结果为 ahead 14、behind 0。用独立配置及原始交换链验证候选。完整配置首轮探针 IPC 超时，普通启动正常；重测补齐暂存目录的 LuaSocket 运行库后完整配置双后端通过。
- 根目录核对候选和原文件哈希，备份并替换三项不同文件，三项内容相同的配套文件沿用。根目录 `mpv.com --version` 已确认新核心，D3D11／Vulkan 完整配置复测含 uosc 菜单合成。证据见忽略目录 `tmp/modernization/hlg-edge-mv3tx9tx/active-smoke.json` 及 `tmp/modernization/hq-hlg-black-edge-fate/baseline.txt`。
- `python -X utf8` 执行 `tools/test-hq-hlg-black-edge-fate.py`、`tools/test-hq-sdr-fate.py`、`tools/test-hdr-static-metadata-fate.py`、`tools/test-hdr-content-peak-fate.py`。Frida 由 `PYTHONPATH` 指向 `backup/hdr-sdr-fix-20261113/deps`。两类 HLG 样本的实测限于交换链及 uosc 合成前后，未测面板发光。
- `master` 与 `origin/master` 同步，测试和记录留在工作树。本地核心位于 Git 忽略路径。保留原架构文档、窗口偏好及未跟踪文件的本地差异。无提交、打包、发布、GitHub Actions 构建或 computer use。

## 2026-11-18 23:50 — v1.6.9 发布前置检查

- 第 2 节确认 Z+1 为 1.6.9。第 3.1 节已获取远端，分支同步并核对工作区；发布提交和标签待 Gate 决定。第 3.2 节确认 01 Base 使用根目录的新核心，私包合并该 01，触发核心更换 Gate。
- 第 3.3 节已记录发布范围与暂停原因，版本记录待 Gate 通过后更新。第 3.4 节已有活动核心完整配置双后端读回及 35 项色彩回归，发布候选复测仍待执行。第 4–8 节待 Gate 决定；公开和个人私包均须构建并验收后才开始上传公开资产。

## 2026-11-18 23:52 — v1.6.9 获准继续发布

- 用户回复“豁免”，第 3.2 节核心更换放行。远端复核仍同步，安装器及公开包构建脚本无差异。开始核验 02／03 的全部输入与源归档，准备 01／04 和个人私包。

## 2026-11-19 00:04 — v1.6.9 构建和验收完成

- 功能提交 `908763a` 收录 HLG FATE 和版本标记、README 说明。01 Base 新增的二进制内容差异限于核心及配套手册，04 Config 差异限于发行说明；已逐项对比 v1.6.8 归档。个人工作区差异仍未暂存。
- 第 3.4 节实际包 HLG 6 项、HQ SDR 8 项、PQ 静态元数据 6 项、MaxCLL 15 项、双后端六组完整播放、原片 uosc 交换链读回、150 份 Lua 全部通过。第 4／5 节归档完整性、版本标记、SHA、公开边界、私包并集与实际启动均通过。记录在 `backup/release-v1.6.9-20261118/`，构建暂存已归档至其 `build-staging/`。

## 2026-11-19 00:23 — v1.6.9 正式发布及镜像验收

- 第 6 节将分支和单个新标签原子推送，标签 `v1.6.9` 固定指向 `0ef332ef1f99560085e05943f0c2b190f0466377`。第 7 节草稿整套上传并核验后再转正式 Latest，发布时刻为 00:21:40 Asia/Shanghai，无重复资产。
- 第 7.1 节 ModelScope 公开目录完整核对，六项匿名下载均 HTTP 206，字节数和 CDN SHA-256 一致。第 8 节结果写入机器记录及中文日志，旧标签和历史镜像版本保留。本机 `release/` 保留公开产物、私包及两份校验单，`build/` 已清理。工作树输入仅保留发布前的架构文档、个人窗口偏好及本地未跟踪文件差异。

## 2026-11-26 19:48 — 8K AV1 卡顿未触发过载追赶

- 核对现有 mpv 日志、保存偏好及脚本 Eligible 门槛。D3D11VA 在延迟和掉帧判定之前进入「硬解保持完整解码」分支。同片用独立 IPC 和配置副本复播，硬解零切换，软解进入 nonref。
- CLI 缩小参数被 HQ 配置覆盖的那组数据不参与缩放对照。使用 IPC 设置后逐样本确认参数生效。采样及日志位于忽略目录 `tmp/modernization/validation/`，汇总为 `wild8k-20261126.json`。既有过载策略 FATE 与固定参考九行一致。
- `git pull --ff-only` 已同步。这轮只修改状态及项目进度记录，活动配置、播放器核心和原有本地差异保留。无提交或发布。

## 2026-11-26 20:00 — 软硬解过载追赶与杜比视界换片提示

- 用户要求硬解和软解都可触发追赶，并取消换片时重复出现的杜比视界映射 OSD。实现于 `decode-performance.lua` 和 `dv-map.lua`，同步追赶配置说明、README 和 FATE 参考。
- 过载策略 FATE 九行与真实核心 FATE 26 用例／14 行通过。硬解两条验证覆盖持续掉帧进入、实际减半、硬解及输出格式保留、暂停保护、同解码器重新定位、关闭和换片移除自有滤镜。Lua 语法、Python AST、UTF-8/LF 和 diff 检查通过。
- `git pull --ff-only` 已同步。变更留在本机工作树，保留既有用户差异和偏好。无发布、打包、GitHub Actions 构建或 computer use。

## 2026-11-26 20:12 — 硬解追赶改用真实非参考帧或限频同步

- 根据用户对固定截半的反馈，按核心实际行为拆分硬解路径。重用了安全参考帧事务与现有重新定位限频，不引入输出抽样滤镜。
- 策略 FATE 11 行、真实核心 FATE 26 项播放生命周期和 16 项帧数测量均通过，真实 FATE 与固定参考 16 行一致。Lua 语法、Python AST、UTF-8/LF、Git diff 检查通过。自然复播首轮采样跨启动重建，硬解属性暂不可用，复核以就绪样本及完整同步回调为准。
- `git pull --ff-only` 已同步。工作树保留原用户差异和播放偏好，未提交或发布。

## 2026-11-26 20:58 — 本地重编 AV1 nonref 进度

- 双上游提交已锁定，官方归档中的 FFmpeg AV1 目标文件与同提交 raw 源码逐字节一致。构建已准备隔离 MSYS2 依赖、保留 HLG 修复的 libplacebo、候选配置副本、帧摘要验证。静态字体和渲染库链接顺序已修正，编译、候选验证及活动核心替换仍在进行。

## 2026-11-26 23:10 — 最新核心重编、AV1 nonref 验证与安装

- 上游复核仍为 mpv `1eab28e7b5`、FFmpeg `94cafa1805`。用户要求改用能效核后，新增依赖、候选核心干净全量链接和所有回归均限制在逻辑处理器 12–15、`-j4`，未继续使用大核。
- 候选核心正确动态链接 `lua51.dll`，并启用 Sixel、subrandr、Vulkan、D3D11VA、VapourSynth 和 JavaScript。依赖检查仅剩系统 DLL、`lua51.dll`、`vulkan-1.dll`。
- FATE 生命周期 26 项、双后端帧数 16 项、策略 11 项及 HQ HLG 双后端通过。AV1 `192→189`，保留像素摘要完全一致；完整配置无 GPU 启动和根目录安装后的版本检查通过。
- 原片整段帧头只有 286／6448 张新可见图像可被判为非参考帧，占 4.44%；另有 2744 张 `show_existing_frame` 展示已有参考。该数据表明补丁语义正确，但不能把 8K 卡顿全部归因于非参考帧。
- 旧核心、构建脚本、日志和验证摘要位于 `backup/core-upgrade-20261126-av1-nonref/`。新核心已安装。CS2 占用 GPU 时未执行会污染结果的真实 8K 性能复播。无提交、打包或发布。

## 2026-11-29 15:25 — 本地高码率播放内存实测

- 同片 1080p59.94 H.264 SDR，容器约 48.69 Mb/s。mpv 完整配置副本、1600×900、D3D11VA 直解与 gpu-next/D3D11，第 15／30／55 秒的私有工作集约 693／785／877 MiB，解复用缓存约 177／265／349 MiB。后向缓存可借未使用的前向额度，默认总量接近 350 MiB。
- 同窗口和解码路径，关闭可回退缓存并保留 1 秒预读为约 543 MiB。只移出副本的 fonts/osd、保留脚本与字幕字体后约 193 MiB，减少约 350 MiB。活动配置启动产生 8 次 libass 字体初始化，每次含约 35.3 MiB 的打包 OSD 字体。关闭自带脚本的对照仅初始化一次，约 117 MiB。空配置 D3D11VA 对照约 95 MiB。前一核心在完整配置、短预读对照约 490 MiB，日志有 7 次 OSD 字体初始化。
- 2 秒预读、64／16 MiB 额度且禁用缓存借用的实播对照在第 25 秒约 545 MiB，解复用缓存约 29 MiB。VSP Full 1.2.1 使用独立副本和已保存 3FP／VS 路线，启动后第 20–40 秒私有工作集约 293–295 MiB。采样通过 Windows PSAPI，VSP 启动后读盘增速与原片码率一致。
- 原始 IPC、Windows 内存采样和 libass 日志留在忽略目录 tmp/modernization/dsc4038-memory/。仅使用 CLI 和现有诊断工具，播放选项均作用于隔离副本。git pull --ff-only 已同步，工作树保留原有未提交差异。

## 2026-11-29 15:41 — OSD 字体共享已安装并完成复测

- 核心补丁 tools/patches/mpv/osd-shared-fonts.patch 以 mpv 1eab28e7b5 为基线。同一字体目录的 OSD 图层共享 ASS_Library，独立保留渲染器和轨道。运行时切换目录保留仍在使用的旧字体库，最后一个使用者销毁时释放。字幕继续独立管理字体。
- 原片完整配置、1600×900、D3D11VA／gpu-next，第 15／30／55 秒私有工作集分别由 715／807／897 降至 475／566／656 MiB，节省约 241 MiB。第 55 秒缓存均为 348.80 MiB。OSD 字体文件加载从 56 次降到 7 次，Noto 从 8 次降到 1 次。短预读对照由 545 降到 293 MiB。
- 固定输入和参考输出的 OSD FATE 12 行通过，包含与旧核心逐像素相同的 10 张软件截图。D3D11／Vulkan 的 uosc 菜单区域分别逐像素相同，HQ HLG 双后端 6 项通过。正式目录完整配置复播无 Lua 错误，使用该轮采样作为最终数据。
- 重用 Windows MSYS2 UCRT64 的增量构建，限制逻辑处理器 12–15 和 Ninja -j4，保留 11 月 26 日的 FFmpeg AV1 nonref 和 libplacebo。根 mpv.exe SHA-256 为 a94cd9e51373b9d7bb0c5598ba3ded7c3d60aa288d962652fbb8233ccda39ccc，mpv.com 与旧版逐字节一致。旧核心备份在 backup/core-osd-shared-fonts-20261129-153914/，构建、实播和像素记录位于 tmp/modernization/osd-shared-fonts/。
- master 已与远端同步，工作树保留本轮前的未提交差异。新增补丁、FATE 样本和固定参考随源码保留。本轮为本机更新。

## 2026-11-29 16:16 — 全范围 BT.709 原片的 SDR 对照

- 对照用户截图左侧 FFF.Player 2026.11.25（5efa9fc8）与右侧 mpv，实际 IPC 暂停点 1396.311583 秒。帧为 8 位全范围 BT.709 YUV，mpv 输入全范围 BT.709／BT.1886，D3D11VA 硬解、HQ SDR ACM／FP16 scRGB，HDR 关闭。FFF.Player 对应版本的 SDR 直出源码和截图数值一致。
- 独立用全范围 BT.709 矩阵、BT.1886 零黑位参考及 sRGB 编码复算对齐截图。低梯度区域平均绝对误差以 8 位码值计，mpv 对 BT.1886→sRGB 约 0.26，对原 RGB 直通约 7.02，FFF.Player 对直通约 1.01，对 BT.1886→sRGB 约 6.61。输入 RGB 通道码 20／64／128 的截图中位数，左侧 20／64／128，右侧 7／53／121，参考 7.3／53.5／121.0。
- 按 HDTV SDR 参考观看条件，右侧更贴近 BT.1886。结论限定于所测信号和截图，面板光学表现需另测。原始采样位于 tmp/modernization/dsc4038-sdr-compare/comparison.json。此次只读查询活动播放器和独立解码原片。

## 2026-11-29 16:44 — 同一 SDR 原帧的标准与 HQ 输出对照

- 冻结 DSC_4038.MP4 1396.311583 秒的原始全范围 YUV 帧，D3D11 960×540 实际交换链读回。当前核心空配置自动输出和套装标准模式均为 RGB10A2／DXGI 色彩空间 0（sRGB），低梯度区域的原片 RGB 通道码 20／64／128 输出等效 19.94／64.06／127.87。
- 隔离实例按活动 HQ 的实测色彩参数复现 FP16／DXGI 色彩空间 1（线性 scRGB）；同样三档折算为 sRGB 码值 7.25／53.53／120.99。与上一轮桌面截图一致。活动模式、文件和 Windows 显示设置保持原样。
- 标准模式匹配本机空配置自动行为。HQ 的 BT.1886 解释匹配 HDTV 参考，不能从播放器标签推定所有 SDR 相机拍摄素材的监看意图。记录 tmp/modernization/dsc4038-sdr-compare/route-readback.json。

## 2026-11-29 18:05 — HQ 普通 Rec.709 SDR 保留 RGB 码值

- 按 3FP 普通 Rec.709 直通约定收窄 HQ 的色彩转换范围。见 https://github.com/Lake1059/FFF_Project/pull/60 。保留范围归一化、Y′CbCr 解码和独立画质选项。有明确转换依据的素材继续使用对应的色彩管理。
- 修改 portable_config/scripts/color-target.lua、README.MD、tools/fate/README.md、工具的既有 HQ SDR 固定输入／参考以及 Lua 色彩事务测试。对照确认 D3D11 的显式 ACM 输出选项在 Rec.709 与 FP16 间切片时会强制重建 VO。改为以色彩提示协商，保留 HDR 输出配对故障注入。
- 本机核心运行 python -X utf8 tools/test-hq-sdr-fate.py、tools/test-hdr-content-peak-fate.py、tools/test-hq-hlg-black-edge-fate.py；分别通过 16、15、6 行固定参考。Lua 色彩事务及脚本语法通过。真实同帧的隔离读回与完整便携配置复播通过，未改当前实例和桌面设置。MaxCLL 回归通过，HDR→SDR 仍采用既有 mpv 曲线。
- 接续同一工作树，master 与 origin/master 已在本轮起始同步。保留已有差异，本轮未提交或发包。

## 2026-11-29 18:36 — 按原版 3FP 对照并安装静态 HDR→SDR

- 复核 3FP 2026.11.25 正式发布内核和上游源码。沿用 3FP 203 nit 源纸白下界，目标读取 Windows SDR 参考白并独立回退到 80 nits。Windows 本机实际读数为 80；3FP 保存配置同为 80，无法据此推断设置历史。
- 新增配对 mpv／libplacebo 源码补丁和固定色块 FATE。相关配置为 portable_config/scripts/color-target.lua、hdr-content-peak.lua。保留阶段性的静态路径范围，动态视频沿现有策略。直接使用 mpv 的 bt.2390 对相同色块最大相差 325 个码阶，配对方案的生产路由最大相差 1。
- 小核 12–15、Ninja -j4 本地构建。新核心保留 FFmpeg 94cafa1805-vanta-av1-nonref 与 OSD 字体共享，仅依赖系统 DLL 和随包 lua51.dll。Windows D3D11／Vulkan 均实测。使用新核心实际执行 tools/test-hq-3fp-static-hdr-fate.py 12 项、旧 HQ SDR 16、MaxCLL 15、HLG 6 及 OSD 12 行。Lua 色彩事务、Lua 语法和补丁可应用性通过。
- 证据见 tmp/modernization/hq-3fp-static-hdr-fate/actual.json、tmp/modernization/hq-3fp-alignment/full-config.json 及 mpv-native-algorithm-deltas.json。旧核心备份路径见快照，安装仅本机。master 与 origin/master 同步，保留已有未提交差异。

## 2026-11-29 19:32 — 复核并安装 SDR 桌面的高精度 HQ 链路

- 复查 mpv／libplacebo 配对补丁、3FP 原版 VideoRenderer.cpp 及生产路由。3FP 的 ColorMode 2 在动态 SDR 曲线之前输出绝对亮度。新增经典 SDR／ACM 的 HDR10+ 分支和 HDR 直出固定色块对照。修正 Lua 中 P5 在 ACM 等分支可能被重新打开静态开关的问题，补全输出失败后的 SDR 选路和 HDR 位深依据。修订 README 中旧版回退顺序。
- 原 12 位样本是 10 位码左移。补入 Y=800、801、802、803 的中性灰，以固定参考检验两后端的每个通道均有四个递增结果。新 FATE 总共 44 项，另有经典静态 HDR 12 项、兼容 HQ SDR 16 项、MaxCLL 15 项、HLG 6 项及 OSD 字体 12 行，均从已安装核心通过。Lua 事务、补丁可应用性亦通过。
- 真实 SDR ACM 和日常配置副本复播 P3、HLG、P5 与原片。窗口连续，原片恢复 D3D11VA。另用 FFmpeg 在 4kHdrVividDemo.mp4 第 1 秒核验 CUVA 005.1 元数据，本机复播走 PQ 基层；P7 选择静态时启用 dv-static，P5 同一选择下维持杜比路径。证据位于 tmp/modernization/hq-3fp-output-fate/ 的 actual.json、installed-portable-wcg.json、installed-dynamic-bases.json。
- master 工作树还有此前的本地改动。本轮仅本机安装，未提交或发布。

## 2026-11-29 19:50 — HDR10+ 多窗口、Vivid 与逐场景亮度信令

- 更新 tools/patches 中的 mpv 和 libplacebo 配对补丁。mpv 从 FFmpeg 原始帧 side data 读取窗口、锚点、源峰值，跟随帧入队并在重置时清除；流头声明 HDR10+ 时支持最多 60 帧沿用。libplacebo 按曲线参数缓存查找表，按源图坐标混合窗口，保留 SDR ACM 的 FP16 及静态、ICC、杜比既有路线。独立的稀疏 SEI 60 帧边界尚无固定样本验收。
- 纠正此前 HDR10+ 测例：原“active”膝点在恒等线上方，3FP 实际拒绝。新样本另提供有效 1／2／3 窗口，核对原版动态应用计数，FFmpeg showinfo 独立确认目标亮度确为 400 nit。Vivid PQ／HLG 用真实 T.35 消息及正式 3FP D3D11 读回取固定参考。
- 已安装核心的输出回归 75 项全部通过。动态组经典 SDR 最大误差 1 个 10 位码，ACM 最大线性误差 0.001355，HDR scRGB 所测色块误差 0。三段 1000、1010、1040 nit 顺播时，原版及本核心均仅发送 1000 和 1040 两次，保留 1000 nit 母版和 200 nit MaxFALL。Windows 实际 SDR ACM 复播 4kHdrVividDemo.mp4 确认 D3D11VA／FP16 和系统白 80 nit。参考与读回见 tools/fate/ref/hq-3fp-dynamic、tmp/modernization/hq-3fp-output-fate/actual.json、upstream-dynamic.json、upstream-scene-signal.json、installed-signal-calls.json、installed-real-vivid.json。
- 本地 MSYS2 在小核 12–15、Ninja -j4 构建，配对补丁正反向检查、Lua 事务与文本检查通过。无发布、提交或推送。

## 2026-11-29 20:25 — 已安装 HQ 着色器优化并复核稀疏 HDR10+

- 复核原版 3FP 5efa9fc8 的 HdrProcessor 和输出参考。固定色块直接沿用原参考。独立的 144 帧 B 帧样本含 3 个稀疏 SEI。HEVC 解码器会重复上一份解析结果，单测用按 PTS 清理的真实滤镜构造缺失帧，流级声明阳性用单独的 codecpar 诊断构建提供。最终回归覆盖普通流、声明流、重复元数据、刷新和跳转。
- 生产入口复测 75 项颜色与信令、12 项静态 HDR、16 项兼容 SDR、15 项 MaxCLL、6 项 HLG 黑边和 12 行 OSD 字体结果。附加读回覆盖稀疏元数据；Lua 色彩事务与配对补丁正反向检查通过。真实输出设备为 SDR ACM，系统白 80 nit。模拟 HDR 仅在交换链验证。
- 在相同显示、窗口及配置副本下交错播放。最终安装版 Vivid 的各 GPU 阶段中位数之和从 2.458 到 2.556 ms/帧；更早一轮以同一着色器测试，从 2.685 到 2.468。两轮的颜色输出阶段均下降。整帧 GPU 和 CPU 收益尚不稳定。安装版原片控制组从 0.933 到 0.932 ms/帧。原始读数、前后核心和备份见本页顶部。

## 2026-11-30 20:04 — VantaInstaller 减少重复下载大包

- `git pull --ff-only` 已同步到 `e6a8134`。核对 v1.5.7、v1.6.0、v1.6.9 和 v1.6.10 的 GitHub Release 摘要及实际 02／03 说明。v1.6.10 的大包内容分别来自 v1.6.0 和 v1.5.7。
- 更新升级规划、下载、扫描、校验和覆盖安装入口，按整包处理分卷。来源无法确认时保守下载该已装扩展，自动升级只扫描本次计划。安装中断标记在扩展成功解压后清除。
- `python -X utf8 tools/test-vanta-upgrade-fate.py` 通过固定输入与参考输出 12 项。既有 `RescanRegression` 的权限、真实 aria2 下载和重扫全部通过。`dotnet build VantaInstaller/VantaInstaller.slnx --configuration Release --no-restore --nologo` 零警告、零错误。UTF-8 无 BOM／LF 和 `git diff --check` 通过。
- 安装器源码和测试已改，现有用户配置未改。未发布或修改版本号。

## 2026-11-30 20:27 — 同版安装器覆盖前置检查

- 完整阅读《发布流程.md》，逐项预检记录见本页快照。已锁定 v1.6.10 及安装器 0.3.14 同名覆盖，并核对旧资产和公开归档。私包重打于独立暂存事务，安装器使用 `bf1a6b8` 自包含发布结果。旧正式私包仍在 `release/`，上传尚未开始。

## 2026-11-30 20:31 — 同版安装器与私包验收通过

- 私包 `mpv-full-private-v1.6.10.7z` 为 3051757863 字节，SHA-256 为 `a1e8d732bec0c97f1d07390b9a73e719bfe133fd6d2d2032092bc02f3c1f7b36`。`7z t`、11804 项公开并集、版本字节与 Faster-Whisper 占位均通过。除安装器外，私包 11806 个文件与前一份的路径、大小和 CRC 完全一致。
- 单文件安装器 `VantaInstaller-win-x64-v0.3.14.exe` 为 69712218 字节，SHA-256 为 `ab8d3e02b4daef9deeb551a5bd6658487fb6154a61fbb9e8f624f80b5f6d8463`。从私包实际提取的 EXE 与发布候选摘要一致。新旧产物、校验单及临时证据分别保存在 `release/`、`backup/installer-refresh-v1.6.10-20261130/` 和 `tmp/installer-refresh-v1.6.10-final/`。公开上传尚未开始。

## 2026-11-30 20:33 — v1.6.10 安装器覆盖及私包重打完成

- 第 6 节：功能提交 `bf1a6b8` 和构建记录提交 `5e7c107` 已推送。现有 `v1.6.10` 标签仍指向 `72dbde7`，只更新同名安装器资产。
- 第 7 节：GitHub 正式 Latest 的六项资产逐项核对字节数及 SHA-256。新 EXE 为 69712218 字节，SHA-256 `ab8d3e02b4daef9deeb551a5bd6658487fb6154a61fbb9e8f624f80b5f6d8463`。发布说明增加一键升级行为变化。无重复资产或私包。
- 第 7.1 节：ModelScope 同名覆盖完成。六项路径、匿名 HTTP 206、完整文件大小和 CDN SHA-256 逐项通过。
- 第 8 节：个人私包为 3051757863 字节，SHA-256 `a1e8d732bec0c97f1d07390b9a73e719bfe133fd6d2d2032092bc02f3c1f7b36`，仅在 `release/` 保存。旧 EXE、旧私包和旧校验单保留在 `backup/installer-refresh-v1.6.10-20261130/`。构建暂存已移出 `build/`，两份个人配置差异仍在本地。结果见 `docs/modernization/release-results-v1.6.10.json`。

## 2026-12-05 12:34 — v1.6.11 升级新特性缺失（input.conf 被跳过）

- 用户报告本机 VantaInstaller 跟进 v1.6.11 后新特性没有出现。核对临时升级目录、`backup/portable_config-20261205-104627` 与 04 包：01／03 已落地，`.vanta-version=1.6.11`，但 `portable_config/input.conf` 仍为 v1.6.10（`7F5285518B687CE65DAF94C91B481152F4675FA1BF27747A62D861BA1EC6988C`）。
- 04 包 288 个文件仅有 `input.conf` 不一致；该文件包含 v1.6.11 新增的 `Ctrl+Alt+R` CB1 轮转、`Alt+F` Qwen 识别及 Qwen 设置菜单。`VantaInstaller` 源码 `UpgradeFiles.Apply` 明确跳过已存在的 `portable_config/input.conf`，导致升级后旧 `sub_fastwhisper` 绑定保留。
- 已恢复 04 包内 `input.conf`（242503 字节，SHA-256 `EF4948192FE4BF07802CA0381B196D74BA5EE9FAA4E6E52D2203A271FDFF3CB1`），并删除/隔离旧 `sub-fastwhisper.lua`、`sub_fastwhisper.conf`、`Faster-Whisper-XXL`、`build-03-fasterwhisper.ps1` 到 `backup/retired-fastwhisper-20261205/`。启动探针、Qwen runtime 与 04 包逐文件核对通过。
- 安装器源码修复：`UpgradeFiles.cs` 不再跳过 `input.conf`，保留 `files`、`sub_qwen.conf`、`audio_passthrough.conf`；新增 `UpgradeFilesFate`、`tools/fate/samples/vanta-upgrade-files.json`、`tools/fate/ref/vanta-upgrade-files`、`tools/test-vanta-upgrade-files-fate.py`。两项 FATE 和 Release 构建通过。安装器版本仍 0.3.15，未发布。

## 2026-12-05 12:42 — VantaInstaller 后台安装页面导航修复

- 问题原因是一键升级运行中离开安装页后，`StartInstall()` 的 `IsRunning` 分支直接返回，既不回到进度页也不提示；下载任务本身仍在后台继续。
- 已改为在安装运行时切入安装页第 4 步并复用同一个 `InstallViewModel`，不重置进度和日志；安装进行中点击卸载也回到安装页。`Cancel()` 现在会检查安装页实例而非当前可见页面。
- 新增 `vanta-navigation` 固定样本/参考输出 2 项（首页、设置返回安装页），既有升级 FATE 13 项、Release 构建和现代化检查全部通过。安装器版本仍为 0.3.15，未发布。

## 2026-12-05 12:48 — VantaInstaller v0.3.16 候选构建

- 已完整阅读《发布流程.md》。只构建安装器候选，不创建 Release、不上传；安装器修复不触发大改动 Gate。工作树仍未提交，正式发布前需按流程分组提交。
- 发布产物：`VantaInstaller/publish/win-x64/VantaInstaller-win-x64-v0.3.16.exe` 与 `release/VantaInstaller-win-x64-v0.3.16.exe`，69,714,739 字节，SHA-256 `C68DF7AC0866AC9D692EB6C962D01355EE0B12BFD8F8109B4A9F7FB4D80E5033`。未替换已发布的 v0.3.15。
- 验证：单文件独立目录启动并正常退出，PE FileVersion `0.3.16.0`；完整 RescanRegression、全部 FATE、Release 构建和现代化检查通过。未上传 GitHub／ModelScope。

## 2026-12-08 19:00 — 过载追赶误判修正

- 用户提供 3FP 作者修复测试版 `C:\Users\maxzr\Downloads\FFF.Player.exe`；PE ProductVersion 为上游提交 `a8b51be2d34ded10a341fd474a2effed1fc2c949`。对照该提交与父提交，旧判定以“解码后未呈现比例”推断解码浪费，修复版区分确认解码瓶颈和呈现瓶颈，并要求解码供帧低于需求。
- 本地根因确认：`overload-policy.lua` 的持续掉帧路径只使用 `frame-drop-count`，该属性为 VO 掉帧；在低声画差下达到 2 秒 3 帧／5% 即进入 `nonref`，无法区分显示节律、字幕、缩放或渲染压力。已新增 `estimated-vf-fps` 供帧门禁，阈值为片源帧率×速度的 90%，指标缺失时不凭掉帧进入；持续声画落后路径保持原触发。
- 代码：`portable_config/script-modules/overload-policy.lua` 新增 `supply_deficit` 并接入完整解码判定；`decode-performance.lua` 透传输出帧率并新增 `catchup_supply_ratio`；`decode-performance.conf` 增加 0.9 默认值及注释。未改解码器切换事务、硬解隔离、恢复退避或用户偏好。
- 固定回归：`tools/fate/samples/overload.json` 扩为 13 个策略用例，新增“呈现掉帧但解码有余量不进入”“输出帧率缺失时不凭掉帧进入”；`tools/fate/samples/overload-playback.lua` 回放 `estimated-vf-fps` 传感；`tools/test-overload-fate.py` 增加仅 VO 掉帧断言。`tools/test-overload-policy-fate.py`、`test-overload-fate.py` 双后端及 16 行参考全部通过，AV1 帧数仍为 `192/189`。
- 实播：120 fps、640×360、H.264，`video-sync=display-resample` 与 60 Hz 覆盖，约 9 秒累计 383 次 VO 掉帧，`avsync` 约 0、`estimated-vf-fps` 保持 120；过载追赶保持 `default`。4K 12-bit 4:4:4 AV1 软解样本 30 秒内进入 `nonref`，降至 0.25 倍速后恢复 `default`；状态序列 `default,nonref,default`。证据在 `tmp/modernization/overload-catchup-20261208/`。
- 文档：README、`tools/fate/README.md`、`docs/modernization/过载追赶与解码协调-20261114.md` 已同步新判定。`python -m py_compile`、Lua 语法、JSON、`git diff --check` 通过；未提交、未推送、未打包、未发布，未使用 computer-use 或 GitHub Actions。

## 2026-12-08 19:24 — 统计 OSD 固定字号

- 用户反馈统计 OSD 在 CPU／GPU 样本出现后多一行并重新计算字号，画面跳动。复现：完整配置、1280×720、`stats-font_size=30`，首次排版 `canvas_height=320.000000`，原生 GPU 数据到达后变为 `332.444444`；根因是原布局把 CPU 与 GPU 标题放在同一行，显卡条目只在采样成功后追加。
- 修复：CPU 固定独占第一行；GPU 从第二行起固定占位，采样未完成时按已识别且未排除的显卡名称显示“采样中/采样中”；采样完成后只替换该行文字。`layout_lock` 保存本次面板首次测高的画布与字号，后续重绘不重算；切页、搜索、窗口／OSD 尺寸变化、自动字号开关及关闭面板时清除。
- 固定样本：`tools/fate/samples/stats-layout.json`、`tools/fate/ref/stats-layout`，运行 `python -X utf8 tools/test-stats-layout-fate.py` 通过。采样前 GPU 行数为 0、完成后为 1，两次画布高度均为 `332.444444`。完整配置同片实测首次及采样完成后均为 `343.111111`（scale `0.839378`）；截图在 `tmp/modernization/stats-layout-fate/`，可见打开时 CPU 与 GPU 已分占两行。
- 回归：`python -X utf8 tools/test-stats-lifecycle.py`、stats Lua 语法、FATE Python 编译均通过。README、`stats.conf`、`tools/fate/README.md` 与 `docs/modernization/统计OSD固定字号-20261208.md` 已同步。未提交、未推送、未打包、未发布。
- 用户要求不要抢占当前前台桌面。最终两项 GUI 回归改在 Win32 独立桌面 `VantaStatsLayoutTest`／`VantaStatsLifecycleTest` 中运行，均退出码 0；当前前台进程标题在测试前后完全一致，未发生桌面切换。运行器与输出仅保存在忽略目录 `tmp/modernization/stats-layout-fate/`。

## 2026-12-08 20:34 — 3FP 准入池、动态池与 level 初始档位

> 本节描述的 AV1／4K／8K／level 收窄方案已被 22:40 的严格重制取代，不再代表当前实现。

- 用户询问 3FP 的 8 帧缓冲池、动态池和 level 初始档位预测能否用于 mpv。核对公开提交 `a8b51be2d34ded10a341fd474a2effed1fc2c949` 及 PR #77：3FP 的软件池预算为 128／256／384／512／768／2048 MiB，帧数上限 4／4／6／8／12／24；单路帧上限按每帧字节收紧到 8／5／3／2。动态池只用 2 秒窗口，连续 3 个健康窗口回退，变化后 settle 2 秒；解码或呈现瓶颈不加深。
- mpv 映射：`vd-queue-*` 提供解码后准入队列，多数参数可运行时修改；`vd-queue-enable` 只在解码器打开前设置一次。`vd-lavc-dav1d-frame-delay`／`max_frame_delay` 仍是解码器帧并行，与输出队列分开。mpv 未暴露 codec level，因此按 AV1 luma 帧尺寸和样本率查表估算 level，作为初始档位。
- 新增 `portable_config/script-modules/decode-pool-policy.lua`：按 AV1 level、帧字节、源帧率和 3FP 预算表预测线程／帧延迟／池上界；4K／5K／6K 用 8 线程，8K 用 4 线程；4K 10-bit 池上界 5 帧，8K 2 帧。动态状态机初始 3 帧（8K 为 2），仅在 VO 掉帧、解码输出不低于需求、显示帧率不被面板限制时加深；连续 3 个健康窗口回退一档。
- `decode-performance.lua` 已接入：解码器打开前按保守像素格式设置 8 线程／8 帧并行，播放重启后用真实 `video-params` 精修池上界；用户显式设置线程、帧延迟或 `vd-queue-*` 时让出。硬解成功把 `max-samples` 降为 1 休眠，软解回退后恢复；正常换片／空闲／卸载恢复原队列，追赶或解码切换的内部重开保留池。
- 固定 4K AV1 10-bit 30 fps、150 帧、`vo=null`、`--untimed`，独立桌面各 5 次：新 8／8＋池最小 1.029 s、中位 1.034 s；关池中位 1.044 s；mpv 自动中位 1.042 s；旧 32／32 最小 1.407 s、中位 1.434 s。新策略比旧耗时低约 27.9%，旧比新慢约 38.7%；池的纯吞吐开销约 1%。
- 真实核心接线：显式软解 4K AV1 10-bit 为 `threads=8`、dav1d 延迟 8、`vd-queue-max-samples=3`、bytes `248832000`、level `5.0`、池 `3/5`；4K 8-bit 池上界 8 帧；4K 12-bit 4:4:4 池 `3/3`；换到 HEVC 后队列、线程、dav1d 延迟和池字段全部恢复。`auto-safe` 4K AV1 10-bit 走 `d3d11va` 时队列 `max-samples=1` 休眠；12-bit 4:4:4 无硬解时回退软解并恢复 `3/3`。
- 新增 FATE：`tools/fate/samples/decode-pool.lua`、`tools/fate/samples/decode-pool-run.lua`、`tools/fate/ref/decode-pool`、`tools/test-decode-pool-fate.py`，11 组预测与 7 组动态窗口逐字通过。`test-decode-performance.lua`、`test-overload-fate.py`（D3D11／Vulkan 全部生命周期与帧数）、`test-stats-layout-fate.py`（采样前后 `332.444444`）和 `test-stats-lifecycle.py` 均通过。
- 文档：`docs/modernization/3FP解码池与档位预测-20261208.md`、`decode-performance.conf`、`tools/fate/README.md`。所有真实播放／GPU／窗口测试在独立 Win32 桌面运行，前台窗口标题前后不变；未提交、未推送、未打包、未发布，未使用 computer-use 或 GitHub Actions。

## 2026-12-08 23:08 — 严格 3FP 补丁复核与真实 OSD 桌面测试

- 重新从 `tmp/modernization/strict-3fp-core/a` 与 `b` 生成 `tools/patches/mpv/3fp-decode-diagnostics.patch`：15,337 字节，SHA-256 `8AAD3ECC93CE10B1F872CACD7BD4AFB71A52EB3F043C7F085BF94D10A17CE57E`，无 BOM、无 CRLF，`tools/patches` 与临时树哈希一致。
- 在仓库外干净检查树 `C:\Users\maxzr\.codex\worktrees\strict-3fp-check-20261208-225026` 执行 `git apply --check`、`git apply`、`git apply -R --check` 全部通过；应用产物与 `b` 树逐文件 diff 为空。生产顺序仍为 `1eab28e7b5 → hq-3fp-static-hdr → mpv-cb1 → 3fp-decode-diagnostics`。
- 现有 `mpv.exe` 在 Win32 独立桌面 `VantaStatsLive-live05` 完成真实配置复核：1499×866、默认 24 号字，首次排版、GPU 采样完成、稳定后三次 `user-data/stats/layout` 均为 `content_height=244.766744`、`scale=1`、`canvas_height=288`。采样前 GPU 行已存在，采样后只换文字，未新增行位或重算字号。
- 发现并修正旧窗口下首行“文件:”贴顶裁切：仅对覆盖层绘制内容注入 `\pos(0,font_size×0.45)` 顶部内缩，不进入布局测量；修正后首行完整，layout 与 GPU 行位不变。截图在 `tmp/modernization/stats-layout-fate/live-live05-*.png`。
- `test-stats-layout-fate.py`、`test-stats-lifecycle.py` 在 `VantaStatsLayoutTest2`／`VantaStatsLifecycleTest2` 独立桌面再次通过；线程梯子 FATE、准入池 FATE、`test-decode-performance.lua` 通过；前台进程标题在测试前后完全一致。
- 构建限制未变：`C:\msys64\usr\local` 的 FFmpeg 9.1 库为 Android arm64（`.pc` 指向 `arm64-v8a`、`-landroid`），没有配对的 Windows FFmpeg 9.1 开发前缀，无法链接带诊断补丁的新 `mpv.exe`。因此动态升档仍只能由策略 FATE 和现有核心“保留自动线程”烟雾测试覆盖，未宣称实机已生效。
- 本轮仅本地修改，未提交、未推送、未打包、未发布；未使用 computer-use 或 GitHub Actions。

### 2026-12-10 18:10 会话 · 12 月 10 日核心独立验收

- 读取随仓库提供的 AGENTS、HandShake、当前状态及 FATE 说明。Git `pull --ff-only` 已是最新，本地 `master` 仍比 `origin/master` 领先 2 个提交，本轮保留已有工作树修改。
- 基线为 12 月 9 日 CB1 回滚副本、12 月 10 日活动核心及官方 shinchiro 20261204 x86_64 发布资产。两份 shinchiro 归档的 SHA-256 与 GitHub 资产摘要一致。两代 Vanta 的 EXE／COM 分别与各自实建目录一致。活动 FFmpeg 上游 `e9abcb89f6b9742694020a1bc3fecc6c22f59ba1` 及 mpv 上游 `1eab28e7b5adab874dbe3dc5bb3883ec34be3d94` 均核对了官方提交。AMF 1.5.3.0 头文件与官方逐字节一致，CUDA 头 API 12090，构建日志中的 shaderc 为 2026.3.1、SPIRV-Cross 为 0.66.0，libplacebo 运行时 7.391.0／API 391。
- 从真实 EXE 内部枚举 FFmpeg。旧→新解码器 546→548、编码器 223→224、滤镜 547→548、设备输入 4→5、设备输出 0→0、解封装器 374→377、封装器 188→188、硬件设备后端 8→8、编解码器硬件配置记录 151→151、输入协议 41→41、输出协议 32→32。按名称逐项无删项。补齐 libaribcaption、libzvbi_teletextdec、libsvtav1、bs2b、AviSynth、libopenmpt、FFmpeg OpenAL。CUDA-LLVM 两代为 1。实际使用核心完成 SVT-AV1 15 帧编码回读、libopenmpt 解码、bs2b、OpenAL 音频输出、8K AV1 D3D11VA copy。AviSynth 只核验注册及头，OpenAL 采集只核验注册。
- shinchiro FFmpeg CLI 独有 `libdavs2`、`libuavs3d`、`libplacebo_scene`。Vanta 独有 `libaom-av1` 解码、3 个 Vulkan 编码器和 19 个 Vulkan 滤镜。拆开容器别名后两边封装 189、解封装 383，设备、协议和 8 个硬件后端名称一致。mpv 61 个构建特性新旧一致，Vanta 相对 shinchiro 多 caca、cdda，shinchiro 有 debug。独立 libmpv 未构建。GPU-next D3D11、Vulkan 和 WGL 实播成功，ANGLE 启动失败且日志明确为缺失 LIBEGL.DLL。
- PE 直接导入的四个非系统库为 libgcc_s_seh-1.dll、libhwy.dll、vulkan-1.dll、zlib1.dll，传递依赖为 libstdc++-6.dll、libwinpthread-1.dll。当前根目录齐全。以 01 Base 清单复制文件并只保留 Windows PATH 时，`mpv.com --version` 和 5 帧解码均返回 `0xc0000135`。补上 zlib1.dll 即恢复，本机 Windows 已有 Vulkan Loader。回滚副本使用完整 DLL 独立运行，EXE 和 COM 的版本与 5 帧样本均通过。umpv 使用测试专用管道依次打开 AV1 和 H.264，两次路径对应同一份 mpv.exe、同一 PID。
- 默认 Lua 搜索路径的新旧核心及 shinchiro 均无法加载随包 socket／mime。测试子进程通过 LUA_PATH／LUA_CPATH 指向现成文件后，通过已有双后端过载 FATE 和统计布局 FATE。也通过统计生命周期及实际 ASS 内容对照，RX 6600 采样前后的 GPU 行均紧接 CPU，画布高度均为 332.444444。共享字库 FATE 的 10 张截图及目录载入数 3／2 一致。
- 线程梯子、准入池、过载策略的固定样本与参考均匹配。现有 Lua 无编码白名单，用户覆盖、硬解、不可定位流等分支保留。真实 8K AV1 限单核制造负载，在一个进程内跑到 4→8→12，解码／呈现计数到 847／368 且无回退。已核对诊断属性，队列原始累计值会随队列重建回落。当前无按 AV1 level 选择初始档位。
- 复现两项未通过。120 fps H.264 同一固定样本，D3D11 60 Hz 下 1× 保持完整解码，2× 约 6 秒误切 nonref。切换前测得约 235.4 解码帧／秒（阈值 216），775 次 VO 掉帧、0 次 decoder 掉帧，声画差绝对值小于 0.04 秒。`estimated-vf-fps` 源自 PTS 间隔，倍速后仍约 120。另一项为设置 128 MiB 后，以 4K 10 位和固定压力窗口触发动态池，实际 `vd-queue-max-bytes` 变成 384 MiB，帧上限始终 5。动态加档直接写入 action.budget，跳档采用理论深度而非当前有效帧限。分别保留期望、实际以及时间序列。
- HQ 双后端通过静态 HDR 12 项、高位深与动态 HDR 75 行参考、HLG 黑边和普通流的 HDR10+ 保持。流级 HDR10+ 声明专用构建分支未跑。AV1 nonref 固定样本验证 192→189 及三个省略 PTS。CB1 以 FFmpeg FATE Profile 7 MP4、MKV 样本验证标准／SDR／HDR10 路由，CB1 生效时 RPU 为 base，两种容器的对应截图哈希一致。未测 HDMI TV-led、实际 HDR 面板或长时 FEL。
- SIMD 通过活动核心内置 dav1d 1.5.4 对同一样本作运行时分派 A/B。i5-12600KF，`vo=null`、无音频、无时钟、每档三次交替取中位。单位秒，自动／只到 SSE4.1／关闭 dav1d SIMD。4K 180 帧 1 线程 2.706／3.029／7.960，8 线程 1.062／1.178／2.367。8K 120 帧 1 线程 4.128／4.343／10.071，8 线程 2.043／1.999／2.620。独立同版 dav1d CLI 的 4K 默认和无 SIMD 的像素 MD5 相同。完整二进制已经用 x86-64-v3 编译，机器实际有 AVX2，未测 AVX-512。后续优化优先用实际供帧与上传时间定位线程、队列和复制热点，LTO／PGO 作为单变量候选。
- 原始证据位于 `tmp/modernization/core-acceptance-20261210/`。新增测试夹具、参考、输出及临时依赖只在忽略目录。只追加本状态和中文进度记录，未改产品文件、二进制或版本迭代记录。

### 2026-12-10 18:30 会话 · 修复过载误切与动态池预算

- 过载判定改用实际时间窗内的核心解码帧增量，对照片源帧率乘倍速，同时使用同一窗口的 VO 掉帧增量。倍速、计数回退、不可用计数、暂停和事务保护会清空相关窗口。持续声画落后的独立路径和软硬解规则继续受既有 FATE 覆盖。
- 准入池以单路帧上限与预算可容纳帧数计算有效容量。常规开档和动态普通升档受当前文件常规预算约束，跳过净增帧数为零的档位。128 MiB／4K 10-bit 已达五帧上限的用例保持 128 MiB。就绪后重跑 Tune 不抹掉同规格已取得的动态状态，动态设置失败时按所有权恢复。
- 预算内无可增帧档位时，连续两个有效窗口满足解码供帧至少 90%、呈现低于需求 75%、实际持续掉帧及原有队列／上传条件，允许按估算帧字节只临时多准入一帧。增量上限同时受 `pool_growth_mib`（默认 64）、常规预算 25%、一帧字节、开片时系统预算及单路 640 MiB 约束。设置 `pool_growth_mib=0` 关闭例外。连续三个健康窗口优先归还临时预算。
- FATE 固定样本对照通过。运行 `test-overload-policy-fate.py`、`test-decode-pool-fate.py`、`test-thread-ladder-fate.py`、`luajit.exe tools/test-decode-performance.lua`。当前 `mpv.exe` 在隔离桌面通过原 D3D11／Vulkan 过载及硬解／AV1 nonref 回归，并通过新增 `test-3fp-live-fate.py` 的四行参考。
- 新实时用例采样 1×／2× 的 VO 掉帧为 190／842，解码输出约 120.0／240.9 帧每秒，解码器掉帧和参考模式切换都是 0。池用例实际生效的帧上限与选项值相符，128 MiB 为 5 帧，100 MiB 压力与恢复的序列为 4／5／4 帧、104857600／124416000／104857600 字节。池的诊断压力输入来自固定夹具，队列属性和执行来自真实核心。双后端原过载夹具使用测试进程 Lua 路径绕过已记录的 WebUI 问题。
- 实播样本、诊断和规范化输出在 `tmp/modernization/3fp-live-fate/`，运行日志在 `tmp/modernization/3fp-fix-20261210/`。Git 同步无远端差异，保留原工作树改动，未提交、未替换核心。Python 编译和 Git 空白检查通过。

### 2026-12-10 18:42 会话 · 01 Base DLL 与默认 WebUI 修复

- `build-01-base.ps1` 把 zlib、Vulkan Loader 和 Lua ABI DLL 放入必需清单。mpv.exe／mpv.com 以及已有核心依赖继续从同一根目录复制。暂存阶段核对 socket、MIME 的 Lua 文件和两个 core.dll，缺项直接报错。
- `portable_config/scripts/simple-mpv-webui/main.lua` 在 Windows 便携目录从 `~~exe_dir/` 添加包内 Lua 及 DLL 搜索路径。WebUI 禁用时无需载入这些模块。页面目录从脚本目录计算，允许从其他工作目录启动。
- 新增 `tools/test-base-webui-fate.py` 和 FATE 样本／参考。PowerShell 夹具执行实际构建器暂存步骤，使用含中文和空格的全新目录。当前核心 SHA-256 67F5D852…B1DFE0B 与暂存副本一致，默认 WebUI 配置文件摘要一致。只使用 Windows 系统 PATH、独立应用数据目录，且无 Lua 搜索路径环境覆盖。
- 九行规范化输出逐字匹配。mpv.com 版本成功，确认实际加载了暂存目录的 zlib1.dll、vulkan-1.dll、LuaSocket／MIME core.dll、lua51.dll 和四个 GCC／Highway 运行库。默认 D3D11 实际播放随包 FFmpeg 生成的 H.264／AAC 样本。默认 8060 的首页、JS、CSS 与包内文件逐字节一致，状态、播放、暂停 API 均返回 200 并核对了播放器状态。
- WebUI 日志无报错。完整配置的历史、书签及路径复制脚本首次并发创建 files 目录时仍有目录已存在的日志。验收使用默认配置和包外工作目录，通过独立 Windows 桌面执行。证据在 `tmp/modernization/base-webui-fate/run-xmhzg6_4/` 及同级 `actual.txt`。
- Lua 语法、Python 编译、Git 空白检查通过。`git pull --ff-only` 已是最新，master 比 origin/master 领先 2，保留已有未提交修改。仅验证本地 01 暂存目录，未生成新发布归档。

### 2026-12-10 18:50 会话 · 修复首次启动 files 目录竞争

- 三个脚本原先分别先检查目录，再由 PowerShell mkdir 创建；其他线程抢先创建时会报 DirectoryExist 并直接停止初始化。统一改用 `script-modules/safe-file.lua` 的 `ensure_directory`。
- Windows LuaJIT 通过 CreateDirectoryW 创建、GetFileAttributesW 确认竞争后已存在的是目录；支持递归补齐父目录。同名普通文件在目标或父路径上仍返回错误。非 LuaJIT 的 Windows 路径可用 .NET Directory.CreateDirectory，Unix 维持 mkdir -p。
- 新增固定样本 `tools/fate/samples/first-run-files.json` 和七行参考。四个 LuaJIT 进程同时创建带中文、空格和方括号的嵌套目录，用例还验证复用不改已有内容、目标或父目录为普通文件时应失败。
- 当前 mpv.exe 与干净暂存副本 SHA-256 均为 67F5D852…B1DFE0B。从包外、系统 PATH、没有 files 的 01 Base 暂存目录首次启动。真实写入 mpvHistory.log、mpvBookmark.log、mpvClipboard.log，路径复制走正常绑定，剪贴板输出替换为夹具文件。用不同媒体重启后再次写入、保留首次记录；三脚本错误及 DirectoryExist 都为 0。
- `test-first-run-files-fate.py`、原 `test-base-webui-fate.py`、`test-safe-file.py`、`test-state-storage.py` 均通过。Lua 语法、Python 编译与 Git 空白检查通过。证据在 `tmp/modernization/first-run-files-fate/actual.txt` 和 `tmp/modernization/base-webui-fate/files-jmg14x39/`。Git 已同步，master 保留原先的本地提交与工作树改动，本轮改动尚未提交。

### 2026-12-10 19:40 会话 · AVS2、AVS3 与 libplacebo_scene 本地候选

- 读取 AGENTS、HandShake 当前状态和 FATE 说明，在
  `C:\Users\maxzr\.codex\worktrees\mpv-avs-scene-20261210` 建立隔离构建。
  FFmpeg 基线保持 `e9abcb89f6b9742694020a1bc3fecc6c22f59ba1` 及 AV1
  nonref 修改，mpv 源码为 CB1 重建树，构建提交为 `b31a1db`，继续应用 HQ
  3FP、CB1、OSD 字体共享和 3FP 诊断补丁。
- libplacebo 复用
  `libplacebo-cb1-static-prefix` 的 7.391.0／API 391，静态库 SHA-256 为
  `963123FCA1DF444AA8C7CB38AF4DDF05A67EA6D829F9044CEEF9DDC4BEAD44FE`。
  链接搜索顺序改为该库优先，修复了旧 `msys-static-libs/libplacebo.a`
  缺少 `pl_queue_set_status`、`pl_scene_create_json` 和
  `pl_compositor_render` 实现造成的假缺失。没有升级 libplacebo。
- davs2 固定 shinchiro 同源
  `f50435051b72c168c2b566c544e27fcff71ba61a`，10-bit 静态构建，版本字符串
  1.6.227、pkg-config 1.6.1。uavs3d 固定
  `0e20d2c291853f196c68922a264bcd8471d75b68`，版本 1.2.0，静态十位构建。
  uavs3d 构建目录包含 `decore/sse` 和 `decore/avx2` 对象，实际使用
  SSE4.2／AVX2 编译。
- AVS2 的 shinchiro 同源优化构建在 GCC 16／Windows 上与上游参考发生像素
  差异，官方 shinchiro CLI 在同一固定样本触发 `0xC000001D`。改用同分支
  `--disable-asm` 十位构建后，100 帧输出重新匹配上游
  `cf9babd3440b696c998179071a608b85`。候选不采用未通过像素验证的 AVX
  路径。
- 新增 `tools/patches/mpv/avs3-raw-probe.patch`。FFmpeg 的裸 AVS3 probe
  要求文件名扩展名，而 mpv 常规探测会清空文件名，原行为会把两份 `.avs3`
  误交给 AVS2。补丁仅在 `.avs3` 时保留扩展名，正常 mpv 探测策略不变。
- 新增 `tools/patches/uavs3d/version-banner-stderr.patch`。uavs3d 创建横幅
  原写标准输出，会污染 `ffmpeg ... -f hash -` 的摘要输出，现改到标准错误。
  两份补丁均对索引基线 `git apply --cached --check` 通过，对工作树反向
  `git apply --reverse --check` 通过。
- 固定 AVS2 样本来自 `pkuvcl/avs2stream`
  `96065ae3`，SHA-256
  `96a662310aae4365b3ad3018040465ea82eb8a77f246cbf15ceb373ccc3096b8`。
  AVS3 PartyScene 与 MarketPlace 来自 `uavs3/avs3stream`
  `e9fcc4ea`，SHA-256 分别为
  `d69c071e2c5769bc33694b094ea029e8eb59f71ed1f3c0e081231fbe258a1bec`
  和 `dd30d5a46bd7baee710bebb9ce00f975eb5c762d9c283576692bca6b7f03a515`。
  三份样本都先核对 blob 大小、Git blob 和 SHA，再用上游重建 MD5 或独立
  davs2 CLI 作参考。
- `tools/fate/avs-scene.mak` 增加四个原生 FFmpeg FATE 目标，输入和参考
  分别为 AVS2 `cf9babd3…08b85`、AVS3 PartyScene `d22455be…ef09b6`、
  AVS3 MarketPlace `ea46707d…e48ff0f`，以及固定两层 64×48 RGBA 场景的
  六帧 framemd5。最终结果
  `TEST avs2-bqsquare / avs3-party / avs3-market / libplacebo-scene`
  全部退出码 0，日志在仓库外 `fate-final.log`。
- `tools/test-avs-scene-fate.py` 使用候选 `mpv.com` 自动打开裸 AVS 文件。
  AVS2 解码格式为 416×240 `yuv420p`，AVS3 PartyScene 为 832×480
  `yuv420p`，AVS3 MarketPlace 为 1920×1080 `yuv420p10`。两份 AVS3
  都实际选择 `libuavs3d`，未使用强制 demuxer。
- 在候选进程内通过 FFmpeg API 枚举并与根核心比较。解码器 548→550，
  只新增 `libdavs2`、`libuavs3d`。滤镜 548→549，只新增
  `libplacebo_scene`。编码器 224、硬件配置 151、硬件设备 8、解封装
  377、封装 188、输入协议 41、输出协议 32、输入设备 5、输出设备 0
  均不变。名称逐项没有删除。
- 候选和根核心各枚举 61 项 mpv 构建特性，名称集合完全相同。用
  `pefile` 拆开 PE 直接和延迟导入后，两边均为 54 项且集合完全相同。
  完整结果在 `tmp/modernization/avs-scene-fate/core-inventory-final.json`。
- 已有回归使用候选 EXE 在独立 Win32 桌面完成。`test-3fp-live-fate.py`
  输出 1×／2× 均为 `default vo-drops=yes`，128 MiB 池保持 5 帧，
  100 MiB 池为 `4/104857600 → 5/124416000 → 4/104857600`。
- D3D11／Vulkan 过载全部通过。两组 AV1 均为 `192/189`，AV1 三个
  nonref PTS 通过最近邻量化核对，H.264 为 `192/105`，HEVC 为
  `192/97`，VP9 为 `192/192`。测试同时修正了旧夹具把毫秒值乘 1000
  后要求逐微秒相等的问题，现允许解码时间基量化误差 2000 微秒，但仍
  要求省略帧集合和顺序完全一致。
- HQ 静态 HDR 双后端 12 项通过，HQ 输出及动态 HDR／ACM 全部参考通过，
  HLG 黑边双后端有限值、黑位与近黑顺序通过。CB1 Profile 7 MP4／MKV
  的标准／SDR／HDR10 六条路由与旧参考一致，六张截图 SHA 也与旧核心
  相同。OSD 共享字体 10 张截图及 3／2 字体计数通过，统计 OSD 前后
  均为 `gpu=0→1, canvas=332.444444`。
- 第一次 HQ HDR10+ 保持用例在独立桌面启动时碰到一次 IPC 取属性超时，
  未改变任何像素结果，原样重跑通过。`Player.wait_video` 现捕获启动期
  IPC 超时并在 20 秒窗口内重试，已知进程退出时仍立即报错。修改后的
  HQ HDR10+ 和统计面板 FATE 再次通过。
- 根目录当前核心和备份均未改动，候选只在隔离工作树。新增／修改文件为
  `tools/fate/README.md`、`tools/fate/avs-scene.mak`、
  `tools/fate/samples/avs-scene*.json`、`tools/fate/ref/avs-*`、
  `tools/fate/ref/libplacebo-scene`、`tools/test-avs-scene-fate.py`、
  两份新补丁、专项报告、本状态和中文进度记录。
- Python 编译、FATE、补丁正反向检查、`git diff --check` 和编码检查通过。
  根核心仍为 67F5D852…B1DFE0B，`master` 相对 `origin/master` 领先 2，
  工作树保留本轮和此前未提交修改。未提交、替换、打包或发布。

### 2026-12-10 20:10 会话 · 替换根核心并复测

- 先备份根目录原 `mpv.exe`／`mpv.com` 到
  `backup/core-avs-scene-20261210-194841/`。两个备份分别保持原哈希
  `67F5D852…B1DFE0B` 和 `037F530E…F9F69236`，随后复制候选并核对新哈希
  `1D37241E…019A1E0F` 和 `469FE268…60D40DB`。
- 根目录 `mpv.com --version` 正常运行，版本为
  `mpv v0.42.0-dev-g1eab28e7b-vanta-cb1`、libplacebo 7.391.0、
  FFmpeg `9.1.git-e9abcb89-vanta-av1-nonref-avs-scene`。
- 根目录 `mpv.com` 用自动 demux 打开三份固定 AVS 码流。AVS2 为
  416×240 yuv420p，AVS3 PartyScene 为 832×480 yuv420p，AVS3
  MarketPlace 为 1920×1080 yuv420p10，均选择预期库并返回 0。
- 与根核心同构建的 FFmpeg CLI 再次输出 AVS2
  `cf9babd3440b696c998179071a608b85`、AVS3
  `d22455bea7f05a74e2f7e98a80ef09b6` 和
  `ea46707dd7200b23c51878c03e48ff0f`。两层 64×48 场景六帧 framemd5
  与 `ref/libplacebo-scene` 逐字一致。根 `mpv.com --vf=lavfi=help`
  实际列出 `libplacebo_scene`，测试输出新增该注册检查并通过。
- 根核心 `test-3fp-live-fate.py` 通过。1×／2× 均有 VO 掉帧且保持
  `default`，128 MiB 池为 5 帧，100 MiB 压力序列为
  `4/104857600 → 5/124416000 → 4/104857600`。
- 根核心 D3D11／Vulkan 过载共 16 行通过。AV1 非参考帧仍为
  `192/189`，H.264 `192/105`，HEVC `192/97`，VP9 `192/192`。
- HQ 静态 HDR 双后端 12 项、HQ 输出／动态 HDR／色彩精度全部行、HDR10+
  保持及 HLG 黑边双后端均通过。
- CB1 Profile 7 MP4／MKV 的标准／SDR／HDR10 六条路由和六张截图哈希与
  原参考完全一致。OSD 共享字体 10 张截图及 `3/2` 字体计数通过。统计页
  首排和 GPU 样本后均为 `canvas=332.444444`。
- umpv 在独立暂存目录依次打开 AV1 和 H.264，两次 `path` 均正确，进程
  PID 相同，实际可执行文件都为暂存目录中的新 `mpv.exe`。
- 直接以 mpv `lavfi` 多输入包装调用 `libplacebo_scene` 的初始化会停住。
  本轮按组件验收确认根核心注册该滤镜，并用同一构建的 FFmpeg 原生 FATE
  完成实际 Vulkan 六帧像素验证。该限制不影响本次相对旧核心的回退判断，
  后续若需要把多输入场景滤镜直接用于 mpv 播放链，需要另修 lavfi 集成。
- 根目录回归证据在 `tmp/modernization/avs-scene-fate/root-*.log`、
  `root-avs.log`、`root-cb1-routes.txt`、`root-installed-fate.log` 和
  `root-umpv.json`。本轮未提交、打包或发布，工作树保留此前及本轮改动。

### 2026-12-10 21:26 会话 · 3FP 线程供应与 4K AV1 呈现修复

- 用户确认旧解析对照中 32 线程方案只是诊断，不代表生产策略；本轮始终保留 3FP 的 4 线程起步、动态预算和只升不降。16 逻辑核减 4 后的实际上限为 12，不存在生产冷启动 32 线程。
- `decode-thread-policy.lua` 的供帧判据改为解码帧增量除以实际窗口，对比片源帧率乘速度；大积压加低呈现不再得到 healthy。缺口预测会直接选择所需梯级，减少视频链重建次数。nonref 追赶期间使用 `estimated-vf-fps` 作为实际目标，避免把 24 帧参考输出持续误判成半速供帧。
- `decode-performance.lua` 在追赶状态仍运行线程梯子。AV1 升档先撤下视频轨，线程与受内存预算约束的 `max_frame_delay` 在同一次命令事务中写入，并以首帧恢复结束过渡锁。事务期间内部暂停／定位不再清空追赶窗口；当前文件确认软解后固定 `hwdec=no`，防止自动硬解重新探测时污染 AV1 私有选项。
- 实测 4 线程仅加帧延迟无法达到实时，8 线程／8 帧延迟已经可在 nonref 稳定约 24 帧，12 线程／12 帧延迟同样稳定。最终样本自动升到 12 而非 32，用户可见过渡为启动并行一次加追赶模式切换一次，未再出现后续 exact resync 抖动。
- 当前根 `mpv.exe`、默认 `auto-safe` 回退软解、WASAPI 音频、完整配置 45 秒：视频解码器打开 4 次（初始、线程事务双开、追赶切换），进入 nonref 后呈现 `23.977 fps`，最大声画差 `0.000164s`，exact resync 0，OBU 解析错误 0，`AVOption 'max_frame_delay' not found` 0。启动 4 线程阶段仍有 1 次音频欠载和瞬态 A/V 警告，均发生在线程事务前，不在追赶稳定段。
- 通过：`test-thread-ladder-fate.py`、`test-decode-pool-fate.py`、`test-overload-policy-fate.py`、`luajit.exe tools/test-decode-performance.lua`、`test-decode-performance.py` 的生命周期用例，以及真实核心 `continuing_catchup`：追赶中 4→12 升档、两次模式内 resync 期间解码器重开为 0。该真实用例单独运行通过。
- 完整 `test-overload-fate.py` 在 Vulkan 旧边界用例被暂停状态竞态中断，未将整个矩阵计为通过；该边界已增加固定暂停等待，但按用户要求不再重复无意义的全矩阵。证据在 `tmp/modernization/overload-compare/root-final-long.json`、`root-autosafe-fixed.json`、`3fp-direct12.json` 和 `thread-delay-matrix.json`。
- 本轮修改 `decode-thread-policy.lua`、`decode-performance.lua`、`decode-performance.conf`、线程梯子 FATE、解码脚本单测、真实追赶 FATE、基准采样及专项文档。根核心 SHA-256 仍为 `1D37241E…019A1E0F`，备份仍为 `67F5D852…99B1DFE0B`。未提交、推送、打包或发布。

### 2026-12-10 21:32 会话 · 停止参考帧模式重复同步

- 用户反馈卡顿时“保持参考帧并保持同步”会持续触发。代码确认旧 `overload-policy.lua` 在持续落后时按 10／20／40／60 秒无限退避重试，而且没有用实际解码供帧判断 exact seek 是否有意义。
- `overload-policy.lua` 新增 `sync_max_retries`，默认 1，增加独立解码供帧采样。参考帧与 `sync_only` 分支只有供帧达到需求 90% 才进入同步，失败一次后设置 `sync_suppressed`。
- `decode-performance.lua` 和配置增加 `catchup_sync_max_retries=1`，状态新增 `catchup-sync-suppressed`，抑制时原因显示“解码供帧仍不足，已停止重复重新同步”。
- 固定策略 FATE 现为 18 行：`reference-sync-single-attempt`、`reference-insufficient-supply-no-sync`、`hardware-sync-headroom-one-attempt` 和原硬件用例全部通过。真实 mpv `continuing_catchup` 通过，`single_resync=1`、`decoder_opens_during_resync=0`。
- 证据更新到 `tools/fate/samples/overload.json`、`tools/fate/ref/overload-policy`、`tools/fate/ref/overload-av1-nonref`、`tools/fate/ref/overload`、`tools/test-overload-fate.py` 和 `tools/fate/README.md`。未运行无关完整矩阵，未提交、推送、打包或发布。

### 2026-12-10 23:16 会话 · 彩色位深、元数据与交换链一致性

- 用户要求补充 8／10／12-bit 之外的高精度输入输出边界，并从独立 Windows 桌面执行全部 GUI 测试。矩阵最终覆盖 6 个位深、3 种 YUV 采样、full／limited、4 类 SDR／广色域和 2 类 HDR 传递函数，另加 9 种 Pxxx 半平面和 6 种 GBRP。
- 固定 FFV1 样本逐格式回读与原帧字节一致。真实 mpv 核对源像素格式、`component-depth`、范围、矩阵、原色和传递函数。D3D11 `rgba16hf`、`bgra8`、`rgb10_a2` 与 Vulkan `rgb10a2` 均与独立参考和预定量化阈值一致。
- 当前核心与回滚核心分别得到 11,817 字节的 83 行输出，二者及 `tools/fate/ref/color-depth-matrix` 的 SHA-256 都是 `369E5F3C74ED046AFC439A9582F555C9691CF4C6C3A7141982A2DC207E3908C7`。
- `test-hq-sdr-fate.py`、`test-hq-3fp-output-fate.py`、`test-hq-hlg-black-edge-fate.py` 均为独立桌面退出码 0。GPU 读回偶发在创建新的 Frida／D3D11 上下文时停滞，绕开注入的最小核心初始化对 16-bit 4:2:0／4:2:2／4:4:4 全部成功；矩阵已集中复用 D3D11 进程，最终当前与回滚运行均稳定通过。
- 9／14-bit 没有对应消费级交换链，因此验证为软件解码无损和内部正确，最终按实际 8／10／16-bit 输出量化。FP16 的 14／16-bit 输入按半精度 ULP 而非虚构的 16 个有效位判定。FFV1 浮点输入需要实验版本，未纳入容器，FP16 工作纹理与 32-bit 浮点处理继续由既有无损管线 FATE 覆盖。
- 修改 `portable_config/script-modules/render-precision.lua`、`tools/test-render-precision.lua`、`tools/test-color-depth-matrix-fate.py`，新增 `tools/fate/samples/color-depth-matrix.json` 与 `tools/fate/ref/color-depth-matrix`，更新 FATE／工具 README 和专项报告。证据在 `tmp/modernization/color-depth-matrix-fate/` 与 `tmp/modernization/color-depth-acceptance-20261210/`。未改核心，未提交、打包或发布。

### 2026-12-10 23:40 会话 · 最终复验与缺口补测

- 三个 CodeArts DeepSeek 子代理核对构建与运行库、3FP 策略、色彩与 OSD 边界。主任务在未切换前台的独立 Windows 桌面复测。根核心与候选实建文件及现有回滚哈希匹配。
- 本轮更新 `decode-thread-policy.lua` 与线程梯子样本／参考，更新 `test-3fp-live-fate.py` 及测试健康段，补充 `render-precision.lua` 和 Lua 单测。色彩矩阵要求解码参数实际存在并核对位深。新增 `test-color-input-paths-fate.py`、固定 JSON 与五行参考，并补齐 FATE 使用说明。
- 两版均通过 83 行矩阵及 5 行浮点／P010 增量测试，九行干净包／WebUI、七行首次启动、AVS 裸流、四项 FFmpeg 原生目标、HDR10+ 保持、CB1 六张截图、OSD 共享字库、统计版式和 umpv 沙箱验证通过。过载 16 行由连续执行前 15 行和 Vulkan 单项组成，逐字与参考一致。
- 复跑确认场景滤镜的 mpv 首帧超时、两版 ANGLE 的 EGL 运行时缺失，以及默认样片首次 LuaJIT 原生崩溃，后续默认配置 45 秒在当前和回滚各通过一次。FATE、样片数据和日志见 `tmp/modernization/final-core-acceptance/`，结论见 `docs/modernization/核心最终核验-20261210.md`。
- `master` 相对本地 `origin/master` 领先 2 个提交，工作树保留原改动及本轮变更。未提交、打包、发布或替换核心。

### 2026-12-11 00:12 会话 · 三项核心故障定向修复

- 场景故障由反汇编确认。libplacebo 的 `json_skip_all_skippables()` 绑定到 mpv 的强符号 `json_skip_whitespace()`，两者状态结构不同。为 libplacebo 场景解析器启用内部链接，重建静态库。复用 Meson 构建目录时使用显式 `-Dpkg_config_path` 和清缓存，确保 FFmpeg 与 mpv 的元数据均指向同一新版静态归档。
- ANGLE 的 `angle_load()` 失败路径在创建图形资源前直接返回。旧核心在缺库的显式 ANGLE 和 OpenGL 自动探测中均以 `0xC0000005` 退出。4K AV1 原崩溃栈经过 `lua51.dll!lua_pushstring` 和 LuaSocket。旧 mpv 静态定义 Lua API，Socket/MIME 导入另一份 LuaJIT DLL。候选通过 MinGW 导入库、导入表及实际加载清单确认三者共用随包 `lua51.dll`，其原始哈希为 `599EDFB52E47063D78425774016423155224061DE56E563865416A6569E7B5BD`。
- 本地构建目录和复现配置见同工作树 `mpv-build-targeted`、`configure-mpv-targeted.sh`、`native-targeted.ini` 与两个 pkg-config 覆盖目录。新回归入口为 `tools/test-core-runtime-fate.py --mpv <候选>\mpv.exe`。固定场景逐帧比较时关闭抖动，并保留默认抖动的独立桌面实播。
- 证据位于 `tmp/modernization/targeted-core-fixes/`。旧版与最终候选输出分别为 `baseline-comparison.log` 和 `candidate-comparison.log`，原生 FATE 记录在 `native-fate.log`，图形呈现见 `candidate-vo.log`，最终 AV1 数据见 `av1-final/actual.json` 与 `av1-final-live.log`。两个前置 Lua 链接复测分别在默认配置以及启用追赶时播至片尾，157 次 HTTP 与 2,088 帧的结果对应最终候选。目标运行均使用独立 Windows 桌面。
- `master` 相对本地 `origin/master` 领先 2 个提交，保留现有工作区修改。本轮交付本地候选与补丁、参考样本和验收记录。

### 2026-12-11 00:21 会话 · 根目录核心替换与发布判断

- 替换前核对旧根核心和最终候选的双文件哈希，确认随包 LuaJIT、LuaSocket、MIME 及其余核心依赖与候选一致。将旧文件复制到根 `backup/core-targeted-runtime-20261211-001815/` 并核对哈希，然后替换根目录两个入口。根 `mpv.com --version` 从包外正常返回候选构建版本。
- 三项回归与实播均在独立桌面使用实际根二进制。证据位于 `tmp/modernization/targeted-core-fixes/` 下的 `root-comparison.log`、`root-vo.log`、`av1-root/actual.json`、`root-umpv-actual.json`。本轮只运行定向 FATE，未重跑原生或完整 FATE。
- 已阅读发布流程并执行 `git fetch origin`、`git diff --check`，本地 `master` 领先 `origin/master` 两个提交且仍有工作区改动。检查 01 打包器会读取实际根 `mpv.exe`／`mpv.com`，并收录必需的 `lua51.dll` 和 LuaSocket 模块。根版本标记为 `1.6.11`。本轮仅评估发布，下一正式版本尚未指定，未构建新正式归档，未提交、打标签或上传。

### 2026-12-11 00:31 会话 · 去掉软解准入池的自动回退

- 固定诊断输入在旧策略下复现常规档位回落和额外一帧预算归还，以及再次受压后重新扩容。回退路径会重写文件内队列的帧数和字节上限。核心通过异步队列重新应用这些设置，线程梯子的解码器重建属于另一条路径。
- 修改 `decode-pool-policy.lua`、`decode-performance.lua` 及对应配置注释，清除健康窗口的回退分支。已升高的额度在健康恢复、暂停或片内跳转中保留；换片和切换解码路径沿用原有生命周期。调整定向 FATE 的固定输入、参考及实播入口，核对健康段、片内定位和换片后的生效队列上限。
- 旧策略差异见 `tmp/modernization/decode-pool-fate/budget-hold-baseline.log`，固定参考通过输出为同目录 `actual.txt`，独立桌面实播见 `budget-hold-live.log` 和 `tmp/modernization/3fp-live-fate/actual-pool.txt`。Lua 语法和 Python 编译检查通过。核心 SHA-256 仍为 `015EBF28…3B8D8C5`；`git fetch origin` 后本地 `master` 领先 2，工作区保留既有修改。

### 2026-12-11 会话 · v1.7.0 发布完成

- 用户确认 v1.7.0 并豁免 3.2 门禁。05 个功能／文档提交与发布记录提交已推送，标签 `v1.7.0` 指向 `fa9fe31`。
- 构建过程中 03 首次失败：本地 `Qwen-ASR/vendor/numpy` 与 `Lib/site-packages/numpy` 同为 2.4.3 且 908 个文件逐字节一致，冲突仅为复制目标已存在。`tools/pack-qwen.py` 改为先清理同名目标再复制，包内容不受影响。
- GitHub Release `https://github.com/maxzrb/mpv-vanta-edition/releases/tag/v1.7.0` 与 ModelScope `v1.7.0/` 的 6 个公开资产大小、SHA-256 均与本地一致。个人私包仅本地保留。
- 新解压 01 包在独立桌面 D3D11 播放并加载字幕；私包 Qwen 运行时 CPU 识别固定语音生成 SRT。本轮未重跑全套 FATE。

### 2026-12-11 18:05 会话 · HDR 字幕三路亮度与逐轨色彩空间

- `git pull --ff-only` 已同步，起始工作树干净。基于 `mpv-avs-scene-20261210/mpv-src` 的实际内容复制构建，保留 MPV_VERSION、demux_lavf 和 ANGLE 差异。MSYS2 UCRT64 复用正式依赖与本地配置，逻辑处理器 12–15、Ninja -j4。独立工作目录 `C:/Users/maxzr/.codex/worktrees/vanta-hdr-subs-20261211` 含 src、configure.sh、build、candidate、fate.sh。候选 SHA-256 为 `1B69539925A98C8E34495E4CA268F2C7C7F87ED05E9D42EE10047F2EA132868C`，根核心仍为 `015EBF28…3B8D8C5`。
- 参考杳知公开接口语义，按本地 gpu-next 新结构实现。解码器将来源标志随位图传入渲染器。HDR 下宽 ≥3840 或高 ≥2160 的内封 PGS 随视频，其余图形字幕使用 sRGB，自动白为 203 nit。用户可覆盖色彩解释、文本和图形字幕及 OSD 参考白。首轮发现原生 PQ 仅改元数据时白块像素恒为 255，改为手动档在纹理上传时重新映射预乘 BGRA 并按峰值刷新缓存。自动档保留原始像素。补丁在独立基线检查树用 core.autocrlf=false 正向检查、应用、反向检查和四个文件字节比对通过。
- `input.conf`、`dyn_menu.lua`、`persist_properties.lua` 及配置按核心能力接入，复用 `files/persistent_config.json`。用正式旧核心加载新偏好通过，候选正常加载完整配置，UHD → HLG → SDR → PQ → UHD 自动切换通过。另用本机 Dolby Vision P5 + 裸 SUP 验证 sRGB 路径。图形字幕自动判断依赖来源、尺寸和传递函数，非标准重封装可手动覆盖。
- `tools/fate/hdr-subs.mak`、输入、参考和 `tools/test-hdr-subs-fate.py` 使用仓库 IPC 入口。原生 FFmpeg make 目标 `fate-hdr-subs-d3d11`、`fate-hdr-subs-vulkan` 均返回 0。证据在 `tmp/modernization/hdr-subs/`，含两个 .rep、`d3d11-o7ci94et/actual.txt`、`vulkan-zgx3ltb2/actual.txt`、full.log、dv.log、legacy.log。8 位 PQ 截图验证信号码值，未测量屏幕物理亮度。
- 使用本机 Python 3.12 的 Frida 运行 `test-hq-3fp-static-hdr-fate.py` 12 项和 `test-hq-3fp-output-fate.py` 75 项通过。另通过 `test-core-runtime-fate.py`（场景、ANGLE、WGL、LuaSocket）、`test-osd-shared-fonts-fate.py`。本轮为定向验证。master 与 origin/master 同步，工作区有本轮未提交改动，候选仅本地保留。

### 2026-12-11 18:23 会话 · HDR 字幕核心切换到根目录

- `git pull --ff-only` 已同步，保留前轮工作区改动。核对候选与根目录 9 个 DLL 一致。先将旧核心双入口复制到 `backup/core-before-hdr-subs-20261211-182230/`，核对 SHA-256 并写入 `SHA256SUMS.txt`，再通过同卷临时文件替换两个入口。
- 根目录 SHA-256 与候选逐一匹配，mpv.exe 为 `1B69539925A98C8E34495E4CA268F2C7C7F87ED05E9D42EE10047F2EA132868C`，mpv.com 为 `4B17F295D45EC1CA2BDA2AF79A997C0B08821359838430379EF75BB2DC24D48C`。从临时工作目录执行根 `mpv.com --no-config --version` 返回 HDR 字幕版，旧核心两项哈希复核通过。按用户要求跳过 FATE，暂不发布。master 同步，工作区改动未提交。

### 2026-12-11 18:36 会话 · MKV、M2TS 与蓝光内封字幕缓存评估

- `git pull --ff-only` 已同步。复核 Yaozhil/mpv-Yaozhi 的 d53e2ef3 和 9d83b93a 两个分支快照，0010、0013、0015 和 0054 文件哈希一致。公开 1.0.8-3 记录了多字幕缓存堆积导致提前结束。当前 `demux_disc.c` 已改为子解复用器传入所有映射轨道，外层映射时间轴后丢弃未选轨。原盘 `partially_seekable` 和 `no_cache_seeking` 限制普通回读与缓存跳转。MKV 当前切换时向前预留 10 秒，满足条件会清队列并触发 refresh seek。
- 在 `C:/Users/maxzr/.codex/worktrees/vanta-hdr-subs-20261211/cache-eval` 复制当前核心构建两份实验二进制。0010 的 demux.c、demux_mkv.c、demux_lavf.c 可应用，调整头文件和原盘外层，0054 回收补丁补齐一处冲突。使用本项目 cache=yes，前向 300 MiB、后向配置 50 MiB、15 秒预读。初版 bin 的原盘路径仍漏字幕。第二版 disc-bin 仅为单标题试验，外层保留已读 PGS 和未选队列并按连续覆盖判断回放，保留禁止原盘缓存跳转的限制。源码、编译产物与测试均隔离，根目录播放器与配置未替换。
- `tmp/modernization/sub-cache-review/` 内用本地构建的 tsMuxer 2.7.0 和 FFmpeg 构造同一 36 秒 1080p24、静音 AC3、双轨 PGS 测试盘与 MKV，另有双 SRT。通过项目 IPC 运行 `fate-vanta-sub-switch`，FFmpeg 原生 rawdiff 与 reference 的 8 行对照一致，报告 vanta-sub-switch:0::。主轨 A→B→A 时，MKV SRT、MKV PGS、M2TS 的新增底层 seek 为 2→0。单标题 BDMV 经 bd:// 顺播，根版本字幕 A→空→空，第二版 A→B→A。D3D11 定时读取实际画面，根版本 2.5 秒切轨至 22.25 秒采到 B，第二版 2.458 秒切轨后 2.667 秒首样本已有 B。两版在 --start=16 后约 16.83 秒切轨均到 33 秒仍未采到 B。样本未覆盖多分支、交互菜单、网络、实体光盘和 ISO。
- 32 轨高密度合成 MKV、4 倍速对照，demuxer-cache-state.total-bytes 采样峰值 53.54→84.17 MiB，初版实验日志回收 12 次，两版均达文件末尾且未出现队列溢出。建议预算上限取前向额度 1/8 与 32 MiB 较小者，单队列不超过 4 MiB，释放后须有重建途径。master 同步，保留前轮未提交改动，本次仓库只更新交接记录。

### 2026-12-11 19:21 会话 · 内封字幕缓存三阶段落地与根核心切换

- 在 HDR 字幕核心基线上继续应用 [`sub-cache.patch`](../../tools/patches/mpv/sub-cache.patch)。补丁修改 9 个文件、771 行，SHA-256 为 `47F75F0AD49370153D24A6E42FDC791A6B313DCFDC8B6FA99A9B04F730035D28`。新参数为 `demuxer-sub-cache=auto|yes|no`、总量 `demuxer-sub-cache-max-bytes=32MiB` 和单轨 `demuxer-sub-cache-track-bytes=4MiB`。
- 未选字幕使用独立压缩包预算，不驱动主解复用器预读，也不扩大可跳转范围。空预算、8 MiB 前向预算和单轨 1 KiB 上限均能安全回收并回读。32 轨压力测试在 32 MiB 上限内运行至片尾，未出现队列溢出。
- 蓝光路径处理跨 M2TS 分段、目录、ISO、第 16 秒起播和片内精确定位。PGS 按最多前 10 秒重建，2、17、30 秒定位及切回、下一句字幕均命中缓存。MKV、M2TS、蓝光和 HTTP Range 的 A→B→A 切换新增底层跳转均为 0。
- 标准 FATE 的固定输入和参考位于 `tools/fate/samples/sub-cache.json`、`tools/fate/ref/sub-cache-*`，入口为 `tools/test-sub-cache-fate.py` 和 `tools/fate/sub-cache.mak`。D3D11 四项、Vulkan 三项全部逐字匹配。根目录替换后的 `files` 实际摘要与参考均为 `E5438D789D5C87BB28A5FDB9D0761F7D42F5441F20ADF004CC216A1A6B96ABA1`，结果位于 `tmp/modernization/sub-cache-final/root-sub-cache-files-result.txt`。
- HDR 字幕 D3D11／Vulkan 12 项、HQ 输出 75 项、核心运行时、OSD 字体和统计布局均通过。右键菜单加入缓存策略，跨启动记忆使用现有偏好文件。统计页显示缓存占用、上限、轨数、命中、回收和最近切换状态，截图在 `tmp/modernization/sub-cache-final/cand-stats.png`。
- 完整配置检查确认根核心显示三个缓存菜单项，恢复 `demuxer-sub-cache=auto` 与 HDR 字幕、OSD 设置，日志错误为 0。替换前 HDR 核心加载同一配置时隐藏缓存菜单，不尝试写入不支持选项，并在旧核心退出后原样保留新增键。
- 先将旧 `mpv.exe`／`mpv.com` 复制到 `backup/core-before-subcache-20261211-191852/` 并核对 SHA-256，再以同卷临时文件替换根目录两个入口。新哈希与构建候选逐字节一致，根 `mpv.com --no-config --version` 返回本地候选版本。
- 本轮未提交、打包或发布。当前样本覆盖构造原盘、目录、ISO 与网络 Range，高码率商业 UHD、BD-J、无障碍流和多分支播放列表仍需使用实际盘人工复核。

### 2026-12-11 19:43 会话 · 82 GiB 真实 UHD Remux 验收

- 使用 `F:\download\01_影视\电影\The.Odyssey.2026.2160p.UHD.Blu-ray.Remux.HDR.HEVC.DTS-HD.MA.5.1-CiNEPHiLES.PROPER.zh-CN.mkv`，文件 88,204,308,649 字节。视频为 3840×2160 HEVC Main10、P010、BT.2020／PQ，母版峰值 1000 nit，MaxCLL 97、MaxFALL 55。文件含 8 条字幕轨，包括 4 条 SRT 和 4 条 PGS，默认轨为简体中文／英双语 PGS。
- 从 40.5 秒直接起播后，首帧约 0.446 秒呈现，首字幕约 0.626 秒可用，`sub-start=40.457`。中英 PGS 截图与关闭字幕截图在字幕区域分别有 1,978 和 3,841 个显著差异像素，恢复中文字幕后为 1,978 个。SRT 与 PGS 主副字幕同时启用通过。
- 首次从未预热的默认中文 PGS 切换到英文 PGS 时产生 1 次 refresh seek，随后缓存命中。完成预热后连续 8 次中英 PGS 切换为 0 次底层跳转、8 次缓存命中。相同操作在 `demuxer-sub-cache=no` 下产生 6 次底层跳转，自动模式产生 1 次并命中 5 次。
- 精确定位至 71.5 秒后，字幕时间线恢复到 71.113 秒，`sub-start` 约 0.073 秒可用，画面与缓存稳定约 0.894 秒。随后真实顺播 5 秒，解码 122 帧、呈现 121 帧，掉帧与 mistimed 均为 0，实际呈现约 23.976 fps，`paused-for-cache=no`。
- 字幕缓存全程远低于 32 MiB 上限，顺播结束时为 183,216 字节，回收次数为 0。完整配置中的 `sub-hdr-peak=auto`、`image-subs-hdr-peak=auto`、`image-subs-colorspace=auto`、`osd-hdr-peak=auto` 和 `demuxer-sub-cache=auto` 均正确读取，实际偏好文件未被测试覆盖。
- 当前 Windows 显示目标为 BT.709／scRGB／80 nit，真实 UHD 源经过 PQ 解码和 `rgba16hf` 交换链处理后再色调映射到该目标。因此本次验证了真实 HDR 源、D3D11 P010 硬解、字幕像素与性能路径，物理 HDR 屏幕亮度仍需在启用系统 HDR 后人工观察。原始结果和日志在 `tmp/modernization/sub-cache-final/real-remux-acceptance/`。
