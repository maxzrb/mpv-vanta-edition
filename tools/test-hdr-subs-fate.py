"""固定 SUP、文本和 OSD 样本，核对真实 gpu-next 输出与菜单记忆。"""
import argparse
import difflib
import json
from pathlib import Path
import re
import runpy
import shlex
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
SAMPLE = json.loads((FATE / 'samples/hdr-subs.json').read_text(encoding='utf-8'))
FFMPEG = ROOT / 'runtimes/ffmpeg/ffmpeg.exe'
Player = runpy.run_path(str(ROOT / 'tools/validate-modernization.py'))['Player']
PEAKS = ('sub-hdr-peak', 'image-subs-hdr-peak', 'osd-hdr-peak')
SPACE = 'image-subs-colorspace'


def samples(folder):
    (folder / 'white.sup').write_bytes(bytes.fromhex(''.join(SAMPLE['sup'])))
    (folder / 'white.srt').write_text(SAMPLE['srt'], encoding='utf-8', newline='\n')
    ass = ('[Script Info]\nScriptType: v4.00+\nPlayResX: 640\nPlayResY: 360\n'
           '[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n'
           'Dialogue: 0,0:00:00.00,0:00:04.00,Default,,0,0,0,,' + SAMPLE['ass'] + '\n')
    (folder / 'white.ass').write_text(ass, encoding='utf-8', newline='\n')
    for name, trc in [('pq', 'smpte2084'), ('uhd', 'smpte2084'),
                      ('hlg', 'arib-std-b67'), ('sdr', 'bt709')]:
        video = SAMPLE['video']
        if name == 'uhd':
            video = video.replace('640x360', '3840x2160')
        tags = 'colorspace=bt709:color_primaries=bt709' if name == 'sdr' else (
            'colorspace=bt2020nc:color_primaries=bt2020')
        subprocess.run([FFMPEG, '-nostdin', '-v', 'error', '-f', 'lavfi', '-i',
                        f'{video},setparams={tags}:color_trc={trc}', '-i', 'white.sup',
                        '-map', '0:v', '-map', '1:s', '-c:v', 'ffv1', '-threads:v', '2',
                        '-c:s', 'copy', name + '.mkv'], cwd=folder, check=True, timeout=30)


def command(player, *args):
    result = player.command(*args)
    assert result['error'] == 'success', (args, result)
    return result.get('data')


def capture(player, folder, name):
    deadline = time.monotonic() + 10
    while player.get('seeking') or not player.get('vo-configured'):
        if time.monotonic() >= deadline:
            raise TimeoutError(name)
        time.sleep(.03)
    path = folder / (name + '.png')
    command(player, 'screenshot-to-file', str(path), 'window')
    rgb = subprocess.check_output([FFMPEG, '-v', 'error', '-i', path, '-pix_fmt', 'rgb24',
                                   '-f', 'rawvideo', '-'], timeout=10)
    assert len(rgb) == 640 * 360 * 3, len(rgb)
    return rgb


def pixel(frame, x, y):
    offset = (y * 640 + x) * 3
    return frame[offset:offset + 3]


def pq_level(rgb):
    # 8 位 PQ 白块的标准码值，允许 GPU 舍入产生一个码值的差异。
    for nits, code in [(100, 130), (203, 148), (400, 166), (1000, 192)]:
        if all(abs(v - code) <= 1 for v in rgb):
            return nits
    raise AssertionError(tuple(rgb))


def render(mpv, api, folder, rows):
    opts = ['--no-config', '--load-scripts=no', '--no-audio', '--osc=no', '--pause',
            '--vo=gpu-next', '--gpu-api=' + api, '--geometry=640x360', '--osd-level=0',
            '--target-trc=pq', '--target-prim=bt.2020', '--target-peak=1000', '--dither-depth=no',
            '--msg-level=vo/gpu-next=trace', '--sub-auto=no', '--start=1', '--hwdec=no',
            '--sub-file=' + str(folder / 'white.srt'), '--sid=1', '--secondary-sid=2']
    p = Player([*opts, str(folder / 'pq.mkv')], 'pixels', executable=mpv)
    try:
        p.wait_video()
        assert p.get('video-params/gamma') == 'pq'
        command(p, 'osd-overlay', 5, 'ass-events', SAMPLE['osd'], 640, 360, 1)
        for change in ['initial', *PEAKS, 'native', 'native-low', 'native-reset',
                       'force-srgb', 'auto-space']:
            if change in PEAKS:
                command(p, 'set_property', change, '400')
            elif change == 'native':
                command(p, 'set_property', SPACE, 'video')
            elif change.startswith('native-'):
                command(p, 'set_property', PEAKS[1], '100' if change == 'native-low' else 'auto')
            elif change == 'force-srgb':
                command(p, 'set_property', SPACE, 'sdr')
            elif change == 'auto-space':
                command(p, 'set_property', SPACE, 'auto')
            frame = capture(p, folder, change)
            # SRT 副字幕在上方，PGS 和界面分别为中央左右两个白块。
            text = pq_level([max(frame[:640 * 90 * 3])])
            image = pixel(frame, 270, 168)
            bitmap = pq_level(image)
            osd = pq_level(pixel(frame, 414, 168))
            assert max(pixel(frame, 40, 250)) < 3
            rows.append(f'{change} text={text} image={bitmap} osd={osd}')
        command(p, 'set_property', 'secondary-sid', 'no')
        command(p, 'sub-add', str(folder / 'white.ass'), 'select')
        command(p, 'seek', 1, 'absolute+exact')
        p.wait_video()
        frame = capture(p, folder, 'ass')
        rows.append(f'ass text={pq_level(pixel(frame, 132, 168))} osd={pq_level(pixel(frame, 414, 168))}')
    finally:
        p.close()

    # 对同一 UHD 帧同时挂载内封和外挂 PGS，读取实际图层提交给 libplacebo 的色彩信息。
    for name, gamma in [('uhd', 'pq'), ('hlg', 'hlg'), ('sdr', 'bt.1886')]:
        args = [v for v in opts if not v.startswith(('--sub-file=', '--target-', '--start='))]
        args += ['--sub-file=' + str(folder / 'white.sup'), '--target-trc=srgb',
                 '--target-prim=bt.709', str(folder / (name + '.mkv'))]
        p = Player(args, name, executable=mpv)
        try:
            p.wait_video()
            assert p.get('video-params/gamma') == gamma, p.get('video-params')
            frame = capture(p, folder, name)
            if name == 'sdr':
                for key in PEAKS:
                    command(p, 'set_property', key, '100')
                assert frame == capture(p, folder, 'sdr-low'), 'HDR 选项改变了 SDR 输出'
        finally:
            p.close()
        log = p.log.read_text(encoding='utf-8')
        layers = dict(re.findall(r'HDR overlay image id=(\d+) space=(\w+)', log))
        rows.append(f'{name} embedded={layers["0"]} external={layers["1"]}')

    # 强制 RGBA 会让 OSD 走 BGRA 分支，必须继续遵守独立的 OSD 亮度选项。
    p = Player([*opts, '--force-rgba-osd-rendering=yes',
                str(folder / 'pq.mkv')], 'force-rgba-osd', executable=mpv)
    try:
        p.wait_video()
        command(p, 'osd-overlay', 5, 'ass-events', SAMPLE['osd'], 640, 360, 1)
        before = pq_level(pixel(capture(p, folder, 'rgba-before'), 414, 168))
        command(p, 'set_property', PEAKS[2], '400')
        after = pq_level(pixel(capture(p, folder, 'rgba-after'), 414, 168))
        assert (before, after) == (203, 400)
        rows.append(f'force-rgba-osd before={before} after={after}')
    finally:
        p.close()


def menu_items(nodes):
    for node in nodes:
        if 'submenu' in node:
            yield from menu_items(node['submenu'])
        else:
            cmd = node.get('cmd', '').split(';')[0]
            if cmd.startswith('set ') and cmd.split()[1] in (*PEAKS, SPACE):
                yield cmd, 'checked' in node.get('state', [])


def wait_menu(p, selected):
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        entries = list(menu_items(p.get('menu-data') or []))
        if len(entries) == 25 and {cmd for cmd, checked in entries if checked} == selected:
            return
        time.sleep(.05)
    raise AssertionError((entries, selected))


def preferences(mpv, folder, rows):
    config = folder / 'config'
    for file in ['input.conf', 'script-modules/safe-file.lua', 'scripts/dyn_menu.lua',
                 'scripts/persist_properties.lua', 'script-opts/dyn_menu.conf',
                 'script-opts/persist_properties.conf']:
        (config / file).parent.mkdir(exist_ok=True, parents=True)
        shutil.copyfile(ROOT / 'portable_config' / file, config / file)
    values = {PEAKS[0]: '100', PEAKS[1]: '203', PEAKS[2]: '400', SPACE: 'sdr'}
    selected = {f'set {key} {val}' for key, val in values.items()}
    defaults = {f'set {key} auto' for key in values}
    for phase in ['first', 'restart', 'reset']:
        p = Player(['--config-dir=' + str(config), '--vo=null', '--no-audio', '--osc=no'],
                   phase, executable=mpv)
        try:
            if phase == 'first':
                wait_menu(p, defaults)
                for cmd in sorted(selected):
                    command(p, *shlex.split(cmd))
            wait_menu(p, defaults if phase == 'reset' else selected)
            rows.append(phase + ' ' + ' '.join(str(p.get(k)) for k in values))
            if phase == 'restart':
                for cmd in sorted(defaults):
                    command(p, *shlex.split(cmd))
                wait_menu(p, defaults)
        finally:
            p.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=Path, required=True)
    parser.add_argument('--gpu-api', choices=['d3d11', 'vulkan'], default='d3d11')
    parser.add_argument('--emit', action='store_true', help='交给 FFmpeg fate-run.sh 比较标准输出')
    args = parser.parse_args()
    mpv = args.mpv.resolve(strict=True)
    root = ROOT / 'tmp/modernization/hdr-subs'
    root.mkdir(exist_ok=True, parents=True)
    folder = Path(tempfile.mkdtemp(prefix=args.gpu_api + '-', dir=root))
    print(folder, file=sys.stderr if args.emit else sys.stdout, flush=True)
    Player.__init__.__globals__['OUT'] = folder
    samples(folder)
    rows = []
    render(mpv, args.gpu_api, folder, rows)
    preferences(mpv, folder, rows)
    actual = '\n'.join(rows) + '\n'
    (folder / 'actual.txt').write_text(actual, encoding='utf-8', newline='\n')
    if args.emit:
        sys.stdout.buffer.write(actual.encode('utf-8'))
        return
    expected = (FATE / 'ref/hdr-subs').read_text(encoding='utf-8')
    if actual != expected:
        raise SystemExit(''.join(difflib.unified_diff(expected.splitlines(True), actual.splitlines(True))))
    print(actual, end='')


if __name__ == '__main__':
    main()
