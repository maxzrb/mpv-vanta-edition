"""在同一帧上检查 HQ 杜比映射白、实际线性亮度与 SDR 输出白点的分离。"""
import argparse
from contextlib import contextmanager
import hashlib
import json
from pathlib import Path
import runpy
import shutil
import struct
import sys
import tempfile
import time

import numpy as np

from run_hidden import ensure_hidden_desktop

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
MEDIA = FATE / 'samples/cb1-area.mkv'
CAPTURE = runpy.run_path(str(ROOT / 'tools/test-cb1-fidelity-fate.py'))['capture']
SAMPLING = runpy.run_path(str(ROOT / 'tools/test-d3d11va-sampling-fate.py'))
POINTS = [(x, 90) for x in range(8, 320, 16)]


def sequence(player, probe, command, acm, guard, sample):
    # 采集 19 条灰阶的中心，避开下半部色块、缩放边界和上下留边。
    command('set_property', 'cb1-stability', guard)
    command('loadfile', str(FATE / 'samples' / (sample + '.mkv')))
    player.wait_video()
    end = time.monotonic() + 10
    while True:
        state = player.get('user-data/color-target') or {}
        if (state.get('signal') == 'dv' and state.get('mode') == ('sdr-acm' if acm else 'sdr')
                and (state.get('reference_control') or {}).get('value') == 200
                and player.get('time-pos') == 0 and player.get('pause') and not player.get('seeking')):
            break
        assert time.monotonic() < end, state
        time.sleep(.01)
    assert player.get('video-params/colormatrix') == 'dolbyvision'
    assert not player.get('video-target-params/cb1-mapping')
    assert player.get('hdr-compute-peak') in (False, 'no')
    # 显式白位消息即使在 osd-level=0 下也会显示。清掉提示后仍对照整幅交换链。
    command('show-text', '', '0')
    count, rate = (78, 24000 / 1001) if sample == 'cb1-ramp' else (64, 24)
    output, hashes, cuts = [], {}, {}
    for i in range(1, count):
        frame = SAMPLING['step'](player, probe, i, rate)
        assert player.get('video-target-params/dovi-stability') == ('hq' if guard else None), (sample, i)
        assert not player.get('video-target-params/cb1-mapping')
        assert frame.meta['format'] == (10 if acm else 24)
        pixels = SAMPLING['frame_pixels'](frame)
        hashes[i] = hashlib.sha256(pixels).digest()
        if sample != 'cb1-ramp':
            continue
        if i in (1, 76):
            cuts[i] = pixels
        w, h = frame.meta['width'], frame.meta['height']
        values = np.array([frame.pixel(int(x * w / 638), h // 3)[:3] for x in range(30, 623, 32)])
        if acm:
            values = np.where(values <= .0031308, values * 12.92,
                              1.055 * np.maximum(values, 0) ** (1/2.4) - .055)
        assert np.isfinite(values).all()
        output.append(float(values.mean() * 255))
    return output, hashes, cuts


def reference(work, executable, white):
    # 用独立的 CB1 RPU 重建路径输送相同的 L1 和灰阶，按显示伽马还原归一化线性值。
    # 无调色、无底色补偿。两个引擎的色域映射可能不同，只核对中性轴。
    gamma = 2.4 if white == 100 else 2.2
    with tempfile.TemporaryDirectory(dir=work) as folder:
        pts, frames = CAPTURE(executable, 'sdr', MEDIA, Path(folder), 0, 1, 'no', 320, 192, extra=[
            '--cb1-stability=no', '--target-contrast=inf', '--target-trc=gamma' + str(gamma),
            f'--target-peak={white}', f'--hdr-reference-white={white}',
            '--libplacebo-opts=lut3d_size_I=96,lut3d_size_C=64,lut3d_size_h=256'])
    assert pts == [0]
    return np.array([struct.unpack_from('<3H', frames[0], (320 * y + x) * 6) for x, y in POINTS])


@contextmanager
def session(args, work, backend, acm, cb1=None, black=-1):
    reader = 'gpu-readback-vulkan.py' if backend == 'vulkan' else 'gpu-readback.py'
    create = runpy.run_path(str(ROOT / 'tools' / reader))['create_player']
    name = backend + (f'-cb1-{cb1}' if cb1 else '')
    if acm or not cb1:
        name += '-acm' if acm else '-sdr'
    directory = work / name
    (directory / 'files').mkdir(parents=True)
    (directory / 'script-modules').mkdir()
    shutil.copyfile(ROOT / 'portable_config/script-modules/safe-file.lua',
                    directory / 'script-modules/safe-file.lua')
    config = directory / 'files/color-pipeline-preferences.json'
    preferences = {'pipeline': 'hq', 'custom': {'sdr_white': 100, 'hdr-compute-peak': 'auto'}}
    extra = []
    if args.managed:
        preferences['custom']['dither-depth'] = 'no'
        if black > 0:
            preferences['pipeline'] = 'cb1'
        else:
            preferences['custom']['dvmap'] = 'cb1'
        preferences['cb1'] = {'output': 'sdr', 'white': cb1, 'black': black}
    if args.profile5 or args.external or args.seek_history:
        # 即使用户上次选择静态映射，P5 仍需要保留杜比重建。
        if args.profile5:
            config.with_name('dv-map-preferences.json').write_text('{"mode":"static"}', encoding='utf-8')
        elif args.external:
            extra += ['--geometry=960x540', '--no-ytdl', '--input-media-keys=no', '--focus-on=never']
        if args.seek_history:
            preferences['custom']['dither-depth'] = 'no'
        extra.append('--script=' + str(ROOT / 'portable_config/scripts/dv-map.lua'))
        preferences['custom']['sdr_white'] = 200
        if cb1:
            preferences['custom']['dvmap'] = 'cb1'
            preferences['cb1'] = {'output': 'sdr', 'white': cb1}
    config.write_text(json.dumps(preferences), encoding='utf-8')
    player, probe = create(['--config-dir=' + str(directory), '--load-scripts=no', '--load-auto-profiles=no',
        '--include=' + str(ROOT / 'portable_config/profiles.conf'), '--vo=gpu-next', '--gpu-api=' + backend,
        '--hwdec=' + args.hwdec, '--no-audio', '--no-sub', '--pause', '--no-border', '--geometry=320x192',
        '--osd-level=0', '--no-osc', '--gpu-shader-cache-dir=' + str(work / 'cache'),
        '--script=' + str(ROOT / 'portable_config/scripts/color-target.lua'), *extra], 'hq-dovi-' + name,
        executable=args.mpv, idle=True)
    try:
        def command(*params):
            reply = player.command(*params)
            assert reply['error'] == 'success', reply

        command('set_property', 'user-data/display-info', {'uid': 'dv', 'hdr-status': 'off',
                'hdr-supported': False, 'bit-depth': 10, 'max-luminance': 270})
        command('set_property', 'user-data/display-color', {'mode': 'wcg' if acm else 'sdr',
                'identity': 'dv', 'sdr_white_nits': 120, 'bits': 10})
        yield name, player, probe, command
    finally:
        probe.close()
        player.close()


def seek_history(args, work, backend, acm, white):
    # 同底图上的三次 L1 跃迁分别从前两帧进入。定位到下一帧时应丢弃刚才的保护历史。
    rate = 24000 / 1001
    stream = 'cb1' if white else 'hq'
    with session(args, work, backend, acm, white) as (name, player, probe, command):
        command('loadfile', str(FATE / 'samples/cb1-ramp.mkv'))
        player.wait_video()
        deadline = time.monotonic() + 10
        while True:
            target = player.get('video-target-params') or {}
            ctrl = player.get('user-data/color-target/reference_control') or {}
            if (target.get('dovi-stability') == stream and ctrl.get('value') == (white or 200)
                    and player.get('pause') and not player.get('seeking')):
                break
            assert time.monotonic() < deadline, (name, target, ctrl)
            time.sleep(.01)
        command('show-text', '', '0')

        def timestamp(index):
            # 该样本以毫秒封装，正半毫秒向上取整。用整数运算避免第 12、36、60 帧少一毫秒。
            return (index * 1001 + 12) // 24 / 1000

        def seek(index):
            position = timestamp(index)
            command('seek', position, 'absolute+exact')
            end = time.monotonic() + 10
            while player.get('seeking') or player.get('time-pos') != position or not player.get('pause'):
                assert time.monotonic() < end, (name, index, position, player.get('time-pos'))
                time.sleep(.01)
            player.get('vo-passes')

        def check(frame, index, guard):
            assert player.get('time-pos') == timestamp(index) and player.get('pause')
            assert player.get('hwdec-current') == args.hwdec
            assert player.get('video-target-params/dovi-stability') == (stream if guard else None)
            assert player.get('video-target-params/cb1-mapping') == ('sdr' if white else None)
            assert frame.meta['format'] == (10 if acm else 24)
            return hashlib.sha256(SAMPLING['frame_pixels'](frame)).hexdigest()

        def step(index, guard):
            return check(SAMPLING['step'](player, probe, index, rate), index, guard)

        def toggle(index, enabled):
            # 暂停时只切换保护，取下一次呈现。若已无相邻画面证据，重开不能带回旧曲线。
            player.get('vo-passes')
            probe.counter += 1
            probe.script.exports_sync.arm(probe.counter)
            command('set_property', 'cb1-stability', enabled)
            meta, data = probe.results.get(timeout=10)
            assert not meta.get('error') and meta['capture'] == probe.counter, meta
            return check(SAMPLING['READER']['Frame'](meta, data), index, enabled)

        result = {}
        for i in (20, 35, 48):
            command('set_property', 'cb1-stability', False)
            seek(i - 2)
            raw = {j: step(j, False) for j in range(i - 1, i + 3)}
            assert raw[i] != raw[i-1], (name, i, '未观察到基线跃迁')
            command('set_property', 'cb1-stability', True)
            seek(i - 2)
            before, held = step(i - 1, True), step(i, True)
            assert before == raw[i-1] == held, (name, i, '首次进入')
            seek(i + 1)
            jumped = step(i + 2, True)
            assert jumped == raw[i+2], (name, i, '定位后继承了之前的保护')
            seek(i - 2)
            assert step(i - 1, True) == before and step(i, True) == held, (name, i, '回看')
            off, on = toggle(i, False), toggle(i, True)
            assert off == on == raw[i], (name, i, '暂停切换残留')
            result[i] = dict(before=before, held=held, jumped=jumped, raw=raw, off=off, on=on)
        count = len(result)
        print(f'{name} transitions={count} seek-reset={count} replay={count} paused-off-on={count}', flush=True)
        return name, result


def read_output(args, work, backend, acm):
    results = {}
    with session(args, work, backend, acm) as (name, player, probe, command):
        command('loadfile', str(MEDIA))
        player.wait_video()
        for white in (100, 200, 100):
            command('script-message', 'reference-white-set', str(white))
            end = time.monotonic() + 8
            while True:
                state = player.get('user-data/color-target') or {}
                target = player.get('video-target-params') or {}
                if (state.get('signal') == 'dv' and state.get('mode') == ('sdr-acm' if acm else 'sdr')
                        and (state.get('reference_control') or {}).get('value') == white
                        and target.get('gamma') == ('scrgb' if acm else 'srgb')):
                    break
                assert time.monotonic() < end, (name, white, state.get('reference_control'), target)
                time.sleep(.02)
            # 前两帧像素和 RPU 相同。每个档位从零点单步一次，不能连续播放跨到下一组 L1。
            command('seek', 0, 'absolute+exact')
            while player.get('seeking') or player.get('time-pos') != 0 or not player.get('pause'):
                assert time.monotonic() < end, (name, white, player.get('time-pos'))
                time.sleep(.01)
            assert player.get('video-params/colormatrix') == 'dolbyvision'
            assert not target.get('cb1-mapping') and not state.get('cb1_target')
            assert player.get('hdr-reference-white') == (80 if acm else 120)
            command('show-text', '', '0')
            frame = SAMPLING['step'](player, probe, 1, 24)
            if args.hwdec != 'no':
                assert player.get('hwdec-current') == args.hwdec
            assert (frame.meta['width'], frame.meta['height']) == (320, 192), frame.meta
            assert frame.meta['format'] == (10 if acm else 24), frame.meta
            rgb = np.array([frame.pixel(x, y)[:3] for x, y in POINTS])
            if not acm:
                rgb = np.where(rgb <= .04045, rgb / 12.92, ((rgb + .055) / 1.055) ** 2.4)
            assert np.isfinite(rgb).all()
            if white in results:
                assert np.array_equal(rgb, results[white]), '还原映射白时同一帧发生漂移'
            results[white] = rgb
        command('script-message', 'reference-white-set', '200')
        raw, free, free_cuts = sequence(player, probe, command, acm, False, 'cb1-ramp')
        ramp, protected, guarded_cuts = sequence(player, probe, command, acm, True, 'cb1-ramp')
        transitions = (20, 35, 48)
        timing = dict(raw=raw, ramp=ramp, jump=float(np.max(abs(np.diff(ramp[:75])))),
                      raw_jump=float(np.max(abs(np.diff(raw[:75])))),
                      changes=sum(free[i] != free[i-1] for i in transitions),
                      fixed=sum(protected[i] == protected[i-1] for i in transitions),
                      cuts=sum(protected[i] == free[i] for i in (1, 76)),
                      outside=all(protected[i] == free[i] for i in [*range(1, 20), 76, 77]),
                      different=[i for i in free if protected[i] != free[i]],
                      cut_pixels={i: SAMPLING['compare'](free_cuts[i], guarded_cuts[i]) for i in (1, 76)})
        # 额外验证正常渐变、色度切镜和 CM4。只在其中一个输出档做两套完整逐帧比对。
        if not acm:
            for sample in ('cb1-fidelity', 'cb1-cm4'):
                _, unguarded, _ = sequence(player, probe, command, acm, False, sample)
                _, guarded, _ = sequence(player, probe, command, acm, True, sample)
                assert guarded == unguarded, (name, sample, [i for i in guarded if guarded[i] != unguarded[i]])
    return name, results, timing


def profile5(args, work, backend, acm=False, cb1=None):
    sample = FATE / 'samples/cb1-profile5.mkv'
    assert hashlib.sha256(sample.read_bytes()).hexdigest() == 'b9842f98985fc2cd030622c728dd0ad8aa70b517c7ee877c60b0e90d25d2fe6e'
    guard_route = 'cb1' if cb1 else 'hq'
    with session(args, work, backend, acm, cb1) as (name, player, probe, command):
        def capture(guard):
            command('set_property', 'cb1-stability', guard)
            command('loadfile', str(sample), 'replace')
            player.wait_video()
            deadline = time.monotonic() + 10
            while True:
                target = player.get('video-target-params') or {}
                state = player.get('user-data/color-target') or {}
                if (state.get('signal') == 'dv' and state.get('mode') == ('sdr-acm' if acm else 'sdr')
                        and (state.get('reference_control') or {}).get('value') == (cb1 or 200)
                        and target.get('cb1-mapping') == ('sdr' if cb1 else None)
                        and player.get('time-pos') == 0 and player.get('pause') and not player.get('seeking')):
                    break
                assert time.monotonic() < deadline, (name, state, target)
                time.sleep(.01)
            assert player.get('current-tracks/video/dolby-vision-profile') == 5
            assert player.get('user-data/dv-map/preference') == 'static'
            assert player.get('user-data/dv-map/mode') == 'dynamic'
            for path in ('video-params', 'video-out-params'):
                source = player.get(path)
                assert source['colormatrix'] == 'dolbyvision' and source['colorlevels'] == 'full', source
            command('show-text', '', '0')
            frames = {}
            for i in range(1, 16):
                frame = SAMPLING['step'](player, probe, i, 24)
                assert (frame.meta['width'], frame.meta['height'], frame.meta['format']) == (
                    320, 192, 10 if acm else 24), frame.meta
                assert player.get('hwdec-current') == args.hwdec
                assert player.get('video-target-params/dovi-stability') == (guard_route if guard else None), (name, i)
                assert player.get('video-target-params/cb1-mapping') == ('sdr' if cb1 else None)
                frames[i] = hashlib.sha256(SAMPLING['frame_pixels'](frame)).digest()
                if i == 1:
                    gray = np.array([frame.pixel(x, 48)[:3] for x in range(5, 320, 10)])
                    colors = np.array([frame.pixel(x, 144)[:3] for x in range(48, 288, 32)])
                    assert np.isfinite(gray).all() and np.isfinite(colors).all()
            return frames, gray, colors

        free, gray, colors = capture(False)
        protected, _, _ = capture(True)
        # 亮度码 48～448 低于第一个 L1 峰值。两端按显示黑白裁切，不能要求整段严格递增。
        neutral = bool(np.max(np.ptp(gray, axis=1)) <= .002 and np.all(gray[0] == 0)
                       and np.all(np.diff(gray[4:21], axis=0) > 0))
        # 八块非中性色的参考由 P5 两级矩阵、ST 2084 与 BT.2020 → BT.709 推导。
        # 不比较不同色调曲线的绝对亮度。分别还原线性 RGB，再核对各通道占总量的比例。
        reference = np.loadtxt(FATE / 'ref/profile5-linear.csv', delimiter=',', skiprows=1,
                               usecols=(2, 3, 4), encoding='utf-8')
        if cb1:
            linear = colors ** (2.4 if cb1 == 100 else 2.2)
        elif acm:
            linear = colors
        else:
            linear = np.where(colors <= .04045, colors / 12.92, ((colors + .055) / 1.055) ** 2.4)
        assert np.all(linear.sum(axis=1) > 0)
        ratio_error = float(np.max(abs(linear / linear.sum(axis=1, keepdims=True)
                                       - reference / reference.sum(axis=1, keepdims=True))))
        order = '/'.join(''.join('RGB'[j] for j in rgb.argsort()[::-1]) for rgb in colors)
        changes = sum(free[i] != free[i-1] for i in (4, 8))
        fixed = sum(protected[i] == protected[i-1] for i in (4, 8))
        outside = all(free[i] == protected[i] for i in (1, 2, 3, 12, 13, 14, 15))
        assert free[12] != free[11]
        # 菜单勾选的是持久偏好。P5 禁止静态重建，仍应能取消预存的静态偏好再切回。
        for expected in ('dynamic', 'static'):
            command('script-message-to', 'dv_map', 'toggle')
            deadline = time.monotonic() + 3
            while player.get('user-data/dv-map/preference') != expected:
                assert time.monotonic() < deadline, (name, expected, player.get('user-data/dv-map'))
                time.sleep(.01)
            saved = json.loads((work / name / 'files/dv-map-preferences.json').read_text(encoding='utf-8'))
            assert saved['mode'] == expected
            assert player.get('user-data/dv-map/mode') == 'dynamic'
            assert player.get('video-out-params/colormatrix') == 'dolbyvision'
        print(f'{name} p5=full dynamic=yes preference=static>dynamic>static gray={neutral} rgb={order} ratio={ratio_error < .01} '
              f'changes={changes} fixed={fixed} outside={outside}')
        return name, dict(gray=gray.tolist(), colors=colors.tolist(), channel_order=order, neutral=neutral,
                          ratio_error=ratio_error, changes=changes, fixed=fixed, outside=outside)


def cb1_managed(args, work):
    # 普通 SDR 的显式伽马、ACM 的线性浮点与 HDR 桌面上的 SDR 窗口应表达同一幅图。
    sample = json.loads((FATE / 'samples/cb1-managed.json').read_text(encoding='utf-8'))
    reports = {}

    def decode(encoded):
        return np.where(encoded <= .04045, encoded / 12.92, ((encoded + .055) / 1.055) ** 2.4)

    for white, black in sample['profiles']:
        label = f'{white} black={black}'
        gamma = 2.4 if white == 100 else 2.2
        reference = {}
        route_report = {}
        with session(args, work / label, 'd3d11', False, white, black) as (_, player, probe, command):
            for desktop, system_white in sample['desktops']:
                hdr, acm = desktop == 'hdr', desktop == 'wcg'
                trc = 'scrgb' if acm else 'srgb' if hdr else f'gamma{gamma}'
                command('set_property', 'user-data/display-info', {'uid': 'dv', 'bit-depth': 10,
                        'hdr-status': 'on' if hdr else 'off', 'hdr-supported': hdr, 'max-luminance': 750})
                command('set_property', 'user-data/display-color', {'mode': desktop, 'identity': 'dv',
                        'sdr_white_nits': system_white, 'bits': 10})
                errors, hashes = [], []
                for media, count in sample['inputs']:
                    command('loadfile', str(FATE / 'samples' / media), 'replace')
                    player.wait_video()
                    end = time.monotonic() + 8
                    while True:
                        state = player.get('user-data/color-target') or {}
                        target = player.get('video-target-params') or {}
                        ctrl = state.get('reference_control') or {}
                        if (target.get('cb1-mapping') == 'sdr' and target.get('gamma') == trc
                                and state.get('mode') == ('sdr-acm' if acm else 'sdr')
                                and ctrl.get('cb1') == 'sdr' and ctrl.get('value') == white
                                and state.get('cb1_options', {}).get('black') == black
                                and player.get('time-pos') == 0 and not player.get('seeking')):
                            break
                        assert time.monotonic() < end, (label, desktop, trc, state.get('mode'), ctrl, target)
                        time.sleep(.01)
                    assert state['pipeline'] == ('cb1' if black > 0 else 'hq') and ctrl['kind'] == 'sdr'
                    assert target['primaries'] == 'bt.709' and target.get('dovi-stability') == 'cb1'
                    assert player.get('dither-depth') in ('no', False) and player.get('hwdec-current') == args.hwdec, (
                        player.get('dither-depth'), player.get('hwdec-current'))
                    if acm:
                        assert player.get('hdr-reference-white') == player.get('target-peak') == 80
                    if hdr or acm:
                        assert ctrl['property'] == 'cb1-sdr-white'
                    command('show-text', '', '0')
                    for index in range(1, count + 1):
                        frame = SAMPLING['step'](player, probe, index, 24)
                        meta = frame.meta
                        assert (meta['width'], meta['height']) == (320, 192)
                        assert (meta['format'], meta['color_space']) == ((10, 1) if acm else (24, 0)), meta
                        assert player.get('video-target-params/cb1-mapping') == 'sdr'
                        pixels = SAMPLING['frame_pixels'](frame)
                        digest = hashlib.sha256(pixels).hexdigest()
                        hashes.append(digest)
                        key = (media, index)
                        if acm:
                            linear = pixels.view('<f2')[:, :, :3].astype(float)
                        else:
                            codes = pixels.view('<u4') >> np.array([0, 10, 20], dtype='u4')
                            rgb = (codes & 1023) / 1023
                            if hdr:
                                linear = decode(rgb)
                            elif key in reference:
                                assert digest == reference[key][0], (label, desktop, key)
                                continue
                            else:
                                reference[key] = (digest, rgb)
                                continue
                        # 整数输出按半码反推。FP16 按当前亮度的相邻可表示值覆盖截断或舍入。
                        # 将两端的误差区间转回线性光后核对，近黑不能借用高光的绝对容差。
                        original = reference[key][1]
                        low = np.maximum(original - .5 / 1023, 0) ** gamma
                        high = np.minimum(original + .5 / 1023, 1) ** gamma
                        if acm:
                            half = linear.astype('<f2')
                            lower = np.nextafter(half, np.float16(-np.inf)).astype(float)
                            upper = np.nextafter(half, np.float16(np.inf)).astype(float)
                        else:
                            lower, upper = decode(rgb - .5 / 1023), decode(rgb + .5 / 1023)
                        gap = np.maximum(lower - high, low - upper)
                        error = float(np.max(abs(linear - original**gamma)))
                        assert np.max(gap) <= 1e-5, (label, desktop, key, error, float(np.max(gap)))
                        assert np.all(linear[original == 0] <= (.5 / 1023) ** gamma + 1e-6)
                        errors.append(error)
                name = f'{desktop}-{system_white}'
                if acm and 'wcg-80' in route_report:
                    assert hashes == route_report['wcg-80']['sha256'], '系统白位改变不应放大 SDR ACM'
                route_report[name] = dict(max_linear_error=max(errors, default=0), sha256=hashes)
                print(f'{label} {name} trc={trc} frames={len(hashes)} reference=ok', flush=True)
        reports[label] = route_report
    if args.report:
        args.report.write_text(json.dumps(reports, indent=2) + '\n', encoding='utf-8')


def filter_roundtrip(args, work, backend):
    # P8.1 有兼容的 PQ 基层。显式关闭重建后，空滤镜不得重新挂回同一帧的杜比侧数据。
    variants = [('dynamic', ''), ('dynamic-copy', 'lavfi=[null]'),
                ('static', 'format=dolbyvision=no'), ('static-copy', 'format=dolbyvision=no,lavfi=[null]')]
    result = {}
    with session(args, work, backend, False) as (name, player, probe, command):
        for key, filters in variants:
            command('vf', 'set', filters)
            command('loadfile', str(MEDIA), 'replace')
            player.wait_video()
            deadline = time.monotonic() + 10
            while True:
                state = player.get('user-data/color-target') or {}
                if (state.get('mode') == 'sdr' and player.get('hq-3fp-sdr-peak') == 100
                        and player.get('time-pos') == 0 and not player.get('seeking')):
                    break
                assert time.monotonic() < deadline, (key, state)
                time.sleep(.01)
            assert player.get('video-params/colormatrix') == 'dolbyvision'
            assert [f['name'] for f in player.get('vf')] == [s.split('=')[0] for s in filters.split(',') if s]
            command('show-text', '', '0')
            frames = []
            for i in range(1, 5):
                frame = SAMPLING['step'](player, probe, i, 24)
                assert frame.meta['format'] == 24 and player.get('hwdec-current') == 'no'
                target = player.get('video-target-params')
                output = player.get('video-out-params')
                frames.append(dict(matrix=output['colormatrix'], gamma=output['gamma'],
                                   route=target.get('dovi-stability', 'static'),
                                   sha256=hashlib.sha256(SAMPLING['frame_pixels'](frame)).hexdigest()))
            result[key] = frames
        for mode in ('dynamic', 'static'):
            direct, copied = result[mode], result[mode + '-copy']
            assert len({(x['matrix'], x['gamma'], x['route']) for x in direct}) == 1
            print(f"{backend} {mode} {direct[0]['matrix']} {direct[0]['gamma']} {direct[0]['route']} "
                  f"lavfi={copied == direct}", flush=True)
        assert result['dynamic'][0]['sha256'] != result['static'][0]['sha256']
    return result


def rendering_fields(data):
    return {k: v for k, v in data.items() if k.startswith(('cb1-', 'dovi-'))}


def fel_transfer(args, work, files):
    config = ROOT / 'portable_config'
    (work / 'script-modules').mkdir()
    shutil.copyfile(config / 'script-modules/sync-health-core.lua', work / 'script-modules/sync-health-core.lua')
    create = SAMPLING['READER']['create_player']
    for scale in ('bilinear', 'spline36'):
        for case, media in files:
            label, start = case['name'], case['start']
            with media.open('rb') as src:
                assert hashlib.file_digest(src, 'sha256').hexdigest() == case['sha256']
            player, probe = create([
                '--no-config', '--load-scripts=no', '--no-audio', '--no-sub', '--no-osc',
                '--osd-level=0', '--hwdec=d3d11va', '--vo=gpu-next', '--gpu-api=d3d11',
                '--target-colorspace-hint=no', '--target-trc=pq', '--target-prim=bt.2020',
                '--target-peak=1000', '--target-contrast=200000', '--cb1-hdr10=yes',
                '--config-dir=' + str(work), '--script=' + str(config / 'scripts/av-diagnostics.lua'),
                '--script-opts=av_diagnostics-playback_summary=no',
                '--cscale=' + scale, '--no-deband', '--dither-depth=no', '--framedrop=no',
                '--pause', '--focus-on=never', '--geometry=960x540', '--no-border',
                '--msg-level=vo/gpu-next=trace,vo/gpu-next/libplacebo=error'],
                'fel-' + label + '-' + scale, executable=args.mpv, idle=True)
            try:
                def command(*params):
                    reply = player.command(*params)
                    assert reply['error'] == 'success', reply

                command('loadfile', str(media))
                player.wait_video()
                sequences = []
                # 分别重定位到同一组 PTS，切换时不能复用之前的纹理或计时记录。
                for direct in (False, True, False):
                    command('set_property', 'd3d11va-zero-copy', direct)
                    command('seek', start, 'absolute+exact')
                    end = time.monotonic() + 15
                    while player.get('seeking') or abs((player.get('time-pos') or 0) - start) > .001:
                        assert time.monotonic() < end, (label, scale, start)
                        time.sleep(.01)
                    frames = []
                    for i in range(1, 9):
                        frame = SAMPLING['step'](player, probe, i, case['fps_num'] / 1001, start)
                        passes = [p['desc'] for p in player.get('vo-passes')['fresh']]
                        assert player.get('hwdec-current') == 'd3d11va'
                        assert player.get('video-target-params/cb1-mapping') == 'hdr10'
                        assert any('enhancement layer' in p for p in passes), passes
                        assert all(any('FEL ' + k + ' reconstruction' in d for d in passes)
                                   for k in ('luma', 'chroma')), passes
                        suffix = ' [D3D11VA direct]' if direct else ''
                        assert passes[:2] == ['map frame (hwdec)' + suffix, 'map EL (hwdec)' + suffix], passes
                        frames.append((player.get('time-pos'), hashlib.sha256(SAMPLING['frame_pixels'](frame)).digest()))
                    command('script-message-to', 'av_diagnostics', 'open')
                    expected = '已合成 · D3D11VA ' + ('直采' if direct else '复制')
                    end = time.monotonic() + 5
                    while True:
                        rows = player.get('user-data/playback-diagnostics') or []
                        if any(row['title'] == 'FEL 增强层' and row['hint'] == expected for row in rows):
                            break
                        assert time.monotonic() < end, (label, expected, rows)
                        time.sleep(.01)
                    sequences.append(frames)
                assert sequences[0] == sequences[1] == sequences[2], (label, scale, '传输方式改变了像素或时间戳')
                SAMPLING['check_log'](player)
                print(f'{label} {scale} hdr10 paired=24 direct=8 copy=16 identical=True', flush=True)
            finally:
                probe.close()
                player.close()


def external(args, work, backend, acm, cb1, files):
    # 本地片只登记整文件摘要、独立提取的 RPU 和安全取样区间。输出报告不含媒体路径或图像。
    results = {}
    with session(args, work, backend, acm, cb1) as (name, player, probe, command):
        for case, media in files:
            label, start = case['name'], case['start']
            command('loadfile', str(media), 'replace')
            player.wait_video()
            deadline = time.monotonic() + 15
            while True:
                state = player.get('user-data/color-target') or {}
                if (state.get('signal') == 'dv' and state.get('mode') == ('sdr-acm' if acm else 'sdr')
                        and (state.get('reference_control') or {}).get('value') == (cb1 or 200)
                        and player.get('user-data/dv-map/mode') == 'dynamic'):
                    break
                assert time.monotonic() < deadline, (name, label, state)
                time.sleep(.01)
            assert player.get('current-tracks/video/dolby-vision-profile') == case['profile']
            trim = bool(cb1 and any(v != 2048 for v in case['l2_100']))

            def capture(fel=True, trims=True, guard=True):
                command('set_property', 'cb1-stability', guard)
                if cb1:
                    command('set_property', 'cb1-sdr-trims', trims)
                end = time.monotonic() + 15
                if player.get('user-data/dv-map/fel') != fel:
                    command('script-message-to', 'dv_map', 'compose-fel', 'yes' if fel else 'no')
                    while (player.get('user-data/dv-map/fel') != fel or
                           any(item.get('label') == 'dv-base' for item in player.get('vf')) == fel):
                        assert time.monotonic() < end, (name, label, 'fel', fel, player.get('vf'))
                        time.sleep(.01)
                command('show-text', '', '0')
                command('seek', start, 'absolute+exact')
                while player.get('seeking') or abs((player.get('time-pos') or 0) - start) > .001:
                    assert time.monotonic() < end, (name, label, start, player.get('time-pos'))
                    time.sleep(.01)
                rows = []
                for i in range(1, 5):
                    frame = SAMPLING['step'](player, probe, i, case['fps_num'] / 1001, start)
                    assert (frame.meta['width'], frame.meta['height'], frame.meta['format']) == (
                        960, 540, 10 if acm else 24), frame.meta
                    source, out = player.get('video-params'), player.get('video-out-params')
                    target = player.get('video-target-params')
                    passes = [item['desc'] for item in player.get('vo-passes')['fresh']]
                    composed = any('enhancement layer' in s for s in passes)
                    assert player.get('hwdec-current') == args.hwdec
                    assert (source['w'], source['h']) == (3840, 2160)
                    assert source['colorlevels'] == out['colorlevels'] == case['range'], (label, source, out)
                    assert out['colormatrix'] == 'dolbyvision', (label, source, out)
                    assert composed == (case['fel'] and fel), (name, label, fel, passes)
                    assert target.get('cb1-mapping') == ('sdr' if cb1 else None), (name, label, target)
                    expected_trc = 'scrgb' if acm else {100: 'gamma2.4', 200: 'gamma2.2', None: 'srgb'}[cb1]
                    assert target['gamma'] == expected_trc, (name, label, target)
                    if backend == 'd3d11':
                        assert frame.meta['color_space'] == (1 if acm else 0), frame.meta
                    if cb1 and acm:
                        assert player.get('hdr-reference-white') == 80
                        assert player.get('cb1-sdr-white') == cb1
                    assert target.get('dovi-stability') == (('cb1' if cb1 else 'hq') if guard else None), target
                    if cb1:
                        assert target['cb1-rpu-source'] in ('base', 'enhancement'), target
                        assert target['cb1-sdr-l2-applied'] == (trims and trim), (label, target)
                        assert target['cb1-l8-present'] == case['l8'] and not target['cb1-l8-applied'], target
                    # 保护和调色会在同一目标格式内改变。暂停逐帧核对菜单读到的实际状态，
                    # 包括关掉保护时已从核心报告中消失的键，不能沿用上一帧的值。
                    expected = rendering_fields(target)
                    while True:
                        published = player.get('user-data/color-target/actual_target') or {}
                        if published.get('gamma') == target['gamma'] and rendering_fields(published) == expected:
                            break
                        assert time.monotonic() < end, (name, label, i, expected, published)
                        time.sleep(.01)
                    rows.append(dict(pts=player.get('time-pos'), fel=composed, matrix=source['colormatrix'],
                                     output=out['colormatrix'], levels=out['colorlevels'],
                                     target=expected,
                                     sha256=hashlib.sha256(SAMPLING['frame_pixels'](frame)).hexdigest()))
                return rows

            checks = {'normal': capture(), 'unguarded': capture(guard=False)}
            if cb1:
                checks['no_trims'] = capture(trims=False)
            if case['fel']:
                checks['no_fel'] = capture(fel=False)
            checks['restored'] = capture()
            normal = checks['normal']
            assert all([row['pts'] for row in seq] == [row['pts'] for row in normal] for seq in checks.values())
            changed = {k: sum(x['sha256'] != y['sha256'] for x, y in zip(seq, normal)) for k, seq in checks.items()}
            assert not changed['restored'] and not changed['unguarded'], (name, label, changed)
            assert bool(changed.get('no_trims')) == trim, (name, label, changed)
            assert bool(changed.get('no_fel')) == case['fel'], (name, label, changed)
            print(f"{name} {label} range={case['range']} fel={case['fel']} trim={trim} "
                  f"l8={case['l8'] if cb1 else '-'} stable=True restored=True", flush=True)
            results[label] = checks
    return name, results


def fel_packets(args, work, files):
    import subprocess

    # 原片有 B 帧且缺少 DTS，直接录制会被封装器拒收。只在分流测试里按包序重排时间戳。
    # 与被测核心同目录取工具，防止验证新私包时混入在用版本。
    ffmpeg = args.mpv.parent / 'runtimes/ffmpeg/ffmpeg.exe'
    probe = ffmpeg.with_name('ffprobe.exe')
    for case, media in files:
        with media.open('rb') as src:
            assert hashlib.file_digest(src, 'sha256').hexdigest() == case['sha256']
        source = work / (case['name'] + '-source.mkv')
        recorded = work / (case['name'] + '-record.mkv')
        subprocess.run([str(ffmpeg), '-nostdin', '-hide_banner', '-loglevel', 'error',
                        '-i', str(media), '-map', '0:v:0', '-an', '-sn', '-c:v', 'copy',
                        '-bsf:v', 'setts=ts=N*42:duration=42', str(source)],
                       check=True, timeout=45, cwd=work)
        # 录制选中视频的两路原始压缩包，跳过非关键帧的解码不会跳过解复用。
        subprocess.run([str(args.mpv), '--no-config', '--idle=no', '--keep-open=no', '--force-window=no',
                        '--no-load-scripts', '--no-osc', '--no-terminal',
                        '--no-audio', '--no-sub', '--vo=null', '--hwdec=no', '--vd-lavc-threads=2',
                        '--vd-lavc-skipframe=nonkey', '--untimed', '--framedrop=no',
                        '--stream-record=' + str(recorded), str(source)],
                       check=True, timeout=90, cwd=work)
        packets = json.loads(subprocess.check_output([
            str(probe), '-v', 'error', '-select_streams', 'v', '-show_packets', '-show_data_hash', 'sha256',
            '-show_entries', 'packet=stream_index,pts,size,data_hash', '-of', 'json', str(recorded),
        ], timeout=45))['packets']
        tracks = [[], []]
        for packet in packets:
            tracks[packet['stream_index']].append(packet)
        assert tracks[0] and len(tracks[0]) == len(tracks[1])
        for name, track in zip(('BL', 'EL'), tracks):
            digest = hashlib.sha256()
            for i, packet in enumerate(track):
                assert packet['pts'] == i * 42, (case['name'], name, i, packet['pts'])
                digest.update(struct.pack('>qI', packet['pts'], int(packet['size'])))
                digest.update(bytes.fromhex(packet['data_hash'].removeprefix('SHA256:')))
            print(f"{case['name']} {name} packets={len(track)} sha256={digest.hexdigest()}")


def fel_planes(args, work, files):
    import subprocess
    player_cls = SAMPLING['READER']['Player']
    shader = FATE / 'samples' / ('fel-stages.glsl' if args.fel_stages else 'fel-planes.glsl')
    for case, media in files:
        with media.open('rb') as src:
            assert hashlib.file_digest(src, 'sha256').hexdigest() == case['sha256']
        label = case['name']
        options = ['--no-config', '--load-scripts=no', '--no-osc', '--no-audio', '--no-sub',
                   '--osd-level=0', '--pause', '--no-border', '--focus-on=never',
                   '--hwdec=' + args.hwdec, '--vo=gpu-next', '--gpu-api=d3d11',
                   '--fullscreen', '--cscale=spline36', '--target-colorspace-hint=no', '--target-prim=bt.709',
                   '--target-trc=gamma2.2', '--target-peak=200', '--target-contrast=2000',
                   '--hdr-reference-white=200', '--no-deband', '--dither-depth=no',
                   '--screenshot-format=png', '--screenshot-high-bit-depth=yes',
                   '--screenshot-png-compression=0', '--glsl-shader=' + str(shader)]
        if args.fel_stages:
            options += ['--dscale=catmull_rom', '--linear-downscaling=yes', '--dscale-antiring=0.5',
                        '--correct-downscaling=yes']
        mode = '--cb1-tone-map=sdr' if args.yao_planes else '--cb1-sdr=yes'
        p = player_cls([*options, mode, *args.stage_option, str(media)], str(work / label), executable=args.mpv, cwd=work)
        try:
            p.wait_video()
            # 定位后先推进三帧，避开跳转时的解码器预滚与首帧回退。
            for frame in (125, 240, 445):
                start = (frame - 3) * 1001 / 24000
                assert p.command('seek', start, 'absolute+exact')['error'] == 'success'
                deadline = time.monotonic() + 15
                # seek 入队与执行分开。先核对位置，再确认重启已完成，避免把预报位置当成已呈现帧。
                while abs((p.get('time-pos') or 0) - start) > .001 or p.get('seeking'):
                    assert time.monotonic() < deadline, (label, start, p.get('time-pos'))
                    time.sleep(.01)
                for next_frame in range(frame - 2, frame + 1):
                    assert p.command('frame-step')['error'] == 'success'
                    while (not p.get('pause') or p.get('seeking') or
                           abs(p.get('time-pos') - next_frame * 1001 / 24000) > .001):
                        assert time.monotonic() < deadline, (label, next_frame, p.get('time-pos'))
                png = work / f'{label}-{frame}.png'
                assert p.command('screenshot-to-file', str(png), 'window')['error'] == 'success'
                desc = [s['desc'] for s in p.get('vo-passes')['fresh']]
                assert all(any('FEL ' + k + ' reconstruction' in d for d in desc)
                           for k in ('luma', 'chroma')), desc
                assert (p.get('hwdec-current') or 'no') == args.hwdec
                with png.open('rb') as png_file:
                    header = png_file.read(25)
                dims = struct.unpack_from('>II', header, 16)
                assert dims == (1920, 1080), ('平面读回需要 1920×1080 桌面', dims)
                assert header[24] == 16
                rgb = subprocess.check_output([SAMPLING['FFMPEG'], '-nostdin', '-v', 'error',
                                               '-i', png, '-pix_fmt', 'rgb48le', '-f', 'rawvideo', '-'],
                                              cwd=work, timeout=20)
                pixels = np.frombuffer(rgb, '<u2').reshape(1080, 1920, 3)
                if args.fel_stages:
                    if args.report:
                        args.report.mkdir(parents=True, exist_ok=True)
                        pixels.tofile(args.report / f'{label}-{frame}.rgb48')
                    print(label, frame, *(hashlib.sha256(pixels[y:y+540, x:x+960].tobytes()).hexdigest()[:16]
                                          for y in (0, 540) for x in (0, 960)), flush=True)
                    continue
                # 左右各保存六位。从 PNG 归一化码值还原，不用待测核心的像素生成参考。
                parts = ((pixels.astype('uint32') + 512) >> 10).astype('<u2')
                assert parts.max() <= 63
                codes = (parts[:, :960] << 6) | parts[:, 960:]
                assert np.ptp(codes[:, :, 0]) > 32
                if args.report:
                    args.report.mkdir(parents=True, exist_ok=True)
                    codes.tofile(args.report / f'{label}-{frame}.raw')
                print(label, frame, *(hashlib.sha256(codes[:, :, i].tobytes()).hexdigest()[:16]
                                      for i in range(3)), flush=True)
        finally:
            p.close()
            if args.report:
                args.report.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(p.log, args.report / (label + '.log'))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=lambda v: Path(v).resolve(strict=True), default=ROOT / 'mpv.exe')
    parser.add_argument('--reference-mpv', type=lambda v: Path(v).resolve(strict=True))
    parser.add_argument('--backend', choices=('d3d11', 'vulkan'))
    parser.add_argument('--hwdec', choices=('no', 'd3d11va'), default='no')
    parser.add_argument('--report', type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--profile5', action='store_true')
    mode.add_argument('--managed', action='store_true', help='CB1 普通 SDR、SDR ACM 和 HDR 桌面窗口')
    mode.add_argument('--seek-history', action='store_true', help='逐帧核对定位、回看与暂停时的保护历史')
    mode.add_argument('--filter-roundtrip', action='store_true')
    parser.add_argument('--fel-stages', action='store_true')
    parser.add_argument('--stage-option', action='append', default=[])
    parser.add_argument('--yao-planes', action='store_true')
    mode.add_argument('--fel-packets', type=lambda v: Path(v).resolve(strict=True), nargs=2,
                      metavar=('P7_CM4', 'P7_CM29'), help='逐包核对 P7 单轨分流后的两路压缩视频')
    mode.add_argument('--fel-planes', type=lambda v: Path(v).resolve(strict=True), nargs=2,
                      metavar=('P7_CM4', 'P7_CM29'))
    mode.add_argument('--fel-transfer', type=lambda v: Path(v).resolve(strict=True), nargs=2,
                      metavar=('P7_CM4', 'P7_CM29'), help='对照双层直采与复制，需支持直采的 D3D11VA 设备')
    mode.add_argument('--external', type=lambda v: Path(v).resolve(strict=True), nargs=3,
                      metavar=('P5_CM4', 'P7_CM4', 'P7_CM29'))
    args = parser.parse_args()
    if args.fel_stages and not args.fel_planes:
        parser.error('分阶段读回需要 --fel-planes')
    if args.stage_option and not args.fel_stages:
        parser.error('附加的显示映射实验参数仅适用于 --fel-stages')
    if args.hwdec == 'd3d11va' and args.backend != 'd3d11':
        parser.error('D3D11VA 直采验证需要 --backend d3d11')
    with tempfile.TemporaryDirectory(dir=ROOT / 'tmp', prefix='hq-dovi-') as folder:
        work = Path(folder)
        backends = [args.backend] if args.backend else ['d3d11', 'vulkan']
        for media, check in ((args.fel_packets, fel_packets), (args.fel_planes, fel_planes),
                             (args.fel_transfer, fel_transfer)):
            if media:
                cases = json.loads((FATE / 'samples/dovi-external.json').read_text(encoding='utf-8'))
                files = list(zip([c for c in cases if c['fel']], media, strict=True))
                return check(args, work, files)
        if args.managed:
            if args.backend == 'vulkan':
                parser.error('CB1 输出菜单使用 D3D11')
            return cb1_managed(args, work)
        if args.seek_history:
            report = {}
            for backend in backends:
                for white in ([None, 100, 200] if backend == 'd3d11' else [None]):
                    for acm in (False, True):
                        name, detail = seek_history(args, work, backend, acm, white)
                        report[name] = detail
            if args.report:
                args.report.write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
            return
        if args.filter_roundtrip:
            if args.hwdec != 'no':
                parser.error('lavfi 空滤镜比较使用相同的软解输入')
            report = {backend: filter_roundtrip(args, work, backend) for backend in backends}
            if args.report:
                args.report.write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
            return
        if args.profile5 or args.external:
            report = {}
            if args.external:
                fixtures = json.loads((FATE / 'samples/dovi-external.json').read_text(encoding='utf-8'))
                files = list(zip(fixtures, args.external, strict=True))
                for case, path in files:
                    with path.open('rb') as media:
                        assert hashlib.file_digest(media, 'sha256').hexdigest() == case['sha256'], case['name']
            for backend in backends:
                routes = [(False, None), (True, None)]
                if backend == 'd3d11':
                    routes += [(False, 100), (False, 200)]
                    if args.external:
                        routes += [(True, 100), (True, 200)]
                for acm, white in routes:
                    if args.external:
                        name, report_data = external(args, work, backend, acm, white, files)
                    else:
                        name, report_data = profile5(args, work, backend, acm, white)
                    report[name] = report_data
                    if args.report:
                        args.report.write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
            return
        # 固定 2.0.2 核心的 RGB48 码值。可选的旧版程序仅用来复核参考，不能由候选覆盖。
        codes = np.loadtxt(FATE / 'ref/hq-dovi-neutral.csv', dtype=int, delimiter=',', skiprows=1, encoding='utf-8')
        assert list(codes[:, 0]) == [x for x, y in POINTS]
        refs = {}
        for white, col, gamma in ((100, 1, 2.4), (200, 4, 2.2)):
            rgb = codes[:, col:col + 3]
            if args.reference_mpv:
                assert np.array_equal(reference(work, args.reference_mpv, white), rgb), (white, '参考灰阶已变化')
            refs[white] = (rgb / 65535) ** gamma
        assert all(np.max(r[0]) == 0 and np.min(r[-1]) > .98 for r in refs.values())
        report = {'reference': {k: v.tolist() for k, v in refs.items()}}
        for backend in backends:
            for acm in [False, True]:
                name, images, timing = read_output(args, work, backend, acm)
                errors = {w: float(np.max(abs(rgb - refs[w]))) for w, rgb in images.items()}
                report[name] = dict(errors=errors, rgb={k: v.tolist() for k, v in images.items()},
                                    **timing)
                if args.report:
                    args.report.write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
                bound = .003 if acm else .004
                changed = bool(np.max(images[100] - images[200]) > .05)
                ends = all(np.max(abs(rgb[0])) < .0001 and .98 < rgb[-1].mean() < 1.01 for rgb in images.values())
                print(f'{name} white=100>200>100 response={changed} endpoints={ends} '
                      f'linear={max(errors.values()) <= bound} restored=True')
                print(f"{name} changes={timing['changes']} fixed={timing['fixed']} "
                      f"ramp={timing['jump'] <= 1} cuts={timing['cuts']} outside={timing['outside']}")


if __name__ == '__main__':
    # 父进程会转发独立桌面中的输出，两端都用 LF 保持 FATE rawdiff 字节一致。
    sys.stdout.reconfigure(newline='\n')
    ensure_hidden_desktop()
    main()
