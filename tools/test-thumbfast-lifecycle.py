"""验证真实缩略图子进程在退出、快速退出及停止重开后正确回收。"""
import ctypes
from ctypes import wintypes as w
import json
from pathlib import Path
import runpy
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'tmp/thumbfast-lifecycle'
OUT.mkdir(parents=True, exist_ok=True)
MEDIA = OUT / 'fixture.mp4'
if not MEDIA.exists():
    subprocess.run([str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-hide_banner', '-loglevel', 'error', '-y',
                    '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=24', '-t', '8',
                    '-c:v', 'libx264', '-preset', 'ultrafast', str(MEDIA)], check=True)
Player = runpy.run_path(str(ROOT / 'tools/validate-modernization.py'))['Player']


class Entry(ctypes.Structure):
    _fields_ = [('size', w.DWORD), ('usage', w.DWORD), ('pid', w.DWORD),
                ('heap', ctypes.c_size_t), ('module', w.DWORD), ('threads', w.DWORD),
                ('parent', w.DWORD), ('priority', w.LONG), ('flags', w.DWORD), ('exe', w.WCHAR * 260)]


kernel = ctypes.WinDLL('kernel32', use_last_error=True)
kernel.CreateToolhelp32Snapshot.argtypes = [w.DWORD, w.DWORD]
kernel.CreateToolhelp32Snapshot.restype = w.HANDLE
kernel.Process32FirstW.argtypes = [w.HANDLE, ctypes.POINTER(Entry)]
kernel.Process32NextW.argtypes = [w.HANDLE, ctypes.POINTER(Entry)]
kernel.CloseHandle.argtypes = [w.HANDLE]


def children(pid):
    snapshot = kernel.CreateToolhelp32Snapshot(2, 0)
    assert snapshot != ctypes.c_void_p(-1).value
    entry = Entry()
    entry.size = ctypes.sizeof(entry)
    result = []
    try:
        more = kernel.Process32FirstW(snapshot, ctypes.byref(entry))
        while more:
            if entry.parent == pid and entry.exe.lower() == 'mpv.exe':
                result.append(entry.pid)
            more = kernel.Process32NextW(snapshot, ctypes.byref(entry))
    finally:
        kernel.CloseHandle(snapshot)
    return result


rows = []
for direct_io, name, delay in [(direct, name, delay) for direct in [False, True]
                              for name, delay in [('normal', 1), ('immediate', 0), ('stop-reopen', .1)]]:
    player = Player(['--no-config', '--script=' + str(ROOT / 'portable_config/scripts/thumbfast.lua'),
                     '--script-opts=thumbfast-direct_io=' + ('yes' if direct_io else 'no'),
                     '--vo=gpu-next', '--gpu-api=d3d11', '--geometry=320x180',
                     '--window-minimized=yes', '--pause=yes', str(MEDIA)],
                    'thumbfast-lifecycle-' + name + ('-native' if direct_io else '-pipe'))
    created = []
    try:
        player.wait_video()
        time.sleep(.2)
        player.command('script-message-to', 'thumbfast', 'thumb', '2', '10', '10')
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline:
            created = children(player.process.pid)
            if created:
                break
            time.sleep(.02)
        assert created, '缩略图子进程没有启动'
        if name == 'stop-reopen':
            player.command('stop')
            player.command('loadfile', str(MEDIA))
            player.wait_video()
            player.command('script-message-to', 'thumbfast', 'thumb', '3', '10', '10')
            time.sleep(.2)
            created = sorted(set(created + children(player.process.pid)))
        time.sleep(delay)
    finally:
        player.close()
    deadline = time.monotonic() + 3
    while children(player.process.pid) and time.monotonic() < deadline:
        time.sleep(.05)
    remaining = children(player.process.pid)
    rows.append(dict(case=name, direct_io=direct_io, children=created, remaining=remaining))
    # 只清理本测试启动的播放器的直接子进程，失败后也不影响用户其他实例。
    for pid in remaining:
        subprocess.run(['taskkill', '/PID', str(pid), '/F'], capture_output=True)
    assert not remaining, rows[-1]
(OUT / 'result.json').write_text(json.dumps(rows, indent=2) + '\n', encoding='utf-8')
print('PASS 普通管道／原生写入 × 正常退出／刚生成缩略图退出／停止重开：六组均无子进程残留')


def wait_for_preview(player, target, position, previous=None):
    # 真实 BGRA 文件写入后才算启动，重开时还必须交付新位置的画面。
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        reply = player.command('script-message-to', 'thumbfast', 'thumb', str(position), '10', '10')
        assert reply['error'] == 'success', reply
        try:
            frame = target.read_bytes()
        except (FileNotFoundError, PermissionError) as error:
            # Windows 的短暂共享冲突可随本次读句柄释放而消失。
            if isinstance(error, PermissionError) and error.winerror not in (5, 32):
                raise
            frame = None
        if frame and frame != previous and len(children(player.process.pid)) == 1:
            return frame
        time.sleep(.05)
    raise AssertionError(('未收到新缩略图', position, target.exists(), len(children(player.process.pid))))


def toggle_track():
    sample = json.loads((ROOT / 'tools/fate/samples/thumbfast-track.json').read_text(encoding='utf-8'))
    # 音轨始终保留，撤销视频轨不会结束当前文件，不会借用 end-file 清理。
    media = OUT / 'with-audio.mkv'
    subprocess.run([str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-nostdin', '-v', 'error', '-y',
                    '-f', 'lavfi', '-i', sample['video'], '-f', 'lavfi', '-i', sample['audio'],
                    '-t', str(sample['seconds']), '-c:v', 'libx264', '-preset', 'ultrafast',
                    '-c:a', 'pcm_s16le', str(media)], cwd=OUT, timeout=30, check=True)
    lines = []
    for mode in ('pipe', 'native'):
        prefix = OUT / ('preview-' + mode)
        bound = sample['max_width'][mode]
        opts = 'thumbfast-direct_io=' + ('yes' if mode == 'native' else 'no')
        player = Player(['--no-config', '--script=' + str(ROOT / 'portable_config/scripts/thumbfast.lua'),
                         '--script-opts=' + opts, '--script-opts-append=thumbfast-thumbnail=' + str(prefix),
                         f'--script-opts-append=thumbfast-max_width={bound}',
                         '--vo=gpu-next', '--gpu-api=d3d11', '--ao=null', '--pause=yes', '--geometry=320x180',
                         '--window-minimized=yes', str(media)], 'thumbfast-track-' + mode, cwd=OUT)
        pid = player.process.pid
        target = Path(f'{prefix}{pid}.bgra')
        files = [target.with_suffix(suffix) for suffix in ('', '.tmp', '.next', '.bgra')]

        def cached_files():
            return sum(path.exists() for path in files)

        try:
            player.wait_video()
            track = player.get('vid')
            before = wait_for_preview(player, target, sample['preview'][0])
            # 320×180 方形像素样本按宽度缩放，逐行 BGRA 不附加对齐字节。
            width = int(bound * (player.get('display-hidpi-scale') or 1) + .5)
            height = (width * 9 + 8) // 16
            assert len(before) == width * height * 4, (mode, width, height, len(before))
            child = children(pid)
            for mark in sample['preview'][1:]:
                previous = before
                before = wait_for_preview(player, target, mark, previous)
                assert len(previous) == len(before) and children(pid) == child
            assert player.command('set_property', 'vid', 'no')['error'] == 'success'
            deadline = time.monotonic() + 3
            while time.monotonic() < deadline and (player.get('video-params') or children(pid) or cached_files()):
                time.sleep(.02)
            assert not player.get('video-params') and player.get('aid') and not player.get('idle-active')
            workers, cached = len(children(pid)), cached_files()
            assert player.command('set_property', 'vid', track)['error'] == 'success'
            player.wait_video()
            after = wait_for_preview(player, target, sample['resume'], before)
            assert len(before) == len(after) and before != after
        finally:
            player.close()
        deadline = time.monotonic() + 3
        while children(pid) and time.monotonic() < deadline:
            time.sleep(.02)
        assert not children(pid) and not cached_files()
        log = player.log.read_text(encoding='utf-8', errors='replace')
        assert 'Lua error:' not in log and 'Script evaluation failed' not in log, player.log
        lines.append(f"{mode} preview={len(sample['preview'])} size=exact worker={len(child)} "
                     f"audio-only workers={workers} cached={cached} resume=new exit=0")
        print(lines[-1], flush=True)
    (OUT / 'track.txt').write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
    assert lines == (ROOT / 'tools/fate/ref/thumbfast-track').read_text(encoding='utf-8').splitlines(), lines


toggle_track()
