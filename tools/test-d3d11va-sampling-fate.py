"""D3D11VA 采样 FATE。用普通复制作为独立对照，逐位比较实际交换链全部有效像素。"""
import argparse
import hashlib
import json
from fractions import Fraction
from pathlib import Path
import re
import runpy
import subprocess
import time

import numpy as np

from run_hidden import ensure_hidden_desktop


ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
OUT = ROOT / 'tmp/lossless/sampling'
FFMPEG = ROOT / 'runtimes/ffmpeg/ffmpeg.exe'
NAME = 'd3d11va-sampling'
SHADER = ROOT / 'portable_config/shaders/AMD/AMD_CAS_luma_RT.glsl'
SAMPLES = json.loads((FATE / 'samples' / (NAME + '.json')).read_text(encoding='utf-8'))
TILES = json.loads((FATE / 'samples/hq-3fp-static-hdr.json').read_text(encoding='utf-8'))['color_tiles_yuv10']
READER = runpy.run_path(str(ROOT / 'tools/gpu-readback.py'))


def fixture(name):
    w, h, bits, transfer, codec, pattern = SAMPLES['inputs'][name]
    if pattern in ('cb1-stability.mkv', 'cb1-area.mkv', 'cb1-ramp.mkv', 'cb1-profile5.mkv', 'cb1-trim.mkv'):
        return FATE / 'samples' / pattern
    # 色块复现底部污染，非平坦细节检出子像素位置变化。每帧相同，读回不依赖播放时钟。
    planes = []
    for index in range(3):
        width, height = (w, h) if index == 0 else ((w + 1) // 2, (h + 1) // 2)
        y, x = np.ogrid[:height, :width]
        if pattern == 'tiles':
            data = np.array(TILES)[:, index][(y * 4 // height) * 4 + x * 4 // width]
        else:
            # 控制单个关键帧的码量，避免超过硬解器的位流缓冲区。
            u, v = x // 16, y // 16
            # 四周保留逐样点纹理，内部用不同相位的色块覆盖完整信号范围。
            u = np.where((x < 8) | (x >= width - 8), x, u)
            v = np.where((y < 8) | (y >= height - 8), y, v)
            level = (u * 13 + v * 7 + (u ^ (v + index * 17))) % 173
            data = (32 + level if index == 0 else 85 + (level % 87)) << (bits - 8)
            data = data + ((u + v + index) & ((1 << (bits - 8)) - 1))
        planes.append(data.astype('<u2' if bits == 10 else 'u1').tobytes())
    raw = b''.join(planes)
    fmt = 'yuv420p10le' if bits == 10 else 'yuv420p'
    hdr = transfer != 'sdr'
    tags = ['-color_range', 'tv', '-colorspace', 'bt2020nc' if hdr else 'bt709',
            '-color_primaries', 'bt2020' if hdr else 'bt709', '-color_trc',
            {'pq': 'smpte2084', 'hlg': 'arib-std-b67', 'sdr': 'bt709'}[transfer]]
    params = ('lossless=1' if pattern == 'tiles' else 'qp=16') + ':log-level=error:pools=2:frame-threads=1'
    if hdr:
        params += ':max-cll=400,55:master-display=G(8500,39850)B(6550,2300)R(35400,14600)WP(15635,16450)L(10000000,10)'
    if codec == 'hevc':
        encoder = ['-c:v', 'libx265', '-preset', 'ultrafast', '-x265-params', params]
    elif codec == 'av1':
        # AV1 允许奇数画幅，用于核验即使解码表面尺寸对齐也不能放行直采。
        encoder = ['-c:v', 'libaom-av1', '-cpu-used', '8', '-threads', '2', '-crf', '18']
        if pattern == 'grain':
            encoder += ['-aom-params', 'film-grain-test=1']
    else:
        assert codec == 'h264'
        encoder = ['-c:v', 'libx264', '-preset', 'ultrafast', '-threads', '2', '-qp', '12', '-g', '1']
    ff = [str(FFMPEG), '-nostdin', '-v', 'error']
    media = OUT / (name + '.mkv')
    still = OUT / (name + '-intra.mkv')
    subprocess.run(ff + ['-y', '-f', 'rawvideo', '-pix_fmt', fmt, '-s', f'{w}x{h}',
                   '-framerate', SAMPLES['rate'], *tags, '-i', 'pipe:0',
                   '-frames:v', '1', *encoder, *tags, str(still)], cwd=OUT, input=raw, timeout=60, check=True)
    # 同一编码帧重复封装，不让预测残差随帧号变化干扰两次读取。
    subprocess.run(ff + ['-y', '-stream_loop', '23', '-i', str(still), '-c', 'copy', str(media)],
                   check=True, cwd=OUT, timeout=30)
    frame = subprocess.check_output(ff + ['-i', str(media), '-frames:v', '1', '-pix_fmt', fmt,
                                          '-f', 'rawvideo', '-'], cwd=OUT, timeout=30)
    if pattern == 'grain':
        # 检查码流的颗粒参数，防止编码器悄悄忽略选项后误测普通 AV1。
        probe = subprocess.check_output([str(FFMPEG.with_name('ffprobe.exe')), '-v', 'error',
            '-export_side_data', '+film_grain', '-show_entries', 'frame_side_data=side_data_type',
            '-of', 'json', str(still)], cwd=OUT, timeout=20)
        assert any(d['side_data_type'] == 'Film grain parameters'
                   for d in json.loads(probe)['frames'][0]['side_data_list']), name
    if pattern == 'tiles':
        assert frame == raw, '固定样片未能无损往返 ' + name
    else:
        # H.264 无损档不属于常规硬解支持范围。帧内编码后复核首尾帧一致。
        last = subprocess.check_output(ff + ['-sseof', '-0.08', '-i', str(media), '-frames:v', '1',
                                             '-pix_fmt', fmt, '-f', 'rawvideo', '-'], cwd=OUT, timeout=30)
        assert frame == last and len(frame) == len(raw), '帧内样片不一致 ' + name
    return media


def color_options(route):
    hq = route.startswith('hq')
    opts = ['--hq-3fp-color=' + ('yes' if hq else 'no'),
            '--hq-3fp-sdr-peak=' + ('200' if route in ('hq', 'hq-srgb') else '0'),
            '--hdr-reference-white=80', '--hdr-compute-peak=' + ('no' if hq else 'auto'),
            '--hdr-contrast-recovery=' + ('0' if hq else '0.30'),
            '--hdr-peak-percentile=99.995', '--hdr-peak-decay-rate=20', '--hdr-scene-threshold-low=1.0',
            '--hdr-scene-threshold-high=3.0', '--allow-delayed-peak-detect=no',
            '--dither-depth=' + ('no' if hq else 'auto'), '--dither=fruit', '--dither-size-fruit=6',
            '--libplacebo-opts=lut3d_size_I=' + ('96,lut3d_size_C=64' if hq else '48,lut3d_size_C=32')
            + ',lut3d_size_h=256',
            '--target-contrast=inf', '--target-prim=bt.709', '--target-colorspace-hint=yes']
    # 固定实机标准 SDR 与 HQ ACM 的呈现格式，便于在不同桌面状态下复测。
    if route == 'desktop':
        return opts + ['--target-trc=gamma2.2', '--target-contrast=auto', '--hdr-reference-white=auto',
                       '--target-colorspace-hint=no', '--d3d11-output-format=rgb10_a2', '--d3d11-output-csp=srgb']
    if route == 'hq-acm':
        opts += ['--hq-3fp-sdr-peak=203', '--target-gamut=bt.2020']
    if route in ('cb1-acm', 'cb1-srgb'):
        opts += ['--cb1-sdr=yes', '--hdr-compute-peak=no', '--hdr-contrast-recovery=0', '--dither-depth=no',
                 '--libplacebo-opts=lut3d_size_I=96,lut3d_size_C=64,lut3d_size_h=256']
        if route == 'cb1-srgb':
            return opts + ['--target-trc=srgb', '--treat-srgb-as-power22=no', '--hdr-reference-white=120',
                           '--target-colorspace-hint=no', '--d3d11-output-format=rgb10_a2', '--d3d11-output-csp=srgb']
    if route == 'cb1-sdr':
        return opts + ['--target-trc=gamma2.4', '--target-peak=100', '--hdr-reference-white=100',
                       '--target-colorspace-hint=no', '--d3d11-output-format=rgba8', '--d3d11-output-csp=srgb']
    if route.endswith('pq10'):
        return opts + ['--target-trc=pq', '--target-prim=bt.2020', '--target-peak=1000',
                       '--d3d11-output-format=rgb10_a2', '--d3d11-output-csp=pq']
    if route.endswith('srgb'):
        return opts + ['--target-trc=srgb', '--treat-srgb-as-power22=no',
                       '--d3d11-output-format=rgba8', '--d3d11-output-csp=srgb']
    return opts + ['--target-trc=scrgb', '--d3d11-output-format=rgba16f', '--d3d11-output-csp=linear',
                   '--target-peak=' + ('1000' if route.endswith('hdr') else '80')]


def fixture_options(route, extra, gamut):
    # 编码原色与显示器的实际色域是两项输入。只为跨环境复测固定后者。
    # 保留 HQ ACM 等已指定的色域，默认整组仍随桌面协商。
    if not gamut or any(v.startswith('--target-gamut=') for v in [*color_options(route), *extra]):
        return extra
    return [*extra, '--target-gamut=' + gamut]


def decoder(software):
    if software == 'copyback':
        return 'd3d11va-copy'
    return 'no' if software else 'd3d11va'


def options(case, media, mode, software=False):
    _, _, size, route, extra = case
    icc = ROOT / 'portable_config/icc/ITU-RBT709ReferenceDisplay.icc'
    extra = [arg.replace('{shader}', str(SHADER)).replace('{icc}', str(icc)) for arg in extra]
    if any(arg.startswith('--icc-profile=') for arg in extra):
        extra += ['--icc-cache-dir=' + str(OUT / 'icc-cache'), '--icc-intent=0', '--icc-force-contrast=no']
    zero = [] if mode == 'default' else ['--d3d11va-zero-copy=' + mode]
    return ['--no-config', '--no-ytdl', '--no-audio', '--no-sub', '--ao=null', '--osc=no',
            '--osd-level=0', '--input-media-keys=no', '--focus-on=never', '--media-controls=no',
            '--framedrop=no', '--show-in-taskbar=no', '--stop-screensaver=no', '--vo=gpu-next', '--gpu-api=d3d11',
            '--d3d11-warp=no', '--hwdec=' + decoder(software), *zero,
            '--geometry=' + size, '--no-border', '--scale=ewa_lanczossharp', '--cscale=bilinear',
            '--scale-antiring=0.5', '--linear-upscaling=no', '--sigmoid-upscaling=yes',
            '--dscale=catmull_rom', '--dscale-antiring=0.5', '--correct-downscaling=yes',
            '--linear-downscaling=yes', '--deband=no', '--gpu-shader-cache-dir=' + str(OUT / 'cache'),
            *color_options(route), *extra, '--pause=yes', '--loop-file=inf', str(media)]


def frame_pixels(frame, *, dark_ramp=False):
    m = frame.meta
    # 只跳过行尾对齐字节。FP16 也以原始位模式核对，不做色彩转换和量化。
    byte_width = 8 if m['format'] == 10 else 4
    pixels = np.ndarray((m['height'], m['width'], byte_width), dtype='u1', buffer=frame.data,
                        strides=(m['stride'], byte_width, 1)).copy()
    rgb = pixels.view('<f2')[:, :, :3] if byte_width == 8 else pixels[:, :, :3]
    assert np.isfinite(rgb).all(), '交换链包含非有限值'
    if dark_ramp:
        # 首帧 19 条灰阶的亮度都很低。用片源的 10 位有限范围和 12 位 PQ 母版黑位
        # 独立推导前两条应为黑，后 17 条应逐通道递增，仍对照整幅 FP16 位模式。
        assert m['format'] == 10
        ramp = SAMPLES['ramp_first']
        columns = np.arange(ramp['columns'])
        codes = ramp['y_first'] + columns * ramp['y_step']
        black = (codes - 64) * 4095 <= ramp['source_min_pq'] * 876
        line = rgb[m['height'] // 3, (30 + columns * 32) * m['width'] // 638]
        assert np.all(line[black] == 0) and np.all(line[~black] > 0), line
        assert np.all(np.diff(line[~black], axis=0) > 0) and np.max(line) < .05, line
    else:
        assert np.ptp(rgb) > .05, ('空白输出', np.min(rgb), np.max(rgb))
    return pixels


def check_log(player):
    errors = [line for line in player.log.read_text(encoding='utf-8', errors='replace').splitlines()
              if '[e]' in line or '[f]' in line or 'Error parsing option' in line]
    assert not errors, errors[:4]


def check_transfer(player, path):
    # 参考核心没有动态上传选项。新版的首帧即使没有 GPU 计时也要报告实际路径。
    if player.get('d3d11-stream-upload') is None:
        return None
    labels = {'copy': 'map frame (hwdec)', 'direct': 'map frame (hwdec) [D3D11VA direct]',
              'regular': 'upload frame', 'stream': 'upload frame [D3D11 stream]'}
    passes = player.get('vo-passes')['fresh']
    assert [p['desc'] for p in passes if p['desc'] in labels.values()] == [labels[path]], passes
    first = passes[0]
    assert first['desc'] == labels[path] and first['count'] == len(first['samples']), first
    if not first['count']:
        assert first['last'] == first['avg'] == first['peak'] == 0, first
    return {'path': path, 'count': first['count']}


def load_first(player, probe, media, start=0, fps=None):
    # 去色带的采样位置跟渲染序号相关，窗口创建时的额外重绘也会推进这个序号。
    # 加载前就预约第一次呈现，确保视频 PTS 与渲染序号都相同。
    probe.counter += 1
    probe.script.exports_sync.arm(probe.counter)
    assert player.command('loadfile', str(media))['error'] == 'success'
    meta, data = probe.results.get(timeout=15)
    assert not meta.get('error') and meta['capture'] == probe.counter, meta
    player.wait_video()
    assert meta['submitted'] == 1
    pts = player.get('time-pos')
    if fps:
        assert abs(pts - start) <= 1 / fps + .001, (pts, start)
    else:
        assert pts == 0
    return READER['Frame'](meta, data)


def step(player, probe, index, rate, offset=0):
    # 仅在暂停状态单步前进。持续播放时抓下一次 Present 可能拿到缓存的重绘帧。
    assert player.get('pause') is True
    probe.counter += 1
    probe.script.exports_sync.arm(probe.counter)
    assert player.command('frame-step')['error'] == 'success'
    meta, data = probe.results.get(timeout=10)
    assert not meta.get('error') and meta['capture'] == probe.counter, meta
    end = time.monotonic() + 5
    while True:
        pts = player.get('time-pos')
        if pts is not None and round((pts - offset) * rate) == index and player.get('pause'):
            return READER['Frame'](meta, data)
        assert time.monotonic() < end, (index, pts)
        time.sleep(.01)


def set_upload_mode(player, mode):
    # 老参考核心没有该选项。新核心自对照时必须显式禁用动态纹理。
    current = player.get('d3d11-stream-upload')
    if mode == 'no' and current is None:
        return
    if mode != 'default':
        assert player.command('set_property', 'd3d11-stream-upload', mode == 'yes')['error'] == 'success'
    assert player.get('d3d11-stream-upload') == (mode != 'no')


def check_upload(meta, width, height, bits, mode, chroma=(2, 2), fault=False, copyback=False):
    # 亮度和色度平面分别验证。NV12 / P010 的色度是双通道，不能当成两个单通道。
    y = 61 if bits == 8 else 56
    uv = 49 if bits == 8 else 35
    cw, ch = (width + chroma[0] - 1) // chroma[0], (height + chroma[1] - 1) // chroma[1]
    sizes = [(width, height, y)] + ([(cw, ch, uv)] if copyback else [(cw, ch, y)] * 2)

    def layout(d):
        return d['width'], d['height'], d['format']

    resources = [d for d in meta['textures'] if layout(d) in sizes and d['bind'] & 8]
    streaming = [d for d in resources if d['usage'] == 2 and d['cpu'] == 0x10000 and d['bind'] == 8]
    if fault:
        # 8 位在色度纹理创建前失败，10 位在创建后映射失败。
        assert len(streaming) == (1 if bits == 8 else 2), (streaming, resources)
    else:
        group = streaming if mode != 'no' else [d for d in resources if d['usage'] == 0]
        for size in set(sizes):
            assert sum(layout(d) == size for d in group) >= sizes.count(size), resources
        if mode == 'no':
            assert not streaming, streaming
    return resources


def check_steady(player, probe, first, pixels, detail, name, software, path):
    # 固定样例由同一份编码帧重复封装。逐帧核实时间戳，不能把首帧重绘当成下一帧。
    rate = float(Fraction(SAMPLES['rate']))
    count = SAMPLES['steady_frames']
    changes = 0
    same_output = True
    detail['steady'] = []
    for index in range(1, count):
        frame = step(player, probe, index, rate)
        m = frame.meta
        assert player.get('hwdec-current') == decoder(software)
        if not software:
            assert m['video_views']['last'] == path, (name, index, m['video_views'])
        same_output &= all(m.get(k) == first.get(k) for k in (*detail['target'], 'mastering_xy'))
        current = frame_pixels(frame)
        delta = compare(pixels, current)
        changes += delta['pixels']
        detail['steady'].append(dict(pts=player.get('time-pos'), sha256=hashlib.sha256(current).hexdigest(),
                                     pixels=delta['pixels'], bbox=delta['bbox']))
    line = f"frames={count} pixels={changes} output={'same' if same_output else 'changed'}"
    expected = (FATE / 'ref/d3d11va-steady').read_text(encoding='utf-8').strip()
    assert line == expected, (name, line, expected, detail['steady'])


def dovi_frames(player, probe, source, path, mapping, first, software):
    # 跳变、换画幅和真实切镜分别核对同一帧，不要求动态画面与首帧相同。
    count = {'dovi-ramp': 78, 'dovi-p5': 16, 'dovi-trim': 8, 'dovi-area': 24, 'dovi': 24}[source]
    rate = 24000 / 1001 if source == 'dovi-ramp' else 24
    hashes = [first]
    guard = ('cb1' if mapping else 'hq') if player.get('cb1-stability') else None
    for i in range(1, count):
        frame = step(player, probe, i, rate)
        assert abs(player.get('time-pos') - i / rate) < .0011
        assert player.get('video-target-params/cb1-mapping') == mapping
        assert player.get('video-target-params/dovi-stability') == guard, (source, i, guard)
        assert player.get('hwdec-current') == decoder(software)
        if not software:
            views = frame.meta['video_views']
            assert views['last'] == path and views['copy' if path == 'direct' else 'direct'] == 0, (i, views)
        # 第一帧已核实各平面的物理纹理。后续每次上传仍应使用指定方式。
        check_transfer(player, path)
        hashes.append(hashlib.sha256(frame_pixels(frame)).hexdigest())
    assert len(set(hashes)) > 1, '未观察到画面变化'
    return hashes


def capture(executable, case, media, mode, software, fallback=False, *, prefix='sampling-', steady=False, temporal=False):
    name, source, _, route, _ = case
    args = options(case, media, mode, software)
    # 等脚本空闲后挂读回，避开系统库并发装载。探针就绪后才由 load_first 加载视频。
    player, probe = READER['create_player'](args[:-1], prefix + name + '-' + mode,
                                            executable=executable, idle=True)
    try:
        if software:
            set_upload_mode(player, mode)
        frame = load_first(player, probe, media)
        m = frame.meta
        w, h, bits, transfer, _, _ = SAMPLES['inputs'][source]
        assert player.get('hwdec-current') == decoder(software), player.get('hwdec-current')
        assert (player.get('video-params/w'), player.get('video-params/h')) == (w, h)
        assert player.get('hq-3fp-color') == route.startswith('hq')
        if transfer != 'sdr':
            assert player.get('video-params/gamma') == transfer
        target_trc = 'pq' if route.endswith('pq10') else ('srgb' if route.endswith('srgb') else 'scrgb')
        if route == 'desktop':
            target_trc = 'gamma2.2'
        # 参考显示器 ICC 的三条 TRC 都是 0x0266 / 256，mpv 报告为 gamma2.4。
        if route == 'cb1-sdr' or name.startswith('icc-'):
            target_trc = 'gamma2.4'
        if source.startswith('grain'):
            # 不能靠关闭颗粒合成来满足零差异。
            assert any('AV1 film grain' in p['desc'] for p in player.get('vo-passes')['fresh']), name
        mapping = None
        if name.startswith('cb1-'):
            mapping = 'hdr10' if target_trc == 'pq' else 'sdr'
            assert player.get('video-target-params/cb1-mapping') == mapping
        if source == 'dovi-p5':
            assert player.get('video-params/colormatrix') == 'dolbyvision'
            assert player.get('video-params/colorlevels') == 'full'
        assert player.get('video-target-params/gamma') == target_trc, player.get('video-target-params')
        assert player.get('d3d11va-zero-copy') == (mode != 'no')
        expected_fmt = 24 if route == 'cb1-srgb' else {'srgb': 28, 'gamma2.4': 28, 'gamma2.2': 24, 'pq': 24, 'scrgb': 10}[target_trc]
        assert m['format'] == expected_fmt, m['format']
        pixels = frame_pixels(frame, dark_ramp=source == 'dovi-ramp' and target_trc == 'scrgb')
        textures = [d for d in m['textures'] if d['format'] == (104 if bits == 10 else 103)]
        if software:
            textures = check_upload(m, w, h, bits, 'no' if fallback else mode, copyback=software == 'copyback')
            path = 'copyback' if software == 'copyback' else 'software'
        else:
            assert any(d['bind'] & 512 for d in textures), '没有捕获到物理解码纹理'
            # 常规复制纹理按 4:2:0 平面对齐，真实画幅仍以 video-params 为准。
            copy_size = (w + w % 2, h + h % 2)
            path = 'copy' if any(d['bind'] == 8 and (d['width'], d['height']) == copy_size
                                 for d in textures) else 'direct'
            assert m['video_views']['last'] == path and m['video_views'][path] >= 2, m['video_views']
            if mode == 'no':
                assert path == 'copy', '参考路径缺少有效区域复制'
            if temporal or name.startswith('cb1-'):
                other = 'copy' if path == 'direct' else 'direct'
                assert m['video_views'][other] == 0, ('同帧发生了两次不同映射', m['video_views'])
        upload = 'regular' if fallback or mode == 'no' else 'stream'
        transfer_path = upload if software else path
        report = check_transfer(player, transfer_path)
        target = {k: m.get(k) for k in ('width', 'height', 'format', 'color_space', 'hdr_metadata')}
        detail = dict(path=path, report=report, present=m['submitted'], pts=player.get('time-pos'), views=m['video_views'], textures=textures, target=target,
                      mastering_xy=m.get('mastering_xy'), sha256=hashlib.sha256(pixels).hexdigest())
        if steady:
            check_steady(player, probe, m, pixels, detail, name, software, path)
        if temporal:
            detail['frames'] = dovi_frames(player, probe, source, transfer_path, mapping, detail['sha256'], software)
    finally:
        probe.close()
        player.close()
    check_log(player)
    if name.startswith('icc-'):
        assert 'Opened ICC profile:' in player.log.read_text(encoding='utf-8'), '没有实际载入显示器 ICC'
    return detail, pixels


def compare(ref, actual):
    diff = np.any(ref != actual, axis=-1)
    y, x = np.nonzero(diff)
    result = dict(pixels=len(x), bbox=[int(x.min()), int(y.min()), int(x.max()), int(y.max())] if x.size else [],
                  interior=int(diff[6:-6, 6:-6].sum()))
    if x.size:
        # 保留少量差异位置的原始打包字节，便于核对偶发尾数偏差。计数和判定仍覆盖整帧。
        result['examples'] = [dict(x=int(i), y=int(j), reference=ref[j, i].tobytes().hex(),
                                   actual=actual[j, i].tobytes().hex())
                              for i, j in zip(x[:32], y[:32], strict=True)]
    return result


def motion_fixture(spec, codec):
    w, h, fps = spec['width'], spec['height'], spec['fps']
    count = spec['frames'] + 4
    sample = OUT / ('sequence-' + codec + '.mkv')
    encoders = {
        'h264': ['libx264', '-preset', 'fast', '-bf', '3', '-crf', '13'],
        'hevc': ['libx265', '-preset', 'fast', '-x265-params',
                 'pools=2:frame-threads=1:bframes=3:b-adapt=0:qp=14:log-level=error:max-cll=1000,55'],
        'av1': ['libaom-av1', '-cpu-used', '8', '-crf', '19'],
        'vp9': ['libvpx-vp9', '-deadline', 'realtime', '-cpu-used', '5', '-b:v', '0', '-crf', '19'],
        'ffv1': ['ffv1', '-level', '3'],
    }
    if codec in spec['planar']:
        fmt = spec['planar'][codec][0]
        encoders[codec] = encoders['ffv1']
    else:
        fmt = 'yuv420p' if codec == 'h264' else 'yuv420p10le'
    tags = (['-colorspace', 'bt709', '-color_trc', 'bt709', '-color_primaries', 'bt709'] if codec == 'h264'
            else ['-colorspace', 'bt2020nc', '-color_trc', 'smpte2084', '-color_primaries', 'bt2020'])
    cmd = [str(FFMPEG), '-nostdin', '-v', 'error', '-y', '-f', 'lavfi', '-i',
           f'testsrc2=size={w}x{h}:rate={fps},format={fmt}', '-frames:v', str(count),
           '-c:v', *encoders[codec], '-threads', '3', '-color_range', 'tv', *tags]
    if codec == 'hevc':
        # 沿用高色准测试的 T.35 载荷构造方法，逐图像改变峰值。由 POC 恢复 B 帧顺序。
        suite = runpy.run_path(str(ROOT / 'tools/test-hq-3fp-output-fate.py'))
        base = suite['SAMPLE']['hdr10plus_active'] | suite['SAMPLE']['valid_hdr10plus']
        annex = subprocess.check_output(cmd + ['-f', 'hevc', '-'], cwd=OUT, timeout=40)
        stream, index = bytearray(), 0
        for nal in re.split(rb'\x00\x00\x00?\x01', annex):
            if not nal:
                continue
            if (nal[0] >> 1) & 63 < 32 and nal[2] & 128:
                peak = spec['maxscl'][index % len(spec['maxscl'])]
                stream.extend(suite['hdr10plus_sei'](dict(base, maxscl=[peak] * 3)))
                index += 1
            stream.extend(b'\x00\x00\x00\x01' + nal)
        assert index == count
        source = sample.with_suffix('.hevc')
        source.write_bytes(stream)
        subprocess.run(['mkvmerge', '--quiet', '-o', str(sample), '--default-duration', f'0:{fps}fps',
                        str(source)], check=True, cwd=OUT, timeout=20)
    else:
        subprocess.run(cmd + [str(sample)], check=True, cwd=OUT, timeout=60)
    frames = json.loads(subprocess.check_output([str(FFMPEG.with_name('ffprobe.exe')), '-v', 'error',
        '-show_entries', 'frame=pix_fmt,pts_time,pict_type', '-of', 'json', str(sample)], cwd=OUT, timeout=20))['frames']
    assert [round(float(f['pts_time']) * fps) for f in frames] == list(range(count))
    assert all(f['pix_fmt'] == fmt for f in frames)
    if codec in ('h264', 'hevc'):
        assert any(f['pict_type'] == 'B' for f in frames)
    return sample


def motion_capture(spec, executable, name, codec, route, extra, sample, mode, software, fault=False, switches=None,
                   *, prefix='sampling-'):
    case = (name, codec, '832x468', route, extra)
    args = options(case, sample, mode, software)
    player, probe = READER['create_player'](args[:-1], prefix + name + '-' + mode,
                                            executable=executable, idle=True)
    rows, images = [], []
    try:
        if software:
            set_upload_mode(player, mode)
        first = load_first(player, probe, sample)
        assert player.get('hwdec-current') == decoder(software), player.get('hwdec-current')
        assert player.get('hq-3fp-color') == route.startswith('hq')
        assert player.get('video-params/gamma') == ('bt.1886' if codec == 'h264' else 'pq')
        assert player.get('d3d11va-zero-copy') == (mode != 'no')
        assert player.get('cscale') == ('spline36' if '--cscale=spline36' in extra else 'bilinear')
        for i in range(spec['frames']):
            if switches and i in switches:
                # 在同一播放进程中切换，不重载。允许当前暂停帧保持原纹理。
                if software:
                    set_upload_mode(player, switches[i])
                else:
                    assert player.command('set_property', 'd3d11va-zero-copy', switches[i] == 'yes')['error'] == 'success'
                player.get('vo-passes')
            frame = first if i == 0 else step(player, probe, i, spec['fps'])
            m = frame.meta
            assert m['format'] == (24 if route == 'desktop' or route.endswith('pq10') else 10)
            views = m['video_views']
            path = None
            if switches and i in spec['checkpoints']:
                passes = player.get('vo-passes')['fresh']
                first_pass = passes[0]['desc']
                if software:
                    assert first_pass in ('upload frame', 'upload frame [D3D11 stream]'), (name, i, first_pass)
                    path = 'stream' if '[D3D11 stream]' in first_pass else 'regular'
                else:
                    assert first_pass in ('map frame (hwdec)', 'map frame (hwdec) [D3D11VA direct]'), first_pass
                    path = 'direct' if '[D3D11VA direct]' in first_pass else 'copy'
                    assert path == views['last'], (name, i, path, views)
                assert path == spec['checkpoints'][i], (name, i, path)
            if software:
                if codec in spec['planar']:
                    _, bits, cw, ch = spec['planar'][codec]
                    chroma = (cw, ch)
                else:
                    bits, chroma = (8 if codec == 'h264' else 10), (2, 2)
                if not switches or i == 0:
                    uploads = check_upload(m, spec['width'], spec['height'], bits, mode, chroma, fault,
                                           software == 'copyback')
                else:
                    # 纹理创建记录跨帧保留，切换后按当前帧的实际计时路径核验。
                    uploads = []
            elif fault:
                # 第一个平面已绑定后才失败。后续帧不能重新尝试已失败的路径。
                assert views['last'] == 'copy' and views['direct'] == (1 if codec == 'h264' else 3), (name, views)
            elif not switches:
                assert views['last'] == ('copy' if mode == 'no' else 'direct'), (name, views)
            if not switches or i == 0:
                upload = 'regular' if fault or mode == 'no' else 'stream'
                check_transfer(player, upload if software else views['last'])
            img = frame_pixels(frame)
            images.append(img)
            rows.append(dict(pts=player.get('time-pos'), views=views, present=m['submitted'],
                             uploads=uploads if software else [], transfer=path,
                             scene=player.get('video-params/scene-max-r'), hdr=m.get('hdr_metadata'),
                             mastering_xy=m.get('mastering_xy'),
                             space=m.get('color_space'), sha256=hashlib.sha256(img).hexdigest()))
        assert len({r['sha256'] for r in rows}) == spec['frames'], (name, '画面重复', rows)
        if codec == 'hevc':
            assert len({r['scene'] for r in rows}) > 1, (name, '未读到动态峰值', rows[0])
    finally:
        probe.close()
        player.close()
    check_log(player)
    if fault:
        message = ('D3D11 stream upload failed' if software else
                   'direct view unavailable' if codec == 'h264' else 'direct wrapping failed')
        assert player.log.read_text(encoding='utf-8').count(message) == 1, name
    return rows, images


def run_sequence(args, reference, candidate):
    spec = json.loads((FATE / 'samples/d3d11va-sequence.json').read_text(encoding='utf-8'))
    expected = (FATE / 'ref/d3d11va-sequence').read_text(encoding='utf-8').splitlines()
    assert [r.split()[0] for r in expected] == [r[0] for r in spec['cases']]
    if args.names:
        assert set(args.names) <= {row[0] for row in spec['cases']}
    switches = None
    if args.live:
        changes = json.loads((FATE / 'samples/d3d11-stream-switch.json').read_text(encoding='utf-8'))
        # 两个方向分别启动全新的进程，首个切换帧同样逐位核对。
        reverse = args.mode == 'no'
        actions = changes['reverse' if reverse else 'set']
        switches = {int(index): value for index, value in actions.items()}
        marks = (FATE / 'ref/d3d11-stream-switch').read_text(encoding='utf-8').splitlines()
        column = (1 if args.software else 2) + (2 if reverse else 0)
        spec['checkpoints'] = {int(row[0]): row[column] for row in map(str.split, marks)}
        assert set(changes['cases']) <= {row[0] for row in spec['cases']}
        assert set(spec['checkpoints']) <= set(range(spec['frames']))
        if not args.software:
            # 在操作帧就检查实际映射。只查区间末尾可能漏掉延迟一帧生效的错误。
            lines = (FATE / 'ref/d3d11va-live-views').read_text(encoding='utf-8').splitlines()
            views = {key: seq for key, *seq in map(str.split, lines)}
            assert set(views) == {'reference', 'forward', 'reverse'}
            assert all(len(seq) == spec['frames'] for seq in views.values())
    media, results = {}, {}
    for case, wanted in zip(spec['cases'], expected):
        name, codec, route, *more = case
        case = (name, codec, route, fixture_options(route, more[0] if more else [], args.fixture_gamut))
        if args.names and name not in args.names:
            continue
        if args.live and name not in changes['cases']:
            continue
        if args.software == 'copyback' and codec in spec['planar']:
            continue
        if args.fault and codec not in ('hevc', 'h264'):
            continue
        if codec not in media:
            media[codec] = motion_fixture(spec, codec)
        sw = args.software or codec in spec['planar']
        base, old = motion_capture(spec, reference, *case, media[codec], 'no', sw, prefix='sampling-ref-')
        actual, new = motion_capture(spec, candidate, *case, media[codec], args.mode, sw, args.fault, switches)
        deltas = []
        for a, b, ref, out in zip(base, actual, old, new, strict=True):
            assert all(a[k] == b[k] for k in ('pts', 'scene', 'hdr', 'space', 'mastering_xy')), (name, a, b)
            deltas.append(compare(ref, out))
        line = f"{name} frames={len(deltas)} pixels={sum(d['pixels'] for d in deltas)}"
        print(line, flush=True)
        results[name] = dict(reference=base, actual=actual, differences=deltas)
        (OUT / (args.tag + '.json')).write_text(json.dumps(results, indent=2) + '\n', encoding='utf-8')
        assert line == wanted, (line, wanted, deltas)
        if switches and not sw:
            for frames, key in ((base, 'reference'), (actual, 'reverse' if reverse else 'forward')):
                observed = [frame['views']['last'] for frame in frames]
                assert observed == views[key], (name, key, observed, views[key])
        del old, new
    assert results, "没有匹配的运动样本"


def switch_capture(executable, case, media, changes, reference, mode):
    player, probe = READER['create_player'](options(case, media, mode), 'switch-' + case[0] + '-' + mode,
                                            executable=executable)
    outputs = []
    try:
        player.wait_video()
        frame = step(player, probe, 1, 24000 / 1001)
        assert frame.meta['video_views']['last'] == ('copy' if reference else 'direct')
        pts = player.get('time-pos')
        for index, (name, key, value) in enumerate(changes):
            if key == 'glsl-shaders':
                value = [str(SHADER) if arg == '{shader}' else arg for arg in value]
            if key == 'd3d11va-zero-copy' and reference:
                value = False
            assert player.command('set_property', key, value)['error'] == 'success'
            assert player.get(key) == value, (key, value, player.get(key))
            # 使用窗口内缩放触发同一映射的重绘。旋转会重新解码，无法覆盖暂停复用。
            player.get('vo-passes')
            zoom = 0 if index % 2 else -0.25
            probe.counter += 1
            probe.script.exports_sync.arm(probe.counter)
            assert player.command('set_property', 'video-zoom', zoom)['error'] == 'success'
            m, data = probe.results.get(timeout=10)
            assert not m.get('error') and m['capture'] == probe.counter, m
            assert player.get('pause') and player.get('time-pos') == pts
            img = frame_pixels(READER['Frame'](m, data))
            if reference:
                assert m['video_views']['last'] == 'copy'
            check_transfer(player, m['video_views']['last'])
            outputs.append((m['video_views'], img))
    finally:
        probe.close()
        player.close()
    check_log(player)
    return outputs


def run_switch(args, reference, candidate):
    changes = json.loads((FATE / 'samples/d3d11va-switch.json').read_text(encoding='utf-8'))
    expected = (FATE / 'ref/d3d11va-switch').read_text(encoding='utf-8').splitlines()
    assert [line.split()[0] for line in expected] == [c[0] for c in changes]
    results = {}
    for case in [c for c in SAMPLES['cases'] if c[0] in ('hlg-hq', 'sdr8-standard')]:
        media = fixture(case[1])
        base = switch_capture(reference, case, media, changes, True, 'no')
        actual = switch_capture(candidate, case, media, changes, False, args.mode)
        rows = []
        for change, (before, ref), (after, img) in zip(changes, base, actual, strict=True):
            delta = compare(ref, img)
            line = f"{change[0]} {after['last']} pixels={delta['pixels']}"
            print(case[0], line, flush=True)
            rows.append(line)
            results[case[0] + '-' + change[0]] = dict(reference=before, actual=after, **delta)
        (OUT / (args.tag + '.json')).write_text(json.dumps(results, indent=2) + '\n', encoding='utf-8')
        assert rows == expected, rows


def change_output(player, probe, trc):
    # 只改一个选项。捕获紧接着的首次提交，不定位、额外重绘或等待第二次提交。
    player.get('vo-passes')
    probe.counter += 1
    probe.script.exports_sync.arm(probe.counter)
    assert player.command('set_property', 'target-trc', trc)['error'] == 'success'
    m, data = probe.results.get(timeout=10)
    assert not m.get('error') and m['capture'] == probe.counter, m
    assert player.get('time-pos') == 0 and player.get('pause')
    return READER['Frame'](m, data)


def run_output_switch(args, reference, candidate):
    spec = json.loads((FATE / 'samples/d3d11-output-switch.json').read_text(encoding='utf-8'))
    expected = (FATE / 'ref/d3d11-output-switch').read_text(encoding='utf-8').splitlines()
    targets = {line.split()[0]: line for line in expected}
    assert len(targets) == len(expected) and set(targets) == {k for s in spec['sequences'] for k in s}
    media = fixture(spec['source'])
    results = {}
    failures = []

    def inputs(route, trc, fixed):
        fmt, csp = ('rgba16f', 'linear') if trc == 'scrgb' else ('rgb10_a2', 'srgb')
        extra = ['--treat-srgb-as-power22=no', '--target-trc=' + trc, '--d3d11-output-format=' + (fmt if fixed else 'auto'),
                 '--d3d11-output-csp=' + (csp if fixed else 'auto')]
        case = ('output-' + route, spec['source'], spec['size'], route, extra)
        return options(case, media, 'no' if fixed else args.mode, args.software)[:-1]

    def record(player, frame):
        assert player.get('time-pos') == 0 and player.get('pause')
        assert player.get('hwdec-current') == decoder(args.software)
        meta = frame.meta
        info = {k: meta[k] for k in ('submitted', 'width', 'height', 'format', 'color_space', 'hdr_metadata')}
        pixels = frame_pixels(frame)
        info['sha256'] = hashlib.sha256(pixels).hexdigest()
        return info, pixels

    for route in spec['routes']:
        # 两次独立打开，直接锁定目标格式。参考帧不经过被测的自动切换。
        base = {}
        for trc in targets:
            name = args.tag + '-fixed-' + route + '-' + trc
            player, probe = READER['create_player'](inputs(route, trc, True), name,
                                                    executable=reference, idle=True)
            try:
                if args.software:
                    set_upload_mode(player, 'no')
                base[trc] = record(player, load_first(player, probe, media))
                gamma = player.get('video-target-params/gamma')
                assert gamma == trc, (base[trc][0], gamma)
            finally:
                probe.close()
                player.close()
            check_log(player)

        # 起播也必须在第一次提交时到达正确格式，正反两种起点都要覆盖。
        for sequence in spec['sequences']:
            name = args.tag + '-auto-' + route + '-' + sequence[0]
            player, probe = READER['create_player'](inputs(route, sequence[0], False), name,
                                                    executable=candidate, idle=True)
            try:
                if args.software:
                    set_upload_mode(player, args.mode)
                for index, trc in enumerate(sequence):
                    if not index:
                        frame = load_first(player, probe, media)
                    else:
                        frame = change_output(player, probe, trc)
                    actual, img = record(player, frame)
                    ref, original = base[trc]
                    delta = compare(original, img) if img.shape == original.shape else dict(pixels='format-mismatch')
                    line = f"{trc} format={actual['format']} csp={actual['color_space']} pixels={delta['pixels']}"
                    key = f'{route}-{sequence[0]}-{index}'
                    print(key, line, flush=True)
                    fields = ('width', 'height', 'format', 'color_space', 'hdr_metadata')
                    if line != targets[trc] or any(actual[k] != ref[k] for k in fields):
                        failures.append((key, line, targets[trc]))
                    results[key] = dict(reference=ref, actual=actual, **delta)
                    (OUT / (args.tag + '.json')).write_text(json.dumps(results, indent=2) + '\n', encoding='utf-8')
            finally:
                probe.close()
                player.close()
            check_log(player)
    assert not failures, failures


def run_output_fault(args, reference, candidate):
    spec = json.loads((FATE / 'samples/d3d11-output-failure.json').read_text(encoding='utf-8'))
    expected = (FATE / 'ref/d3d11-output-failure').read_text(encoding='utf-8').splitlines()
    assert [line.split()[0] for line in expected] == [f[0] for f in spec['failures']]
    media = fixture(spec['source'])
    results = {}

    def target(frame):
        m = frame.meta
        return f"{m['format']}/{m['color_space']}"

    for route in spec['routes']:
        rows = []
        for failure, size, markers in spec['failures']:
            name = args.tag + '-' + route + '-' + failure
            flags = ['--treat-srgb-as-power22=no', '--target-trc=srgb']
            fixed = ['--d3d11-output-format=rgb10_a2', '--d3d11-output-csp=srgb']
            auto = ['--d3d11-output-format=auto', '--d3d11-output-csp=auto']
            case = (name, spec['source'], size, route, flags + fixed)
            player, probe = READER['create_player'](options(case, media, 'no')[:-1], name + '-ref',
                                                    executable=reference, idle=True)
            try:
                base = load_first(player, probe, media)
                assert target(base) == '24/0'
                pixels = frame_pixels(base)
            finally:
                probe.close()
                player.close()
            check_log(player)
            case = (name, spec['source'], size, route, flags + auto)
            player, probe = READER['create_player'](options(case, media, args.mode)[:-1], name,
                                                    executable=candidate, idle=True)
            try:
                start = load_first(player, probe, media)
                frames = [start]
                if failure == 'rollback':
                    # 色彩协商失败，回滚也失败。以真实失败分支日志为屏障，错误格式不得提交。
                    player.get('vo-passes')
                    count = probe.script.exports_sync.status()['submitted']
                    assert player.command('set_property', 'target-trc', 'scrgb')['error'] == 'success'
                    deadline = time.monotonic() + 5
                    while 'FATE unconfirmed format' not in player.log.read_text(encoding='utf-8', errors='replace'):
                        assert time.monotonic() < deadline, player.log
                        time.sleep(.01)
                    player.get('vo-passes')
                    assert probe.script.exports_sync.status()['submitted'] == count
                    fallback = 'none'
                else:
                    frames.append(change_output(player, probe, 'scrgb'))
                    fallback = target(frames[-1])
                frames.append(change_output(player, probe, 'srgb'))
                assert player.get('video-target-params/gamma') == 'srgb'
                diffs = []
                for frame in frames:
                    assert frame.meta['hdr_metadata'] == base.meta['hdr_metadata']
                    img = frame_pixels(frame)
                    assert img.shape == pixels.shape
                    diffs.append(compare(pixels, img))
                line = (f"{failure} first={target(start)} fallback={fallback} restore={target(frames[-1])} "
                        f"pixels={sum(d['pixels'] for d in diffs)}")
            finally:
                probe.close()
                player.close()
            check_log(player)
            log = player.log.read_text(encoding='utf-8')
            assert all('FATE ' + mark in log for mark in markers), player.log
            rows.append(line)
            print(route, line, flush=True)
            results[name] = dict(line=line, differences=diffs)
            (OUT / (args.tag + '.json')).write_text(json.dumps(results, indent=2) + '\n', encoding='utf-8')
        assert rows == expected, rows


def external_frames(executable, spec, key, media, route, chroma, start, mode):
    sample = spec['inputs'][key]
    sw = sample['format'] == 'yuv444p12'
    size = spec['geometry']
    flags = ['--cscale=' + chroma, '--hr-seek=yes', '--start=' + str(start)]
    if sw:
        # 固定同一解码并行度，单独验证上传及后续渲染，避免引入额外变量。
        flags += ['--vd-lavc-threads=12', '--vd-lavc-o=max_frame_delay=12']
    if route == 'desktop':
        flags += ['--target-trc=auto', '--target-prim=auto', '--target-colorspace-hint=auto',
                  '--d3d11-output-format=auto', '--d3d11-output-csp=auto']
    args = options([key, key, size, route, flags], media, mode, sw)
    player, probe = READER['create_player'](args[:-1], 'av1-external-' + key + '-' + mode,
                                            executable=executable, idle=True)
    rows = []
    try:
        if sw:
            set_upload_mode(player, mode)
        frame = load_first(player, probe, media, start, sample['fps'])
        first_pts = player.get('time-pos')
        w, h = sample['size']
        params = player.get('video-params')
        assert player.get('hwdec-current') == decoder(sw)
        assert (params['w'], params['h'], params['component-depth']) == (w, h, sample['bits'])
        assert (params.get('hw-pixelformat') or params['pixelformat']) == sample['format']
        assert params['gamma'] == sample['gamma'] and player.get('cscale') == chroma
        assert player.get('hq-3fp-color') == (route == 'hq-acm')
        trc = 'scrgb' if route == 'hq-acm' else 'gamma2.2' if params['gamma'] == 'pq' else 'bt.1886'
        assert player.get('video-target-params/gamma') == trc, player.get('video-target-params')
        if sw:
            check_upload(frame.meta, w, h, sample['bits'], mode, (1, 1))
        for index in range(spec['frames']):
            if index:
                frame = step(player, probe, index, sample['fps'], first_pts)
            m = frame.meta
            assert f"{m['width']}x{m['height']}" == size
            assert m['format'] == (10 if route == 'hq-acm' else 24)
            if sw:
                path = 'regular' if mode == 'no' else 'stream'
            else:
                path = 'copy' if mode == 'no' else 'direct'
                assert m['video_views']['last'] == path, m['video_views']
            report = check_transfer(player, path)
            if mode == 'default':
                assert report, '需要支持路径报告的候选核心'
            pixels = frame_pixels(frame)
            info = dict(pts=player.get('time-pos'), format=m['format'], space=m.get('color_space'),
                        hdr=m.get('hdr_metadata'), scene=player.get('video-params/scene-max-r'),
                        digest=hashlib.sha256(pixels).hexdigest())
            rows.append((info, pixels, path))
    finally:
        probe.close()
        player.close()
    check_log(player)
    return rows


def run_p010_source(args, executable):
    # 与独立的软解参考比较，避免两次硬解同时给出相同的错误画面。
    spec = json.loads((FATE / 'samples/d3d11-av1-external.json').read_text(encoding='utf-8'))
    reference = (FATE / 'ref/d3d11-av1-p010').read_text(encoding='utf-8').splitlines()
    ffmpeg = executable.parent / 'runtimes/ffmpeg/ffmpeg.exe'
    assert len(dict(args.source_p010)) == len(args.source_p010)
    lines, expected = [], []
    for key, path in args.source_p010:
        sample = spec['inputs'][key]
        assert sample['format'] == 'p010', key
        media = Path(path).resolve(strict=True)
        with media.open('rb') as stream:
            assert hashlib.file_digest(stream, 'sha256').hexdigest() == sample['sha256'], key
        width, height = sample['size']
        expected.extend(line for line in reference if line.startswith(key + ' '))
        for start in sample['starts']:
            cmd = [str(ffmpeg), '-v', 'error', '-nostdin', '-filter_threads', '2',
                   '-hwaccel', 'd3d11va', '-hwaccel_output_format', 'd3d11', '-threads', '1', '-c:v', 'av1',
                   '-ss', str(start), '-i', str(media), '-map', '0:v:0', '-an', '-sn', '-dn',
                   '-frames:v', str(spec['frames']), '-vf', 'hwdownload,format=p010le', '-threads', '1',
                   '-pix_fmt', 'p010le', '-c:v', 'rawvideo', '-f', 'framehash', '-hash', 'sha256', '-']
            result = subprocess.run(cmd, cwd=OUT, capture_output=True, check=True, timeout=150)
            assert not result.stderr, result.stderr.decode('utf-8', errors='replace')
            rows = [row.split(',') for row in result.stdout.decode('ascii').splitlines()
                    if row and not row.startswith('#')]
            assert len(rows) == spec['frames'], (key, start, len(rows))
            for row in rows:
                # 精确定位后首帧的相对 PTS 由源时基决定，逐帧与软解参考核对。
                pts = int(row[2])
                assert list(map(int, row[:-1])) == [0, pts, pts, 1, width * height * 3], row
                lines.append(f'{key} {start} {pts} {row[-1].strip()}')
    (OUT / (args.tag + '.txt')).write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
    assert len(lines) == len(expected)
    differences = [line for line, ref in zip(lines, expected) if line != ref]
    assert not differences, differences
    print(f'D3D11VA P010 {len(lines)} frames match software reference')


def external_rgb_difference(ref, img, fmt):
    # 只给跨版本差异标注量级。像素通过条件始终按全部原始字节判定，含透明度。
    if fmt == 10:
        delta = np.abs(img.view('<f2')[:, :, :3].astype('f4') - ref.view('<f2')[:, :, :3])
        return dict(unit='linear', max_abs=float(delta.max()), mean_abs=float(delta.mean(dtype='f8')))
    # RGB10A2 的分量跨字节，必须按 10 位码拆开，不能比较单个字节的数值差。
    assert fmt == 24
    a, b = img.view('<u4'), ref.view('<u4')
    maximum, total = 0, 0
    for shift in (0, 10, 20):
        left = ((a >> shift) & 1023).astype('i2')
        right = ((b >> shift) & 1023).astype('i2')
        delta = np.abs(left - right)
        maximum = max(maximum, int(delta.max()))
        total += int(delta.sum(dtype='i8'))
    return dict(unit='rgb10', max_abs=maximum, mean_abs=total / (3 * a.size))


def run_external(args, reference, candidate):
    spec = json.loads((FATE / 'samples/d3d11-av1-external.json').read_text(encoding='utf-8'))
    expected = (FATE / 'ref/d3d11-av1-external').read_text(encoding='utf-8').splitlines()
    results, failures = {}, []
    for key, path in args.external:
        media = Path(path).resolve(strict=True)
        sample = spec['inputs'][key]
        with media.open('rb') as stream:
            assert hashlib.file_digest(stream, 'sha256').hexdigest() == sample['sha256'], key
        for route in ('desktop', 'hq-acm'):
            for chroma in ('bilinear', 'spline36'):
                case = f'{key} {route} {chroma}'
                checks = []
                for start in sample['starts']:
                    common = (spec, key, media, route, chroma, start)
                    old = external_frames(reference, *common, 'no')
                    new = external_frames(candidate, *common, 'default')
                    for (base, ref, _), (actual, img, transfer) in zip(old, new, strict=True):
                        diff = compare(ref, img)
                        # 先保留整组固定时刻的差值，再按零差异参考判定。位置和输出信令必须先匹配。
                        assert {**base, 'digest': actual['digest']} == actual, (case, start, base, actual)
                        assert (base['digest'] == actual['digest']) == (diff['pixels'] == 0)
                        if diff['pixels']:
                            diff.update(external_rgb_difference(ref, img, actual['format']))
                        checks.append(dict(**actual, path=transfer, reference_digest=base['digest'], **diff))
                    del old, new
                assert len({r['path'] for r in checks}) == 1
                positions = [r['pts'] for r in checks]
                assert positions == sorted(set(positions)), positions
                pixels = sum(r['pixels'] for r in checks)
                line = f"{case} {checks[0]['path']} frames={len(checks)} pixels={pixels}"
                if line not in expected:
                    failures.append(line)
                print(line, flush=True)
                results[case] = checks
                (OUT / (args.tag + '.json')).write_text(json.dumps(results, indent=2) + '\n', encoding='utf-8')
    assert set(results) == {' '.join(line.split()[:3]) for line in expected
                            if line.split()[0] in dict(args.external)}
    assert not failures, failures


def run_timer_fault(args, executable):
    # 样例补丁按 1 MHz 时钟交替注入 1000→999 和 1000→2000。
    # 第一个样本必须丢弃，第二个独立算得 1000 × 10^9 / 10^6 ns。
    expected_ns = 1000 * 10**9 // 10**6
    media = fixture('right')
    player_type = runpy.run_path(str(ROOT / 'tools/validate-modernization.py'))['Player']
    player = player_type(['--no-config', '--vo=gpu-next', '--gpu-api=d3d11', '--gpu-context=d3d11',
                          '--hwdec=no', '--no-audio', '--no-sub', '--framedrop=no',
                          '--geometry=640x360', '--loop-file=inf', str(media)],
                         'fate-d3d11-timer', executable=executable)
    seen = {'upload': set(), 'render': set()}
    try:
        player.wait_video()
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline:
            for row in player.get('vo-passes')['fresh']:
                stage = 'upload' if row['desc'].startswith('upload frame') else 'render'
                seen[stage].update(row['samples'])
                assert row['count'] == len(row['samples'])
                assert all(value in (0, expected_ns) for value in (row['last'], row['avg'], row['peak'])), row
            if all(expected_ns in values for values in seen.values()):
                break
            time.sleep(.1)
    finally:
        player.close()
    check_log(player)
    log = player.log.read_text(encoding='utf-8', errors='replace')
    assert all('FATE D3D11 ' + name + ' reversed timestamp' in log for name in ('mpv', 'libplacebo'))
    assert 'FATE queried a timer before submission' not in log
    lines = []
    for stage, values in seen.items():
        assert values == {expected_ns}, (stage, values)
        lines.append(f'{stage} reversed=discarded valid-ns={next(iter(values))}')
    actual = '\n'.join(lines) + '\n'
    assert actual == (FATE / 'ref/d3d11-timer').read_text(encoding='utf-8')
    (OUT / (args.tag + '.txt')).write_text(actual, encoding='utf-8', newline='\n')
    print(actual, end='')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=Path, default=ROOT / 'mpv.exe')
    parser.add_argument('--reference-mpv', type=Path, help='独立参考核心，默认同一程序强制普通复制')
    parser.add_argument('--names', nargs='+')
    parser.add_argument('--mode', choices=('yes', 'no', 'default'), default='yes')
    group = parser.add_mutually_exclusive_group()
    group.add_argument('--steady', action='store_true', help='逐帧检查静态画面不变，HQ 和 CB1 动态杜比片段与复制路径同帧比较')
    group.add_argument('--switch', action='store_true', help='同一暂停帧切换硬解滤镜和直采')
    group.add_argument('--live', action='store_true', help='运动序列中关停再恢复直采或上传，搭配 --mode no 反向切换')
    group.add_argument('--output-switch', action='store_true', help='暂停时切换 SDR 与 scRGB，检查第一帧')
    group.add_argument('--output-fault', action='store_true', help='验证 D3D11 交换链切换失败及回滚')
    group.add_argument('--sequence', action='store_true')
    group.add_argument('--source-p010', action='append', nargs=2, metavar=('KEY', 'PATH'),
                       help='单独核对本地 8K AV1 压力片段的 D3D11VA 解码平面')
    group.add_argument('--external', action='append', nargs=2, metavar=('KEY', 'PATH'),
                       help='本地压力样片的固定时间点与连续帧，可重复指定')
    group.add_argument('--fault', action='store_true', help='使用对应的硬解或软解故障注入专用核心')
    group.add_argument('--timer-fault', action='store_true', help='用计时故障注入专用核心验证倒序时间戳')
    source = parser.add_mutually_exclusive_group()
    source.add_argument('--software', action='store_true')
    source.add_argument('--copyback', dest='software', action='store_const', const='copyback')
    parser.add_argument('--fallback', action='store_true', help='未验证设备应始终走普通复制和上传')
    parser.add_argument('--fixture-gamut', choices=('bt.709', 'bt.2020'),
                        help='固定合成首帧与序列的目标色域，保留样例显式指定值')
    parser.add_argument('--tag', default='actual')
    args = parser.parse_args()
    if args.fixture_gamut and (args.external or args.switch or args.output_switch or args.output_fault or args.timer_fault):
        parser.error('--fixture-gamut 仅用于合成首帧与运动序列')
    candidate = args.mpv.resolve(strict=True)
    reference = (args.reference_mpv or candidate).resolve(strict=True)
    OUT.mkdir(exist_ok=True, parents=True)
    if args.source_p010:
        if args.software or args.names or args.fallback or args.fixture_gamut or args.reference_mpv:
            parser.error('--source-p010 使用指定播放器目录下的 FFmpeg 直接读回硬解平面')
        return run_p010_source(args, candidate)
    if args.output_switch:
        return run_output_switch(args, reference, candidate)
    if args.output_fault:
        if args.software or args.mode == 'no' or args.names or args.fallback:
            parser.error('交换链故障专用核心使用硬解固定样例')
        return run_output_fault(args, reference, candidate)
    if args.timer_fault:
        return run_timer_fault(args, candidate)
    if args.external:
        if args.mode != 'default' or args.software or args.fallback or args.names:
            parser.error('外部样片按参考指定解码路径，需要 --mode default')
        return run_external(args, reference, candidate)
    if args.fallback and (args.switch or args.fault or args.sequence or args.live):
        parser.error('--fallback 仅用于静态对照')
    if (args.fault or args.switch) and args.mode == 'no':
        parser.error('切换与故障注入必须允许被测路径')
    if args.switch:
        if args.software:
            parser.error('动态上传路径的切换使用 --live')
        return run_switch(args, reference, candidate)
    if args.sequence or args.fault or args.live:
        return run_sequence(args, reference, candidate)
    expected = {line.split()[0]: line for line in (FATE / 'ref' / NAME).read_text(encoding='utf-8').splitlines()}
    assert list(expected) == [row[0] for row in SAMPLES['cases']]
    assert set(SAMPLES['temporal_cases']) <= expected.keys()
    xy_cases = set(SAMPLES['mastering_xy_cases'])
    assert xy_cases <= expected.keys()
    if args.fixture_gamut:
        lines = (FATE / 'ref/d3d11-mastering-xy').read_text(encoding='utf-8').splitlines()
        xy = {key: list(map(int, values)) for key, *values in (line.split() for line in lines)}
        expected_xy = xy[args.fixture_gamut]
        assert len(expected_xy) == 8
    if args.names:
        assert not set(args.names) - expected.keys(), args.names
    sources, results, failures = {}, {}, []
    for case in SAMPLES['cases']:
        name, source = case[:2]
        if args.names and name not in args.names:
            continue
        if source not in sources:
            sources[source] = fixture(source)
        media = sources[source]
        case = [*case[:-1], fixture_options(case[3], case[4], args.fixture_gamut)]
        temporal = args.steady and (name.startswith('cb1-')
            or (source.startswith('dovi') and case[3].startswith('hq')))
        base, old = capture(reference, case, media, 'no', args.software, prefix='sampling-ref-', temporal=temporal)
        # 随机去色带和时变颗粒只比较两条路径的同一帧。
        steady = args.steady and name not in SAMPLES['temporal_cases']
        actual, new = capture(candidate, case, media, args.mode, args.software, args.fallback, steady=steady, temporal=temporal)
        if temporal:
            assert actual['frames'] == base['frames'], (name, [i for i, (a, b) in enumerate(
                zip(actual['frames'], base['frames'])) if a != b])
        assert all(actual[k] == base[k] for k in ('target', 'pts', 'mastering_xy')), (actual, base)
        if args.fixture_gamut and name in xy_cases:
            # 分量直接按 DXGI 的 1/50000 单位验证，不能假定新旧核心会独立发现相同的信令错误。
            assert actual['mastering_xy'] == expected_xy, (name, actual['mastering_xy'], expected_xy)
        delta = compare(old, new)
        line = f"{name} {actual['path']} pixels={delta['pixels']}"
        wanted = expected[name]
        if args.software or args.mode == 'no' or args.fallback:
            path = 'copyback' if args.software == 'copyback' else 'software' if args.software else 'copy'
            wanted = f'{name} {path} pixels=0'
        if line != wanted:
            failures.append((line, wanted, delta))
        print(line, delta['bbox'], base['present'], actual['present'], flush=True)
        results[name] = dict(reference=base, actual=actual, **delta)
        (OUT / (args.tag + '.json')).write_text(json.dumps(results, indent=2) + '\n', encoding='utf-8')
    if failures:
        raise AssertionError(failures)


if __name__ == '__main__':
    ensure_hidden_desktop()
    main()
