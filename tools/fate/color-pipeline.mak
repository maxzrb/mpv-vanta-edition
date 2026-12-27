# 在 FFmpeg 的 MAKEFILES 中加载。使用同一块 GPU 串行读回源平面、中间纹理和交换链。
COLOR_TESTS = fate-full-range-chroma fate-hq-wide-sdr fate-hq-wide-hdr fate-ictcp fate-ictcp-seek fate-ictcp-tags fate-hq-dense-gray
FATE_HW-yes += $(COLOR_TESTS)

fate-full-range-chroma: COLOR_RUN = test-full-range-midpoint.py
fate-hq-dense-gray: COLOR_RUN = test-gpu-pipeline-hdr.py
fate-hq-dense-gray: COLOR_ARGS = --dense-gray
fate-hq-wide-sdr: COLOR_KIND = native-sdr
fate-hq-wide-hdr: COLOR_KIND = native-hdr
fate-ictcp: COLOR_KIND = ictcp
fate-ictcp-tags: COLOR_RUN = test-color-input-paths-fate.py
fate-ictcp-tags: COLOR_ARGS = --ictcp-tags
fate-ictcp-seek: COLOR_RUN = test-gpu-readback-invariance.py
fate-ictcp-seek: COLOR_ARGS = --ictcp-seek
fate-hq-wide-sdr fate-hq-wide-hdr fate-ictcp: COLOR_RUN = test-gamut-general.py

$(COLOR_TESTS): CMD = "$(COLOR_PYTHON)" -B -X utf8 "$(COLOR_ROOT)/tools/$(COLOR_RUN)" \
    --mpv "$(COLOR_EXE)" $(if $(COLOR_KIND),--kind $(COLOR_KIND)) $(COLOR_ARGS) </dev/null
$(COLOR_TESTS): CMP = rawdiff
$(COLOR_TESTS): REF = $(COLOR_ROOT)/tools/fate/ref/$(@:fate-%=%)
