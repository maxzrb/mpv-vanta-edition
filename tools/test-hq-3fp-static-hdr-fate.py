"""固定 10 位 HDR 输入与 3FP 原生 D3D11 输出对照。"""
import argparse
import json
import runpy
import struct
import subprocess
import time
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'tmp/modernization/hq-3fp-static-hdr-fate'
SAMPLE = json.loads((ROOT / 'tools/fate/samples/hq-3fp-static-hdr.json').read_text(encoding='utf-8'))


def fixtures():
    OUT.mkdir(parents=True, exist_ok=True)
    tiles = SAMPLE['color_tiles_yuv10']
    raw = b''.join(struct.pack('<65536H', *(tiles[y // 64 * 4 + x // 64][plane]
                   for y in range(256) for x in range(256))) for plane in range(3))
    source = OUT / 'hdr.yuv'
    source.write_bytes(raw * 24)
    for name, trc, peak in [(f'pq-cll-{peak}', 'smpte2084', peak) for peak in SAMPLE['pq_max_cll']] + [
            ('hlg', 'arib-std-b67', 0)]:
        media = OUT / (name + '.mkv')
        tags = ['-color_range', 'tv', '-colorspace', 'bt2020nc', '-color_primaries', 'bt2020', '-color_trc', trc]
        params = ('lossless=1:repeat-headers=1:pools=1:frame-threads=1:log-level=error:'
                  'master-display=G(8500,39850)B(6550,2300)R(35400,14600)WP(15635,16450)L(10000000,10):'
                  f'max-cll={peak},{55 if peak else 0}')
        ffmpeg = [str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-hide_banner', '-loglevel', 'error']
        subprocess.run(ffmpeg + ['-y', '-f', 'rawvideo', '-pixel_format', 'yuv444p10le',
                       '-video_size', '256x256', '-framerate', '24', *tags, '-i', str(source),
                       '-c:v', 'libx265', '-preset', 'ultrafast', '-x265-params', params, *tags, str(media)],
                       check=True, timeout=30)
        assert subprocess.check_output(ffmpeg + ['-i', str(media), '-frames:v', '1',
                        '-pix_fmt', 'yuv444p10le', '-f', 'rawvideo', '-'], timeout=15) == raw
        yield media


def downscaled_fixture(source):
    # 模拟半屏软解播放，色块中心沿用原始 3FP 码值参考。
    path = OUT / 'pq-420-downscale.mkv'
    subprocess.run([str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-hide_banner', '-loglevel', 'error',
                    '-y', '-i', str(source), '-vf', 'scale=1024:1024:flags=neighbor,format=yuv420p10le',
                    '-c:v', 'libx265', '-preset', 'ultrafast', '-x265-params',
                    'lossless=1:pools=1:frame-threads=1:log-level=error:max-cll=400,55:'
                    'master-display=G(8500,39850)B(6550,2300)R(35400,14600)WP(15635,16450)L(10000000,10)',
                    str(path)], check=True, timeout=30)
    return path


def rendered_codes(backend, media, executable, color_args, system_white=None):
    reader = 'gpu-readback.py' if backend == 'd3d11' else 'gpu-readback-vulkan.py'
    create_player = runpy.run_path(str(ROOT / 'tools' / reader))['create_player']
    if system_white is None:
        route = ['--dither=no', '--hdr-compute-peak=no', '--target-prim=bt.709', '--target-trc=srgb',
                 '--target-colorspace-hint=yes', '--treat-srgb-as-power22=no',
                 f'--hdr-reference-white={SAMPLE["sdr_peak_nits"]}', str(media)]
    else:
        route = ['--load-auto-profiles=no', '--config-dir=' + str(OUT),
                 '--include=' + str(ROOT / 'portable_config/profiles.conf'),
                 '--script=' + str(ROOT / 'portable_config/scripts/color-target.lua'),
                 '--script=' + str(ROOT / 'portable_config/scripts/hdr-content-peak.lua'),
                 '--script-opts=color-target-pipeline=hq']
    p, probe = create_player(['--no-config', '--vo=gpu-next', '--gpu-api=' + backend,
        '--hwdec=no', '--ao=null', '--pause=yes', '--geometry=256x256', '--osd-level=0', '--osc=no',
        *color_args, *route],
        f'hq-3fp-static-hdr-{backend}-{media.stem}-{system_white}', executable=executable)
    try:
        if system_white is not None:
            p.command('set_property', 'user-data/display-info', {
                'uid': 'fate-3fp', 'hdr-status': 'unsupported', 'hdr-supported': False, 'max-luminance': 270})
            p.command('set_property', 'user-data/display-color', {
                'mode': 'sdr', 'identity': 'fate-3fp', 'sdr_white_nits': system_white})
            assert p.command('loadfile', str(media), 'replace')['error'] == 'success'
        p.wait_video()
        deadline = time.monotonic() + 10
        advanced = False
        while True:
            target = p.get('video-target-params') or {}
            state = p.get('user-data/color-target') or {}
            configured = system_white is None or (state.get('pipeline') == 'hq' and
                state.get('mode') == 'sdr' and state.get('reference_white') == (system_white or 80) and
                p.get('hq-3fp-sdr-peak') == (system_white or 80) and
                not (p.get('user-data/hdr-content-peak') or {}).get('active'))
            if target.get('gamma') == 'srgb' and configured:
                break
            if configured and system_white is not None and not advanced:
                assert p.command('frame-step')['error'] == 'success'
                advanced = True
            assert time.monotonic() < deadline, (target, state)
            time.sleep(.05)
        frame = probe.read(p)
        assert frame.meta['format'] == 24, frame.meta
        return [[round(rgb * 1023) for rgb in frame.pixel(i % 4 * 64 + 32, i // 4 * 64 + 32)[:3]]
                for i in range(16)]
    finally:
        p.close()
        probe.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=lambda path: Path(path).resolve(), default=ROOT / 'mpv.exe')
    args = parser.parse_args()
    reference = json.loads((ROOT / 'tools/fate/ref/hq-3fp-static-hdr').read_text(encoding='utf-8'))
    outputs = {}
    media = {path.stem: path for path in fixtures()}
    cases = [(name, path, SAMPLE['sdr_peak_nits']) for name, path in media.items()]
    cases.append(('pq-420-downscale', downscaled_fixture(media['pq-cll-400']), SAMPLE['sdr_peak_nits']))
    cases.extend([('system-white-fallback', media['pq-cll-97'], 0),
                  ('system-white-120', media['pq-cll-97'], SAMPLE['alternate_system_white_nits'])])
    for backend in ('d3d11', 'vulkan'):
        outputs[backend] = {}
        for name, path, white in cases:
            pixels = rendered_codes(backend, path, args.mpv, ['--linear-downscaling=yes', '--dscale=catmull_rom']
                                    if name == 'pq-420-downscale' else [], system_white=white)
            ref_name = {'system-white-fallback': 'pq-cll-97', 'pq-420-downscale': 'pq-cll-400'}.get(name, name)
            expected = reference[ref_name]
            error = max(abs(x - y) for a, b in zip(pixels, expected, strict=True) for x, y in zip(a, b, strict=True))
            outputs[backend][name] = dict(codes=pixels, max_error=error)
    (OUT / 'actual.json').write_text(json.dumps(outputs, indent=2) + '\n', encoding='utf-8', newline='\n')
    for backend, cases in outputs.items():
        for name, values in cases.items():
            assert values['max_error'] <= SAMPLE['max_code_error'], (backend, name, values)
            print(f'{backend} {name} PASS')


if __name__ == '__main__':
    main()
