"""在独立隐藏桌面串行实测完整配置的音频状态切换与关闭恢复。"""
import argparse
from datetime import datetime
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
import sys
import time
import traceback
import uuid

import win32api
import win32con
import win32event
import win32process
import win32service


ROOT = Path(__file__).resolve().parents[4]
HERE = Path(__file__).resolve().parent
FATE_ROOT = ROOT / 'tools/fate'
SCENARIOS = HERE / 'samples/scenarios.json'
REFERENCE = HERE / 'ref/sound'
WORK_ROOT = ROOT / 'tmp/finish/sound'


def now_label():
    """生成仅位于允许工作目录内的唯一运行名。"""
    return datetime.now().strftime('%Y%m%d-%H%M%S') + f'-{os.getpid()}'


def wait(player, prop, expected, timeout=12):
    """等待属性满足条件，超时时保留最后一个值用于定位。"""
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        try:
            last = player.get(prop)
        except (OSError, RuntimeError, TimeoutError):
            last = None
        if expected(last) if callable(expected) else last == expected:
            return last
        if player.process.poll() is not None:
            raise RuntimeError(f'播放器提前退出，等待 {prop} 时最后值 {last!r}')
        time.sleep(.025)
    raise AssertionError((prop, last, expected, player.log))


def command(player, *args):
    """执行 IPC 命令并拒绝非 success 回应。"""
    reply = player.command(*args)
    assert reply.get('error') == 'success', (args, reply)
    return reply.get('data')


def set_property(player, prop, value):
    """设置属性并等待其可见，避免后续读取旧状态。"""
    command(player, 'set_property', prop, value)
    wait(player, prop, value)


def wait_stable(player, getter, quiet=.35, timeout=3):
    """等一组可观察属性连续静默，捕获脚本异步重建后的最终状态。"""
    deadline = time.monotonic() + timeout
    last = None
    since = time.monotonic()
    while time.monotonic() < deadline:
        current = json.dumps(getter(), sort_keys=True, ensure_ascii=False, default=str)
        if current == last:
            if time.monotonic() - since >= quiet:
                return json.loads(current)
        else:
            last = current
            since = time.monotonic()
        time.sleep(.025)
    return json.loads(last) if last is not None else {}


def af_entries(player):
    """返回当前音频滤镜原生列表。"""
    value = player.get('af')
    return value if isinstance(value, list) else []


def filter_flags(entries):
    """把滤镜实例压缩为 EQ、响度处理数量、升混标记。"""
    equalizer = 0
    normalizers = 0
    upmix = False
    for entry in entries:
        text = json.dumps(entry, ensure_ascii=False, sort_keys=True).lower()
        if 'fate-eq' in text or 'equalizer=' in text:
            equalizer += 1
        if 'dynaudnorm' in text or 'loudnorm' in text:
            normalizers += 1
        if 'audio-upmix' in text:
            upmix = True
    return {'eq': equalizer, 'norm': normalizers, 'upmix': upmix}


def af_flags(player):
    """读取当前音频滤镜的稳定语义摘要。"""
    return filter_flags(af_entries(player))


def decoder_class(player):
    """按音轨实际选中的解码器区分对象渲染和原生解码。"""
    track = player.get('current-tracks/audio') or {}
    decoder = str(track.get('decoder') or '')
    # ad 只是请求列表；对象解码器对不支持格式会回落，不能把 ad=orender 当成实际命中。
    return 'orender' if decoder == 'orender' else 'native'


def wait_expected_decoder(player, spec):
    """等待固定样例实际命中的解码器，避免把请求列表误当作结果。"""
    return wait(player, 'current-tracks/audio/decoder', spec['expected_decoder'])


def source_channels(player):
    """读取当前源音轨的真实声道数。"""
    track = player.get('current-tracks/audio') or {}
    value = track.get('demux-channel-count')
    return int(value) if value else 0


def output_channels(player):
    """等待并读取音频输出协商后的声道数。"""
    value = player.get('audio-out-params/channel-count')
    if value:
        return int(value)
    devices = player.get('user-data/audio-devices')
    if isinstance(devices, dict) and devices.get('output_channels'):
        return int(devices['output_channels'])
    return 0


def channel_policy(player):
    """将 mpv 布局字符串归类为自动或显式通道数。"""
    value = str(player.get('audio-channels') or '')
    if value in ('auto', 'auto-safe'):
        return value
    if value.startswith('mono'):
        return 'mono'
    if value.startswith('stereo'):
        return 'stereo'
    parts = [part for part in value.split('-') if part]
    return f'explicit{len(parts)}' if parts else 'unknown'


def number_label(value):
    """把数值压缩为稳定且便于逐字比较的字符串。"""
    if isinstance(value, bool):
        return 'true' if value else 'false'
    if isinstance(value, (int, float)):
        return str(int(value)) if float(value).is_integer() else f'{value:g}'
    return str(value)


def boolean_bits(value):
    """布尔属性用 0/1 输出。"""
    return '1' if value else '0'


def owned_spatial_info(player, config):
    """核对脚本派生配置确实位于隔离配置目录内。"""
    value = str(player.get('ad-orender-config') or '')
    if not value:
        return {'path': '', 'exists': False, 'generator': ''}
    path = Path(value)
    try:
        path.resolve().relative_to(config.resolve())
        inside = True
    except ValueError:
        inside = False
    text = path.read_text(encoding='utf-8', errors='replace') if path.is_file() else ''
    generator = ''
    for line in text.splitlines():
        if 'object_generator_id:' in line:
            generator = line.split(':', 1)[1].strip()
            break
    return {'path': value, 'exists': path.is_file(), 'inside': inside, 'generator': generator}


class SessionFactory:
    """复用现有 Player 与 isolated-config，并验证每次窗口归属隐藏桌面。"""

    def __init__(self, config, run_dir, name, desktop, spec, root):
        self.config = config
        self.run_dir = run_dir
        self.name = name
        self.desktop = desktop
        self.spec = spec
        self.root = root
        self.players = []
        self.launches = []
        self.issues = []

        player_ns = runpy.run_path(str(root / 'tools/validate-modernization.py'))
        player_ns['OUT'] = run_dir / 'mpv'
        (run_dir / 'mpv').mkdir(parents=True, exist_ok=True)
        self.player_class = player_ns['Player']

        env = os.environ.copy()
        for key in ('APPDATA', 'LOCALAPPDATA'):
            isolated = run_dir / f'{name}-{key}'
            isolated.mkdir(parents=True, exist_ok=True)
            env[key] = str(isolated)
        env['PYTHONDONTWRITEBYTECODE'] = '1'
        self.env = env

    def media(self, key='media'):
        return self.root / 'tools/fate' / self.spec[key]

    def open(self, tag, extra_args=()):
        """在继承的隐藏桌面上启动完整配置播放器并核对窗口 PID。"""
        args = [
            '--config-dir=' + str(self.config),
            '--pause',
            '--no-resume-playback',
            '--ao=null',
            '--gpu-api=d3d11',
            '--gpu-context=d3d11',
            '--force-window=immediate',
            '--script-opts-append=webui-disable=yes',
            '--script-opts-append=window_foreground-enabled=no',
            '--no-ytdl',
            '--input-media-keys=no',
            '--focus-on=never',
            '--no-border',
            '--no-fullscreen',
            '--geometry=960x540',
            '--hwdec=no',
            '--msg-level=all=info',
            *self.spec.get('extra_args', []),
            *extra_args,
            str(self.media()),
        ]
        player = self.player_class(
            args,
            f'{self.name}-{tag}',
            executable=self.root / 'mpv.exe',
            cwd=self.config, desktop=self.desktop,
            env=self.env,
        )
        self.players.append(player)
        player.wait_video()
        wait(player, 'vo-configured', True, timeout=20)

        desk = win32service.GetThreadDesktop(win32api.GetCurrentThreadId())
        actual_desktop = win32service.GetUserObjectInformation(desk, 2)
        assert actual_desktop == self.desktop, (actual_desktop, self.desktop)
        deadline = time.monotonic() + 12
        window_pids = []
        while time.monotonic() < deadline:
            window_pids = [
                win32process.GetWindowThreadProcessId(window)[1]
                for window in desk.EnumDesktopWindows()
            ]
            if player.process.pid in window_pids:
                break
            time.sleep(.025)
        assert player.process.pid in window_pids, (player.process.pid, window_pids)

        wait(player, 'current-tracks/audio', lambda value: isinstance(value, dict), timeout=20)
        wait(player, 'audio-params', lambda value: isinstance(value, dict)
             and value.get('samplerate', 0) > 0, timeout=20)
        wait(player, 'user-data/audio-passthrough/mode', lambda value: value is not None)
        wait(player, 'user-data/audio-controls/loudness', lambda value: value is not None)
        wait(player, 'user-data/spatial/generator', lambda value: value is not None)
        wait(player, 'seeking', False)
        self.launches.append({
            'tag': tag,
            'desktop': actual_desktop,
            'pid': player.process.pid,
            'window_pids': window_pids,
        })
        return player

    def close(self, player):
        """正常发送退出命令并核对零退出码。"""
        player.close()
        code = player.process.returncode
        if player in self.players:
            self.players.remove(player)
        assert code == 0, (self.name, code, player.log)
        text = player.log.read_text(encoding='utf-8', errors='replace')
        assert '[simple_mpv_webui]' not in text and '[mpv_torrserver]' not in text, player.log
        errors = [
            line for line in text.splitlines()
            if '[e]' in line or '[f]' in line or 'Lua error:' in line
        ]
        if errors:
            self.issues.extend(errors[:8])

    def close_remaining(self):
        """异常路径也只通过正常退出收尾，并保留退出码错误。"""
        while self.players:
            player = self.players[-1]
            try:
                player.close()
                if player.process.returncode != 0:
                    self.issues.append(f'异常收尾退出码 {player.process.returncode}: {player.log}')
            finally:
                self.players.remove(player)


def set_aid(player, aid):
    """切换内封音轨并等待解码器重新就绪。"""
    command(player, 'set_property', 'aid', aid)
    wait(player, 'current-tracks/audio/id', aid)
    wait(player, 'seeking', False)


def stable_audio(player):
    """取得轨道切换完成后的稳定可观察状态。"""
    return wait_stable(player, lambda: {
        'aid': player.get('current-tracks/audio/id'),
        'decoder': decoder_class(player),
        'output': output_channels(player),
        'policy': channel_policy(player),
        'filters': af_flags(player),
    })


def scenario_layout_track_switch(session, spec):
    """真实用户按不同布局切换内封音轨，再在立体声上启用并退出升混。"""
    player = session.open('main')
    try:
        source = []
        out = []
        for aid in (1, 2, 3, 4):
            set_aid(player, aid)
            state = stable_audio(player)
            source.append(source_channels(player))
            out.append(state['output'])
        observations = {'source': source, 'out': out}

        set_aid(player, 3)
        command(player, 'script-message-to', 'audio_controls', 'upmix', 'film')
        wait(player, 'user-data/audio-controls/upmix_active', True)
        wait(player, 'audio-out-params/channel-count', 12)
        stereo_on = stable_audio(player)
        observations['stereo_on'] = stereo_on

        set_aid(player, 4)
        wait(player, 'user-data/audio-controls/upmix_active', False)
        mono = stable_audio(player)
        observations['mono'] = mono

        set_aid(player, 1)
        multi = stable_audio(player)
        observations['multi'] = multi

        set_aid(player, 3)
        wait(player, 'user-data/audio-controls/upmix_active', True)
        wait(player, 'audio-out-params/channel-count', 12)
        restore = stable_audio(player)
        observations['restore_stereo'] = restore

        command(player, 'script-message-to', 'audio_controls', 'upmix', 'off')
        command(player, 'script-message-to', 'audio_passthrough', 'set', 'off')
        wait(player, 'user-data/audio-controls/upmix_active', False)
        wait(player, 'user-data/audio-passthrough/mode', 'off')
    finally:
        session.close(player)

    def clean_flag(state):
        return 'clean' if not state['filters']['upmix'] else 'stale'

    line = (
        'layout-track-switch: source=' + ','.join(map(str, source))
        + ' out=' + ','.join(map(str, out))
        + f" upmix_stereo=on/{stereo_on['output']}"
        + f" mono={clean_flag(mono)}/{mono['policy']}/{mono['output']}"
        + f" multi={clean_flag(multi)}/{multi['policy']}/{multi['output']}"
        + f" restore_stereo=on/{restore['output']}"
    )
    return line, observations


def scenario_eq_mono_volume_chain(session, spec):
    """外部 EQ 与菜单响度、单声道下混、音量和旧 F2/清空快捷键并存。"""
    player = session.open('main')
    try:
        set_aid(player, 3)
        command(player, 'af', 'add', '@fate-eq:lavfi=[equalizer=f=1000:t=q:w=1:g=6]')
        wait(player, 'af', lambda value: af_flags(player)['eq'] == 1)

        set_property(player, 'audio-normalize-downmix', True)
        set_property(player, 'volume', 92)
        set_property(player, 'mute', True)
        set_property(player, 'mute', False)
        set_property(player, 'audio-channels', 'mono')
        wait(player, 'audio-out-params/channel-count', 1)
        mono = output_channels(player)
        set_property(player, 'audio-channels', 'stereo')
        wait(player, 'audio-out-params/channel-count', 2)
        stereo = output_channels(player)

        command(player, 'script-message-to', 'audio_controls', 'loudness', 'r128')
        wait(player, 'user-data/audio-controls/loudness_active', True)
        wait(player, 'af', lambda value: af_flags(player)['norm'] == 1
             and af_flags(player)['eq'] == 1)
        initial = stable_audio(player)

        command(player, 'keypress', 'F2')
        time.sleep(.4)
        f2 = stable_audio(player)

        command(player, 'keypress', 'ALT+`')
        time.sleep(.4)
        cleared = stable_audio(player)

        command(player, 'script-message-to', 'audio_controls', 'loudness', 'off')
        wait(player, 'user-data/audio-controls/loudness_active', False)
        observations = {
            'initial': initial,
            'mono': mono,
            'stereo': stereo,
            'volume': player.get('volume'),
            'mute': player.get('mute'),
            'downmix': player.get('audio-normalize-downmix'),
            'f2': f2,
            'clear': cleared,
        }
    finally:
        session.close(player)

    line = (
        f"eq-mono-volume-chain: initial=eq{initial['filters']['eq']}/norm{initial['filters']['norm']}"
        + f" mono={mono} stereo={stereo}"
        + f" volume={number_label(observations['volume'])}"
        + f" mute={number_label(observations['mute'])}"
        + f" downmix={number_label(observations['downmix'])}"
        + f" f2=eq{f2['filters']['eq']}/norm{f2['filters']['norm']}"
        + f" clear=eq{cleared['filters']['eq']}/norm{cleared['filters']['norm']}"
    )
    return line, observations


def scenario_spatial_mode_cycle(session, spec):
    """PCM 样例请求空间模式后核对回落后的真实原生解码路径与清理。"""
    player = session.open('main')
    try:
        set_aid(player, 2)
        start = stable_audio(player)
        initial_config = str(player.get('ad-orender-config') or '')

        command(player, 'script-message', 'spatial-set-generator', 'pad')
        wait(player, 'user-data/spatial/generator', 'pad')
        wait(player, 'user-data/audio-passthrough/mode', 'speakers')
        wait(player, 'ad', 'orender')
        wait_expected_decoder(player, spec)
        wait(player, 'audio-out-params/channel-count', 12)
        pad = stable_audio(player)
        pad_info = owned_spatial_info(player, session.config)

        command(player, 'script-message', 'spatial-set-generator', 'dirac')
        wait(player, 'user-data/spatial/generator', 'dirac')
        wait(player, 'ad', 'orender')
        wait_expected_decoder(player, spec)
        wait(player, 'audio-out-params/channel-count', 12)
        dirac = stable_audio(player)
        dirac_info = owned_spatial_info(player, session.config)

        command(player, 'script-message-to', 'audio_passthrough', 'set', 'binaural')
        wait(player, 'user-data/audio-passthrough/mode', 'binaural')
        wait(player, 'ad', 'orender')
        wait_expected_decoder(player, spec)
        wait(player, 'audio-out-params/channel-count', 2)
        binaural = stable_audio(player)

        command(player, 'script-message-to', 'audio_passthrough', 'set', 'speakers')
        wait(player, 'user-data/audio-passthrough/mode', 'speakers')
        wait(player, 'ad', 'orender')
        wait_expected_decoder(player, spec)
        wait(player, 'audio-out-params/channel-count', 12)
        speakers = stable_audio(player)

        command(player, 'script-message-to', 'audio_passthrough', 'set', 'off')
        wait(player, 'user-data/audio-passthrough/mode', 'off')
        wait(player, 'ad', lambda value: value != 'orender')
        wait_expected_decoder(player, spec)
        off = stable_audio(player)
        kept = owned_spatial_info(player, session.config)

        command(player, 'script-message', 'spatial-set-generator', 'off')
        wait(player, 'user-data/spatial/generator', 'off')
        wait(player, 'ad-orender-config', initial_config)
        cleanup_info = owned_spatial_info(player, session.config)
        observations = {
            'start': start,
            'pad': pad,
            'pad_info': pad_info,
            'dirac': dirac,
            'dirac_info': dirac_info,
            'binaural': binaural,
            'speakers': speakers,
            'off': off,
            'kept': kept,
            'cleanup': cleanup_info,
        }
    finally:
        session.close(player)

    pad_mark = 'yes' if pad_info['exists'] and pad_info['inside'] and pad_info['generator'] == 'pad' else 'no'
    dirac_mark = (
        'yes' if dirac_info['exists'] and dirac_info['inside']
        and dirac_info['generator'] == 'dirac' else 'no'
    )
    keep_mark = 'yes' if kept['exists'] and kept['generator'] == 'dirac' else 'no'
    cleanup_mark = (
        'config-restored/cache-removed'
        if not cleanup_info['path'] and not Path(pad_info['path']).exists() else 'config-restored/cache-left'
    )
    # 使用步骤快照拼装，避免关闭后的实时属性被后一次会话状态覆盖。
    line = (
        f"spatial-mode-cycle: start=off/{start['decoder']}"
        + f" pad=speakers/{pad['decoder']}/{pad['output']}"
        + f" pad-config={pad_mark}"
        + f" dirac=speakers/{dirac['decoder']}/{dirac['output']}"
        + f" dirac-config={dirac_mark}"
        + f" binaural=binaural/{binaural['decoder']}/{binaural['output']}"
        + f" speakers=speakers/{speakers['decoder']}/{speakers['output']}"
        + f" off=off/{off['decoder']} generator=dirac/keep={keep_mark}"
        + f" cleanup={cleanup_mark}"
    )
    return line, observations


def scenario_omniphony_formats(session, spec):
    """真实解码 E-AC-3、TrueHD、DTS 与 IAMF，核对对象渲染和双耳输出。"""
    player = session.open('main')
    samples = session.root / 'tools/fate/finish/sound/samples'

    def load_sample(path):
        command(player, 'set_property', 'pause', True)
        wait(player, 'pause', True)
        log_offset = player.log.stat().st_size if player.log.is_file() else 0
        command(player, 'loadfile', str(path), 'replace')
        wait(player, 'path', lambda value: value and Path(value).resolve() == path.resolve())
        wait(player, 'current-tracks/audio', lambda value: isinstance(value, dict)
             and value.get('codec'))
        wait(player, 'audio-params', lambda value: isinstance(value, dict)
             and value.get('samplerate', 0) > 0)
        command(player, 'set_property', 'loop-file', 'inf')
        return log_offset

    def log_since(offset):
        if not player.log.is_file():
            return ''
        with player.log.open('rb') as handle:
            handle.seek(offset)
            return handle.read().decode('utf-8', errors='replace')

    def wait_log_output(offset, channels, timeout=20):
        """等待最终音频输出，而不是误把渲染器内部固定的 12 声道当作双耳输出。"""
        deadline = time.monotonic() + timeout
        pattern = re.compile(rf'\[cplayer\] AO: \[null\].*?\s{channels}ch(?: |$)')
        while time.monotonic() < deadline:
            text = log_since(offset)
            if pattern.search(text):
                return text
            if player.process.poll() is not None:
                raise RuntimeError('播放器在等待 Omniphony 输出时退出')
            time.sleep(.025)
        raise AssertionError(('Omniphony 最终输出声道', channels, log_since(offset)[-2000:]))

    def enable_speakers(offset):
        command(player, 'script-message-to', 'audio_passthrough', 'set', 'speakers')
        wait(player, 'user-data/audio-passthrough/mode', 'speakers')
        wait(player, 'ad', 'orender')
        wait(player, 'current-tracks/audio/decoder', 'orender', timeout=20)
        command(player, 'set_property', 'pause', False)
        wait(player, 'pause', False)
        text = wait_log_output(offset, 12)
        time.sleep(.3)
        state = stable_audio(player)
        state['log_channels'] = 12
        assert 'render failed' not in text.lower(), text[-2000:]
        command(player, 'set_property', 'pause', True)
        wait(player, 'pause', True)
        return state

    try:
        samples_to_check = [
            ('eac3', samples / 'omniphony-eac3.mkv'),
            ('truehd', samples / 'omniphony-truehd.mkv'),
            ('dts', samples / 'omniphony-dts.mkv'),
            ('iamf', samples / 'omniphony-iamf.iamf'),
        ]
        observations = {}
        for name, path in samples_to_check:
            offset = load_sample(path)
            observations[name] = enable_speakers(offset)

        offset = load_sample(samples / 'omniphony-eac3.mkv')
        command(player, 'script-message-to', 'audio_passthrough', 'set', 'binaural')
        wait(player, 'user-data/audio-passthrough/mode', 'binaural')
        wait(player, 'ad', 'orender')
        wait(player, 'current-tracks/audio/decoder', 'orender', timeout=20)
        command(player, 'set_property', 'pause', False)
        wait(player, 'pause', False)
        wait_log_output(offset, 2)
        time.sleep(.3)
        binaural = stable_audio(player)
        binaural['log_channels'] = 2
        command(player, 'script-message-to', 'audio_passthrough', 'set', 'off')
        wait(player, 'user-data/audio-passthrough/mode', 'off')

        # 同一内封文件连续换轨，覆盖真实 aid 观察器、旧轨道元数据和新换轨接管旧事务。
        offset = load_sample(samples / 'omniphony-tracks.mkv')
        command(player, 'script-message-to', 'audio_passthrough', 'set', 'speakers')
        wait(player, 'user-data/audio-passthrough/mode', 'speakers')
        command(player, 'set_property', 'pause', False)
        wait(player, 'pause', False)
        wait_log_output(offset, 12)
        process_id = player.process.pid
        track_sequence = [(1, 'eac3'), (2, 'truehd'), (3, 'dts'), (2, 'truehd'), (1, 'eac3')] * 2
        for aid, codec in track_sequence:
            command(player, 'set_property', 'aid', aid)
            wait(player, 'current-tracks/audio/id', aid)
            wait(player, 'current-tracks/audio/codec', codec)
            wait(player, 'current-tracks/audio/decoder', 'orender', timeout=20)
            wait(player, 'seeking', False)
            wait(player, 'user-data/audio-passthrough/mode', 'speakers')
            time.sleep(.15)
            assert player.process.pid == process_id
            switched = stable_audio(player)
            assert switched['decoder'] == 'orender' and switched['output'] == 12, switched
        command(player, 'script-message-to', 'audio_passthrough', 'set', 'off')
        wait(player, 'user-data/audio-passthrough/mode', 'off')
        wait(player, 'current-tracks/audio/decoder', lambda value: value != 'orender', timeout=20)
    finally:
        session.close(player)

    def render(name):
        item = observations[name]
        return f"{name}={item['decoder']}/{item['log_channels']}"

    line = (
        'omniphony-formats: '
        + ' '.join(render(name) for name in ('eac3', 'truehd', 'dts', 'iamf'))
        + f" binaural={binaural['decoder']}/{binaural['log_channels']}"
        + ' tracks=eac3>truehd>dts>truehd>eac3/x2 pid=kept output=12'
    )
    return line, {'formats': observations, 'binaural': binaural}


def scenario_auto_mode_restore(session, spec):
    """菜单升混和空间生成器自动开启音箱模式后，关闭时应恢复原模式。"""
    player = session.open('main')
    try:
        set_aid(player, 3)
        initial_config = str(player.get('ad-orender-config') or '')

        command(player, 'script-message-to', 'audio_controls', 'upmix', 'film')
        wait(player, 'user-data/audio-controls/upmix_active', True)
        wait(player, 'user-data/audio-passthrough/mode', 'speakers')
        wait(player, 'audio-out-params/channel-count', 12)
        upmix_on = stable_audio(player)

        command(player, 'script-message-to', 'audio_controls', 'upmix', 'off')
        wait(player, 'user-data/audio-controls/upmix_active', False)
        upmix_off_state = wait_stable(player, lambda: {
            'mode': player.get('user-data/audio-passthrough/mode'),
            'decoder': decoder_class(player),
            'output': output_channels(player),
            'filters': af_flags(player),
        })

        command(player, 'script-message-to', 'audio_passthrough', 'set', 'off')
        wait(player, 'user-data/audio-passthrough/mode', 'off')
        wait(player, 'audio-out-params/channel-count', 2)

        command(player, 'script-message', 'spatial-set-generator', 'pad')
        wait(player, 'user-data/spatial/generator', 'pad')
        wait(player, 'user-data/audio-passthrough/mode', 'speakers')
        wait(player, 'ad', 'orender')
        wait_expected_decoder(player, spec)
        # 当前固定音轨为立体声 PCM，orender 回落原生后保持两声道输出。
        wait(player, 'audio-out-params/channel-count', 2)
        spatial_on = stable_audio(player)

        command(player, 'script-message', 'spatial-set-generator', 'off')
        wait(player, 'user-data/spatial/generator', 'off')
        wait(player, 'ad-orender-config', initial_config)
        spatial_off_state = wait_stable(player, lambda: {
            'mode': player.get('user-data/audio-passthrough/mode'),
            'decoder': decoder_class(player),
            'output': output_channels(player),
            'config': str(player.get('ad-orender-config') or ''),
        })

        command(player, 'script-message-to', 'audio_passthrough', 'set', 'off')
        wait(player, 'user-data/audio-passthrough/mode', 'off')
        observations = {
            'upmix_on': upmix_on,
            'upmix_off': upmix_off_state,
            'spatial_on': spatial_on,
            'spatial_off': spatial_off_state,
        }
    finally:
        session.close(player)

    up_clean = 'none' if not upmix_off_state['filters']['upmix'] else 'stale'
    spatial_config = 'config-restored' if not spatial_off_state['config'] else 'config-left'
    line = (
        f"auto-mode-restore: upmix_off=mode:{upmix_off_state['mode']}"
        + f"/af:{up_clean}/{upmix_off_state['decoder']}/{upmix_off_state['output']}"
        + f" spatial_off=mode:{spatial_off_state['mode']}"
        + f"/{spatial_config}/{spatial_off_state['decoder']}/{spatial_off_state['output']}"
    )
    return line, observations


def scenario_close_reopen_clean(session, spec):
    """正常关闭后重开同一隔离配置，核对持久偏好与临时状态边界。"""
    first = session.open('first')
    try:
        set_aid(first, 1)
        command(first, 'script-message', 'spatial-set-generator', 'pad')
        wait(first, 'user-data/spatial/generator', 'pad')
        wait(first, 'user-data/audio-passthrough/mode', 'speakers')
        wait(first, 'ad', 'orender')
        wait_expected_decoder(first, spec)
        command(first, 'script-message-to', 'audio_controls', 'loudness', 'dialogue')
        wait(first, 'user-data/audio-controls/loudness_active', True)
        wait(first, 'af', lambda value: af_flags(first)['norm'] == 1)

        set_property(first, 'volume', 77)
        set_property(first, 'mute', True)
        set_property(first, 'mute', False)
        set_property(first, 'audio-delay', .2)
        set_property(first, 'audio-normalize-downmix', True)
        set_property(first, 'audio-channels', 'mono')
        first_owned = owned_spatial_info(first, session.config)
        wait_stable(first, lambda: {
            'mode': first.get('user-data/audio-passthrough/mode'),
            'volume': first.get('volume'),
            'filters': af_flags(first),
        })
        first_state = {
            'generator': first.get('user-data/spatial/generator'),
            'mode': first.get('user-data/audio-passthrough/mode'),
            'decoder': decoder_class(first),
            'filters': af_flags(first),
            'volume': first.get('volume'),
            'mute': first.get('mute'),
            'delay': first.get('audio-delay'),
            'downmix': first.get('audio-normalize-downmix'),
            'channels': channel_policy(first),
        }
    finally:
        session.close(first)
    first_cache_removed = bool(first_owned['path']) and not Path(first_owned['path']).exists()

    second = session.open('second')
    try:
        wait(second, 'user-data/spatial/generator', 'pad')
        wait(second, 'user-data/audio-passthrough/mode', 'speakers')
        wait(second, 'ad', 'orender')
        wait_expected_decoder(second, spec)
        wait(second, 'af', lambda value: af_flags(second)['norm'] == 1)
        wait_stable(second, lambda: {
            'mode': second.get('user-data/audio-passthrough/mode'),
            'volume': second.get('volume'),
            'delay': second.get('audio-delay'),
            'channels': channel_policy(second),
            'filters': af_flags(second),
        })
        second_info = owned_spatial_info(second, session.config)
        second_state = {
            'generator': second.get('user-data/spatial/generator'),
            'mode': second.get('user-data/audio-passthrough/mode'),
            'decoder': decoder_class(second),
            'filters': af_flags(second),
            'volume': second.get('volume'),
            'mute': second.get('mute'),
            'delay': second.get('audio-delay'),
            'downmix': second.get('audio-normalize-downmix'),
            'channels': channel_policy(second),
        }

        command(second, 'script-message-to', 'audio_controls', 'loudness', 'off')
        command(second, 'script-message', 'spatial-set-generator', 'off')
        command(second, 'script-message-to', 'audio_passthrough', 'set', 'off')
        wait(second, 'user-data/audio-passthrough/mode', 'off')
        wait(second, 'user-data/spatial/generator', 'off')
        wait(second, 'user-data/audio-controls/loudness_active', False)
        wait(second, 'ad-orender-config', '')
        wait(second, 'ad', lambda value: value != 'orender')
        wait_expected_decoder(second, spec)
        wait_stable(second, lambda: {
            'mode': second.get('user-data/audio-passthrough/mode'),
            'decoder': decoder_class(second),
            'filters': af_flags(second),
            'config': str(second.get('ad-orender-config') or ''),
        })
        cleanup_state = {
            'mode': second.get('user-data/audio-passthrough/mode'),
            'decoder': decoder_class(second),
            'filters': af_flags(second),
            'config': str(second.get('ad-orender-config') or ''),
        }
    finally:
        session.close(second)
    second_cache_removed = bool(second_info['path']) and not Path(second_info['path']).exists()

    first_mark = '/'.join([
        str(first_state['generator']),
        str(first_state['mode']),
        first_state['decoder'],
        f"loud{first_state['filters']['norm']}",
        f"vol{number_label(first_state['volume'])}",
        f"mute{boolean_bits(first_state['mute'])}",
        f"delay{number_label(first_state['delay'])}",
        f"downmix{boolean_bits(first_state['downmix'])}",
        f"ch:{first_state['channels']}",
    ])
    reopen_mark = '/'.join([
        str(second_state['generator']),
        str(second_state['mode']),
        second_state['decoder'],
        f"loud{second_state['filters']['norm']}",
        f"vol{number_label(second_state['volume'])}",
        f"mute{boolean_bits(second_state['mute'])}",
        f"delay{number_label(second_state['delay'])}",
        f"downmix{boolean_bits(second_state['downmix'])}",
        f"ch:{second_state['channels']}",
    ])
    cleanup_mark = (
        'off/native/loud0/config-restored/owned-removed'
        if cleanup_state['mode'] == 'off' and cleanup_state['decoder'] == 'native'
        and cleanup_state['filters']['norm'] == 0 and not cleanup_state['config']
        and second_cache_removed else
        f"{cleanup_state['mode']}/{cleanup_state['decoder']}/loud{cleanup_state['filters']['norm']}"
        f"/{'config-restored' if not cleanup_state['config'] else 'config-left'}"
        f"/{'owned-removed' if second_cache_removed else 'owned-left'}"
    )
    close_mark = 'normal/owned-removed' if first_cache_removed else 'normal/owned-left'
    line = (
        f'close-reopen-clean: first={first_mark} close={close_mark} '
        f'reopen={reopen_mark} cleanup={cleanup_mark}'
    )
    return line, {
        'first': first_state,
        'first_owned': first_owned,
        'first_cache_removed': first_cache_removed,
        'reopen': second_state,
        'second_owned': second_info,
        'second_cache_removed': second_cache_removed,
        'cleanup': cleanup_state,
    }


def scenario_speaker_ownership(session, spec):
    """两项处理共享音箱模式，手动选择优先于自动恢复。"""
    player = session.open('main')
    mode = 'user-data/audio-passthrough/mode'
    def upmix(value):
        command(player, 'script-message-to', 'audio_controls', 'upmix', value)
        wait(player, 'user-data/audio-controls/upmix', value)

    def generator(value):
        command(player, 'script-message', 'spatial-set-generator', value)
        wait(player, 'user-data/spatial/generator', value)

    try:
        set_aid(player, 3)
        upmix('film')
        wait(player, mode, 'speakers')
        generator('pad')
        upmix('off')
        wait(player, 'user-data/audio-controls/upmix_active', False)
        wait(player, 'ad', 'orender')
        shared = stable_audio(player)
        assert player.get(mode) == 'speakers'
        generator('off')
        wait(player, mode, 'off')
        wait(player, 'audio-out-params/channel-count', 2)
        command(player, 'script-message-to', 'audio_passthrough', 'set', 'speakers')
        wait(player, mode, 'speakers')
        generator('dirac')
        wait(player, 'ad-orender-config', lambda v: v and 'spatial-' in v)
        generator('off')
        wait(player, 'ad-orender-config', '')
        manual = stable_audio(player)
        assert player.get(mode) == 'speakers'
        command(player, 'script-message-to', 'audio_passthrough', 'set', 'binaural')
        wait(player, mode, 'binaural')
        upmix('music')
        wait(player, 'user-data/audio-controls/upmix_active', False)
        headphones = stable_audio(player)
        assert player.get(mode) == 'binaural' and headphones['output'] == 2
        upmix('off')
        command(player, 'script-message-to', 'audio_passthrough', 'set', 'off')
        wait(player, mode, 'off')
    finally:
        session.close(player)
    return ('speaker-ownership: shared=speakers released=off explicit=speakers headphones=binaural/2',
            {'shared': shared, 'manual': manual, 'headphones': headphones})


def scenario_hold_speed(session, spec):
    """实际长按右键，观察变速进出时有无重开设备、音频欠载和集中丢帧。"""
    # 重复封装既有 24 fps 画面和 48 kHz 立体声 PCM，测试期间不跨越文件末尾。
    media = session.run_dir / 'hold-speed.mkv'
    subprocess.run([
        str(session.root / 'runtimes/ffmpeg/ffmpeg.exe'), '-nostdin', '-v', 'error',
        '-stream_loop', '9', '-i', str(session.media()), '-map', '0:v:0', '-map', '0:a:2',
        '-c', 'copy', str(media),
    ], cwd=session.run_dir, check=True, timeout=30)
    session.spec = dict(spec, media=str(media))
    player = session.open('main')
    try:
        assert player.get('audio-params/format') == 's16'
        assert player.get('audio-pitch-correction') is True
        original = player.get('gapless-audio')
        set_property(player, 'pause', False)
        wait(player, 'time-pos', lambda v: v is not None and v >= 2.0)
        begin = player.get('audio-pts')
        drops = player.get('frame-drop-count')
        command(player, 'keydown', 'RIGHT')
        try:
            peak = wait(player, 'speed', spec['peak'], timeout=4)
            high = player.get('audio-pts')
        finally:
            command(player, 'keyup', 'RIGHT')
        wait(player, 'speed', 1.0, timeout=4)
        # 按音频时间戳确认变速末端已播放完，再核对完整的进入和退出过程。
        restored = player.get('audio-pts')
        end = wait(player, 'audio-pts', lambda v: v is not None and v > restored + 0.5)
        assert begin < high < restored < end, (begin, high, restored, end)
        dropped = player.get('frame-drop-count') - drops
        assert player.get('audio-pitch-correction') is True
        command(player, 'stop')
        wait(player, 'idle-active', True)
        unchanged = player.get('gapless-audio') == original
    finally:
        session.close(player)

    log = player.log.read_text(encoding='utf-8', errors='replace')
    opens = log.count('AO: [null]')
    # 起播徽标在按键前也可能占用播放线程，单列记录，倍速区间要求零欠载。
    startup, down, tail = log.partition('Run command: keydown,')
    transition, stop, _ = tail.partition('Run command: stop,')
    assert down and stop and 'Run command: keyup,' in transition, player.log
    underruns = transition.count('Audio device underrun detected')
    startup_underruns = startup.count('Audio device underrun detected')
    assert opens >= 1, player.log
    line = (f'hold-speed: right=1>{peak:g}>1 ao-opens={opens} underruns={underruns} '
            f'drops={dropped} restored={int(unchanged)}')
    return line, {'audio_pts': [begin, high, restored, end], 'original': original, 'startup_underruns': startup_underruns}


SCENARIO_FUNCTIONS = {
    'hold-speed': scenario_hold_speed,
    'speaker-ownership': scenario_speaker_ownership,
    'layout-track-switch': scenario_layout_track_switch,
    'eq-mono-volume-chain': scenario_eq_mono_volume_chain,
    'spatial-mode-cycle': scenario_spatial_mode_cycle,
    'omniphony-formats': scenario_omniphony_formats,
    'auto-mode-restore': scenario_auto_mode_restore,
    'close-reopen-clean': scenario_close_reopen_clean,
}


def create_isolated_config(run_dir, name, root):
    """调用项目隔离配置机制，但把副本严格落在本次运行目录内。"""
    ns = runpy.run_path(str(root / 'tools/isolated-config.py'))
    create_config = ns['create_config']
    tempfile_module = ns['tempfile']
    original = tempfile_module.mkdtemp
    isolated_root = run_dir / 'isolated'
    isolated_root.mkdir(parents=True, exist_ok=True)

    def scoped_mkdtemp(prefix=None, dir=None, **kwargs):
        del dir, kwargs
        return original(prefix=prefix, dir=str(isolated_root))

    tempfile_module.mkdtemp = scoped_mkdtemp
    try:
        return create_config(
            name + '-',
            exclude_scripts=('simple-mpv-webui', 'mpv-torrserver.lua'),
        )
    finally:
        tempfile_module.mkdtemp = original


def worker(run_dir, name, desktop, root):
    """子进程只负责单个场景，并始终落盘日志和观察结果。"""
    scenarios = json.loads((HERE / 'samples/scenarios.json').read_text(encoding='utf-8'))
    spec = scenarios[name]
    config = create_isolated_config(run_dir, name, root)
    session = SessionFactory(config, run_dir, name, desktop, spec, root)
    try:
        line, observations = SCENARIO_FUNCTIONS[name](session, spec)
        (run_dir / f'{name}.out').write_text(line + '\n', encoding='utf-8', newline='\n')
        (run_dir / f'{name}.observations.json').write_text(
            json.dumps({
                'scenario': name,
                'desktop': desktop,
                'launches': session.launches,
                'observations': observations,
                'issue_lines': session.issues,
            }, ensure_ascii=False, indent=2) + '\n',
            encoding='utf-8',
            newline='\n',
        )
        if session.issues:
            raise RuntimeError('播放器日志含错误：' + ' | '.join(session.issues[:3]))
    except BaseException:
        session.close_remaining()
        raise


def run_one(work, name, root):
    """在新建的独立隐藏桌面上启动一个测试子进程并等待其正常退出。"""
    desktop = 'VantaSound_' + uuid.uuid4().hex
    handle = win32service.CreateDesktop(desktop, 0, win32con.GENERIC_ALL, None)
    process = None
    try:
        info = win32process.STARTUPINFO()
        info.lpDesktop = desktop
        info.dwFlags |= win32process.STARTF_USESHOWWINDOW
        info.wShowWindow = win32con.SW_HIDE
        args = [
            sys.executable, '-B', '-X', 'utf8', str(Path(__file__).resolve()),
            str(work), name, desktop, str(root),
        ]
        process, thread, _, _ = win32process.CreateProcess(
            None,
            subprocess.list2cmdline(args),
            None,
            None,
            False,
            win32con.CREATE_NO_WINDOW,
            None,
            str(work),
            info,
        )
        thread.Close()
        wait_result = win32event.WaitForSingleObject(process, 150000)
        if wait_result != 0:
            return {'name': name, 'exit': 'timeout'}
        return {'name': name, 'exit': int(win32process.GetExitCodeProcess(process))}
    finally:
        if process is not None:
            process.Close()
        handle.CloseDesktop()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=ROOT)
    parser.add_argument('--cases', nargs='+', choices=list(SCENARIO_FUNCTIONS))
    args = parser.parse_args()
    root = args.root.resolve()
    work_root = root / 'tmp/finish/sound'
    work_root.mkdir(parents=True, exist_ok=True)
    work = work_root / ('run-' + now_label())
    work.mkdir(parents=True, exist_ok=False)
    (work_root / 'latest.txt').write_text(str(work) + '\n', encoding='utf-8', newline='\n')
    names = args.cases or list(SCENARIO_FUNCTIONS)

    results = []
    for name in names:
        print('开始', name, flush=True)
        result = run_one(work, name, root)
        results.append(result)
        print(name, 'exit=' + str(result['exit']), flush=True)

    expected_lines = {
        line.split(':', 1)[0]: line
        for line in (HERE / 'ref/sound').read_text(encoding='utf-8').splitlines()
    }
    actual_lines = []
    details = []
    for name in names:
        out = work / f'{name}.out'
        actual = out.read_text(encoding='utf-8').rstrip('\r\n') if out.is_file() else ''
        expected = expected_lines.get(name, '')
        status = 'PASS' if actual == expected else 'FAIL'
        if actual:
            actual_lines.append(actual)
        details.append({'name': name, 'status': status, 'actual': actual, 'expected': expected})
    (work / 'sound.actual').write_text('\n'.join(actual_lines) + '\n', encoding='utf-8', newline='\n')
    (work / 'sound.expected').write_text(
        '\n'.join(expected_lines[name] for name in names) + '\n',
        encoding='utf-8',
        newline='\n',
    )
    summary = {'run': str(work), 'results': details, 'workers': results}
    (work / 'summary.json').write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + '\n',
        encoding='utf-8',
        newline='\n',
    )

    for detail in details:
        print(detail['status'], detail['name'])
        if detail['status'] != 'PASS':
            print('  实际  :', detail['actual'] or '<无输出>')
            print('  参考  :', detail['expected'])
            error = work / f"{detail['name']}.error"
            if error.is_file():
                print(error.read_text(encoding='utf-8')[-1200:])
    print('运行目录', work)
    if any(item['status'] != 'PASS' for item in details) or any(
        item['exit'] != 0 for item in results
    ):
        raise SystemExit(1)


if __name__ == '__main__':
    if len(sys.argv) == 5 and sys.argv[3].startswith('VantaSound_'):
        run_folder, case_name, desktop_name, root_arg = sys.argv[1:]
        ROOT = Path(root_arg).resolve()
        with (Path(run_folder) / (case_name + '.txt')).open(
            'w', encoding='utf-8', newline='\n'
        ) as output:
            sys.stdout = output
            sys.stderr = output
            try:
                worker(Path(run_folder), case_name, desktop_name, ROOT)
            except BaseException:
                (Path(run_folder) / (case_name + '.error')).write_text(
                    traceback.format_exc(), encoding='utf-8', newline='\n'
                )
                raise
    else:
        sys.path.insert(0, str(ROOT / 'tools'))
        from run_hidden import ensure_hidden_desktop
        ensure_hidden_desktop()
        main()
