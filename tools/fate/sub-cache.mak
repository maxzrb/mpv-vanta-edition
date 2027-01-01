# 由 FFmpeg 构建目录的 MAKEFILES 引入，用实际 mpv 和固定输入运行。
SUB_CACHE_TARGETS = fate-sub-cache-sup fate-sub-cache-files fate-sub-cache-disc fate-sub-cache-limits fate-sub-cache-network fate-sub-cache-settings
FATE_HW-yes += $(SUB_CACHE_TARGETS)
SUB_CACHE_GPU ?= d3d11
SUB_CACHE_RCLONE ?= rclone
$(SUB_CACHE_TARGETS): CMD = "$(SUB_CACHE_PYTHON)" -X utf8 "$(SUB_CACHE_ROOT)/tools/test-sub-cache-fate.py" --mpv "$(SUB_CACHE_MPV)" --samples "$(SUB_CACHE_SAMPLES)" --case $(@:fate-sub-cache-%=%) --gpu-api $(SUB_CACHE_GPU) --rclone "$(SUB_CACHE_RCLONE)" --emit </dev/null
$(SUB_CACHE_TARGETS): CMP = rawdiff
$(SUB_CACHE_TARGETS): REF = $(SUB_CACHE_ROOT)/tools/fate/ref/$(@:fate-%=%)
