"""通过生产 HQ 路由比较 3FP 的高位深 SDR 和静态 scRGB 输出。"""
import argparse
import json
import re
import runpy
import struct
import subprocess
import time
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'tmp/modernization/hq-3fp-output-fate'
SAMPLE = json.loads((ROOT / 'tools/fate/samples/hq-3fp-output.json').read_text(encoding='utf-8'))
STATIC_HDR = runpy.run_path(str(ROOT / 'tools/test-hq-3fp-static-hdr-fate.py'))


def sdr_fixtures():
    OUT.mkdir(parents=True, exist_ok=True)
    hdr_tiles = STATIC_HDR['SAMPLE']['color_tiles_yuv10']
    ffmpeg = [str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-hide_banner', '-loglevel', 'error']
    for case in SAMPLE['sdr_sources']:
        name, depth = case['name'], case['depth']
        fmt = f'yuv444p{depth}le'
        kr, kb = (.2627, .0593) if case['matrix'] == 'bt2020nc' else (.2126, .0722)
        tiles = hdr_tiles[:13]
        for red, green, blue in SAMPLE['saturated_sdr_rgb']:
            y = kr * red + (1 - kr - kb) * green + kb * blue
            tiles.append([round(64 + 876 * y), round(512 + 448 * (blue - y) / (1 - kb)),
                          round(512 + 448 * (red - y) / (1 - kr))])
        tiles = [[v << (depth - 10) for v in tile] for tile in tiles]
        planes = []
        for plane in range(3):
            rows = [b''.join(struct.pack('<H', tile[plane]) * 64 for tile in tiles[i:i + 4]) * 64
                    for i in range(0, 16, 4)]
            if depth == 12:
                # 顶部 16 行放相邻 12 位灰阶，色块中心保留原版 3FP 的参考输入。
                gray = [struct.pack('<H', y if plane == 0 else 2048) * 64 for y in SAMPLE['rec709_12bit_gray_y']]
                band = b''.join(gray) * 16
                rows[0] = band + rows[0][len(band):]
            planes.extend(rows)
        raw = b''.join(planes)
        source, media = OUT / (name + '.yuv'), OUT / (name + '.mkv')
        source.write_bytes(raw * 24)
        tags = ['-color_range', 'tv', '-colorspace', case['matrix'], '-color_primaries', case['primaries'],
                '-color_trc', case['transfer']]
        subprocess.run(ffmpeg + ['-y', '-f', 'rawvideo', '-pixel_format', fmt, '-video_size', '256x256',
                       '-framerate', '24', *tags, '-i', str(source), '-c:v', 'ffv1', '-threads', '1',
                       *tags, str(media)], check=True, timeout=30)
        assert subprocess.check_output(ffmpeg + ['-i', str(media), '-frames:v', '1', '-pix_fmt', fmt,
                                       '-f', 'rawvideo', '-'], timeout=15) == raw
        yield media


def hdr10plus_sei(settings):
    # 真实 T.35 负载包含每个窗口的统计、矩形和曲线。
    settings = settings or {'target_nits': 0, 'maxscl': [0, 0, 0], 'average': 0}
    windows = [settings, *settings.get('windows', [])]
    fields = [(8, 1), (2, len(windows))]
    for window in windows[1:]:
        fields.extend((16, v) for v in window['rect'])
        fields.extend([(16, 100), (16, 100), (8, 0), (16, 30), (16, 50), (16, 35), (1, 0)])
    fields.extend([(27, settings['target_nits']), (1, 0)])
    for window in windows:
        fields.extend((17, v) for v in (*settings['maxscl'], settings['average']))
        fields.extend([(4, 0), (10, 0)])
    fields.append((1, 0))
    for window in windows:
        fields.append((1, int('knee' in window)))
        if 'knee' in window:
            fields.extend((12, v) for v in window['knee'])
            fields.append((4, len(window['anchors'])))
            fields.extend((10, v) for v in window['anchors'])
        fields.append((1, 0))
    return registered_sei('b5 00 3c 00 01 04', fields)


def registered_sei(header, fields):
    bits = ''.join(f'{value:0{width}b}' for width, value in fields)
    bits = bits.ljust((len(bits) + 7) // 8 * 8, '0')
    payload = bytes.fromhex(header) + bytes(int(bits[i:i + 8], 2) for i in range(0, len(bits), 8))
    escaped = re.sub(rb'\x00\x00(?=[\x00-\x03])', b'\x00\x00\x03', bytes((4, len(payload))) + payload + b'\x80')
    return b'\x00\x00\x00\x01\x4e\x01' + escaped


def hdr10plus_fixtures(base):
    ffmpeg = [str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-hide_banner', '-loglevel', 'error']
    active = SAMPLE['hdr10plus_active']
    cases = [('hdr10plus-static', hdr10plus_sei(None), base), ('hdr10plus-invalid-knee', hdr10plus_sei(active), base)]
    for count in (1, 2, 3):
        settings = {**active, **SAMPLE['valid_hdr10plus'], 'windows': SAMPLE['extra_hdr_windows'][:count - 1]}
        cases.append((f'hdr10plus-{count}w', hdr10plus_sei(settings), base))
    vivid = registered_sei('26 00 04 00 05', [(8, 1), *[(12, n) for n in SAMPLE['vivid_stats']], (1, 0), (1, 0)])
    cases.extend([('vivid-pq', vivid, base), ('vivid-hlg', vivid, base.with_name('hlg.mkv'))])
    steps = SAMPLE['scene_signal_maxscl']
    sequence = [hdr10plus_sei({**active, 'maxscl': [v] * 3}) for v in steps]
    cases.append(('hdr10plus-sequence', sequence, base))
    for name, prefix, source in cases:
        annex = subprocess.check_output(ffmpeg + ['-i', str(source), '-c', 'copy', '-bsf:v', 'hevc_mp4toannexb',
                                                  '-f', 'hevc', '-'], timeout=15)
        stream, media = OUT / (name + '.hevc'), OUT / (name + '.mkv')
        nals = [n for n in re.split(rb'\x00\x00\x00?\x01', annex) if n]
        first_slices = {nal for nal in nals if len(nal) > 2 and ((nal[0] >> 1) & 63) < 32 and nal[2] & 128}
        assert sum(nal in first_slices for nal in nals) == 24
        # 每个场景有一个完整的 GOP，同一实例顺序播放，检验跨场景的小幅变化抑制。
        prefixes = prefix if isinstance(prefix, list) else [prefix]
        stream.write_bytes(b''.join((sei if nal in first_slices else b'') + b'\x00\x00\x00\x01' + nal
                                    for sei in prefixes for nal in nals))
        subprocess.run(ffmpeg + ['-y', '-f', 'hevc', '-i', str(stream), '-c', 'copy',
                                 '-bsf:v', 'setts=pts=N/(24*TB):dts=N/(24*TB):duration=1/(24*TB)', str(media)],
                       check=True, timeout=20)
        data = subprocess.run(ffmpeg + ['-loglevel', 'info', '-i', str(media), '-vf', 'showinfo',
                              '-frames:v', '1', '-f', 'null', '-'], capture_output=True, check=True, timeout=15)
        assert (b'CUVA' if name.startswith('vivid') else b'SMPTE2094-40') in data.stderr, data.stderr
        if name.startswith('hdr10plus') and name != 'hdr10plus-static':
            assert re.search(rb'targeted_system_display_maximum_luminance:\s+400\.0000,', data.stderr), name
        yield media


def wait_for_output(p, path, mode, gammas):
    deadline = time.monotonic() + 8
    while True:
        state = p.get('user-data/color-target') or {}
        target = p.get('video-target-params') or {}
        # 状态可能仍来自打开视频前的空闲窗口，必须等脚本和真实输出均已完成协商。
        if (state.get('mode') == mode and target.get('gamma') in gammas
                and (state.get('actual_target') or {}).get('gamma') == target['gamma']):
            return state
        assert time.monotonic() < deadline, (path.stem, state, target)
        p.command('frame-step')
        time.sleep(.08)


def read_tiles(frame, backend, floating):
    assert frame.meta['format'] == (10 if floating else 24), frame.meta
    if backend == 'd3d11':
        assert frame.meta['color_space'] == (1 if floating else 0), frame.meta
    rgb = [frame.pixel((i % 4) * 64 + 32, (i // 4) * 64 + 32)[:3] for i in range(16)]
    return rgb if floating else [[round(value * 1023) for value in pixel] for pixel in rgb]


def read_desktop_sdr(p, probe, path, backend):
    state = wait_for_output(p, path, 'sdr', ('srgb',))
    assert state['pipeline'] == 'hq' and state['hdr_active'] and state['status'] == '可用', state
    assert not state['manual'] and state['requested'] == 'auto', state
    frame = probe.read(p)
    if backend == 'd3d11':
        assert frame.meta['hdr_metadata'] == {'type': 0}, frame.meta
    return dict(rgb=read_tiles(frame, backend, False), reason=state['reason'], settings=state['actual_settings'])


def measure(backend, path, executable, display):
    reader = 'gpu-readback.py' if backend == 'd3d11' else 'gpu-readback-vulkan.py'
    create_player = runpy.run_path(str(ROOT / 'tools' / reader))['create_player']
    config = ['--load-scripts=no', '--config-dir=' + str(OUT)]
    if 'mapping_nits' in display:
        # 让 ~~ 指向独立配置，验证手动映射偏好恢复，避免 --no-config 忽略配置目录。
        directory = OUT / 'mapping-override'
        (directory / 'files').mkdir(parents=True, exist_ok=True)
        (directory / 'files/color-pipeline-preferences.json').write_text(json.dumps({
            'pipeline': 'hq', 'custom': {'sdr_white': display['mapping_nits']}}), encoding='utf-8')
        config = ['--load-scripts=no', '--config-dir=' + str(directory)]
    # 便携版的默认缓存路径独立于 --config-dir，读回样本使用自己的着色器和 ICC 缓存。
    config += ['--gpu-shader-cache-dir=' + str(OUT / 'cache'), '--icc-cache-dir=' + str(OUT / 'icc-cache')]
    p, probe = create_player([*config, '--load-auto-profiles=no',
        '--include=' + str(ROOT / 'portable_config/profiles.conf'), '--vo=gpu-next', '--gpu-api=' + backend,
        '--hwdec=no', '--ao=null', '--pause=yes', '--geometry=256x256', '--osd-level=0', '--osc=no',
        '--script=' + str(ROOT / 'portable_config/scripts/color-target.lua'),
        '--script-opts=color-target-pipeline=hq'], f'hq-3fp-output-{backend}-{display["mode"]}-{path.stem}',
        executable=executable, idle=True)
    try:
        p.command('set_property', 'user-data/display-info', {'uid': 'fate-output',
            'hdr-status': 'on' if display['hdr'] else 'unsupported', 'hdr-supported': display['hdr'],
            'bit-depth': 10 if display['hdr'] else 8, 'max-luminance': display['peak_nits']})
        p.command('set_property', 'user-data/display-color', {'mode': display['mode'], 'identity': 'fate-output',
                                                            'sdr_white_nits': display['white_nits']})
        reply = p.command('loadfile', str(path), 'replace')
        assert reply['error'] == 'success', reply
        p.wait_video()
        acm = display['mode'] == 'wcg'
        floating = acm or display['hdr']
        desktop_sdr = display['hdr'] and path.stem in SAMPLE['hdr_desktop_sdr_sources']
        if desktop_sdr:
            # HDR 桌面自动走 SDR 窗口。显式选择 HDR 验证原有 FP16 参考，不启用反向色调映射。
            auto = read_desktop_sdr(p, probe, path, backend)
            reply = p.command('script-message', 'color-select', 'hdr')
            assert reply['error'] == 'success', reply
        mode = 'sdr-acm' if acm else 'hdr-scrgb' if display['hdr'] else 'sdr'
        state = wait_for_output(p, path, mode, ('scrgb',) if floating else ('srgb', 'bt.1886'))
        frame = probe.read(p)
        depth = 16 if floating else 10
        rgb = read_tiles(frame, backend, floating)
        result = dict(depth=depth, rgb=rgb, state=state, source=p.get('video-params'),
                      metadata=frame.meta.get('hdr_metadata'))
        if desktop_sdr:
            assert state['manual'] and state['requested'] == 'hdr' and state['hdr_active'], state
            assert state['actual_settings']['inverse-tone-mapping'] is False, state
            reply = p.command('script-message', 'color-select', 'auto')
            assert reply['error'] == 'success', reply
            result['desktop_sdr'] = [auto, read_desktop_sdr(p, probe, path, backend)]
        if path.stem == 'hdr10plus-sequence':
            signals, calls, peaks = [], [], []
            for i, maxscl in enumerate(SAMPLE['scene_signal_maxscl']):
                deadline = time.monotonic() + 8
                p.command('set_property', 'pause', False)
                while (p.get('time-pos') or 0) < i + .45:
                    assert time.monotonic() < deadline, (path, i)
                    time.sleep(.02)
                p.command('set_property', 'pause', True)
                if not display['hdr']:
                    # HDR10+ 的 MaxSCL 单位为 0.1 nit。状态页应该跟随原始场景变化，
                    # 即使 HDR 交换链对小幅信令变化做了抑制，也不能丢掉这次 SDR 更新。
                    while True:
                        target = p.get('video-target-params') or {}
                        current = p.get('user-data/color-target') or {}
                        reported = current.get('actual_target') or {}
                        if all(node.get('hq-peak-origin') == 'hdr10plus' and
                               abs(node.get('hq-source-peak', 0) - maxscl / 10) < .001
                               for node in (target, reported)):
                            break
                        assert time.monotonic() < deadline, (i, target, reported)
                        time.sleep(.01)
                    assert current['actual_settings'] == state['actual_settings']
                    assert current['reference_control'] == state['reference_control']
                    peaks.append(round(reported['hq-source-peak'], 3))
                    continue
                meta = probe.read(p).meta
                signals.append(meta['hdr_metadata'])
                calls.append(meta['hdr_metadata_calls'])
            if display['hdr']:
                result['scene_signals'] = signals
                result['scene_call_offsets'] = [count - calls[0] for count in calls]
            else:
                result['reported_scene_peaks'] = peaks
        if acm and path.stem == 'rec709-12':
            result['gray_steps'] = [frame.pixel(i * 64 + 32, 8)[:3] for i in range(4)]
    finally:
        p.close()
        probe.close()
    result['3fp_shader'] = 'vanta_3fp_convert' in p.log.read_text(encoding='utf-8')
    return result


def measure_with_retry(backend, path, executable, display, attempts=3):
    """只重试播放器未完成渲染器初始化，避免把确定性的像素错误掩盖掉。"""
    for attempt in range(1, attempts + 1):
        try:
            return measure(backend, path, executable, display)
        except RuntimeError as error:
            if str(error) != '视频没有开始播放' or attempt == attempts:
                raise
            print(f'{backend} {display["mode"]} {path.stem} 初始化超时，第 {attempt} 次重试', flush=True)
            time.sleep(1)


def linear_srgb(code):
    value = code / 1023
    return value / 12.92 if value <= .04045 else ((value + .055) / 1.055) ** 2.4


def linear_reference(codes, white=80):
    return {'depth': 16, 'rgb': [[linear_srgb(code) * white / 80 for code in pixel] for pixel in codes]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=lambda path: Path(path).resolve(), default=ROOT / 'mpv.exe')
    parser.add_argument('--routes', nargs='+', choices=('sdr', 'hdr', 'acm'),
                        default=['sdr', 'hdr', 'acm'], help='只验证指定输出路线，默认全部')
    parser.add_argument('--names', nargs='+', help='只验证指定样本，默认全部')
    parser.add_argument('--backend', choices=('d3d11', 'vulkan'), help='仅验证指定输出后端，默认两个后端都验证')
    args = parser.parse_args()
    routes = set(args.routes)
    names = set(args.names or ())
    reference = json.loads((ROOT / 'tools/fate/ref/hq-3fp-output').read_text(encoding='utf-8'))
    static_sample = STATIC_HDR['SAMPLE']
    default_mapping = static_sample['default_sdr_mapping_nits']
    reference_mapping = static_sample['reference_sdr_mapping_nits']
    mapping_overrides = {}
    sdr = {path.stem: path for path in sdr_fixtures()}
    all_media = {**sdr, **{path.stem: path for path in STATIC_HDR['fixtures']()}}
    tests = [('sdr', name, path) for name, path in sdr.items()]
    tests.extend(('hdr', name, all_media[name]) for name in SAMPLE['hdr_direct_sources'])
    dynamic = {path.stem: path for path in hdr10plus_fixtures(all_media['pq-cll-97'])}
    tests.append(('sdr', 'hdr10plus-static', dynamic['hdr10plus-static']))
    hdr_sdr_ref = json.loads((ROOT / 'tools/fate/ref/hq-3fp-static-hdr').read_text(encoding='utf-8'))
    reference['acm'] = dict(reference['acm_wide'])
    for name in ('rec709-10', 'rec709-12', 'hdr10plus-static'):
        reference['acm'][name] = linear_reference(reference['sdr'][name]['rgb'])
    for name in ('pq-cll-97', 'hlg'):
        reference['acm'][name] = linear_reference(hdr_sdr_ref[f'mapping-{default_mapping}-{name}'])
    # SDR ACM 按显示最大白归一化，接口回报 120 不放大 scRGB 输出。
    reference['acm']['rec709-10-white120'] = linear_reference(reference['sdr']['rec709-10']['rgb'])
    # 手动覆盖沿用原版 3FP 固定参考，输出端仍按显示最大白归一化。
    override = SAMPLE['acm_mapping_nits']
    reference['acm']['pq-manual'] = linear_reference(hdr_sdr_ref[f'system-white-{override}'],
                                                    SAMPLE['acm_display']['white_nits'])
    mapping_overrides[('acm', 'pq-manual')] = override
    reference['acm']['pq-manual80'] = linear_reference(
        hdr_sdr_ref['pq-cll-97'], SAMPLE['acm_display']['white_nits'])
    mapping_overrides[('acm', 'pq-manual80')] = reference_mapping
    # 另一台 SDR ACM 设备的接口回报不参与原生 3FP 的默认映射或输出标定。
    reference['acm']['pq-report120'] = reference['acm']['pq-cll-97']
    acm_media = {**all_media, **dynamic, 'rec709-10-white120': sdr['rec709-10'],
                 'pq-manual': all_media['pq-cll-97'], 'pq-manual80': all_media['pq-cll-97'],
                 'pq-report120': all_media['pq-cll-97']}
    tests.extend(('acm', name, acm_media[name]) for name in reference['acm'])
    dynamic_ref = json.loads((ROOT / 'tools/fate/ref/hq-3fp-dynamic').read_text(encoding='utf-8'))
    for name, ref in dynamic_ref.items():
        reference['sdr'][name] = {'depth': 10, 'rgb': ref['sdr_codes']}
        reference['acm'][name] = linear_reference(ref['sdr_codes'])
        reference['hdr'][name] = {'depth': 16, 'rgb': reference['hdr'][ref['hdr_base']]['rgb'],
                                  'd3d11_metadata': ref['hdr_metadata']}
        tests.extend((route, name, dynamic[name]) for route in ('sdr', 'acm', 'hdr'))
        mapping_overrides[('sdr', name)] = reference_mapping
        mapping_overrides[('acm', name)] = reference_mapping
    results = {}
    backends = (args.backend,) if args.backend else ('d3d11', 'vulkan')
    for backend in backends:
        for route, name, path in tests:
            if route not in routes:
                continue
            if names and name not in names:
                continue
            label = f'{backend} {route} {name}'
            expected = reference[route][name]
            display = SAMPLE[f'{route}_display']
            if name.endswith('-white120'):
                display = {**display, 'white_nits': 120}
            if (route, name) in mapping_overrides:
                display = {**display, 'mapping_nits': mapping_overrides[(route, name)]}
            if name == 'pq-report120':
                display = {**display, 'white_nits': SAMPLE['acm_report_nits']}
            print(label, flush=True)
            actual = measure_with_retry(backend, path, args.mpv, display)
            assert actual['depth'] == expected['depth'], (label, actual)
            if backend == 'd3d11' and route != 'sdr':
                assert actual['metadata'] == expected.get('d3d11_metadata', {'type': 0}), (label, actual['metadata'])
            if route == 'hdr':
                assert actual['state']['actual_settings']['target-peak'] == 1000, actual['state']
            if route == 'hdr' and name in SAMPLE['hdr_desktop_sdr_sources']:
                desktop = reference['hdr_desktop_sdr']
                for step, window in zip(('auto', 'return'), actual['desktop_sdr'], strict=True):
                    assert desktop['settings'].items() <= window['settings'].items(), (label, step, window)
                    if 'reason' in desktop[name]:
                        assert window['reason'] == desktop[name]['reason'], (label, step, window)
                    delta = max(abs(x - y) for a, b in zip(window['rgb'], desktop[name]['rgb'], strict=True)
                                for x, y in zip(a, b, strict=True))
                    assert delta <= SAMPLE['max_code_error'], (label, step, delta, window)
                    window['max_error'] = delta
            if route == 'acm' and name in SAMPLE['acm_wide_sources']:
                assert any(c < 0 or c > 1 for p in actual['rgb'] for c in p), (label, actual['rgb'])
            if 'gray_steps' in actual:
                for component in zip(*actual['gray_steps'], strict=True):
                    assert len(set(component)) == reference['rec709_12bit_distinct_gray_steps'], (label, component)
                    assert list(component) == sorted(component), (label, component)
            pairs = [(x, y) for a, b in zip(actual['rgb'], expected['rgb'], strict=True)
                     for x, y in zip(a, b, strict=True)]
            limits = [SAMPLE['max_code_error'] if route == 'sdr' else
                      SAMPLE['fp16_absolute_error'] + SAMPLE['fp16_relative_error'] * abs(value)
                      for _, value in pairs]
            failures = [(x, y, limit) for (x, y), limit in zip(pairs, limits, strict=True)
                        if abs(x - y) > limit]
            results[label] = dict(max_error=max(abs(x - y) for x, y in pairs), failures=failures, **actual)
    if not names or 'hdr10plus-sequence' in names:
        for backend in backends:
            for route in ('sdr', 'acm'):
                if route not in routes:
                    continue
                report = measure(backend, dynamic['hdr10plus-sequence'], args.mpv, SAMPLE[f'{route}_display'])
                assert report['reported_scene_peaks'] == [v / 10 for v in SAMPLE['scene_signal_maxscl']]
                results[f'{backend} {route} scene-report'] = dict(failures=[], **report)
    if 'hdr' in routes and 'd3d11' in backends:
        sequence = measure('d3d11', dynamic['hdr10plus-sequence'], args.mpv, SAMPLE['hdr_display'])
        expected_cll = reference['scene_signal_cll']
        assert [h['max_cll'] for h in sequence['scene_signals']] == expected_cll, sequence['scene_signals']
        assert sequence['scene_call_offsets'] == reference['scene_call_offsets'], sequence['scene_call_offsets']
        assert all(h['mastering_max'] == 1000 and h['max_fall'] == 200 for h in sequence['scene_signals'])
        results['d3d11 hdr scene-signaling'] = dict(failures=[], **sequence)
    name_out = f'actual-{args.backend}.json' if args.backend else 'actual.json'
    (OUT / name_out).write_text(json.dumps(results, ensure_ascii=False, indent=2) + '\n',
                                    encoding='utf-8', newline='\n')
    for label, result in results.items():
        assert not result['failures'], (label, result['failures'])
        print(label + ' PASS')


if __name__ == '__main__':
    main()
