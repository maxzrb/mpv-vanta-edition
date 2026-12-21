"""用 01 Base 暂存文件及默认 WebUI 配置执行实际播放和 HTTP 对照。"""
import json
from http.client import HTTPException
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import tempfile
import time
from urllib.request import ProxyHandler, Request, build_opener

import win32api
import win32con
import win32process

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
OUT = ROOT / 'tmp/modernization/base-webui-fate'
SAMPLE = json.loads((FATE / 'samples/base-webui.json').read_text(encoding='utf-8'))
HTTP = build_opener(ProxyHandler({}))
PORT = None


def clean_environment(work):
    env = {k: v for k, v in os.environ.items()
           if not k.upper().startswith(('LUA_', 'MPV_', 'VK_', 'VULKAN_'))}
    system = Path(os.environ['SystemRoot'])
    env['PATH'] = os.pathsep.join(str(p) for p in
                                 (system / 'System32', system, system / 'System32/WindowsPowerShell/v1.0'))
    for name in ('APPDATA', 'LOCALAPPDATA', 'TEMP'):
        path = work / name
        path.mkdir()
        env[name] = str(path)
    env['TMP'] = env['TEMP']
    return env


def request(path, method='GET'):
    url = f"http://127.0.0.1:{PORT}{path}"
    req = Request(url, method=method, data=b'' if method == 'POST' else None)
    with HTTP.open(req, timeout=2) as response:
        assert response.status == 200, (path, response.status)
        return response.read()


def wait(process, read, ready, description):
    deadline = time.monotonic() + 20
    latest = None
    while time.monotonic() < deadline and process.poll() is None:
        try:
            latest = read()
            if ready(latest):
                return latest
        except (OSError, HTTPException) as error:
            latest = error
        time.sleep(.1)
    raise RuntimeError((description, process.poll(), latest))


def modules(pid, stage):
    """直接读取目标进程模块，避免隐藏桌面下 PowerShell 跨进程枚举超时。"""
    handle = win32api.OpenProcess(
        win32con.PROCESS_QUERY_INFORMATION | win32con.PROCESS_VM_READ, False, pid)
    try:
        loaded = {Path(win32process.GetModuleFileNameEx(handle, module)).resolve()
                  for module in win32process.EnumProcessModules(handle)}
    finally:
        win32api.CloseHandle(handle)
    for name in SAMPLE['modules']:
        expected = (stage / name).resolve()
        assert expected in loaded, (name, sorted(p for p in loaded if p.name == expected.name))


def stage_base(prefix='run-'):
    OUT.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix=prefix, dir=OUT))
    stage = work / '01 Base 独立目录'
    cwd = work / 'outside'
    stage.mkdir()
    cwd.mkdir()
    powershell = shutil.which('pwsh') or shutil.which('powershell')
    assert powershell, '找不到 PowerShell'
    with (work / 'stage.log').open('wb') as log:
        subprocess.run([powershell, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
                        str(FATE / 'samples/base-webui-stage.ps1'), '-Source', str(ROOT),
                        '-Destination', str(stage)], stdout=log, stderr=subprocess.STDOUT,
                       check=True, timeout=120, creationflags=subprocess.CREATE_NO_WINDOW)
    for name in (*SAMPLE['modules'], 'mpv.exe', 'mpv.com'):
        assert (stage / name).is_file(), name
    assert (stage / 'mpv-core.dll').is_file()
    for shader in ('color/display-tune.glsl', 'vision-3d-output.glsl'):
        relative = Path('portable_config/shaders') / shader
        assert (stage / relative).read_bytes() == (ROOT / relative).read_bytes(), relative
    for relative in ('av3a/av3a_decoder.dll', 'tvled/tvled_bridge.dll', 'vst3/vst3_host.dll'):
        assert (stage / 'runtimes' / relative).is_file(), relative
    for relative in ('orender.dll', 'harletty_dolby_bridge.dll', 'harletty_dts_bridge.dll',
                     'harletty_iamf_bridge.dll', 'binaural.yaml', 'speakers.yaml', 'licenses/omniphony-build.json'):
        assert (stage / 'runtimes/omniphony' / relative).is_file(), relative
    for relative in ('ffmpeg.exe', 'ffprobe.exe', 'ffplay.exe', 'sdk/lib/pkgconfig',
                     'runtime/ffmpeg', 'reports/ffmpeg-buildconf.txt'):
        assert (stage / 'runtimes/ffmpeg' / relative).exists(), relative
    return work, stage, cwd


def main():
    global PORT
    work, stage, cwd = stage_base()
    # 固定端口会与用户正在运行的 WebUI 播放器冲突；为本轮分配空闲端口。
    with socket.socket() as probe:
        probe.bind(('0.0.0.0', 0))
        PORT = probe.getsockname()[1]
    webui_conf = stage / 'portable_config/script-opts/webui.conf'
    text = webui_conf.read_text(encoding='utf-8')
    text = re.sub(r'(?m)^port=\d+$', f'port={PORT}', text, count=1)
    webui_conf.write_text(text, encoding='utf-8', newline='\n')
    lines = ['01 Base core and LuaSocket runtime present']
    env = clean_environment(work)
    trap = cwd / 'ffmpeg-path-trap'
    trap.mkdir()
    for name in ('ffmpeg.exe', 'ffprobe.exe', 'ffplay.exe'):
        (trap / name).write_bytes(b'PATH decoy')
    env['PATH'] = os.pathsep.join((str(trap), env['PATH']))
    version = subprocess.check_output([str(stage / 'mpv.com'), '--version'],
                                      cwd=cwd, env=env, timeout=15,
                                      creationflags=subprocess.CREATE_NO_WINDOW)
    assert version.lstrip().startswith(b'mpv ') and b'FFmpeg version:' in version, version
    lines.append('mpv.com version PASS')

    media = cwd / 'base-webui-sample.mkv'
    subprocess.run([str(stage / 'runtimes/ffmpeg/ffmpeg.exe'), '-hide_banner', '-loglevel', 'error',
                    '-f', 'lavfi', '-i', SAMPLE['video'], '-f', 'lavfi', '-i', SAMPLE['audio'],
                    '-t', str(SAMPLE['seconds']), '-c:v', 'libx264', '-threads:v', '2',
                    '-pix_fmt', 'yuv420p', '-c:a', 'aac', str(media)],
                   cwd=cwd, env=env, check=True, timeout=30,
                   creationflags=subprocess.CREATE_NO_WINDOW)
    log = work / 'mpv.log'
    player = subprocess.Popen([str(stage / 'mpv.exe'), '--pause=yes', '--ao=null',
                               '--loop-file=inf', '--input-ipc-server=', '--keep-open=yes',
                               '--geometry=480x270', '--save-position-on-quit=no',
                               '--save-watch-history=no', '--log-file=' + str(log), str(media)],
                              cwd=cwd, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                              creationflags=subprocess.CREATE_NO_WINDOW)
    try:
        index = wait(player, lambda: request('/'), bool, '默认 WebUI 主页')
        modules(player.pid, stage)
        lines.append('mpv.exe bundled DLLs PASS')
        static = stage / 'portable_config/scripts/simple-mpv-webui/webui-page'
        assert index == (static / 'index.html').read_bytes()
        lines.append('GET / 200 packaged index.html')
        for name in ('webui.js', 'webui.css'):
            assert request('/' + name) == (static / name).read_bytes()
            lines.append(f'GET /{name} 200 packaged {name}')

        def status():
            return json.loads(request('/api/status'))

        start = wait(player, status, lambda v: v['filename'] == media.name and v['pause'] is True,
                     '样本已暂停')
        lines.append('GET /api/status 200 sample loaded and paused')
        request('/api/play', 'POST')
        wait(player, status, lambda v: v['pause'] is False and v['position'] > start['position'] + .3,
             'HTTP 播放推进')
        playback_log = log.read_text(encoding='utf-8', errors='replace')
        assert "Initializing GPU context 'd3d11'" in playback_log and 'VO: [gpu-next]' in playback_log
        lines.append('POST /api/play 200 D3D11 playback advanced')
        request('/api/pause', 'POST')
        wait(player, status, lambda v: v['pause'] is True, 'HTTP 暂停')
        lines.append('POST /api/pause 200 playback paused')
    finally:
        if player.poll() is None:
            player.terminate()
            player.wait(timeout=5)

    actual = '\n'.join(lines) + '\n'
    (OUT / 'actual.txt').write_text(actual, encoding='utf-8', newline='\n')
    reference = (FATE / 'ref/base-webui').read_text(encoding='utf-8')
    assert actual == reference, (actual, reference)
    print(actual, end='')
    print(f'日志目录 {work}')


if __name__ == '__main__':
    from run_hidden import ensure_hidden_desktop
    ensure_hidden_desktop()
    main()
