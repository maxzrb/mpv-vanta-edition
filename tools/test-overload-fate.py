"""真实核心的固定编码样本：参考帧往返、硬解隔离、换片及开关保存。"""
import argparse
import hashlib
import json
import os
import re
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile
import time

HOST_ROOT = Path(__file__).resolve().parents[1]
ROOT = Path(os.environ.get('MPV_FATE_PACKAGE_ROOT', HOST_ROOT)).resolve()
OUT = HOST_ROOT / 'tmp/modernization/overload-fate'
OUT.mkdir(parents=True, exist_ok=True)
SAMPLE = json.loads((HOST_ROOT / 'tools/fate/samples/overload.json').read_text(encoding='utf-8'))
Player = runpy.run_path(str(HOST_ROOT / 'tools/validate-modernization.py'))['Player']
Player.__init__.__globals__['ROOT'] = ROOT


def wait(getter, predicate, name):
    deadline = time.monotonic() + 20
    while time.monotonic() < deadline:
        value = getter()
        if predicate(value):
            return value
        time.sleep(.04)
    raise AssertionError((name, value))


def fixtures(software_only=False, only=None):
    sources = {}
    encoders = {
        'av1': ['-c:v', 'libaom-av1', '-cpu-used', '8', '-row-mt', '1', '-crf', '40', '-b:v', '0'],
        'h264': ['-c:v', 'libx264', '-preset', 'veryfast', '-crf', '30', '-bf', '3'],
        'hevc': ['-c:v', 'libx265', '-preset', 'ultrafast', '-crf', '32', '-x265-params', 'log-level=error:pools=2:frame-threads=2'],
        'mpeg2video': ['-c:v', 'mpeg2video', '-q:v', '4', '-bf', '2', '-sc_threshold', '1000000000'],
        'vp9': ['-c:v', 'libvpx-vp9', '-deadline', 'realtime', '-cpu-used', '8', '-crf', '40', '-b:v', '0'],
    }
    if software_only:
        encoders = {
            'mpeg1video': ['-c:v', 'mpeg1video', '-q:v', '4', '-bf', '2', '-sc_threshold', '1000000000'],
            'mpeg4': ['-c:v', 'mpeg4', '-q:v', '4', '-bf', '2', '-sc_threshold', '1000000000'],
            # 双时间层的增强帧通常可省，但 libvpx 仍会周期性刷新黄金参考帧。
            'vp8': ['-c:v', 'libvpx', '-deadline', 'realtime', '-cpu-used', '8', '-b:v', '500k',
                    '-ts-parameters', 'ts_number_layers=2:ts_target_bitrate=300,500:ts_layering_mode=2'],
        }
    video = SAMPLE['video']
    for codec, args in encoders.items():
        if only and codec not in only:
            continue
        media = OUT / (codec + '.mkv')
        subprocess.run([str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-hide_banner', '-loglevel', 'error', '-y',
                        '-f', 'lavfi', '-i', f"testsrc2=size={video['width']}x{video['height']}:rate={video['fps']}",
                        '-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=mono',
                        '-t', str(video['seconds']), '-threads', '2', *args, '-g', str(video['gop']),
                        '-c:a', 'flac', str(media)], check=True, timeout=90, capture_output=True)
        sources[codec] = media
    return sources


def plane_checksums(trace):
    # 使用相同的毫秒时间基。要求每帧恰有三个平面，不能把重复的时间戳覆盖掉。
    frames = {}
    for line in trace.splitlines():
        if 'Parsed_showinfo_' not in line or 'plane_checksum:' not in line:
            continue
        match = re.search(r'pts_time:\s*([0-9.]+).*?plane_checksum:\[([0-9A-F ]+)\]', line)
        assert match, line
        pts = round(float(match[1]) * 1000)
        planes = match[2].split()
        assert pts not in frames and len(planes) == 3 and all(len(x) == 8 for x in planes), (pts, planes)
        frames[pts] = planes
    assert frames and list(frames) == sorted(frames)
    return frames


def reference_frames(codec, media):
    # 用 FFmpeg 独立运行完整解码与打开时就设置 noref 的解码。
    # 再由固定片源参数和帧头预期约束时间戳集合，不能只核对总帧数。
    def read(discard):
        result = subprocess.run([str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-hide_banner', '-nostats',
                                 '-xerror', '-threads', '2', '-skip_frame', discard, '-i', str(media),
                                 '-an', '-vf', 'showinfo', '-f', 'null', '-'],
                                capture_output=True, check=True, timeout=45)
        return plane_checksums(result.stderr.decode('utf-8', errors='replace'))

    full, retained = read('default'), read('noref')
    video = SAMPLE['video']
    pts = [round(1000 * i / video['fps']) for i in range(video['fps'] * video['seconds'])]
    assert list(full) == pts, (codec, list(full)[:5], len(full))
    assert all(full.get(t) == planes for t, planes in retained.items()), codec
    assert len(retained) == SAMPLE['software_retained'][codec], (codec, len(retained))
    if codec == 'av1':
        assert list(retained) == [t for t in pts if t not in SAMPLE['av1_nonref_pts_ms']]
    if codec in ('mpeg1video', 'mpeg2video', 'mpeg4'):
        assert list(retained) == pts[::3] + [pts[-1]], codec
    if codec == 'vp8':
        # trace_headers 独立读取刷新位。每组零起第 7 帧仍更新 golden 槽。
        assert list(retained) == [t for i, t in enumerate(pts)
                                  if not i % 2 or i % video['gop'] in SAMPLE['vp8_golden_offsets']], codec
    return full, retained


def software_reference(codec, media):
    full, retained = reference_frames(codec, media)
    config = configuration()
    p = Player(['--config-dir=' + str(config), '--no-audio', '--vo=null', '--framedrop=no',
                '--pause=yes', '--speed=4', '--vd-queue-enable=yes', '--vd-queue-max-samples=1',
                '--vf=lavfi=[showinfo]', str(media)],
               'overload-software-' + codec)
    try:
        p.wait_video()
        # 容器尺寸出现早于首帧，先等首帧实际交给 VO。
        wait(lambda: p.get('video-presented-frame-count'), lambda n: n and n > 0, '首帧已输出')
        assert p.get('hwdec-current') == 'no'
        supported = codec != 'vp9'
        assert p.get('video-decoder-live-nonref') is supported, codec
        p.command('script-message', 'decode-performance-catchup', 'on')
        wait(lambda: p.get('user-data/decode-performance/catchup-enabled'), bool, '开启追赶')
        if supported:
            for value in (True, False, True):
                p.command('script-message', 'decode-performance-reference', 'yes' if value else 'no')
                wait(lambda: p.get('user-data/decode-performance/catchup-active'),
                     lambda v: v is value, '暂停画面原位切换')
                assert p.get('vd-lavc-skipframe') == ('nonref' if value else 'default')
        p.command('set_property', 'pause', False)
        wait(lambda: p.get('eof-reached'), bool, '软件解码到结尾')
    finally:
        p.close()
    trace = p.log.read_text(encoding='utf-8', errors='replace')
    assert not any(x in trace for x in ('[e]', '[f]', 'Lua error:', 'Error while decoding', 'Run command: seek,'))
    assert trace.count('Opening decoder ') == 1
    assert trace.count('Live nonref: ') == (3 if supported else 0)
    live = plane_checksums(trace)
    # 切换命令前已交给解码器的帧可自然排空，后续参考帧必须全部出现且内容不变。
    assert retained.keys() <= live.keys() <= full.keys(), (codec, retained.keys() - live.keys())
    assert all(planes == full[t] for t, planes in live.items()), codec
    extra = live.keys() - retained.keys()
    assert extra <= set(list(full)[:SAMPLE['video']['gop']]), (codec, extra)
    assert not supported or len(live) < len(full), codec
    return dict(codec=codec, full=len(full), native=len(retained), live=len(live),
                queued=sorted(extra), passed=True, log=str(p.log))


def configuration(fixed_threads=True):
    config = Path(tempfile.mkdtemp(prefix='config-', dir=OUT))
    for folder in ['scripts', 'script-modules', 'script-opts', 'files']:
        (config / folder).mkdir()
    for name in ['safe-file.lua', 'preference-store.lua', 'overload-policy.lua',
                 'decode-thread-policy.lua', 'decode-pool-policy.lua', 'decode-processors.lua']:
        shutil.copy2(ROOT / 'portable_config/script-modules' / name, config / 'script-modules' / name)
    shutil.copy2(ROOT / 'portable_config/scripts/decode-performance.lua', config / 'scripts/decode-performance.lua')
    shutil.copy2(ROOT / 'portable_config/script-opts/decode-performance.conf', config / 'script-opts/decode-performance.conf')
    thread_option = 'vd-lavc-threads=2\n' if fixed_threads else ''
    (config / 'mpv.conf').write_text('load-scripts=no\nscripts=~~/scripts/decode-performance.lua\n'
                                   'hwdec=no\nvideo-sync=audio\n' + thread_option + 'hr-seek=no\n',
                                   encoding='utf-8', newline='\n')
    return config


def trial(backend, codec, media, native_av1):
    config = configuration()
    subtitle = config / 'external.srt'
    subtitle.write_text('1\n00:00:00,000 --> 00:00:08,000\n固定样本字幕\n', encoding='utf-8', newline='\n')
    args = ['--config-dir=' + str(config), '--gpu-api=' + backend, '--ao=null', '--pause=yes',
            '--geometry=640x360', '--start=2', str(media)]
    if codec == 'mpeg2video':
        args.insert(0, '--hwdec-codecs=mpeg2video')
    p = Player(args, 'overload-fate-' + backend + '-' + codec)
    states = []
    try:
        p.wait_video()
        p.command('sub-add', str(subtitle), 'select')
        selection = {k: p.get(k) for k in ['vid', 'aid', 'sid', 'secondary-sid', 'pause']}
        original_seek = p.get('hr-seek')
        p.command('script-message', 'decode-performance-catchup', 'on')
        wait(lambda: p.get('user-data/decode-performance'), lambda v: v and v['catchup-enabled'], '开启')

        def reference(value):
            switches = p.get('user-data/decode-performance')['catchup-switches']
            wait(lambda: p.get('seeking'), lambda v: v is False, '切换前播放稳定')
            pos = p.get('time-pos')
            log_start = len(p.log.read_bytes())
            if codec != 'vp9':
                assert p.get('video-decoder-live-nonref') is True, (backend, codec)
            p.command('script-message', 'decode-performance-reference', 'yes' if value else 'no')
            if codec == 'vp9':
                wait(lambda: p.get('user-data/decode-performance/catchup-mode'),
                     lambda v: v == 'software-sync', 'VP9 软解保持同步监测')
                assert p.get('vd-lavc-skipframe') == 'default'
                assert p.get('user-data/decode-performance')['catchup-switches'] == switches
                return
            wait(lambda: p.get('user-data/decode-performance'),
                 lambda v: v and v['catchup-switches'] > switches and v['catchup-active'] == value,
                 '模式切换 ' + str(value))
            wait(lambda: p.get('seeking'), lambda v: v is False, '恢复位置')
            assert p.get('vd-lavc-skipframe') == ('nonref' if value else 'default')
            assert {k: p.get(k) for k in selection} == selection
            wait(lambda: p.get('hr-seek'), lambda v: v == original_seek, '还原日常跳转偏好')
            assert p.get('vd-lavc-threads') == 2
            # 固定暂停画面往返时不重开解码器、不暂停/恢复、不撤轨和跳转。
            trace = p.log.read_bytes()[log_start:].decode('utf-8', errors='replace')
            assert 'Opening decoder ' not in trace and 'Run command: seek,' not in trace
            assert 'file-local-options/vid=' not in trace and 'file-local-options/vid ' not in trace
            assert 'Live nonref: ' + ('on' if value else 'off') in trace, (backend, codec, trace[-600:])
            assert p.get('time-pos') == pos and p.get('user-data/decode-performance/catchup-live') is value
            states.append(dict(reference=value, position=p.get('time-pos'), state=p.get('user-data/decode-performance')))

        reference(True)
        reference(False)
        reference(True)
        p.command('script-message', 'decode-performance-catchup', 'off')
        wait(lambda: p.get('vd-lavc-skipframe'), lambda v: v == 'default', '关闭后恢复')
        wait(lambda: p.get('user-data/decode-performance'), lambda v: v and not v['catchup-active'], '退出追赶')
        p.command('script-message', 'decode-performance-catchup', 'on')
        reference(True)
        p.command('script-message', 'decode-performance-hwdec', 'd3d11va-copy')
        wait(lambda: p.get('hwdec-current'), lambda v: v == 'd3d11va-copy', '用户硬解优先')
        assert p.get('vd-lavc-skipframe') == 'default'
        if codec in ('h264', 'hevc', 'mpeg2video') or (codec == 'av1' and native_av1):
            wait(lambda: p.get('user-data/decode-performance'),
                 lambda v: not v['reload-active'], '硬解切换事务结束')
            reference(True)
            assert p.get('user-data/decode-performance')['catchup-mode'] == 'hardware-reference'
        else:
            switches = p.get('user-data/decode-performance')['catchup-switches']
            p.command('script-message', 'decode-performance-reference', 'yes')
            time.sleep(.3)
            assert p.get('user-data/decode-performance')['catchup-switches'] == switches
        assert p.get('hwdec-current') == 'd3d11va-copy'
        p.command('script-message', 'decode-performance-hwdec', 'no')
        wait(lambda: p.get('hwdec-current'), lambda v: v == 'no', '恢复软件解码')
        wait(lambda: p.get('seeking'), lambda v: v is False, '软件位置恢复')
        reference(True)
        p.command('loadfile', str(media), 'replace')
        wait(lambda: p.get('vd-lavc-skipframe'), lambda v: v == 'default', '重新打开不继承临时模式')
        p.wait_video()
        assert not p.get('user-data/decode-performance')['catchup-active']
        data = json.loads((config / 'files/playback-preferences.json').read_text(encoding='utf-8'))
        assert data['overload-catchup'] is True and 'vd-lavc-skipframe' not in data
    finally:
        p.close()
    errors = [line for line in p.log.read_text(encoding='utf-8', errors='replace').splitlines()
              if '[e]' in line or '[f]' in line or 'Lua error:' in line]
    assert not errors, errors[:10]
    p = Player(args, 'overload-fate-restart-' + backend + '-' + codec)
    try:
        p.wait_video()
        assert p.get('user-data/decode-performance')['catchup-enabled']
        assert p.get('vd-lavc-skipframe') == 'default'
    finally:
        p.close()
    return dict(codec=codec, backend=backend, passed=True, states=states, log=str(p.log))


def queued_snapshot(backend, sources):
    # 固定一帧输出队列，保证用到独立解码线程。硬件表面数量保持核心默认值。
    hw = 'd3d11va' if backend == 'd3d11' else 'd3d11va-copy'
    config = configuration()
    p = Player(['--config-dir=' + str(config), '--pause=yes', '--ao=null', '--gpu-api=' + backend,
                '--geometry=320x180', '--vd-queue-enable=yes', '--vd-queue-max-samples=1',
                str(sources['h264'])], 'overload-queued-' + backend)
    rows = []
    try:
        def stable(codec, method):
            wait(lambda: p.get('path'), lambda x: x and Path(x) == sources[codec], '进入目标片源')
            p.wait_video()
            wait(lambda: p.get('user-data/decode-performance/reload-active'), lambda x: x is False, '切换完成')
            wait(lambda: p.get('seeking'), lambda x: x is False, '切换后视频稳定')
            assert p.get('current-tracks/video/codec') == codec
            assert p.get('vd-queue-enable') and p.get('video-queue-max-samples') == 1
            for _ in range(8):
                assert p.get('hwdec-current') == method, (codec, method)
                assert p.get('video-decoder-live-nonref') is (codec == 'h264')
            assert p.get('pause') and p.get('vd-lavc-skipframe') == 'default'
            rows.append([codec, method])

        stable('h264', 'no')
        for method in [hw, 'no']:
            p.command('script-message', 'decode-performance-hwdec', method)
            wait(lambda: p.get('hwdec-current'), lambda x: x == method, '切换实际解码方式')
            stable('h264', method)
        for codec in ['vp9', 'h264']:
            p.command('loadfile', str(sources[codec]), 'replace')
            stable(codec, 'no')
    finally:
        p.close()
    trace = p.log.read_text(encoding='utf-8', errors='replace')
    assert not any(x in trace for x in ('[e]', '[f]', 'Lua error:', 'Live nonref:'))
    return dict(backend=backend, passed=True, log=str(p.log), methods=rows)


def notice_pixels(backend, media):
    # 以同一帧的无提示画面作基准。刻意将普通 OSD 指定到右下，排除误用全局 OSD。
    config = configuration()

    def capture(player, folder, name):
        path = folder / (name + '.png')
        reply = player.command('screenshot-to-file', str(path), 'window')
        assert reply['error'] == 'success', reply
        # 使用真实 16 位 PNG，保持分量位深。每个像素对应八个字节。
        with path.open('rb') as image:
            header = image.read(26)
        assert header[16:26] == bytes.fromhex('0000028000000168 10 06'), header[16:26]
        pixels = subprocess.check_output([str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-v', 'error',
                                          '-i', str(path), '-pix_fmt', 'rgba64le', '-f', 'rawvideo', '-'],
                                         timeout=10)
        assert len(pixels) == 640 * 360 * 8, len(pixels)
        return pixels

    p = Player(['--config-dir=' + str(config), '--gpu-api=' + backend, '--ao=null',
                '--pause=yes', '--start=2', '--geometry=640x360', '--no-border',
                '--hidpi-window-scale=no', '--dither-depth=no', '--no-osc', '--osd-level=1',
                '--osd-align-x=right', '--osd-align-y=bottom', '--osd-msg1=OSD', '--no-sub',
                '--screenshot-high-bit-depth=yes', '--screenshot-format=png', str(media)],
               'overload-notice-' + backend)
    try:
        p.wait_video()
        # 两版的 D3D11 首张截图与重绘均有相同差异。保留首张，另取两次
        # 无提示的重绘作对照，提示消失后要求恢复到同一重绘的全部原始分量。
        capture(p, config, 'first')
        original = capture(p, config, 'original')
        assert capture(p, config, 'repeat') == original
        pos = p.get('time-pos')
        def difference(stage):
            image = capture(p, config, stage)
            return {i // 8 for i, (a, b) in enumerate(zip(original, image)) if a != b}
        def state(name):
            return p.get('user-data/decode-performance/catchup-' + name)
        def visible(stage):
            changed = wait(lambda: difference(stage), bool, '出现提示 ' + stage)
            assert all(pixel % 640 < 320 and pixel // 640 < 60 for pixel in changed), stage
            assert p.get('time-pos') == pos and p.get('pause') is True
            return changed
        p.command('script-message', 'decode-performance-catchup', 'on')
        wait(lambda: state('enabled'), bool, '开启开关')
        first = visible('enabled')
        p.command('script-message', 'decode-performance-reference', 'yes')
        wait(lambda: state('active'), bool, '进入追赶')
        active = visible('active')
        assert active != first
        p.command('script-message', 'decode-performance-catchup', 'off')
        wait(lambda: state('active'), lambda v: v is False, '恢复全帧')
        restored = visible('restored')
        assert restored != active
        wait(lambda: difference('cleared'), lambda v: not v, '定时清除')
        p.command('set_property', 'osd-level', 0)
        wait(lambda: difference('without-osd'), bool, '右下角原有 OSD 已隐藏')
        original = capture(p, config, 'hidden-baseline')
        p.command('script-message', 'decode-performance-catchup', 'on')
        wait(lambda: state('enabled'), bool, '禁用 OSD 时仍切换')
        assert not difference('hidden')
        assert p.get('osd-align-x') == 'right' and p.get('osd-align-y') == 'bottom'
        assert p.get('time-pos') == pos and p.get('vd-lavc-skipframe') == 'default'
        return dict(backend=backend, passed=True, log=str(p.log),
                    changed_pixels=[len(first), len(active), len(restored)])
    finally:
        p.close()


def boundaries(backend, sources):
    rows = []
    for action in ['off', 'hardware', 'stop', 'replace', 'explicit', 'video-only', 'quality', 'motion', 'minterpolate']:
        if action == 'quality':
            create_config = runpy.run_path(str(HOST_ROOT / 'tools/isolated-config.py'))['create_config']
            create_config.__globals__['ROOT'] = ROOT
            config = create_config('overload-quality-' + backend, exclude_scripts=(
                'simple-mpv-webui', 'mpv-torrserver.lua', 'manager.lua', 'display-rate.lua',
                'thumbfast.lua', 'autoload.lua', 'window-foreground.lua', 'window-size-position.lua'))
        else:
            config = configuration()
        (config / 'files/playback-preferences.json').write_text('{"overload-catchup":false}\n',
                                                               encoding='utf-8', newline='\n')
        extra = ['--vd-lavc-skipframe=none'] if action == 'explicit' else ['--audio=no'] if action == 'video-only' else []
        p = Player(['--config-dir=' + str(config), '--gpu-api=' + backend, '--hwdec=no', '--ao=null',
                    '--pause=yes', '--start=2', '--geometry=640x360',
                    '--script-opts-append=decode-performance-catchup=yes', *extra, str(sources['av1'])],
                   'overload-boundary-' + backend + '-' + action)
        try:
            p.wait_video()
            p.command('set_property', 'pause', True)
            wait(lambda: p.get('pause'), lambda value: value is True, '固定暂停状态')
            assert p.get('user-data/decode-performance')['catchup-enabled'], '命令行开关必须优先于保存的关闭状态'
            p.command('script-message', 'decode-performance-reference', 'yes')
            if action == 'off':
                p.command('script-message', 'decode-performance-catchup', 'off')
            elif action == 'hardware':
                p.command('script-message', 'decode-performance-hwdec', 'd3d11va-copy')
                wait(lambda: p.get('hwdec-current'), lambda v: v == 'd3d11va-copy', '快速硬解选择')
            elif action == 'stop':
                p.command('stop')
                wait(lambda: p.get('idle-active'), lambda v: v is True, '中途停止')
                p.command('loadfile', str(sources['hevc']), 'replace')
                p.wait_video()
            elif action == 'replace':
                p.command('loadfile', str(sources['hevc']), 'replace')
                p.wait_video()
            elif action == 'minterpolate':
                wait(lambda: p.get('user-data/decode-performance'), lambda v: v and v['catchup-active'],
                     '先进入参考帧追赶')
                graph = SAMPLE['motion_filter']['graph']
                assert p.command('vf', 'add', '@fate-memc:lavfi=[' + graph + ']')['error'] == 'success'
                wait(lambda: p.get('user-data/decode-performance'),
                     lambda v: v and not v['catchup-active'] and v.get('catchup-reason') == '时域滤镜需要完整输入帧',
                     '插帧滤镜恢复完整输入')
                assert any(f.get('label') == 'fate-memc' for f in p.get('vf'))
                assert p.get('user-data/decode-performance')['catchup-enabled']
            elif action == 'motion':
                wait(lambda: p.get('user-data/decode-performance'), lambda v: v and v['catchup-active'],
                     '固定参考帧追赶')
                assert p.command('set_property', 'video-sync', 'display-resample')['error'] == 'success'
                assert p.command('set_property', 'interpolation', 'motion')['error'] == 'success'
                wait(lambda: p.get('user-data/decode-performance'),
                     lambda v: v and not v['catchup-active'] and v.get('catchup-reason') == '插值需要完整输入帧',
                     '运动补偿恢复完整输入')
                assert p.get('interpolation') == 'motion'
                assert p.get('user-data/decode-performance')['catchup-enabled']
            elif action in ['video-only', 'quality']:
                wait(lambda: p.get('user-data/decode-performance'), lambda v: v and v['catchup-active'], '参考帧生效')
                if action == 'quality':
                    for mode in ['hq', 'standard', 'hq']:
                        p.command('script-message', 'color-pipeline', mode)
                        wait(lambda: p.get('user-data/color-target'),
                             lambda v: v and v['pipeline'] == mode and v['status'] == '可用', '画质协调 ' + mode)
                        wait(lambda: p.get('seeking'), lambda v: v is False, '画质重建结束')
                p.command('script-message', 'decode-performance-catchup', 'off')
            elif action == 'explicit':
                time.sleep(.4)
                assert p.get('vd-lavc-skipframe') == 'none'
                assert not p.get('user-data/decode-performance')['catchup-active']
            if action != 'explicit':
                wait(lambda: p.get('vd-lavc-skipframe'), lambda v: v == 'default', '操作后还原完整解码 ' + action)
                wait(lambda: p.get('user-data/decode-performance'),
                     lambda v: v and not v['reload-active'] and not v['catchup-active'], '操作后事务释放 ' + action)
            if action in ['stop', 'replace']:
                assert p.get('path') == str(sources['hevc'])
            assert p.get('pause') is True
        finally:
            p.close()
        errors = [line for line in p.log.read_text(encoding='utf-8', errors='replace').splitlines()
                  if '[e]' in line or '[f]' in line or 'Lua error:' in line]
        assert not errors, (action, errors[:10])
        rows.append(dict(action=action, backend=backend, passed=True, log=str(p.log)))
    return rows


def thread_update(backend, codec, media, motion=None):
    sample = SAMPLE['thread_update']
    config = configuration(fixed_threads=False)
    replay = config / 'replay.lua'
    shutil.copy2(HOST_ROOT / 'tools/fate/samples/overload-playback.lua', replay)
    # 只替换供帧计数，真实视频轨、定位、解码器与线程设置均由 mpv 处理。
    args = ['--config-dir=' + str(config), '--scripts=' + str(replay), '--ao=null',
            '--pause=yes', '--start=1', '--gpu-api=' + backend, '--geometry=640x360',
            '--script-opts-append=decode-performance-catchup=no',
            '--script-opts-append=decode-performance-thread_ladder_window=1',
            '--script-opts-append=decode-performance-thread_ladder_reserve=0',
            '--script-opts-append=decode-performance-max_threads=' + str(sample['target']),
            '--vd-lavc-o=strict=normal', str(media)]
    if motion:
        args.insert(-1, '--vf=@fate-memc:lavfi=[' + motion['graph'] + ']')
    suffix = '-filter' if motion else ''
    p = Player(args, f'thread-update-{backend}-{codec}{suffix}')
    try:
        p.wait_video()
        wait(lambda: p.get('video-presented-frame-count'), lambda n: (n or 0) > 0,
             f'{backend} {codec} 必须完成首帧呈现')
        wait(lambda: p.get('seeking'), lambda value: value is False, '起播定位结束')
        assert p.get('vd-lavc-threads') == sample['initial']
        names = ['vid', 'aid', 'sid', 'secondary-sid', 'vd-lavc-o', 'hwdec', 'speed']
        origin = {key: p.get(key) for key in names}
        before = p.get('time-pos')
        p.command('set_property', 'user-data/fate-overload', SAMPLE['playback_sensors']['decode'])
        p.command('set_property', 'pause', False)
        if motion:
            # 在相同的计数缺口下分别验证插帧生效和撤除后行为。覆盖完整采样窗并检查真实线程数。
            wait(lambda: p.get('time-pos'), lambda v: v is not None and v >= before + motion['observe_seconds'],
                 '插帧期间持续播放')
            assert p.get('vd-lavc-threads') == sample['initial'], p.get('vf')
            assert any(f.get('label') == 'fate-memc' for f in p.get('vf'))
            assert p.command('vf', 'remove', '@fate-memc')['error'] == 'success'
        wait(lambda: p.get('vd-lavc-threads'), lambda value: value == sample['target'], '升到目标线程数')
        p.command('set_property', 'user-data/fate-overload', SAMPLE['playback_sensors']['normal'])
        wait(lambda: p.log.read_text(encoding='utf-8').count('playback restart complete @'),
             lambda count: count >= 2, '升档后恢复播放')
        wait(lambda: p.get('seeking'), lambda value: value is False, '升档后定位结束')
        position = p.get('time-pos')
        assert position is not None and position >= before, (before, position)
        wait(lambda: p.get('time-pos'), lambda v: v is not None and v > position, '回位后继续出帧')
        assert not p.get('pause') and p.get('hwdec-current') == 'no'
        assert {key: p.get(key) for key in names} == origin
        assert p.get('vd-lavc-skipframe') == 'default'
        assert p.get('vd-lavc-dav1d-frame-delay') == (sample['target'] if codec == 'av1' else 0)
    finally:
        p.close()
    log = p.log.read_text(encoding='utf-8')
    # 起播一次、升档一次。无手动撤轨和空闲画面，也不强制改写解码偏好。
    assert log.count('[vd] Opening decoder ') == 2, (codec, log.count('[vd] Opening decoder '))
    assert log.count(f"[vd] Requesting {sample['target']} threads for decoding.") == 1
    assert not re.search(r'Set property: file-local-options/(vid|hwdec)=', log)
    errors = [line for line in log.splitlines() if '[e]' in line or '[f]' in line or 'Lua error:' in line]
    assert not errors, errors[:8]
    return dict(backend=backend, codec=codec, phase='thread-update' + suffix, passed=True, log=str(p.log))


def continuing_catchup(backend, media, thread_diagnostics):
    config = configuration(fixed_threads=False)
    replay = config / 'replay.lua'
    shutil.copy2(HOST_ROOT / 'tools/fate/samples/overload-playback.lua', replay)
    # 短样本循环播放；缩短观测窗口，不改变生产中的默认时序。
    args = ['--config-dir=' + str(config), '--scripts=' + str(replay),
            '--gpu-api=' + backend, '--ao=null', '--pause=yes', '--loop-file=inf',
            '--geometry=640x360', '--start=2',
            '--script-opts-append=decode-performance-catchup=yes',
            '--script-opts-append=decode-performance-catchup_enter_hold=0.5',
            '--script-opts-append=decode-performance-catchup_settle=0.5',
            '--script-opts-append=decode-performance-catchup_drop_window=1',
            '--script-opts-append=decode-performance-catchup_sync_hold=1',
            '--script-opts-append=decode-performance-catchup_sync_interval=5', str(media)]
    p = Player(args, 'overload-continuing-' + backend)
    sensors = SAMPLE['playback_sensors']
    def state():
        return p.get('user-data/decode-performance')
    def sensor(value):
        p.command('set_property', 'user-data/fate-overload', value)
    def decoder_opens():
        return p.log.read_text(encoding='utf-8', errors='replace').count('Opening decoder ')
    try:
        p.wait_video()
        assert state()['catchup-auto-recover'] is False
        # 暂停时的掉帧计数不应触发；恢复后持续增加计数，低声画差也必须进入。
        sensor(dict(sensors['normal'], dropped=100))
        time.sleep(1.2)
        assert not state()['catchup-active']
        sensor(sensors['normal'])
        p.command('set_property', 'pause', False)
        # VO 掉帧但解码输出仍接近片源时不能进入；先单独跑这一类误判样本。
        deadline, dropped = time.monotonic() + 2.2, 0
        while time.monotonic() < deadline:
            dropped += sensors['drop_delta']
            sensor(dict(sensors['normal'], dropped=dropped))
            time.sleep(.3)
        assert not state()['catchup-active'], '呈现侧掉帧不得触发参考帧追赶'
        # 同一持续掉帧叠加解码供帧不足后才允许进入。
        deadline = time.monotonic() + 7
        while time.monotonic() < deadline and not state()['catchup-active']:
            dropped += sensors['drop_delta']
            sensor(dict(sensors['decode'], dropped=dropped))
            time.sleep(.3)
        wait(state, lambda v: v['catchup-active'] and not v['reload-active'], '解码供帧不足进入')
        assert state()['catchup-switches'] == 1
        if thread_diagnostics:
            # 追赶期间若实际解码供帧仍不足，线程梯子必须继续升档，不能被参考帧模式锁死。
            initial_threads = state()['threads']
            sensor(dict(sensors['normal'], decode_rate=8))
            wait(state, lambda v: v['threads'] > initial_threads and not v['reload-active'],
                 '参考帧追赶期间线程升档')
            sensor(sensors['normal'])
        # 暂停期间不切换，恢复后同一轮过载只允许一次同步补救。
        p.command('set_property', 'pause', True)
        sensor(sensors['late'])
        time.sleep(1.3)
        assert state()['catchup-resyncs'] == 0
        initial_opens = decoder_opens()
        assert initial_opens >= 1
        if thread_diagnostics:
            log = p.log.read_text(encoding='utf-8')
            # 追赶期间的线程调整也只允许每档一次视频解码器初始化。
            climbs = log.count('解码供帧不足：工作线程')
            assert climbs and log.count('[vd] Opening decoder ') == 1 + climbs
            assert 'Set property: file-local-options/vid=no' not in log
        assert 'Live nonref: on (libdav1d)' in p.log.read_text(encoding='utf-8', errors='replace')
        selection = {k: p.get(k) for k in ['vid', 'aid', 'sid', 'secondary-sid']}
        p.command('set_property', 'pause', False)
        wait(state, lambda v: v['catchup-resyncs'] >= 1 and not v['reload-active'], '模式内重新同步')
        time.sleep(2)
        assert state()['catchup-resyncs'] == 1, '同一参考帧模式只允许一次同步补救'
        sensor(sensors['normal'])
        assert state()['catchup-switches'] == 1
        assert decoder_opens() == initial_opens, '同模式定位不得重新创建解码器'
        assert {k: p.get(k) for k in selection} == selection
        assert p.get('vd-lavc-skipframe') == 'nonref'
        # 用户跳转后仍保持本片模式，关闭开关才恢复。
        p.command('seek', 2, 'absolute+exact')
        wait(lambda: p.get('seeking'), lambda v: v is False, '参考帧模式用户跳转')
        assert p.get('vd-lavc-skipframe') == 'nonref'
        p.command('set_property', 'pause', True)
        wait(lambda: p.get('pause'), bool, '固定升档后的恢复位置')
        pos = p.get('time-pos')
        log_start = len(p.log.read_bytes())
        p.command('script-message', 'decode-performance-catchup', 'off')
        wait(state, lambda v: not v['catchup-active'] and not v['reload-active'], '明确关闭恢复全帧')
        assert p.get('vd-lavc-skipframe') == 'default'
        trace = p.log.read_bytes()[log_start:].decode('utf-8', errors='replace')
        assert 'Live nonref: off (libdav1d)' in trace, trace[-420:]
        assert decoder_opens() == initial_opens and 'Run command: seek,' not in trace
        assert 'file-local-options/vid' not in trace and p.get('pause') is True
        assert p.get('time-pos') == pos and {k: p.get(k) for k in selection} == selection
        result = dict(backend=backend, passed=True, log=str(p.log), single_resync=1,
                      decoder_opens_during_resync=0)
    finally:
        p.close()
    errors = [line for line in p.log.read_text(encoding='utf-8', errors='replace').splitlines()
              if '[e]' in line or '[f]' in line or 'Lua error:' in line]
    assert not errors, errors[:10]
    return result


def hardware_reference_counts(backend, hwdec, sources, native_av1):
    counts = []
    for codec, media in sources.items():
        timestamps = []
        for discard in ('default', 'nonref'):
            log = OUT / f'frames-{backend}-{codec}-{discard}.log'
            subprocess.run([str(ROOT / 'mpv.com'), '--no-config', '--no-audio', '--no-sub',
                            '--untimed', '--framedrop=no', '--hr-seek=no', '--vo=gpu-next',
                            '--gpu-api=' + backend, '--hwdec=' + hwdec, '--geometry=320x180',
                            *(['--hwdec-codecs=mpeg2video'] if codec == 'mpeg2video' else []),
                            '--vd-lavc-skipframe=' + discard, '--log-file=' + str(log),
                            '--vf=lavfi=[showinfo=checksum=0]', str(media)],
                           check=True, capture_output=True, timeout=30)
            trace = log.read_text(encoding='utf-8', errors='replace')
            assert f'Using hardware decoding ({hwdec}).' in trace
            assert 'Hardware decoding failed' not in trace and 'Using software decoding.' not in trace
            frames = re.findall(r'Parsed_showinfo_0.*?\bn:\s*\d+\s+pts:\s*(-?\d+)', trace)
            timestamps.append([int(pts) for pts in frames])
        normal, nonref = timestamps
        if codec == 'av1':
            # 硬件帧时间戳按解码器时间基取整，按毫秒最近邻找出非参考帧。
            dropped = set()
            if native_av1:
                for target_ms in SAMPLE['av1_nonref_pts_ms']:
                    target = target_ms * 1000
                    nearest = min(normal, key=lambda pts: abs(pts - target))
                    assert abs(nearest - target) <= 2000, (backend, target, normal)
                    dropped.add(nearest)
            assert nonref == [pts for pts in normal if pts not in dropped], (backend, dropped, nonref)
        counts.append(f'{codec}={len(normal)}/{len(nonref)}')
    return ' '.join(counts)


def hardware_catchup(backend, hwdec, sources, native_av1, *, reference_only=False):
    config = configuration()
    replay = config / 'replay.lua'
    shutil.copy2(HOST_ROOT / 'tools/fate/samples/overload-playback.lua', replay)
    reference_codec = 'av1' if native_av1 else 'h264'
    sync_codec = 'vp9' if native_av1 else 'av1'
    p = Player(['--config-dir=' + str(config), '--scripts=' + str(replay),
                '--gpu-api=' + backend, '--hwdec=' + hwdec, '--ao=null', '--pause=yes',
                '--loop-file=inf', '--geometry=640x360', '--vf=@fixture:format',
                '--script-opts-append=decode-performance-catchup=yes',
                '--script-opts-append=decode-performance-catchup_enter_hold=0.5',
                '--script-opts-append=decode-performance-catchup_settle=0.5',
                '--script-opts-append=decode-performance-catchup_drop_window=1',
                '--script-opts-append=decode-performance-catchup_leave_hold=2',
                '--script-opts-append=decode-performance-catchup_minimum=5',
                '--script-opts-append=decode-performance-catchup_retry=10',
                '--script-opts-append=decode-performance-catchup_sync_hold=1',
                '--script-opts-append=decode-performance-catchup_sync_interval=5', str(sources[reference_codec])],
               'overload-hardware-' + backend)
    sensors = SAMPLE['playback_sensors']

    def state():
        return p.get('user-data/decode-performance')

    def sensor(value):
        p.command('set_property', 'user-data/fate-overload', value)

    def drops_until(ready):
        deadline, dropped = time.monotonic() + 5, 0
        while time.monotonic() < deadline and not ready():
            dropped += sensors['drop_delta']
            sensor(dict(sensors['decode'], dropped=dropped))
            time.sleep(.3)

    def assert_output(skipframe):
        assert p.get('hwdec-current') == hwdec
        assert p.get('vd-lavc-skipframe') == skipframe
        assert {entry['label'] for entry in p.get('vf')} == {'fixture'}

    def decoder_opens():
        return p.log.read_text(encoding='utf-8', errors='replace').count('Opening decoder ')

    try:
        p.wait_video()
        assert_output('default')
        sensor(sensors['late'])
        time.sleep(1.2)
        assert not state()['catchup-active']
        sensor(sensors['normal'])
        p.command('set_property', 'pause', False)
        deadline, dropped = time.monotonic() + 2.2, 0
        while time.monotonic() < deadline and not state()['catchup-active']:
            dropped += sensors['drop_delta']
            sensor(dict(sensors['normal'], dropped=dropped))
            time.sleep(.3)
        assert not state()['catchup-active'], '仅 VO 掉帧不得进入硬解参考帧模式'
        drops_until(lambda: state()['catchup-active'])
        wait(state, lambda v: v.get('catchup-mode') == 'hardware-reference' and not v['reload-active'],
             '硬解持续掉帧进入非参考帧模式')
        assert_output('nonref')
        assert state()['catchup-auto-recover'] is True
        sensor(sensors['normal'])
        wait(state, lambda v: v['catchup-switches'] >= 2 and not v['catchup-active'] and not v['reload-active'],
             '稳定后自动恢复完整硬解')
        assert_output('default')
        if reference_only:
            # 专项只比较 AV1 的实际进出，不重复播放其它编码与同步回退用例。
            return dict(backend=backend, hwdec=hwdec, log=str(p.log))

        drops_until(lambda: state()['catchup-active'])
        wait(state, lambda v: v.get('catchup-mode') == 'hardware-reference' and not v['reload-active'],
             '再次过载进入非参考帧模式')
        sensor(sensors['normal'])
        p.command('loadfile', str(sources[sync_codec]), 'replace')
        wait(lambda: p.get('path'), lambda v: v == str(sources[sync_codec]), '切换到仅同步的编码')
        p.wait_video()
        wait(state, lambda v: v.get('catchup-mode') == 'hardware-sync', '保持硬解仅同步')
        assert_output('default')
        assert not state()['catchup-active']
        opens = decoder_opens()
        syncs = state()['catchup-resyncs']
        drops_until(lambda: state()['catchup-resyncs'] > syncs)
        assert state()['catchup-resyncs'] == syncs, '单纯掉帧不应触发重新定位'
        sensor(sensors['late'])
        wait(state, lambda v: v['catchup-resyncs'] == syncs + 1, '持续声画落后重新同步')
        time.sleep(1.8)
        assert state()['catchup-resyncs'] == syncs + 1, '同步请求必须限频'
        sensor(sensors['normal'])
        wait(lambda: p.get('seeking'), lambda v: v is False, '硬解重新同步结束')
        assert_output('default')
        assert decoder_opens() == opens, '重新同步应保留同一解码器'
        p.command('script-message', 'decode-performance-catchup', 'off')
        wait(state, lambda v: not v['catchup-enabled'] and v.get('catchup-mode') is None, '关闭同步监测')
        assert_output('default')
    finally:
        p.close()
    errors = [line for line in p.log.read_text(encoding='utf-8', errors='replace').splitlines()
              if '[e]' in line or '[f]' in line or 'Lua error:' in line]
    assert not errors, errors[:10]
    return dict(backend=backend, hwdec=hwdec, passed=True, log=str(p.log))


def external_frames(key, media, params, hw, mode, backend='d3d11'):
    # 直接硬解保持 GPU 表面，强行下载会改变待验证路径。软解和回传另核对每个平面。
    direct = hw == 'd3d11va'
    args = ['--no-config', '--stop-screensaver=no', '--no-audio', '--no-sub', '--pause=yes',
            '--untimed', '--framedrop=no', '--hwdec=' + hw, '--hr-seek=no',
            '--vd-lavc-skipframe=' + ('nonref' if mode == 'native' else 'default'),
            '--vf=lavfi=[showinfo' + ('=checksum=0' if direct else '') + ']']
    if hw == 'no':
        threads = str(params['threads'])
        args.extend(['--vo=null', '--vd-lavc-threads=' + threads, '--vd-lavc-dav1d-frame-delay=' + threads])
    else:
        args.extend(['--vo=gpu-next', '--gpu-api=' + backend, '--geometry=320x180'])
    label = f'overload-external-{key}-{hw}-{mode}'
    player = Player([*args, str(media)], label)
    try:
        player.wait_video()
        wait(lambda: player.get('video-presented-frame-count'), lambda n: n and n > 0, '首帧已输出')
        assert player.get('hwdec-current') == hw, label
        if mode == 'live':
            assert player.get('video-decoder-live-nonref') is True, label
            result = player.command('set_property', 'file-local-options/vd-lavc-skipframe', 'nonref')
            assert result['error'] == 'success' and player.get('pause'), label
        player.command('set_property', 'pause', False)
        deadline = time.monotonic() + 720
        while not player.get('eof-reached'):
            if time.monotonic() >= deadline:
                raise TimeoutError(label)
            time.sleep(.2)
    finally:
        player.close()
    log = player.log.read_text(encoding='utf-8', errors='replace')
    assert not any(s in log for s in ('[e]', '[f]', 'Lua error:', 'Error while decoding', 'Run command: seek,')), label
    assert log.count('Opening decoder ') == 1 and log.count('Live nonref: ') == (mode == 'live'), label
    assert 'config in time_base: 1/1000000,' in log, label
    frames = {}
    for line in log.splitlines():
        record = re.search(r'Parsed_showinfo_\d+: n:\s*(\d+)\s+pts:\s*(-?\d+)', line)
        if not record:
            continue
        assert int(record[1]) == len(frames), (label, record[1])
        # 用整数微秒恢复容器时基，避免长片的 pts_time 只显示六位有效数字。
        t = round(int(record[2]) * params['hz'] / 1_000_000)
        assert t not in frames, (label, t)
        if direct:
            assert ' fmt:d3d11 ' in line
            frames[t] = []
        else:
            match = re.search(r'plane_checksum:\[([0-9A-F ]+)\]', line)
            assert match, (label, t)
            planes = match[1].split()
            assert len(planes) == (3 if hw == 'no' else 2) and all(len(s) == 8 for s in planes), (label, t)
            frames[t] = planes
    assert frames and list(frames) == sorted(frames), label
    if key != 'fixed':
        print(label, len(frames), flush=True)
    return frames


def external_reference(inputs, hwdec):
    fate = HOST_ROOT / 'tools/fate'
    sources = json.loads((fate / 'samples/d3d11-av1-external.json').read_text(encoding='utf-8'))['inputs']
    expected = (fate / 'ref/overload-av1-external').read_text(encoding='utf-8').splitlines()
    assert len(dict(inputs)) == len(inputs), '同一片段只能指定一次'
    for key, path in inputs:
        params = SAMPLE['external_av1'][key]
        media = Path(path).resolve(strict=True)
        with media.open('rb') as stream:
            assert hashlib.file_digest(stream, 'sha256').hexdigest() == sources[key]['sha256'], key
        assert not hwdec or hwdec in params['paths'], (key, hwdec)
        for hw in ([hwdec] if hwdec else params['paths']):
            frames = {mode: external_frames(key, media, params, hw, mode) for mode in ('full', 'native', 'live')}
            full, native, live = frames['full'], frames['native'], frames['live']
            assert native.keys() <= live.keys() < full.keys(), (key, hw)
            extra = live.keys() - native.keys()
            assert extra <= set(list(full)[:SAMPLE['external_queue_window']]), (key, hw, extra)
            assert all(full[t] == planes for run in (native, live) for t, planes in run.items()), (key, hw)
            # 固定参考来自完整帧头跟踪，摘要覆盖时间戳数值和顺序。原位切换只容许开头已排队的帧。
            def digest(run):
                return hashlib.sha256(''.join(f'{t}\n' for t in run).encode('ascii')).hexdigest()

            planes = 'gpu' if hw == 'd3d11va' else 'exact'
            result = (f'{key} {hw} full={len(full)} retained={len(native)} planes={planes} '
                      f'full_pts={digest(full)} retained_pts={digest(native)}')
            stem = f'external-{key}-{hw}'
            (OUT / (stem + '.txt')).write_text(result + '\n', encoding='utf-8', newline='\n')
            assert [line for line in expected if line.startswith(f'{key} {hw} ')] == [result], result
            details = dict(frames=frames, queued=sorted(extra))
            (OUT / (stem + '.json')).write_text(json.dumps(details) + '\n', encoding='utf-8', newline='\n')
            print(result, flush=True)


def av1_catchup_result(api, hw, trace):
    # 固定样本另有一条 FLAC，不能把 [ad] 的音频初始化算成视频重开。
    assert trace.count('[vd] Opening decoder ') == 1, '原位追赶不能重开视频解码器'
    assert not any(s in trace for s in ('[e]', '[f]', 'Lua error:', 'Error while decoding'))
    switches = re.findall(r'Live nonref: (on|off) \(av1\)', trace)
    assert switches == ['on', 'off'], switches
    assert '"catchup-resyncs":0' in trace and not re.search(r'"catchup-resyncs":[1-9]', trace)
    return f'{api} {hw} av1 default-nonref-default opens=1 resyncs=0'


def av1_hardware(backend, media, catchup):
    # 只生成受影响的编码。预期时间戳来自已核过的 AV1 帧头，不从被测核心推算。
    media = media.resolve(strict=True) if media else fixtures(only={'av1'})['av1']
    sample = SAMPLE['video']
    pts = [round(i * 1000 / sample['fps']) for i in range(sample['fps'] * sample['seconds'])]
    omitted = SAMPLE['av1_nonref_pts_ms']
    expected = [t for t in pts if t not in omitted]
    ref = 'overload-av1-catchup' if catchup else 'overload-av1-mpv'
    reference = (HOST_ROOT / 'tools/fate/ref' / ref).read_text(encoding='utf-8').splitlines()
    for api in ([backend] if backend else ['d3d11', 'vulkan']):
        hw = 'd3d11va' if api == 'd3d11' else 'd3d11va-copy'
        if catchup:
            row = hardware_catchup(api, hw, {'av1': media}, True, reference_only=True)
            trace = Path(row['log']).read_text(encoding='utf-8', errors='replace')
            line = av1_catchup_result(api, hw, trace)
            assert [s for s in reference if s.startswith(api + ' ')] == [line], line
            print(line, flush=True)
            continue
        runs = {}
        for mode in ('full', 'native', 'live'):
            frames = external_frames('fixed', media, {'hz': 1000}, hw, mode, api)
            wanted = pts if mode == 'full' else expected
            assert list(frames) == wanted, (api, mode, len(frames), sorted(frames.keys() ^ set(wanted))[:10])
            if mode != 'full':
                assert all(runs['full'][t] == v for t, v in frames.items()), (api, mode)
            runs[mode] = frames
        (OUT / ('mpv-av1-' + api + '.json')).write_text(
            json.dumps(runs) + '\n', encoding='utf-8', newline='\n')
        dropped = ','.join(str(t) for t in pts if t not in runs['native'])
        line = (f"{api} {hw} full={len(runs['full'])} nonref={len(runs['native'])} "
                f"live={len(runs['live'])} skipped_ms={dropped} "
                f"planes={'gpu' if api == 'd3d11' else 'exact'} opens=1")
        assert [s for s in reference if s.startswith(api + ' ')] == [line], line
        print(line, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--external', nargs=2, action='append', metavar=('KEY', 'PATH'),
                        help='仅验指定的整段 AV1 本地样片，可重复，名称为 op、wild 或 kaguya')
    parser.add_argument('--hwdec', choices=('no', 'd3d11va', 'd3d11va-copy'),
                        help='整段 AV1 验证只跑指定解码路径，默认全部适用路径')
    parser.add_argument('--backend', choices=('d3d11', 'vulkan'), help='仅验证指定输出后端，默认两个后端都验证')
    parser.add_argument('--av1-hardware', action='store_true', help='只验证 AV1 硬解固定帧与原位切换')
    parser.add_argument('--av1-catchup', action='store_true', help='只验证 AV1 硬解自动追赶与恢复')
    parser.add_argument('--av1-sample', type=Path, help='复用按 overload.json 生成的固定 AV1 样本')
    parser.add_argument('--av1-sync-only', action='store_true', help='仅供不支持 AV1 硬解省帧的旧核复验')
    args = parser.parse_args()
    if args.av1_sample and not (args.av1_hardware or args.av1_catchup):
        parser.error('--av1-sample 只用于 AV1 硬解专项')
    if args.av1_hardware or args.av1_catchup:
        if args.external or args.hwdec or args.av1_sync_only or (args.av1_catchup and args.av1_hardware):
            parser.error('AV1 硬解专项每次只选一项，可附加 --backend 和 --av1-sample')
        from run_hidden import ensure_hidden_desktop
        sys.stdout.reconfigure(newline='\n')
        ensure_hidden_desktop()
        return av1_hardware(args.backend, args.av1_sample, args.av1_catchup)
    if args.external:
        if args.backend:
            parser.error('整片检查使用 --hwdec 指定解码路径，不指定输出后端')
        return external_reference(args.external, args.hwdec)
    if args.hwdec:
        parser.error('--hwdec 仅用于 --external')
    # 当前核心在送包前选择 AV1 帧。不能按运行库哈希自动降级测试预期。
    native_av1 = not args.av1_sync_only
    sources = fixtures()
    rows, lines = [], []
    for name, media in {**sources, **fixtures(software_only=True)}.items():
        row = software_reference(name, media)
        rows.append(row)
        line = f"software {name} planes=exact retained={row['native']}/{row['full']} opens=1"
        lines.append(line)
        print(line, flush=True)
    backends = (args.backend,) if args.backend else ('d3d11', 'vulkan')
    for backend in backends:
        for codec, media in sources.items():
            rows.append(trial(backend, codec, media, native_av1))
            mode = 'sync-only' if codec == 'vp9' else 'live-reference-full'
            line = f'{backend} {codec} {mode}-user-hwdec-file-restart PASS'
            lines.append(line)
            print(line, flush=True)
        for codec in SAMPLE['thread_update']['codecs']:
            rows.append(thread_update(backend, codec, sources[codec]))
            line = f'{backend} {codec} software-thread-climb opens=2 selection=preserved'
            lines.append(line)
            print(line, flush=True)
        motion = SAMPLE['motion_filter']
        rows.append(thread_update(backend, motion['codec'], sources[motion['codec']], motion))
        lines.append(f"{backend} {motion['codec']} minterpolate threads={SAMPLE['thread_update']['initial']} "
                     f"removed={SAMPLE['thread_update']['target']} opens=2")
        rows.append(queued_snapshot(backend, sources))
        lines.append(f'{backend} queued-software-hardware-software-vp9-h264 PASS')
        rows.append(notice_pixels(backend, sources['av1']))
        lines.append(f'{backend} notice-top-left-clear-osd-off PASS')
        rows.extend(boundaries(backend, sources))
        line = f'{backend} user-interruption-override-video-only-quality-motion-minterpolate PASS'
        lines.append(line)
        print(line, flush=True)
        rows.append(continuing_catchup(backend, sources['av1'], native_av1))
        if native_av1:
            line = f'{backend} sustained-drops-sticky-single-sync-catchup-thread-climb-no-decoder-reopen PASS'
        else:
            line = f'{backend} sustained-drops-sticky-single-sync-no-decoder-reopen PASS'
        lines.append(line)
        print(line, flush=True)
        hwdec = 'd3d11va' if backend == 'd3d11' else 'd3d11va-copy'
        line = f'{backend} hardware-nonref-frames ' + hardware_reference_counts(backend, hwdec, sources, native_av1)
        lines.append(line)
        print(line, flush=True)
        rows.append(hardware_catchup(backend, hwdec, sources, native_av1))
        line = f'{backend} hardware-reference-recover-and-sync-only PASS'
        lines.append(line)
        print(line, flush=True)
    actual = '\n'.join(lines) + '\n'
    suffix = '-' + args.backend if args.backend else ''
    (OUT / ('actual' + suffix + '.txt')).write_text(actual, encoding='utf-8', newline='\n')
    reference = 'overload-av1-nonref' if native_av1 else 'overload'
    expected = (HOST_ROOT / 'tools/fate/ref' / reference).read_text(encoding='utf-8')
    if args.backend:
        expected = ''.join(r for r in expected.splitlines(keepends=True)
                           if r.startswith(('software ', args.backend + ' ')))
    assert actual == expected
    data = json.dumps(dict(passed=True, rows=rows), ensure_ascii=False, indent=2)
    (OUT / ('results' + suffix + '.json')).write_text(data + '\n', encoding='utf-8', newline='\n')


if __name__ == '__main__':
    main()
