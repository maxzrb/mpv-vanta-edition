"""把测试入口自动转交给独立隐藏 Win32 桌面，隔离全部窗口和控制台。"""
from pathlib import Path
import os
import re
import runpy
import subprocess
import sys
import traceback
import uuid

import win32api
import win32con
import win32event
import win32process
import win32service

DESKTOP_ENV = 'VANTA_TEST_DESKTOP'
ROOT = Path(__file__).resolve().parents[1]
HIDDEN_DESKTOP_PATTERN = re.compile(r'^(?:Vanta(?:Hidden|Layout|Resume|Sound)?|FateChapters)_[0-9a-f]{32}$')


def current_desktop_name():
    """返回当前线程绑定的 Win32 桌面名。"""
    desktop = win32service.GetThreadDesktop(win32api.GetCurrentThreadId())
    return win32service.GetUserObjectInformation(desktop, 2)


def run_child(log_path, script, arguments):
    """在隐藏桌面子进程中执行目标脚本，并把输出写入可轮询日志。"""
    log_path.parent.mkdir(parents=True, exist_ok=True)
    with log_path.open('w', encoding='utf-8', errors='backslashreplace', buffering=1) as log:
        sys.stdout = log
        sys.stderr = log
        sys.argv = [script, *arguments]
        sys.path.insert(0, str(Path(script).resolve().parent))
        try:
            runpy.run_path(script, run_name='__main__')
        except BaseException:
            traceback.print_exc(file=log)
            raise


def pump_log(log_path, process):
    """持续读取子进程日志，保证测试进度仍可在当前终端查看。"""
    offset = 0
    while True:
        if log_path.is_file():
            with log_path.open('r', encoding='utf-8', errors='replace') as log:
                log.seek(offset)
                chunk = log.read()
                offset = log.tell()
            if chunk:
                sys.stdout.write(chunk)
                sys.stdout.flush()
        if win32event.WaitForSingleObject(process, 50) == win32event.WAIT_OBJECT_0:
            break
    if log_path.is_file():
        with log_path.open('r', encoding='utf-8', errors='replace') as log:
            log.seek(offset)
            chunk = log.read()
        if chunk:
            sys.stdout.write(chunk)
            sys.stdout.flush()


def run_in_hidden_desktop(argv):
    """当前不在隐藏桌面时，用同一命令在新建桌面中重跑并返回退出码。"""
    if DESKTOP_ENV in os.environ:
        return None
    current = current_desktop_name()
    if HIDDEN_DESKTOP_PATTERN.fullmatch(current):
        return None

    name = 'VantaHidden_' + uuid.uuid4().hex
    desktop = win32service.CreateDesktop(name, 0, win32con.GENERIC_ALL, None)
    startup = win32process.STARTUPINFO()
    startup.lpDesktop = name
    startup.dwFlags |= win32process.STARTF_USESHOWWINDOW
    startup.wShowWindow = win32con.SW_HIDE
    env = os.environ.copy()
    env[DESKTOP_ENV] = name
    script = str(Path(argv[0]).resolve())
    log_path = ROOT / 'tmp' / ('hidden-' + uuid.uuid4().hex + '.log')
    args = [
        sys.executable, '-B', '-X', 'utf8', str(Path(__file__).resolve()),
        '--child', str(log_path), script, *argv[1:],
    ]
    process = None
    thread = None
    try:
        process, thread, _, _ = win32process.CreateProcess(
            None,
            subprocess.list2cmdline(args),
            None,
            None,
            False,
            win32con.CREATE_NO_WINDOW,
            env,
            str(ROOT),
            startup,
        )
        thread.Close()
        thread = None
        pump_log(log_path, process)
        return int(win32process.GetExitCodeProcess(process))
    finally:
        if thread is not None:
            thread.Close()
        if process is not None:
            if win32event.WaitForSingleObject(process, 0) != win32event.WAIT_OBJECT_0:
                win32process.TerminateProcess(process, 1)
            process.Close()
        desktop.CloseDesktop()


def ensure_hidden_desktop():
    """若需要转交则结束当前进程，调用点只在测试入口的 __main__ 中使用。"""
    code = run_in_hidden_desktop([str(Path(sys.argv[0]).resolve()), *sys.argv[1:]])
    if code is not None:
        raise SystemExit(code)


if __name__ == '__main__' and sys.argv[1:2] == ['--child']:
    if len(sys.argv) < 4:
        raise SystemExit('隐藏桌面子进程参数不完整')
    run_child(Path(sys.argv[2]), sys.argv[3], sys.argv[4:])
