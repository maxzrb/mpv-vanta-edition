"""用真实 mpv IPC 验证混合目录播放列表、禁用轨道和字幕位置记忆。"""
import argparse
import json
import os
import runpy
import shutil
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
SAMPLES = HERE / 'samples/episode-preferences'
REFERENCE = HERE / 'ref/other/ref.txt'
RUNS = REPO / 'tmp/feature-port/other/mixed-playlist'
HELPERS = runpy.run_path(str(HERE / 'test-episode-preferences-fate.py'))
MpvIPC = HELPERS['MpvIPC']
wait_ready = HELPERS['wait_ready']
wait_value = HELPERS['wait_value']


def preferences(path):
    try:
        return json.loads(path.read_text(encoding='utf-8'))
    except (OSError, json.JSONDecodeError):
        return {}


def is_off(value):
    return value in (False, None, 'no')


def wait_preferences(path, predicate, timeout=8):
    deadline = time.monotonic() + timeout
    value = {}
    while time.monotonic() < deadline:
        value = preferences(path)
        if predicate(value):
            return value
        time.sleep(.05)
    raise RuntimeError(f'等待偏好文件超时：{value!r}')


def group_values(value):
    groups = value.get('groups', {})
    return list(groups.values()) if isinstance(groups, dict) else groups


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--runtime', type=Path, required=True)
    args = parser.parse_args()
    runtime = args.runtime.resolve(strict=True)
    RUNS.mkdir(parents=True, exist_ok=True)
    run = Path(tempfile.mkdtemp(prefix='fate-', dir=RUNS))
    folder_a, folder_b = run / 'A', run / 'B'
    folder_a.mkdir()
    folder_b.mkdir()
    first = folder_a / 'Show.S01E01.mkv'
    second = folder_b / 'Show.S01E02.mkv'
    shutil.copyfile(SAMPLES / first.name, first)
    shutil.copyfile(SAMPLES / second.name, second)
    for folder in (folder_a, folder_b):
        for subtitle in SAMPLES.glob('*.srt'):
            shutil.copyfile(subtitle, folder / subtitle.name)
    playlist = run / 'mixed.m3u'
    playlist.write_text(f'{first}\n{second}\n', encoding='utf-8', newline='\n')
    data_file = run / 'preferences.json'
    player = MpvIPC(runtime, data_file, run, 'mixed')
    try:
        player.message('episode_preferences', 'enable-tracks')
        player.message('episode_preferences', 'set-audio-order', 'jpn,eng,zho')
        player.message('episode_preferences', 'set-subtitle-order', 'chs,cht,eng')
        before = player.optional('user-data/episode-preferences/state') or {}
        player.command('loadlist', str(playlist), 'replace')
        wait_value(player, 'path', lambda value: value
                   and os.path.normcase(value) == os.path.normcase(str(first)))
        wait_value(player, 'duration', lambda value: value and value > 19.9)
        wait_ready(player, before.get('epoch'))

        player.set('aid', 'no')
        player.set('sid', 'no')
        player.set('sub-pos', 88.0)
        wait_preferences(
            data_file,
            lambda value: any(
                group.get('audio', {}).get('off') is True
                and group.get('subtitle', {}).get('off') is True
                and abs(float(group.get('sub_pos', 0)) - 88.0) < .01
                and isinstance(group.get('meta'), dict)
                and group['meta'].get('playlist')
                for group in group_values(value)
            ),
            timeout=8)

        before = player.optional('user-data/episode-preferences/state') or {}
        player.command('playlist-next', 'weak')
        wait_value(player, 'path', lambda value: value
                   and os.path.normcase(value) == os.path.normcase(str(second)))
        wait_ready(player, before.get('epoch'))
        restored_aid = player.optional('aid')
        restored_sid = player.optional('sid')
        restored_pos = player.optional('sub-pos')

        lines = [
            'playlist-entries=2',
            'saved-sub-off=true',
            'saved-audio-off=true',
            'saved-sub-pos=88.00',
            f'restored-sub-off={str(is_off(restored_sid)).lower()}',
            f'restored-audio-off={str(is_off(restored_aid)).lower()}',
            f'restored-sub-pos={float(restored_pos):.2f}',
        ]
        actual = '\n'.join(lines) + '\n'
        (run / 'actual.txt').write_text(actual, encoding='utf-8', newline='\n')
        print(actual, end='')
        if actual != REFERENCE.read_text(encoding='utf-8'):
            raise SystemExit('混合播放列表记忆 FATE 参考不一致')
        return 0
    finally:
        player.close()


if __name__ == '__main__':
    raise SystemExit(main())
