# mpv 可选 AV2 解码器（Windows x86-64）

启动本项目的 mpv，直接打开 AV2 文件。退出播放器后，移走或放回整个 `runtimes/av2/` 目录即可停用或恢复。目录只含 `av2_decoder.dll`、`av2.conf` 和上游 `COPYING`。检查安装可执行 `.\mpv.com --no-config --vd=help | Select-String av2-runtime`，实际播放日志应出现 `Selected decoder: av2-runtime`。

## 解码参数与实测性能

`av2.conf` 与 DLL 同目录，缺失或留空即使用自动策略。段名为 `[decode]`，支持 `threads`（0 为自动，默认）、`frame_delay`（帧级并行深度，默认 8）和 `apply_grain`（胶片颗粒合成，默认 1）。修改后重新打开文件生效，随目录一起删除即可清除。

实测环境为 i5-12600KF（6 性能核 + 4 能效核，16 线程）与 Radeon RX 6600，样片为 3840×2080、10 bit、24 fps、110 秒的 AV2 视频。播放时约 97% 的 CPU 时间花在 dav2d 解码，D3D11 输出只额外占用约 3%（9.11 核对 9.36 核），优化重点全部在解码侧。

| 线程设置 | CPU | 每帧 CPU 时间 | 结果 |
| --- | --- | --- | --- |
| 0（自动 16） | 9.11 核 | 380 ms | 0 掉帧，最复杂段落 27 fps |
| 12 | 8.29 核（少 9%） | 346 ms | 无掉帧，但落后实时约 3% |
| 10 | 8.5 核 | 354 ms | 掉帧 5–8 次，跟不上实时 |

默认值保持自动线程。降低线程数能省 8–9% CPU，代价是最复杂段落只剩约 25 fps，紧贴 24 fps 边界，建议只在非 4K 或可接受偶发掉帧时使用。

其余实测结论：`frame_delay` 取 2、4、6、8 的差异在 1% 内，8 最快，继续增大无收益；`-march=x86-64-v3` 相对通用 x86-64 约省 3% CPU；LTO 无收益，PGO 约 2%（构建复杂未采用），`-funroll-loops` 无收益；关闭汇编构建慢 47%，说明热点已由 SIMD 路径覆盖；把进程限定在 12 个性能核线程反而慢 12%，限定到 4 个能效核只剩 13.8 fps，Windows 默认调度更优。

精确跳转耗时等于“从上一个闭合关键帧解码到目标帧”的时间，实测 0.1–5.5 秒，与目标离关键帧的距离成正比；该片关键帧间隔约 6.7 秒，最坏情况要解码约 150 帧。对精度要求不高的场景可以用 `--hr-seek=no` 直接跳到关键帧，代价是落点最多偏差一个关键帧间隔。

## 实现和范围

- 核心通过 `mpv/av2-core.patch` 注册轨道识别、IVF/OBU 解复用和视频解码适配器。Matroska 支持 V_AV2 和 VfW 的 AV02，lavf 支持能提供 av02/AV02 视频标签的容器。VfW 的 CodecPrivate 可单独提供序列头。IVF 以包时间戳为准，定位时扫描闭合关键帧。裸 OBU 识别要求开头有时间分隔符、序列头和闭合关键帧，按顺序播放，缺时间戳时通过 mpv 的 `--container-fps-override=24` 等选项指定帧率，默认 25 fps。
- `vd_av2.c` 只在打开 AV2 轨道时按播放器绝对路径加载 DLL，检查 `av2_get_api` 和 ABI 3。运行库静态链接 VideoLAN dav2d，跨模块只传 C 结构和函数指针。每个输出帧都持有独立的模块引用，最后一个 AVBufferRef 释放时归还画面。DLL 与播放器在同一进程，原生异常可能影响播放器。
- 实验性 CPU 软件解码，支持 8/10 位，像素数上限 8192 × 4320。像素格式映射包括单色、4:2:0、4:2:2、4:4:4。传递色彩、宽高比和静态 HDR 元数据。固定测试覆盖 8 位 4:2:0、10 位三种彩色采样和 BT.2020 PQ。早期草案码流可能无法解码。GPU 视频输出由 mpv 负责。

## 构建

在仓库根目录用 PowerShell 7 执行。核心沿用 `tools/core-build/scripts/Build-Core.ps1`，适配器源文件和补丁由 `manifest.json` 锁定。解码运行库单独构建，使用 MSYS2 UCRT64 的 GCC、Meson、Ninja、NASM。运行库与核心一样以 `x86-64-v3`（AVX2）为基线编译，输出目录同时得到 `av2_decoder.dll`、`av2.conf` 和 `COPYING`。

```powershell
pwsh -File tools/core-build/overlays/av2/build-runtime.ps1 -OutputDir tmp/av2-out/runtimes/av2
```

脚本校验 [dav2d 5ecf2ac5](https://code.videolan.org/videolan/dav2d/-/tree/5ecf2ac5bb5e5c343de2ed41fb05d1eeed4760d9) 的归档 SHA-256。可通过 `-Archive tmp/dav2d-pinned.tar.gz` 复用本地归档。将输出目录复制到带适配器的播放器目录即可。

## FATE

用 FFmpeg 的 testsrc2 生成 96×64、12 fps 的 Y4M。使用 AOM AVM v1.0.0 的 avmenc 编码 IVF，参数为 `--ivf --cpu-used=8 --threads=2 --kf-max-dist=4 --end-usage=q --qp=105` 和对应位深。4:2:0 样片各 8 帧，4:2:2、4:4:4 各 3 帧。OBU、两种 MKV 和 MP4 共用 10 位 4:2:0 的压缩数据，VfW 样例首包的序列头放在 BITMAPINFOHEADER 后。

参考画面由独立的 `avmdec --rawvideo -o ref.yuv input.ivf` 整段解码，按每帧紧密排列的 Y、U、V 原始字节计算初值为 0 的 Adler-32，对照 showinfo 的 checksum。混合 MKV 在 VfW 样例上加封 48 kHz 的 440 Hz 单声道 AAC 正弦音和 UTF-8 SubRip 字幕。IVF 显示时间戳按帧号除以 12 推导，含隐式显示帧。定位样例取第二个关键帧开始的 4 帧。PQ 参考按编码时指定的有限范围、BT.2020 非恒定亮度和 ST 2084 核对全部 8 帧。

在本仓库现有的 FFmpeg FATE 构建目录复跑，其他构建目录需相应调整相对路径。

```powershell
$env:PATH = "C:/msys64/usr/bin;C:/msys64/ucrt64/bin;$env:PATH"
& C:/msys64/usr/bin/make.exe -C tmp/av9/av3/fate-build `
  -f ../../../../tools/core-build/overlays/av2/fate/av2.mak `
  -f ../../../ffmpeg-runtime-check/dynamic/sources/ffmpeg/Makefile `
  SRC_PATH=../../../ffmpeg-runtime-check/dynamic/sources/ffmpeg AV2_MPV=../../../../mpv.com fate-av2
```
