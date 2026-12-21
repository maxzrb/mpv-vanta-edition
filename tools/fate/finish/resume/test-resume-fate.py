"""在独立隐藏桌面串行实测续播、历史和书签，并逐行比较独立参考。"""
import argparse
import difflib
import json
import os
import runpy
import shutil
import subprocess
import sys
import time
import traceback
import uuid
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
WORK_ROOT = ROOT / 'tmp/finish/resume'
SCENARIOS = json.loads((HERE / 'samples/scenarios.json').read_text(encoding='utf-8'))
LEGACY = runpy.run_path(str(ROOT / 'tools/test-desktop-playback-fate.py'))
Player = LEGACY['Player']
win32api = LEGACY['win32api']
win32con = LEGACY['win32con']
win32event = LEGACY['win32event']
win32process = LEGACY['win32process']
win32service = LEGACY['win32service']
EXCLUDE_SCRIPTS = ('simple-mpv-webui', 'mpv-torrserver.lua')


def override_conf(path, overrides):
    """只修改临时隔离配置，并保留原 BOM 与换行风格。"""
    raw = path.read_bytes()
    bom = raw.startswith(b'\xef\xbb\xbf')
    text = raw.decode('utf-8-sig')
    newline = '\r\n' if '\r\n' in text else '\n'
    lines = text.splitlines()
    for key, value in overrides.items():
        prefix = key + '='
        replacement = prefix + str(value)
        for index, line in enumerate(lines):
            if line.startswith(prefix):
                lines[index] = replacement
                break
        else:
            lines.append(replacement)
    data = (newline.join(lines) + newline).encode('utf-8')
    path.write_bytes((b'\xef\xbb\xbf' if bom else b'') + data)


def create_config(case_dir, history_overrides=None, bookmark_overrides=None):
    """沿用 isolated-config.py 的白名单复制方式，但只写入允许的 tmp 根目录。"""
    target = case_dir / 'config'
    target.mkdir(parents=True, exist_ok=False)
    source = ROOT / 'portable_config'
    for path in source.iterdir():
        if path.is_file() and path.suffix.lower() in ['.conf', '.json']:
            shutil.copy2(path, target / path.name)
        elif path.is_dir() and path.name in [
                'scripts', 'script-opts', 'script-modules', 'script-assets', 'fonts',
                'icc', 'osc-style', 'vs', 'shaders', 'quality']:
            ignored = ('backup', '__pycache__', *EXCLUDE_SCRIPTS) if path.name == 'scripts' else (
                'backup', '__pycache__')
            shutil.copytree(path, target / path.name, ignore=shutil.ignore_patterns(*ignored))
    (target / 'files').mkdir(exist_ok=True)
    (target / 'cache').mkdir(exist_ok=True)
    assert not (target / 'scripts/simple-mpv-webui').exists()
    assert not (target / 'scripts/mpv-torrserver.lua').exists()
    with (target / 'mpv.conf').open('a', encoding='utf-8', newline='\n') as handle:
        handle.write('\nsave-position-on-quit=no\nsave-watch-history=no\n')
    if history_overrides:
        override_conf(target / 'script-opts/simplehistory.conf', history_overrides)
    if bookmark_overrides:
        override_conf(target / 'script-opts/simplebookmark.conf', bookmark_overrides)
    return target


def copy_media(case_dir, source_key, relative_path):
    """把固定仓库样片复制到本次运行目录，构造真实用户路径。"""
    source = ROOT / SCENARIOS['media'][source_key]
    target = case_dir / 'media' / relative_path
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, target)
    return target


def poll(player, prop, predicate, timeout=8.0):
    """轮询 mpv 属性，返回是否满足及最后观测值。"""
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        try:
            last = player.get(prop)
            if predicate(last):
                return True, last
        except (OSError, RuntimeError, TimeoutError):
            if player.process.poll() is not None:
                break
        time.sleep(0.05)
    return False, last


def verify_window(player, desktop_name, trace, label):
    """确认当前线程在指定隐藏桌面，且存在属于播放器 PID 的窗口。"""
    desktop = win32service.GetThreadDesktop(win32api.GetCurrentThreadId())
    current_name = win32service.GetUserObjectInformation(desktop, 2)
    if current_name != desktop_name:
        raise RuntimeError(f'工作进程桌面不匹配：{current_name} != {desktop_name}')
    deadline = time.monotonic() + 8.0
    while time.monotonic() < deadline:
        # 首个窗口尚未创建时，pywin32 可能把空枚举报为错误码 0。
        try:
            windows = desktop.EnumDesktopWindows()
        except win32api.error as exc:
            if exc.winerror != 0:
                raise
            windows = []
        for window in windows:
            _, window_pid = win32process.GetWindowThreadProcessId(window)
            if window_pid == player.process.pid:
                trace.append(
                    f'window-check\t{label}\tpid={window_pid}\tdesktop={desktop_name}\tmatch=yes')
                return
        if player.process.poll() is not None:
            raise RuntimeError(f'播放器在创建窗口前退出：pid={player.process.pid}')
        time.sleep(0.05)
    raise TimeoutError(f'指定隐藏桌面未找到播放器窗口：pid={player.process.pid}')


def wait_scripts(player):
    """等待历史与书签脚本完成初始化，避免空闲状态丢失按键。"""
    for prop in ('user-data/simplehistory/menu-open', 'user-data/simplebookmark/menu-open'):
        ok, value = poll(player, prop, lambda item: item == 'no', 10.0)
        if not ok:
            raise TimeoutError(f'脚本未完成初始化：{prop}={value!r}')


def launch(case_dir, case_name, instance, config, desktop_name, trace, media=None):
    """在隐藏桌面的工作进程中启动一次真实 mpv，并立即核对窗口归属。"""
    logs = case_dir / 'logs'
    logs.mkdir(parents=True, exist_ok=True)
    Player.__init__.__globals__['OUT'] = logs
    args = [
        '--config-dir=' + str(config),
        '--pause',
        '--no-resume-playback',
        '--ao=null',
        '--gpu-api=d3d11',
        '--gpu-context=d3d11',
        '--hwdec=no',
        '--force-window=immediate',
        '--script-opts-append=webui-disable=yes',
        '--script-opts-append=window_foreground-enabled=no',
        '--no-ytdl',
        '--input-media-keys=no',
        '--focus-on=never',
        '--no-border',
        '--no-fullscreen',
        '--geometry=960x540',
    ]
    if media is not None:
        args.append(str(media))
    player = Player(
        args, f'{case_name}-{instance}', executable=ROOT / 'mpv.exe', cwd=config, desktop=desktop_name)
    try:
        assert player.log.resolve().is_relative_to(logs.resolve()), player.log
        trace.append(f'launch\t{instance}\tpid={player.process.pid}')
        verify_window(player, desktop_name, trace, instance)
        wait_scripts(player)
        if media is not None:
            player.wait_video()
    except BaseException:
        player.close()
        raise
    return player


def close_player(player, trace, label):
    """通过 IPC 正常退出播放器，并确认进程返回码为零。"""
    pid = player.process.pid
    player.close()
    code = player.process.returncode
    trace.append(f'close\t{label}\tpid={pid}\texit={code}')
    if code != 0:
        raise RuntimeError(f'播放器未正常退出：{label} pid={pid} code={code}')


def seek_exact(player, target):
    """在暂停状态下精确跳转并等待目标时间稳定。"""
    reply = player.command('seek', target, 'absolute+exact')
    if reply.get('error') != 'success':
        raise RuntimeError(f'跳转失败：{reply}')
    deadline = time.monotonic() + 8.0
    last = None
    while time.monotonic() < deadline:
        try:
            last = player.get('time-pos')
            seeking = player.get('seeking')
            if last is not None and abs(last - target) < 0.25 and not seeking:
                return last
        except (OSError, RuntimeError, TimeoutError):
            if player.process.poll() is not None:
                break
        time.sleep(0.05)
    raise TimeoutError(f'跳转未到达 {target} 秒，最后位置 {last!r}')


def press_key(player, key):
    """向隐藏桌面里的播放器发送按键。"""
    reply = player.command('keypress', key)
    if reply.get('error') != 'success':
        raise RuntimeError(f'按键失败：{key} {reply}')


def relative_media(value, media_root):
    """把 mpv 路径或日志路径规范为相对本次媒体根目录的 POSIX 路径。"""
    if value is None or isinstance(value, bool) or value in ('', 'idle'):
        return 'idle'
    text = os.fspath(value)
    if text.startswith('\\\\?\\'):
        text = text[4:]
    candidate = Path(text)
    if not candidate.is_absolute():
        candidate = ROOT / candidate
    try:
        return candidate.resolve().relative_to(media_root.resolve()).as_posix()
    except ValueError:
        return text.replace('\\', '/')


def time_token(value):
    """将实测秒数规范为参考输出使用的整秒标记。"""
    if value is None or isinstance(value, bool):
        return 'idle'
    return f'{int(round(float(value)))}s'


def observe_media(player, media_root, expected_path, expected_position, timeout=7.0):
    """等待目标媒体与位置出现，同时保留超时时的实际观测值。"""
    deadline = time.monotonic() + timeout
    last_path = 'idle'
    last_position = None
    while time.monotonic() < deadline:
        try:
            last_path = relative_media(player.get('path'), media_root)
            last_position = player.get('time-pos')
            seeking = player.get('seeking')
            if (last_path == expected_path and last_position is not None and
                    abs(last_position - expected_position) < 0.4 and not seeking):
                return last_path, time_token(last_position)
        except (OSError, RuntimeError, TimeoutError):
            pass
        if player.process.poll() is not None:
            break
        time.sleep(0.05)
    return last_path, time_token(last_position)


def read_log_paths(log_path, media_root):
    """独立解析日志中的路径列，用于核对脚本实际写入的完整路径。"""
    if not log_path.exists():
        return []
    found = []
    for line in log_path.read_text(encoding='utf-8-sig').splitlines():
        if '] ' not in line:
            continue
        body = line.split('] ', 1)[1]
        raw_path = body.split(' | ', 1)[0]
        found.append(relative_media(raw_path, media_root))
    return found


def wait_log_count(log_path, expected, timeout=6.0):
    """等待书签日志落盘到指定条数。"""
    deadline = time.monotonic() + timeout
    last_count = 0
    while time.monotonic() < deadline:
        if log_path.exists():
            last_count = len(log_path.read_text(encoding='utf-8-sig').splitlines())
            if last_count >= expected:
                return last_count
        time.sleep(0.05)
    raise TimeoutError(f'日志条数不足：期望至少 {expected}，实际 {last_count}，文件 {log_path}')


def path_list(paths):
    """参考输出中的路径列表采用稳定 JSON 表示。"""
    return json.dumps(paths, ensure_ascii=False)


def case_resume_special_path(case_dir, name, spec, desktop_name, trace):
    actual = []
    relative_path = spec['relative_path']
    media = copy_media(case_dir, spec['source'], relative_path)
    media_root = case_dir / 'media'
    config = create_config(case_dir, history_overrides=spec.get('history_overrides'))
    history_log = config / 'files/mpvHistory.log'

    player = launch(case_dir, name, 'p1', config, desktop_name, trace, media)
    try:
        seek_exact(player, spec['seek_to'])
    finally:
        close_player(player, trace, name + '-p1')
    saved = read_log_paths(history_log, media_root)
    actual.append(f'history_entries={len(saved)}')
    actual.append('history_path=' + (saved[-1] if saved else 'idle'))

    player = launch(case_dir, name, 'p2', config, desktop_name, trace)
    try:
        resumed_path, resumed_position = observe_media(
            player, media_root, relative_path, spec['seek_to'] - 10.0)
    finally:
        close_player(player, trace, name + '-p2')
    actual.append('resume_path=' + resumed_path)
    actual.append('resume_position=' + resumed_position)
    return actual


def case_history_same_name(case_dir, name, spec, desktop_name, trace):
    actual = []
    media_root = case_dir / 'media'
    config = create_config(case_dir, history_overrides=spec.get('history_overrides'))
    history_log = config / 'files/mpvHistory.log'
    media_files = [
        copy_media(case_dir, source, relative)
        for source, relative in zip(spec['sources'], spec['relative_paths'])
    ]

    for index, (media, position) in enumerate(zip(media_files, spec['seek_positions']), 1):
        label = f'p{index}'
        player = launch(case_dir, name, label, config, desktop_name, trace, media)
        try:
            seek_exact(player, position)
        finally:
            close_player(player, trace, f'{name}-{label}')

    saved = read_log_paths(history_log, media_root)
    actual.append(f'history_entries={len(saved)}')
    actual.append('history_paths=' + path_list(saved))

    player = launch(case_dir, name, 'p3', config, desktop_name, trace)
    try:
        # 场景显式绑定列表键，由测试触发菜单打开
        press_key(player, spec['list_key'])
        opened, _ = poll(player, 'user-data/simplehistory/menu-open', lambda value: value == 'yes', 6.0)
        actual.append('menu_opened=' + ('yes' if opened else 'no'))
        if opened:
            press_key(player, spec['quickselect'])
            selected_path, selected_position = observe_media(
                player, media_root, spec['relative_paths'][0], spec['seek_positions'][0] - 10.0)
        else:
            selected_path, selected_position = 'idle', 'idle'
    finally:
        close_player(player, trace, name + '-p3')
    actual.append('selected_path=' + selected_path)
    actual.append('selected_position=' + selected_position)
    return actual


def case_bookmark_special_path(case_dir, name, spec, desktop_name, trace):
    actual = []
    relative_path = spec['relative_path']
    media = copy_media(case_dir, spec['source'], relative_path)
    media_root = case_dir / 'media'
    config = create_config(case_dir, bookmark_overrides=spec.get('bookmark_overrides'))
    bookmark_log = config / 'files/mpvBookmark.log'
    positions = spec['save_positions']

    player = launch(case_dir, name, 'p1', config, desktop_name, trace, media)
    try:
        seek_exact(player, positions[0])
        press_key(player, spec['save_key'])
        wait_log_count(bookmark_log, 1)
    finally:
        close_player(player, trace, name + '-p1')
    saved = read_log_paths(bookmark_log, media_root)
    actual.append(f'bookmark_entries={len(saved)}')
    actual.append('bookmark_paths=' + path_list(saved))

    player = launch(case_dir, name, 'p2', config, desktop_name, trace)
    first_loaded = False
    try:
        press_key(player, spec['save_key'])
        resumed_path, resumed_position = observe_media(
            player, media_root, relative_path, positions[0] - 1.0)
        actual.append('resume_path=' + resumed_path)
        actual.append('resume_position=' + resumed_position)
        first_loaded = resumed_path == relative_path
        if first_loaded:
            seek_exact(player, positions[1])
            press_key(player, spec['save_key'])
            wait_log_count(bookmark_log, 2)
    finally:
        close_player(player, trace, name + '-p2')

    saved_after = read_log_paths(bookmark_log, media_root)
    actual.append(f'bookmark_entries_after_resave={len(saved_after)}')
    actual.append('bookmark_paths_after_resave=' + path_list(saved_after))

    player = launch(case_dir, name, 'p3', config, desktop_name, trace)
    try:
        press_key(player, spec['save_key'])
        latest_path, latest_position = observe_media(
            player, media_root, relative_path, positions[1] - 1.0)
    finally:
        close_player(player, trace, name + '-p3')
    actual.append('latest_path=' + latest_path)
    actual.append('latest_position=' + latest_position)
    return actual


def case_bookmark_same_name(case_dir, name, spec, desktop_name, trace):
    actual = []
    media_root = case_dir / 'media'
    config = create_config(case_dir, bookmark_overrides=spec.get('bookmark_overrides'))
    bookmark_log = config / 'files/mpvBookmark.log'
    media_files = [
        copy_media(case_dir, source, relative)
        for source, relative in zip(spec['sources'], spec['relative_paths'])
    ]

    for index, (media, position) in enumerate(zip(media_files, spec['save_positions']), 1):
        label = f'p{index}'
        player = launch(case_dir, name, label, config, desktop_name, trace, media)
        try:
            seek_exact(player, position)
            press_key(player, spec['save_key'])
            wait_log_count(bookmark_log, index)
        finally:
            close_player(player, trace, f'{name}-{label}')

    saved = read_log_paths(bookmark_log, media_root)
    actual.append(f'bookmark_entries={len(saved)}')
    actual.append('bookmark_paths=' + path_list(saved))

    player = launch(case_dir, name, 'p3', config, desktop_name, trace)
    try:
        # 场景显式绑定列表键，由测试触发菜单打开
        press_key(player, spec['list_key'])
        opened, _ = poll(player, 'user-data/simplebookmark/menu-open', lambda value: value == 'yes', 6.0)
        actual.append('menu_opened=' + ('yes' if opened else 'no'))
        if opened:
            press_key(player, spec['quickselect'])
            selected_path, selected_position = observe_media(
                player, media_root, spec['relative_paths'][0], spec['save_positions'][0] - 1.0)
        else:
            selected_path, selected_position = 'idle', 'idle'
    finally:
        close_player(player, trace, name + '-p3')
    actual.append('selected_path=' + selected_path)
    actual.append('selected_position=' + selected_position)
    return actual


def case_bookmark_busy(case_dir, name, spec, desktop_name, trace):
    """用真实读句柄模拟预览程序暂时禁止替换书签文件。"""
    import win32file
    config = create_config(case_dir, bookmark_overrides=spec['bookmark_overrides'])
    log = config / 'files/mpvBookmark.log'
    media = copy_media(case_dir, spec['source'], spec['relative_path'])
    player = launch(case_dir, name, 'p1', config, desktop_name, trace, media)
    mode = spec['lock']
    try:
        seek_exact(player, 5)
        press_key(player, spec['save_key'])
        wait_log_count(log, 1)
        original = log.read_bytes()
        assert b'time=5 ' in original
        seek_exact(player, 15)
        handle = win32file.CreateFile(str(log), win32con.GENERIC_READ,
            win32con.FILE_SHARE_READ | win32con.FILE_SHARE_WRITE, None,
            win32con.OPEN_EXISTING, 0, None)
        try:
            press_key(player, spec['save_key'])
            deadline = time.monotonic() + 4
            while not list(log.parent.glob(log.name + '.tmp-*')):
                if '书签保存失败' in player.log.read_text(encoding='utf-8', errors='replace'):
                    break
                if time.monotonic() > deadline:
                    raise TimeoutError('没有收到书签保存请求')
                time.sleep(.002)
            if mode == 'concurrent':
                with log.open('ab') as out:
                    out.write(original.replace(b'time=5 ', b'time=9 '))
                original = log.read_bytes()
            if mode != 'brief':
                while '书签保存失败' not in player.log.read_text(encoding='utf-8', errors='replace'):
                    if time.monotonic() > deadline:
                        raise TimeoutError('占用期间没有报告保存失败')
                    time.sleep(.01)
                assert log.read_bytes() == original
        finally:
            handle.Close()
        if mode != 'brief':
            press_key(player, spec['save_key'])
        wait_log_count(log, len(original.splitlines()) + 1, timeout=3)
        saved = log.read_bytes()
        assert saved.startswith(original) and saved.count(b'time=15 ') == 1
        assert not list(log.parent.glob(log.name + '.tmp-*'))
    finally:
        close_player(player, trace, name + '-p1')
    failures = [line for line in player.log.read_text(encoding='utf-8').splitlines()
                if '[e][simplebookmark]' in line]
    if mode == 'brief':
        assert not failures, failures
    else:
        assert len(failures) == 1 and '书签保存失败' in failures[0], failures
        if mode == 'concurrent':
            assert '其他程序修改' in failures[0], failures
    return [f'lock={mode}', f'preserved={len(original.splitlines())}',
            f'entries={len(saved.splitlines())}', f'errors={len(failures)}']


CASE_RUNNERS = {
    'bookmark_busy': case_bookmark_busy,
    'resume_special_path': case_resume_special_path,
    'history_same_name': case_history_same_name,
    'bookmark_special_path': case_bookmark_special_path,
    'bookmark_same_name': case_bookmark_same_name,
}


def run_worker(case_dir, name, desktop_name):
    """在指定隐藏桌面的工作进程中串行执行一个场景。"""
    spec = SCENARIOS['cases'][name]
    trace = []
    actual = []
    error = None
    try:
        actual = CASE_RUNNERS[spec['kind']](case_dir, name, spec, desktop_name, trace)
    except BaseException as exc:
        error = traceback.format_exc()
        actual.append('error=' + type(exc).__name__)
    (case_dir / 'actual.txt').write_text(
        '\n'.join(actual) + ('\n' if actual else ''), encoding='utf-8', newline='\n')
    (case_dir / 'harness.log').write_text(
        '\n'.join(trace) + ('\n' if trace else ''), encoding='utf-8', newline='\n')
    if error is not None:
        (case_dir / 'error.txt').write_text(error, encoding='utf-8', newline='\n')
        return 1
    return 0


def wait_worker(process, pid):
    """等待单个工作进程结束；仅在最坏超时情况下清理本测试进程树。"""
    result = win32event.WaitForSingleObject(process, 120000)
    if result != 0:
        subprocess.run(
            ['taskkill', '/PID', str(pid), '/T', '/F'],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
        win32event.WaitForSingleObject(process, 5000)
        return None
    return win32process.GetExitCodeProcess(process)


def run_parent(work_root, names):
    """串行创建独立隐藏桌面，每完成一例后再创建下一例。"""
    work_root.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime('%Y%m%d-%H%M%S')
    run_root = work_root / f'run-{stamp}-{uuid.uuid4().hex[:8]}'
    run_root.mkdir(parents=True, exist_ok=False)
    print(run_root, flush=True)
    results = []
    for name in names:
        case_dir = run_root / name
        case_dir.mkdir(parents=True, exist_ok=False)
        desktop_name = 'VantaResume_' + uuid.uuid4().hex
        desktop = win32service.CreateDesktop(
            desktop_name, 0, win32con.GENERIC_ALL, None)
        process = None
        worker_pid = None
        try:
            startup = win32process.STARTUPINFO()
            startup.lpDesktop = desktop_name
            startup.dwFlags |= win32process.STARTF_USESHOWWINDOW
            startup.wShowWindow = win32con.SW_HIDE
            args = [
                sys.executable, '-B', '-X', 'utf8', str(Path(__file__).resolve()),
                '--worker', str(case_dir), name, desktop_name,
            ]
            process, thread, worker_pid, _ = win32process.CreateProcess(
                None, subprocess.list2cmdline(args), None, None, False,
                win32con.CREATE_NO_WINDOW, None, str(run_root), startup)
            thread.Close()
            exit_code = wait_worker(process, worker_pid)
        finally:
            if process is not None:
                process.Close()
            if desktop is not None:
                desktop.CloseDesktop()
                # PyHDESK 析构可能再次关闭旧句柄，先释放对象避免新桌面复用同值句柄后被误关。
                desktop = None

        expected_path = HERE / 'ref' / f'{name}.txt'
        expected = expected_path.read_text(encoding='utf-8').splitlines()
        actual_path = case_dir / 'actual.txt'
        actual = actual_path.read_text(encoding='utf-8').splitlines() if actual_path.exists() else []
        passed = exit_code == 0 and actual == expected
        if not passed:
            diff = '\n'.join(difflib.unified_diff(
                expected, actual, fromfile='ref/' + expected_path.name,
                tofile=name + '/actual.txt', lineterm='')) + '\n'
            (case_dir / 'diff.txt').write_text(diff, encoding='utf-8', newline='\n')
        results.append({
            'name': name,
            'status': 'PASS' if passed else 'FAIL',
            'exit_code': exit_code,
            'desktop': desktop_name,
            'actual': str(actual_path.relative_to(ROOT)),
            'reference': str(expected_path.relative_to(ROOT)),
        })
        print(f'{name}: {"PASS" if passed else "FAIL"} exit={exit_code}', flush=True)

    summary = {
        'root': str(run_root),
        'cases': results,
        'passed': sum(item['status'] == 'PASS' for item in results),
        'failed': sum(item['status'] == 'FAIL' for item in results),
    }
    (run_root / 'summary.json').write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + '\n', encoding='utf-8', newline='\n')
    (run_root / 'summary.txt').write_text(
        ''.join(f"{item['name']}\t{item['status']}\n" for item in results),
        encoding='utf-8', newline='\n')
    return 0 if summary['failed'] == 0 else 1


def main():
    if len(sys.argv) == 5 and sys.argv[1] == '--worker':
        case_dir, name, desktop_name = Path(sys.argv[2]), sys.argv[3], sys.argv[4]
        output = case_dir / 'worker.out'
        with output.open('w', encoding='utf-8', newline='\n') as stream:
            sys.stdout = stream
            sys.stderr = stream
            raise SystemExit(run_worker(case_dir, name, desktop_name))
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cases', nargs='+', choices=list(SCENARIOS['cases']))
    args = parser.parse_args()
    names = args.cases or list(SCENARIOS['cases'])
    raise SystemExit(run_parent(WORK_ROOT, names))


if __name__ == '__main__':
    main()
