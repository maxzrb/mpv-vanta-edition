# 使用 FFmpeg 的硬件测试集合与原生参考文件比较器。
FATE_HW-yes += fate-hdr-subs-d3d11 fate-hdr-subs-vulkan

fate-hdr-subs-d3d11 fate-hdr-subs-vulkan: CMD = "$(HDR_PYTHON)" -X utf8 "$(HDR_ROOT)/tools/test-hdr-subs-fate.py" --mpv "$(HDR_MPV)" --gpu-api $(@:fate-hdr-subs-%=%) --emit </dev/null
fate-hdr-subs-d3d11 fate-hdr-subs-vulkan: CMP = rawdiff
fate-hdr-subs-d3d11 fate-hdr-subs-vulkan: REF = $(HDR_ROOT)/tools/fate/ref/hdr-subs
