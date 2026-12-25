"""G8 / G12 标准 FATE：固定输入、独立参考、隔离脚本与真实 mpv 启动回归。"""
import argparse
import ctypes
from ctypes import wintypes
import json
import os
from pathlib import Path
import shutil
import subprocess
import time
import uuid


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
FATE = HERE
OUT = ROOT / 'tmp/finish/gpu'
MPV_EXE = ROOT / 'mpv.exe'
LUAJIT = ROOT / 'luajit.exe'


def write_utf8(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding='utf-8', newline='\n')


def normalize(text):
    return text.replace('\r\n', '\n')


def check_reference(name, actual):
    actual_path = OUT / (name + '.actual.txt')
    write_utf8(actual_path, actual)
    reference = normalize((FATE / 'ref' / name).read_text(encoding='utf-8'))
    if actual != reference:
        raise AssertionError({
            'case': name,
            'actual': actual,
            'reference': reference,
            'actual_path': str(actual_path),
        })
    print(f'{name}: PASS', flush=True)


def lua_literal(value):
    if value is None:
        return 'nil'
    if value is True:
        return 'true'
    if value is False:
        return 'false'
    if isinstance(value, (int, float)):
        return repr(value)
    if isinstance(value, str):
        return json.dumps(value, ensure_ascii=False).replace('\\/', '/')
    if isinstance(value, list):
        return '{' + ','.join(lua_literal(item) for item in value) + '}'
    if isinstance(value, dict):
        return '{' + ','.join(
            '[' + lua_literal(key) + ']=' + lua_literal(item)
            for key, item in value.items()
        ) + '}'
    raise TypeError(type(value))


def run_luajit(script, *args):
    result = subprocess.run(
        [str(LUAJIT), str(script), *map(str, args)],
        cwd=ROOT, capture_output=True, text=True, encoding='utf-8', timeout=40,
    )
    if result.returncode != 0:
        raise RuntimeError(result.stderr or result.stdout)
    if result.stderr:
        raise RuntimeError(result.stderr)
    return normalize(result.stdout)


def policy_fate():
    sample_path = FATE / 'samples/gpu-quality.json'
    data = json.loads(sample_path.read_text(encoding='utf-8'))
    data_path = OUT / 'policy-data.lua'
    write_utf8(data_path, 'return ' + lua_literal(data) + '\n')
    actual = run_luajit(FATE / 'policy-run.lua', data_path.relative_to(ROOT))
    check_reference('gpu-policy', actual)


def copy_quality_fixture(config, missing_modules=False):
    for folder in ('scripts', 'files'):
        (config / folder).mkdir(parents=True, exist_ok=True)
    shutil.copy2(ROOT / 'portable_config/scripts/quality.lua', config / 'scripts/quality.lua')
    if missing_modules:
        return
    for folder in ('script-modules', 'script-opts'):
        (config / folder).mkdir(parents=True, exist_ok=True)
    modules = (
        'safe-file.lua',
        'vision-nscale.lua',
        'gpu-capability.lua',
        'adaptive-quality-core.lua',
        'ai-interpolation-core.lua',
    )
    for name in modules:
        shutil.copy2(ROOT / 'portable_config/script-modules' / name,
                     config / 'script-modules' / name)
    shutil.copy2(ROOT / 'portable_config/script-opts/quality.conf',
                 config / 'script-opts/quality.conf')


def integration_fate():
    config = OUT / 'integration-config'
    work = OUT / 'integration-work'
    for path in (config, work):
        if path.exists():
            shutil.rmtree(path)
        path.mkdir(parents=True)
    copy_quality_fixture(config)
    write_utf8(
        config / 'script-modules/gpu-adapters.lua',
        "-- 固定 FATE 适配器；不查询宿主机显卡。\n"
        "return {read=function() return {[1]={name='NVIDIA GeForce RTX 4090',"
        "excluded=false,order=0,memory=17179869184}} end}\n",
    )
    actual = run_luajit(
        FATE / 'samples/quality-integration.lua',
        config.relative_to(ROOT), work.relative_to(ROOT),
    )
    check_reference('quality-integration', actual)


def missing_modules_fate():
    config = OUT / 'missing-modules-config'
    if config.exists():
        shutil.rmtree(config)
    config.mkdir(parents=True)
    copy_quality_fixture(config, missing_modules=True)
    actual = run_luajit(
        FATE / 'samples/missing-modules.lua',
        config.relative_to(ROOT),
    )
    check_reference('missing-modules', actual)


class MpvSession:
    def __init__(self, name, config):
        self.pipe_name = r'\\.\pipe\gpu-quality-fate-' + uuid.uuid4().hex
        self.log = OUT / (name + '.log')
        if self.log.exists():
            self.log.unlink()
        args = [
            str(MPV_EXE),
            '--config-dir=' + str(config),
            '--vo=null',
            '--ao=null',
            '--no-terminal',
            '--msg-level=all=warn',
            '--ontop=no',
            '--save-position-on-quit=no',
            '--save-watch-history=no',
            '--input-ipc-server=' + self.pipe_name,
            '--log-file=' + str(self.log),
            '--idle=yes',
            '--keep-open=yes',
        ]
        self.process = subprocess.Popen(
            args, cwd=ROOT, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0),
        )
        started = time.monotonic()
        while True:
            try:
                self.pipe = open(self.pipe_name, 'r+b', buffering=0)
                break
            except OSError:
                if self.process.poll() is not None or time.monotonic() - started > 15:
                    raise RuntimeError('隔离 mpv IPC 启动失败：' + name)
                time.sleep(0.05)
        self.request_id = 0
        self.buffer = b''
        import msvcrt
        self.handle = msvcrt.get_osfhandle(self.pipe.fileno())
        self.kernel = ctypes.WinDLL('kernel32', use_last_error=True)
        self.kernel.PeekNamedPipe.argtypes = [
            wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD,
            ctypes.c_void_p, ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p,
        ]

    def command(self, *args):
        self.request_id += 1
        payload = json.dumps({'command': list(args), 'request_id': self.request_id}) + '\n'
        self.pipe.write(payload.encode('utf-8'))
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            if b'\n' not in self.buffer:
                available = wintypes.DWORD()
                if not self.kernel.PeekNamedPipe(
                        self.handle, None, 0, None, ctypes.byref(available), None):
                    raise RuntimeError('隔离 mpv IPC 已关闭')
                if not available.value:
                    time.sleep(0.01)
                    continue
                self.buffer += self.pipe.read(available.value)
                continue
            line, self.buffer = self.buffer.split(b'\n', 1)
            response = json.loads(line)
            if response.get('request_id') == self.request_id:
                return response
        raise TimeoutError(args)

    def get(self, name):
        return self.command('get_property', name).get('data')

    def wait(self, getter, predicate, name):
        deadline = time.monotonic() + 20
        value = None
        while time.monotonic() < deadline:
            value = getter()
            if predicate(value):
                return value
            time.sleep(0.04)
        raise AssertionError((name, value))

    def close(self):
        try:
            self.command('quit')
        except Exception:
            pass
        try:
            self.process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait()
        self.pipe.close()

    def lua_errors(self):
        text = self.log.read_text(encoding='utf-8', errors='replace')
        return [
            line for line in text.splitlines()
            if 'Lua error' in line or 'stack traceback' in line
        ]


def mpv_config(name, missing_modules=False):
    config = OUT / name
    if config.exists():
        shutil.rmtree(config)
    config.mkdir(parents=True)
    copy_quality_fixture(config, missing_modules=missing_modules)
    write_utf8(
        config / 'mpv.conf',
        'load-scripts=no\n'
        'scripts=~~/scripts/quality.lua\n'
        'hwdec=no\n'
        'video-sync=audio\n'
        'osc=no\n',
    )
    return config


def real_mpv_fate():
    config = mpv_config('isolated-mpv-config')
    session = MpvSession('mpv-isolated', config)
    try:
        quality = session.wait(
            lambda: session.get('user-data/quality'),
            lambda value: isinstance(value, dict) and value.get('state') == '未启用',
            'quality 启动',
        )
        adaptive = session.get('user-data/adaptive-quality') or {}
        ai = session.get('user-data/ai-interpolation') or {}
        lines = [
            'startup=ok',
            f'default_adaptive={adaptive.get("state")},{str(adaptive.get("superres_requested")).lower()},{str(adaptive.get("superres_enabled")).lower()},{str(adaptive.get("guard_enabled")).lower()}',
            f'default_ai={ai.get("state")},{str(ai.get("guard_enabled")).lower()}',
            f'quality_state={quality.get("state")}',
        ]
        session.command('script-message', 'quality-adaptive', 'state', 'on')
        session.command('script-message', 'quality-adaptive', 'superres', 'on')
        # 两条消息异步执行，第一条已经能产生 master-off，需要等第二条设置生效。
        adaptive = session.wait(
            lambda: session.get('user-data/adaptive-quality'),
            lambda value: isinstance(value, dict)
            and value.get('enabled') is True and value.get('reason') == 'master-off'
            and value.get('superres_requested') is True,
            '自适应总开关门控',
        )
        lines.append(
            'master_gate=' + ','.join([
                str(adaptive.get('state')),
                str(adaptive.get('reason')),
                str(adaptive.get('superres_requested')).lower(),
                str(adaptive.get('superres_enabled')).lower(),
                str(adaptive.get('tier_requested')),
            ])
        )
        session.command('script-message', 'upscale-rule', 'enabled', 'yes')
        adaptive = session.wait(
            lambda: session.get('user-data/adaptive-quality'),
            lambda value: isinstance(value, dict)
            and value.get('superres_enabled') is True
            and value.get('state') == 'waiting',
            '自动超分总开关',
        )
        lines.append(
            'master_on=' + ','.join([
                str(adaptive.get('state')),
                str(adaptive.get('superres_requested')).lower(),
                str(adaptive.get('superres_enabled')).lower(),
            ])
        )
        session.command('script-message', 'quality-adaptive', 'superres', 'off')
        adaptive = session.wait(
            lambda: session.get('user-data/adaptive-quality'),
            lambda value: isinstance(value, dict)
            and value.get('superres_requested') is False
            and value.get('state') == 'standby'
            and value.get('reason') == 'superres-disabled',
            '关闭自适应超分释放',
        )
        lines.append(
            'superres_toggle_off=' + ','.join([
                str(adaptive.get('state')),
                str(adaptive.get('reason')),
                str(adaptive.get('superres_requested')).lower(),
                str(adaptive.get('superres_enabled')).lower(),
                str(adaptive.get('owned')).lower(),
            ])
        )
        session.command('script-message', 'quality-ai', 'state', 'auto')
        ai = session.wait(
            lambda: session.get('user-data/ai-interpolation'),
            lambda value: isinstance(value, dict)
            and value.get('auto') is True and value.get('state') == 'waiting',
            'AI 无视频等待',
        )
        lines.append('ai_waiting=' + str(ai.get('state')) + ',' + str(ai.get('auto')).lower())
        log_errors = session.lua_errors()
        lines.append('log_errors=' + str(len(log_errors)))
    finally:
        session.close()
    check_reference('mpv-isolated', '\n'.join(lines) + '\n')


def real_mpv_missing_modules_fate():
    config = mpv_config('isolated-missing-config', missing_modules=True)
    session = MpvSession('mpv-missing-modules', config)
    try:
        quality = session.wait(
            lambda: session.get('user-data/quality'),
            lambda value: isinstance(value, dict) and value.get('state') == '未启用',
            '缺模块启动',
        )
        adaptive = session.get('user-data/adaptive-quality') or {}
        ai = session.get('user-data/ai-interpolation') or {}
        lines = [
            'startup=ok',
            f'quality_state={quality.get("state")}',
            f'adaptive={adaptive.get("state")},{adaptive.get("reason")}',
            f'ai={ai.get("state")},{ai.get("reason")}',
            'log_errors=' + str(len(session.lua_errors())),
        ]
    finally:
        session.close()
    check_reference('mpv-missing-modules', '\n'.join(lines) + '\n')


def main():
    global OUT
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--run-dir', type=Path, default=OUT)
    args = parser.parse_args()
    OUT = args.run_dir.resolve()
    OUT.mkdir(parents=True, exist_ok=True)
    policy_fate()
    integration_fate()
    missing_modules_fate()
    real_mpv_fate()
    real_mpv_missing_modules_fate()
    print('G8/G12 FATE PASS')


if __name__ == '__main__':
    main()
