"""通过现有 IPC 入口对照切轨、原盘定位、缓存压力与偏好恢复。"""
import argparse
from contextlib import contextmanager
import difflib
import json
from pathlib import Path
import re
import runpy
import shlex
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from urllib.request import urlopen

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
SAMPLE = json.loads((FATE / 'samples/sub-cache.json').read_text(encoding='utf-8'))
Player = runpy.run_path(str(ROOT / 'tools/validate-modernization.py'))['Player']
create_config = runpy.run_path(str(ROOT / 'tools/isolated-config.py'))['create_config']


def command(player, *args):
    result = player.command(*args)
    assert result['error'] == 'success', (args, result)
    return result.get('data')


def wait_for(read, accept, timeout=10):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        value = read()
        if accept(value):
            return value
        time.sleep(.04)
    raise AssertionError(('等待超时', value))


def normalize_cache_mode(value):
    if value in (True, 'yes', 1):
        return 'yes'
    if value in (False, 'no', 0):
        return 'no'
    return value


def cache_menu_states(player):
    entries = next(
        (item.get('submenu', item.get('items', [])) for item in cache_menu_items(player)
         if item.get('title') == '内封字幕缓存'),
        None,
    )
    if entries is None:
        return None
    result = {}
    for item in entries:
        match = re.match(r'set demuxer-sub-cache (auto|yes|no)\b', item.get('cmd', ''))
        if match:
            result[match.group(1)] = 'checked' in (item.get('state') or [])
    return result


def cache_menu_items(player):
    def walk(items):
        for item in items:
            yield item
            yield from walk(item.get('submenu', item.get('items', [])))

    menu = player.get('menu-data') or player.get('user-data/menu/items') or []
    return list(walk(menu if isinstance(menu, list) else menu.get('items', [])))


def wait_cache_menu(player, mode):
    wait_for(lambda: cache_menu_states(player),
             lambda values: values and values.get(mode) is True and
             sum(values.values()) == 1)


def saved_cache_mode(path):
    try:
        value = json.loads(path.read_text(encoding='utf-8')).get('demuxer-sub-cache')
    except (OSError, ValueError):
        return None
    return normalize_cache_mode(value)


def state(player):
    return command(player, 'get_property', 'demuxer-cache-state')


@contextmanager
def play(args, name, media, *extra):
    options = ['--no-config', '--load-scripts=no', '--osc=no', '--osd-level=0',
               '--hwdec=no', '--vd-lavc-threads=3', '--ao=null', '--sub-auto=no', '--sid=1',
               '--screenshot-png-compression=0', '--speed=2', '--audio-pitch-correction=no',
               *SAMPLE['cache']]
    if args.case == 'limits':
        options.append('--vo=null')
    else:
        options += ['--vo=gpu-next', '--geometry=640x360', '--gpu-api=' + args.gpu_api]
    player = Player([*options, *extra, str(media)], name, executable=args.mpv, cwd=args.out)
    try:
        player.wait_video()
        yield player
    finally:
        player.close()
    assert player.process.returncode == 0, player.log
    log = player.log.read_text(encoding='utf-8')
    assert 'Too many packets in the demuxer' not in log and 'stack traceback:' not in log, player.log


def pause_at(player, pts):
    wait_for(lambda: player.get('time-pos'), lambda t: t is not None and t >= pts)
    command(player, 'set_property', 'pause', True)
    wait_for(lambda: player.get('seeking'), lambda v: v is False)


def expect_image(player, expected):
    # 从 GPU 窗口读取白块，两侧同时检查，能发现旧轨残留和空白帧。
    dest = player.log.with_suffix('.png')

    def read():
        command(player, 'screenshot-to-file', str(dest), 'window')
        with Image.open(dest) as image:
            y = round((SAMPLE['y'] + 24) * image.height / 1080)
            points = [round((x + 48) * image.width / 1920) for x in SAMPLE['positions']]
            return ''.join(label for label, x in zip('AB', points)
                           if min(image.getpixel((x, y))[:3]) > 175)

    return wait_for(read, lambda actual: actual == expected, 3)


def verify_switch(player, name):
    expect_image(player, 'A')
    before = state(player)
    for sid, image in [(2, 'B'), (1, 'A')]:
        command(player, 'set_property', 'sid', sid)
        expect_image(player, image)
    after = state(player)
    seeks = after['debug-low-level-seeks'] - before['debug-low-level-seeks']
    hits = after['sub-cache-hits'] - before['sub-cache-hits']
    return f'{name} A-B-A hits={hits} seeks={seeks}'


def sup_cases(args):
    # A.sup 的每条字幕持续 6 秒。切到清屏间隙再回拖，排除旧位图滞留造成的误判。
    for cache in ('no', 'yes'):
        with play(args, 'sup-' + cache, args.samples / 'video.mkv',
                  '--sub-file=' + str(args.samples / 'A.sup'), '--pause',
                  '--start=9', '--demuxer-seekable-cache=' + cache) as player:
            assert player.get('current-tracks/sub/external')
            for i, pts in enumerate((9, 14.5, 16, 7, 2, 0, .5, 35.5, 8)):
                if i:
                    command(player, 'seek', pts, 'absolute+exact')
                wait_for(lambda: player.get('time-pos'),
                         lambda t: t is not None and abs(t - pts) < .05)
                wait_for(lambda: player.get('seeking'), lambda v: v is False)
                shown = any(start <= pts < start + SAMPLE['duration'] for start in SAMPLE['starts'])
                actual = expect_image(player, 'A' if shown else '')
                yield f'sup cache={cache} pts={pts} image={actual or "clear"}'


def file_cases(args):
    with play(args, 'text', args.samples / 'clip-srt.mkv') as player:
        pause_at(player, 2)
        before = state(player)
        for sid, text in [(2, 'B-1'), ('no', ''), (1, 'A-1')]:
            command(player, 'set_property', 'sid', sid)
            wait_for(lambda: player.get('sub-text') or '', lambda s: s == text)
        command(player, 'set_property', 'secondary-sid', 2)
        wait_for(lambda: player.get('secondary-sub-text'), lambda s: s == 'B-1')
        assert player.get('sub-text') == 'A-1'
        command(player, 'set_property', 'secondary-sid', 'no')
        command(player, 'sub-add', str(args.samples / 'B.srt'), 'select')
        wait_for(lambda: player.get('sub-text'), lambda s: s == 'B-1')
        assert player.get('current-tracks/sub/external')
        for sid in [1, 2, 1, 2, 1]:
            command(player, 'set_property', 'sid', sid)
        wait_for(lambda: player.get('sub-text'), lambda s: s == 'A-1')
        after = state(player)
        assert before['debug-low-level-seeks'] == after['debug-low-level-seeks']
        yield 'srt off dual external rapid A-1 seeks=0'

    stream = next((args.samples / 'disc/BDMV/STREAM').glob('*.m2ts'))
    for name, path in [('mkv', args.samples / 'clip-sup.mkv'), ('m2ts', stream)]:
        with play(args, name, path) as player:
            pause_at(player, 2)
            yield verify_switch(player, name)
            command(player, 'set_property', 'sid', 'no')
            expect_image(player, '')
            command(player, 'set_property', 'sid', 2)
            expect_image(player, 'B')
            assert state(player)['debug-low-level-seeks'] == 0
            yield name + ' off-B seeks=0'
            if name == 'mkv':
                command(player, 'set_property', 'sid', 1)
                command(player, 'seek', 16, 'absolute+exact')
                wait_for(lambda: player.get('time-pos'), lambda t: t and abs(t - 16) < .15)
                wait_for(lambda: player.get('seeking'), lambda v: v is False)
                yield verify_switch(player, 'mkv seek-16')


def disc_cases(args):
    with play(args, 'sequential', 'bd://longest', '--bluray-device=' + str(args.samples / 'disc')) as player:
        pause_at(player, 2)
        assert state(player)['cache-duration'] > 10
        yield verify_switch(player, 'sequential')
        command(player, 'set_property', 'sid', 2)
        command(player, 'set_property', 'pause', False)
        pause_at(player, 9)
        expect_image(player, 'B')
        assert abs(player.get('sub-start') - 8) < .2
        yield 'sequential next B'
    for name in ('disc', 'disc.iso', 'split'):
        with play(args, name, 'bd://longest', '--bluray-device=' + str(args.samples / name),
                  '--start=16', '--hr-seek=yes') as player:
            pause_at(player, 16.6)
            assert player.get('current-demuxer') == 'disc'
            yield verify_switch(player, name + ' cold')
            assert abs(player.get('sub-start') - 15) < .2
            for pts, sub_start in [(30, 29), (2, .5), (17, 15)]:
                command(player, 'seek', pts, 'absolute+exact')
                wait_for(lambda: player.get('time-pos'), lambda t: t and abs(t - pts) < .15)
                wait_for(lambda: player.get('seeking'), lambda v: v is False)
                yield verify_switch(player, f'{name} seek-{pts}')
                assert abs(player.get('sub-start') - sub_start) < .2
            command(player, 'set_property', 'sid', 2)
            command(player, 'set_property', 'pause', False)
            pause_at(player, 22.6)
            expect_image(player, 'B')
            assert abs(player.get('sub-start') - 22) < .2
            yield name + ' next B'


def limit_cases(args):
    for name, path, opts in [
        ('single', 'single.mkv', []),
        ('forced', 'single.mkv', ['--demuxer-sub-cache=yes']),
        ('disabled', 'clip-srt.mkv', ['--demuxer-sub-cache=no']),
        ('cache-off', 'clip-srt.mkv', ['--cache=no']),
        ('small', 'clip-srt.mkv', ['--demuxer-max-bytes=8MiB']),
        ('track-cap', 'clip-srt.mkv', ['--demuxer-sub-cache-track-bytes=1KiB']),
    ]:
        with play(args, name, args.samples / path, *opts) as player:
            pause_at(player, 1)
            info = state(player)
            limit = info['sub-cache-limit']
            assert 0 <= info['sub-cache-bytes'] <= limit
            if name == 'track-cap':
                assert info['sub-cache-bytes'] <= 2048 and info['sub-cache-evictions'] > 0
                command(player, 'set_property', 'sid', 2)
                command(player, 'set_property', 'pause', False)
                wait_for(lambda: player.get('sub-text'), lambda s: s == 'B-1', 2)
            if name == 'disabled':
                command(player, 'set_property', 'sid', 2)
                wait_for(lambda: state(player)['debug-low-level-seeks'], lambda n: n > 0)
            yield f'{name} limit={limit}'
    with play(args, 'pressure', args.samples / 'many.mkv', '--speed=4') as player:
        assert sum(t['type'] == 'sub' for t in player.get('track-list')) == SAMPLE['stress_tracks']
        deadline = time.monotonic() + 45
        peak = 0
        while True:
            info = state(player)
            peak = max(peak, info['sub-cache-bytes'])
            assert 0 <= info['sub-cache-bytes'] <= info['sub-cache-limit'] == 32 * 1024**2
            if player.get('eof-reached'):
                break
            assert time.monotonic() < deadline, info
            time.sleep(.1)
        assert peak > 0 and info['sub-cache-evictions'] > 0 and player.get('time-pos') > 35.5
        print('peak', peak, 'evictions', info['sub-cache-evictions'], file=sys.stderr)
        yield '32 tracks bounded reclaimed eof'


def settings_cases(args):
    # 从真实菜单命令写入偏好文件，再重启读取，覆盖右键菜单与设置记忆全链路。
    ignored = [
        path.name for path in (ROOT / 'portable_config/scripts').glob('*.lua')
        if path.name not in ('dyn_menu.lua', 'persist_properties.lua')
    ]
    config = create_config('sub-cache-settings', exclude_scripts=ignored)
    persist = args.out / 'settings-persistent.json'
    persist.write_text('{"demuxer-sub-cache":"auto"}\n', encoding='utf-8', newline='\n')
    common = [
        '--config-dir=' + str(config),
        '--load-scripts=no',
        '--script=' + str(ROOT / 'portable_config/scripts/dyn_menu.lua'),
        '--script=' + str(ROOT / 'portable_config/scripts/persist_properties.lua'),
        '--script-opts-append=persist_properties-properties_path=' + persist.as_posix(),
        '--vo=null',
        '--no-audio',
        '--osc=no',
    ]

    def launch(name):
        return Player(common, name, executable=args.mpv, cwd=args.out)

    def run_menu_mode(player, mode):
        command_text = next(
            item['cmd'] for item in cache_menu_items(player)
            if item.get('cmd', '').startswith('set demuxer-sub-cache ' + mode)
        )
        command(player, *shlex.split(command_text.split(';', 1)[0]))
        wait_for(lambda: normalize_cache_mode(player.get('demuxer-sub-cache')),
                 lambda value: value == mode)
        wait_cache_menu(player, mode)
        wait_for(lambda: saved_cache_mode(persist), lambda value: value == mode)

    player = launch('settings-first')
    try:
        wait_cache_menu(player, 'auto')
        run_menu_mode(player, 'no')
        yield 'settings first auto menu no persisted no'
    finally:
        player.close()

    player = launch('settings-restart')
    try:
        wait_for(lambda: normalize_cache_mode(player.get('demuxer-sub-cache')),
                 lambda value: value == 'no')
        wait_cache_menu(player, 'no')
        yield 'settings restart no'
        run_menu_mode(player, 'auto')
        yield 'settings reset auto persisted auto'
    finally:
        player.close()


def network_cases(args):
    # 使用现成的只读 HTTP Range 服务，仅暴露固定样片。
    public = args.out / 'http'
    public.mkdir()
    shutil.copyfile(args.samples / 'clip-sup.mkv', public / 'media.mkv')
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        addr = '127.0.0.1:' + str(sock.getsockname()[1])
    server = subprocess.Popen([args.rclone, 'serve', 'http', str(public), '--addr', addr,
                               '--read-only', '--config', 'NUL'], cwd=args.out,
                              stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
    url = 'http://' + addr + '/media.mkv'
    try:
        def ready():
            try:
                with urlopen(url, timeout=1) as response:
                    return response.headers.get('Accept-Ranges')
            except OSError:
                return None

        wait_for(ready, lambda val: val == 'bytes')
        with play(args, 'http', url, '--ytdl=no') as player:
            pause_at(player, 2)
            assert player.get('seekable')
            yield verify_switch(player, 'http')
    finally:
        server.terminate()
        server.wait(timeout=10)


def main():
    cases = {
        'sup': sup_cases,
        'files': file_cases,
        'disc': disc_cases,
        'limits': limit_cases,
        'network': network_cases,
        'settings': settings_cases,
    }
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--mpv', type=Path, required=True)
    cli.add_argument('--samples', type=Path, required=True)
    cli.add_argument('--gpu-api', default='d3d11', choices=['d3d11', 'vulkan'])
    cli.add_argument('--rclone', default='rclone')
    cli.add_argument('--case', required=True, choices=cases)
    cli.add_argument('--emit', action='store_true')
    args = cli.parse_args()
    args.mpv = args.mpv.resolve(strict=True)
    args.samples = args.samples.resolve(strict=True)
    folder = ROOT / 'tmp/modernization/sub-cache-final'
    folder.mkdir(exist_ok=True, parents=True)
    args.out = Path(tempfile.mkdtemp(prefix=args.case + '-' + args.gpu_api + '-', dir=folder))
    print(args.out, file=sys.stderr)
    Player.__init__.__globals__['OUT'] = args.out
    actual = '\n'.join(cases[args.case](args)) + '\n'
    (args.out / 'actual.txt').write_text(actual, encoding='utf-8', newline='\n')
    if not args.emit:
        expected = (FATE / 'ref' / ('sub-cache-' + args.case)).read_text(encoding='utf-8')
        if expected != actual:
            raise SystemExit(''.join(difflib.unified_diff(expected.splitlines(True), actual.splitlines(True))))
    sys.stdout.buffer.write(actual.encode('utf-8'))


if __name__ == '__main__':
    main()
