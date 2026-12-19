"""用当前 mpv 复测倍速呈现掉帧与准入池内存上限。"""
import argparse
import json
from pathlib import Path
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pool-only', action='store_true', help='仅执行准入池定向回归')
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    lines = []
    if not args.pool_only:
        cadence_media = media('cadence', SAMPLE['cadence'],
                              ['-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000', '-c:a', 'flac'])
        lines.extend(cadence(cadence_media, speed) for speed in SAMPLE['cadence']['speeds'])
    pool_media = media('pool', SAMPLE['pool'], ['-pix_fmt', SAMPLE['pool']['pixel_format'], '-filter_threads', '2'])
    next_media = OUT / 'pool-next.mkv'
    shutil.copy2(pool_media, next_media)
    lines.extend(pool(pool_media, next_media, budget) for budget in SAMPLE['pool']['budgets_mib'])
    actual = '\n'.join(lines) + '\n'
    output = 'actual-pool.txt' if args.pool_only else 'actual.txt'
    (OUT / output).write_text(actual, encoding='utf-8', newline='\n')
    reference = (FATE / 'ref/3fp-live').read_text(encoding='utf-8')
    if args.pool_only:
        reference = ''.join(line for line in reference.splitlines(keepends=True)
                            if line.startswith('pool '))
    assert actual == reference, (actual, reference)
    print(actual, end='')


if __name__ == '__main__':
    main()
