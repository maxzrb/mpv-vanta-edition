"""用固定输入和独立参考验证 G11 手柄映射与菜单导航。"""

import argparse
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import time
import uuid


HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
SAMPLE = HERE / 'samples/gamepad-navigation.json'
PROBE = HERE / 'samples/gamepad-core-probe.lua'
REFERENCE = HERE / 'ref/gamepad-navigation'
RUN_ROOT = REPO / 'tmp/finish/pad/fate'


def bool_text(value):
    return 'true' if value else 'false'


def value_text(value):
    if value is None:
        return 'nil'
    if isinstance(value, bool):
        return bool_text(value)
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    return str(value).replace('\r', '\\r').replace('\n', '\\n')


class MpvIPC:
    def __init__(self, mpv, run, name, load_scripts=False):
        self.run = run
        self.name = name
        self.pipe_name = f'pad-fate-{os.getpid()}-{uuid.uuid4().hex[:10]}'
        self.pipe_path = '\\\\.\\pipe\\' + self.pipe_name
        self.config = run / f'config-{name}'
        self.config.mkdir(parents=True, exist_ok=True)
        self.log = run / f'{name}.log'
        load_flag = '--load-scripts=yes' if load_scripts else '--load-scripts=no'
        command = [
            str(mpv), '--no-config', load_flag, '--idle=yes',
            '--terminal=no', '--vo=null', '--ao=null', '--pause=yes',
            '--keep-open=yes', f'--config-dir={self.config}',
            f'--input-ipc-server={self.pipe_path}', f'--log-file={self.log}',
        ]
        self.command_prefix = command
        self.process = None
        self.file = None
        self.request_id = 0
        self.env = os.environ.copy()
        system_root = Path(self.env.get('SYSTEMROOT', r'C:\Windows'))
        self.env['PATH'] = os.pathsep.join((str(system_root / 'System32'), str(system_root)))
        for key in ('APPDATA', 'LOCALAPPDATA'):
            isolated = run / f'{name}-{key}'
            isolated.mkdir(parents=True, exist_ok=True)
            self.env[key] = str(isolated)
        self.env['PAD_FATE_INPUT'] = str(SAMPLE)

    def add_script(self, path):
        self.command_prefix.append(f'--script={path}')

    def start(self):
        flags = getattr(subprocess, 'CREATE_NO_WINDOW', 0)
        self.process = subprocess.Popen(
            self.command_prefix,
            cwd=self.run,
            env=self.env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            creationflags=flags,
        )
        for _ in range(250):
            if self.process.poll() is not None:
                raise RuntimeError(f'{self.name}: mpv 提前退出\n{self.log_tail()}')
            try:
                self.file = open(self.pipe_path, 'r+b', buffering=0)
                break
            except FileNotFoundError:
                time.sleep(0.02)
        if self.file is None:
            self.close()
            raise RuntimeError(f'{self.name}: IPC 未启动\n{self.log_tail()}')

    def log_tail(self):
        try:
            lines = self.log.read_text(encoding='utf-8', errors='replace').splitlines()
            return '\n'.join(lines[-40:])
        except OSError:
            return ''

    def command(self, *args):
        if self.file is None:
            raise RuntimeError(f'{self.name}: IPC 已关闭')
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
                raise RuntimeError(f'{self.name}: mpv IPC 提前关闭\n{self.log_tail()}')
            message = json.loads(line)
            if message.get('request_id') != request_id:
                continue
            if message.get('error') != 'success':
                raise RuntimeError(f'{self.name}: {message}')
            return message.get('data')

    def optional(self, name, default=None):
        try:
            return self.command('get_property', name)
        except RuntimeError as error:
            if 'property not found' in str(error) or 'property unavailable' in str(error):
                return default
            raise

    def wait(self, predicate, description, timeout=8.0):
        deadline = time.monotonic() + timeout
        last = None
        while time.monotonic() < deadline:
            last = predicate()
            if last:
                return last
            time.sleep(0.02)
        raise RuntimeError(
            f'{self.name}: 等待{description}超时；最后值={last!r}\n{self.log_tail()}'
        )

    def message(self, target, *args):
        return self.command('script-message-to', target, *args)

    def close(self):
        try:
            if self.file is not None:
                self.command('quit')
        except Exception:
            pass
        if self.file is not None:
            self.file.close()
            self.file = None
        if self.process is not None:
            try:
                self.process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait(timeout=5)


def copy_file(source, destination):
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, destination)


def write_script_opts(source, destination, replacements):
    text = source.read_text(encoding='utf-8')
    for old, new in replacements:
        if old not in text:
            raise RuntimeError(f'配置缺少预期行：{old}')
        text = text.replace(old, new, 1)
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(text.encode('utf-8'))


def install_runtime_assets(config, production, enabled=True):
    copy_file(
        production / 'scripts/gamepad-navigation.lua',
        config / 'scripts/gamepad-navigation.lua',
    )
    copy_file(
        production / 'script-modules/gamepad-navigation-core.lua',
        config / 'script-modules/gamepad-navigation-core.lua',
    )
    replacements = [('require_focus=yes', 'require_focus=no')]
    if not enabled:
        replacements.append(('enabled=yes', 'enabled=no'))
    write_script_opts(
        production / 'script-opts/gamepad_navigation.conf',
        config / 'script-opts/gamepad_navigation.conf',
        replacements,
    )


def run_core_probe(mpv, run, production):
    config = run / 'config-core'
    copy_file(
        production / 'script-modules/gamepad-navigation-core.lua',
        config / 'script-modules/gamepad-navigation-core.lua',
    )
    ipc = MpvIPC(mpv, run, 'core')
    ipc.env['PAD_FATE_CORE'] = str(
        config / 'script-modules/gamepad-navigation-core.lua'
    )
    ipc.add_script(PROBE)
    ipc.start()
    try:
        ipc.wait(
            lambda: ipc.optional('user-data/gamepad-test/ready') is True,
            '核心探针就绪',
        )
        result = ipc.command('get_property', 'user-data/gamepad-test/result')
        if not isinstance(result, list) or not result:
            raise RuntimeError(f'核心探针无结果：{result!r}')
        return [str(line) for line in result]
    finally:
        ipc.close()


def format_state(name, state, observed=None):
    parts = [
        'runtime',
        name,
        'mode=' + str(state.get('mode', '')),
        'context=' + str(state.get('context', '')),
        'available=' + bool_text(state.get('available')),
        'enabled=' + bool_text(state.get('enabled')),
        'active=' + bool_text(state.get('active')),
        'input_gamepad=' + bool_text(state.get('input_gamepad')),
        'reason=' + str(state.get('reason', '')),
        'seen=' + bool_text(state.get('seen')),
        'p=' + str(state.get('physical_presses', 0)),
        'r=' + str(state.get('repeat_presses', 0)),
        'v=' + str(state.get('virtual_presses', 0)),
        'ignored=' + str(state.get('ignored_events', 0)),
        'last_source=' + str(state.get('last_source', '')),
        'last_button=' + str(state.get('last_button', '')),
        'last_scope=' + str(state.get('last_scope', '')),
        'last_action=' + str(state.get('last_action', '')),
        'last_key=' + str(state.get('last_key', '')),
        'last_repeatable=' + bool_text(state.get('last_repeatable')),
        'last_outcome=' + str(state.get('last_outcome', '')),
    ]
    if observed:
        parts.append('observe=' + observed[0] + '=' + value_text(observed[1]))
    return '|'.join(parts)


def state_of(ipc):
    state = ipc.command('get_property', 'user-data/gamepad/state')
    if not isinstance(state, dict):
        raise RuntimeError(f'用户状态不是对象：{state!r}')
    return state


def wait_menu(ipc, menu_type, present=True):
    def ready():
        value = ipc.optional('user-data/uosc/menu/type')
        if not present:
            return value in (None, '')
        if value != menu_type:
            return False
        bindings = ipc.optional('input-bindings', [])
        return any(
            binding.get('cmd') == 'nonscalable script-binding uosc/menu-esc'
            for binding in bindings
            if isinstance(binding, dict)
        )
    ipc.wait(ready, f'菜单状态 {menu_type} present={present}')


def run_runtime(mpv, run, production, runtime_spec):
    config = run / 'config-runtime'
    install_runtime_assets(config, production, enabled=True)
    if runtime_spec.get('uosc_source') == 'head':
        baseline = extract_head_uosc(run)
        uosc_source = baseline / 'scripts/uosc'
        module_source = baseline / 'script-modules'
    else:
        uosc_source = production / 'scripts/uosc'
        module_source = production / 'script-modules'
    uosc_target = config / 'scripts/uosc'
    if uosc_target.exists():
        raise RuntimeError(f'隔离 uosc 目录异常：{uosc_target}')
    shutil.copytree(uosc_source, uosc_target)
    shutil.copytree(
        module_source,
        config / 'script-modules',
        dirs_exist_ok=True,
    )
    copy_file(
        production / 'script-modules/safe-file.lua',
        config / 'script-modules/safe-file.lua',
    )
    theme_registry = production / 'script-opts/uosc-themes.json'
    if theme_registry.exists():
        copy_file(theme_registry, run / 'script-opts/uosc-themes.json')
    ipc = MpvIPC(mpv, run, 'runtime')
    ipc.add_script(config / 'scripts/gamepad-navigation.lua')
    ipc.add_script(uosc_target)
    ipc.command_prefix.append(
        '--script-opts=gamepad_navigation-require_focus=no'
    )
    ipc.start()
    output = []
    try:
        ipc.wait(
            lambda: isinstance(ipc.optional('user-data/gamepad/state'), dict),
            '生产脚本状态',
        )
        for step in runtime_spec['steps']:
            name = step['name']
            operation = step['op']
            observed = None
            if operation == 'snapshot':
                pass
            elif operation == 'set':
                ipc.command('set_property', step['property'], step['value'])
            elif operation == 'open-uosc-menu':
                payload = json.dumps(runtime_spec['menu'], ensure_ascii=False)
                ipc.message('uosc', 'open-menu', payload)
                wait_menu(ipc, runtime_spec['menu']['type'])
                ipc.wait(lambda: state_of(ipc).get('mode') == 'ui', '菜单模式状态')
            elif operation == 'message':
                args = [str(arg) for arg in step.get('args', [])]
                ipc.message(step['target'], *args)
                if step.get('wait_menu'):
                    wait_menu(ipc, step['wait_menu'])
                    ipc.wait(lambda: state_of(ipc).get('mode') == 'ui', '入口菜单模式')
                if step.get('wait_virtual_button'):
                    button = step['wait_virtual_button']
                    ipc.wait(
                        lambda: state_of(ipc).get('last_source') == 'virtual'
                        and state_of(ipc).get('last_button') == button,
                        f'虚拟按键 {button}',
                    )
            elif operation == 'key':
                before = state_of(ipc)
                ipc.command('keypress', step['key'])
                button = step['button']
                ipc.wait(
                    lambda: state_of(ipc).get('last_source') == 'key'
                    and state_of(ipc).get('last_button') == button
                    and state_of(ipc).get('physical_presses', 0)
                    + state_of(ipc).get('repeat_presses', 0)
                    > before.get('physical_presses', 0)
                    + before.get('repeat_presses', 0),
                    f'真实按键 {step["key"]} -> {button}',
                )
                if step.get('wait_menu_clear'):
                    wait_menu(ipc, runtime_spec['menu']['type'], present=False)
                    ipc.wait(lambda: state_of(ipc).get('mode') == 'play', '返回播放模式')
            else:
                raise RuntimeError(f'未知步骤：{operation}')

            if step.get('observe'):
                observed = (step['observe'], ipc.optional(step['observe']))
            state = state_of(ipc)
            output.append(format_state(name, state, observed))
    finally:
        ipc.close()

    disabled_spec = runtime_spec['disabled']
    disabled_config = run / 'config-disabled'
    install_runtime_assets(disabled_config, production, enabled=False)
    disabled = MpvIPC(mpv, run, 'disabled')
    disabled.add_script(disabled_config / 'scripts/gamepad-navigation.lua')
    disabled.command_prefix.append(
        '--script-opts=gamepad_navigation-enabled=no,'
        'gamepad_navigation-require_focus=no'
    )
    disabled.start()
    try:
        disabled.wait(
            lambda: isinstance(disabled.optional('user-data/gamepad/state'), dict),
            '停用状态',
        )
        output.append(format_state('disabled-initial', state_of(disabled)))
        disabled.message(
            'gamepad_navigation',
            'press',
            disabled_spec['virtual_button'],
        )
        disabled.wait(
            lambda: state_of(disabled).get('virtual_presses') == 1,
            '停用状态虚拟按键',
        )
        output.append(format_state('disabled-press', state_of(disabled)))
    finally:
        disabled.close()
    return output


def extract_head_uosc(run):
    baseline = run / 'uosc-baseline'
    baseline.mkdir(parents=True, exist_ok=True)
    archived = subprocess.run(
        [
            'git', '-C', str(REPO), 'archive', 'HEAD',
            'portable_config/scripts/uosc',
            'portable_config/script-modules',
        ],
        check=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    ).stdout
    with tarfile.open(fileobj=io.BytesIO(archived), mode='r:') as archive:
        archive.extractall(baseline)
    return baseline / 'portable_config'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--mpv', default=str(REPO / 'mpv.exe'))
    parser.add_argument('--emit', action='store_true', help='仅输出规范化结果')
    parser.add_argument('--keep', action='store_true', help='保留运行目录并打印路径')
    parser.add_argument(
        '--uosc-source',
        choices=('head', 'production'),
        default='production',
        help='菜单联动使用已跟踪的 HEAD 基线或当前工作区 uosc',
    )
    args = parser.parse_args()

    mpv = Path(args.mpv).resolve()
    production = REPO / 'portable_config'
    sample = json.loads(SAMPLE.read_text(encoding='utf-8'))
    RUN_ROOT.mkdir(parents=True, exist_ok=True)
    run = Path(tempfile.mkdtemp(prefix='run-', dir=RUN_ROOT))
    lines = []
    try:
        lines.extend(run_core_probe(mpv, run, production))
        sample['runtime']['uosc_source'] = args.uosc_source
        lines.extend(run_runtime(mpv, run, production, sample['runtime']))
        actual = ('\n'.join(lines) + '\n').encode('utf-8')
        actual_path = run / 'actual.txt'
        actual_path.write_bytes(actual)
        if args.emit:
            print(actual.decode('utf-8'), end='')
            return 0
        expected = REFERENCE.read_bytes()
        if actual == expected:
            print(f'PASS gamepad-navigation ({len(lines)} lines)')
            print(f'run={run}')
            return 0
        print('FAIL gamepad-navigation')
        print(f'run={run}')
        print('--- expected ---')
        print(expected.decode('utf-8'), end='')
        print('--- actual ---')
        print(actual.decode('utf-8'), end='')
        return 1
    finally:
        if args.keep:
            print(f'kept={run}')


if __name__ == '__main__':
    raise SystemExit(main())
