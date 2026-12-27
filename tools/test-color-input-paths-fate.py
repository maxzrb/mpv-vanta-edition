"""固定样本验证浮点 RGB 软解与 HEVC Main10 软硬解呈现一致性。"""
import argparse
import json
import math
from pathlib import Path
import runpy
import struct
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
OUT = ROOT / 'tmp/modernization/color-input-paths-fate'
MATRIX = runpy.run_path(str(ROOT / 'tools/test-color-depth-matrix-fate.py'))
FFMPEG = [str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-hide_banner', '-loglevel', 'error']


def encode(sample, name, raw, pixel_format, encoding, levels='tv', *,
           matrix='bt709', primaries='bt709', transfer='iec61966-2-1', directory=OUT):
    directory.mkdir(parents=True, exist_ok=True)
    source = directory / (name + '.raw')
    media = directory / (name + '.mkv')
    source.write_bytes(raw * sample['frames'])
    tags = ['-color_primaries', primaries, '-color_trc', transfer]
    tags += (['-color_range', 'pc'] if pixel_format == 'gbrpf32le' else
             ['-color_range', levels, '-colorspace', matrix])
    size = sample['size']
    subprocess.run([*FFMPEG, '-y', '-f', 'rawvideo', '-pixel_format', pixel_format,
                    '-video_size', f'{size}x{size}', '-framerate', str(sample['fps']),
                    *tags, '-i', str(source), *encoding, *tags, str(media)], check=True, timeout=45)
    return media


def fixtures(sample):
    size, block = sample['size'], sample['size'] // 4
    floats = b''.join(struct.pack('<f', sample['rgb'][(y // block) * 4 + x // block][plane])
                      for plane in (1, 2, 0) for y in range(size) for x in range(size))
    floating = encode(sample, 'float-rgb', floats, 'gbrpf32le',
                      ['-c:v', 'ffv1', '-level', '4', '-strict', 'experimental', '-threads', '1'])
    decoded = subprocess.check_output([*FFMPEG, '-i', str(floating), '-frames:v', '1',
                                       '-pix_fmt', '+gbrpf32le', '-f', 'rawvideo', '-'], timeout=15)
    assert decoded == floats, '浮点样本的无损回读不一致'
    matrix_sample = {**sample, 'block_size': block,
                     'palette_16bit': [[round(v * 65535) for v in rgb] for rgb in sample['rgb']]}
    yuv = MATRIX['build_yuv_frame'](matrix_sample, 420, 10, 'limited')
    hevc = encode(sample, 'hevc-main10', yuv, 'yuv420p10le',
                  ['-c:v', 'libx265', '-profile:v', 'main10', '-preset', 'ultrafast',
                   '-x265-params', 'log-level=error:pools=1:frame-threads=1:crf=12'])
    return floating, hevc


def lossless_yuv(sample, levels):
    # 相同颜色按各自的整数范围量化，重新从最终码值计算线性参考。
    codes = sample['full_yuv10']
    if levels == 'limited':
        codes = [[round(64 + 876 * y / 1023), round(512 + 896 * (u - 512) / 1023),
                  round(512 + 896 * (v - 512) / 1023)] for y, u, v in codes]
    return lossless_tiles(sample, 'hevc-main10-' + levels, codes, levels), codes


def lossless_tiles(sample, name, codes, levels, *, hevc=True, **tags):
    # 4:2:0 源的色度直接取同色块的整数码，不让编码器做二次色度重采样。
    size, block = sample['size'], sample['size'] // 4
    assert len(codes) == 16 and size % 8 == 0 and levels in ('limited', 'full')
    raw = bytearray()
    for channel in range(3):
        step = 2 if hevc and channel else 1
        for y in range(0, size, step):
            for x in range(0, size, step):
                raw.extend(struct.pack('<H', codes[(y // block) * 4 + x // block][channel]))
    fmt = 'yuv420p10le' if hevc else 'yuv444p10le'
    encoding = (['-c:v', 'libx265', '-preset', 'ultrafast', '-x265-params',
                 'log-level=error:pools=none:frame-threads=1:wpp=0:lossless=1:range=' + levels]
                if hevc else ['-c:v', 'ffv1', '-threads', '1'])
    media = encode(sample, name, raw, fmt, encoding, levels='pc' if levels == 'full' else 'tv', **tags)
    decoded = subprocess.check_output([*FFMPEG, '-i', str(media), '-frames:v', '1', '-pix_fmt',
                                       '+' + fmt, '-f', 'rawvideo', '-'], timeout=20)
    assert decoded == raw, f'{name} 输入发生变化'
    return media


def trace_planes(rows, backend, cscale):
    # 只记录固定色块中心，分离高位深纹理上传、色度重建和交换链量化。
    report = []
    formats = {2: '4f', 10: '4e', 16: '2f', 34: '2e', 35: '2H', 41: 'f', 54: 'e', 56: 'H'}
    for meta, data in rows:
        w, h, fmt = meta['width'], meta['height'], meta['format']
        if fmt not in formats or w not in (128, 256) or h not in (128, 256):
            continue
        item = struct.Struct('<' + formats[fmt])
        pixels = [item.unpack_from(data, ((2 * (i // 4) + 1) * h // 8) * meta['stride']
                                   + ((2 * (i % 4) + 1) * w // 8) * item.size) for i in range(16)]
        report.append(dict(phase=meta['phase'], width=w, height=h, format=fmt, samples=pixels))
    (OUT / f'planes-{backend}-{cscale}.json').write_text(
        json.dumps(report, indent=2) + '\n', encoding='utf-8', newline='\n')


def capture(sample, executable, backend, media, hwdec='no', *, trace=False, cscale=None):
    reader = 'gpu-readback.py' if backend == 'd3d11' else 'gpu-readback-vulkan.py'
    create = runpy.run_path(str(ROOT / 'tools' / reader))['create_player']
    args = [
        '--no-config', '--load-scripts=no', '--vo=gpu-next', '--gpu-api=' + backend,
        '--hwdec=' + hwdec, '--no-audio', '--pause=yes', '--geometry=256x256',
        '--border=no', '--osc=no', '--osd-level=0', '--hidpi-window-scale=no',
        '--target-prim=bt.709', '--target-gamut=bt.709', '--target-trc=scrgb',
        '--sdr-adjust-gamma=no', '--treat-srgb-as-power22=no', '--target-peak=100',
        '--target-contrast=inf', '--target-colorspace-hint-strict=yes',
        '--hdr-compute-peak=no', '--hdr-contrast-recovery=0', '--dither-depth=no',
        '--deband=no', '--interpolation=no', '--loop-file=inf',
    ]
    if backend == 'd3d11':
        args += ['--target-colorspace-hint=no', '--d3d11-output-format=rgba16f',
                 '--d3d11-output-csp=linear']
    else:
        args += ['--target-colorspace-hint=yes']
    name = f'color-input-{backend}-{media.stem}-{hwdec}'
    if cscale:
        args += ['--cscale=' + cscale, '--hq-3fp-color=yes', '--hq-3fp-sdr-peak=203',
                 '--hdr-reference-white=80', '--target-peak=80']
        name += '-' + cscale
    if trace:
        pipeline = runpy.run_path(str(ROOT / 'tools/gpu-pipeline-readback.py'))
        player, probe = pipeline['api']['create_player'](args, name, executable=executable,
                                                         idle=True, probe=pipeline['Probe'](backend))
    else:
        player, probe = create(args, name, executable=executable, idle=True)
    try:
        reply = player.command('loadfile', str(media), 'replace')
        assert reply['error'] == 'success', reply
        player.wait_video()
        decoded = player.get('video-dec-params')
        params = player.get('video-params')
        assert decoded['pixelformat'] == params['pixelformat'], (decoded, params)
        assert decoded.get('hw-pixelformat') == params.get('hw-pixelformat'), (decoded, params)
        assert player.get('hwdec-current') == hwdec, (backend, hwdec, player.get('hwdec-current'))
        MATRIX['presentation_target'](player, ('rgba16hf', 'scrgb'), (backend, media.name, hwdec))
        if trace:
            rows = probe.read(player)
            trace_planes(rows, backend, params['colorlevels'] + '-' + cscale if cscale else 'default')
            frame = pipeline['api']['Frame'](*next(row for row in rows if row[0]['phase'] == 'present'))
        else:
            frame = probe.read(player)
        assert (frame.meta['format'], frame.meta['width'], frame.meta['height']) == (10, 256, 256)
        pixels = MATRIX['sample_rgb'](frame, len(sample['rgb']), sample['size'] // 4)
        assert all(math.isfinite(v) for pixel in pixels for v in pixel)
        return params, pixels
    finally:
        player.close()
        probe.close()


def check_pixels(sample, pixels, expected, label):
    errors = [(abs(value - goal), goal, i, c, value)
              for i, (got, ref) in enumerate(zip(pixels, expected, strict=True))
              for c, (value, goal) in enumerate(zip(got, ref, strict=True))]
    print(f'{label} 最大线性误差 {max(errors)[0]:.8g}', flush=True)
    exceeded = [e for e in errors if e[0] > sample['float_abs_error'] + sample['float_rel_error'] * e[1]]
    assert not exceeded, (label, max(exceeded))


def check_chroma(sample, executable, backend, hardware, media, codes, levels):
    lines = []
    expected = [MATRIX['expected_linear'](row, 10, levels) for row in codes]
    for cscale in sample['chroma_filters']:
        soft, pixels = capture(sample, executable, backend, media, trace=True, cscale=cscale)
        hard, decoded = capture(sample, executable, backend, media, hardware, cscale=cscale)
        assert soft['colorlevels'] == hard['colorlevels'] == levels
        assert (hard.get('hw-pixelformat') or hard['pixelformat']) == 'p010'
        label = f'{backend} {levels} {cscale}'
        check_pixels(sample, pixels, expected, label + ' soft')
        check_pixels(sample, decoded, expected, label + ' p010')
        path = OUT / f'planes-{backend}-{levels}-{cscale}.json'
        report = json.loads(path.read_text(encoding='utf-8'))
        vertical = [s for s in report if s['phase'] == 'output' and (s['width'], s['height']) == (128, 256)]
        if cscale == 'bilinear':
            assert not vertical, '双线性路径不应增加一次写回'
            fmt = 'none'
        else:
            assert len(vertical) == 1 and vertical[0]['format'] == 16, (label, vertical)
            # 全范围归一化至信号位深。限幅按 10 位码左移到 16 位 UNORM 存储。
            scale = 1 / 1023 if levels == 'full' else 64 / 65535
            error = max(abs(v - code * scale) for observed, row in zip(vertical[0]['samples'], codes, strict=True)
                        for v, code in zip(observed, row[1:], strict=True))
            assert error <= sample['chroma_absolute_error'], (label, error)
            fmt = 'rg32f'
        lines.append(f'{label} intermediate={fmt} soft=ok p010=ok')
    return lines


def ictcp_tags(mpv):
    # 不建立 VO，单独核对容器合并、滤镜返回和用户明确覆盖的标记。
    sample = json.loads((FATE / 'samples/ictcp.json').read_text(encoding='utf-8'))
    command = mpv.resolve(strict=True).with_suffix('.com')
    params = ' '.join('${video-out-params/' + field + '}' for field in
                      ('colormatrix', 'gamma', 'primaries', 'colorlevels'))
    results = []
    with tempfile.TemporaryDirectory(dir=OUT, prefix='tags-') as folder:
        for gamma, transfer in sample['transfers'].items():
            other = 'hlg' if gamma == 'pq' else 'pq'
            for levels in ('limited', 'full'):
                for hevc in (False, True):
                    codec = 'hevc' if hevc else 'ffv1'
                    primaries = 'unknown' if (levels == 'full') == hevc else 'bt2020'
                    name = f'{gamma}-{levels}-{codec}'
                    path = lossless_tiles(sample, name, sample['ictcp10'], levels, hevc=hevc,
                        primaries=primaries, matrix='ictcp', transfer=transfer, directory=Path(folder))
                    cases = {'direct': '', 'null': 'lavfi=[null]'}
                    if hevc and levels == 'limited':
                        cases.update(matrix='format=colormatrix=bt.709', primaries='format=primaries=bt.709',
                                     transfer='format=gamma=' + other, retag='lavfi=[setparams=color_trc=' +
                                     sample['transfers'][other] + ']', yuv='lavfi=[setparams=colorspace=bt709]')
                    for label, vf in cases.items():
                        args = [str(command), '--no-config', '--load-scripts=no', '--no-audio', '--vo=null',
                                '--hwdec=no', '--no-input-terminal', '--frames=2', '--term-playing-msg=FATE ' + params]
                        if vf:
                            args.append('--vf=' + vf)
                        out = subprocess.check_output([*args, str(path)], creationflags=subprocess.CREATE_NO_WINDOW,
                                                      encoding='utf-8', timeout=20)
                        line, = [s[5:] for s in out.splitlines() if s.startswith('FATE ')]
                        results.append(f'{name} {label} {line}')
    print(*results, sep='\n')
    assert results == (FATE / 'ref/ictcp-tags').read_text(encoding='utf-8').splitlines(), results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=Path, default=ROOT / 'mpv.exe')
    parser.add_argument('--backend', choices=('d3d11', 'vulkan'), help='仅验证指定输出后端，默认两个后端都验证')
    parser.add_argument('--trace-planes', action='store_true', help='核对全范围和限幅 Main10 的色度中间纹理与软硬解')
    parser.add_argument('--ictcp-tags', action='store_true', help='核对 ICtCp 的显式标签和滤镜覆盖')
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    if args.ictcp_tags:
        return ictcp_tags(args.mpv)
    sample = json.loads((FATE / 'samples/color-input-paths.json').read_text(encoding='utf-8'))
    floating, hevc = fixtures(sample)
    lossless, full = lossless_yuv(sample, 'full')
    chroma = []
    if args.trace_planes:
        limited_media, limited = lossless_yuv(sample, 'limited')
    lines = ['ffv1-v4 gbrpf32le exact=yes']
    for backend, hw, pixel_format in (('d3d11', 'd3d11va', 'p010'),
                                      ('vulkan', 'd3d11va-copy', 'p010')):
        if args.backend and backend != args.backend:
            continue
        source, pixels = capture(sample, args.mpv.resolve(), backend, floating)
        assert (source['pixelformat'], source['component-depth'], source['gamma']) == (
            'gbrpf32', 32, 'srgb'), source
        expected = [[MATRIX['linear_srgb'](v) for v in rgb] for rgb in sample['rgb']]
        for got, target in zip(pixels, expected, strict=True):
            for value, reference in zip(got, target, strict=True):
                assert abs(value - reference) <= (sample['float_abs_error'] +
                                                  sample['float_rel_error'] * reference), (value, reference)
        assert all(a < b < c for a, b, c in zip(*pixels[1:4], strict=True)), pixels[1:4]
        lines.append(f'{backend} gbrpf32 depth=32 rgba16hf dark-steps=3')

        soft_params, soft = capture(sample, args.mpv.resolve(), backend, hevc)
        hard_params, hard = capture(sample, args.mpv.resolve(), backend, hevc, hw)
        assert soft_params['pixelformat'] == 'yuv420p10', soft_params
        actual = hard_params.get('hw-pixelformat') or hard_params['pixelformat']
        assert actual == pixel_format, hard_params
        for key in ('colormatrix', 'colorlevels', 'primaries', 'gamma', 'chroma-location'):
            assert soft_params[key] == hard_params[key], (key, soft_params, hard_params)
        delta = max(abs(a - b) for pair in zip(soft, hard, strict=True) for a, b in zip(*pair, strict=True))
        assert delta <= sample['hardware_abs_error'], (backend, delta, soft, hard)
        print(f'{backend} HEVC 最大线性差值 {delta:.8g}', flush=True)
        lines.append(f'{backend} hevc-main10 {hw} {pixel_format} rgba16hf soft-hard-match=yes')
        expected = [MATRIX['expected_linear'](row, 10, 'full') for row in full]
        for route, fmt in (('no', 'yuv420p10'), (hw, pixel_format)):
            params, pixels = capture(sample, args.mpv.resolve(), backend, lossless, route,
                                     trace=args.trace_planes and route == 'no')
            assert params['colorlevels'] == 'full' and params['colormatrix'] == 'bt.709', params
            assert params['gamma'] == 'srgb' and params['primaries'] == 'bt.709', params
            assert (params.get('hw-pixelformat') or params['pixelformat']) == fmt, params
            check_pixels(sample, pixels, expected, f'{backend} {route} Main10 全范围')
            lines.append(f'{backend} hevc-main10-full {route} {fmt} rgba16hf reference=ok')
        if args.trace_planes:
            for media, codes, levels in ((lossless, full, 'full'), (limited_media, limited, 'limited')):
                chroma.extend(check_chroma(sample, args.mpv.resolve(), backend, hw, media, codes, levels))
    if args.trace_planes:
        wanted = (FATE / 'ref/chroma-planes').read_text(encoding='utf-8').splitlines()
        if args.backend:
            wanted = [line for line in wanted if line.startswith(args.backend + ' ')]
        assert chroma == wanted, chroma
        print(*chroma, sep='\n', flush=True)
    actual = '\n'.join(lines) + '\n'
    name = f'actual-{args.backend}.txt' if args.backend else 'actual.txt'
    (OUT / name).write_text(actual, encoding='utf-8', newline='\n')
    reference = (FATE / 'ref/color-input-paths').read_text(encoding='utf-8')
    if args.backend:
        reference = ''.join(r for r in reference.splitlines(keepends=True)
                            if r.startswith(('ffv1-v4 ', args.backend + ' ')))
    assert actual == reference, actual
    print(actual, end='')


if __name__ == '__main__':
    sys.stdout.reconfigure(newline='\n')
    main()
