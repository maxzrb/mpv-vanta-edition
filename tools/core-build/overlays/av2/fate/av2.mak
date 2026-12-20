# 使用 FFmpeg FATE 和真实 mpv，逐帧比较 AVM 参考解码的原始像素校验和。
AV2_FATE := $(dir $(lastword $(MAKEFILE_LIST)))
AV2_MPV ?= mpv.com
AV2_LOG = tests/data/fate/$(@:fate-%=%).log
AV2_IVF = fate-av2-420-8 fate-av2-420-10 fate-av2-422-10 fate-av2-444-10
AV2_CONTAINERS = fate-av2-native fate-av2-vfw fate-av2-mp4 fate-av2-obu
AV2_TARGETS = $(AV2_IVF) $(AV2_CONTAINERS) fate-av2-seek fate-av2-pq fate-av2-pts fate-av2-mixed
FATE_HW-yes += $(AV2_TARGETS)

$(AV2_IVF): AV2_INPUT = $(@:fate-av2-%=%).ivf
fate-av2-native: AV2_INPUT = native.mkv
fate-av2-vfw: AV2_INPUT = vfw.mkv
fate-av2-mp4: AV2_INPUT = av02.mp4
fate-av2-obu: AV2_INPUT = 420-10.obu
fate-av2-mixed: AV2_INPUT = mixed.mkv
fate-av2-seek fate-av2-pq fate-av2-pts: AV2_INPUT = 420-10.ivf
fate-av2-seek: AV2_ARGS = --start=0.334 --hr-seek=yes --hr-seek-demuxer-offset=0
AV2_AUDIO = --no-audio --msg-level=all=no,ffmpeg=v
fate-av2-mixed: AV2_AUDIO = --ao=null --sid=1 --msg-level=all=no,vd=v,ad=v,sub=v,ffmpeg=v
fate-av2-mixed: AV2_EXTRACT = grep -oE "Selected decoder: (av2-runtime|aac)|Using subtitle decoder srt|checksum:[0-9A-F]{8}"
fate-av2-pts: AV2_EXTRACT = grep -oE "pts_time:[0-9.]+"
AV2_EXTRACT = grep -oE "checksum:[0-9A-F]{8}"
fate-av2-pq: AV2_EXTRACT = grep -oE "color_range:[^[:cntrl:]]+"

$(AV2_TARGETS): CMD = "$(AV2_MPV)" --no-config --no-msg-color --vo=null $(AV2_AUDIO) \
    --untimed --framedrop=no "--vf=lavfi=[showinfo]" \
    $(AV2_ARGS) "$(AV2_FATE)samples/$(AV2_INPUT)" >$(AV2_LOG) 2>&1 && $(AV2_EXTRACT) $(AV2_LOG)
$(AV2_TARGETS): CMP = rawdiff
$(AV2_TARGETS): REF = $(AV2_FATE)ref/$(@:fate-%=%)
$(AV2_CONTAINERS): REF = $(AV2_FATE)ref/av2-420-10

.PHONY: fate-av2
fate-av2: $(AV2_TARGETS)
