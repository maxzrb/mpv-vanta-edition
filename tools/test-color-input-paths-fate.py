"""固定样本验证浮点 RGB 软解与 HEVC Main10 软硬解呈现一致性。"""
import argparse
import json
import math
from pathlib import Path
import runpy
import struct
import subprocess

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
OUT = ROOT / 'tmp/modernization/color-input-paths-fate'
MATRIX = runpy.run_path(str(ROOT / 'tools/test-color-depth-matrix-fate.py'))
FFMPEG = [str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-hide_banner', '-loglevel', 'error']


def encode(sample, name, raw, pixel_format, encoding):
    source = OUT / (name + '.raw')
    media = OUT / (name + '.mkv')
    source.write_bytes(raw * sample['frames'])
    tags = ['-color_primaries', 'bt709', '-color_trc', 'iec61966-2-1']
    tags += (['-color_range', 'pc'] if name == 'float-rgb' else
             ['-color_range', 'tv', '-colorspace', 'bt709'])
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


def capture(sample, executable, backend, media, hwdec='no'):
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
    player, probe = create(args, f'color-input-{backend}-{media.stem}-{hwdec}', executable=executable, idle=True)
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
        frame = probe.read(player)
        assert (frame.meta['format'], frame.meta['width'], frame.meta['height']) == (10, 256, 256)
        pixels = MATRIX['sample_rgb'](frame, len(sample['rgb']), sample['size'] // 4)
        assert all(math.isfinite(v) for pixel in pixels for v in pixel)
        return params, pixels
    finally:
        player.close()
        probe.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=Path, default=ROOT / 'mpv.exe')
    parser.add_argument('--backend', choices=('d3d11', 'vulkan'), help='仅验证指定输出后端，默认两个后端都验证')
    args = parser.parse_args()
    sample = json.loads((FATE / 'samples/color-input-paths.json').read_text(encoding='utf-8'))
    OUT.mkdir(parents=True, exist_ok=True)
    floating, hevc = fixtures(sample)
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
    main()
