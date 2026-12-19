# AV3A 运动 FATE 说明

`tools/test-core-runtime-fate.py` 在真实候选 mpv 上运行四条固定运动码流，并分别检查 7.1.4 与双耳输出。参考方向来自输入轨迹，不保存任何候选输出测量值作为期望。

## 固定样片

| 样片 | Profile | 输出能力 | SHA-256 |
| --- | --- | --- | --- |
| `samples/av3a-motion-mixed.av3a` | Mixed | 5.1.4 声床 + 对象 0，对象含 880 Hz 测试音 | `f8bd523ec7123cb9f9110425d60c9d328d368a007d74c46be182df43a72c6d17` |
| `samples/av3a-motion-hoa1.av3a` | Hoa1 | 一阶 ACN，4 通道 | `c71854cce29345f0412117cd7a1629cd5658e3cd5c0b37916f8422ea6a5ceffe` |
| `samples/av3a-motion-hoa2.av3a` | Hoa2 | 二阶 ACN，9 通道 | `9616851a17fe75b9dae4cc36fa92a9e65878263ae9c49f60973a60d70547d4c0` |
| `samples/av3a-motion-hoa3.av3a` | Hoa3 | 三阶 ACN，16 通道 | `9be15c8bb79483b12969fb06616a66b545f92fd4b7ad97f253eb03e44992979b` |

四条码流均由公开参考编码器 `AVS3A_RMv3.3.1` 生成。输入 WAV 使用标准 44 字节头，Mixed 对象位于零基通道 10，输入频率顺序已经解码核对。

## 输入方向与参考

- 统一解释为正方位向左。HOA 的 ACN 1 为 `Y`，其正方向为左。Mixed 中对象方位角的正方向同样为左。
- 三阶 HOA 共用同一条连续轨迹。
  - 0.000 至 0.500 秒：右后侧到正前，仰角 15 度升到 25 度。
  - 0.500 至 1.000 秒：正前到左后侧，仰角 25 度升到 40 度。
  - 1.000 至 1.500 秒：左后侧到正前，仰角 40 度降到 25 度。
  - 1.500 至 2.000 秒：正前到右后侧，仰角 25 度降到 15 度。
- Mixed 对象在 94 个编码帧内从方位约 -120 度移动到 +120 度，仰角固定约 37.14 度。负方位为右，正方位为左。
- `ref/av3a-motion-mixed-positions.csv` 是 Mixed 元数据输入轨迹。
- `ref/av3a-motion-hoa-directions.csv` 是由作者输入分段公式算出的逐帧 HOA 方向及正交归一化基函数。
- `ref/av3a-motion-reference.json` 把 94 帧分成 `0:24`、`24:47`、`47:71`、`71:94` 四个测量窗口，只保存由输入方向确定的期望侧别和方向范围。

期望侧别如下，均由输入方向确定。

| 样本 | 窗口 1 | 窗口 2 | 窗口 3 | 窗口 4 |
| --- | --- | --- | --- | --- |
| Mixed，880 Hz 对象 | 右 | 右 | 左 | 左 |
| HOA1、HOA2、HOA3 | 右 | 左 | 左 | 右 |

## 候选输出断言

- 每条样片分别运行 `--ad-av3a-render=speakers` 和 `--ad-av3a-render=binaural`，共 8 个输出。
- 7.1.4 输出必须是 48 kHz、16 bit、12 声道、96,256 帧。左声道索引为 `0, 4, 6, 8, 10`，右声道索引为 `1, 5, 7, 9, 11`，离散 LFE 为索引 3。
- 双耳输出必须是 48 kHz、16 bit、2 声道、96,256 帧。左耳为索引 0，右耳为索引 1。
- Mixed 在每个 1024 样本帧内用标准库 Goertzel 算法提取 880 Hz 分量，再累计各窗口的左右能量。结果不依赖声床中的其他固定测试音。
- HOA 在 7.1.4 输出上累计左右声道组平方和，在双耳输出上累计左右耳平方和，不做频率筛选。ACN 1 的正 `Y` 解释为左，与输入轨迹参考一致。
- 每个窗口的期望侧必须比另一侧至少高 1 dB。候选当前实测最小优势超过 2 dB。
- 三份 HOA 的 7.1.4 离散 LFE 通道必须逐样本为零。双耳输出不存在独立 LFE 通道。

## 运行

```powershell
python tools/test-core-runtime-fate.py --mpv tmp/vanta-av/app/mpv.exe
```

成功时解码测试摘要包含：

```text
AV3A motion 8/8 outputs, 32/32 direction windows, 3/3 HOA without LFE
```
