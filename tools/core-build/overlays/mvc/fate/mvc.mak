# 由 FFmpeg FATE 的 MAKEFILES 引入，用真实 mpv 与固定样本验证 MVC 解码。
# 调用时提供 MVC_ROOT（仓库根目录）和 MVC_MPV（候选 mpv.com）。

MVC_SAMPLES ?= $(MVC_ROOT)/tools/core-build/overlays/mvc/fate/samples
MVC_REF ?= $(MVC_ROOT)/tools/core-build/overlays/mvc/fate/ref
MVC_LOG = tests/data/fate/$(@:fate-%=%).log

MVC_FATE_TARGETS = \
	fate-mvc-auto-raw \
	fate-mvc-auto-mkv \
	fate-mvc-auto-ts \
	fate-mvc-tab \
	fate-mvc-2d \
	fate-mvc-ordering \
	fate-mvc-h264-2d
FATE_HW-yes += $(MVC_FATE_TARGETS)

fate-mvc-auto-raw fate-mvc-auto-mkv fate-mvc-auto-ts: MVC_ARGS = --frames=9 --mvc-3d=auto
fate-mvc-tab: MVC_ARGS = --frames=9 --mvc-3d=tab
fate-mvc-2d: MVC_ARGS = --frames=9 --mvc-3d=2d
fate-mvc-ordering: MVC_ARGS = --frames=8 --mvc-3d=auto --demuxer-lavf-format=h264
fate-mvc-h264-2d: MVC_ARGS = --frames=3

fate-mvc-auto-raw: MVC_INPUT = $(MVC_SAMPLES)/MVCDS-4.264
fate-mvc-auto-mkv: MVC_INPUT = $(MVC_SAMPLES)/mvc-test.mkv
fate-mvc-auto-ts: MVC_INPUT = $(MVC_SAMPLES)/mvc-test.ts
fate-mvc-tab: MVC_INPUT = $(MVC_SAMPLES)/MVCDS-4.264
fate-mvc-2d: MVC_INPUT = $(MVC_SAMPLES)/MVCDS-4.264
fate-mvc-ordering: MVC_INPUT = $(MVC_SAMPLES)/mvc_display_ordering.264
fate-mvc-h264-2d: MVC_INPUT = $(MVC_SAMPLES)/h264_2d.264

MVC_COMMON = --no-config --load-scripts=no --no-msg-color --vo=null --ao=null \
	--msg-level=all=no,vd=v,ffmpeg=v '--vf=lavfi=[showinfo]'
MVC_EXTRACT = grep -oE \
	'Opened edge264-mvc [^ ]+|Decoder format: [0-9]+x[0-9]+|stereo=(sbs2l|ab2l|mono)|s:[0-9]+x[0-9]+|checksum:[0-9A-F]{8}'

define MVC_RUN
"$(MVC_MPV)" $(MVC_COMMON) $(MVC_ARGS) "$(MVC_INPUT)" >$(MVC_LOG) 2>&1 \
	&& $(MVC_EXTRACT) $(MVC_LOG)
endef

$(MVC_FATE_TARGETS): CMD = $(MVC_RUN)
$(MVC_FATE_TARGETS): CMP = rawdiff
$(MVC_FATE_TARGETS): REF = $(MVC_REF)/$(@:fate-%=%)

# 普通 2D H.264 必须继续由标准 FFmpeg 解码，不能被 MVC 自动识别拦截。
fate-mvc-h264-2d: CMD = "$(MVC_MPV)" $(MVC_COMMON) $(MVC_ARGS) "$(MVC_INPUT)" \
	>$(MVC_LOG) 2>&1 && { \
	if grep -q 'Opened edge264' $(MVC_LOG); then echo intercepted; else echo standard-h264; fi; \
	$(MVC_EXTRACT) $(MVC_LOG); \
	}
