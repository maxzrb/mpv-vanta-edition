# 3FP 静态色彩处理

将 `hq-3fp-static-hdr.patch` 应用到 libplacebo `aaafef9d3`，将 `../mpv/hq-3fp-static-hdr.patch` 应用到 mpv `af4a2cd74`。以同一个候选依赖目录编译和链接两者，Windows 构建保留原有的 `vk-proc-addr=enabled`。libplacebo 的新增字段需要用配对头文件重新编译 mpv。

算法依据 [FFF_Project 5efa9fc8 的 VideoRenderer.cpp](https://github.com/Lake1059/FFF_Project/blob/5efa9fc8fd28e4b6bcc53d0c4a16694626e8d80b/FFF.Native/3FP/Render/VideoRenderer.cpp#L702-L837) 和 [HdrProcessor.cpp](https://github.com/Lake1059/FFF_Project/blob/5efa9fc8fd28e4b6bcc53d0c4a16694626e8d80b/FFF.Native/3FP/Hdr/HdrProcessor.cpp#L497-L504)。移植覆盖 BT.2020 静态 PQ／HLG 转 709 sRGB。源峰值按 MaxCLL、母版峰值、1000 nit 的顺序取得，并应用 203 nit 源端纸白下界。HLG 使用 1000 nit、1.2 系统伽玛的 OOTF。色调与色度在 IPT 中处理，输出用 sRGB 编码。MIT 许可见 `LICENSE-3FP.txt`。

`--hq-3fp-color` 启用已支持的 SDR 传递函数、原色矩阵和 scRGB 输出。生产控制器把 `--hq-3fp-sdr-peak` 作为 HDR→SDR 映射目标，自动采用 203 nit，手动覆盖持久化保存。SDR ACM 使用浮点工作空间，输出按显示最大白 1.0 归一化，高位深 Rec.709 保留 sRGB 交接的码值含义，广色域保留线性扩展范围。Windows HDR 桌面上的 SDR 内容继续读取系统 SDR 内容亮度，缺失时回退 80 nit。HDR10+ 使用每帧全部有效窗口的 PCHIP 256 项查找表，在 IPT 强度上先映射到内容目标，再映射到 SDR 显示目标。窗边过渡宽度按归一化画幅的 0.05 计算。任一窗口曲线无效时使用源峰值与静态曲线。Vivid PQ 采用逐帧最大 maxRGB，HLG 保留其源峰值规则。源算法还包括同一提交的 `HdrToneCurve.cpp`、`HdrMetadataParse.cpp`、`BuildDynamicToneSettings` 和 `BuildDxgiHdr10Metadata`。

HDR 直出在 scRGB 上保留绝对亮度，1.0 对应 80 nit。D3D11 静态 PQ／HLG 提交源端 HDR10 信息，HDR10+ 采用窗口 0 的峰值和有效平均值。亮度整数变化超过相对高值的 2% 时更新，最小母版亮度或原色变化也会触发更新，SDR 内容使用空 HDR10 数据块。ICC、用户 LUT 和杜比重整形进入原处理流程。固定输入与参考输出见 [FATE](../../fate/README.md#hq-的高精度-acm-与静态-hdr-直出)。

## 计时与窗口能力查询

- [d3d11-swapchain-format.patch](d3d11-swapchain-format.patch) 在调用 DXGI 查询色彩空间前，先以本帧要求的格式调整交换链。只在协商成功后保存新映射。调整失败时沿用旧映射，设置色彩空间失败时恢复旧格式。如果回滚也失败，在格式恢复一致前不提交错误标记的画面。配套 [mpv 提交保护](../mpv/d3d11-present-guard.patch) 在 D3D11 无有效绘制可提交时跳过 Present。用[暂停切换样例](../../fate/samples/d3d11-output-switch.json)对照两个固定输出的第一帧。

- `d3d11-fp16-store.patch` 限定在已复现的 RX 6600（1002:73ff，修订 c7）及驱动 32.0.21045.35002 上处理半精度浮点写出。保持精度和曲线不变，在输出乘法后加动态负零。相同输入连续呈现四帧，逐字节对照 [静帧参考](../../fate/ref/d3d11va-steady)。
- `d3d11-timer-validity.patch` 跳过倒序时间戳，避免无符号减法溢出。配套 mpv 补丁还会忽略首次提交前的空查询。有效计时按原来的频率换算，使用 [计时故障参考](../../fate/ref/d3d11-timer) 验证。
- `vulkan-surface-capabilities.patch` 只在交换链维护功能可用时附带按呈现模式查询的结构，其余环境使用通用表面能力。不改变独占显示策略。

## D3D11 解码表面和视频平面上传

按 [构建清单](../../core-build/manifest.json) 的源内顺序应用 `d3d11va-bounded-sampling.patch`、`d3d11-stream-upload.patch`，并配对应用 [mpv 补丁](../mpv/)。两套头文件及静态库必须同源。两条快速路径均由 mpv 核验实际 D3D11 设备和驱动，未验证组合继续走常规复制和上传。

- 着色器读取 NV12 或 P010 的各平面时，纹理尺寸用于寻址，有效图像尺寸用于计算最末有效像素中心。双线性限制坐标上界。Spline36 分离重建的首遍逐抽头限制上界，以有效尺寸计算相位，输出有效列，次遍沿用普通算法。保留纹理原始精度和色度位置。符合条件的复制与直采使用相同着色器，避免在播放中首次切换时改变浮点输出。
- 平面数、隔行、增强层、胶片颗粒、用户钩子、去色带和色度滤镜在取得硬件帧之前检查。CB1 稳定性分析和呈现共用裁去填充的纹理。视图或包装失败时释放已取得的视图，从当前帧回退，不把失败的映射继续交给渲染器。
- 软解和回传硬解使用独立的同步上传入口。只在可完整写入的 R8、R16、RG8、RG16 UNORM 平面上使用动态纹理。按实际行跨度写入，不改动分量映射、位移和翻转。映射失败时，同帧剩余平面及后续上传使用常规接口。异步缓冲和其他后端沿用原实现。
- 详见 [D3D11 传输回归](../../fate/README.md#d3d11-传输与逐位对照)。故障注入补丁只属于测试样例，禁止写入构建清单。
