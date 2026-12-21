"""用本地 mpv、FFmpeg 和固定媒体样例验证菜单、色彩及空间音频。"""
import argparse
import difflib
import json
import runpy
import shutil
import subprocess
import tempfile
import time
from contextlib import contextmanager
from itertools import combinations
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parent
FATE = TOOLS / 'fate'
SAMPLE = json.loads((FATE / 'samples/playback-menu.json').read_text(encoding='utf-8'))
Player = runpy.run_path(str(TOOLS / 'validate-modernization.py'))['Player']
MENU = 'user-data/uosc/menu/'


def wait(player, prop, expected):
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        value = player.get(prop)
        if (expected(value) if callable(expected) else value == expected):
            return value
        time.sleep(.025)
    raise AssertionError((prop, value, expected, player.log))


def columns(player, count):
    rects = wait(player, MENU + 'rects', lambda value: value and len(value) == count)
    size = player.get('osd-dimensions')
    for r in rects:
        assert 0 <= r['ax'] < r['bx'] <= size['w'] and 0 <= r['ay'] < r['by'] <= size['h'], (size, rects)
    for a, b in combinations(rects, 2):
        assert a['bx'] <= b['ax'] or b['bx'] <= a['ax'] or a['by'] <= b['ay'] or b['by'] <= a['ay'], rects
    return rects


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=ROOT)
    root = parser.parse_args().root.resolve()
    config = root / 'portable_config'
    parent = ROOT / 'tmp/modernization/playback-menu'
    parent.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(dir=parent))
    print(work, flush=True)
    for folder in ['files', 'script-opts', 'script-modules']:
        (work / folder).mkdir()
    for name in ['script-opts/audio_passthrough.conf', 'script-opts/uosc.conf', 'script-modules/safe-file.lua']:
        shutil.copyfile(config / name, work / name)
    for module in ['gpu-adapters', 'gpu-capability', 'adaptive-quality-core', 'ai-interpolation-core', 'subtitle-memory-core',
                   'audio-devices-core', 'audio-chain-core', 'audio-upmix-core', 'audio-switch-guard', 'audio-controls-core', 'bluray-disc-core', 'bluray-disc-menu', 'beq-catalogue', 'beq-panel',
                   'spatial-core', 'vision-refresh', 'beq-curve', 'beq-match', 'vision-nscale', 'vision-monitor-presets', 'startup-logo-bounds', 'media-format-info']:
        shutil.copyfile(config / 'script-modules' / (module + '.lua'), work / 'script-modules' / (module + '.lua'))
    rates = subprocess.check_output([ROOT / 'luajit.exe', FATE / 'samples/display-rate.lua',
                                     work / 'script-modules/vision-refresh.lua'], cwd=work, encoding='utf-8',
                                    creationflags=subprocess.CREATE_NO_WINDOW)
    (work / 'display-rate.txt').write_text(rates, encoding='utf-8', newline='\n')
    assert rates == (FATE / 'ref/display-rate').read_text(encoding='utf-8'), rates
    prefs = work / 'files/color-pipeline-preferences.json'
    prefs.write_text('{"pipeline":"standard","stability":true}', encoding='utf-8')
    lines = []
    clip = str(FATE / 'samples' / SAMPLE['video'])
    args = ['--no-config', '--load-scripts=no', '--config-dir=' + str(work), '--pause', '--ao=null',
            '--no-audio-display', '--focus-on=never', '--osc=no', '--no-input-default-bindings',
            '--input-conf=' + str(config / 'input.conf'), '--osd-fonts-dir=' + str(config / 'fonts/osd'),
            '--vo=gpu-next', '--gpu-api=d3d11', '--gpu-context=d3d11', '--osd-scale-by-window=no']
    args += ['--script=' + str(config / 'scripts' / name) for name in ('uosc', 'color-target.lua', 'audio-passthrough.lua')]
    args += ['--script-opts-append=uosc-menu_item_height=28', '--script-opts-append=uosc-menu_submenu_delay=0.05',
             '--script-opts-append=audio_passthrough-mode=off', '--script-opts-append=audio_passthrough-reload_current=yes']

    @contextmanager
    def session(name, *extra):
        player = Player([*args, *extra], str(work / name), executable=root / 'mpv.exe', cwd=work)
        try:
            yield player
        finally:
            player.close()
        log = player.log.read_text(encoding='utf-8', errors='replace')
        assert player.process.returncode == 0 and 'Lua error:' not in log, player.log

    path = '着色器 > 专家库'
    for size, side, mode, n in SAMPLE['windows']:
        with session(side + size, '--no-input-cursor', '--geometry=' + size, '--script-opts-append=uosc-menu_position=' + side,
                     '--script-opts-append=uosc-menu_submenu_mode=' + mode, clip) as p:
            p.wait_video()
            p.command('mouse', 3, 3)
            wait(p, 'mouse-pos/x', 3)
            p.command('script-message-to', 'uosc', 'show-submenu', path)
            wait(p, MENU + 'context/path', path)
            columns(p, n)
            p.command('keypress', 'HOME')
            wait(p, MENU + 'context/title', '收藏')
            p.command('keypress', 'RIGHT')
            wait(p, MENU + 'context/path', path + ' > 收藏')
            p.command('keypress', 'LEFT')
            wait(p, MENU + 'context/path', path)
            columns(p, n)
            lines.append(f'{size} {side} {mode} columns={n} back={path}')

    with session('calibration', '--geometry=1280x720', clip) as p:
        p.wait_video()
        p.command('set_property', 'user-data/display-info', {'uid': 'fate-sdr'})
        state = 'user-data/color-target/'
        wait(p, state + 'monitor_key', bool)
        p.command('script-message-to', 'uosc', 'show-submenu', '色彩管理 > 画面校准')
        wait(p, MENU + 'context/title', '-1')
        p.command('keypress', 'DOWN')
        wait(p, MENU + 'context/title', '+1')
        for expected in SAMPLE['gray_steps']:
            p.command('keypress', 'ENTER')
            wait(p, state + 'tune/gray', expected)
        p.command('script-message', 'monitor-set', 'warm', 'dec')
        wait(p, state + 'tune/warm', -.01)
        p.command('keypress', 'DOWN')
        wait(p, MENU + 'context/title', '还原')
        p.command('keypress', 'ENTER')
        wait(p, state + 'tune/gray', 1)
        assert p.get(state + 'tune/warm') == -.01
        p.command('script-message', 'monitor-set', 'reset')
        wait(p, state + 'tune/warm', 0)
        p.command('script-message-to', 'uosc', 'close-menu')
        wait(p, MENU + 'type', None)
        p.command('keypress', '4')
        wait(p, 'brightness', 1)
        p.command('keypress', 'Ctrl+BS')
        wait(p, 'brightness', 0)
        wait(p, state + 'custom/brightness', 0)
        lines.append('calibration=step,repeat,reset-one,reset-group shortcuts=4,Ctrl+BS')

    with session('cursor', '--geometry=960x540', '--script-opts-append=uosc-menu_position=cursor', clip) as p:
        p.wait_video()
        p.command('mouse', 950, 529)
        wait(p, 'mouse-pos/x', 950)
        p.command('script-message-to', 'uosc', 'menu-blurred')
        wait(p, MENU + 'type', 'menu')
        for i, index in enumerate(SAMPLE['hover'], 1):
            col = columns(p, i)[-1]
            p.command('mouse', int(col['ax'] + 75), int(col['ay'] + 4 + (index - .5) * 29))
            wait(p, MENU + 'context/index', index)
        wait(p, MENU + 'context/path', path)
        columns(p, 3)
        lines.append('bottom-right hover=' + path)
        p.command('script-message-to', 'uosc', 'close-menu')
        wait(p, MENU + 'type', None)
        p.command('mouse', 3, 3)
        p.command('script-message-to', 'uosc', 'menu')
        wait(p, MENU + 'context/path', '{root}')
        count = p.get(MENU + 'context/count')
        p.command('keypress', 'Ctrl+f')
        wait(p, MENU + 'context/searching', True)
        p.command('script-message-to', 'uosc', 'menu-action', 'search-query-update', SAMPLE['query'])
        wait(p, MENU + 'context/count', 1)
        p.command('script-message-to', 'uosc', 'menu-action', 'search-cancel')
        wait(p, MENU + 'context/searching', False)
        wait(p, MENU + 'context/count', count)
        lines.append('search=' + SAMPLE['query'] + ' results=1 cancel=restored')
        p.command('script-message-to', 'uosc', 'close-menu')
        wait(p, MENU + 'type', None)
        state = 'user-data/color-target/'
        wait(p, state + 'pipeline', 'standard')
        pos, pid = p.get('time-pos'), p.process.pid
        for choice in ['hq', 'standard']:
            p.command('script-message', 'color-pipeline', choice)
            wait(p, state + 'pipeline', choice)
            assert p.get('pause') and p.get('time-pos') == pos and p.process.pid == pid
        lines.append('pipeline=hq,standard pause=kept pts=kept')
        for key, value in SAMPLE['cb1'].items():
            p.command('script-message', 'cb1-option', key, str(value))
            wait(p, state + 'cb1_options/' + key, value)
        wait(p, 'target-peak', 200)
        wait(p, 'target-trc', 'gamma2.2')
        wait(p, 'target-contrast', 40000)
        wait(p, 'video-target-params/cb1-mapping', 'sdr')
        lines.append('CB1=sdr gamma2.2 peak=200 contrast=40000')
        for action, kind in [('cb1-settings', 'cb1-settings'), ('open-audio-passthrough-menu', 'audio_passthrough'),
                             ('playback-diagnostics', 'playback-diagnostics'), ('ui-appearance', 'ui-appearance'),
                             ('menu-appearance', 'menu-appearance')]:
            p.command('script-message-to', 'uosc', action)
            wait(p, MENU + 'context/type', kind)
            wait(p, MENU + 'rects', bool)
            lines.append('open=' + kind)
        p.command('script-message-to', 'uosc', 'menu-appearance-set', 'menu_theme', 'amber')
        wait(p, MENU + 'type', 'menu-appearance')
    assert 'menu_theme=amber' in (work / 'script-opts/uosc.conf').read_text(encoding='utf-8').splitlines()
    assert json.loads(prefs.read_text(encoding='utf-8'))['cb1']['black'] == .005

    extras = ['startup-format-logos.lua', 'audio-devices.lua', 'bluray-titles-menu.lua', 'vst3.lua',
              'episode-preferences.lua', 'quality.lua', 'beq.lua', 'dv-map.lua']
    with session('features', '--geometry=960x540', '--hwdec=no',
                 *['--script=' + str(config / 'scripts' / name) for name in extras], clip) as p:
        p.wait_video()
        p.command('mouse', 880, 490)
        for name, kind in SAMPLE['menus']:
            p.command('script-message-to', name, 'menu')
            wait(p, MENU + 'context/type', kind)
            wait(p, MENU + 'context/count', lambda n: n and n > 1)
            p.command('script-message-to', 'uosc', 'close-menu')
            wait(p, MENU + 'type', None)
            lines.append('menu=' + kind)
        for key, value in [('video', 'no'), ('audio', 'yes'), ('mouse', 'no')]:
            p.command('script-message', 'startup-format-logos-set', key, value)
            wait(p, 'user-data/startup-format-logos/settings/' + key, value == 'yes')
        wait(p, 'user-data/startup-format-logos/settings/video', False)
        lines.append('logos=audio-only mouse=off')
        p.command('script-message', 'color-custom', 'dv', 'tv-led')
        wait(p, 'dovi-tunnel', True)
        p.command('script-message', 'color-custom', 'dovi-tunnel-gui-peak', '250')
        wait(p, 'dovi-tunnel-gui-peak', 250)
        wait(p, 'video-target-params/pixelformat', 'rgba8')
        wait(p, 'user-data/color-target/tunnel', '播放器映射')
        assert p.get('pause') and p.get('vid') == 1
        p.command('script-message', 'color-custom', 'dv', 'auto')
        wait(p, 'dovi-tunnel', False)
        wait(p, 'd3d11-output-format', 'auto')
        lines.append('TV-led software=player output=rgba8 peak=250 restore=auto')
        for key, value in [('mode', 'resolution'), ('sd', 'nscale-fast'), ('hd', 'nscale')]:
            p.command('script-message', 'upscale-rule', key, value)
            wait(p, 'user-data/quality/rules/' + key, value)
        assert not p.get('user-data/quality/active/shader')
        sdr = FATE / 'feature-port/video/samples/sample-1s.mkv'
        p.command('loadfile', str(sdr))
        wait(p, 'path', str(sdr))
        wait(p, 'video-params/w', 64)
        wait(p, 'user-data/quality/rules/enabled', False)
        assert not p.get('user-data/quality/active/shader')
        p.command('script-message', 'upscale-rule', 'enabled', 'yes')
        wait(p, 'user-data/quality/active/shader', SAMPLE['auto_shader'])
        p.command('script-message', 'upscale-rule', 'enabled', 'no')
        wait(p, 'user-data/quality/active/shader', None)
        assert p.get('user-data/quality/rules/sd') == SAMPLE['auto_shader']
        lines.append('resolution=' + SAMPLE['auto_shader'])

    audio = work / 'stream.eac3'
    ff = root / 'runtimes/ffmpeg'
    subprocess.run([ff / 'ffmpeg.exe', '-nostdin', '-v', 'error', '-f', 'lavfi', '-i', SAMPLE['audio'],
                    '-ac', '6', '-c:a', 'eac3', '-frames:a', str(SAMPLE['packets']), audio], cwd=work, check=True,
                   creationflags=subprocess.CREATE_NO_WINDOW)
    with session('switch', '--no-video', str(audio)) as p:
        wait(p, 'current-tracks/audio/decoder', 'eac3')
        pid = p.process.pid
        for _ in range(4):
            for mode, channels, decoder in [('binaural', 2, 'orender'), ('speakers', 12, 'orender'), ('off', 6, 'eac3')]:
                p.command('script-message-to', 'audio_passthrough', 'set', mode)
                wait(p, 'current-tracks/audio/decoder', decoder)
                wait(p, 'audio-params/channel-count', channels)
                assert p.process.pid == pid and p.get('pause')
    lines.append('audio switches=12 channels=2,12,6 pause=kept pid=kept')
    with session('spatial', '--no-video', '--script=' + str(config / 'scripts/spatial.lua'), str(audio)) as p:
        wait(p, 'user-data/audio-passthrough/mode', 'off')
        for generator in ['pad', 'dirac']:
            p.command('script-message', 'spatial-set-generator', generator)
            wait(p, 'user-data/spatial/generator', generator)
            wait(p, 'current-tracks/audio/decoder', 'orender')
            wait(p, 'audio-params/channel-count', 12)
            assert generator in (work / p.get('ad-orender-config')).read_text(encoding='utf-8')
        p.command('script-message-to', 'audio_passthrough', 'set', 'binaural')
        wait(p, 'audio-params/channel-count', 2)
        p.command('script-message', 'spatial-set-generator', 'off')
        wait(p, 'ad-orender-config', '')
    lines.append('spatial pad=12 dirac=12 binaural=2 reset=off')
    for mode in ['binaural', 'speakers']:
        wav = work / (mode + '.wav')
        subprocess.run([root / 'mpv.com', '--no-config', '--no-terminal', '--ad=orender', '--no-video',
                        '--ad-orender-output=' + mode, '--audio-channels=auto', '--ao=pcm', '--ao-pcm-file=' + str(wav),
                        audio], cwd=work, check=True, timeout=20, creationflags=subprocess.CREATE_NO_WINDOW)
        result = subprocess.check_output([ff / 'ffprobe.exe', '-v', 'error', '-of', 'json', '-show_entries',
                                          'stream=channels,duration_ts,sample_rate', wav], cwd=work,
                                         creationflags=subprocess.CREATE_NO_WINDOW)
        stream = json.loads(result)['streams'][0]
        lines.append('{0} channels={channels} frames={duration_ts} rate={sample_rate}'.format(mode, **stream))
    # 缺组件时即使工作目录有完整渲染器，也只能回到原生解码。
    isolated = work / '缺少空间音频组件'
    isolated.mkdir()
    for name in ['mpv.exe', 'mpv.com', 'mpv-core.dll', 'lua51.dll']:
        shutil.copyfile(root / name, isolated / name)
    shutil.copytree(ff / 'runtime', isolated / 'runtimes/ffmpeg/runtime')
    shutil.copyfile(root / 'runtimes/omniphony/orender.dll', work / 'orender.dll')
    log = work / 'fallback.log'
    subprocess.run([isolated / 'mpv.com', '--no-config', '--no-terminal', '--load-scripts=no', '--ad=orender',
                    '--ao=null', '--ao-null-untimed', '--no-video', '--log-file=' + str(log), audio],
                   cwd=work, check=True, timeout=20, creationflags=subprocess.CREATE_NO_WINDOW)
    diagnostic = log.read_text(encoding='utf-8', errors='replace')
    assert 'Omniphony initialization failed' in diagnostic and 'Selected decoder: eac3' in diagnostic, log
    lines.append('missing renderer fallback=eac3')
    actual = ''.join(line + chr(10) for line in lines)
    reference = (FATE / 'ref/playback-menu').read_text(encoding='utf-8')
    if actual != reference:
        raise SystemExit(''.join(difflib.unified_diff(reference.splitlines(True), actual.splitlines(True))))
    print(actual, end='')


if __name__ == '__main__':
    from run_hidden import ensure_hidden_desktop
    ensure_hidden_desktop()
    main()
