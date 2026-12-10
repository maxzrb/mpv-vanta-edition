# 由 FFmpeg 的 Makefile 通过 MAKEFILES 读取。
FATE_SAMPLES_FFMPEG += fate-avs2-bqsquare fate-avs3-party fate-avs3-market fate-libplacebo-scene

fate-avs2-bqsquare: CMD = ffmpeg -f avs2 -c:v libdavs2 -i $(TARGET_SAMPLES)/avs2-bqsquare.avs2 -an -c:v rawvideo -threads:v 1 -fps_mode passthrough -pix_fmt yuv420p -hash md5 -f hash - 2>/dev/null
fate-avs3-party: CMD = ffmpeg -f avs3 -c:v libuavs3d -i $(TARGET_SAMPLES)/avs3-party.avs3 -an -c:v rawvideo -threads:v 1 -fps_mode passthrough -pix_fmt yuv420p -hash md5 -f hash - 2>/dev/null
fate-avs3-market: CMD = ffmpeg -f avs3 -c:v libuavs3d -i $(TARGET_SAMPLES)/avs3-market.avs3 -an -c:v rawvideo -threads:v 1 -fps_mode passthrough -pix_fmt yuv420p10le -hash md5 -f hash - 2>/dev/null

tests/data/fate/avs-scene-layout.json: $(SAMPLES)/avs-scene-layout.json
	@mkdir -p $(@D)
	cp "$<" "$@"

fate-libplacebo-scene: tests/data/fate/avs-scene-layout.json
fate-libplacebo-scene: CMD = framemd5 -f lavfi -i color=red:s=64x48:r=4:d=1.5,format=rgba -f lavfi -i color=lime:s=64x48:r=4:d=1.5,format=rgba -filter_complex [0:v][1:v]libplacebo_scene=w=64:h=48:fps=4:format=rgba:/scene=tests/data/fate/avs-scene-layout.json[out] -map [out] -frames:v 6 -c:v rawvideo -threads:v 1

fate-avs2-bqsquare fate-avs3-party fate-avs3-market fate-libplacebo-scene: REF = $(AVS_SCENE_REF)/$(@:fate-%=%)
