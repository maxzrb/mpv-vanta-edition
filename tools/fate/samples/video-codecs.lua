-- 直接回放 mpv 轨道属性，避免用文件名推断格式。
local media = dofile(arg[1])
local cases = {
    {'actual-mpeg4', {codec='mpeg4', decoder='mpeg4', metadata={ENCODER='Lavc63.2.100 mpeg4'}},
        'MPEG-4 part 2'},
    {'misleading-title', {codec='mpeg4', title='libsvtav2.2.crf112',
        metadata={ENCODER='Lavc63.2.100 libsvtav2'}}},
    {'av2', {codec='av2'}, 'Alliance for Open Media AV2'},
    {'fourcc', {format='AV02'}},
    {'sample-entry', {codec='av2E'}},
    {'svt', {codec='libsvtav2'}},
    {'track-first', {codec='av2'}, 'MPEG-4 part 2'},
    {'svt-desc', {['codec-desc']='SVT-AV2 (Scalable Video Technology for AV2)'}},
    {'vvc', {codec='vvc', decoder='vvc'}, 'H.266 / VVC (Versatile Video Coding)'},
    {'vvenc', {codec='libvvenc'}},
    {'vvdec', {decoder='libvvdec'}},
    {'av1', {codec='av1', decoder='libdav1d'}, 'Alliance for Open Media AV1'},
    {'avs2', {codec='avs2', decoder='libdavs2'}},
    {'avs3', {codec='avs3', decoder='libuavs3d'}},
    {'avc', {codec='h264'}, 'H.264 / AVC / MPEG-4 AVC / MPEG-4 part 10'},
}
for _, case in ipairs(cases) do
    local info = media.from_snapshot({video_track=case[2], video_codec=case[3]})
    io.write(case[1], ' ', info.video_codec, '\n')
end

local precision = dofile(arg[2])
io.write('vvc-sw ', precision.decode_mode('no', 'vvc'), '\n')
io.write('no-name ', precision.decode_mode('no', nil), '\n')
io.write('pending ', precision.decode_mode(nil, 'libdav1d'), '\n')
io.write('hw-copy ', precision.decode_mode('d3d11va-copy', 'hevc'), '\n')
io.write('handoff ', precision.handoff('no', {}, {}, 'libdav1d'), '\n')
