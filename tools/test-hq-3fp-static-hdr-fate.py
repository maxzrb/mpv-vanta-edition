"""固定 10 位 HDR 输入与 3FP 原生 D3D11 输出对照。"""
import argparse
import hashlib
import json
import runpy
import struct
import subprocess
import sys
import time
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'tmp/modernization/hq-3fp-static-hdr-fate'
SAMPLE = json.loads((ROOT / 'tools/fate/samples/hq-3fp-static-hdr.json').read_text(encoding='utf-8'))


def fixtures(filter_peaks=False):
    OUT.mkdir(parents=True, exist_ok=True)
    tiles = SAMPLE['color_tiles_yuv10']
    raw = b''.join(struct.pack('<65536H', *(tiles[y // 64 * 4 + x // 64][plane]
                   for y in range(256) for x in range(256))) for plane in range(3))
    source = OUT / 'hdr.yuv'
    source.write_bytes(raw * 24)
    inputs = [(f'pq-cll-{peak}', 'smpte2084', peak, 1000) for peak in SAMPLE['pq_max_cll']]
    inputs.append(('hlg', 'arib-std-b67', 0, 1000))
    if filter_peaks:
        inputs = [(case['name'], 'smpte2084', case['cll'], case['master']) for case in SAMPLE['filter_peak_cases']]
    for name, trc, peak, master in inputs:
        media = OUT / (name + '.mkv')
        tags = ['-color_range', 'tv', '-colorspace', 'bt2020nc', '-color_primaries', 'bt2020', '-color_trc', trc]
        params = 'lossless=1:repeat-headers=1:pools=1:frame-threads=1:log-level=error'
        if master:
            params += f':master-display=G(8500,39850)B(6550,2300)R(35400,14600)WP(15635,16450)L({master*10000},10)'
            params += f':max-cll={peak},{55 if peak else 0}'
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


def rendered_codes(backend, media, executable, color_args, system_white=None, mapping_nits=None, *, peak_info=False):
    reader = 'gpu-readback.py' if backend == 'd3d11' else 'gpu-readback-vulkan.py'
    create_player = runpy.run_path(str(ROOT / 'tools' / reader))['create_player']
    config = ['--no-config']
    if mapping_nits is not None:
        directory = OUT / f'mapping-{mapping_nits}'
        (directory / 'files').mkdir(parents=True, exist_ok=True)
        (directory / 'files/color-pipeline-preferences.json').write_text(json.dumps({
            'pipeline': 'hq', 'custom': {'sdr_white': mapping_nits}}), encoding='utf-8')
        config = ['--load-scripts=no', '--config-dir=' + str(directory)]
    if system_white is None:
        route = ['--dither=no', '--hdr-compute-peak=no', '--target-prim=bt.709', '--target-trc=srgb',
                 '--target-colorspace-hint=yes', '--treat-srgb-as-power22=no',
                 f'--hdr-reference-white={SAMPLE["reference_sdr_mapping_nits"]}']
    else:
        route = ['--load-auto-profiles=no',
                 '--include=' + str(ROOT / 'portable_config/profiles.conf'),
                 '--script=' + str(ROOT / 'portable_config/scripts/color-target.lua'),
                 '--script=' + str(ROOT / 'portable_config/scripts/hdr-content-peak.lua'),
                 '--script-opts=color-target-pipeline=hq']
    # 便携版的默认缓存路径独立于 --config-dir，读回样本使用自己的着色器和 ICC 缓存。
    config += ['--gpu-shader-cache-dir=' + str(OUT / 'cache'), '--icc-cache-dir=' + str(OUT / 'icc-cache')]
    p, probe = create_player([*config, '--vo=gpu-next', '--gpu-api=' + backend,
        '--hwdec=no', '--ao=null', '--pause=yes', '--geometry=256x256', '--osd-level=0', '--osc=no',
        *color_args, *route],
        f'hq-3fp-static-hdr-{backend}-{media.stem}-{system_white}-{mapping_nits or "auto"}',
        executable=executable, idle=True)
    try:
        if system_white is not None:
            p.command('set_property', 'user-data/display-info', {
                'uid': 'fate-3fp', 'hdr-status': 'unsupported', 'hdr-supported': False, 'max-luminance': 270})
            p.command('set_property', 'user-data/display-color', {
                'mode': 'sdr', 'identity': 'fate-3fp', 'sdr_white_nits': system_white})
        if peak_info:
            # 首次提交仍在暂停缓存路径。连续帧直接输出，两个阶段分别比较空滤镜前后。
            probe.counter += 1
            probe.script.exports_sync.arm(probe.counter)
        reply = p.command('loadfile', str(media), 'replace')
        assert reply['error'] == 'success', reply
        p.wait_video()
        deadline = time.monotonic() + 10
        advanced = False
        while True:
            target = p.get('video-target-params') or {}
            state = p.get('user-data/color-target') or {}
            expected_white = system_white if system_white and system_white > 0 else 80
            expected_mapping = mapping_nits if mapping_nits is not None else SAMPLE['default_sdr_mapping_nits']
            configured = system_white is None or (state.get('pipeline') == 'hq' and
                state.get('mode') == 'sdr' and state.get('reference_white') == expected_white and
                p.get('hq-3fp-sdr-peak') == expected_mapping and
                not (p.get('user-data/hdr-content-peak') or {}).get('active'))
            if target.get('gamma') == 'srgb' and configured:
                break
            if configured and system_white is not None and not advanced:
                assert p.command('frame-step')['error'] == 'success'
                advanced = True
            assert time.monotonic() < deadline, (target, state)
            time.sleep(.05)
        if peak_info:
            def submitted():
                meta, pixels = probe.results.get(timeout=10)
                assert not meta.get('error') and meta['capture'] == probe.counter, meta
                assert (meta['width'], meta['height'], meta['format']) == (256, 256, 24), meta
                stride = meta['stride']
                raw = b''.join(pixels[y * stride:y * stride + 1024] for y in range(256))
                return raw

            still = submitted()
            assert p.command('set_property', 'pause', False)['error'] == 'success'
            while (p.get('time-pos') or 0) < 3 / 24:
                assert time.monotonic() < deadline
                time.sleep(.01)
            probe.counter += 1
            probe.script.exports_sync.arm(probe.counter)
            live = submitted()
            def rgb(raw):
                packed = struct.iter_unpack('<I', raw)
                return [[(value >> shift) & 1023 for shift in (0, 10, 20)]
                        for i, (value,) in enumerate(packed) if i % 64 == 32 and i // 256 % 64 == 32]

            target = p.get('video-target-params')
            return (rgb(live), target['hq-peak-origin'], target['hq-source-peak'], rgb(still),
                    hashlib.sha256(live).hexdigest(), hashlib.sha256(still).hexdigest())
        frame = probe.read(p)
        assert frame.meta['format'] == 24, frame.meta
        codes = [[round(rgb * 1023) for rgb in frame.pixel(i % 4 * 64 + 32, i // 4 * 64 + 32)[:3]]
                 for i in range(16)]
        return codes
    finally:
        p.close()
        probe.close()


def rendered_codes_with_retry(backend, media, executable, color_args, system_white, mapping_nits, attempts=3):
    """只重试播放器未完成渲染器初始化，像素与参考比较仍不重试。"""
    for attempt in range(1, attempts + 1):
        try:
            return rendered_codes(backend, media, executable, color_args,
                                  system_white=system_white, mapping_nits=mapping_nits)
        except RuntimeError as error:
            if str(error) != '视频没有开始播放' or attempt == attempts:
                raise
            print(f'{backend} {media.stem} 初始化超时，第 {attempt} 次重试', flush=True)
            time.sleep(1)


def filter_peaks(args, reference):
    # 同一组 10 位色块。查明推断的 10000 nit 是否在经过 AVFrame 后变成了真实母版值。
    trials, actual = {}, []
    inputs = list(fixtures(filter_peaks=True))
    for backend in ([args.backend] if args.backend else ['d3d11', 'vulkan']):
        results = {}
        for media, case in zip(inputs, SAMPLE['filter_peak_cases'], strict=True):
            chain = [case['format']] if 'format' in case else []

            def sample(filters):
                # 固定核心参数。完整配置滤镜切换另由 test-color-hdr-config.py 覆盖。
                opts = ['--hq-3fp-color=yes', '--hq-3fp-sdr-peak=' + str(SAMPLE['default_sdr_mapping_nits']),
                        '--dither-depth=no', '--deband=no', '--hdr-contrast-recovery=0']
                if filters:
                    opts.append('--vf=' + ','.join(filters))
                return rendered_codes(backend, media, args.mpv, opts, peak_info=True)

            before = sample(chain)
            after = sample([*chain, 'lavfi=[null]'])
            results[media.stem] = dict(before=before, after=after)
            status = 'identical' if before == after else f'changed-to-{after[1]}={after[2]}'
            cached = 'identical' if all(item[4] == item[5] for item in (before, after)) else 'changed'
            row = f'{backend} {media.stem} {before[1]}={before[2]:g} lavfi={status} paused={cached}'
            actual.append(row)
            print(row, flush=True)
            # 无标记的默认 1000 与实际 1000 应一致。显式指定 400 与 MaxCLL 400 应一致。
            # 对这两组分别核对独立 3FP 样本参考，真实 10000 另查输出峰值和高光响应。
            if media.stem != 'master-10000':
                key = 'pq-cll-400' if media.stem.endswith('-400') else 'pq-cll-0'
                expected = reference[f'mapping-{SAMPLE["default_sdr_mapping_nits"]}-{key}']
                assert max(abs(x - y) for a, b in zip(before[0], expected, strict=True)
                           for x, y in zip(a, b, strict=True)) <= SAMPLE['max_code_error'], row
        assert results['master-10000']['before'][0][6][0] < results['master-1000']['before'][0][6][0]
        trials[backend] = results
    (OUT / 'filter-peaks.json').write_text(json.dumps(trials, indent=2) + '\n', encoding='utf-8', newline='\n')
    expected = (ROOT / 'tools/fate/ref/hq-filter-peak').read_text(encoding='utf-8').splitlines()
    assert actual == [line for line in expected if not args.backend or line.startswith(args.backend + ' ')], actual


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=lambda path: Path(path).resolve(), default=ROOT / 'mpv.exe')
    parser.add_argument('--backend', choices=('d3d11', 'vulkan'), help='仅验证指定输出后端，默认两个后端都验证')
    parser.add_argument('--filter-peaks', action='store_true')
    args = parser.parse_args()
    reference = json.loads((ROOT / 'tools/fate/ref/hq-3fp-static-hdr').read_text(encoding='utf-8'))
    if args.filter_peaks:
        return filter_peaks(args, reference)
    outputs = {}
    media = {path.stem: path for path in fixtures()}
    default_mapping = SAMPLE['default_sdr_mapping_nits']
    manual_mapping = SAMPLE['reference_sdr_mapping_nits']
    alternate_mapping = SAMPLE['alternate_mapping_nits']
    cases = [(name, path, 80, default_mapping, f'mapping-{default_mapping}-{name}')
             for name, path in media.items()]
    cases.append(('pq-420-downscale', downscaled_fixture(media['pq-cll-400']), 80, default_mapping,
                  f'mapping-{default_mapping}-pq-cll-400'))
    cases.extend([
        ('system-white-fallback', media['pq-cll-97'], 0, default_mapping, f'mapping-{default_mapping}-pq-cll-97'),
        ('system-white-120', media['pq-cll-97'], SAMPLE['alternate_system_white_nits'], default_mapping,
         f'mapping-{default_mapping}-pq-cll-97'),
        ('manual-mapping-80', media['pq-cll-97'], 80, manual_mapping, 'pq-cll-97'),
        ('manual-mapping-120', media['pq-cll-97'], 80, alternate_mapping, 'system-white-120'),
    ])
    backends = (args.backend,) if args.backend else ('d3d11', 'vulkan')
    for backend in backends:
        outputs[backend] = {}
        for name, path, white, mapping, ref_name in cases:
            override = None if mapping == default_mapping else mapping
            pixels = rendered_codes_with_retry(
                backend, path, args.mpv,
                ['--linear-downscaling=yes', '--dscale=catmull_rom'] if name == 'pq-420-downscale' else [],
                white, override)
            expected = reference[ref_name]
            error = max(abs(x - y) for a, b in zip(pixels, expected, strict=True) for x, y in zip(a, b, strict=True))
            outputs[backend][name] = dict(codes=pixels, max_error=error)
    name_out = f'actual-{args.backend}.json' if args.backend else 'actual.json'
    (OUT / name_out).write_text(json.dumps(outputs, indent=2) + '\n', encoding='utf-8', newline='\n')
    for backend, cases in outputs.items():
        for name, values in cases.items():
            assert values['max_error'] <= SAMPLE['max_code_error'], (backend, name, values)
            print(f'{backend} {name} PASS')


if __name__ == '__main__':
    sys.stdout.reconfigure(newline='\n')
    main()
