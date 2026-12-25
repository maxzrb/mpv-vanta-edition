"""用当前 mpv 复测各编码的线程分配、倍速呈现掉帧与准入池内存上限。"""
import argparse
import json
from pathlib import Path
from functools import partial
import runpy
import shutil
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
OUT = ROOT / 'tmp/modernization/3fp-live-fate'
SAMPLE = json.loads((FATE / 'samples/3fp-live.json').read_text(encoding='utf-8'))
PLAYBACK = runpy.run_path(str(ROOT / 'tools/test-overload-fate.py'))
Player = PLAYBACK['Player']


def media(name, sample, extra):
    target = OUT / (name + '.mkv')
    subprocess.run([str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-hide_banner', '-loglevel', 'error', '-y',
                    '-f', 'lavfi', '-i', sample['source'], *extra,
                    '-t', str(sample['seconds']), '-c:v', 'libx264', '-preset', 'ultrafast',
                    '-threads:v', '4', '-crf', '28', str(target)],
                   check=True, timeout=120, capture_output=True)
    return target


def startup():
    sample = SAMPLE['startup']
    config = PLAYBACK['configuration'](fixed_threads=False)
    for codec, encoder in sample['encoders'].items():
        source = OUT / ('startup-' + codec + '.mkv')
        subprocess.run([str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-nostdin', '-v', 'error', '-y',
                        '-f', 'lavfi', '-i', sample['source'], '-frames:v', str(sample['frames']),
                        '-pix_fmt', 'yuv420p', *encoder, '-threads:v', '2', str(source)],
                       timeout=90, capture_output=True, check=True)
        # 单线程完整解码作参考。要求是运动片，比较同一时间戳三个原始平面的校验值。
        single = subprocess.run([str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-nostdin', '-v', 'info',
                                 '-nostats', '-xerror', '-threads', '1', '-i', str(source), '-an',
                                 '-vf', 'showinfo', '-f', 'null', '-'],
                                capture_output=True, check=True, timeout=60)
        baseline = PLAYBACK['plane_checksums'](single.stderr.decode('utf-8', errors='replace'))
        assert len(baseline) == sample['frames'] and len(set(map(tuple, baseline.values()))) > 1
        # 4K 60 帧 8 位 4:2:0 是 746496000 字节/秒。MPEG-2 从普通档开始，
        # 其余样本预选 8，再由指定的 6 线程上限和实际可用逻辑处理器数截断。
        flags = ['--config-dir=' + str(config), '--hwdec=no', '--vo=null', '--no-audio',
                 '--pause=yes', '--script-opts-append=decode-performance-thread_ladder_reserve=0',
                 '--script-opts-append=decode-performance-max_threads=6']
        player = Player([*flags, '--framedrop=no', '--vf=lavfi=[showinfo]', str(source)],
                        '3fp-live-startup-' + codec)
        try:
            player.wait_video()
            # 容器会在首帧前报告视频参数，等实际输出首帧再核对解码器。
            PLAYBACK['wait'](lambda: player.get('video-presented-frame-count'),
                             lambda value: value and value > 0, '首帧已输出')
            state = player.get('user-data/decode-performance')
            requested = min(sample['initial_threads'][codec], 6, state['logical-processors'])
            assert player.get('current-tracks/video/codec') == codec
            assert player.get('hwdec-current') == 'no'
            assert player.get('vd-lavc-threads') == requested
            assert player.get('vd-lavc-dav1d-frame-delay') == 0 and player.get('vd-lavc-o') == {}
            assert player.get('vd-lavc-skipframe') == 'default'
            assert state['threads'] == requested and not state['catchup-active']
            player.command('set_property', 'pause', False)
            PLAYBACK['wait'](lambda: player.get('eof-reached'), bool, '解码完整的并行测试序列')
        finally:
            player.close()
        trace = player.log.read_text(encoding='utf-8', errors='replace')
        assert trace.count('[vd] Opening decoder ') == 1
        assert f'Requesting {requested} threads for decoding.' in trace
        assert 'dav1d max_frame_delay=' not in trace and 'Lua error:' not in trace
        assert '[e]' not in trace and '[f]' not in trace
        assert PLAYBACK['plane_checksums'](trace) == baseline, codec
        yield f'startup {codec} cpu-cap=yes delay=0 opens=1 frames={len(baseline)} planes=exact'
    for mode, threads in [('explicit-threads', 2), ('explicit-auto', 0)]:
        player = Player([*flags, '--vd-lavc-threads=' + str(threads), str(OUT / 'startup-h264.mkv')],
                        '3fp-live-' + mode)
        try:
            player.wait_video()
            assert player.get('vd-lavc-threads') == threads
            assert player.get('vd-lavc-dav1d-frame-delay') == 0
        finally:
            player.close()
        yield f'startup {mode} preserved'


def cadence(source, speed):
    sample = SAMPLE['cadence']
    config = PLAYBACK['configuration']()
    player = Player(['--config-dir=' + str(config), '--vo=gpu-next', '--gpu-api=d3d11',
                     '--gpu-context=d3d11', '--geometry=640x360', '--ao=null', '--pause=yes',
                     '--video-sync=display-resample', '--framedrop=vo',
                     '--display-fps-override=' + str(sample['display_fps']), '--speed=' + str(speed),
                     '--script-opts-append=decode-performance-catchup=yes', str(source)],
                    f'3fp-live-cadence-{speed}x')
    snapshots = []
    try:
        player.wait_video()
        player.command('set_property', 'pause', False)
        start = time.monotonic()
        while time.monotonic() - start < sample['observe_seconds']:
            snapshot = {'elapsed': time.monotonic() - start}
            for name in ('video-decoded-frame-count', 'frame-drop-count', 'decoder-frame-drop-count',
                         'container-fps', 'estimated-vf-fps', 'avsync', 'vd-lavc-skipframe'):
                snapshot[name] = player.get(name)
            snapshot['switches'] = player.get('user-data/decode-performance/catchup-switches')
            snapshots.append(snapshot)
            time.sleep(.10)
    finally:
        player.close()
        (OUT / f'cadence-{speed}x.json').write_text(json.dumps(snapshots, indent=2), encoding='utf-8')
    assert snapshots[0]['video-decoded-frame-count'] is not None, '样本需要核心解码计数'
    vo_drops = snapshots[-1]['frame-drop-count'] - snapshots[0]['frame-drop-count']
    assert vo_drops >= sample['minimum_vo_drops'], (speed, vo_drops)
    assert all(row['decoder-frame-drop-count'] == 0 for row in snapshots), snapshots
    result = 'nonref' if any(row['switches'] or row['vd-lavc-skipframe'] == 'nonref'
                             for row in snapshots) else 'default'
    return f'cadence {speed}x {result} vo-drops=yes'


def burst_cadence(source, executable):
    sample = SAMPLE['burst']
    audio_buffer, device_buffer = 1, .2
    for case in sample['cases']:
        name = case['name']
        stats = OUT / f'{name}.stats'
        # 固定输入沿用 120 帧/秒的运动片和静音轨。空设备时钟与丢帧事件由 mpv 自己提供。
        args = [str(executable), '--no-config', '--load-scripts=no', '--no-input-terminal',
                '--hwdec=no', '--vd-lavc-threads=4', '--video-sync=audio', '--framedrop=vo',
                '--ao=null', f'--audio-buffer={audio_buffer}', f'--ao-null-buffer={device_buffer}',
                '--ao-null-speed=' + str(case['audio_speed']),
                '--vo=null', '--vo-null-fps=' + str(case['refresh']), '--end=' + str(sample['seconds']),
                '--dump-stats=' + str(stats), '--msg-level=all=error', str(source)]
        if case.get('reported_refresh'):
            args.insert(-1, '--display-fps-override=' + str(case['reported_refresh']))
        proc = subprocess.run(args, timeout=30, capture_output=True)
        assert proc.returncode == 0, (name, proc.stderr[-300:], proc.stdout[-300:])
        draws = []
        dropped = 0
        for line in stats.read_text(encoding='utf-8').splitlines():
            stamp, _, event = line.partition(' ')
            if event == 'drop-vo':
                dropped += 1
            if event == 'start video-draw':
                draws.append((int(stamp) / 1e9, dropped))
                dropped = 0
        assert len(draws) > 2, (name, draws)
        if name == 'late-burst':
            # 留出两个 100 ms 窗口建立落后状态，音频结束前再留一个窗口。
            # 50 ms × 120 帧/秒 = 6。纳秒取整后第 6 帧仍可能落在窗口内。
            start = draws[0][0]
            stop = sample['seconds'] / case['audio_speed'] - .1
            counts = [n for t, n in draws if .2 <= t - start < stop]
            assert counts and 0 < max(counts) <= case['max_drops'], (name, counts)
            yield f"burst {name} drops<={case['max_drops']}"
        elif name == 'slow-catchup':
            # 输出自报 60 Hz，实际只有 15 Hz。首次提交只等了半个刷新周期也不能据此
            # 强制多画。按加速时钟算时长，另容纳软件和设备缓冲、首尾各一次刷新。
            wall = draws[-1][0] - draws[0][0]
            target = sample['seconds'] / case['audio_speed']
            margin = 2 / case['refresh']
            assert target - margin <= wall <= target + audio_buffer + device_buffer + margin, (name, wall)
            yield f'burst {name} duration=bounded'
        else:
            # 实际刷新很慢时不可强制多画。首尾各可有一次刷新相位差。
            wall = draws[-1][0] - draws[0][0]
            assert abs(wall - sample['seconds']) <= 2 / case['refresh'], (name, wall)
            yield f'burst {name} duration=clock'


def pool(source, next_source, budget_mib):
    config = PLAYBACK['configuration']()
    for module in ('decode-pool-policy.lua', 'decode-thread-policy.lua'):
        shutil.copy2(ROOT / 'portable_config/script-modules' / module, config / 'script-modules' / module)
    player = Player(['--config-dir=' + str(config), '--vo=null', '--ao=null', '--hwdec=no',
                     '--vd-lavc-threads=0', '--pause=yes',
                     '--scripts=' + str(FATE / 'samples/decode-pool-playback.lua'),
                     '--script-opts-append=decode-performance-thread_ladder=no',
                     '--script-opts-append=decode-performance-pool_settle=1',
                     '--script-opts-append=decode-performance-max_memory_mib=' + str(budget_mib), str(source)],
                    f'3fp-live-pool-{budget_mib}')
    counts = dict.fromkeys(SAMPLE['pool']['phases'][0]['rates'], 0)
    snapshots, limits = [], []

    def queue_limits():
        options = player.get('vd-queue-max-samples'), player.get('vd-queue-max-bytes')
        native = player.get('video-queue-max-samples')
        return options, native

    def record():
        options, native = queue_limits()
        state = player.get('user-data/decode-performance') or {}
        snapshots.append({'samples': options[0], 'bytes': options[1], 'native_samples': native,
                          'verdict': state.get('pool-verdict')})
        if native == options[0] and (not limits or options != limits[-1]):
            limits.append(options)

    try:
        player.command('set_property', 'user-data/fate-pool', counts)
        player.wait_video()
        PLAYBACK['wait'](lambda: player.get('user-data/decode-performance/pool-samples'),
                         lambda value: value is not None, '实际准入池初始化')
        record()
        player.command('set_property', 'pause', False)
        for phase in SAMPLE['pool']['phases']:
            start = time.monotonic()
            while time.monotonic() - start < phase['seconds']:
                elapsed = time.monotonic() - start
                reading = {name: counts[name] + int(elapsed * rate)
                           for name, rate in phase['rates'].items()}
                player.command('set_property', 'user-data/fate-pool', reading)
                record()
                time.sleep(.12)
            # 交接前采样阶段终点，避免 IPC 调度改变累计计数和下一阶段起点。
            reading = {name: counts[name] + int(phase['seconds'] * rate)
                       for name, rate in phase['rates'].items()}
            player.command('set_property', 'user-data/fate-pool', reading)
            record()
            counts = reading
        assert any(row['verdict'] == 'climb' for row in snapshots), '固定压力窗口没有进入升档判定'
        player.command('set_property', 'pause', True)
        position = SAMPLE['pool']['seek_seconds']
        assert player.command('seek', position, 'absolute+exact')['error'] == 'success'
        PLAYBACK['wait'](lambda: (player.get('seeking'), player.get('time-pos')),
                         lambda v: v[0] is False and v[1] is not None and abs(v[1] - position) < .1,
                         '片内定位完成')
        after_seek, _ = queue_limits()
        record()

        # 换片后从常规预算重新开始，前一片的扩容不向下一片传递。
        assert player.command('loadfile', str(next_source), 'replace')['error'] == 'success'
        PLAYBACK['wait'](lambda: player.get('path'), lambda value: value == str(next_source),
                         '下一片已加载')
        player.wait_video()
        player.command('set_property', 'pause', False)
        opening = limits[0]
        next_limits, _ = PLAYBACK['wait'](
            queue_limits, lambda value: value[0] == opening and value[1] == opening[0],
            '下一片队列已按开局预算初始化')
    finally:
        player.close()
        (OUT / f'pool-{budget_mib}.json').write_text(json.dumps(snapshots, indent=2), encoding='utf-8')
    sequence = ' '.join(f'{samples}/{budget}' for samples, budget in limits)
    return (f'pool {budget_mib} MiB {sequence} seek={after_seek[0]}/{after_seek[1]} '
            f'next={next_limits[0]}/{next_limits[1]}')


def float_pool():
    # 三个 32 位平面，每帧 24,883,200 字节。24 fps 预看六帧落在 256 MiB 档，常规上限五帧。
    sample = SAMPLE['pool']['float_rgb']
    source = OUT / 'pool-float-rgb.mkv'
    subprocess.run([str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-nostdin', '-v', 'error', '-y',
                    '-f', 'lavfi', '-i', sample['source'], '-frames:v', str(sample['frames']),
                    '-c:v', 'ffv1', '-level', '4', '-strict', 'experimental',
                    '-threads:v', '1', str(source)], check=True, timeout=60)
    config = PLAYBACK['configuration'](fixed_threads=False)
    player = Player(['--config-dir=' + str(config), '--vo=null', '--no-audio', '--hwdec=no',
                     '--pause=yes', '--vd-lavc-threads=0', str(source)], '3fp-live-float-rgb')
    try:
        player.wait_video()
        state = PLAYBACK['wait'](lambda: player.get('user-data/decode-performance') or {},
                                 lambda s: s.get('pool-samples') is not None, '浮点输入的队列设置')
        params = player.get('video-params')
        assert params['pixelformat'] == 'gbrpf32' and params['component-depth'] == 32, params
        samples = player.get('vd-queue-max-samples')
        assert samples == state['pool-samples'] and player.get('hwdec-current') == 'no'
        player.command('set_property', 'pause', False)
        PLAYBACK['wait'](lambda: player.get('video-queue-max-samples'),
                         lambda n: n == samples and player.get('video-presented-frame-count') > 1,
                         '浮点输入的实际队列帧数')
        budget = player.get('vd-queue-max-bytes')
    finally:
        player.close()
    trace = player.log.read_text(encoding='utf-8')
    assert trace.count('[vd] Opening decoder ') == 1 and 'Lua error:' not in trace
    assert '[e]' not in trace and '[f]' not in trace
    return f"pool float-rgb bpp={params['average-bpp']} samples={samples} bytes={budget}"


def reference_pool(source, case):
    config = PLAYBACK['configuration'](fixed_threads=False)
    player = Player(['--config-dir=' + str(config), '--vo=null', '--ao=null', '--hwdec=no',
                     '--pause=yes', '--script-opts-append=decode-performance-catchup=yes',
                     '--script-opts-append=decode-performance-max_memory_mib=' + str(case['mib']),
                     *case.get('options', []), str(source)], '3fp-live-reference-' + case['name'])
    limits, budgets = [], set()

    def record(active):
        state = PLAYBACK['wait'](lambda: player.get('user-data/decode-performance') or {},
                                 lambda s: s.get('catchup-active') is active and
                                 ('options' in case or s.get('pool-samples') is not None), '追赶状态')
        samples = player.get('vd-queue-max-samples')
        if 'options' in case:
            assert 'pool-samples' not in state
        else:
            assert samples == state['pool-samples'] == state['pool-max-samples'], state
        assert player.get('pause') and player.get('vd-queue-max-secs') == 2
        # 暂停且队列已满时解码线程休眠。确认切换没有自行恢复播放，再让它处理下一包。
        count = player.get('video-presented-frame-count')
        player.command('set_property', 'pause', False)
        PLAYBACK['wait'](lambda: player.get('video-queue-max-samples'),
                         lambda v: v == samples and player.get('video-presented-frame-count') > count,
                         '继续播放后的实际队列帧数')
        player.command('set_property', 'pause', True)
        limits.append(str(samples))
        budgets.add(player.get('vd-queue-max-bytes'))

    try:
        player.wait_video()
        PLAYBACK['wait'](lambda: player.get('video-presented-frame-count'),
                         lambda n: n and n > 0 and not player.get('seeking'), '首帧已输出')
        assert player.get('hwdec-current') == 'no'
        record(False)
        player.command('script-message', 'decode-performance-reference', 'yes')
        record(True)
        if case.get('override_skip'):
            player.command('set_property', 'file-local-options/vd-lavc-skipframe', 'default')
        else:
            player.command('script-message', 'decode-performance-reference', 'no')
        record(False)
    finally:
        player.close()
    trace = player.log.read_text(encoding='utf-8')
    assert trace.count('Opening decoder ') == 1 and 'Run command: seek,' not in trace
    assert not any(x in trace for x in ('[e]', '[f]', 'Lua error:', 'Error while decoding'))
    assert len(budgets) == 1, budgets
    return f"pool reference {case['name']} {'>'.join(limits)} bytes={budgets.pop()}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=Path, default=ROOT / 'mpv.exe')
    group = parser.add_mutually_exclusive_group()
    group.add_argument('--pool-only', action='store_true', help='仅执行准入池定向回归')
    group.add_argument('--startup-only', action='store_true', help='仅执行多编码首档回归')
    args = parser.parse_args()
    global Player
    Player = partial(PLAYBACK['Player'], executable=args.mpv.resolve())
    OUT.mkdir(parents=True, exist_ok=True)
    lines = []
    if not args.pool_only:
        lines.extend(startup())
    if not args.startup_only:
        if not args.pool_only:
            cadence_media = media('cadence', SAMPLE['cadence'],
                                  ['-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=mono', '-c:a', 'flac'])
            lines.extend(cadence(cadence_media, speed) for speed in SAMPLE['cadence']['speeds'])
            lines.extend(burst_cadence(cadence_media, args.mpv.resolve()))
        pool_media = media('pool', SAMPLE['pool'], ['-pix_fmt', SAMPLE['pool']['pixel_format'], '-filter_threads', '2'])
        next_media = OUT / 'pool-next.mkv'
        shutil.copy2(pool_media, next_media)
        lines.extend(pool(pool_media, next_media, budget) for budget in SAMPLE['pool']['budgets_mib'])
        lines.append(float_pool())
        lines.extend(reference_pool(pool_media, case) for case in SAMPLE['pool']['reference_switch'])
    actual = '\n'.join(lines) + '\n'
    module = 'startup' if args.startup_only else 'pool' if args.pool_only else ''
    output = f'actual-{module}.txt' if module else 'actual.txt'
    (OUT / output).write_text(actual, encoding='utf-8', newline='\n')
    reference = (FATE / 'ref/3fp-live').read_text(encoding='utf-8')
    if module:
        reference = ''.join(line for line in reference.splitlines(keepends=True)
                            if line.startswith(module + ' '))
    assert actual == reference, (actual, reference)
    print(actual, end='')


if __name__ == '__main__':
    main()
