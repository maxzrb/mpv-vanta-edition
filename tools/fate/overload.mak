# 固定样本由 overload.json 定义。可指定同参数的本地样本或带时序头的变体。
OVERLOAD_PYTHON ?= python
OVERLOAD_AV1_TARGETS = fate-overload-av1-mpv fate-overload-av1-catchup
FATE_HW-yes += $(OVERLOAD_AV1_TARGETS)
fate-overload-av1-mpv: OVERLOAD_AV1_MODE = --av1-hardware
fate-overload-av1-catchup: OVERLOAD_AV1_MODE = --av1-catchup
$(OVERLOAD_AV1_TARGETS): CMD = "$(OVERLOAD_PYTHON)" -B -X utf8 "$(OVERLOAD_ROOT)/tools/test-overload-fate.py" $(OVERLOAD_AV1_MODE) $(if $(OVERLOAD_AV1_SAMPLE),--av1-sample "$(OVERLOAD_AV1_SAMPLE)") </dev/null
$(OVERLOAD_AV1_TARGETS): CMP = rawdiff
$(OVERLOAD_AV1_TARGETS): REF = $(OVERLOAD_ROOT)/tools/fate/ref/$(@:fate-%=%)
