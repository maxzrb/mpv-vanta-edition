# 由 GNU make / FATE 引入，直接运行真实 mpv，不另写测试应用。
AV3A_OVERLAY ?= $(abspath $(dir $(lastword $(MAKEFILE_LIST)))..)
AV3A_MPV ?= mpv.com
AV3A_SAMPLE_RAW ?= $(AV3A_OVERLAY)/fate/samples/av3a-ref8.av3a
AV3A_SAMPLE_MP4 ?= $(AV3A_OVERLAY)/fate/samples/av3a-ref8.mp4
AV3A_SAMPLE_TS ?= $(AV3A_OVERLAY)/fate/samples/av3a-ref8.ts
AV3A_REF_DIR ?= $(AV3A_OVERLAY)/fate/ref
AV3A_WORK ?= $(CURDIR)/tmp/av9/av3/av3a-fate

AV3A_CORE_TARGETS = fate-av3a-raw fate-av3a-mp4 fate-av3a-ts fate-av3a-speakers fate-av3a-binaural fate-av3a-content-info fate-av3a-content-preselection
AV3A_TARGETS = $(AV3A_CORE_TARGETS)
ifneq ($(strip $(AV3A_SCRIPT)),)
AV3A_TARGETS += fate-av3a-script
endif
FATE_AV3A_TARGETS += $(AV3A_TARGETS)
FATE_HW-yes += $(AV3A_TARGETS)

AV3A_MPV_FLAGS = --no-config --no-video --ad-av3a-render=native --msg-level=all=error
AV3A_PCM_FLAGS = --ao=pcm --ao-pcm-waveheader=yes --audio-format=s16 --audio-channels=auto
AV3A_RAW_FLAGS = --ao=pcm --ao-pcm-waveheader=no --audio-format=s16 --audio-channels=auto
AV3A_PROBE_FLAGS = --ao=null --keep-open=yes "--script=$(AV3A_OVERLAY)/fate/samples/av3a-probe.lua"

fate-av3a-raw: CMD = rm -f "$(AV3A_WORK)/av3a-raw.wav" && mkdir -p "$(AV3A_WORK)" && "$(AV3A_MPV)" $(AV3A_MPV_FLAGS) $(AV3A_PCM_FLAGS) "--ao-pcm-file=$(AV3A_WORK)/av3a-raw.wav" "$(AV3A_SAMPLE_RAW)" >/dev/null 2>&1 && cat "$(AV3A_WORK)/av3a-raw.wav"

fate-av3a-mp4: CMD = rm -f "$(AV3A_WORK)/av3a-mp4.wav" && mkdir -p "$(AV3A_WORK)" && "$(AV3A_MPV)" $(AV3A_MPV_FLAGS) $(AV3A_PCM_FLAGS) "--ao-pcm-file=$(AV3A_WORK)/av3a-mp4.wav" "$(AV3A_SAMPLE_MP4)" >/dev/null 2>&1 && cat "$(AV3A_WORK)/av3a-mp4.wav"

fate-av3a-ts: CMD = rm -f "$(AV3A_WORK)/av3a-ts.wav" && mkdir -p "$(AV3A_WORK)" && "$(AV3A_MPV)" $(AV3A_MPV_FLAGS) $(AV3A_PCM_FLAGS) "--ao-pcm-file=$(AV3A_WORK)/av3a-ts.wav" "$(AV3A_SAMPLE_TS)" >/dev/null 2>&1 && cat "$(AV3A_WORK)/av3a-ts.wav"

fate-av3a-speakers: CMD = rm -f "$(AV3A_WORK)/av3a-speakers.wav" && mkdir -p "$(AV3A_WORK)" && "$(AV3A_MPV)" --no-config --no-video --ad-av3a-render=speakers --msg-level=all=error $(AV3A_PCM_FLAGS) "--ao-pcm-file=$(AV3A_WORK)/av3a-speakers.wav" "$(AV3A_SAMPLE_RAW)" >/dev/null 2>&1 && cat "$(AV3A_WORK)/av3a-speakers.wav"

fate-av3a-binaural: CMD = rm -f "$(AV3A_WORK)/av3a-binaural.pcm" && mkdir -p "$(AV3A_WORK)" && "$(AV3A_MPV)" --no-config --no-video --ad-av3a-render=binaural --msg-level=all=error $(AV3A_RAW_FLAGS) "--ao-pcm-file=$(AV3A_WORK)/av3a-binaural.pcm" "$(AV3A_SAMPLE_RAW)" >/dev/null 2>&1 && cat "$(AV3A_WORK)/av3a-binaural.pcm"

fate-av3a-content-info: CMD = rm -f "$(AV3A_WORK)/av3a-content-info.txt" && mkdir -p "$(AV3A_WORK)" && "$(AV3A_MPV)" $(AV3A_MPV_FLAGS) $(AV3A_PROBE_FLAGS) "--script-opts=av3a-probe-out=$(AV3A_WORK)/av3a-content-info.txt" "$(AV3A_SAMPLE_RAW)" >/dev/null 2>&1 && cat "$(AV3A_WORK)/av3a-content-info.txt"

fate-av3a-content-preselection: CMD = rm -f "$(AV3A_WORK)/av3a-content-preselection.txt" && mkdir -p "$(AV3A_WORK)" && "$(AV3A_MPV)" $(AV3A_MPV_FLAGS) --ad-av3a-content=3 $(AV3A_PROBE_FLAGS) "--script-opts=av3a-probe-out=$(AV3A_WORK)/av3a-content-preselection.txt" "$(AV3A_SAMPLE_RAW)" >/dev/null 2>&1 && cat "$(AV3A_WORK)/av3a-content-preselection.txt"

fate-av3a-script: CMD = rm -f "$(AV3A_WORK)/av3a-script-probe.txt" "$(AV3A_WORK)/uosc.lua" && mkdir -p "$(AV3A_WORK)" && cp "$(AV3A_OVERLAY)/fate/samples/av3a-script-driver.lua" "$(AV3A_WORK)/uosc.lua" && "$(AV3A_MPV)" $(AV3A_MPV_FLAGS) --ao=null --keep-open=yes "--script=$(AV3A_SCRIPT)" "--script=$(AV3A_WORK)/uosc.lua" "--script-opts=uosc-av3a-probe-out=$(AV3A_WORK)/av3a-script-probe.txt" "$(AV3A_SAMPLE_RAW)" >/dev/null 2>&1 && cat "$(AV3A_WORK)/av3a-script-probe.txt"

fate-av3a-raw fate-av3a-mp4 fate-av3a-ts: CMP = rawdiff
fate-av3a-raw fate-av3a-mp4 fate-av3a-ts: REF = $(AV3A_REF_DIR)/av3a-ref8-yaoplayer.wav
fate-av3a-speakers: CMP = rawdiff
fate-av3a-speakers: REF = $(AV3A_REF_DIR)/av3a-ref8-yaoplayer.wav
fate-av3a-binaural: CMP = rawdiff
fate-av3a-binaural: REF = $(AV3A_REF_DIR)/av3a-ref8-binaural-hrtf.pcm
fate-av3a-content-info fate-av3a-content-preselection: CMP = rawdiff
fate-av3a-content-info: REF = $(AV3A_REF_DIR)/av3a-content-info
fate-av3a-content-preselection: REF = $(AV3A_REF_DIR)/av3a-content-preselection
fate-av3a-script: CMP = rawdiff
fate-av3a-script: REF = $(AV3A_REF_DIR)/av3a-script-menu
