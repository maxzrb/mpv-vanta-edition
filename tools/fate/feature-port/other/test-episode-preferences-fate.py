"""用真实 mpv IPC 验证同季选轨与片头片尾记忆。"""

import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time


HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
SAMPLES = HERE / 'samples/episode-preferences'
REFERENCE = HERE / 'ref/episode-preferences'
RUNS = REPO / 'tmp/feature-port/other/episode-preferences'

# 容器标签常写成三字母码，输出统一为便于比对的两位规范码。
CANON = {
    'jpn': 'ja', 'jap': 'ja', 'japanese': 'ja', 'ja': 'ja',
    'eng': 'en', 'english': 'en', 'en': 'en',
    'chi': 'zh', 'zho': 'zh', 'chs': 'zh', 'cht': 'zh',
    'chinese': 'zh', 'zh': 'zh',
}


class MpvIPC:
    def __init__(self, runtime, data_file, run, name):
        self.pipe_name = f'caiamf-{os.getpid()}-{name}'
        self.pipe = '\\\\.\\pipe\\' + self.pipe_name
        config = run / f'config-{name}'
        config.mkdir()
        log = run / f'{name}.log'
        command = [
            str(runtime / 'mpv.exe'), '--no-config', '--idle=yes', f'--config-dir={config}',
            '--load-scripts=no', '--vo=null', '--ao=null', '--pause=yes',
            '--keep-open=yes',
            '--terminal=no', f'--input-ipc-server={self.pipe}',
            '--script=' + str(runtime / 'portable_config/scripts' / 'trackselect.lua'),
            '--script=' + str(runtime / 'portable_config/scripts' / 'chapterskip.lua'),
            '--script=' + str(runtime / 'portable_config/scripts' / 'episode-preferences.lua'),
            f'--script-opts=episode-preferences-data_path={data_file}',
            f'--log-file={log}',
        ]
        env = os.environ.copy()
        system = env['SYSTEMROOT']
        env['PATH'] = os.pathsep.join((str(Path(system) / 'System32'),
                                      system))
        for key in ('APPDATA', 'LOCALAPPDATA'):
            isolated = run / f'{name}-{key}'
            isolated.mkdir()
            env[key] = str(isolated)
        self.process = subprocess.Popen(
            command, cwd=run, env=env, stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            creationflags=subprocess.CREATE_NO_WINDOW)
        self.file = None
        for _ in range(100):
            try:
                self.file = open(self.pipe, 'r+b', buffering=0)
                break
            except FileNotFoundError:
                time.sleep(.02)
        if self.file is None:
            self.close()
            raise RuntimeError(f'{name}: IPC 未启动')
        self.request_id = 0

    def command(self, *args):
        self.request_id += 1
        request_id = self.request_id
        payload = json.dumps({'command': list(args),
                              'request_id': request_id},
                             ensure_ascii=False).encode('utf-8') + b'\n'
        self.file.write(payload)
        while True:
            line = self.file.readline()
            if not line:
                raise RuntimeError('mpv IPC 提前关闭')
            value = json.loads(line)
            if value.get('request_id') == request_id:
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
            self.process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait(timeout=5)


def wait_value(ipc, name, predicate, timeout=8):
    deadline = time.monotonic() + timeout
    value = None
    while time.monotonic() < deadline:
        value = ipc.optional(name)
        if predicate(value):
            return value
        time.sleep(.05)
    raise RuntimeError(f'等待属性 {name} 超时，最后值 {value!r}')


def wait_ready(ipc, after_epoch, timeout=8):
    """等新文件完成本轮恢复，再允许手动切换轨道。"""
    return wait_value(
        ipc, 'user-data/episode-preferences/state',
        lambda value: isinstance(value, dict)
        and value.get('epoch') != after_epoch
        and value.get('ready') is True,
        timeout=timeout)


def load_episode(ipc, path):
    before = ipc.optional('user-data/episode-preferences/state') or {}
    before_epoch = before.get('epoch')
    ipc.set('pause', True)
    ipc.command('loadfile', str(path), 'replace')
    wait_value(ipc, 'path', lambda value: value
               and os.path.normcase(value) == os.path.normcase(str(path)))
    wait_value(ipc, 'duration', lambda value: value and value > 19.9)
    wait_ready(ipc, before_epoch)


def current(ipc, kind):
    lang = ipc.get(f'current-tracks/{kind}/lang') or ''
    lang = CANON.get(lang.lower(), lang)
    title = ipc.get(f'current-tracks/{kind}/title') or ''
    return lang, title


def find_track(ipc, kind, lang):
    tracks = ipc.get('track-list') or []
    for track in tracks:
        if track.get('type') == kind and track.get('lang') == lang:
            return track.get('id')
    raise RuntimeError(f'找不到 {kind} 语言 {lang}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--runtime', type=Path,
                        default=REPO / 'tmp/vanta-av/app')
    args = parser.parse_args()
    runtime = args.runtime.resolve(strict=True)
    definition = json.loads(
        (SAMPLES / 'episode-preferences.json').read_text(encoding='utf-8'))
    episode1 = SAMPLES / definition['episodes'][0]
    episode2 = SAMPLES / definition['episodes'][1]
    RUNS.mkdir(parents=True, exist_ok=True)
    run = Path(tempfile.mkdtemp(prefix='fate-', dir=RUNS))
    print(run, flush=True)

    default = MpvIPC(runtime, run / 'default.json', run, 'default')
    managed = MpvIPC(runtime, run / 'managed.json', run, 'managed')
    try:
        default_control = default.get(
            'user-data/episode-preferences/control') or {}
        default_menu = default.optional(
            'user-data/episode-preferences/menu', {}) or {}

        managed.message('episode_preferences', 'enable-tracks')
        managed.message('episode_preferences', 'enable-skip')
        managed.message('episode_preferences', 'set-audio-order',
                        'jpn,eng,zho')
        managed.message('episode_preferences', 'set-subtitle-order',
                        'chs,cht,eng')
        managed.message('episode_preferences', 'menu')
        menu = wait_value(
            managed, 'user-data/episode-preferences/menu',
            lambda value: isinstance(value, dict)
            and value.get('type') == 'episode_preferences')

        # 第一集：按语言顺序默认日语+简体，片头应自动跳过。
        load_episode(managed, episode1)
        wait_value(managed, 'time-pos', lambda value: value and value >= 6)
        first_audio = current(managed, 'audio')
        first_sub = current(managed, 'sub')

        # 手动改选英语音轨/字幕，等记忆写入同季分组。
        managed.set('aid', find_track(managed, 'audio', 'eng'))
        managed.set('sid', find_track(managed, 'sub', 'eng'))
        wait_value(
            managed, 'user-data/episode-preferences/state',
            lambda value: isinstance(value, dict)
            and isinstance(value.get('audio'), dict)
            and value['audio'].get('lang') == 'en'
            and isinstance(value.get('subtitle'), dict)
            and value['subtitle'].get('lang') == 'en')

        # 第二集：轨道顺序反转且无章节，应恢复上一集手动记忆（英/英）。
        load_episode(managed, episode2)
        second_audio = current(managed, 'audio')
        second_sub = current(managed, 'sub')

        # 再次手动切日语，脚本不应抢回。
        managed.set('aid', find_track(managed, 'audio', 'jpn'))
        wait_value(
            managed, 'user-data/episode-preferences/state',
            lambda value: isinstance(value, dict)
            and isinstance(value.get('audio'), dict)
            and value['audio'].get('lang') == 'ja')
        time.sleep(.30)
        manual_audio = current(managed, 'audio')

        # 回到第一集：应恢复最新的手动日语选择，并继承本季片头片尾记忆。
        load_episode(managed, episode1)
        wait_value(managed, 'time-pos', lambda value: value and value >= 6)
        chained_audio = current(managed, 'audio')
        state = managed.get('user-data/episode-preferences/state') or {}
        ranges = state.get('ranges') or []
        kinds = {item.get('kind') for item in ranges}

        # 片头已跳过，手动 seek 回片头内应被尊重，不再被拉走。
        managed.set('pause', True)
        managed.set('time-pos', 1.0)
        time.sleep(.55)
        manual_seek = managed.get('time-pos') or 0

        # 从片尾前自然播放跨入 14 秒边界，应触发片尾跳过并到达结尾。
        managed.set('time-pos', 13.0)
        managed.set('pause', False)
        wait_value(managed, 'eof-reached',
                   lambda value: value is True, timeout=6)
        end_position = managed.get('time-pos') or 0

        lines = [
            f'default-controls: trackselect={default_control.get("trackselect")} '
            f'chapterskip={default_control.get("chapterskip")}',
            f'default-menu: items={len(default_menu.get("items") or [])}',
            f'menu: type={menu.get("type")} items={len(menu.get("items") or [])}',
            f'first-audio: {first_audio[0]}/{first_audio[1]}',
            f'first-subtitle: {first_sub[0]}/{first_sub[1]}',
            f'remembered-manual: audio={second_audio[0]}/{second_audio[1]} '
            f'subtitle={second_sub[0]}/{second_sub[1]}',
            f'manual-not-stolen: audio={manual_audio[0]}/{manual_audio[1]}',
            f'next-file-manual: audio={chained_audio[0]}/{chained_audio[1]}',
            f'chapter-memory: intro={str("intro" in kinds).lower()} '
            f'outro={str("outro" in kinds).lower()}',
            f'manual-seek-respected: {str(manual_seek < 1.5).lower()}',
            f'outro-skipped: {str(end_position >= 19.5).lower()}',
        ]
        actual = '\n'.join(lines) + '\n'
        (run / 'actual.txt').write_text(
            actual, encoding='utf-8', newline='\n')
        print(actual, end='')
        if actual != REFERENCE.read_text(encoding='utf-8'):
            raise SystemExit('同季选轨 FATE 参考不一致')
        return 0
    finally:
        managed.close()
        default.close()


if __name__ == '__main__':
    raise SystemExit(main())
