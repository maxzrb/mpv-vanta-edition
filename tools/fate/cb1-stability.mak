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

# 正常样本使用未加保护的原始 CB1 逐帧参考，日出片段使用上一版防跳变核心的参考。
CB1_RGB_TESTS = fate-cb1-fidelity-sdr fate-cb1-fidelity-hdr10 fate-cb1-cm4-sdr fate-cb1-cm4-hdr10
fate-cb1-cm4-sdr fate-cb1-cm4-hdr10: CB1_INPUT = --cm4
ifdef CB1_SUNRISE
export CB1_SUNRISE
CB1_RGB_TESTS += fate-cb1-sunrise-sdr fate-cb1-sunrise-hdr10
fate-cb1-sunrise-sdr fate-cb1-sunrise-hdr10: CB1_INPUT = --sunrise --hwdec d3d11va
endif
FATE_HW-yes += $(CB1_RGB_TESTS)
$(CB1_RGB_TESTS): CMD = "$(CB1_PYTHON)" -X utf8 "$(CB1_ROOT)/tools/test-cb1-fidelity-fate.py" \
    --mpv "$(CB1_EXE)" --mode $(lastword $(subst -, ,$@)) $(CB1_INPUT) </dev/null
$(CB1_RGB_TESTS): CMP = rawdiff
$(CB1_RGB_TESTS): REF = $(CB1_ROOT)/tools/fate/ref/$(@:fate-%=%)

# 开关关闭时必须回到未加保护的原始 CB1 渲染。
FATE_HW-yes += fate-cb1-off-sdr fate-cb1-off-hdr10
fate-cb1-off-sdr fate-cb1-off-hdr10: CMD = "$(CB1_PYTHON)" -X utf8 "$(CB1_ROOT)/tools/test-cb1-fidelity-fate.py" \
    --mpv "$(CB1_EXE)" --mode $(lastword $(subst -, ,$@)) --stability-sample --off </dev/null
fate-cb1-off-sdr fate-cb1-off-hdr10: CMP = rawdiff
fate-cb1-off-sdr fate-cb1-off-hdr10: REF = $(CB1_ROOT)/tools/fate/ref/$(@:fate-%=%)
