"""在不同 Win32 桌面并发运行完整配置，固定样片和可观察结果逐项对照。"""
from pathlib import Path
import json
import re
import runpy
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import traceback
import uuid

import win32api
import win32con
import win32event
import win32process
import win32service

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
CASES = json.loads((FATE / 'finish/desktop/samples/scenarios.json').read_text(encoding='utf-8'))
Player = runpy.run_path(str(ROOT / 'tools/validate-modernization.py'))['Player']
isolate = runpy.run_path(str(ROOT / 'tools/isolated-config.py'))['create_config']
wait = runpy.run_path(str(ROOT / 'tools/test-playback-menu-fate.py'))['wait']
MENU = 'user-data/uosc/menu/'


def check(player, name, work, desktop, rounds, peers):
    player.wait_video()
    desk = win32service.GetThreadDesktop(win32api.GetCurrentThreadId())
    assert win32service.GetUserObjectInformation(desk, 2) == desktop
    wait(player, 'vo-configured', True)
    wait(player, 'gpu-api', lambda v: v and [entry['name'] for entry in v if entry['enabled']] == [CASES[name]['api']])
    wait(player, 'hwdec-current', CASES[name]['hwdec'])
    assert any(win32process.GetWindowThreadProcessId(w)[1] == player.process.pid
               for w in desk.EnumDesktopWindows()), '未在指定桌面找到播放器窗口'
    wait(player, 'user-data/config-script-loader/loaded', lambda v: v and len(v) > 70)
    wait(player, 'user-data/quality/rules/enabled', False)
    wait(player, 'user-data/adaptive-quality/superres_enabled', False)
    wait(player, 'user-data/uosc/window-buttons', True)
    wait(player, 'user-data/window-controls/available', 'no')
    (work / (name + '.ready')).touch()
    deadline = time.monotonic() + 40
    while not all((work / (key + '.ready')).exists() for key in peers):
        if any((work / (key + '.error')).exists() for key in peers) or time.monotonic() > deadline:
            raise RuntimeError('并发播放器未全部就绪')
        time.sleep(.05)

    def cmd(*args):
        reply = player.command(*args)
        assert reply['error'] == 'success', (args, reply)

    def select(path, title, expected=None):
        cmd('script-message-to', 'uosc', 'show-submenu', path)
        wait(player, MENU + 'context/path', path)
        info = player.get(MENU + 'context')
        for _ in range(info['count']):
            if info['title'] == title:
                break
            cmd('keypress', 'DOWN')
            last = info['index']
            info = wait(player, MENU + 'context', lambda c: c and c['index'] != last)
        assert info['title'] == title, info
        cmd('keypress', 'ENTER')
        if expected:
            key, value = expected
            wait(player, 'user-data/' + key, value)
            wait(player, MENU + 'context', lambda c: c and c['title'] == title and
                 c.get('active') is True and c.get('icon') == 'radio_button_checked')
            close_menu()

    def close_menu():
        cmd('script-message-to', 'uosc', 'close-menu')
        wait(player, MENU + 'type', None)

    def setting(key, value):
        cmd('set_property', key, value)
        wait(player, key, value)

    def load_media(path):
        cmd('loadfile', str(path), 'replace')
        wait(player, 'filename', path.name)
        if path.suffix == '.mkv':
            player.wait_video()
        wait(player, 'seeking', False)

    def seek(target):
        cmd('seek', target, 'absolute+exact')
        wait(player, 'time-pos', lambda pos: pos is not None and abs(pos - target) < .06)
        wait(player, 'seeking', False)

    sample = FATE / CASES[name]['sample']
    episodes = FATE / 'finish/sub/samples/media'
    subtitles = FATE / 'finish/sub/samples/subs'
    music = FATE / 'finish/health/samples/music-long.wav'
    video = FATE / 'finish/health/samples/video.mkv'

    stats = []
    for i in range(rounds):
        cmd('set_property', 'pause', True)
        cmd('seek', 1.0, 'absolute+exact')
        wait(player, 'time-pos', lambda x: x is not None and abs(x - 1.0) < .09)
        if name == 'tracks':
            for key, val in [('secondary-sid', 'no'), ('sid', 1), ('secondary-sid', 2)]:
                cmd('set_property', key, val)
                if val == "no":
                    wait(player, key, lambda v: v in (False, "no"))
                else:
                    wait(player, key, val)
            cmd('script-message-to', 'subtitle_matcher', 'swap-primary-secondary')
            wait(player, 'sid', 2)
            wait(player, 'secondary-sid', 1)
            select('字幕', '智能匹配与双字幕')
            wait(player, MENU + 'type', 'subtitle_matcher')
            close_menu()
            select('导航 > 片头片尾编辑', '编辑时间轴')
            wait(player, 'user-data/skip-editor/active', True)
            cmd('keypress', 'ESC')
            wait(player, 'user-data/skip-editor/active', False)
            stats.append('dual=2,1 matcher=open editor=cancel')
        elif name in ('hdr', 'hdr-d3d11'):
            wait(player, 'video-params/gamma', 'pq')
            for choice in ('standard', 'hq'):
                cmd('script-message', 'color-pipeline', choice)
                wait(player, 'user-data/color-target/pipeline', choice)
            cmd('set_property', 'fullscreen', True)
            wait(player, 'fullscreen', True)
            cmd('set_property', 'fullscreen', False)
            wait(player, 'fullscreen', False)
            assert player.get('pause') is True
            stats.append('pq standard>hq fullscreen>window')
        elif name == 'policy':
            for title, val in [('开启', True), ('关闭', False)]:
                select('画面 > 自适应画质与补帧', title, ('adaptive-quality/enabled', val))
                wait(player, 'user-data/adaptive-quality/superres_enabled', False)
                assert not player.get('user-data/quality/active/shader')
            select('界面 > 最小化时', '暂停播放', ('minimize-pause-resume/mode', 'pause'))
            select('画面 > 窗口', '播放时置顶', ('window-controls/ontop-mode', 'playing'))
            select('界面', '手柄导航')
            wait(player, MENU + 'type', 'gamepad_navigation')
            close_menu()
            stats.append('adaptive=on>off upscale=off minimize=pause ontop=playing gamepad=open')
        elif name == 'transport':
            for target in (5, 2, 4, 1):
                cmd('seek', target, 'absolute+exact')
                wait(player, 'time-pos', lambda v: v is not None and abs(v - target) < .05)
            cmd('frame-step')
            wait(player, 'time-pos', lambda v: v is not None and 1 < v < 1.1)
            for speed in (.5, 1.5, 2, 1):
                cmd('set_property', 'speed', speed)
                wait(player, 'speed', speed)
                before = player.get('time-pos')
                cmd('set_property', 'pause', False)
                wait(player, 'time-pos', lambda v: v is not None and v > before + .12)
                cmd('set_property', 'pause', True)
            stats.append('seek=5>2>4>1 speed=0.5>1.5>2>1 step=ok')
        elif name == 'audio':
            original = player.get('aid')
            muted = player.get('mute')
            cmd('audio-add', str(FATE / 'finish/health/samples/music-long.wav'), 'select')
            external = wait(player, 'current-tracks/audio', lambda a: a and a.get('external'))
            assert external['id'] != original
            for key, value in [('mute', not muted), ('audio-delay', .25), ('audio-delay', 0),
                               ('mute', muted), ('aid', original)]:
                cmd('set_property', key, value)
                wait(player, key, value)
            cmd('audio-remove', external['id'])
            wait(player, 'track-list', lambda tracks: not any(t['type'] == 'audio' and t.get('external') for t in tracks))
            wait(player, 'audio-params', lambda v: v and v.get('samplerate', 0) > 0)
            stats.append('audio=external>internal delay=reset mute=restored')
        elif name == 'capture':
            for key, value in [('video-rotate', 90), ('video-zoom', .5), ('video-zoom', 0), ('video-rotate', 0)]:
                cmd('set_property', key, value)
                wait(player, key, value)
                if key == 'video-rotate':
                    hotkey = 's' if value == 90 else 'S'
                    image = work / f'快捷键 [{i}] {value}.png'
                    cmd('set_property', 'screenshot-template', image.with_suffix('').as_posix())
                    cmd('keypress', hotkey)
                    deadline = time.monotonic() + 8
                    while not image.exists() or image.stat().st_size < 24:
                        if time.monotonic() > deadline:
                            raise TimeoutError(image)
                        time.sleep(.025)
                    expected = (90, 160) if value == 90 else (160, 90)
                    header = image.read_bytes()[:24]
                    assert header[:8] == bytes.fromhex('89504e470d0a1a0a')
                    assert struct.unpack('>II', header[16:24]) == expected, (image, header)
                    # 旋转会触发异步重定位。核对输出方向和重定位完成后的当前帧。
                    wait(player, 'video-out-params/rotate', value)
                    wait(player, 'seeking', False)
                    image = work / f'旋转后截图 [{i}] {value}.png'
                    cmd('screenshot-to-file', str(image), 'video')
                    header = image.read_bytes()[:24]
                    assert header[:8] == bytes.fromhex('89504e470d0a1a0a')
                    assert struct.unpack('>II', header[16:24]) == expected, (image, header)
            stats.append('rotate=90>0 zoom=reset screenshot=160x90')
        elif name == 'reopen':
            cmd('seek', 7.7, 'absolute+exact')
            cmd('set_property', 'pause', False)
            wait(player, 'eof-reached', True)
            wait(player, 'pause', True)
            cmd('stop')
            wait(player, 'idle-active', True)
            clip = work / '短片 [中文] 空格 & test.mkv'
            if not clip.exists():
                shutil.copy2(FATE / CASES[name]['sample'], clip)
            cmd('set_property', 'pause', True)
            cmd('loadfile', str(clip), 'replace')
            wait(player, 'filename', clip.name)
            player.wait_video()
            wait(player, 'eof-reached', False)
            stats.append('eof=paused stop=idle reopen=unicode')
        elif name == 'sub-reload':
            sub = work / '校对中 [台词].srt'
            shutil.copyfile(subtitles / 'eng.srt', sub)
            cmd('sub-add', str(sub), 'select')
            wait(player, 'sub-text', 'English subtitle sample')
            sid = player.get('sid')
            shutil.copyfile(subtitles / 'chs.srt', sub)
            cmd('sub-reload', sid)
            wait(player, 'sub-text', '简体字幕示例')
            assert sum(t['type'] == 'sub' for t in player.get('track-list')) == 1
            cmd('sub-remove', player.get('sid'))
            wait(player, 'track-list', lambda tracks: all(t['type'] != 'sub' for t in tracks))
            stats.append('external-srt=english>chinese>removed')
        elif name == 'sub-retime':
            cmd('sub-add', str(subtitles / 'eng.srt'), 'select')
            wait(player, 'sub-text', 'English subtitle sample')
            setting('sub-delay', 2)
            seek(2)
            wait(player, 'sub-text', lambda text: not text)
            seek(3)
            wait(player, 'sub-text', 'English subtitle sample')
            setting('sub-delay', 0)
            setting('sub-visibility', False)
            setting('sub-visibility', True)
            stats.append('retime=hidden@2s visible@3s reset=ok')
        elif name == 'queue-edit':
            cmd('playlist-clear')
            for n in (2, 3):
                cmd('loadfile', str(episodes / f'Show.S01E0{n}.mkv'), 'append')
            wait(player, 'playlist-count', 3)
            cmd('playlist-move', 2, 1)
            cmd('playlist-remove', 2)
            wait(player, 'playlist-count', 2)
            assert player.get('filename') == sample.name
            cmd('playlist-next', 'force')
            wait(player, 'filename', 'Show.S01E03.mkv')
            player.wait_video()
            cmd('playlist-prev', 'force')
            wait(player, 'filename', sample.name)
            player.wait_video()
            stats.append('queue=1,2,3>1,3 next=3 prev=1')
        elif name == 'missing-entry':
            cmd('playlist-clear')
            cmd('loadfile', str(work / 'missing-episode.mkv'), 'append')
            cmd('loadfile', str(video), 'append')
            cmd('playlist-next', 'force')
            wait(player, 'filename', video.name)
            player.wait_video()
            wait(player, 'video-params/w', 160)
            stats.append('missing=skipped next=video.mkv')
        elif name == 'mixed-media':
            load_media(music)
            wait(player, 'current-tracks/video', None)
            wait(player, 'audio-params', lambda a: a and a.get('samplerate', 0) > 0)
            setting('pause', False)
            wait(player, 'time-pos', lambda v: v and v > .25)
            setting('pause', True)
            load_media(video)
            wait(player, 'current-tracks/audio', None)
            wait(player, 'video-params/w', 160)
            stats.append('video>music>silent-video tracks=clean')
        elif name == 'decode-change':
            for route in ('no', 'd3d11va-copy', 'd3d11va'):
                cmd('set_property', 'hwdec', route)
                wait(player, 'hwdec-current', route)
                wait(player, 'seeking', False)
                assert abs(player.get('time-pos') - 1) < .06 and player.get('pause')
                if player.get('d3d11-stream-upload') is not None:
                    # 用计时记录交叉核验菜单，防止解码切换后仍显示上一条路径。
                    paths = ({'map frame (hwdec)': 'D3D11VA 常规复制',
                              'map frame (hwdec) [D3D11VA direct]': 'D3D11VA 零复制'}
                             if route == 'd3d11va' else
                             {'upload frame': 'D3D11 常规上传',
                              'upload frame [D3D11 stream]': 'D3D11 动态上传'})
                    perf = wait(player, 'vo-passes', lambda v: v and v.get('fresh') and
                                v['fresh'][0]['desc'] in paths)
                    label = '最近一帧传输方式为 ' + paths[perf['fresh'][0]['desc']]
                    cmd('set_property', 'user-data/quality-status', None)
                    cmd('script-message', 'show-color-status')
                    details = wait(player, 'user-data/quality-status', lambda d: d and d['view'] == 'quality-details')
                    assert [item['title'] for item in details['items']
                            if item['title'].startswith('最近一帧传输方式为 ')] == [label], details
                    cpu = [item['title'] for item in details['items'] if item['title'].startswith('软解请求 ')]
                    if route == 'no':
                        budget = player.get('user-data/decode-performance')
                        available = budget['logical-processors']
                        cap = min(32, available - min(4, available // 4))
                        assert cpu == [f'软解请求 {min(4, cap)} 线程，自动上限 {cap}，可用逻辑处理器 {available}']
                    else:
                        assert cpu == [], cpu
                    wait(player, MENU + 'type', 'quality-details')
                    close_menu()
            stats.append('decode=direct>cpu>copy>direct pts=kept cpu-budget=software-only')
        elif name == 'window-return':
            setting('window-maximized', True)
            setting('fullscreen', True)
            setting('fullscreen', False)
            wait(player, 'window-maximized', True)
            setting('window-maximized', False)
            wait(player, 'vo-configured', True)
            stats.append('maximized>fullscreen>maximized>window')
        elif name == 'minimize':
            cmd('script-message-to', 'minimize_pause_resume', 'set-minimize-action', 'pause')
            wait(player, 'user-data/minimize-pause-resume/mode', 'pause')
            setting('pause', False)
            wait(player, 'time-pos', lambda v: v and v > 1.2)
            setting('window-minimized', True)
            wait(player, 'pause', True)
            setting('window-minimized', False)
            wait(player, 'pause', False)
            setting('pause', True)
            setting('window-minimized', True)
            setting('window-minimized', False)
            wait(player, 'pause', True)
            stats.append('minimize=auto-resume manual-pause=kept')
        elif name in ('color-transition', 'color-transition-d3d11'):
            wait(player, 'video-params/gamma', 'pq')
            load_media(video)
            wait(player, 'video-params/gamma', 'bt.1886')
            assert not player.get('video-params/dolby-vision-profile')
            load_media(sample)
            wait(player, 'video-params/gamma', 'pq')
            stats.append('transfer=pq>sdr>pq')
        elif name == 'crop-reset':
            for prop, value in [('panscan', 1), ('video-pan-x', .25), ('video-zoom', .5),
                                ('video-pan-y', -.25), ('video-aspect-override', 1.33)]:
                setting(prop, value)
            cmd('keypress', 'Alt+BS')
            for prop in ('panscan', 'video-pan-x', 'video-pan-y', 'video-zoom'):
                wait(player, prop, 0)
            wait(player, 'video-aspect-override', -2)
            wait(player, 'video-out-params/aspect', lambda v: v and abs(v - 16 / 9) < .001)
            stats.append('aspect+pan+zoom keyboard-reset=ok')
        elif name == 'segment-loop':
            setting('ab-loop-a', 1)
            setting('ab-loop-b', 2)
            seek(1.75)
            setting('pause', False)
            wait(player, 'time-pos', lambda v: v is not None and 1 <= v < 1.5)
            cmd('set_property', 'ab-loop-a', 'no')
            cmd('set_property', 'ab-loop-b', 'no')
            wait(player, 'time-pos', lambda v: v is not None and v > 2.2)
            setting('pause', True)
            stats.append('practice=loop>exit>past-end')
        elif name == 'm3u-local':
            folder = work / '第二季 [中字]'
            folder.mkdir(exist_ok=True)
            for n in (1, 2):
                shutil.copyfile(episodes / f'Show.S01E0{n}.mkv', folder / f'第{n}集.mkv')
            listing = folder / '反向播放.m3u8'
            listing.write_text('#EXTM3U\n第2集.mkv\n第1集.mkv\n', encoding='utf-8')
            cmd('loadlist', str(listing), 'replace')
            wait(player, 'filename', '第2集.mkv')
            player.wait_video()
            wait(player, 'playlist-count', 2)
            cmd('playlist-next', 'force')
            wait(player, 'filename', '第1集.mkv')
            player.wait_video()
            stats.append('relative-m3u8=2>1')
        elif name == 'shader-cleanup':
            cmd('script-message', 'quality-select', 'fsrcnnx')
            wait(player, 'user-data/quality/active/shader', 'fsrcnnx')
            wait(player, 'glsl-shaders', lambda paths: paths and any('FSRCNNX' in x for x in paths))
            load_media(episodes / 'Show.S01E02.mkv')
            wait(player, 'glsl-shaders', lambda paths: not paths)
            wait(player, 'user-data/quality/active/shader', None)
            assert player.get('user-data/quality/rules/enabled') is False
            stats.append('manual-shader=fsrcnnx next=clean auto=off')
        elif name == 'voice-switch':
            cmd('audio-add', str(FATE / 'feature-port/audio/samples/two-audio.mkv'), 'select')
            tracks = wait(player, 'track-list', lambda ts: len([t for t in ts if t['type']=='audio' and t.get('external')]) == 2)
            ids = [t['id'] for t in tracks if t['type']=='audio' and t.get('external')]
            for aid in (ids[1], ids[0]):
                setting('aid', aid)
                wait(player, 'current-tracks/audio/id', aid)
            cmd('set_property', 'aid', 'no')
            wait(player, 'current-tracks/audio', None)
            setting('aid', ids[1])
            wait(player, 'audio-params', lambda a: a and a['samplerate'] > 0)
            stats.append('two-dubs=2>1>off>2')
        elif name == 'frame-review':
            # 初始定位的 seeking 标志可能晚于 time-pos 更新；未结束时会吞掉逐帧命令。
            wait(player, 'seeking', False)
            cmd('frame-back-step')
            before = wait(player, 'time-pos', lambda p: p is not None and 0.9 < p < 1)
            wait(player, 'seeking', False)
            cmd('frame-step')
            after = wait(player, 'time-pos', lambda p: p is not None and p > before)
            assert abs(after - 1) < .01 and player.get('pause')
            stats.append('frame-review=previous>current paused')
        elif name == 'menu-cancel':
            cmd('script-message-to', 'uosc', 'show-submenu', '画面 > 窗口')
            wait(player, MENU + 'context/path', '画面 > 窗口')
            cmd('keypress', 'DOWN')
            wait(player, MENU + 'context/title', '关闭')
            for parent in ['画面', '{root}']:
                cmd('keypress', 'ESC')
                wait(player, MENU + 'context/path', parent)
            cmd('keypress', 'ESC')
            wait(player, MENU + 'type', None)
            assert player.get('time-pos') == 1 and player.get('pause')
            cmd('keypress', 'SPACE')
            wait(player, 'pause', False)
            cmd('keypress', 'SPACE')
            wait(player, 'pause', True)
            stats.append('menu=cancel seek=unchanged space=restored')
        elif name == 'auto-neighbors':
            # 直接打开目录中间一集时，按集号补齐前后条目并保留当前项。
            wait(player, 'playlist-count', 3)
            expected = ['Show.S01E01.mkv', 'Show.S01E02.mkv', 'Show.S01E03.mkv']
            assert [Path(x['filename']).name for x in player.get('playlist')] == expected
            wait(player, 'playlist-pos', 1)
            assert player.get('filename') == expected[1]
            cmd('playlist-prev', 'force')
            wait(player, 'filename', expected[0])
            player.wait_video()
            wait(player, 'playlist-count', 3)
            stats.append('neighbors=1,2,3 current=2 previous=1')
        elif name == 'playlist-shuffle-restore':
            # 重建四个不同片源，先验证核心打乱与恢复，再覆盖播放列表脚本的真实入口。
            load_media(sample)
            wait(player, 'playlist-count', 1)
            for path in (episodes / 'Show.S01E02.mkv', episodes / 'Show.S01E03.mkv', video):
                cmd('loadfile', str(path), 'append')
            wait(player, 'playlist-count', 4)
            expected_names = [sample.name, 'Show.S01E02.mkv', 'Show.S01E03.mkv', video.name]
            entries = wait(player, 'playlist', lambda items: items and [
                Path(item['filename']).name for item in items] == expected_names)
            original_ids = [item['id'] for item in entries]
            # 避开随机结果恰好保持原序的情况，确保恢复动作面对真实变化。
            for _ in range(8):
                cmd('playlist-shuffle')
                shuffled = wait(player, 'playlist', lambda items: items and sorted(
                    item['id'] for item in items) == sorted(original_ids))
                shuffled_names = [Path(item['filename']).name for item in shuffled]
                if shuffled_names != expected_names:
                    break
                cmd('playlist-unshuffle')
                wait(player, 'playlist', lambda items: items and [
                    item['id'] for item in items] == original_ids)
            else:
                raise AssertionError('打乱未改变播放列表顺序')
            current_pos = player.get('playlist-pos')
            assert current_pos is not None and 0 <= current_pos < len(shuffled)
            assert shuffled[current_pos]['id'] == original_ids[0]
            wait(player, 'filename', sample.name)
            cmd('playlist-unshuffle')
            restored = wait(player, 'playlist', lambda items: items and [
                item['id'] for item in items] == original_ids)
            assert [Path(item['filename']).name for item in restored] == expected_names
            wait(player, 'playlist-pos', 0)
            wait(player, 'filename', sample.name)
            # 脚本入口在打乱后还会调整当前项；随后调用恢复仍应还原最初次序。
            cmd('playlist-play-index', 1)
            wait(player, 'playlist-pos', 1)
            wait(player, 'filename', 'Show.S01E02.mkv')
            player.wait_video()
            wait(player, 'seeking', False)
            cmd('script-message', 'playlistmanager', 'shuffle')
            wait(player, 'playlist-pos', 0)
            managed = wait(player, 'playlist', lambda items: items and len(items) == 4 and sorted(
                item['id'] for item in items) == sorted(original_ids))
            wait(player, 'filename', Path(managed[0]['filename']).name)
            player.wait_video()
            wait(player, 'seeking', False)
            cmd('playlist-unshuffle')
            managed_restored = wait(player, 'playlist', lambda items: items and [
                item['id'] for item in items] == original_ids)
            assert [Path(item['filename']).name for item in managed_restored] == expected_names
            stats.append('shuffle=changed current=kept undo=exact manager=permute manager-undo=exact')
            setting('pause', True)
            load_media(sample)
            wait(player, 'playlist-count', 1)
            wait(player, 'playlist-pos', 0)
        elif name == 'playlist-duplicate-paths':
            # 同一路径允许多次入队，定位、删除和打乱恢复都必须以条目身份为准。
            load_media(sample)
            wait(player, 'playlist-count', 1)
            second = episodes / 'Show.S01E02.mkv'
            for path in (sample, second, sample):
                cmd('loadfile', str(path), 'append')
            wait(player, 'playlist-count', 4)
            expected_names = [sample.name, sample.name, second.name, sample.name]
            entries = wait(player, 'playlist', lambda items: items and [
                Path(item['filename']).name for item in items] == expected_names)
            original_ids = [item['id'] for item in entries]
            assert len(set(original_ids)) == 4
            # 重复路径也要能随核心打乱并精确恢复为原来的条目序列。
            for _ in range(8):
                cmd('playlist-shuffle')
                shuffled = wait(player, 'playlist', lambda items: items and sorted(
                    item['id'] for item in items) == sorted(original_ids))
                if [item['id'] for item in shuffled] != original_ids:
                    break
                cmd('playlist-unshuffle')
                wait(player, 'playlist', lambda items: items and [
                    item['id'] for item in items] == original_ids)
            else:
                raise AssertionError('重复路径列表打乱未改变条目次序')
            cmd('playlist-unshuffle')
            wait(player, 'playlist', lambda items: items and [
                item['id'] for item in items] == original_ids)
            # 切换到末尾同路径条目后，删除另一重复项不得误删当前项。
            cmd('playlist-play-index', 3)
            wait(player, 'playlist-pos', 3)
            wait(player, 'time-pos', lambda value: value is not None and value < .5)
            player.wait_video()
            wait(player, 'seeking', False)
            selected_id = original_ids[3]
            assert player.get('playlist')[3]['id'] == selected_id
            cmd('playlist-remove', 1)
            wait(player, 'playlist-count', 3)
            wait(player, 'playlist-pos', 2)
            remaining = wait(player, 'playlist', lambda items: items and [
                item['id'] for item in items] == [original_ids[0], original_ids[2], original_ids[3]])
            assert [Path(item['filename']).name for item in remaining] == [
                sample.name, second.name, sample.name]
            assert remaining[2]['id'] == selected_id and player.get('filename') == sample.name
            # 在两条同路径条目之间前进和后退，确认不是按文件名吸附到第一条。
            cmd('playlist-play-index', 0)
            wait(player, 'playlist-pos', 0)
            wait(player, 'time-pos', lambda value: value is not None and value < .5)
            player.wait_video()
            wait(player, 'seeking', False)
            cmd('playlist-next', 'force')
            wait(player, 'playlist-pos', 1)
            wait(player, 'filename', second.name)
            player.wait_video()
            wait(player, 'seeking', False)
            assert player.get('playlist')[1]['id'] == original_ids[2]
            cmd('playlist-next', 'force')
            wait(player, 'playlist-pos', 2)
            wait(player, 'filename', sample.name)
            player.wait_video()
            wait(player, 'seeking', False)
            assert player.get('playlist')[2]['id'] == selected_id
            cmd('playlist-prev', 'force')
            wait(player, 'playlist-pos', 1)
            wait(player, 'filename', second.name)
            player.wait_video()
            wait(player, 'seeking', False)
            assert player.get('playlist')[1]['id'] == original_ids[2]
            stats.append('duplicates=4 ids=distinct undo=exact remove=by-index nav=exact')
            setting('pause', True)
            load_media(sample)
            wait(player, 'playlist-count', 1)
            wait(player, 'playlist-pos', 0)
        elif name == 'playlist-remove-current':
            # 播放中移除当前项应前移到下一条，并保留原次序与实际播放状态。
            load_media(sample)
            wait(player, 'playlist-count', 1)
            second = episodes / 'Show.S01E02.mkv'
            third = episodes / 'Show.S01E03.mkv'
            for path in (second, third):
                cmd('loadfile', str(path), 'append')
            wait(player, 'playlist-count', 3)
            expected_names = [sample.name, second.name, third.name]
            entries = wait(player, 'playlist', lambda items: items and [
                Path(item['filename']).name for item in items] == expected_names)
            original_ids = [item['id'] for item in entries]
            cmd('playlist-play-index', 1)
            wait(player, 'playlist-pos', 1)
            wait(player, 'filename', second.name)
            player.wait_video()
            wait(player, 'seeking', False)
            seek(2.0)
            setting('pause', False)
            wait(player, 'time-pos', lambda value: value is not None and value > 2.15)
            cmd('playlist-remove', 1)
            wait(player, 'playlist-count', 2)
            wait(player, 'filename', third.name)
            player.wait_video()
            wait(player, 'seeking', False)
            wait(player, 'time-pos', lambda value: value is not None and value > .15)
            remaining = player.get('playlist')
            assert [item['id'] for item in remaining] == [original_ids[0], original_ids[2]]
            assert player.get('playlist-pos') == 1 and player.get('pause') is False
            # 移除队首当前项同样应继续下一条，而不是保留已删除的条目。
            cmd('playlist-play-index', 0)
            wait(player, 'playlist-pos', 0)
            wait(player, 'filename', sample.name)
            player.wait_video()
            wait(player, 'seeking', False)
            setting('pause', True)
            seek(1.0)
            setting('pause', False)
            wait(player, 'time-pos', lambda value: value is not None and value > 1.25)
            cmd('playlist-remove', 0)
            wait(player, 'playlist-count', 1)
            wait(player, 'filename', third.name)
            player.wait_video()
            wait(player, 'seeking', False)
            wait(player, 'time-pos', lambda value: value is not None and value > .15)
            assert [item['id'] for item in player.get('playlist')] == [original_ids[2]]
            assert player.get('playlist-pos') == 0 and player.get('pause') is False
            stats.append('remove-current=middle>next,head>next playback=continued')
            setting('pause', True)
            load_media(sample)
            wait(player, 'playlist-count', 1)
            wait(player, 'playlist-pos', 0)
        elif name == 'playlist-append-playing':
            # 播放中追加不得重新加载当前项；同路径追加仍需生成独立可切换的条目。
            load_media(sample)
            wait(player, 'playlist-count', 1)
            seek(1.0)
            setting('pause', False)
            wait(player, 'time-pos', lambda value: value is not None and value > 1.25)
            original_id = player.get('playlist')[0]['id']
            before = player.get('time-pos')
            second = episodes / 'Show.S01E02.mkv'
            cmd('loadfile', str(second), 'append')
            wait(player, 'playlist-count', 2)
            assert player.get('playlist-pos') == 0 and player.get('pause') is False
            assert player.get('playlist')[0]['id'] == original_id
            assert player.get('filename') == sample.name
            assert player.get('time-pos') >= before - .05
            cmd('loadfile', str(sample), 'append')
            wait(player, 'playlist-count', 3)
            expected_names = [sample.name, second.name, sample.name]
            entries = wait(player, 'playlist', lambda items: items and [
                Path(item['filename']).name for item in items] == expected_names)
            appended_ids = [item['id'] for item in entries]
            assert len(set(appended_ids)) == 3 and appended_ids[0] == original_id
            assert player.get('playlist-pos') == 0 and player.get('pause') is False
            assert player.get('filename') == sample.name
            assert player.get('time-pos') >= before - .05
            wait(player, 'time-pos', lambda value: value is not None and value > before + .25)
            # 暂停后依次切到追加项，第二个同路径副本必须保持独立身份。
            setting('pause', True)
            cmd('playlist-next', 'force')
            wait(player, 'playlist-pos', 1)
            wait(player, 'filename', second.name)
            player.wait_video()
            wait(player, 'seeking', False)
            assert player.get('playlist')[1]['id'] == appended_ids[1]
            cmd('playlist-next', 'force')
            wait(player, 'playlist-pos', 2)
            wait(player, 'filename', sample.name)
            player.wait_video()
            wait(player, 'seeking', False)
            assert player.get('playlist')[2]['id'] == appended_ids[2]
            cmd('playlist-prev', 'force')
            wait(player, 'playlist-pos', 1)
            wait(player, 'filename', second.name)
            player.wait_video()
            wait(player, 'seeking', False)
            stats.append('append-playing=kept duplicate=distinct tail=ordered')
            setting('pause', True)
            load_media(sample)
            wait(player, 'playlist-count', 1)
            wait(player, 'playlist-pos', 0)
        elif name == 'sub-swap-remove':
            # 外挂主副字幕互换后分别撤掉主轨与副轨，剩余字幕应留在互换后的角色中。
            def fresh_swap(path):
                previous = (player.get('user-data/subtitle-matcher/state') or {}).get('generation', 0)
                cmd('loadfile', str(path), 'replace')
                wait(
                    player, 'user-data/subtitle-matcher/state',
                    lambda state: isinstance(state, dict) and state.get('loaded') is True
                    and state.get('generation') != previous
                    and Path(str(state.get('path') or '')).resolve() == path.resolve(),
                )
                player.wait_video()
                wait(player, 'seeking', False)
                wait(
                    player, 'track-list',
                    lambda tracks: not any(
                        track.get('type') == 'sub' and track.get('external')
                        for track in (tracks or [])
                    ),
                )

            def external_swap(path):
                target = path.name

                def matches(track):
                    return track.get('type') == 'sub' and track.get('external') \
                        and Path(str(track.get('external-filename') or '').replace('\\', '/')).name == target

                tracks = wait(player, 'track-list', lambda items: any(matches(track) for track in (items or [])))
                return next(track['id'] for track in tracks if matches(track))

            fresh_swap(sample)
            cmd('sub-add', str(subtitles / 'chs.srt'), 'auto')
            chs = external_swap(subtitles / 'chs.srt')
            cmd('sub-add', str(subtitles / 'eng.srt'), 'auto')
            eng = external_swap(subtitles / 'eng.srt')
            cmd('set_property', 'sid', chs)
            cmd('set_property', 'secondary-sid', eng)
            wait(player, 'current-tracks/sub/id', chs)
            wait(player, 'current-tracks/sub2/id', eng)
            cmd('script-message-to', 'subtitle_matcher', 'swap-primary-secondary')
            wait(player, 'sid', eng)
            wait(player, 'secondary-sid', chs)
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict)
                and state.get('primary_sid') == eng and state.get('secondary_sid') == chs
                and state.get('primary_kind') == 'eng' and state.get('secondary_kind') == 'hans',
            )
            cmd('sub-remove', eng)
            wait(player, 'track-list', lambda tracks: all(track.get('id') != eng for track in (tracks or [])))
            # 移除当前主轨后显式停用主字幕，确认剩下的副轨没有随主轨一起丢失。
            cmd('set_property', 'sid', 'no')
            wait(player, 'sid', lambda value: value in (False, 'no'))
            wait(player, 'current-tracks/sub2/id', chs)
            assert sum(
                1 for track in player.get('track-list') or []
                if track.get('type') == 'sub' and track.get('external')
            ) == 1
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict)
                and state.get('primary_sid') == 0 and state.get('secondary_sid') == chs
                and state.get('active') is True,
            )
            cmd('sub-add', str(subtitles / 'cht.srt'), 'auto')
            cht = external_swap(subtitles / 'cht.srt')
            cmd('set_property', 'sid', cht)
            wait(player, 'sid', cht)
            wait(player, 'current-tracks/sub2/id', chs)
            cmd('script-message-to', 'subtitle_matcher', 'swap-primary-secondary')
            wait(player, 'sid', chs)
            wait(player, 'secondary-sid', cht)
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict)
                and state.get('primary_sid') == chs and state.get('secondary_sid') == cht
                and state.get('primary_kind') == 'hans' and state.get('secondary_kind') == 'hant',
            )
            cmd('sub-remove', cht)
            wait(player, 'track-list', lambda tracks: all(track.get('id') != cht for track in (tracks or [])))
            wait(player, 'sid', chs)
            wait(player, 'secondary-sid', lambda value: value in (False, 'no'))
            wait(player, 'current-tracks/sub2', None)
            assert sum(
                1 for track in player.get('track-list') or []
                if track.get('type') == 'sub' and track.get('external')
            ) == 1
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict)
                and state.get('primary_sid') == chs and state.get('secondary_sid') == 0
                and state.get('active') is False,
            )
            seek(1.0)
            assert player.get('duration') - player.get('time-pos') >= 1
            stats.append('swap=eng/hans remove-primary=hans-kept swap=hans/hant remove-secondary=hans-kept')
        elif name == 'sub-switch-reset':
            # 主副字幕的位置、字号、延迟与可见性改动不应带入下一片，旧片外挂轨也必须卸载干净。
            def fresh_switch(path):
                previous = (player.get('user-data/subtitle-matcher/state') or {}).get('generation', 0)
                cmd('loadfile', str(path), 'replace')
                wait(
                    player, 'user-data/subtitle-matcher/state',
                    lambda state: isinstance(state, dict) and state.get('loaded') is True
                    and state.get('generation') != previous
                    and Path(str(state.get('path') or '')).resolve() == path.resolve(),
                )
                player.wait_video()
                wait(player, 'seeking', False)
                wait(
                    player, 'track-list',
                    lambda tracks: not any(
                        track.get('type') == 'sub' and track.get('external')
                        for track in (tracks or [])
                    ),
                )

            def external_switch(path):
                target = path.name

                def matches(track):
                    return track.get('type') == 'sub' and track.get('external') \
                        and Path(str(track.get('external-filename') or '').replace('\\', '/')).name == target

                tracks = wait(player, 'track-list', lambda items: any(matches(track) for track in (items or [])))
                return next(track['id'] for track in tracks if matches(track))

            fresh_switch(sample)
            # 首轮记录媒体默认字幕样式，后续轮次仍用同一基线核对，避免进程残留污染参考。
            if i == 0:
                reset_defaults = {
                    key: player.get(key) for key in (
                        'sub-delay', 'secondary-sub-delay',
                        'sub-pos', 'secondary-sub-pos',
                        'sub-scale', 'secondary-sub-scale',
                    )
                }
            cmd('sub-add', str(subtitles / 'chs.srt'), 'auto')
            chs = external_switch(subtitles / 'chs.srt')
            cmd('sub-add', str(subtitles / 'eng.srt'), 'auto')
            eng = external_switch(subtitles / 'eng.srt')
            cmd('set_property', 'sid', chs)
            cmd('set_property', 'secondary-sid', eng)
            wait(player, 'current-tracks/sub/id', chs)
            wait(player, 'current-tracks/sub2/id', eng)
            for key, value in (
                ('sub-delay', .4), ('secondary-sub-delay', -.2),
                ('sub-pos', 90), ('secondary-sub-pos', 88),
                ('sub-scale', .9), ('secondary-sub-scale', .78),
                ('sub-visibility', True), ('secondary-sub-visibility', False),
            ):
                cmd('set_property', key, value)
            wait(player, 'sub-delay', lambda value: value is not None and abs(float(value) - .4) < .01)
            wait(player, 'secondary-sub-delay', lambda value: value is not None and abs(float(value) + .2) < .01)
            before_switch = wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict) and state.get('loaded') is True
                and state.get('primary_sid') == chs and state.get('secondary_sid') == eng,
            )
            generation = before_switch.get('generation')
            cmd('script-message-to', 'subtitle_matcher', 'swap-primary-secondary')
            wait(player, 'sid', eng)
            wait(player, 'secondary-sid', chs)
            wait(player, 'sub-delay', lambda value: value is not None and abs(float(value) + .2) < .01)
            wait(player, 'secondary-sub-delay', lambda value: value is not None and abs(float(value) - .4) < .01)
            cmd('set_property', 'sub-visibility', False)
            wait(player, 'sub-visibility', False)
            load_media(episodes / 'Show.S01E02.mkv')
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict) and state.get('loaded') is True
                and state.get('generation') != generation
                and Path(str(state.get('path') or '')).name == 'Show.S01E02.mkv',
            )
            wait(player, 'secondary-sid', lambda value: value in (False, 'no'))
            wait(player, 'current-tracks/sub2', None)
            assert not any(
                track.get('type') == 'sub' and track.get('external')
                for track in player.get('track-list') or []
            )
            # 换片后核对主副字幕各自的基准值。
            for key, expected in reset_defaults.items():
                value = player.get(key)
                assert value is not None and abs(float(value) - float(expected)) < .01, (key, value, expected)
            assert player.get('sub-visibility') is True
            assert player.get('secondary-sub-visibility') is True
            cmd('sub-add', str(subtitles / 'cht.srt'), 'select')
            cht = external_switch(subtitles / 'cht.srt')
            cmd('sub-add', str(subtitles / 'eng.srt'), 'auto')
            eng2 = external_switch(subtitles / 'eng.srt')
            cmd('set_property', 'sid', cht)
            cmd('set_property', 'secondary-sid', eng2)
            wait(player, 'current-tracks/sub/id', cht)
            wait(player, 'current-tracks/sub2/id', eng2)
            cmd('script-message-to', 'subtitle_matcher', 'swap-primary-secondary')
            wait(player, 'sid', eng2)
            wait(player, 'secondary-sid', cht)
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict)
                and state.get('primary_sid') == eng2 and state.get('secondary_sid') == cht
                and state.get('primary_kind') == 'eng' and state.get('secondary_kind') == 'hant',
            )
            seek(1.0)
            assert player.get('duration') - player.get('time-pos') >= 1
            stats.append('switch=secondary-cleared external=0 reset=delay-pos-scale-visibility fresh-swap=eng/hant')
        elif name == 'sub-manual-off':
            # 自动互补配对应尊重用户手动关闭或手选的角色轨，不能被刷新或新挂载字幕覆盖。
            def fresh_manual(path):
                previous = (player.get('user-data/subtitle-matcher/state') or {}).get('generation', 0)
                cmd('loadfile', str(path), 'replace')
                wait(
                    player, 'user-data/subtitle-matcher/state',
                    lambda state: isinstance(state, dict) and state.get('loaded') is True
                    and state.get('generation') != previous
                    and Path(str(state.get('path') or '')).resolve() == path.resolve(),
                )
                player.wait_video()
                wait(player, 'seeking', False)
                wait(
                    player, 'track-list',
                    lambda tracks: not any(
                        track.get('type') == 'sub' and track.get('external')
                        for track in (tracks or [])
                    ),
                )

            def external_manual(path):
                target = path.name

                def matches(track):
                    return track.get('type') == 'sub' and track.get('external') \
                        and Path(str(track.get('external-filename') or '').replace('\\', '/')).name == target

                tracks = wait(player, 'track-list', lambda items: any(matches(track) for track in (items or [])))
                return next(track['id'] for track in tracks if matches(track))

            def add_manual(path):
                cmd('sub-add', str(path), 'auto')
                return external_manual(path)

            # 每轮使用独立目录，防止上一轮新增的同名外挂被下一次 file-loaded 自动发现。
            area = work / f'manual-off-{i}'
            area.mkdir(parents=True, exist_ok=True)
            clip = area / 'Show.S01E01.mkv'
            shutil.copyfile(sample, clip)
            cmd('script-message-to', 'subtitle_matcher', 'set-auto-dual', 'off')
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict) and state.get('auto_dual') is False,
            )
            fresh_manual(clip)
            generation = player.get('user-data/subtitle-matcher/state').get('generation')
            chs = add_manual(subtitles / 'chs.srt')
            eng = add_manual(subtitles / 'eng.srt')
            sdh = add_manual(subtitles / 'sdh.srt')
            add_manual(subtitles / 'commentary.srt')
            bilingual = add_manual(subtitles / 'bilingual.srt')
            cmd('set_property', 'sid', chs)
            cmd('set_property', 'secondary-sid', 'no')
            wait(player, 'current-tracks/sub/id', chs)
            wait(player, 'secondary-sid', lambda value: value in (False, 'no'))
            cmd('script-message-to', 'subtitle_matcher', 'set-auto-dual', 'on')
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict) and state.get('auto_dual') is True
                and state.get('primary_sid') == chs and state.get('secondary_sid') == eng
                and state.get('secondary_kind') == 'eng' and state.get('secondary_role') == 'plain'
                and state.get('active') is True,
            )
            cmd('set_property', 'secondary-sid', 'no')
            wait(player, 'secondary-sid', lambda value: value in (False, 'no'))
            wait(player, 'current-tracks/sub2', None)
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict) and state.get('auto_dual') is True
                and state.get('primary_sid') == chs and state.get('secondary_sid') == 0
                and state.get('active') is False,
            )
            # 刷新时新增同名外挂轨，attached 变化给出确定完成点，随后核对手动关闭未被重开。
            shutil.copyfile(subtitles / 'cht.srt', area / 'Show.S01E01.cht.srt')
            cmd('script-message-to', 'subtitle_matcher', 'refresh')
            refreshed = wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict)
                and state.get('generation') == generation and state.get('attached') == 1,
            )
            assert refreshed.get('secondary_sid') == 0 and refreshed.get('active') is False, refreshed
            wait(player, 'secondary-sid', lambda value: value in (False, 'no'))
            wait(player, 'current-tracks/sub2', None)
            # 手动选择非 plain 的 SDH 副字幕属于显式状态，重新评估自动配对仍不得替换。
            cmd('set_property', 'secondary-sid', sdh)
            wait(player, 'current-tracks/sub2/id', sdh)
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict)
                and state.get('secondary_sid') == sdh and state.get('secondary_role') == 'sdh',
            )
            cmd('script-message-to', 'subtitle_matcher', 'set-auto-dual', 'off')
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict) and state.get('auto_dual') is False,
            )
            cmd('script-message-to', 'subtitle_matcher', 'set-auto-dual', 'on')
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict) and state.get('auto_dual') is True
                and state.get('secondary_sid') == sdh and state.get('secondary_role') == 'sdh',
            )
            # 手动关闭主副两条轨后，再评估自动配对也不应凭空恢复任何一条。
            cmd('set_property', 'secondary-sid', 'no')
            wait(player, 'secondary-sid', lambda value: value in (False, 'no'))
            cmd('set_property', 'sid', 'no')
            wait(player, 'sid', lambda value: value in (False, 'no'))
            wait(player, 'current-tracks/sub', None)
            cmd('script-message-to', 'subtitle_matcher', 'set-auto-dual', 'off')
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict) and state.get('auto_dual') is False,
            )
            cmd('script-message-to', 'subtitle_matcher', 'set-auto-dual', 'on')
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict) and state.get('auto_dual') is True
                and state.get('primary_sid') == 0 and state.get('secondary_sid') == 0
                and state.get('active') is False,
            )
            wait(player, 'current-tracks/sub2', None)
            # 双语单轨本身已含两种语言，不应再补一条互补副字幕。
            cmd('set_property', 'sid', bilingual)
            wait(player, 'current-tracks/sub/id', bilingual)
            cmd('script-message-to', 'subtitle_matcher', 'set-auto-dual', 'off')
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict) and state.get('auto_dual') is False,
            )
            cmd('script-message-to', 'subtitle_matcher', 'set-auto-dual', 'on')
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict) and state.get('auto_dual') is True
                and state.get('primary_sid') == bilingual and state.get('primary_kind') == 'bilingual'
                and state.get('secondary_sid') == 0 and state.get('active') is False,
            )
            wait(player, 'secondary-sid', lambda value: value in (False, 'no'))
            wait(player, 'current-tracks/sub2', None)
            seek(1.0)
            assert player.get('duration') - player.get('time-pos') >= 1
            stats.append('auto=eng/plain manual-off=kept refresh=attached1 sdh-manual=kept all-off=kept bilingual=no-pair')
        elif name == 'sub-reload-dual':
            # 互换后的外挂主字幕文件被替换后重载，应更新主字幕正文且保留副字幕、延迟与可见性。
            def fresh_reload(path):
                previous = (player.get('user-data/subtitle-matcher/state') or {}).get('generation', 0)
                cmd('loadfile', str(path), 'replace')
                wait(
                    player, 'user-data/subtitle-matcher/state',
                    lambda state: isinstance(state, dict) and state.get('loaded') is True
                    and state.get('generation') != previous
                    and Path(str(state.get('path') or '')).resolve() == path.resolve(),
                )
                player.wait_video()
                wait(player, 'seeking', False)
                wait(
                    player, 'track-list',
                    lambda tracks: not any(
                        track.get('type') == 'sub' and track.get('external')
                        for track in (tracks or [])
                    ),
                )

            def external_reload(path):
                target = path.name

                def matches(track):
                    return track.get('type') == 'sub' and track.get('external') \
                        and Path(str(track.get('external-filename') or '').replace('\\', '/')).name == target

                tracks = wait(player, 'track-list', lambda items: any(matches(track) for track in (items or [])))
                return next(track['id'] for track in tracks if matches(track))

            fresh_reload(sample)
            primary_file = work / 'eng.srt'
            secondary_file = work / 'chs.srt'
            shutil.copyfile(subtitles / 'eng.srt', primary_file)
            shutil.copyfile(subtitles / 'chs.srt', secondary_file)
            cmd('sub-add', str(primary_file), 'select')
            eng = external_reload(primary_file)
            cmd('sub-add', str(secondary_file), 'auto')
            chs = external_reload(secondary_file)
            cmd('set_property', 'sid', eng)
            cmd('set_property', 'secondary-sid', chs)
            wait(player, 'current-tracks/sub/id', eng)
            wait(player, 'current-tracks/sub2/id', chs)
            for key, value in (
                ('sub-delay', .3), ('secondary-sub-delay', -.2),
                ('sub-visibility', True), ('secondary-sub-visibility', True),
            ):
                cmd('set_property', key, value)
            wait(player, 'sub-delay', lambda value: value is not None and abs(float(value) - .3) < .01)
            wait(player, 'secondary-sub-delay', lambda value: value is not None and abs(float(value) + .2) < .01)
            seek(1.0)
            wait(player, 'sub-text', 'English subtitle sample')
            wait(player, 'secondary-sub-text', '简体字幕示例')
            cmd('script-message-to', 'subtitle_matcher', 'swap-primary-secondary')
            wait(player, 'sub-text', '简体字幕示例')
            wait(player, 'secondary-sub-text', 'English subtitle sample')
            wait(player, 'sub-delay', lambda value: value is not None and abs(float(value) + .2) < .01)
            wait(player, 'secondary-sub-delay', lambda value: value is not None and abs(float(value) - .3) < .01)
            shutil.copyfile(subtitles / 'cht.srt', secondary_file)
            cmd('script-message-to', 'subtitle_matcher', 'reload-external')
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict)
                and state.get('message') == '已重载外挂字幕：chs.srt',
            )
            wait(player, 'sub-text', '繁體字幕示例')
            wait(player, 'secondary-sub-text', 'English subtitle sample')
            wait(
                player, 'current-tracks/sub',
                lambda track: isinstance(track, dict) and track.get('external')
                and Path(str(track.get('external-filename') or '').replace('\\', '/')).name == 'chs.srt',
            )
            wait(
                player, 'current-tracks/sub2',
                lambda track: isinstance(track, dict) and track.get('external')
                and Path(str(track.get('external-filename') or '').replace('\\', '/')).name == 'eng.srt',
            )
            assert sum(
                1 for track in player.get('track-list') or []
                if track.get('type') == 'sub' and track.get('external')
            ) == 2
            value = player.get('sub-delay')
            assert value is not None and abs(float(value) + .2) < .01
            value = player.get('secondary-sub-delay')
            assert value is not None and abs(float(value) - .3) < .01
            assert player.get('sub-visibility') is True
            assert player.get('secondary-sub-visibility') is True
            wait(
                player, 'user-data/subtitle-matcher/state',
                lambda state: isinstance(state, dict)
                and state.get('primary_sid') == player.get('sid')
                and state.get('secondary_sid') == player.get('secondary-sid')
                and state.get('primary_kind') == 'hans' and state.get('secondary_kind') == 'eng'
                and state.get('active') is True,
            )
            seek(1.0)
            assert player.get('duration') - player.get('time-pos') >= 1
            stats.append('reload=primary-updated dual=kept delays=-0.20/0.30 visible=true')
        elif name == 'queue-eof-advance':
            first = episodes / 'Show.S01E01.mkv'
            second = episodes / 'Show.S01E02.mkv'
            if not player.get('user-data/uosc/auto-next'):
                wait(player, 'user-data/uosc/auto-next', False)
                select('导航', '自动连播')
                wait(player, 'user-data/uosc/auto-next', True)
                wait(player, 'keep-open', lambda v: v in (True, 'yes'))
                close_menu()
            assert player.get('keep-open') in (True, 'yes')
            if player.get('filename') != first.name:
                load_media(first)
            cmd('playlist-clear')
            cmd('loadfile', str(second), 'append')
            wait(player, 'playlist-count', 2)
            wait(player, 'playlist-pos', 0)
            cmd('seek', 23.0, 'absolute+exact')
            wait(player, 'time-pos', lambda v: v is not None and 21.5 <= v < 24)
            setting('pause', False)
            wait(player, 'filename', second.name)
            player.wait_video()
            wait(player, 'playlist-pos', 1)
            wait(player, 'eof-reached', False)
            setting('pause', True)
            wait(player, 'time-pos', lambda v: v is not None and 0 <= v < 2)
            assert player.get('duration') - player.get('time-pos') >= 1.5
            stats.append('auto-next=on eof=1>2')
        elif name == 'crossfile-prev-resume':
            first = episodes / 'Show.S01E01.mkv'
            second = episodes / 'Show.S01E02.mkv'
            third = episodes / 'Show.S01E03.mkv'
            if player.get('filename') != first.name:
                load_media(first)
            cmd('playlist-clear')
            cmd('loadfile', str(second), 'append')
            cmd('loadfile', str(third), 'append')
            wait(player, 'playlist-count', 3)
            wait(player, 'playlist-pos', 0)
            cmd('playlist-next', 'force')
            wait(player, 'filename', second.name)
            wait(player, 'playlist-pos', 1)
            player.wait_video()
            seek(6.0)
            setting('pause', False)
            wait(player, 'time-pos', lambda v: v is not None and v > 6.2)
            setting('pause', True)
            cmd('playlist-prev', 'force')
            wait(player, 'filename', first.name)
            wait(player, 'playlist-pos', 0)
            player.wait_video()
            wait(player, 'seeking', False)
            wait(player, 'time-pos', lambda v: v is not None and 0 <= v < 3)
            setting('pause', False)
            wait(player, 'time-pos', lambda v: v is not None and 0.2 < v < 4)
            setting('pause', True)
            assert player.get('duration') - player.get('time-pos') >= 1.5
            stats.append('cross-file=2>1 resumed')
        elif name == 'eof-loop-file':
            clip = FATE / 'finish/health/samples/video.mkv'
            if player.get('filename') != clip.name:
                load_media(clip)
            cmd('set_property', 'loop-file', 'inf')
            wait(player, 'loop-file', lambda v: v in ('inf', 'yes', True))
            seek(7.45)
            setting('pause', False)
            wait(player, 'time-pos', lambda v: v is not None and 0 <= v < 2.0)
            wait(player, 'eof-reached', False)
            setting('pause', True)
            cmd('set_property', 'loop-file', 'no')
            wait(player, 'loop-file', lambda v: v in ('no', False, None))
            seek(2.0)
            setting('pause', False)
            wait(player, 'time-pos', lambda v: v is not None and 2.1 < v < 3.0)
            setting('pause', True)
            wait(player, 'filename', clip.name)
            assert player.get('duration') - player.get('time-pos') >= 1.5
            stats.append('loop-file=eof-wrap>released')
        elif name == 'relative-seek-backtrack':
            clip = FATE / 'finish/health/samples/video.mkv'
            if player.get('filename') != clip.name:
                load_media(clip)
            seek(1.0)
            cmd('seek', 4.0, 'relative+exact')
            wait(player, 'time-pos', lambda v: v is not None and abs(v - 5.0) < .06)
            wait(player, 'seeking', False)
            cmd('seek', -3.0, 'relative+exact')
            wait(player, 'time-pos', lambda v: v is not None and abs(v - 2.0) < .06)
            wait(player, 'seeking', False)
            setting('pause', False)
            wait(player, 'time-pos', lambda v: v is not None and v > 2.15)
            setting('pause', True)
            assert player.get('duration') - player.get('time-pos') >= 1.5
            stats.append('seek=forward>back resume-ok')
        elif name == 'paused-speed-resume':
            clip = FATE / 'finish/health/samples/video.mkv'
            if player.get('filename') != clip.name:
                load_media(clip)
            seek(1.0)
            setting('speed', 1.5)
            frozen = player.get('time-pos')
            time.sleep(.15)
            assert abs(player.get('time-pos') - frozen) <= .04
            setting('pause', False)
            wait(player, 'time-pos', lambda v: v is not None and v > frozen + .2)
            setting('pause', True)
            held = player.get('time-pos')
            setting('speed', 0.5)
            time.sleep(.15)
            assert abs(player.get('time-pos') - held) <= .04
            setting('pause', False)
            wait(player, 'time-pos', lambda v: v is not None and v > held + .12)
            setting('pause', True)
            setting('speed', 1)
            assert player.get('duration') - player.get('time-pos') >= 1.5
            stats.append('speed=1.5>0.5>1 paused=stable')
        elif name == 'image-switch':
            picture = ROOT / 'portable_config/script-assets/idle-branding/default-icon.png'
            cmd('loadfile', str(picture), 'replace')
            wait(player, 'filename', picture.name)
            wait(player, 'current-tracks/video/image', True)
            wait(player, 'video-params/w', 1024)
            wait(player, 'video-params/h', 1024)
            wait(player, 'current-tracks/audio', None)
            wait(player, 'seeking', False)
            load_media(episodes / 'Show.S01E02.mkv')
            wait(player, 'current-tracks/video/image', False)
            wait(player, 'video-params/w', 160)
            wait(player, 'video-params/h', 90)
            wait(player, 'current-tracks/audio', lambda track: track is not None)
            wait(player, 'audio-params/samplerate', 48000)
            assert player.get('duration') - player.get('time-pos') > 1
            stats.append('image=image1024>video=160x90 audio=48000')
        elif name == 'audio-only-switch':
            load_media(music)
            wait(player, 'current-tracks/video', None)
            wait(player, 'audio-params/samplerate', 8000)
            wait(player, 'audio-params/channel-count', 1)
            wait(player, 'seeking', False)
            cmd('set_property', 'pause', False)
            wait(player, 'time-pos', lambda pos: pos is not None and pos > .25)
            cmd('set_property', 'pause', True)
            wait(player, 'pause', True)
            assert not player.get('video-params')
            load_media(episodes / 'Show.S01E01.mkv')
            wait(player, 'current-tracks/video', lambda track: track is not None)
            wait(player, 'video-params/w', 160)
            wait(player, 'video-params/h', 90)
            wait(player, 'audio-params/samplerate', 48000)
            assert player.get('duration') - player.get('time-pos') > 1
            stats.append('audio=8000/1ch>video=160x90 aac=48000')
        elif name == 'video-switch':
            load_media(FATE / 'feature-port/video/samples/sample-1s.mkv')
            wait(player, 'current-tracks/video/codec', 'ffv1')
            wait(player, 'video-params/w', 64)
            wait(player, 'video-params/h', 64)
            wait(player, 'video-params/pixelformat', 'yuv420p')
            wait(player, 'current-tracks/audio', None)
            load_media(episodes / 'Show.S01E02.mkv')
            wait(player, 'current-tracks/video/codec', 'h264')
            wait(player, 'video-params/w', 160)
            wait(player, 'video-params/h', 90)
            wait(player, 'current-tracks/audio', lambda track: track is not None)
            assert player.get('duration') - player.get('time-pos') > 1
            stats.append('video=ffv1-64x64>h264-160x90 audio=on')
        elif name == 'pixel-format-flow':
            load_media(video)
            wait(player, 'video-params/pixelformat', 'yuv420p')
            wait(player, 'video-params/w', 160)
            wait(player, 'video-params/h', 90)
            load_media(FATE / 'samples/cb1-cm4.mkv')
            wait(player, 'video-params/pixelformat', 'yuv420p10')
            wait(player, 'video-params/w', 320)
            wait(player, 'video-params/h', 192)
            load_media(video)
            wait(player, 'video-params/pixelformat', 'yuv420p')
            wait(player, 'video-params/w', 160)
            wait(player, 'video-params/h', 90)
            wait(player, 'current-tracks/audio', None)
            assert player.get('duration') - player.get('time-pos') > 1
            stats.append('pixel=yuv420p>yuv420p10>yuv420p')
        elif name == 'silent-video-flow':
            load_media(video)
            wait(player, 'video-params/pixelformat', 'yuv420p')
            wait(player, 'current-tracks/audio', None)
            wait(player, 'track-list', lambda tracks: tracks and
                 all(track['type'] != 'audio' for track in tracks))
            cmd('set_property', 'pause', False)
            wait(player, 'time-pos', lambda pos: pos is not None and pos > .3)
            cmd('set_property', 'pause', True)
            wait(player, 'pause', True)
            load_media(episodes / 'Show.S01E02.mkv')
            wait(player, 'current-tracks/audio', lambda track: track is not None)
            wait(player, 'audio-params/samplerate', 48000)
            wait(player, 'video-params/w', 160)
            assert player.get('duration') - player.get('time-pos') > 1
            stats.append('silent=no-audio>video=160x90 audio=48000')
        elif name == 'audio-off-restore':
            load_media(episodes / 'Show.S01E01.mkv')
            wait(player, 'current-tracks/audio', lambda track: track is not None)
            wait(player, 'audio-params/samplerate', 48000)
            # 每次播放检查都从稳定中段起跑，避免恰好从片尾剩余不足 0.25 秒。
            seek(1.0)
            original = player.get('aid')
            assert original not in (None, False, 'no'), original
            cmd('set_property', 'aid', 'no')
            wait(player, 'current-tracks/audio', None)
            wait(player, 'aid', lambda value: value in (False, 'no'))
            before = player.get('time-pos')
            cmd('set_property', 'pause', False)
            wait(player, 'time-pos', lambda pos: pos is not None and
                 before is not None and pos > before + .25)
            cmd('set_property', 'pause', True)
            wait(player, 'pause', True)
            wait(player, 'video-params/w', 160)
            cmd('set_property', 'aid', original)
            wait(player, 'current-tracks/audio/id', original)
            wait(player, 'audio-params/samplerate', 48000)
            seek(1.0)
            before = player.get('time-pos')
            cmd('set_property', 'pause', False)
            wait(player, 'time-pos', lambda pos: pos is not None and
                 before is not None and pos > before + .25)
            cmd('set_property', 'pause', True)
            wait(player, 'pause', True)
            load_media(episodes / 'Show.S01E02.mkv')
            wait(player, 'current-tracks/audio', lambda track: track is not None)
            assert player.get('duration') - player.get('time-pos') > 1
            stats.append('audio=on>off>on playback=continued video=160x90')
        elif name == 'interaction-stats-hotkey-pages':
            wait(player, 'user-data/stats/toggled', False)
            colors = {key: player.get(key) for key in ('brightness', 'contrast')}
            cmd('keypress', 'I')
            wait(player, 'user-data/stats/toggled', True)
            for page in (4, 1):
                cmd('keypress', str(page))
                wait(player, 'user-data/stats/page', page)
                layout = player.get('user-data/stats/layout')
                assert layout['canvas_height'] > 0 and layout['content_height'] > 0
                assert {key: player.get(key) for key in colors} == colors
            cmd('keypress', 'I')
            wait(player, 'user-data/stats/toggled', False)
            wait(player, 'user-data/stats/page', None)
            # 关闭面板后，数字键恢复正常调色。
            cmd('keypress', '4')
            wait(player, 'brightness', colors['brightness'] + 1)
            setting('brightness', colors['brightness'])
            stats.append('stats=on>page4>page1>off')
        elif name == 'interaction-menu-focus-restore':
            pos = player.get('time-pos')
            cmd('script-message-to', 'uosc', 'show-submenu', '着色器 > 专家库')
            wait(player, MENU + 'type', 'menu')
            wait(player, MENU + 'context/path', '着色器 > 专家库')
            wait(player, MENU + 'context/count', lambda v: v is not None and v > 2)
            cmd('keypress', 'HOME')
            wait(player, MENU + 'context/index', 1)
            wait(player, MENU + 'context/title', '收藏')
            cmd('keypress', 'DOWN')
            wait(player, MENU + 'context', lambda c: c and c.get('index', 1) > 1)
            cmd('keypress', 'UP')
            wait(player, MENU + 'context/index', 1)
            wait(player, MENU + 'context/title', '收藏')
            cmd('keypress', 'RIGHT')
            wait(player, MENU + 'context/path', '着色器 > 专家库 > 收藏')
            wait(player, MENU + 'context/count', lambda v: v is not None and v > 1)
            cmd('keypress', 'LEFT')
            wait(player, MENU + 'context/path', '着色器 > 专家库')
            wait(player, MENU + 'context/index', 1)
            wait(player, MENU + 'context/title', '收藏')
            cmd('keypress', 'END')
            last = wait(player, MENU + 'context', lambda c: c and c.get('index', 1) > 1
                        and c.get('title') != '收藏')
            cmd('keypress', 'DOWN')
            time.sleep(.15)
            held = player.get(MENU + 'context')
            assert player.get(MENU + 'type') == 'menu' and held['index'] == last['index'] \
                and held['title'] == last['title'], (last, held)
            cmd('keypress', 'UP')
            wait(player, MENU + 'context', lambda c: c and c.get('index', 1) < last['index'])
            assert player.get('pause') is True and abs(player.get('time-pos') - pos) < .01
            close_menu()
            start = player.get('time-pos')
            cmd('set_property', 'pause', False)
            pos = wait(player, 'time-pos', lambda v: v is not None and v > start + .35)
            duration = player.get('duration')
            assert duration is not None and duration - pos >= 1, (name, pos, duration)
            cmd('set_property', 'pause', True)
            wait(player, 'pause', True)
            stats.append('focus=home>down>up child=return clamp=last')
        elif name == 'interaction-keyboard-navigation':
            pos = player.get('time-pos')
            cmd('keypress', 'MENU')
            wait(player, MENU + 'type', 'menu')
            wait(player, MENU + 'context/path', '{root}')
            wait(player, MENU + 'context/count', lambda v: v is not None and v > 5)
            first = wait(player, MENU + 'context', lambda c: c and c.get('title'))
            first_title = first['title']
            cmd('keypress', 'END')
            last = wait(player, MENU + 'context', lambda c: c and c.get('index', 1) > 1
                        and c.get('title') != first_title)
            cmd('keypress', 'DOWN')
            time.sleep(.15)
            held = player.get(MENU + 'context')
            assert player.get(MENU + 'type') == 'menu' and held['index'] == last['index'] \
                and held['title'] == last['title'], (last, held)
            cmd('keypress', 'UP')
            wait(player, MENU + 'context', lambda c: c and c.get('index', 1) < last['index'])
            cmd('keypress', 'HOME')
            wait(player, MENU + 'context/index', 1)
            wait(player, MENU + 'context/title', first_title)
            cmd('keypress', 'ESC')
            wait(player, MENU + 'type', None)
            assert player.get('pause') is True and abs(player.get('time-pos') - pos) < .01
            start = player.get('time-pos')
            cmd('set_property', 'pause', False)
            pos = wait(player, 'time-pos', lambda v: v is not None and v > start + .35)
            duration = player.get('duration')
            assert duration is not None and duration - pos >= 1, (name, pos, duration)
            cmd('set_property', 'pause', True)
            wait(player, 'pause', True)
            stats.append('keyboard=menu>end clamp>up>home>esc')
        elif name == 'interaction-gamepad-virtual-nav':
            state_path = 'user-data/gamepad/state'
            initial = wait(player, state_path, lambda s: isinstance(s, dict) and s.get('available')
                           and s.get('active') and s.get('enabled') and s.get('mode') == 'play'
                           and s.get('context') == 'play')
            count = initial['virtual_presses']
            ignored = initial['ignored_events']
            assert player.get('pause') is True
            cmd('script-message-to', 'gamepad_navigation', 'press', 'a')
            wait(player, 'pause', False)
            wait(player, state_path, lambda s: s and s.get('virtual_presses') == count + 1
                 and s.get('last_action') == 'play_pause' and s.get('last_outcome') == 'executed')
            cmd('script-message-to', 'gamepad_navigation', 'press', 'a')
            wait(player, 'pause', True)
            wait(player, state_path, lambda s: s and s.get('virtual_presses') == count + 2
                 and s.get('last_action') == 'play_pause' and s.get('last_outcome') == 'executed')
            cmd('script-message-to', 'gamepad_navigation', 'press', 'start')
            wait(player, MENU + 'type', 'menu')
            wait(player, MENU + 'context/path', '{root}')
            wait(player, state_path, lambda s: s and s.get('virtual_presses') == count + 3
                 and s.get('mode') == 'ui' and s.get('context') == 'uosc-menu'
                 and s.get('last_action') == 'menu' and s.get('last_outcome') == 'executed')
            before = wait(player, MENU + 'context', lambda c: c and c.get('title'))
            cmd('script-message-to', 'gamepad_navigation', 'press', 'dpad_down')
            wait(player, MENU + 'context', lambda c: c and (c.get('index') != before.get('index')
                 or c.get('title') != before.get('title')))
            wait(player, state_path, lambda s: s and s.get('virtual_presses') == count + 4
                 and s.get('last_action') == 'direction_down' and s.get('last_key') == 'DOWN'
                 and s.get('last_scope') == 'ui' and s.get('last_outcome') == 'executed')
            cmd('script-message-to', 'gamepad_navigation', 'press', 'dpad_up')
            wait(player, MENU + 'context', lambda c: c and c.get('index') == before.get('index')
                 and c.get('title') == before.get('title'))
            wait(player, state_path, lambda s: s and s.get('virtual_presses') == count + 5
                 and s.get('last_action') == 'direction_up' and s.get('last_key') == 'UP'
                 and s.get('last_scope') == 'ui' and s.get('last_outcome') == 'executed')
            cmd('script-message-to', 'gamepad_navigation', 'press', 'b')
            wait(player, MENU + 'type', None)
            final_state = wait(player, state_path, lambda s: s and s.get('virtual_presses') == count + 6
                               and s.get('mode') == 'play' and s.get('context') == 'play'
                               and s.get('last_action') == 'back' and s.get('last_key') == 'ESC'
                               and s.get('last_scope') == 'ui' and s.get('last_outcome') == 'executed')
            assert final_state['ignored_events'] == ignored and player.get('pause') is True
            start = player.get('time-pos')
            cmd('set_property', 'pause', False)
            pos = wait(player, 'time-pos', lambda v: v is not None and v > start + .35)
            duration = player.get('duration')
            assert duration is not None and duration - pos >= 1, (name, pos, duration)
            cmd('set_property', 'pause', True)
            wait(player, 'pause', True)
            stats.append('gamepad=play-pause>menu>down>up>back')
        elif name == 'interaction-keybinding-cancel':
            applied = 'user-data/keybinding-manager/applied'
            wait(player, applied, lambda s: isinstance(s, dict) and s.get('version') == 1
                 and not s.get('commands'))
            cmd('script-message-to', 'keybinding_manager', 'open')
            wait(player, MENU + 'type', 'playback_keybindings')
            wait(player, MENU + 'context/count', lambda v: v is not None and v > 20)
            cmd('keypress', 'Ctrl+f')
            wait(player, MENU + 'context/searching', True)
            cmd('script-message-to', 'uosc', 'menu-action', 'search-query-update', '暂停')
            wait(player, MENU + 'context/count', 1)
            wait(player, MENU + 'context/title', '暂停／继续')
            cmd('keypress', 'ENTER')
            wait(player, MENU + 'type', 'playback_keybinding_detail')
            cmd('keypress', 'HOME')
            wait(player, MENU + 'context/title', '修改按键（安全托管）')
            cmd('keypress', 'ENTER')
            wait(player, MENU + 'type', 'playback_keybinding_capture')
            wait(player, MENU + 'context/title', '取消修改')
            cmd('keypress', 'ESC')
            wait(player, MENU + 'type', 'playback_keybinding_detail')
            wait(player, MENU + 'context/title', '修改按键（安全托管）')
            wait(player, applied, lambda s: isinstance(s, dict) and s.get('version') == 1
                 and not s.get('commands'))
            close_menu()
            cmd('keypress', 'SPACE')
            wait(player, 'pause', False)
            cmd('keypress', 'SPACE')
            wait(player, 'pause', True)
            start = player.get('time-pos')
            cmd('set_property', 'pause', False)
            pos = wait(player, 'time-pos', lambda v: v is not None and v > start + .35)
            duration = player.get('duration')
            assert duration is not None and duration - pos >= 1, (name, pos, duration)
            cmd('set_property', 'pause', True)
            wait(player, 'pause', True)
            stats.append('capture=esc-cancel detail=restored space=still-works')
        elif name == 'visual-menu-reset':
            core_keys = ('scale', 'cscale', 'dscale', 'scale-antiring', 'sigmoid-upscaling',
                         'deband', 'deband-threshold', 'deband-iterations', 'deband-grain')
            baseline = {key: player.get(key) for key in core_keys}
            baseline_shaders = list(player.get('glsl-shaders') or [])

            def visual_number(key, target):
                def matches(state):
                    values = state.get('values') if isinstance(state, dict) else None
                    if not isinstance(values, dict):
                        return False
                    try:
                        return abs(float(values.get(key)) - target) < 1e-9
                    except (TypeError, ValueError):
                        return False
                return matches

            def visual_text(key, target):
                def matches(state):
                    values = state.get('values') if isinstance(state, dict) else None
                    return isinstance(values, dict) and values.get(key) == target
                return matches

            select('画面 > 图像处理', '5500 K',
                   ('video-visual', visual_number('temperature', 5500)))
            select('画面 > 图像处理', '0.30',
                   ('video-visual', visual_number('detail', .3)))
            select('画面 > 图像处理', '0.030',
                   ('video-visual', visual_number('denoise', .03)))
            select('画面 > 图像处理', 'Spline36',
                   ('video-visual', visual_text('scale', 'spline36')))
            select('画面 > 图像处理', '0.6',
                   ('video-visual', visual_number('scale-antiring', .6)))

            cmd('script-message-to', 'uosc', 'show-submenu', '画面 > 图像处理')
            wait(player, MENU + 'context/path', '画面 > 图像处理')
            info = player.get(MENU + 'context')
            enabled_count = 0
            for _ in range(info['count']):
                if info['title'] == '开启':
                    enabled_count += 1
                    if enabled_count == 2:
                        break
                cmd('keypress', 'DOWN')
                last = info['index']
                info = wait(player, MENU + 'context', lambda value: value and value['index'] != last)
            assert enabled_count == 2 and info['title'] == '开启', info
            cmd('keypress', 'ENTER')
            wait(player, 'user-data/video-visual', visual_text('deband', 'yes'))
            wait(player, MENU + 'context',
                 lambda value: value and value['title'] == '开启' and value.get('active') is True
                 and value.get('icon') == 'radio_button_checked')
            close_menu()
            select('画面 > 图像处理', '64',
                   ('video-visual', visual_number('deband-threshold', 64)))

            state = wait(player, 'user-data/video-visual',
                         lambda value: isinstance(value, dict)
                         and (value.get('effects') or {}).get('active') is True)
            generated = [path for path in (player.get('glsl-shaders') or [])
                         if 'video-visual-' in path.replace('\\', '/')]
            assert len(generated) == 1, generated
            assert player.get('scale') == 'spline36'
            assert abs(float(player.get('scale-antiring')) - .6) < 1e-9
            assert player.get('deband') in (True, 'yes')
            assert int(player.get('deband-threshold')) == 64
            wait(player, 'vo-configured', True)

            select('画面 > 图像处理', '恢复视觉参数')
            close_menu()
            wait(player, 'user-data/video-visual',
                 lambda value: isinstance(value, dict) and not (value.get('values') or {})
                 and (value.get('effects') or {}).get('active') is False)
            wait(player, 'glsl-shaders',
                 lambda paths: not any('video-visual-' in path.replace('\\', '/') for path in (paths or [])))
            for key, original in baseline.items():
                wait(player, key, original)
            assert list(player.get('glsl-shaders') or []) == baseline_shaders
            stats.append('visual=temp+detail+denoise+scale+deband>reset-baseline')
        elif name == 'manual-upscale-ownership':
            cmd('vf', 'add', '@ext-keep:lavfi=[hflip]')
            cmd('change-list', 'glsl-shaders', 'append', '~~/shaders/color/color_alt_rgb.glsl')
            external_vf = wait(player, 'vf',
                               lambda filters: filters and any(f.get('label') == 'ext-keep' for f in filters))
            external_shaders = wait(player, 'glsl-shaders',
                                    lambda paths: paths and any(path.replace('\\', '/').endswith('color_alt_rgb.glsl')
                                                                for path in paths))

            cmd('script-message', 'quality-select', 'fsrcnnx')
            wait(player, 'user-data/quality',
                 lambda value: isinstance(value, dict)
                 and (value.get('active') or {}).get('shader') == 'fsrcnnx')
            wait(player, 'glsl-shaders',
                 lambda paths: paths and any(path.replace('\\', '/').endswith('color_alt_rgb.glsl')
                                             for path in paths)
                 and any('FSRCNNX_x2_8_0_4_1.glsl' in path.replace('\\', '/') for path in paths))
            assert player.get('vf') == external_vf

            cmd('script-message', 'quality-disable', 'shader-upscale')
            wait(player, 'user-data/quality',
                 lambda value: isinstance(value, dict)
                 and not (value.get('active') or {}).get('shader'))
            wait(player, 'glsl-shaders',
                 lambda paths: paths and any(path.replace('\\', '/').endswith('color_alt_rgb.glsl')
                                             for path in paths)
                 and not any('FSRCNNX' in path.replace('\\', '/') for path in paths))
            assert player.get('vf') == external_vf
            assert player.get('glsl-shaders') == external_shaders
            stats.append('manual-fsrcnnx=on>off extra-vf+shader=kept')
        elif name in ('split-clear-ownership', 'split-clear-ownership-d3d11'):
            cmd('vf', 'add', '@ext-hflip:lavfi=[hflip]')
            cmd('vf', 'add', 'vflip')
            cmd('change-list', 'glsl-shaders', 'append', '~~/shaders/color/color_alt_rgb.glsl')
            wait(player, 'vf', lambda filters: filters and len(filters) == 2)
            external_shaders = wait(
                player, 'glsl-shaders',
                lambda paths: paths and len(paths) == 1
                and paths[0].replace('\\', '/').endswith('color_alt_rgb.glsl'))

            cmd('script-message', 'quality-clear-filters')
            wait(player, 'vf', lambda filters: not filters)
            assert player.get('glsl-shaders') == external_shaders

            cmd('vf', 'add', '@post-clear:lavfi=[hflip]')
            kept_vf = wait(player, 'vf',
                           lambda filters: filters and len(filters) == 1
                           and filters[0].get('label') == 'post-clear')
            cmd('script-message', 'quality-clear-shaders')
            wait(player, 'glsl-shaders', lambda paths: not paths)
            assert player.get('vf') == kept_vf

            cmd('script-message', 'quality-clear-filters')
            wait(player, 'vf', lambda filters: not filters)
            stats.append('clear-vf=all shader=kept clear-shader=all vf=kept')
        elif name == 'orientation-filter-combo':
            import zlib

            shots = work / 'orientation-shots'
            shots.mkdir(exist_ok=True)

            def has_filter(name):
                return any(item.get('name') == name or item.get('label') == name
                           for item in (player.get('vf') or []))

            def redraw():
                seek(1.0)
                wait(player, 'seeking', False)
                wait(player, 'vo-configured', True)

            def shoot(stem):
                image = shots / (stem + '.png')
                if image.exists():
                    image.unlink()
                cmd('screenshot-to-file', str(image), 'video')
                deadline = time.monotonic() + 8
                while not image.exists() or image.stat().st_size < 24:
                    if time.monotonic() > deadline:
                        raise TimeoutError(image)
                    time.sleep(.025)
                data = image.read_bytes()
                assert data[:8] == b'\x89PNG\r\n\x1a\n'
                width = height = bit_depth = color_type = interlace = None
                chunks = []
                offset = 8
                while offset < len(data):
                    length = struct.unpack('>I', data[offset:offset + 4])[0]
                    kind = data[offset + 4:offset + 8]
                    payload = data[offset + 8:offset + 8 + length]
                    offset += 12 + length
                    if kind == b'IHDR':
                        width, height, bit_depth, color_type, _, _, interlace = struct.unpack(
                            '>IIBBBBB', payload)
                    elif kind == b'IDAT':
                        chunks.append(payload)
                    elif kind == b'IEND':
                        break
                assert bit_depth in (8, 16) and color_type in (2, 6) and interlace == 0, (
                    bit_depth, color_type, interlace)
                channels = 3 if color_type == 2 else 4
                sample_bytes = 1 if bit_depth == 8 else 2
                pixel_bytes = channels * sample_bytes
                stride = width * pixel_bytes
                raw = zlib.decompress(b''.join(chunks))
                assert len(raw) == (stride + 1) * height
                previous = bytearray(stride)
                rows = []
                offset = 0
                for _ in range(height):
                    filter_type = raw[offset]
                    offset += 1
                    row = bytearray(raw[offset:offset + stride])
                    offset += stride
                    for index in range(stride):
                        left = row[index - pixel_bytes] if index >= pixel_bytes else 0
                        above = previous[index]
                        upper_left = previous[index - pixel_bytes] if index >= pixel_bytes else 0
                        if filter_type == 0:
                            predictor = 0
                        elif filter_type == 1:
                            predictor = left
                        elif filter_type == 2:
                            predictor = above
                        elif filter_type == 3:
                            predictor = (left + above) // 2
                        elif filter_type == 4:
                            estimate = left + above - upper_left
                            left_distance = abs(estimate - left)
                            above_distance = abs(estimate - above)
                            corner_distance = abs(estimate - upper_left)
                            predictor = (left if left_distance <= above_distance
                                         and left_distance <= corner_distance
                                         else above if above_distance <= corner_distance
                                         else upper_left)
                        else:
                            raise AssertionError(filter_type)
                        row[index] = (row[index] + predictor) & 255
                    previous = row
                    if bit_depth == 8:
                        rows.append(bytes(row) if channels == 3 else b''.join(
                            row[index:index + 3] for index in range(0, stride, 4)))
                    else:
                        rgb = bytearray()
                        for pixel in range(width):
                            base = pixel * pixel_bytes
                            for channel in range(3):
                                value = (row[base + channel * 2] << 8) | row[base + channel * 2 + 1]
                                rgb.append((value * 255 + 32767) // 65535)
                        rows.append(bytes(rgb))
                return width, height, rows

            def flip_horizontal(rows):
                return [b''.join(row[index:index + 3]
                                 for index in range(len(row) - 3, -1, -3)) for row in rows]

            def mean_difference(left, right):
                assert len(left) == len(right) and all(len(a) == len(b) for a, b in zip(left, right))
                # NV12 的色度平面翻转后再上采样会有半像素相位差，方向判定比较亮度几何。
                total = 0
                for first, second in zip(left, right):
                    for index in range(0, len(first), 3):
                        ar, ag, ab = first[index:index + 3]
                        br, bg, bb = second[index:index + 3]
                        total += abs((299 * ar + 587 * ag + 114 * ab)
                                     - (299 * br + 587 * bg + 114 * bb))
                return total / (1000 * sum(len(row) // 3 for row in left))

            redraw()
            base = shoot('base')
            assert base[:2] == (160, 90)

            cmd('keypress', 'SHARP')
            wait(player, 'vf', lambda filters: filters and has_filter('hflip'))
            redraw()
            horizontal = shoot('hflip')
            assert horizontal[:2] == (160, 90)
            # 全幅镜像应只保留 8bit 采样舍入误差，错误方向会产生明显差异。
            assert mean_difference(horizontal[2], flip_horizontal(base[2])) <= 1.0
            assert mean_difference(horizontal[2], base[2]) > 1.0

            cmd('keypress', '@')
            wait(player, 'vf', lambda filters: filters and has_filter('vflip'))
            redraw()
            both = shoot('hvflip')
            assert both[:2] == (160, 90)
            assert mean_difference(both[2], flip_horizontal(base[2])[::-1]) <= 1.0
            assert mean_difference(both[2], base[2]) > 1.0

            cmd('script-message', 'quality-clear-filters')
            wait(player, 'vf', lambda filters: not filters)
            redraw()
            cleared = shoot('cleared')
            assert mean_difference(cleared[2], base[2]) <= 1.0

            cmd('keypress', 'CTRL+RIGHT')
            wait(player, 'video-rotate', 90)
            wait(player, 'video-out-params/rotate', 90)
            wait(player, 'seeking', False)
            rotated = shoot('rotate90')
            assert rotated[:2] == (90, 160)

            cmd('keypress', '@')
            wait(player, 'vf', lambda filters: filters and has_filter('vflip'))
            wait(player, 'video-rotate', 90)
            wait(player, 'video-out-params/rotate', 90)
            redraw()
            rotated_flip = shoot('rotate90-vflip')
            assert rotated_flip[:2] == (90, 160)

            cmd('keypress', 'Alt+BS')
            wait(player, 'video-rotate', 0)
            wait(player, 'video-out-params/rotate', 0)
            wait(player, 'seeking', False)
            assert has_filter('vflip')
            redraw()
            restored = shoot('rotate-reset-vflip')
            assert restored[:2] == (160, 90)
            assert mean_difference(restored[2], base[2][::-1]) <= 1.0
            assert mean_difference(restored[2], base[2]) > 1.0

            cmd('script-message', 'quality-clear-filters')
            wait(player, 'vf', lambda filters: not filters)
            redraw()
            final = shoot('final')
            assert mean_difference(final[2], base[2]) <= 1.0
            stats.append('orientation=hflip>hvflip>clear rotate=90>reset vf=kept')
        elif name == 'menu-shortcuts':
            config = Path(player.get('config-dir'))
            progress_prefs = config / 'script-opts/uosc.conf'
            themes = json.loads((ROOT / 'portable_config/script-opts/uosc-themes.json')
                                .read_text(encoding='utf-8'))['palettes']

            def read_prefs():
                deadline = time.monotonic() + 5
                while time.monotonic() < deadline:
                    try:
                        return progress_prefs.read_text(encoding='utf-8')
                    except (FileNotFoundError, PermissionError):
                        time.sleep(.025)
                raise TimeoutError(progress_prefs)

            def wait_prefs_contains(*needles):
                deadline = time.monotonic() + 5
                while time.monotonic() < deadline:
                    text = read_prefs()
                    if all(needle in text for needle in needles):
                        return text
                    time.sleep(.025)
                raise TimeoutError((progress_prefs, needles, read_prefs()))

            cmd('script-message-to', 'uosc', 'menu-appearance-set', 'menu_theme', 'obsidian')
            wait_prefs_contains('menu_theme=obsidian')

            def log_after(offset, text, timeout=8):
                deadline = time.monotonic() + timeout
                while time.monotonic() < deadline:
                    with player.log.open('rb') as log:
                        log.seek(offset)
                        if text.encode('utf-8') in log.read():
                            return
                    time.sleep(.025)
                raise TimeoutError(text)

            def wait_new_file(folder, before, timeout=20):
                deadline = time.monotonic() + timeout
                while time.monotonic() < deadline:
                    new = [path for path in folder.glob('*') if path not in before]
                    complete = [path for path in new if path.stat().st_size > 0]
                    if complete:
                        return complete[0]
                    time.sleep(.05)
                raise TimeoutError(folder)

            def probe(path):
                result = subprocess.check_output([
                    str(ROOT / 'runtimes/ffmpeg/ffprobe.exe'), '-v', 'error',
                    '-show_entries', 'format=duration:stream=codec_name,width,height',
                    '-of', 'json', str(path),
                ], text=True, encoding='utf-8', creationflags=subprocess.CREATE_NO_WINDOW)
                return json.loads(result)

            for root in ('打开', '文件', '导航', '画面', '视频', '音频', '字幕',
                         '着色器', '视频滤镜', '工具', '界面'):
                cmd('script-message-to', 'uosc', 'show-submenu', root)
                wait(player, MENU + 'context/path', root)
                wait(player, MENU + 'context/count', lambda value: value is not None and value > 0)
                close_menu()

            cmd('script-message-to', 'uosc', 'ui-appearance-theme', 'gulf-blue')
            wait(player, 'user-data/uosc/ui-color', 'theme')
            wait(player, 'user-data/uosc/ui-accent', '56E5F1')
            select('界面', '界面配色…')
            wait(player, MENU + 'type', 'ui-appearance')
            wait(player, MENU + 'context/count', lambda value: value is not None and value >= 14)
            info = player.get(MENU + 'context')
            cmd('keypress', 'HOME')
            wait(player, MENU + 'context/index', 2)
            titles = []
            info = player.get(MENU + 'context')
            while True:
                titles.append(info['title'])
                if info['index'] >= info['count']:
                    break
                cmd('keypress', 'DOWN')
                info = wait(player, MENU + 'context', lambda value: value and value['index'] > info['index'])
            preset_names = [palette.get('installerName', palette['name']) for palette in themes]
            assert all(name in titles for name in preset_names), (preset_names, titles)
            cmd('keypress', 'HOME')
            wait(player, MENU + 'context/index', 2)
            info = player.get(MENU + 'context')
            for _ in range(info['count']):
                if info['title'] == '熔岩橙':
                    break
                cmd('keypress', 'DOWN')
                last = info['index']
                info = wait(player, MENU + 'context', lambda value: value and value['index'] != last)
            assert info['title'] == '熔岩橙', info
            cmd('keypress', 'ENTER')
            wait(player, 'user-data/uosc/ui-color', 'theme')
            wait(player, 'user-data/uosc/ui-accent', 'FF6A3D')
            wait(player, 'user-data/uosc/ui-colors', lambda value: isinstance(value, dict)
                 and set(value.values()) == {'FF6A3D'})
            wait(player, MENU + 'context',
                 lambda value: value and value['title'] == '熔岩橙'
                 and value.get('active') is True and value.get('icon') == 'radio_button_checked')
            wait_prefs_contains('theme=lava-orange', 'ui_color=theme', 'menu_theme=obsidian')
            close_menu()

            for palette in themes:
                cmd('script-message-to', 'uosc', 'ui-appearance-theme', palette['id'])
                wait(player, 'user-data/uosc/ui-color', 'theme')
                wait(player, 'user-data/uosc/ui-accent', palette['accent'])

            cmd('script-message-to', 'uosc', 'menu-appearance-set', 'menu_theme', 'amber')
            cmd('script-message-to', 'uosc', 'ui-appearance-theme', 'gulf-blue')
            wait(player, 'user-data/uosc/ui-accent', '56E5F1')
            wait_prefs_contains('theme=gulf-blue', 'ui_color=theme', 'menu_theme=amber')

            cmd('script-message-to', 'uosc', 'ui-appearance-custom')
            wait(player, 'user-data/mpv/console/open', True)
            for key in '12,171,52':
                cmd('keypress', key)
            cmd('keypress', 'ENTER')
            wait(player, 'user-data/uosc/ui-color', '0CAB34')
            wait(player, 'user-data/uosc/ui-accent', '0CAB34')
            wait(player, 'user-data/uosc/ui-colors', lambda value: isinstance(value, dict)
                 and set(value.values()) == {'0CAB34'})
            wait(player, 'user-data/mpv/console/open', False)
            wait_prefs_contains('theme=gulf-blue', 'ui_color=0CAB34')

            cmd('script-message-to', 'uosc', 'ui-appearance-custom')
            wait(player, 'user-data/mpv/console/open', True)
            cmd('keypress', 'HOME')
            cmd('keypress', 'CTRL+k')
            for key in ('SHARP', 'a', 'b', 'c', 'd', 'e', 'f'):
                cmd('keypress', key)
            cmd('keypress', 'ENTER')
            wait(player, 'user-data/uosc/ui-color', 'ABCDEF')
            wait(player, 'user-data/uosc/ui-accent', 'ABCDEF')
            wait(player, 'user-data/mpv/console/open', False)

            cut_dir = config / 'files/cutfragments'
            cut_before = set(cut_dir.glob('*'))
            clip_start = 1.0 + i * .05
            clip_end = clip_start + .2
            seek(clip_start)
            offset = player.log.stat().st_size
            cmd('keypress', 'c')
            log_after(offset, 'Marked 00:00:01.')
            seek(clip_end)
            offset = player.log.stat().st_size
            cmd('keypress', 'c')
            log_after(offset, 'Trim file successfully created:', 20)
            clip = wait_new_file(cut_dir, cut_before)
            clip_info = probe(clip)
            clip_duration = float(clip_info['format']['duration'])
            assert .1 <= clip_duration <= .35, clip_info
            assert any(stream.get('codec_name') for stream in clip_info['streams']), clip_info

            offset = player.log.stat().st_size
            cmd('keypress', 'c')
            log_after(offset, 'Marked 00:00:01.')
            offset = player.log.stat().st_size
            select('工具 > 剪辑片段', '清除标记')
            log_after(offset, 'Cleared cut fragment')
            offset = player.log.stat().st_size
            cmd('keypress', 'a')
            log_after(offset, 'Audio capturing is disabled')
            offset = player.log.stat().st_size
            cmd('keypress', 'a')
            log_after(offset, 'Audio capturing is enabled')

            animated_dir = config / 'files/animated'
            animated_before = set(animated_dir.glob('*'))
            gif_start = 1.0 + i * .05
            gif_end = gif_start + .2
            seek(gif_start)
            offset = player.log.stat().st_size
            cmd('keypress', 'w')
            log_after(offset, 'GIF start:')
            seek(gif_end)
            offset = player.log.stat().st_size
            cmd('keypress', 'W')
            log_after(offset, 'GIF end:')
            offset = player.log.stat().st_size
            cmd('keypress', 'Ctrl+w')
            log_after(offset, '.gif created.', 20)
            gif = wait_new_file(animated_dir, animated_before)
            gif_info = probe(gif)
            assert any(stream.get('codec_name') == 'gif' for stream in gif_info['streams']), gif_info

            subtitle_before = set(animated_dir.glob('*'))
            offset = player.log.stat().st_size
            cmd('script-message-to', 'mpv_animated', 'make_animated_with_subtitles')
            log_after(offset, '.gif created.', 20)
            subtitle_gif = wait_new_file(animated_dir, subtitle_before)
            assert probe(subtitle_gif)['streams'][0]['codec_name'] == 'gif'

            select('打开 > 网络视频', '磁链信息')
            wait(player, 'user-data/torrent-info', lambda value: isinstance(value, dict)
                 and value.get('visible') is True and value.get('active') is False)
            cmd('script-message-to', 'mpv_torrserver', 'toggle-info')
            wait(player, 'user-data/torrent-info/visible', False)

            input_conf = (config / 'input.conf').read_text(encoding='utf-8')
            loaded = {Path(name).stem.replace('-', '_') for name in player.get(
                'user-data/config-script-loader/loaded') if name}
            loaded.update(('context_menu', 'mpv_torrserver'))
            targets = set()
            for line in input_conf.splitlines():
                if '#menu:' in line or '#!' in line:
                    targets.update(re.findall(r'script-message-to\s+(\S+)', line))
            assert targets <= loaded, (targets - loaded)
            key_commands = {}
            for line in input_conf.splitlines():
                match = re.match(r'^\s*(\S+)\s+([^#]+)', line)
                if not match or match.group(1).startswith('#'):
                    continue
                raw_key, command = match.groups()
                parts = raw_key.split('+')
                modifiers = {part.lower() for part in parts[:-1]}
                key = parts[-1]
                if len(key) == 1 and key.isupper():
                    modifiers.add('shift')
                    key = key.lower()
                canonical = '+'.join(sorted(modifiers | {key.lower()}))
                key_commands.setdefault(canonical, set()).add(command.strip())
            conflicts = {key: commands for key, commands in key_commands.items()
                         if len(commands) > 1}
            assert not conflicts, conflicts
            stats.append('menu=roots+ui presets=11 custom=RGB/HEX '
                         'clip=file gif=file>subs torrent=info shortcuts=no-conflict')
        elif name == 'ctrl-alt-case':
            bindings = {b['key']: b['cmd'] for b in player.get('input-bindings')
                        if b['section'] == 'default' and b['priority'] >= 0}
            for letter in 'rvctsbm':
                assert bindings['Ctrl+Alt+' + letter.upper()] == bindings['Ctrl+Alt+' + letter]
            for letter, prop, choices in [('b', 'mini-progress', ('yes', 'no')),
                                          ('m', 'time-display', ('total', 'remaining'))]:
                key = 'user-data/uosc/' + prop
                original = wait(player, key, lambda value: value in choices)
                cmd('keypress', 'Ctrl+Alt+' + letter.upper())
                wait(player, key, lambda value: value in choices and value != original)
                cmd('keypress', 'Ctrl+Alt+' + letter)
                wait(player, key, original)
            original_trc = player.get('target-trc')
            cmd('keypress', 'Ctrl+t')
            wait(player, 'target-trc', lambda value: value != original_trc)
            cmd('keypress', 'Ctrl+T')
            wait(player, MENU + 'type', 'reference-white')
            close_menu()
            for _ in range(3):
                if player.get('target-trc') == original_trc:
                    break
                cmd('keypress', 'Ctrl+t')
                time.sleep(.05)
            wait(player, 'target-trc', original_trc)
            stats.append('Ctrl+Alt=R,V,C,T,S,B,M progress=roundtrip time=roundtrip Ctrl+t=trc Ctrl+T=menu')
        elif name == 'cb1-controls':
            path = '画面 > 色彩'
            prefs = Path(player.get('config-dir')) / 'files/color-pipeline-preferences.json'
            def verify_details(route, white):
                cmd('set_property', 'user-data/quality-status', None)
                cmd('script-message', 'show-color-status')
                details = wait(player, 'user-data/quality-status', lambda d: d and d['view'] == 'quality-details')
                titles = [item['title'] for item in details['items']]
                assert '杜比视界防跳变　' + route in titles, titles
                assert any(t.startswith(white) for t in titles), titles
                assert not any('未报告 3FP' in t or '3FP SDR 映射目标' in t for t in titles), titles
                if route == 'CB1':
                    desktop_mode = player.get('user-data/display-color/mode')
                    assert any(t.startswith('SDR ACM 输出归一化') for t in titles) == (desktop_mode == 'wcg'), titles
                    if desktop_mode in ('wcg', 'hdr'):
                        encoding = '线性 scRGB' if desktop_mode == 'wcg' else 'sRGB'
                        assert 'CB1 参考曲线 Gamma 2.2，窗口交接 ' + encoding in titles, titles
                    assert '场景亮度：CB1 使用当帧杜比元数据' in titles, titles
                wait(player, MENU + 'type', 'quality-details')
                close_menu()

            # 样片由 cb1-stability.mkv 原码流重复三次封装，P8.1 标记使静态滤镜实际参与切换。
            def verify_guard(enabled):
                seek(1.125)
                offset = player.log.stat().st_size
                cmd('frame-step')
                wait(player, 'time-pos', lambda t: t and abs(t - 1.167) < .002)
                wait(player, 'pause', True)
                wait(player, 'video-target-params/cb1-mapping', 'sdr')
                with player.log.open('rb') as log:
                    log.seek(offset)
                    trace = log.read().decode('utf-8', errors='replace')
                assert 'CB1 SDR mapping:' in trace
                if not enabled:
                    assert 'CB1 stability pts=' not in trace
                    return
                frame = next(line for line in trace.splitlines() if 'CB1 stability pts=1.167000 ' in line)
                assert 'guard=1 measured=1' in frame
                return frame.split('curve=')[1]

            wait(player, 'user-data/color-target/pipeline', 'hq')
            wait(player, 'user-data/dv-map/mode', 'static')
            wait(player, 'video-out-params/colormatrix', 'bt.2020-ncl')
            cmd('keypress', 'Ctrl+Alt+R')
            wait(player, 'user-data/color-target/pipeline', 'standard')
            cmd('keypress', 'Ctrl+Alt+r')
            wait(player, 'user-data/color-target/pipeline', 'cb1')
            wait(player, 'user-data/dv-map/mode', 'dynamic')
            wait(player, 'video-target-params/cb1-mapping', 'sdr')
            wait(player, 'user-data/color-target/cb1_mapping', 'sdr')
            wait(player, 'cb1-stability', True)
            select(path, '杜比视界防跳变')
            wait(player, 'cb1-stability', False)
            wait(player, 'user-data/color-target/cb1_stability', False)
            assert json.loads(prefs.read_text(encoding='utf-8'))['stability'] is False
            wait(player, MENU + 'context/icon', 'radio_button_unchecked')
            verify_guard(False)
            cmd('keypress', 'ENTER')
            wait(player, 'cb1-stability', True)
            wait(player, MENU + 'context/icon', 'radio_button_checked')
            assert json.loads(prefs.read_text(encoding='utf-8'))['stability'] is True
            close_menu()
            curve = verify_guard(True)
            for mode in ('hq', 'standard'):
                cmd('keypress', 'Ctrl+Alt+R')
                wait(player, 'user-data/color-target/pipeline', mode)
            wait(player, 'user-data/dv-map/preference', 'static')
            cmd('script-message', 'color-custom', 'dvmap', 'mpv')
            wait(player, 'user-data/color-target/custom/dvmap', 'mpv')
            cmd('keypress', 'Ctrl+Alt+r')
            wait(player, 'user-data/color-target/pipeline', 'cb1')
            wait(player, 'video-target-params/cb1-mapping', 'sdr')
            wait(player, 'user-data/color-target/custom/dvmap', 'auto')
            cmd('script-message', 'color-custom', 'dvmap', 'cb1')
            wait(player, 'user-data/color-target/custom/dvmap', 'cb1')
            cmd('keypress', 'Ctrl+Alt+r')
            wait(player, 'user-data/color-target/pipeline', 'hq')
            wait(player, 'user-data/dv-map/mode', 'static')
            wait(player, 'user-data/color-target/custom/dvmap', 'auto')
            wait(player, 'cb1-sdr', False)
            assert json.loads(prefs.read_text(encoding='utf-8'))['custom']['dvmap'] == 'auto'
            # 独立选择杜比引擎时，主模式、静态偏好与两套白位分别保留。
            spec = CASES[name]
            cmd('script-message', 'color-select', 'sdr')
            cmd('script-message', 'reference-white-set', str(spec['hq_white']))
            wait(player, 'hq-3fp-sdr-peak', spec['hq_white'])
            cmd('script-message', 'color-custom', 'dvmap', 'cb1')
            wait(player, 'video-target-params/cb1-mapping', 'sdr')
            wait(player, 'user-data/dv-map/mode', 'dynamic')
            cmd('script-message', 'cb1-option', 'black', str(spec['black']))
            cmd('script-message', 'reference-white-set', str(spec['cb1_white']))
            wait(player, 'user-data/color-target/reference_control/cb1', 'sdr')
            wait(player, 'user-data/color-target/reference_control/value', spec['cb1_white'])
            # 参考档决定调色曲线。交给 Windows 的编码取决于实际桌面状态。
            desktop_mode = player.get('user-data/display-color/mode')
            if desktop_mode in ('wcg', 'hdr'):
                wait(player, 'cb1-sdr-white', spec['cb1_white'])
                wait(player, 'user-data/color-target/reference_control/property', 'cb1-sdr-white')
                if desktop_mode == 'wcg':
                    wait(player, 'user-data/color-target/mode', 'sdr-acm')
                    wait(player, 'target-peak', 80)
                    wait(player, 'hdr-reference-white', 80)
                    wait(player, 'video-target-params/gamma', 'scrgb')
                    wait(player, 'video-target-params/pixelformat', 'rgba16hf')
                else:
                    wait(player, 'video-target-params/gamma', 'srgb')
            else:
                wait(player, 'hdr-reference-white', spec['cb1_white'])
                wait(player, 'target-peak', spec['cb1_white'])
                wait(player, 'target-trc', 'gamma2.2')
            wait(player, 'target-contrast', 40000)
            wait(player, 'video-target-params/dovi-stability', 'cb1')
            verify_details('CB1', f"CB1 SDR 参考白：{spec['cb1_white']} nit")
            cmd('script-message-to', 'uosc', 'reference-white-menu')
            wait(player, MENU + 'type', 'cb1-settings')
            close_menu()
            saved = json.loads(prefs.read_text(encoding='utf-8'))
            assert saved['pipeline'] == 'hq' and saved['custom']['sdr_white'] == spec['hq_white']
            assert saved['cb1']['white'] == spec['cb1_white'] and saved['cb1']['black'] == spec['black']
            cmd('script-message', 'color-custom', 'dvmap', 'auto')
            wait(player, 'user-data/dv-map/mode', 'static')
            wait(player, 'video-out-params/colormatrix', 'bt.2020-ncl')
            wait(player, 'hq-3fp-sdr-peak', spec['hq_white'])
            wait(player, 'video-target-params/dovi-stability', None)
            cmd('script-message-to', 'dv_map', 'dynamic')
            wait(player, 'video-out-params/colormatrix', 'dolbyvision')
            wait(player, 'video-target-params/dovi-stability', 'hq')
            wait(player, 'video-target-params/cb1-mapping', None)
            verify_details('HQ 转 SDR', f"杜比视界→SDR 映射白：{spec['hq_white']} nits")
            select(path, '杜比视界防跳变')
            wait(player, 'cb1-stability', False)
            wait(player, 'video-target-params/dovi-stability', None)
            cmd('keypress', 'ENTER')
            wait(player, 'video-target-params/dovi-stability', 'hq')
            close_menu()
            cmd('script-message-to', 'dv_map', 'static')
            wait(player, 'user-data/dv-map/mode', 'static')
            stats.append('pipeline=hq>standard>cb1>hq>standard>hq guard=off>on dvmap=auto curve=' + curve
                         + ' white=175>200>175 contrast=40000 guard-route=cb1>none>hq>none>hq details=cb1+hq')
        elif name == 'cb1-preferences':
            wait(player, 'cb1-stability', False)
            wait(player, 'user-data/color-target/cb1_stability', False)
            prefs = Path(player.get('config-dir')) / 'files/color-pipeline-preferences.json'
            if i == 0:
                cmd('keypress', '2')
                wait(player, 'user-data/color-target/custom/contrast', 1)
                assert json.loads(prefs.read_bytes())['stability'] is True
            setting('cb1-stability', True)
            wait(player, 'user-data/color-target/cb1_stability', True)
            cmd('script-message', 'cb1-stability', 'toggle')
            wait(player, 'user-data/color-target/cb1_stability', False)
            assert player.get('cb1-stability') is False and json.loads(prefs.read_bytes())['stability'] is False
            stats.append('command-line=off external=on toggle=off reopen=off')
        elif name == 'color-reference':
            state = 'user-data/color-target/'
            prefs = Path(player.get('config-dir')) / 'files/color-pipeline-preferences.json'

            def display(mode, hdr, peak=1000):
                cmd('set_property', 'user-data/display-info', {
                    'uid': 'fate-reference', 'hdr-status': 'on' if hdr else 'unsupported',
                    'hdr-supported': hdr, 'bit-depth': 10 if hdr else 8,
                    'max-luminance': peak, 'min-luminance': .005,
                })
                cmd('set_property', 'user-data/display-color', {
                    'mode': mode, 'identity': 'fate-reference', 'sdr_white_nits': 80,
                    'bits': 10 if hdr else 8,
                })

            def choose_reference(title):
                info = wait(player, MENU + 'context',
                            lambda value: value and value.get('type') == 'reference-white'
                            and value.get('count', 0) >= 8)
                for _ in range(info['count']):
                    if info['title'] == title:
                        break
                    cmd('keypress', 'DOWN')
                    last = info['index']
                    info = wait(player, MENU + 'context',
                                lambda value: value and value.get('type') == 'reference-white'
                                and value['index'] != last)
                assert info['title'] == title, info
                cmd('keypress', 'ENTER')

            def screenshot_brightness(label):
                # 暂停时仅改色彩属性可能只刷新 OSD，先步进一帧强制重算当前视频帧。
                before = player.get('time-pos')
                cmd('frame-step')
                wait(player, 'time-pos', lambda value: value is not None
                     and before is not None and value > before + 1e-5)
                wait(player, 'seeking', False)
                time.sleep(.1)
                image = work / f'color-reference-{i}-{label}.png'
                cmd('screenshot-to-file', str(image), 'window')
                deadline = time.monotonic() + 8
                while not image.exists() or image.stat().st_size == 0:
                    assert time.monotonic() < deadline
                    time.sleep(.03)
                width, height = struct.unpack('>II', image.read_bytes()[16:24])
                raw = subprocess.check_output([
                    str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-v', 'error', '-i', str(image),
                    '-frames:v', '1', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-',
                ], timeout=10, creationflags=subprocess.CREATE_NO_WINDOW)
                # 取画面中央一半，避开菜单遮罩、uosc 和 OSD；纯色块中心可能三通道均已饱和。
                pixels = []
                for y in range(height // 4, 3 * height // 4):
                    offset = (y * width + width // 4) * 3
                    pixels.extend(raw[offset:offset + (width // 2) * 3])
                return sum(pixels) / len(pixels)

            cmd('script-message', 'color-pipeline', 'hq')
            display('wcg', False)
            cmd('script-message', 'color-select', 'sdr')
            wait(player, state + 'mode', 'sdr-acm')
            wait(player, state + 'reference_control/kind', 'sdr')
            wait(player, state + 'reference_control/property', 'hq-3fp-sdr-peak')
            wait(player, state + 'reference_control/label', 'HDR→SDR 映射白')
            if i:
                # 上轮保留了自定义映射白，先验证跨轮保存，再显式回到自动。
                wait(player, state + 'reference_control/override', 130)
                wait(player, 'hq-3fp-sdr-peak', lambda value: float(value) == 130)
                cmd('script-message', 'reference-white-auto')
            wait(player, state + 'reference_control/override', 'auto')
            wait(player, 'hq-3fp-sdr-peak', lambda value: float(value) == 203)
            cmd('set_property', 'osd-level', 0)
            # 跨度足够的两个映射白位应改变高光压缩；1 nit 的差异不作为像素门槛。
            cmd('script-message', 'reference-white-set', '40')
            wait(player, 'hq-3fp-sdr-peak', lambda value: float(value) == 40)
            baseline_brightness = screenshot_brightness('sdr-40')
            select('画面 > HDR', '输出峰值／参考白…')
            wait(player, MENU + 'type', 'reference-white')
            close_menu()
            cmd('keypress', 'Ctrl+T')
            wait(player, MENU + 'type', 'reference-white')
            wait(player, MENU + 'context/path', '{root}')
            wait(player, MENU + 'context/count', lambda value: value and value >= 8)

            cmd('keypress', 'HOME')
            info = player.get(MENU + 'context')
            titles = []
            while True:
                titles.append(info['title'])
                if info['index'] >= info['count']:
                    break
                cmd('keypress', 'DOWN')
                info = wait(player, MENU + 'context',
                            lambda value: value and value['index'] > info['index'])
            assert {'+1 nit', '-1 nit', '+5 nit', '-5 nit', '+10 nit', '-10 nit',
                    '自动', '自定义…'} <= set(titles), titles
            close_menu()

            cmd('script-message', 'reference-white-set', '120')
            wait(player, 'hq-3fp-sdr-peak', lambda value: float(value) == 120)
            wait(player, state + 'reference_control/value', lambda value: float(value) == 120)
            wait(player, state + 'reference_control/override', 120)
            cmd('script-message', 'reference-white-set', '200')
            wait(player, 'hq-3fp-sdr-peak', lambda value: float(value) == 200)
            assert float(player.get('hdr-reference-white')) == 80
            changed_brightness = screenshot_brightness('sdr-200')
            assert abs(changed_brightness - baseline_brightness) > .5, (
                baseline_brightness, changed_brightness)
            cmd('script-message', 'reference-white-set', '120')
            wait(player, 'hq-3fp-sdr-peak', lambda value: float(value) == 120)
            cmd('keypress', 'Ctrl+Up')
            wait(player, 'hq-3fp-sdr-peak', lambda value: float(value) == 121)
            cmd('keypress', 'Ctrl+Down')
            wait(player, 'hq-3fp-sdr-peak', lambda value: float(value) == 120)

            cmd('script-message-to', 'uosc', 'reference-white-menu')
            wait(player, MENU + 'type', 'reference-white')
            time.sleep(.1)
            choose_reference('+1 nit')
            wait(player, 'hq-3fp-sdr-peak', lambda value: float(value) == 121)
            wait(player, MENU + 'type', 'reference-white')
            time.sleep(.1)
            close_menu()
            cmd('keypress', 'Ctrl+Down')
            wait(player, 'hq-3fp-sdr-peak', lambda value: float(value) == 120)

            cmd('script-message-to', 'uosc', 'reference-white-custom')
            wait(player, 'user-data/mpv/console/open', True)
            cmd('keypress', 'HOME')
            cmd('keypress', 'CTRL+k')
            for key in '130':
                cmd('keypress', key)
            cmd('keypress', 'ENTER')
            wait(player, 'hq-3fp-sdr-peak', lambda value: float(value) == 130)
            wait(player, 'user-data/mpv/console/open', False)
            cmd('script-message', 'reference-white-auto')
            wait(player, 'hq-3fp-sdr-peak', lambda value: float(value) == 203)
            wait(player, state + 'reference_control/override', 'auto')
            assert float(player.get('hdr-reference-white')) == 80
            cmd('script-message', 'reference-white-set', '130')
            wait(player, 'hq-3fp-sdr-peak', lambda value: float(value) == 130)

            display('hdr', True)
            cmd('script-message', 'color-select', 'hdr')
            wait(player, state + 'reference_control/kind', 'hdr')
            wait(player, state + 'reference_control/property', 'target-peak')
            wait(player, 'video-target-params/gamma', lambda value: value in ('scrgb', 'pq'))
            assert float(player.get('hdr-reference-white')) == 80
            cmd('script-message', 'reference-white-set', '850')
            wait(player, 'target-peak', lambda value: float(value) == 850)
            wait(player, state + 'reference_control/value', lambda value: float(value) == 850)
            assert float(player.get('hdr-reference-white')) == 80
            cmd('keypress', 'Ctrl+Up')
            wait(player, 'target-peak', lambda value: float(value) == 851)
            cmd('keypress', 'Ctrl+Down')
            wait(player, 'target-peak', lambda value: float(value) == 850)
            cmd('script-message', 'reference-white-auto')
            wait(player, 'target-peak', 'auto')
            wait(player, state + 'reference_control/override', 'auto')
            cmd('script-message', 'reference-white-set', '850')
            wait(player, 'target-peak', lambda value: float(value) == 850)

            display('wcg', False)
            cmd('script-message', 'color-select', 'sdr')
            wait(player, state + 'reference_control/kind', 'sdr')
            wait(player, 'hq-3fp-sdr-peak', lambda value: float(value) == 130)
            assert float(player.get('hdr-reference-white')) == 80
            display('hdr', True)
            cmd('script-message', 'color-select', 'hdr')
            wait(player, state + 'reference_control/kind', 'hdr')
            wait(player, 'target-peak', lambda value: float(value) == 850)
            saved = json.loads(prefs.read_text(encoding='utf-8'))['custom']
            assert saved['sdr_white'] == 130 and saved['hdr_peak'] == 850, saved
            stats.append('SDR=130 ACM-white=80 auto=203 HDR=850 Ctrl+T=menu step=+1/-1 custom=130 keys=Ctrl+Up/Down pixels=changed')
        elif name == 'color-save-conflict':
            # 先正常创建偏好，再占用文件，验证画面、菜单和磁盘一致回滚。
            import win32file
            prefs = Path(player.get('config-dir')) / 'files/color-pipeline-preferences.json'
            assert prefs.resolve().is_relative_to((ROOT / 'tmp').resolve())
            cmd('script-message', 'color-custom', 'dvmap', 'mpv')
            wait(player, 'user-data/color-target/custom/dvmap', 'mpv')
            cmd('script-message', 'color-select', 'sdr')
            wait(player, 'user-data/color-target/requested', 'sdr')
            wait(player, 'video-target-params/dovi-stability', 'hq')
            cmd('keypress', '2')
            wait(player, 'user-data/color-target/custom/contrast', 1)
            baseline = prefs.read_bytes()
            assert json.loads(baseline)['custom']['contrast'] == 1
            handle = win32file.CreateFile(str(prefs), win32con.GENERIC_READ,
                win32con.FILE_SHARE_READ | win32con.FILE_SHARE_WRITE, None,
                win32con.OPEN_EXISTING, 0, None)
            try:
                offset = player.log.stat().st_size
                cmd('keypress', '2')
                cmd('script-message', 'cb1-stability', 'toggle')
                cmd('script-message', 'color-custom', 'dvmap', CASES[name]['locked_engine'])
                deadline = time.monotonic() + 8
                with player.log.open('rb') as log:
                    while True:
                        log.seek(offset)
                        if log.read().count('[e][color_target] 替换原文件失败'.encode('utf-8')) == 3:
                            break
                        if time.monotonic() > deadline:
                            raise TimeoutError('未收到本轮调色、防跳变和引擎偏好提交失败')
                        time.sleep(.025)
                wait(player, 'user-data/color-target/custom/dvmap', 'mpv')
                wait(player, 'user-data/color-target/requested', 'sdr')
                wait(player, 'video-target-params/dovi-stability', 'hq')
                assert player.get('cb1-sdr') is False
                assert player.get('cb1-stability') is True
                assert player.get('user-data/color-target/cb1_stability') is True
                assert player.get('contrast') == 1 and prefs.read_bytes() == baseline
                assert player.get('user-data/color-target/custom/contrast') == 1
                assert not list(prefs.parent.glob(prefs.name + '.tmp-*'))
            finally:
                handle.Close()
            cmd('keypress', '2')
            wait(player, 'user-data/color-target/custom/contrast', 2)
            assert player.get('contrast') == 2 and json.loads(prefs.read_bytes())['custom']['contrast'] == 2
            assert json.loads(prefs.read_bytes())['custom']['dvmap'] == 'mpv'
            cmd('keypress', 'CTRL+BS')
            wait(player, 'user-data/color-target/custom/contrast', 0)
            assert player.get('contrast') == 0 and json.loads(prefs.read_bytes())['custom']['contrast'] == 0
            # 映射方式和增强层偏好也共用原子提交。故意锁住旧文件后两次修改都必须无效。
            dv = prefs.with_name('dv-map-preferences.json')
            cmd('script-message-to', 'dv_map', 'static')
            wait(player, 'user-data/dv-map/preference', 'static')
            original = dv.read_bytes()
            assert json.loads(original) == {'mode': 'static', 'fel': True}
            handle = win32file.CreateFile(str(dv), win32con.GENERIC_READ,
                win32con.FILE_SHARE_READ | win32con.FILE_SHARE_WRITE, None,
                win32con.OPEN_EXISTING, 0, None)
            try:
                offset = player.log.stat().st_size
                cmd('script-message-to', 'dv_map', 'dynamic')
                cmd('script-message-to', 'dv_map', 'compose-fel', 'no')
                deadline = time.monotonic() + 8
                with player.log.open('rb') as log:
                    while True:
                        log.seek(offset)
                        if log.read().count('[e][dv_map] 保存杜比视界映射偏好失败'.encode('utf-8')) == 2:
                            break
                        assert time.monotonic() < deadline, '未收到杜比偏好提交失败'
                        time.sleep(.025)
                assert player.get('user-data/dv-map/preference') == 'static'
                assert player.get('user-data/dv-map/fel') is True
                assert dv.read_bytes() == original and not list(dv.parent.glob(dv.name + '.tmp-*'))
            finally:
                handle.Close()
            cmd('script-message-to', 'dv_map', 'dynamic')
            wait(player, 'user-data/dv-map/preference', 'dynamic')
            assert json.loads(dv.read_bytes()) == {'mode': 'dynamic', 'fel': True}
            stats.append('contrast=1 locked=rollback stability=rollback engine=mpv+sdr disk=kept retry=2 reset=0 dv+fel=rollback retry=dynamic')
        elif name in ('pipeline-contrast-carry', 'pipeline-contrast-carry-d3d11'):
            wait(player, 'video-params/gamma', 'pq')
            cmd('vf', 'add', '@pipe-keep:lavfi=[hflip]')
            cmd('change-list', 'glsl-shaders', 'append', '~~/shaders/color/color_alt_rgb.glsl')
            external_vf = wait(
                player, 'vf',
                lambda filters: filters and any(item.get('label') == 'pipe-keep' for item in filters))
            external_shaders = wait(
                player, 'glsl-shaders',
                lambda paths: paths and any(path.replace('\\', '/').endswith('color_alt_rgb.glsl')
                                            for path in paths))

            cmd('keypress', '2')
            wait(player, 'contrast', 1)
            wait(player, 'user-data/color-target',
                 lambda value: isinstance(value, dict)
                 and (value.get('custom') or {}).get('contrast') == 1)
            wait(player, 'user-data/color-target',
                 lambda value: isinstance(value, dict) and value.get('cb1_available') is True
                 and value.get('pipeline') == 'standard')

            trail = ['standard']
            for expected_pipeline in ('cb1', 'hq', 'standard'):
                cmd('keypress', 'CTRL+ALT+r')
                wait(player, 'user-data/color-target',
                     lambda value, expected=expected_pipeline: isinstance(value, dict)
                     and value.get('pipeline') == expected)
                wait(player, 'seeking', False)
                wait(player, 'time-pos', lambda value: value is not None and abs(value - 1.0) < .1)
                assert player.get('pause') is True
                assert player.get('contrast') == 1
                assert player.get('vf') == external_vf
                assert player.get('glsl-shaders') == external_shaders
                trail.append(expected_pipeline)

            cmd('keypress', 'CTRL+BS')
            for key in ('brightness', 'contrast', 'gamma', 'saturation', 'hue'):
                wait(player, key, 0)
            assert player.get('vf') == external_vf
            assert player.get('glsl-shaders') == external_shaders
            cmd('script-message', 'quality-clear-filters')
            cmd('script-message', 'quality-clear-shaders')
            wait(player, 'vf', lambda filters: not filters)
            wait(player, 'glsl-shaders', lambda paths: not paths)
            stats.append('pipeline=' + '>'.join(trail) + ' contrast=1>0 extras=kept')
        elif name == 'playlist':
            select('导航 > 侧边播放列表', '左侧悬停', ('uosc/playlist-preview/side', 'left'))
            wait(player, 'user-data/uosc/playlist-preview/enabled', 'yes')
            select('导航 > 侧边播放列表', '关闭', ('uosc/playlist-preview/enabled', 'no'))
            select('音频 > 音乐播放模式', '列表循环', ('music-mode/mode', 'loop'))
            select('音频 > 音乐播放模式', '关闭', ('music-mode/mode', 'off'))
            cmd('loadfile', str(FATE / CASES[name]['next'][i % 2]), 'replace')
            wait(player, 'filename', Path(CASES[name]['next'][i % 2]).name)
            player.wait_video()
            stats.append('side=left>off music=loop>off replace=ok')
        start = player.get('time-pos')
        cmd('set_property', 'pause', False)
        wait(player, 'time-pos', lambda v: v is not None and v > start + .35)
        if name == 'policy':
            wait(player, 'ontop', True)
        cmd('set_property', 'pause', True)
        if name == 'policy':
            wait(player, 'ontop', False)
            cmd('script-message-to', 'window_controls', 'set-ontop-mode', 'always')
            wait(player, 'ontop', True)
            cmd('script-message-to', 'window_controls', 'set-ontop-mode', 'off')
            wait(player, 'ontop', False)
        wait(player, 'pause', True)
        wait(player, 'vo-configured', True)
        print(i + 1, name, stats[-1], player.get('hwdec-current'), player.get('time-pos'), flush=True)
    return stats


def worker(work, name, desktop, rounds, peers):
    case = CASES[name]
    config = isolate('desktop-' + name, exclude_scripts=('simple-mpv-webui', 'mpv-torrserver.lua'))
    args = ['--config-dir=' + str(config), '--pause', '--no-resume-playback', '--ao=null',
            '--gpu-api=' + case['api'], '--gpu-context=' + case['context'], '--force-window=immediate',
            '--script-opts-append=webui-disable=yes', '--script-opts-append=window_foreground-enabled=no',
            '--no-ytdl', '--input-media-keys=no', '--focus-on=never', '--no-border', '--no-fullscreen', '--geometry=960x540',
            '--screenshot-format=png', '--hwdec=' + case.get('initial_hwdec', case['hwdec']), str(FATE / case['sample'])]
    if name == 'cb1-controls':
        args.insert(0, '--msg-level=vo/gpu-next=trace,vo/gpu-next/libplacebo=error')
        (config / 'files/dv-map-preferences.json').write_text('{"mode":"static"}', encoding='utf-8')
        (config / 'files/color-pipeline-preferences.json').write_text(
            '{"pipeline":"hq","cb1":{"output":"sdr"},"custom":{"sdr":"auto","hdr":"auto"}}', encoding='utf-8')
    if name == 'cb1-preferences':
        args.insert(0, '--cb1-stability=no')
        (config / 'files/color-pipeline-preferences.json').write_text(
            '{"pipeline":"standard","stability":true}', encoding='utf-8')
    if name == 'menu-shortcuts':
        args.insert(0, '--script=' + str(ROOT / 'portable_config/scripts/mpv-torrserver.lua'))
        args.insert(0, '--script-opts-append=mpv_torrserver-torrserver_init=no')
    if case.get('manual_queue'):
        args.insert(0, '--script-opts-append=autoload-disabled=yes')
    print(desktop, config, flush=True)
    player = Player(args, str(work / name), executable=ROOT / 'mpv.exe', cwd=config, desktop=desktop)
    try:
        results = check(player, name, work, desktop, rounds, peers)
    finally:
        player.close()
    log = player.log.read_text(encoding='utf-8')
    if name == 'cb1-preferences':
        # 去掉本次命令行覆盖，用同一份文件重新启动，确认菜单选择真正持久化。
        args.remove('--cb1-stability=no')
        reopened = Player(args, str(work / 'cb1-reopen'), executable=ROOT / 'mpv.exe', cwd=config, desktop=desktop)
        try:
            reopened.wait_video()
            wait(reopened, 'user-data/color-target/cb1_stability', False)
            assert reopened.get('cb1-stability') is False
        finally:
            reopened.close()
        assert reopened.process.returncode == 0
        log += reopened.log.read_text(encoding='utf-8')
    if name == 'color-reference':
        reopened = Player(args, str(work / 'color-reference-reopen'),
                          executable=ROOT / 'mpv.exe', cwd=config, desktop=desktop)
        try:
            reopened.wait_video()
            reopened.command('set_property', 'user-data/display-info', {
                'uid': 'fate-reference', 'hdr-status': 'unsupported', 'hdr-supported': False,
                'bit-depth': 8, 'max-luminance': 1000, 'min-luminance': .005,
            })
            reopened.command('set_property', 'user-data/display-color', {
                'mode': 'wcg', 'identity': 'fate-reference', 'sdr_white_nits': 80, 'bits': 8,
            })
            wait(reopened, 'user-data/color-target/reference_control/kind', 'sdr')
            wait(reopened, 'hq-3fp-sdr-peak', lambda value: float(value) == 130)
            assert float(reopened.get('hdr-reference-white')) == 80
            reopened.command('set_property', 'user-data/display-info', {
                'uid': 'fate-reference', 'hdr-status': 'on', 'hdr-supported': True,
                'bit-depth': 10, 'max-luminance': 1000, 'min-luminance': .005,
            })
            reopened.command('set_property', 'user-data/display-color', {
                'mode': 'hdr', 'identity': 'fate-reference', 'sdr_white_nits': 80, 'bits': 10,
            })
            reopened.command('script-message', 'color-select', 'hdr')
            wait(reopened, 'user-data/color-target/reference_control/kind', 'hdr')
            wait(reopened, 'target-peak', lambda value: float(value) == 850)
        finally:
            reopened.close()
        assert reopened.process.returncode == 0
        log += reopened.log.read_text(encoding='utf-8')
    assert '[simple_mpv_webui]' not in log
    if name != 'menu-shortcuts':
        assert '[mpv_torrserver]' not in log
    assert f"[vo/gpu-next/{case['api']}] Initializing GPU context '{case['context']}'" in log
    errors = [line for line in log.splitlines() if '[e]' in line or '[f]' in line or 'Lua error:' in line]
    if name == 'color-save-conflict':
        assert len(errors) == 5 * rounds, errors
        for prefix, count in (('[e][color_target] ', 3), ('[e][dv_map] 保存杜比视界映射偏好失败：', 2)):
            assert sum(prefix + '替换原文件失败（Windows 错误 ' in line and line.endswith(('5）', '32）', '33）'))
                       for line in errors) == count * rounds, errors
    elif name == 'missing-entry':
        missing = work / 'missing-episode.mkv'
        expected = [f"[e][file] Cannot open file '{missing}': No such file or directory",
                    f'[e][stream] Failed to open {missing}.'] * rounds
        assert [line.split(']', 1)[1] for line in errors] == expected, errors
    else:
        assert not errors, errors[:5]
    assert player.process.returncode == 0
    (work / (name + '.out')).write_text('\n'.join(results) + '\n', encoding='utf-8', newline='\n')


def batch(rounds, names, work):
    if rounds < 1:
        raise ValueError('并发测试轮数必须为正整数')
    workers = []
    try:
        for name in names:
            desktop = 'Vanta_' + uuid.uuid4().hex
            handle = win32service.CreateDesktop(desktop, 0, win32con.GENERIC_ALL, None)
            info = win32process.STARTUPINFO()
            info.lpDesktop = desktop
            info.dwFlags |= win32process.STARTF_USESHOWWINDOW
            info.wShowWindow = win32con.SW_HIDE
            args = [sys.executable, '-B', '-X', 'utf8', str(Path(__file__).resolve()),
                    str(work), name, desktop, str(rounds), ','.join(names)]
            process, thread, _, _ = win32process.CreateProcess(None, subprocess.list2cmdline(args),
                None, None, False, win32con.CREATE_NO_WINDOW, None, str(work), info)
            thread.Close()
            workers.append((handle, process))
        for _, process in workers:
            assert win32event.WaitForSingleObject(process, (80 + 40 * rounds) * 1000) == 0
        failures = [work / (name + '.error') for name in names if (work / (name + '.error')).is_file()]
        for error in failures:
            print(error.stem, error.read_text(encoding='utf-8')[-900:])
        expected = (FATE / 'finish/desktop/ref/scenarios').read_text(encoding='utf-8').splitlines()
        assert len(expected) == len(CASES)
        for name, target in zip(CASES, expected):
            if name not in names or not (work / (name + '.out')).exists():
                continue
            assert (work / (name + '.out')).read_text(encoding='utf-8').splitlines() == [target] * rounds
            print(name, rounds, 'PASS', target)
        return not failures and all(win32process.GetExitCodeProcess(p) == 0 for _, p in workers) and all(
            (work / (name + '.out')).is_file() for name in names)
    finally:
        for handle, process in workers:
            process.Close()
            handle.CloseDesktop()


def main():
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('rounds', type=int, nargs='?', default=1)
    parser.add_argument('--cases', nargs='+', choices=list(CASES))
    args = parser.parse_args()
    names = args.cases or list(CASES)
    (ROOT / 'tmp').mkdir(exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix='parallel-', dir=ROOT / 'tmp'))
    print(work, flush=True)
    results = []
    for start in range(0, len(names), 4):
        results.append(batch(args.rounds, names[start:start + 4], work))
    if not all(results):
        raise SystemExit(1)


if __name__ == '__main__':
    if len(sys.argv) == 6 and sys.argv[3].startswith('Vanta_'):
        folder, key, desktop_name, count, peers = sys.argv[1:]
        with (Path(folder) / (key + '.txt')).open('w', encoding='utf-8') as output:
            sys.stdout = output
            try:
                worker(Path(folder), key, desktop_name, int(count), peers.split(','))
            except BaseException:
                (Path(folder) / (key + '.error')).write_text(traceback.format_exc(), encoding='utf-8')
                raise
    else:
        from run_hidden import ensure_hidden_desktop
        ensure_hidden_desktop()
        main()
