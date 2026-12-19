# 由 GNU make / FATE 引入，使用真实 mpv 和用户本地提供的测试插件运行。
VST3_OVERLAY ?= $(abspath $(dir $(lastword $(MAKEFILE_LIST)))..)
VST3_SAMPLE ?= $(VST3_OVERLAY)/fate/samples/vst3-input.wav
VST3_REF_DIR ?= $(VST3_OVERLAY)/fate/ref
VST3_WORK ?= $(CURDIR)/tmp/vst3-fate
VST3_PLUGIN_LEN := $(shell printf '%s' "$(VST3_TEST_PLUGIN)" | wc -c | tr -d ' ')

VST3_AUDIO_TARGETS = fate-vst3-bypass fate-vst3-3bandeq-flat
VST3_EDITOR_TARGETS = fate-vst3-editor
VST3_TARGETS = $(VST3_AUDIO_TARGETS) $(VST3_EDITOR_TARGETS)
FATE_VST3_TARGETS += $(VST3_TARGETS)
FATE_HW-yes += $(VST3_TARGETS)

fate-vst3-bypass: CMD = rm -f "$(VST3_WORK)/vst3-bypass.raw" && mkdir -p "$(VST3_WORK)" && "$(VST3_MPV)" --no-config --no-video --audio-format=floatp --audio-channels=stereo --ao=pcm "--ao-pcm-file=$(VST3_WORK)/vst3-bypass.raw" --ao-pcm-waveheader=no --msg-level=all=error "--af=@vst3:vst3=file=%$(VST3_PLUGIN_LEN)%$(VST3_TEST_PLUGIN):block-size=1024:bypass=yes" "$(VST3_SAMPLE)" >/dev/null 2>&1 && sha256sum "$(VST3_WORK)/vst3-bypass.raw" | cut -d " " -f1

fate-vst3-3bandeq-flat: CMD = rm -f "$(VST3_WORK)/vst3-3bandeq-flat.raw" && mkdir -p "$(VST3_WORK)" && "$(VST3_MPV)" --no-config --no-video --audio-format=floatp --audio-channels=stereo --ao=pcm "--ao-pcm-file=$(VST3_WORK)/vst3-3bandeq-flat.raw" --ao-pcm-waveheader=no --msg-level=all=error "--af=@vst3:vst3=file=%$(VST3_PLUGIN_LEN)%$(VST3_TEST_PLUGIN):block-size=1024" "$(VST3_SAMPLE)" >/dev/null 2>&1 && sha256sum "$(VST3_WORK)/vst3-3bandeq-flat.raw" | cut -d " " -f1

fate-vst3-editor: CMD = rm -f "$(VST3_WORK)/vst3-editor.log" "$(VST3_WORK)/vst3-editor-status.json" && mkdir -p "$(VST3_WORK)" && "$(VST3_MPV)" --no-config --no-video --audio-format=floatp --audio-channels=stereo --ao=null --msg-level=all=error "--script=$(VST3_OVERLAY)/fate/samples/vst3-editor.lua" "--script-opts=vst3-editor-status=$(VST3_WORK)/vst3-editor-status.json" "--af=@vst3:vst3=file=%$(VST3_PLUGIN_LEN)%$(VST3_TEST_PLUGIN):block-size=1024" "$(VST3_SAMPLE)" >"$(VST3_WORK)/vst3-editor.log" 2>/dev/null && grep -E '^(has_editor|editor_open|editor_hwnd_positive|editor_open_after_close)=' "$(VST3_WORK)/vst3-editor.log"

$(VST3_AUDIO_TARGETS): CMP = rawdiff
$(VST3_AUDIO_TARGETS): REF = $(VST3_REF_DIR)/$(@:fate-%=%)
fate-vst3-editor: CMP = one-offtest
fate-vst3-editor: REF = $(VST3_REF_DIR)/vst3-editor
