"""用真实 mpv 隔离配置验证 G2、G3 与 G6 的固定 FATE 输入。"""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import time


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
SAMPLES = HERE / 'samples'
REFS = HERE / 'ref'
RUNS = ROOT / 'tmp/finish/sub/runs'
ACTUAL = ROOT / 'tmp/finish/sub'


def norm_path(value):
    return os.path.normcase(os.path.normpath(str(value or '')))


def normalized_basename(value):
    return Path(str(value or '').replace('\\', '/')).name


class MpvIPC:
    def __init__(self, runtime, work, name, scripts, options=()):
        self.runtime = runtime.resolve()
        self.work = work
        self.name = name
        self.config = work / f'config-{name}'
        self.config.mkdir(parents=True, exist_ok=True)
        self.log = work / f'{name}.log'
        pipe_name = f'fate-sub-{os.getpid()}-{name}'
        self.pipe = '\\\\.\\pipe\\' + pipe_name
        command = [
            str(self.runtime / 'mpv.exe'),
            '--no-config',
            '--idle=yes',
            f'--config-dir={self.config}',
            '--load-scripts=no',
            '--vo=null',
            '--ao=null',
            '--pause=yes',
            '--keep-open=yes',
            '--terminal=no',
            '--sub-auto=fuzzy',
            '--sub-file-paths=__none__',
            f'--input-ipc-server={self.pipe}',
            f'--log-file={self.log}',
        ]
        for option in options:
            command.append('--script-opts=' + option)
        for script in scripts:
            command.append('--script=' + str(script.resolve()))
        env = os.environ.copy()
        system = env['SYSTEMROOT']
        env['PATH'] = os.pathsep.join((str(Path(system) / 'System32'), system))
        for key in ('APPDATA', 'LOCALAPPDATA', 'USERPROFILE'):
            isolated = work / f'{name}-{key}'
            isolated.mkdir(parents=True, exist_ok=True)
            env[key] = str(isolated)
        self.process = subprocess.Popen(
            command,
            cwd=work,
            env=env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0),
        )
        self.file = None
        for _ in range(150):
            try:
                self.file = open(self.pipe, 'r+b', buffering=0)
                break
            except FileNotFoundError:
                time.sleep(.02)
        if self.file is None:
            self.close()
            raise RuntimeError(f'{name}: mpv IPC 未启动')
        self.request_id = 0

    def command(self, *args):
        self.request_id += 1
        request_id = self.request_id
        payload = json.dumps({
            'command': list(args),
            'request_id': request_id,
        }, ensure_ascii=False).encode('utf-8') + b'\n'
        self.file.write(payload)
        while True:
            line = self.file.readline()
            if not line:
                raise RuntimeError(f'{self.name}: mpv IPC 提前关闭')
            value = json.loads(line)
            if value.get('request_id') == request_id:
                if value.get('error') != 'success':
                    raise RuntimeError(f'{self.name}: {value}')
                return value.get('data')

    def get(self, name):
        return self.command('get_property', name)

    def optional(self, name, default=None):
        try:
            return self.get(name)
        except RuntimeError as error:
            if 'property not found' in str(error) or 'property unavailable' in str(error):
                return default
            raise

    def set(self, name, value):
        return self.command('set_property', name, value)

    def message(self, target, *args):
        return self.command('script-message-to', target, *args)

    def close(self):
        if self.file:
            try:
                self.command('quit')
            except Exception:
                pass
            try:
                self.file.close()
            except Exception:
                pass
            self.file = None
        if getattr(self, 'process', None):
            try:
                self.process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait(timeout=5)
        if getattr(self, 'log', None):
            text = self.log.read_text(encoding='utf-8', errors='replace') if self.log.exists() else ''
            if 'Lua error' in text or 'stack traceback' in text:
                raise RuntimeError(f'{self.name}: mpv 日志出现 Lua 错误\n{text[-4000:]}')


def wait_value(ipc, name, predicate, timeout=8):
    deadline = time.monotonic() + timeout
    value = None
    while time.monotonic() < deadline:
        value = ipc.optional(name)
        if predicate(value):
            return value
        time.sleep(.05)
    raise RuntimeError(f'{ipc.name}: 等待 {name} 超时，最后值 {value!r}')


def wait_path(ipc, path, timeout=8):
    target = norm_path(path)
    return wait_value(
        ipc, 'path',
        lambda value: value and norm_path(value) == target,
        timeout=timeout)


def load_media(ipc, path, state_property=None, after_epoch=None,
               ready_required=False, timeout=8):
    ipc.set('pause', True)
    ipc.command('loadfile', str(path), 'replace')
    wait_path(ipc, path, timeout)
    wait_value(ipc, 'duration', lambda value: value and value >= 23.5, timeout)
    if state_property and after_epoch is not None:
        def changed(value):
            if not isinstance(value, dict) or value.get('epoch') == after_epoch:
                return False
            if ready_required and value.get('ready') is not True:
                return False
            return True
        wait_value(ipc, state_property, changed, timeout)


def find_track(ipc, title=None, lang=None):
    for track in ipc.get('track-list') or []:
        if track.get('type') != 'sub':
            continue
        if title is not None and track.get('title') != title:
            continue
        if lang is not None and track.get('lang') != lang:
            continue
        return track
    raise RuntimeError(f'找不到字幕轨 title={title!r} lang={lang!r}')


def format_four(value):
    return f'{float(value):.2f}'


def collect_g2(runtime, run):
    work = run / 'g2'
    work.mkdir(parents=True, exist_ok=True)
    scripts = [
        runtime / 'portable_config/scripts/subtitle-matcher.lua',
        runtime / 'portable_config/scripts/episode-preferences.lua',
        runtime / 'portable_config/scripts/subtitle-memory.lua',
        runtime / 'portable_config/scripts/skip-editor.lua',
    ]
    data_path = work / 'subtitle-matcher.json'
    options = [
        f'subtitle-matcher-data_path={data_path.as_posix()}',
        f'episode-preferences-data_path={(work / "episode.json").as_posix()}',
    ]
    ipc = MpvIPC(runtime, work, 'g2-smart', scripts, options)
    lines = []
    try:
        state = wait_value(
            ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict) and value.get('enabled') is True)
        ipc.message('subtitle_matcher', 'set-smart-match', 'off')
        smart_video = SAMPLES / 'smart/Show.S01E02.1080p.WEB-DL.x264-GRP.mkv'
        load_media(ipc, smart_video)
        state = wait_value(
            ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and norm_path(value.get('path')) == norm_path(smart_video)
            and value.get('loaded') is True)
        lines.append(
            f"g2-smart-off: attached={state.get('attached', 0)} "
            f"guessed={state.get('guessed', 0)}")

        chs = find_track(ipc, title='简体中文')
        ipc.set('sid', chs['id'])
        wait_value(
            ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and value.get('primary_sid') == chs['id']
            and value.get('primary_kind') == 'hans')

        ipc.message('subtitle_matcher', 'set-smart-match', 'on')
        state = wait_value(
            ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and value.get('attached') == 1
            and value.get('guessed') == 1)
        lines.append(
            f"g2-smart-on: attached={state.get('attached')} "
            f"guessed={state.get('guessed')} reason={state.get('last_reason')}")

        ipc.message('subtitle_matcher', 'set-auto-dual', 'on')
        state = wait_value(
            ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and value.get('primary_kind') == 'hans'
            and value.get('secondary_kind') == 'eng'
            and value.get('active') is True)
        lines.append(
            f"g2-auto-dual: primary={state.get('primary_kind')} "
            f"secondary={state.get('secondary_kind')} "
            f"role={state.get('secondary_role')} active=true")

        english = find_track(ipc, title='English Alt')
        ipc.set('sid', english['id'])
        state = wait_value(
            ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and value.get('primary_kind') == 'eng'
            and value.get('secondary_kind') == 'hans'
            and value.get('active') is True)
        lines.append(
            f"g2-english-primary: primary={state.get('primary_kind')} "
            f"secondary={state.get('secondary_kind')} active=true")

        bilingual = find_track(ipc, title='中英双语')
        ipc.set('sid', bilingual['id'])
        state = wait_value(
            ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and value.get('primary_kind') == 'bilingual'
            and value.get('secondary_sid') == 0)
        lines.append(
            f"g2-bilingual-primary: primary={state.get('primary_kind')} "
            "secondary=none active=false")

        # 互换前重新切回英文主轨，让自动配对给出一条互补中文字幕。
        ipc.set('sid', english['id'])
        state = wait_value(
            ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and value.get('primary_kind') == 'eng'
            and value.get('secondary_kind') == 'hans'
            and value.get('active') is True)

        primary_id = state['primary_sid']
        secondary_id = state['secondary_sid']
        ipc.set('sub-delay', .25)
        ipc.set('secondary-sub-delay', -.15)
        ipc.message('subtitle_matcher', 'swap-primary-secondary')
        state = wait_value(
            ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and value.get('primary_sid') == secondary_id
            and value.get('secondary_sid') == primary_id)
        primary_delay = round(float(ipc.get('sub-delay')), 2)
        secondary_delay = round(float(ipc.get('secondary-sub-delay')), 2)
        lines.append(
            f"g2-swap: primary={state.get('primary_kind')} "
            f"secondary={state.get('secondary_kind')} "
            f"primary_delay={primary_delay:.2f} "
            f"secondary_delay={secondary_delay:.2f} "
            f"message={state.get('message')}")

        ipc.message('subtitle_matcher', 'apply-layout', 'bottom-above')
        wait_value(
            ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and value.get('layout') == 'bottom-above')
        primary_pos = round(float(ipc.get('sub-pos')), 2)
        secondary_pos = round(float(ipc.get('secondary-sub-pos')), 2)
        secondary_scale = round(float(ipc.get('secondary-sub-scale')), 2)
        lines.append(
            f'g2-layout: layout=bottom-above primary_pos={primary_pos:.0f} '
            f'secondary_pos={secondary_pos:.0f} '
            f'secondary_scale={secondary_scale:.2f}')

        ipc.message('subtitle_matcher', 'apply-style', 'soft-gray')
        wait_value(
            ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and value.get('style') == 'soft-gray')
        soft_hidden = ipc.get('secondary-sub-visibility') is False
        ipc.message('subtitle_matcher', 'apply-style', 'native')
        wait_value(
            ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and value.get('style') == 'native')
        native_visible = ipc.get('secondary-sub-visibility') is True
        lines.append(
            f'g2-style: soft_gray_hidden={str(soft_hidden).lower()} '
            f'native_visible={str(native_visible).lower()}')

        ipc.message('subtitle_matcher', 'reload-external')
        state = wait_value(
            ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and str(value.get('message', '')).startswith('已重载外挂字幕'))
        lines.append(f"g2-reload: message={state.get('message')}")

        ipc.message('subtitle_matcher', 'toggle-auto-dual')
        state = wait_value(
            ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and value.get('auto_dual') is False)
        lines.append(f"g2-toggle-auto: auto_dual={str(state.get('auto_dual')).lower()}")

        ipc.message('subtitle_matcher', 'menu')
        menu = wait_value(
            ipc, 'user-data/subtitle-matcher/menu',
            lambda value: isinstance(value, dict)
            and value.get('type') == 'subtitle_matcher')
        lines.append(
            f"g2-menu: type={menu.get('type')} items={len(menu.get('items') or [])}")
    finally:
        ipc.close()

    same_ipc = MpvIPC(
        runtime, work, 'g2-same', scripts,
        [
            f'subtitle-matcher-data_path={(work / "same.json").as_posix()}',
            f'episode-preferences-data_path={(work / "same-episode.json").as_posix()}',
        ])
    try:
        same_video = SAMPLES / 'same/Same.S01E02.mkv'
        load_media(same_ipc, same_video)
        state = wait_value(
            same_ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and norm_path(value.get('path')) == norm_path(same_video)
            and value.get('loaded') is True
            and value.get('attached') == 2)
        names = [normalized_basename(path) for path in state.get('attached_paths') or []]
        lines.append(
            f"g2-same-name: attached={state.get('attached')} "
            f"guessed={state.get('guessed')} paths={'|'.join(names)}")
        old_generation = state.get('generation')
        same_ipc.set('pause', True)
        same_ipc.command('loadfile', str(same_video), 'replace')
        wait_value(
            same_ipc, 'user-data/subtitle-matcher/state',
            lambda value: isinstance(value, dict)
            and value.get('generation') != old_generation
            and value.get('loaded') is True
            and value.get('attached') == 2)
    finally:
        same_ipc.close()
    return lines


def groups_with_external_ref(data):
    for group in (data.get('groups') or {}).values():
        if not isinstance(group, dict):
            continue
        subtitle = group.get('subtitle')
        if isinstance(subtitle, dict) and isinstance(subtitle.get('external_ref'), dict):
            return True
    return False


def group_with_ranges(data):
    for group in (data.get('groups') or {}).values():
        if isinstance(group, dict) and 'ranges_explicit' in group:
            return group
    return {}


def collect_g3(runtime, run):
    work = run / 'g3'
    library = work / 'library'
    subtitles = library / 'subtitles'
    subtitles.mkdir(parents=True, exist_ok=True)
    episode1 = library / 'Show.S01E01.mkv'
    episode2 = library / 'Show.S01E02.mkv'
    shutil.copy2(SAMPLES / 'media/Show.S01E01.mkv', episode1)
    shutil.copy2(SAMPLES / 'media/Show.S01E02.mkv', episode2)
    external = subtitles / 'Remembered.zh-Hans.srt'
    shutil.copy2(SAMPLES / 'external/Remembered.zh-Hans.srt', external)
    moved = subtitles / 'Remembered.zh-Hans.missing'
    data_path = work / 'episode-preferences.json'
    scripts = [
        runtime / 'portable_config/scripts/episode-preferences.lua',
        runtime / 'portable_config/scripts/subtitle-memory.lua',
        runtime / 'portable_config/scripts/skip-editor.lua',
    ]
    options = [f'episode-preferences-data_path={data_path.as_posix()}']
    ipc = MpvIPC(runtime, work, 'g3-memory', scripts, options)
    lines = []
    try:
        ipc.message('episode_preferences', 'enable-tracks')
        wait_value(
            ipc, 'user-data/episode-preferences/control',
            lambda value: isinstance(value, dict) and value.get('trackselect') is True)
        state = ipc.get('user-data/episode-preferences/state')
        load_media(ipc, episode1, 'user-data/episode-preferences/state',
                   state.get('epoch'), ready_required=True)
        ipc.command('sub-add', str(external), 'auto')
        track = wait_value(
            ipc, 'track-list',
            lambda tracks: any(
                item.get('type') == 'sub' and item.get('external') is True
                and norm_path(item.get('external-filename')) == norm_path(external)
                for item in (tracks or [])), timeout=4)
        del track
        ext_track = next(
            item for item in ipc.get('track-list')
            if item.get('type') == 'sub' and item.get('external') is True
            and norm_path(item.get('external-filename')) == norm_path(external))
        ipc.set('sid', ext_track['id'])
        memory = wait_value(
            ipc, 'user-data/subtitle-memory/ref',
            lambda value: isinstance(value, dict) and value.get('phase') == 'saved')
        lines.append(
            f"g3-saved: phase={memory.get('phase')} kind={memory.get('kind')} "
            f"relative={memory.get('relative')} "
            f"restored={str(memory.get('restored')).lower()}")

        state = ipc.get('user-data/episode-preferences/state')
        load_media(ipc, episode2, 'user-data/episode-preferences/state',
                   state.get('epoch'), ready_required=True)
        memory = wait_value(
            ipc, 'user-data/subtitle-memory/ref',
            lambda value: isinstance(value, dict) and value.get('phase') == 'restored')
        current_sub = ipc.get('current-tracks/sub') or {}
        lines.append(
            f"g3-restored: phase={memory.get('phase')} "
            f"primary_external={str(current_sub.get('external') is True).lower()} "
            f"restored={str(memory.get('restored')).lower()} "
            f"available={str(memory.get('available')).lower()}")

        external.rename(moved)
        state = ipc.get('user-data/episode-preferences/state')
        load_media(ipc, episode1, 'user-data/episode-preferences/state',
                   state.get('epoch'), ready_required=True)
        memory = wait_value(
            ipc, 'user-data/subtitle-memory/ref',
            lambda value: isinstance(value, dict) and value.get('phase') == 'missing')
        current_sub = ipc.get('current-tracks/sub') or {}
        lines.append(
            f"g3-missing: phase={memory.get('phase')} "
            f"available={str(memory.get('available')).lower()} "
            f"primary_external={str(current_sub.get('external') is True).lower()}")

        moved.rename(external)
        ipc.message('subtitle_memory', 'restore-current')
        memory = wait_value(
            ipc, 'user-data/subtitle-memory/ref',
            lambda value: isinstance(value, dict) and value.get('phase') == 'restored')
        current_sub = ipc.get('current-tracks/sub') or {}
        lines.append(
            f"g3-restore-current: phase={memory.get('phase')} "
            f"primary_external={str(current_sub.get('external') is True).lower()}")

        state = ipc.get('user-data/episode-preferences/state')
        load_media(ipc, episode2, 'user-data/episode-preferences/state',
                   state.get('epoch'), ready_required=True)
        wait_value(
            ipc, 'user-data/subtitle-memory/ref',
            lambda value: isinstance(value, dict) and value.get('phase') == 'restored')
        ipc.message('subtitle_memory', 'forget-current')
        memory = wait_value(
            ipc, 'user-data/subtitle-memory/ref',
            lambda value: isinstance(value, dict) and value.get('phase') == 'cleared')
        persisted = json.loads(data_path.read_text(encoding='utf-8'))
        lines.append(
            f"g3-forgotten: phase={memory.get('phase')} "
            f"ref_removed={str(not groups_with_external_ref(persisted)).lower()}")

        state = ipc.get('user-data/episode-preferences/state')
        load_media(ipc, episode1, 'user-data/episode-preferences/state',
                   state.get('epoch'), ready_required=True)
        memory = wait_value(
            ipc, 'user-data/subtitle-memory/ref',
            lambda value: isinstance(value, dict) and value.get('phase') == 'idle')
        current_sub = ipc.get('current-tracks/sub') or {}
        lines.append(
            f"g3-after-forget-load: phase={memory.get('phase')} "
            f"primary_external={str(current_sub.get('external') is True).lower()}")

        english = find_track(ipc, title='English')
        ipc.set('sid', english['id'])
        wait_value(
            ipc, 'user-data/episode-preferences/state',
            lambda value: isinstance(value, dict)
            and isinstance(value.get('subtitle'), dict)
            and value['subtitle'].get('lang') == 'en'
            and value['subtitle'].get('external') is False)
        state = ipc.get('user-data/episode-preferences/state')
        load_media(ipc, episode2, 'user-data/episode-preferences/state',
                   state.get('epoch'), ready_required=True)
        wait_value(
            ipc, 'current-tracks/sub/title',
            lambda value: value == 'English')
        lines.append('g3-internal-memory: lang=en title=English')
    finally:
        ipc.close()
    return lines


def collect_g6(runtime, run):
    work = run / 'g6'
    work.mkdir(parents=True, exist_ok=True)
    data_path = work / 'episode-preferences.json'
    scripts = [
        runtime / 'portable_config/scripts/episode-preferences.lua',
        runtime / 'portable_config/scripts/skip-editor.lua',
    ]
    options = [f'episode-preferences-data_path={data_path.as_posix()}']
    ipc = MpvIPC(runtime, work, 'g6-skip', scripts, options)
    lines = []
    try:
        ipc.message('episode_preferences', 'enable-skip')
        wait_value(
            ipc, 'user-data/episode-preferences/control',
            lambda value: isinstance(value, dict) and value.get('chapterskip') is True)
        before = ipc.optional('user-data/episode-preferences/state') or {}
        video = SAMPLES / 'media/Show.S01E01.mkv'
        load_media(ipc, video, 'user-data/episode-preferences/state',
                   before.get('epoch'), ready_required=False)
        state = wait_value(
            ipc, 'user-data/episode-preferences/state',
            lambda value: isinstance(value, dict)
            and isinstance(value.get('ranges'), list)
            and {item.get('kind') for item in value['ranges']} == {'intro', 'outro'})
        kinds = '|'.join(item.get('kind') for item in sorted(
            state['ranges'], key=lambda item: item.get('kind')))
        lines.append(f'g6-inferred: ranges={kinds}')

        ipc.message('episode_preferences', 'menu')
        menu = wait_value(
            ipc, 'user-data/episode-preferences/menu',
            lambda value: isinstance(value, dict)
            and value.get('type') == 'episode_preferences')
        lines.append(
            f"g6-existing-menu: type={menu.get('type')} "
            f"items={len(menu.get('items') or [])}")

        ipc.set('time-pos', 10.0)
        time.sleep(.2)
        ipc.set('pause', False)
        ipc.message('skip_editor', 'edit')
        editor = wait_value(
            ipc, 'user-data/skip-editor/state',
            lambda value: isinstance(value, dict) and value.get('active') is True)
        initially_paused = ipc.get('pause') is True
        ipc.message('skip_editor', 'select-handle', '1')
        ipc.message('skip_editor', 'move-handle', '1', '0.25')
        ipc.message('skip_editor', 'select-handle', '2')
        ipc.message('skip_editor', 'move-handle', '2', '6.25')
        ipc.message('skip_editor', 'select-handle', '3')
        ipc.message('skip_editor', 'move-handle', '3', '17.5')
        ipc.message('skip_editor', 'cancel')
        wait_value(
            ipc, 'user-data/skip-editor/state',
            lambda value: isinstance(value, dict) and value.get('active') is False)
        cancel_resumed = ipc.get('pause') is False
        lines.append(
            f"g6-edit-cancel: entered_paused={str(initially_paused).lower()} "
            f"pause_restored_to_running={str(cancel_resumed).lower()}")

        ipc.set('pause', True)
        ipc.set('time-pos', 10.0)
        time.sleep(.2)
        ipc.message('skip_editor', 'edit')
        wait_value(
            ipc, 'user-data/skip-editor/state',
            lambda value: isinstance(value, dict) and value.get('active') is True)
        for index, value in ((1, '.25'), (2, '6.25'), (3, '17.5')):
            ipc.message('skip_editor', 'select-handle', str(index))
            ipc.message('skip_editor', 'move-handle', str(index), value)
        ipc.message('skip_editor', 'confirm')
        wait_value(
            ipc, 'user-data/skip-editor/state',
            lambda value: isinstance(value, dict) and value.get('active') is False)
        state = wait_value(
            ipc, 'user-data/episode-preferences/state',
            lambda value: isinstance(value, dict)
            and isinstance(value.get('ranges'), list)
            and len(value['ranges']) == 2
            and any(item.get('kind') == 'intro'
                    and abs(item.get('start', 0) - .25) < .01
                    and abs(item.get('stop', 0) - 6.25) < .01
                    for item in value['ranges']))
        persisted = json.loads(data_path.read_text(encoding='utf-8'))
        group = group_with_ranges(persisted)
        saved = {item['kind']: item for item in group.get('ranges', [])}
        lines.append(
            'g6-edit-confirm: '
            f"intro={format_four(saved['intro']['start'])}-"
            f"{format_four(saved['intro']['stop'])} "
            f"outro={format_four(saved['outro']['start'])}-"
            f"{format_four(saved['outro']['stop'])} "
            f"explicit={str(group.get('ranges_explicit') is True).lower()}")

        ipc.set('time-pos', 2.0)
        time.sleep(.2)
        ipc.message('skip_editor', 'skip-now')
        wait_value(ipc, 'time-pos', lambda value: value and value >= 6.2)
        editor = wait_value(
            ipc, 'user-data/skip-editor/state',
            lambda value: isinstance(value, dict) and value.get('can_undo') is True)
        lines.append(
            f"g6-skip-now: can_undo={str(editor.get('can_undo')).lower()} "
            f"kind={editor.get('undo_kind')}")
        ipc.message('skip_editor', 'undo')
        wait_value(ipc, 'time-pos', lambda value: value is not None and value <= 2.2)
        editor = wait_value(
            ipc, 'user-data/skip-editor/state',
            lambda value: isinstance(value, dict) and value.get('can_undo') is False)
        lines.append(
            f"g6-undo: can_undo={str(editor.get('can_undo')).lower()} "
            f"position_restored={str((ipc.get('time-pos') or 99) <= 2.2).lower()}")

        ipc.message('skip_editor', 'remove-range', 'intro')
        state = wait_value(
            ipc, 'user-data/episode-preferences/state',
            lambda value: isinstance(value, dict)
            and isinstance(value.get('ranges'), list)
            and [item.get('kind') for item in value['ranges']] == ['outro'])
        lines.append('g6-remove-range: remaining=' + '|'.join(
            item.get('kind') for item in state['ranges']))

        ipc.message('skip_editor', 'clear')
        wait_value(
            ipc, 'user-data/episode-preferences/state',
            lambda value: isinstance(value, dict) and value.get('ranges') == [])
        time.sleep(.5)
        state = ipc.get('user-data/episode-preferences/state')
        lines.append(
            f"g6-clear: stays_empty={str(state.get('ranges') == []).lower()}")

        ipc.message('skip_editor', 'toggle-auto')
        editor = wait_value(
            ipc, 'user-data/skip-editor/state',
            lambda value: isinstance(value, dict) and value.get('auto_skip') is False)
        lines.append(
            f"g6-toggle-auto: auto_skip={str(editor.get('auto_skip')).lower()}")
    finally:
        ipc.close()
    return lines


def compare_group(name, lines):
    actual = '\n'.join(lines) + '\n'
    output = ACTUAL / f'actual-{name}.txt'
    output.write_text(actual, encoding='utf-8', newline='\n')
    reference = (REFS / f'{name}.txt').read_text(encoding='utf-8')
    if actual != reference:
        raise SystemExit(
            f'{name} FATE 参考不一致\n--- actual ---\n{actual}--- reference ---\n{reference}')
    print(actual, end='')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--runtime', type=Path, default=ROOT)
    args = parser.parse_args()
    runtime = args.runtime.resolve(strict=True)
    ACTUAL.mkdir(parents=True, exist_ok=True)
    RUNS.mkdir(parents=True, exist_ok=True)
    run = RUNS / f'run-{int(time.time() * 1000)}'
    run.mkdir(parents=True, exist_ok=True)
    print(f'run: {run}', flush=True)

    groups = [
        ('g2', collect_g2(runtime, run)),
        ('g3', collect_g3(runtime, run)),
        ('g6', collect_g6(runtime, run)),
    ]
    combined = []
    for name, lines in groups:
        compare_group(name, lines)
        combined.extend(lines)
    (ACTUAL / 'actual.txt').write_text(
        '\n'.join(combined) + '\n', encoding='utf-8', newline='\n')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
