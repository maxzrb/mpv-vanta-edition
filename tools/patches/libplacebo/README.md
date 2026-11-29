# 3FP 静态色彩处理

将 `hq-3fp-static-hdr.patch` 应用到 libplacebo `c2cf6e7`，将 `../mpv/hq-3fp-static-hdr.patch` 应用到 mpv `1eab28e7b5`。以同一个候选依赖目录编译和链接两者，Windows 构建保留原有的 `vk-proc-addr=enabled`。libplacebo 的新增字段需要用配对头文件重新编译 mpv。

算法依据 [FFF_Project 5efa9fc8 的 VideoRenderer.cpp](https://github.com/Lake1059/FFF_Project/blob/5efa9fc8fd28e4b6bcc53d0c4a16694626e8d80b/FFF.Native/3FP/Render/VideoRenderer.cpp#L702-L837) 和 [HdrProcessor.cpp](https://github.com/Lake1059/FFF_Project/blob/5efa9fc8fd28e4b6bcc53d0c4a16694626e8d80b/FFF.Native/3FP/Hdr/HdrProcessor.cpp#L497-L504)。移植覆盖 BT.2020 静态 PQ／HLG 转 709 sRGB。源峰值按 MaxCLL、母版峰值、1000 nit 的顺序取得，并应用 203 nit 源端纸白下界。HLG 使用 1000 nit、1.2 系统伽玛的 OOTF。色调与色度在 IPT 中处理，输出用 sRGB 编码。MIT 许可见 `LICENSE-3FP.txt`。

`--hq-3fp-color` 启用已支持的 SDR 传递函数、原色矩阵和 scRGB 输出。生产控制器给 SDR 路径填入 `--hq-3fp-sdr-peak` 和系统 SDR 参考白，系统值缺失时使用 80 nit。SDR ACM 使用浮点工作空间，高位深 Rec.709 保留 sRGB 交接的码值含义，广色域保留线性扩展范围。HDR10+ 使用每帧全部有效窗口的 PCHIP 256 项查找表，在 IPT 强度上先映射到内容目标，再映射到 SDR 显示目标。窗边过渡宽度按归一化画幅的 0.05 计算。任一窗口曲线无效时使用源峰值与静态曲线。Vivid PQ 采用逐帧最大 maxRGB，HLG 保留其源峰值规则。源算法还包括同一提交的 `HdrToneCurve.cpp`、`HdrMetadataParse.cpp`、`BuildDynamicToneSettings` 和 `BuildDxgiHdr10Metadata`。

HDR 直出在 scRGB 上保留绝对亮度，1.0 对应 80 nit。D3D11 静态 PQ／HLG 提交源端 HDR10 信息，HDR10+ 采用窗口 0 的峰值和有效平均值。亮度整数变化超过相对高值的 2% 时更新，最小母版亮度或原色变化也会触发更新，SDR 内容使用空 HDR10 数据块。ICC、用户 LUT 和杜比重整形进入原处理流程。固定输入与参考输出见 [FATE](../../fate/README.md#hq-的高精度-acm-与静态-hdr-直出)。
