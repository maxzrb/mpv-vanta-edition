"""用真实 mpv IPC 验证同步健康、音乐模式、最小化策略和窗口控制。"""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time


HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
SAMPLES = HERE / 'samples'
RUNS = REPO / 'tmp/finish/health/fate/runs'
VIDEO = SAMPLES / 'video.mkv'
MUSIC_LONG = SAMPLES / 'music-long.wav'
MUSIC_PLAYLIST = [
    SAMPLES / 'music-a.wav',
    SAMPLES / 'music-b.wav',
    SAMPLES / 'music-c.wav',
]
RANDOM_PLAYLIST = [
    SAMPLES / 'random-a.wav',
    SAMPLES / 'random-b.wav',
    SAMPLES / 'random-c.wav',
]


def yes_no(value):
    return 'yes' if value is True or value == 'yes' else 'no'


def prop_label(value):
    if value is True:
        return 'yes'
    if value is False:
        return 'no'
    if value is None:
        return 'nil'
    return str(value)


class MpvIPC:
    def __init__(self, runtime, config, run, name, extra_args, media, no_config=True):
        self.pipe_name = f'vanta-health-{os.getpid()}-{time.time_ns()}-{name}'
        self.pipe = '\\\\.\\pipe\\' + self.pipe_name
        self.log = run / f'{name}.log'
        scripts = sorted((config / 'scripts').glob('*.lua'))
        command = [
            str(runtime / 'mpv.exe'),
            f'--config-dir={config}',
            '--load-scripts=no',
            '--terminal=no',
            '--osc=no',
            '--msg-level=all=info',
            f'--input-ipc-server={self.pipe}',
            f'--log-file={self.log}',
        ]
        if no_config:
            command.insert(1, '--no-config')
        command.extend(extra_args)
        for script in scripts:
            command.append(f'--script={script}')
        command.extend(str(path) for path in media)

        env = os.environ.copy()
        system = env['SYSTEMROOT']
        env['PATH'] = os.pathsep.join((str(Path(system) / 'System32'), system))
        for key in ('APPDATA', 'LOCALAPPDATA'):
            isolated = run / f'{name}-{key}'
            isolated.mkdir(exist_ok=True)
            env[key] = str(isolated)

        self.process = subprocess.Popen(
            command,
            cwd=str(config),
            env=env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            creationflags=subprocess.CREATE_NO_WINDOW,
        )
        self.file = None
        for _ in range(200):
            if self.process.poll() is not None:
                break
            try:
                self.file = open(self.pipe, 'r+b', buffering=0)
                break
            except FileNotFoundError:
                time.sleep(0.02)
        if self.file is None:
            errors = self.close()
            raise RuntimeError(f'{name}: IPC 未启动；{"; ".join(errors)}')
        self.request_id = 0

    def command(self, *args):
        self.request_id += 1
        request_id = self.request_id
        payload = json.dumps(
            {'command': list(args), 'request_id': request_id},
            ensure_ascii=False,
        ).encode('utf-8') + b'\n'
        self.file.write(payload)
        while True:
            line = self.file.readline()
            if not line:
                raise RuntimeError('mpv IPC 提前关闭')
            value = json.loads(line)
            if value.get('request_id') != request_id:
                continue
            if value.get('error') != 'success':
                raise RuntimeError(value)
            return value.get('data')

    def get(self, name):
        return self.command('get_property', name)

    def optional(self, name, default=None):
        try:
            return self.get(name)
        except RuntimeError as error:
            text = str(error)
            if 'property not found' in text or 'property unavailable' in text:
                return default
            raise

    def set(self, name, value):
        return self.command('set_property', name, value)

    def message(self, target, *args):
        return self.command('script-message-to', target, *args)

    def close(self):
        try:
            if self.file:
                self.command('quit')
        except Exception:
            pass
        if self.file:
            self.file.close()
            self.file = None
        try:
            self.process.wait(timeout=4)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait(timeout=4)
        if not self.log.exists():
            return ['缺少 mpv 日志']
        text = self.log.read_text(encoding='utf-8', errors='replace')
        return [
            line for line in text.splitlines()
            if 'Lua error' in line or 'stack traceback' in line
        ]


def wait_value(ipc, name, predicate, timeout=8):
    deadline = time.monotonic() + timeout
    value = None
    while time.monotonic() < deadline:
        value = ipc.optional(name)
        if predicate(value):
            return value
        if ipc.process.poll() is not None:
            break
        time.sleep(0.025)
    raise RuntimeError(f'等待属性 {name} 超时，最后值 {value!r}')


def make_config(runtime, run, name, scripts, modules, options):
    config = run / f'config-{name}'
    for directory in ('scripts', 'script-modules', 'script-opts', 'files'):
        (config / directory).mkdir(parents=True)
    source_root = runtime / 'portable_config'
    for script in scripts:
        shutil.copyfile(source_root / 'scripts' / script, config / 'scripts' / script)
    for module in set(modules + ['safe-file.lua']):
        source = source_root / 'script-modules' / module
        if source.exists():
            shutil.copyfile(source, config / 'script-modules' / module)
    for option_name, content in options.items():
        (config / 'script-opts' / option_name).write_text(
            content,
            encoding='utf-8',
            newline='\n',
        )
    return config


def finish_case(ipc, lines):
    errors = ipc.close()
    if errors:
        raise RuntimeError('\n'.join(errors))
    return lines


def case_sync_health(runtime, run):
    config = make_config(
        runtime,
        run,
        'sync-health',
        scripts=['av-diagnostics.lua'],
        modules=['sync-health-core.lua'],
        options={
            'av_diagnostics.conf': (
                'window_sec=6\n'
                'burst_sec=2\n'
                'warmup_sec=2\n'
                'grace_sec=1\n'
                'show_health_rows=yes\n'
            ),
        },
    )
    summary = config / 'files/playback-diagnostics.log'
    # 固定长度的旧记录占满上限，滚动时必须保留完整的 UTF-8 行。
    old_line = '旧记录' + '.' * 54 + '\n'
    summary.write_text(old_line * 2048, encoding='utf-8', newline='\n')
    player = MpvIPC(
        runtime,
        config,
        run,
        'sync-health',
        [
            '--vo=null',
            '--ao=null',
            '--force-window=no',
            '--video-sync=display-resample',
            '--script-opts=av_diagnostics-window_sec=6,'
            'av_diagnostics-burst_sec=2,'
            'av_diagnostics-warmup_sec=2,'
            'av_diagnostics-grace_sec=1',
            '--pause=no',
            '--keep-open=yes',
            '--idle=yes',
        ],
        [VIDEO],
    )
    try:
        sampled = wait_value(
            player,
            'user-data/sync-health',
            lambda value: isinstance(value, dict)
            and value.get('status') == 'stable'
            and value.get('played', 0) >= 2,
            timeout=8,
        )
        player.message('av_diagnostics', 'open')
        rows = wait_value(
            player,
            'user-data/playback-diagnostics',
            lambda value: isinstance(value, list)
            and any(row.get('title') == '同步健康' for row in value),
            timeout=3,
        )
        titles = {row.get('title') for row in rows}

        player.message('av_diagnostics', 'reset')
        reset = wait_value(
            player,
            'user-data/sync-health',
            lambda value: isinstance(value, dict)
            and value.get('reset_reason') == 'manual'
            and value.get('played') == 0,
            timeout=3,
        )
        reset_status = reset.get('status')

        player.set('pause', True)
        paused = wait_value(
            player,
            'user-data/sync-health',
            lambda value: isinstance(value, dict) and value.get('status') == 'paused',
            timeout=3,
        )
        player.set('pause', False)
        resumed = wait_value(
            player,
            'user-data/sync-health',
            lambda value: isinstance(value, dict)
            and value.get('status') == 'stable'
            and value.get('played', 0) >= 2,
            timeout=7,
        )

        player.set('time-pos', 3.0)
        seek_state = wait_value(
            player,
            'user-data/sync-health',
            lambda value: isinstance(value, dict)
            and value.get('reset_reason') in ('seek', 'resume', 'playback-restart')
            and value.get('unstable') is False
            and value.get('drops_30s') == 0,
            timeout=4,
        )
        records = summary.read_text(encoding='utf-8').splitlines()
        samples = [line for line in records if f'pid={player.process.pid} ' in line]
        bounded = (summary.stat().st_size <= 128 * 1024 and 0 < len(records) - len(samples) < 2048
                   and records[0] == old_line.rstrip()
                   and all(line == old_line.rstrip() or line in samples for line in records))
        playback = any('vo=null ' in line and 'hwdec=no ' in line and 'render_ms=-' in line
                       and 'drop=' in line for line in samples)
        return finish_case(player, [
            f'sync-health.sample={sampled.get("status")}',
            f'sync-health.reset={reset_status}',
            f'sync-health.pause={paused.get("status")}',
            f'sync-health.resume={resumed.get("status")}',
            'sync-health.seek-clean=' + yes_no(seek_state.get('unstable') is False),
            'sync-health.menu-health-row=' + yes_no('同步健康' in titles),
            'sync-health.menu-drop-row=' + yes_no('近 30 秒丢帧' in titles),
            'sync-health.summary-bounded=' + yes_no(bounded),
            'sync-health.summary-playback=' + yes_no(playback),
        ])
    except BaseException:
        errors = player.close()
        if errors:
            raise RuntimeError('\n'.join(errors))
        raise


def music_state_matches(player, mode, active):
    state = player.optional('user-data/music-mode/state') or {}
    return (
        state.get('mode') == mode
        and state.get('active') is active
        and player.optional('user-data/music-mode/mode') == mode
    )


def music_props(player):
    return '/'.join((
        prop_label(player.optional('loop-playlist')),
        prop_label(player.optional('loop-file')),
        prop_label(player.optional('user-data/music-mode/active')),
        prop_label(player.optional('user-data/music-mode/minimize-bypass')),
        prop_label(player.optional('user-data/music-mode/random-nav')),
    ))


def case_music_mode(runtime, run):
    config = make_config(
        runtime,
        run,
        'music-mode',
        scripts=['music-mode.lua'],
        modules=['music-mode-core.lua'],
        options={
            'music_mode.conf': 'mode=off\nshow_osd=no\n',
        },
    )
    player = MpvIPC(
        runtime,
        config,
        run,
        'music-mode',
        [
            '--vo=null',
            '--ao=null',
            '--force-window=no',
            '--script-opts=music_mode-mode=off,music_mode-show_osd=no',
            '--idle=yes',
            '--keep-open=yes',
            '--pause=yes',
            '--loop-playlist=no',
            '--loop-file=no',
        ],
        MUSIC_PLAYLIST,
    )
    try:
        wait_value(
            player,
            'user-data/music-mode/state',
            lambda value: isinstance(value, dict) and value.get('mode') == 'off',
            timeout=4,
        )

        player.message('music_mode', 'set', 'single')
        wait_value(
            player,
            'user-data/music-mode/state',
            lambda value: music_state_matches(player, 'single', True),
            timeout=4,
        )
        single = music_props(player)

        player.message('music_mode', 'set', 'loop')
        wait_value(
            player,
            'user-data/music-mode/state',
            lambda value: music_state_matches(player, 'loop', True),
            timeout=4,
        )
        loop = music_props(player)

        player.message('music_mode', 'set', 'random')
        wait_value(
            player,
            'user-data/music-mode/state',
            lambda value: music_state_matches(player, 'random', True),
            timeout=4,
        )
        random = music_props(player)

        player.message('music_mode', 'set', 'off')
        wait_value(
            player,
            'user-data/music-mode/state',
            lambda value: music_state_matches(player, 'off', False),
            timeout=4,
        )
        off = music_props(player)

        player.message('music_mode', 'toggle')
        wait_value(
            player,
            'user-data/music-mode/state',
            lambda value: music_state_matches(player, 'loop', True),
            timeout=4,
        )
        player.message('music_mode', 'toggle')
        wait_value(
            player,
            'user-data/music-mode/state',
            lambda value: music_state_matches(player, 'random', True),
            timeout=4,
        )

        player.command('loadfile', str(VIDEO), 'replace')
        wait_value(
            player,
            'user-data/music-mode/state',
            lambda value: isinstance(value, dict)
            and value.get('active') is False
            and value.get('minimize_bypass') is False,
            timeout=5,
        )
        wait_value(
            player,
            'path',
            lambda value: value and os.path.normcase(value) == os.path.normcase(str(VIDEO)),
            timeout=4,
        )
        wait_value(
            player,
            'loop-playlist',
            lambda value: prop_label(value) == 'no',
            timeout=4,
        )
        wait_value(
            player,
            'loop-file',
            lambda value: prop_label(value) == 'no',
            timeout=4,
        )
        video = music_props(player)

        player.message('music_mode', 'set', 'loop')
        wait_value(
            player,
            'user-data/music-mode/state',
            lambda value: music_state_matches(player, 'loop', False),
            timeout=4,
        )
        video_loop = music_props(player)
        return finish_case(player, [
            f'music.single={single}',
            f'music.loop={loop}',
            f'music.random={random}',
            f'music.off={off}',
            'music.cycle=loop>random',
            f'music.video={video}',
            f'music.video-loop={video_loop}',
            'music.persisted=' + re.search(
                r'^mode=([^\r\n]+)',
                (config / 'script-opts/music_mode.conf').read_text(encoding='utf-8'),
                re.MULTILINE,
            ).group(1),
        ])
    except BaseException:
        errors = player.close()
        if errors:
            raise RuntimeError('\n'.join(errors))
        raise


def window_args(borderless=False, ontop='no'):
    args = [
        '--vo=gpu-next',
        '--gpu-api=d3d11',
        '--gpu-context=d3d11',
        '--hwdec=no',
        '--force-window=yes',
        '--geometry=480x270',
        '--focus-on=never',
        '--input-cursor=no',
        '--input-default-bindings=no',
        '--input-builtin-bindings=no',
        '--input-vo-keyboard=no',
        '--osc=no',
        '--idle=yes',
        '--keep-open=yes',
        '--ao=null',
        f'--ontop={ontop}',
    ]
    if borderless:
        args.extend(['--border=no', '--title-bar=no'])
    return args


def case_minimize_pause_continue(runtime, run):
    config = make_config(
        runtime,
        run,
        'minimize-pause',
        scripts=['minimize-pause-resume.lua'],
        modules=[],
        options={
            'minimize_pause_resume.conf': (
                'minimize_action=continue\n'
                'minimize_delay=0.05\n'
                'resume_delay=0.05\n'
            ),
        },
    )
    player = MpvIPC(
        runtime,
        config,
        run,
        'minimize-pause',
        window_args() + [
            '--script-opts=minimize_pause_resume-minimize_action=continue,'
            'minimize_pause_resume-minimize_delay=0.05,'
            'minimize_pause_resume-resume_delay=0.05',
            '--pause=no',
            '--loop-file=inf',
        ],
        [VIDEO],
    )
    try:
        wait_value(player, 'path', lambda value: bool(value), timeout=4)
        wait_value(player, 'pause', lambda value: value is False, timeout=4)

        player.message('minimize_pause_resume', 'set-minimize-action', 'pause')
        wait_value(
            player,
            'user-data/minimize-pause-resume/mode',
            lambda value: value == 'pause',
            timeout=3,
        )
        player.set('window-minimized', True)
        wait_value(player, 'window-minimized', lambda value: value is True, timeout=3)
        wait_value(player, 'pause', lambda value: value is True, timeout=3)

        player.set('window-minimized', False)
        wait_value(player, 'window-minimized', lambda value: value is False, timeout=3)
        wait_value(player, 'pause', lambda value: value is False, timeout=3)

        player.message('minimize_pause_resume', 'set-minimize-action', 'continue')
        wait_value(
            player,
            'user-data/minimize-pause-resume/mode',
            lambda value: value == 'continue',
            timeout=3,
        )
        player.set('window-minimized', True)
        wait_value(player, 'window-minimized', lambda value: value is True, timeout=3)
        time.sleep(0.25)
        continued_pause = player.optional('pause')
        player.set('window-minimized', False)
        wait_value(player, 'window-minimized', lambda value: value is False, timeout=3)
        return finish_case(player, [
            'minimize.pause=paused',
            'minimize.resume=playing',
            'minimize.continue=' + ('paused' if continued_pause else 'playing'),
        ])
    except BaseException:
        errors = player.close()
        if errors:
            raise RuntimeError('\n'.join(errors))
        raise


def case_music_random_live(runtime, run):
    config = make_config(
        runtime,
        run,
        'music-random-live',
        scripts=['music-mode.lua'],
        modules=['music-mode-core.lua'],
        options={
            'music_mode.conf': 'mode=off\nshow_osd=no\n',
        },
    )
    player = MpvIPC(
        runtime,
        config,
        run,
        'music-random-live',
        [
            '--vo=null',
            '--ao=null',
            '--force-window=no',
            '--idle=yes',
            '--keep-open=no',
            '--pause=no',
            '--script-opts=music_mode-mode=off,music_mode-show_osd=no',
        ],
        RANDOM_PLAYLIST,
    )
    try:
        player.message('music_mode', 'set', 'random')
        wait_value(
            player,
            'user-data/music-mode/state',
            lambda value: isinstance(value, dict)
            and value.get('mode') == 'random'
            and value.get('active') is True,
            timeout=4,
        )
        sequence = []
        deadline = time.monotonic() + 5.0
        while time.monotonic() < deadline and len(sequence) < 9:
            pos = player.optional('playlist-pos')
            if pos is not None and (not sequence or sequence[-1] != pos):
                sequence.append(pos)
            time.sleep(0.02)
        if len(sequence) < 6:
            raise RuntimeError(f'随机播放切换次数不足：{sequence!r}')
        wait_value(
            player,
            'user-data/music-mode/state',
            lambda value: isinstance(value, dict)
            and value.get('mode') == 'random'
            and value.get('active') is True,
            timeout=4,
        )
        visited = ','.join(str(value) for value in sorted(set(sequence)))
        immediate = any(sequence[index] == sequence[index - 1]
                        for index in range(1, len(sequence)))
        return finish_case(player, [
            f'music.live-visited={visited}',
            'music.live-immediate-repeat=' + yes_no(immediate),
            'music.live-active=yes',
        ])
    except BaseException:
        errors = player.close()
        if errors:
            raise RuntimeError('\n'.join(errors))
        raise


def case_minimize_stop(runtime, run):
    config = make_config(
        runtime,
        run,
        'minimize-stop',
        scripts=['minimize-pause-resume.lua'],
        modules=[],
        options={
            'minimize_pause_resume.conf': (
                'minimize_action=stop\n'
                'minimize_delay=0.05\n'
                'resume_delay=0.05\n'
            ),
        },
    )
    player = MpvIPC(
        runtime,
        config,
        run,
        'minimize-stop',
        window_args() + [
            '--script-opts=minimize_pause_resume-minimize_action=stop,'
            'minimize_pause_resume-minimize_delay=0.05,'
            'minimize_pause_resume-resume_delay=0.05',
            '--pause=no',
            '--loop-file=inf',
        ],
        [VIDEO],
    )
    try:
        wait_value(player, 'path', lambda value: bool(value), timeout=4)
        wait_value(player, 'pause', lambda value: value is False, timeout=4)
        player.set('window-minimized', True)
        wait_value(player, 'window-minimized', lambda value: value is True, timeout=3)
        wait_value(player, 'idle-active', lambda value: value is True, timeout=4)
        return finish_case(player, ['minimize.stop=stopped'])
    except BaseException:
        errors = player.close()
        if errors:
            raise RuntimeError('\n'.join(errors))
        raise


def case_minimize_music_bypass(runtime, run):
    config = make_config(
        runtime,
        run,
        'minimize-music',
        scripts=['minimize-pause-resume.lua', 'music-mode.lua'],
        modules=['music-mode-core.lua'],
        options={
            'minimize_pause_resume.conf': (
                'minimize_action=pause\n'
                'minimize_delay=0.05\n'
                'resume_delay=0.05\n'
            ),
            'music_mode.conf': 'mode=off\nshow_osd=no\n',
        },
    )
    player = MpvIPC(
        runtime,
        config,
        run,
        'minimize-music',
        window_args() + [
            '--script-opts=minimize_pause_resume-minimize_action=pause,'
            'minimize_pause_resume-minimize_delay=0.05,'
            'minimize_pause_resume-resume_delay=0.05,'
            'music_mode-mode=off,'
            'music_mode-show_osd=no',
            '--pause=no',
            '--loop-file=inf',
        ],
        [MUSIC_LONG],
    )
    try:
        wait_value(player, 'path', lambda value: bool(value), timeout=4)
        player.message('music_mode', 'set', 'loop')
        wait_value(
            player,
            'user-data/music-mode/state',
            lambda value: isinstance(value, dict)
            and value.get('mode') == 'loop'
            and value.get('active') is True
            and value.get('minimize_bypass') is True,
            timeout=4,
        )
        player.set('window-minimized', True)
        wait_value(player, 'window-minimized', lambda value: value is True, timeout=3)
        wait_value(
            player,
            'user-data/minimize-pause-resume/last-action',
            lambda value: value == 'pause',
            timeout=3,
        )
        time.sleep(0.25)
        paused = player.optional('pause')
        bypass = player.optional('user-data/music-mode/minimize-bypass')
        player.set('window-minimized', False)
        wait_value(player, 'window-minimized', lambda value: value is False, timeout=3)
        return finish_case(player, [
            'minimize.music-bypass=' + str(bypass),
            'minimize.music-pause=' + ('yes' if paused else 'no'),
        ])
    except BaseException:
        errors = player.close()
        if errors:
            raise RuntimeError('\n'.join(errors))
        raise


def case_window_controls(runtime, run):
    config = make_config(
        runtime,
        run,
        'window-controls',
        scripts=['window-controls.lua', 'minimize-pause-resume.lua'],
        modules=[],
        options={
            'window_controls.conf': (
                'ontop_mode=playing\n'
                'show_controls=yes\n'
                'show_in_fullscreen=yes\n'
                'preview_duration=0.8\n'
                'hide_delay=0.8\n'
            ),
            'minimize_pause_resume.conf': (
                'minimize_action=continue\n'
                'minimize_delay=0.05\n'
                'resume_delay=0.05\n'
            ),
        },
    )
    player = MpvIPC(
        runtime,
        config,
        run,
        'window-controls',
        window_args(borderless=True, ontop='no') + [
            '--script-opts=window_controls-ontop_mode=playing,'
            'window_controls-show_controls=yes,'
            'window_controls-show_in_fullscreen=yes,'
            'window_controls-preview_duration=0.8,'
            'window_controls-hide_delay=0.8,'
            'minimize_pause_resume-minimize_action=continue,'
            'minimize_pause_resume-minimize_delay=0.05,'
            'minimize_pause_resume-resume_delay=0.05',
            '--pause=no',
            '--loop-file=inf',
        ],
        [VIDEO],
    )
    try:
        overlay = wait_value(
            player,
            'user-data/window-controls/overlay',
            lambda value: isinstance(value, dict)
            and value.get('available') is True
            and value.get('width', 0) > 0
            and len(value.get('hits') or []) == 3,
            timeout=6,
        )
        ids = ','.join(hit.get('id') for hit in overlay.get('hits') or [])

        player.message('window_controls', 'show')
        wait_value(
            player,
            'user-data/window-controls/overlay',
            lambda value: isinstance(value, dict) and value.get('visible') is True,
            timeout=3,
        )
        player.message('window_controls', 'hide')
        wait_value(
            player,
            'user-data/window-controls/overlay',
            lambda value: isinstance(value, dict) and value.get('visible') is False,
            timeout=3,
        )

        player.set('user-data/uosc/window-buttons', True)
        wait_value(
            player,
            'user-data/window-controls/overlay',
            lambda value: isinstance(value, dict)
            and value.get('available') is False
            and value.get('visible') is False
            and len(value.get('hits') or []) == 0,
            timeout=3,
        )
        player.set('user-data/uosc/window-buttons', False)
        wait_value(
            player,
            'user-data/window-controls/overlay',
            lambda value: isinstance(value, dict)
            and value.get('available') is True
            and len(value.get('hits') or []) == 3,
            timeout=3,
        )

        wait_value(player, 'ontop', lambda value: value is True, timeout=4)
        player.set('pause', True)
        wait_value(player, 'ontop', lambda value: value is False, timeout=3)
        player.set('pause', False)
        wait_value(player, 'ontop', lambda value: value is True, timeout=3)

        player.message('window_controls', 'set-ontop-mode', 'always')
        wait_value(
            player,
            'user-data/window-controls/ontop-mode',
            lambda value: value == 'always',
            timeout=3,
        )
        always_on = player.optional('ontop')
        player.message('window_controls', 'set-ontop-mode', 'off')
        wait_value(
            player,
            'user-data/window-controls/ontop-mode',
            lambda value: value == 'off',
            timeout=3,
        )
        wait_value(player, 'ontop', lambda value: value is False, timeout=3)
        player.message('window_controls', 'cycle-ontop')
        wait_value(
            player,
            'user-data/window-controls/ontop-mode',
            lambda value: value == 'playing',
            timeout=3,
        )
        cycle_value = player.optional('user-data/window-controls/ontop-mode')

        player.message('window_controls', 'set-minimize-action', 'stop')
        wait_value(
            player,
            'user-data/window-controls/minimize-action',
            lambda value: value == 'stop',
            timeout=3,
        )

        player.set('window-maximized', False)
        wait_value(player, 'window-maximized', lambda value: value is False, timeout=3)
        player.set('fullscreen', True)
        wait_value(player, 'fullscreen', lambda value: value is True, timeout=4)
        player.set('fullscreen', False)
        wait_value(player, 'fullscreen', lambda value: value is False, timeout=4)
        time.sleep(0.25)
        unmaximized_ok = player.optional('window-maximized') is False

        player.set('window-maximized', True)
        wait_value(player, 'window-maximized', lambda value: value is True, timeout=3)
        player.set('fullscreen', True)
        wait_value(player, 'fullscreen', lambda value: value is True, timeout=4)
        player.set('fullscreen', False)
        wait_value(player, 'fullscreen', lambda value: value is False, timeout=4)
        maximized_ok = wait_value(
            player,
            'window-maximized',
            lambda value: value is True,
            timeout=3,
        )
        time.sleep(0.1)
        player.set('fullscreen', True)
        wait_value(player, 'fullscreen', lambda value: value is True, timeout=4)
        player.set('user-data/window-controls/fs-exit-maximized', False)
        player.set('fullscreen', False)
        wait_value(player, 'fullscreen', lambda value: value is False, timeout=4)
        override_false_ok = wait_value(
            player,
            'window-maximized',
            lambda value: value is False,
            timeout=3,
        )
        return finish_case(player, [
            f'window.overlay=visible:{ids}',
            'window.overlay-hidden=yes',
            'window.uosc-delegated=disabled',
            'window.uosc-fallback=enabled',
            'window.ontop-playing=true>false>true',
            'window.ontop-always=' + yes_no(always_on),
            'window.ontop-off=no',
            f'window.cycle-ontop={cycle_value}',
            'window.forward-minimize=stop',
            'window.fullscreen-unmax=' + yes_no(unmaximized_ok),
            'window.fullscreen-max=' + yes_no(maximized_ok is True),
            'window.fullscreen-override-false=' + (
                'unmaximized' if override_false_ok is False else 'maximized'
            ),
        ])
    except BaseException:
        errors = player.close()
        if errors:
            raise RuntimeError('\n'.join(errors))
        raise


def case_window_legacy_migration(runtime, run):
    config = make_config(
        runtime,
        run,
        'window-legacy',
        scripts=['window-controls.lua'],
        modules=[],
        options={
            'window_controls.conf': 'ontop_mode=auto\nshow_controls=no\n',
            'window_size_position.conf': (
                'size=480x270\n'
                'position=center\n'
                'remember_size=yes\n'
                'remember_position=yes\n'
                'ontop=yes\n'
            ),
        },
    )
    (config / 'mpv.conf').write_text('', encoding='utf-8', newline='\n')
    player = MpvIPC(
        runtime,
        config,
        run,
        'window-legacy',
        window_args(ontop='no') + ['--pause=yes', '--keep-open=yes', '--loop-file=inf'],
        [VIDEO],
        no_config=False,
    )
    try:
        mode = wait_value(
            player,
            'user-data/window-controls/ontop-mode',
            lambda value: value == 'always',
            timeout=2,
        )
        effective = wait_value(player, 'ontop', lambda value: value is True, timeout=2)
    except BaseException:
        errors = player.close()
        if errors:
            raise RuntimeError('\n'.join(errors))
        raise

    errors = player.close()
    if errors:
        raise RuntimeError('\n'.join(errors))
    log_text = (run / 'window-legacy.log').read_text(encoding='utf-8', errors='replace')
    warning = re.search(r'unknown (?:key|option)', log_text, re.IGNORECASE) is not None
    persisted_text = (config / 'script-opts/window_controls.conf').read_text(encoding='utf-8')
    persisted = re.search(r'^ontop_mode=([^\r\n]+)', persisted_text, re.MULTILINE)
    return [
        f'window.legacy-migrate={mode}/{yes_no(effective is True)}',
        'window.legacy-persist=' + (persisted.group(1) if persisted else 'missing'),
        'window.legacy-warning=' + yes_no(warning),
    ]


def case_window_auto_current(runtime, run):
    config = make_config(
        runtime,
        run,
        'window-auto-current',
        scripts=['window-controls.lua'],
        modules=[],
        options={
            'window_controls.conf': 'ontop_mode=auto\nshow_controls=no\n',
            'window_size_position.conf': (
                'size=\n'
                'position=\n'
                'remember_size=\n'
                'remember_position=\n'
                'ontop=\n'
            ),
        },
    )
    (config / 'mpv.conf').write_text('', encoding='utf-8', newline='\n')
    player = MpvIPC(
        runtime,
        config,
        run,
        'window-auto-current',
        window_args(ontop='yes') + ['--pause=yes', '--keep-open=yes', '--loop-file=inf'],
        [VIDEO],
        no_config=False,
    )
    try:
        mode = wait_value(
            player,
            'user-data/window-controls/ontop-mode',
            lambda value: value == 'always',
            timeout=2,
        )
        effective = wait_value(player, 'ontop', lambda value: value is True, timeout=2)
        return finish_case(player, [
            f'window.auto-current={mode}/{yes_no(effective is True)}',
        ])
    except BaseException:
        errors = player.close()
        if errors:
            raise RuntimeError('\n'.join(errors))
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--runtime', type=Path, default=REPO)
    args = parser.parse_args()
    runtime = args.runtime.resolve(strict=True)
    RUNS.mkdir(parents=True, exist_ok=True)
    run = Path(tempfile.mkdtemp(prefix='run-', dir=RUNS))
    (REPO / 'tmp/finish/health/fate/last-run.txt').write_text(
        str(run) + '\n',
        encoding='utf-8',
        newline='\n',
    )
    lines = []
    lines.extend(case_sync_health(runtime, run))
    lines.extend(case_music_mode(runtime, run))
    lines.extend(case_music_random_live(runtime, run))
    lines.extend(case_minimize_pause_continue(runtime, run))
    lines.extend(case_minimize_stop(runtime, run))
    lines.extend(case_minimize_music_bypass(runtime, run))
    lines.extend(case_window_controls(runtime, run))
    lines.extend(case_window_legacy_migration(runtime, run))
    lines.extend(case_window_auto_current(runtime, run))
    print('\n'.join(lines))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
