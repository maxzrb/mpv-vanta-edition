# 由 FFmpeg 的 MAKEFILES 加载，CB1_MPV 指向与候选核心同目录的 mpv.com。
FATE_HW-yes += fate-cb1-stability-sdr fate-cb1-stability-hdr10

fate-cb1-stability-sdr: CB1_TARGET = --cb1-sdr=yes --target-peak=100 --target-prim=bt.709 --target-trc=gamma2.4
fate-cb1-stability-hdr10: CB1_TARGET = --cb1-hdr10=yes --target-peak=1000 --target-prim=bt.2020 --target-trc=pq
fate-cb1-stability-sdr fate-cb1-stability-hdr10: CMD = "$(CB1_MPV)" --no-config --no-audio --no-sub --no-osc --load-scripts=no --focus-on=never --geometry=320x192+20000+20000 \
    --vo=gpu-next --gpu-api=d3d11 --hwdec=no --video-sync=desync --framedrop=no --untimed --target-colorspace-hint=no --hdr-compute-peak=no \
    --msg-level=all=error,vo/gpu-next=trace,vo/gpu-next/libplacebo=error --no-msg-color --terminal=yes $(CB1_TARGET) \
    "$(CB1_ROOT)/tools/fate/samples/cb1-stability.mkv" >tests/data/fate/$(@:fate-%=%).log && \
    grep -oE "curve=(sdr|hdr10)/[0-9]+/[0-9]+/-?[0-9]+" tests/data/fate/$(@:fate-%=%).log | uniq -c
fate-cb1-stability-sdr fate-cb1-stability-hdr10: CMP = rawdiff
fate-cb1-stability-sdr fate-cb1-stability-hdr10: REF = $(CB1_ROOT)/tools/fate/ref/$(@:fate-%=%)

# 普通内容与关闭保护的样本按渲染库分代。历史原片目标仅有 7.391 的独立参考。
CB1_RGB_DIR = $(CB1_ROOT)/tools/fate/ref/cb1-7.420
CB1_RGB_TESTS = fate-cb1-fidelity-sdr fate-cb1-fidelity-hdr10 fate-cb1-cm4-sdr fate-cb1-cm4-hdr10 fate-cb1-off-sdr fate-cb1-off-hdr10
fate-cb1-cm4-sdr fate-cb1-cm4-hdr10: CB1_INPUT = --cm4
fate-cb1-off-sdr fate-cb1-off-hdr10: CB1_INPUT = --stability-sample --off
ifeq ($(CB1_LEGACY),1)
CB1_RGB_DIR = $(CB1_ROOT)/tools/fate/ref
ifdef CB1_SUNRISE
export CB1_SUNRISE
CB1_RGB_TESTS += fate-cb1-sunrise-sdr fate-cb1-sunrise-hdr10
fate-cb1-sunrise-sdr fate-cb1-sunrise-hdr10: CB1_INPUT = --sunrise --hwdec d3d11va
endif
endif
FATE_HW-yes += $(CB1_RGB_TESTS)
$(CB1_RGB_TESTS): CMD = "$(CB1_PYTHON)" -B -X utf8 "$(CB1_ROOT)/tools/test-cb1-fidelity-fate.py" \
    --mpv "$(CB1_EXE)" --mode $(lastword $(subst -, ,$@)) $(CB1_INPUT) </dev/null
$(CB1_RGB_TESTS): CMP = rawdiff
$(CB1_RGB_TESTS): REF = $(CB1_RGB_DIR)/$(@:fate-%=%)

ifneq ($(CB1_LEGACY),1)
# 有效画幅每帧取自 RPU，基底画面及字幕色块不变。
CB1_HWDEC ?= no

# 两段实拍素材只登记摘要。只有给出两个路径时才加入需要双层直采的硬件测试。
ifneq ($(and $(CB1_FEL_CM4),$(CB1_FEL_CM29)),)
# 分流时保持每个基础层包及增强层载荷，测试时间轴不依赖丢失的 DTS。
FATE_HW-yes += fate-cb1-fel-packets
fate-cb1-fel-packets: CMD = "$(CB1_PYTHON)" -B -X utf8 "$(CB1_ROOT)/tools/test-hq-dovi-fate.py" \
    --mpv "$(CB1_EXE)" --fel-packets "$(CB1_FEL_CM4)" "$(CB1_FEL_CM29)" </dev/null
fate-cb1-fel-packets: CMP = rawdiff
fate-cb1-fel-packets: REF = $(CB1_ROOT)/tools/fate/ref/cb1-fel-packets
FATE_HW-yes += fate-cb1-fel-transfer
fate-cb1-fel-transfer: CMD = "$(CB1_PYTHON)" -B -X utf8 "$(CB1_ROOT)/tools/test-hq-dovi-fate.py" \
    --mpv "$(CB1_EXE)" --fel-transfer "$(CB1_FEL_CM4)" "$(CB1_FEL_CM29)" </dev/null
fate-cb1-fel-transfer: CMP = rawdiff
fate-cb1-fel-transfer: REF = $(CB1_ROOT)/tools/fate/ref/cb1-fel-transfer
FATE_HW-yes += fate-cb1-fel-planes
fate-cb1-fel-planes: CMD = "$(CB1_PYTHON)" -B -X utf8 "$(CB1_ROOT)/tools/test-hq-dovi-fate.py" \
    --mpv "$(CB1_EXE)" --backend d3d11 --hwdec d3d11va --fel-planes "$(CB1_FEL_CM4)" "$(CB1_FEL_CM29)" </dev/null
fate-cb1-fel-planes: CMP = rawdiff
fate-cb1-fel-planes: REF = $(CB1_ROOT)/tools/fate/ref/cb1-fel-planes
# 同一像素位置分别验证重建、颜色解码、线性缩小和显示映射。
FATE_HW-yes += fate-cb1-fel-stages
fate-cb1-fel-stages: CMD = "$(CB1_PYTHON)" -B -X utf8 "$(CB1_ROOT)/tools/test-hq-dovi-fate.py" \
    --mpv "$(CB1_EXE)" --backend d3d11 --hwdec d3d11va --fel-stages --fel-planes "$(CB1_FEL_CM4)" "$(CB1_FEL_CM29)" </dev/null
fate-cb1-fel-stages: CMP = rawdiff
fate-cb1-fel-stages: REF = $(CB1_ROOT)/tools/fate/ref/cb1-fel-stages
# 不挂载任何诊断着色器，按呈现帧号核对真实缩小与显示映射输出。
CB1_FEL_PRESENT = fate-cb1-fel-present fate-cb1-fel-present-reference
FATE_HW-yes += $(CB1_FEL_PRESENT)
fate-cb1-fel-present: CB1_FEL_SDR = bright
fate-cb1-fel-present-reference: CB1_FEL_SDR = reference
$(CB1_FEL_PRESENT): CMD = "$(CB1_PYTHON)" -B -X utf8 "$(CB1_ROOT)/tools/benchmark-playback.py" \
    --mpv "$(CB1_EXE)" --fel-sdr $(CB1_FEL_SDR) --fel-present "$(CB1_FEL_CM4)" "$(CB1_FEL_CM29)" </dev/null
$(CB1_FEL_PRESENT): CMP = rawdiff
$(CB1_FEL_PRESENT): REF = $(CB1_ROOT)/tools/fate/ref/$(@:fate-%=%)
endif

CB1_AREA_TESTS = fate-cb1-area-sdr fate-cb1-area-hdr10
FATE_HW-yes += $(CB1_AREA_TESTS)
$(CB1_AREA_TESTS): CMD = "$(CB1_PYTHON)" -B -X utf8 "$(CB1_ROOT)/tools/test-cb1-area-fate.py" \
    --mpv "$(CB1_EXE)" --mode $(lastword $(subst -, ,$@)) --hwdec $(CB1_HWDEC) </dev/null
$(CB1_AREA_TESTS): CMP = rawdiff
$(CB1_AREA_TESTS): REF = $(CB1_ROOT)/tools/fate/ref/$(@:fate-%=%)

# 同一核心上逐帧检查正常内容不变、异常亮度的抑制范围和真实切镜的响应。
CB1_TEMPORAL_TESTS = fate-cb1-temporal-sdr fate-cb1-temporal-hdr10
FATE_HW-yes += $(CB1_TEMPORAL_TESTS)
$(CB1_TEMPORAL_TESTS): CMD = "$(CB1_PYTHON)" -B -X utf8 "$(CB1_ROOT)/tools/test-cb1-temporal-fate.py" \
    --mpv "$(CB1_EXE)" --mode $(lastword $(subst -, ,$@)) --dense --hwdec $(CB1_HWDEC) \
    $(if $(CB1_REPORT),--report "$(CB1_REPORT)") </dev/null
$(CB1_TEMPORAL_TESTS): CMP = rawdiff
$(CB1_TEMPORAL_TESTS): REF = $(CB1_ROOT)/tools/fate/ref/$(@:fate-%=%)

# 用真实交换链的线性读数核对 HQ 杜比映射白，允许指定独立的旧核做 CB1 灰轴基准。
FATE_HW-yes += fate-hq-dovi
fate-hq-dovi: CMD = "$(CB1_PYTHON)" -B -X utf8 "$(CB1_ROOT)/tools/test-hq-dovi-fate.py" \
    --mpv "$(CB1_EXE)" $(if $(CB1_REFERENCE),--reference-mpv "$(CB1_REFERENCE)") </dev/null
fate-hq-dovi: CMP = rawdiff
fate-hq-dovi: REF = $(CB1_ROOT)/tools/fate/ref/hq-dovi

# 比较跳变前后的连续单步、定位、回看和暂停时开关保护的首次呈现。
FATE_HW-yes += fate-dovi-seek
fate-dovi-seek: CMD = "$(CB1_PYTHON)" -B -X utf8 "$(CB1_ROOT)/tools/test-hq-dovi-fate.py" \
    --mpv "$(CB1_EXE)" --seek-history </dev/null
fate-dovi-seek: CMP = rawdiff
fate-dovi-seek: REF = $(CB1_ROOT)/tools/fate/ref/dovi-seek

# 全范围 P5 没有兼容的 HDR10 基础层，静态偏好也必须保留当帧的杜比重建。
FATE_HW-yes += fate-dovi-profile5
fate-dovi-profile5: CMD = "$(CB1_PYTHON)" -B -X utf8 "$(CB1_ROOT)/tools/test-hq-dovi-fate.py" \
    --mpv "$(CB1_EXE)" --profile5 </dev/null
fate-dovi-profile5: CMP = rawdiff
fate-dovi-profile5: REF = $(CB1_ROOT)/tools/fate/ref/dovi-profile5

# 两档参考白分别验证普通 SDR、SDR ACM 和 HDR 桌面强制 SDR 的实际交换链。
FATE_HW-yes += fate-cb1-managed
fate-cb1-managed: CMD = "$(CB1_PYTHON)" -B -X utf8 "$(CB1_ROOT)/tools/test-hq-dovi-fate.py" \
    --mpv "$(CB1_EXE)" --managed --backend d3d11 --hwdec $(CB1_HWDEC) </dev/null
fate-cb1-managed: CMP = rawdiff
fate-cb1-managed: REF = $(CB1_ROOT)/tools/fate/ref/cb1-managed

# 经过一次 FFmpeg 帧转换后，杜比静态选择与母版峰值的来源都必须保留。
FATE_HW-yes += fate-dovi-filter-roundtrip fate-hq-filter-peak
fate-dovi-filter-roundtrip: CMD = "$(CB1_PYTHON)" -B -X utf8 "$(CB1_ROOT)/tools/test-hq-dovi-fate.py" \
    --mpv "$(CB1_EXE)" --filter-roundtrip </dev/null
fate-hq-filter-peak: CMD = "$(CB1_PYTHON)" -B -X utf8 "$(CB1_ROOT)/tools/test-hq-3fp-static-hdr-fate.py" \
    --mpv "$(CB1_EXE)" --filter-peaks </dev/null
fate-dovi-filter-roundtrip fate-hq-filter-peak: CMP = rawdiff
fate-dovi-filter-roundtrip fate-hq-filter-peak: REF = $(CB1_ROOT)/tools/fate/ref/$(@:fate-%=%)
endif
