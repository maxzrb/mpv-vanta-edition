"""对照目录创建、首次播放历史、书签和路径复制的固定参考。"""
import json
from pathlib import Path
import runpy
import shutil
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
OUT = ROOT / 'tmp/modernization/first-run-files-fate'
SAMPLE = json.loads((FATE / 'samples/first-run-files.json').read_text(encoding='utf-8'))
BASE = runpy.run_path(str(ROOT / 'tools/test-base-webui-fate.py'))
Player = runpy.run_path(str(ROOT / 'tools/validate-modernization.py'))['Player']


def literal(value):
    return "'" + ''.join(f'\\{byte:03d}' for byte in str(value).encode('utf-8')) + "'"


def directory_test(work):
    path = str(work / SAMPLE['directory']) + '/'
    prefix = 'local m=dofile(' + literal(ROOT / 'portable_config/script-modules/safe-file.lua') + ');'
    command = [str(ROOT / 'luajit.exe'), '-e']
    mkdir = 'assert(m.ensure_directory(' + literal(path) + '))'
    gate = work / 'start.txt'
    gate_code = ('local ffi=require("ffi"); for i=1,4000 do local f=io.open(' + literal(gate) +
                 ',"rb"); if f then f:close(); break end; ffi.C.Sleep(2) end;')
    workers = []
    try:
        for _ in range(SAMPLE['workers']):
            workers.append(subprocess.Popen([*command, prefix + gate_code + mkdir],
                                            stderr=subprocess.PIPE))
        assert not Path(path).exists()
        gate.write_text('go\n', encoding='utf-8')
        for worker in workers:
            _, error = worker.communicate(timeout=15)
            assert worker.returncode == 0, error.decode('utf-8', errors='replace')
    finally:
        for worker in workers:
            if worker.poll() is None:
                worker.kill()
                worker.wait()
    marker = Path(path) / 'keep.txt'
    marker.write_text('preserved\n', encoding='utf-8')
    subprocess.run([*command, prefix + mkdir], check=True, timeout=10)
    assert marker.read_text(encoding='utf-8') == 'preserved\n'
    occupied = work / SAMPLE['file_collision']
    occupied.write_text('keep file\n', encoding='utf-8')
    for target in (occupied, occupied / 'child'):
        code = 'local ok,err=m.ensure_directory(' + literal(target) + '); assert(not ok and err)'
        subprocess.run([*command, prefix + code], check=True, timeout=10)
    assert occupied.read_text(encoding='utf-8') == 'keep file\n'
    return ['mkdir concurrent nested create PASS',
            'mkdir existing directory preserved PASS', 'mkdir occupied path rejected PASS']


def wait_entry(path, media):
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        if path.is_file():
            text = path.read_text(encoding='utf-8')
            if media.as_posix() in text.replace('\\', '/'):
                return text
        time.sleep(.05)
    raise AssertionError((path, media))


def playback(stage, cwd, env, media, phase):
    files = stage / 'portable_config/files'
    clip = cwd / f'{phase}-clipboard.txt'
    # 仍走正常复制绑定和日志写入，测试剪贴板输出单独落到临时文件。
    clip_path = str(clip).replace("'", "''")
    clipboard_sink = ('powershell -NoProfile -NonInteractive -Command '
                      f'"$f=[IO.File]::Create(\'{clip_path}\'); '
                      '[Console]::OpenStandardInput().CopyTo($f); $f.Dispose()"')
    player = Player(['--vo=null', '--ao=null', '--pause=yes', '--force-window=no',
                     '--script-opts-append=webui-disable=yes',
                     '--script-opts-append=smartcopypaste_II-windows_copy=' + clipboard_sink, str(media)],
                    f'first-run-files-{cwd.parent.name}-{phase}', executable=stage / 'mpv.exe',
                    cwd=cwd, env=env)
    logs = {key: files / filename for key, filename in SAMPLE['state_files'].items()}
    try:
        player.wait_video()
        wait_entry(logs['history'], media)
        for binding in ('simplebookmark/bookmark-save', 'smartcopypaste_II/copy-specific'):
            result = player.command('script-binding', binding)
            assert result['error'] == 'success', result
        wait_entry(logs['bookmark'], media)
        assert 'clip=copy' in wait_entry(logs['path-copy'], media)
        assert clip.read_text(encoding='utf-8').strip().replace('\\', '/') == media.as_posix()
    finally:
        player.close()
        shutil.copy2(player.log, cwd.parent / f'{phase}.log')
    lines = player.log.read_text(encoding='utf-8', errors='replace').splitlines()
    errors = [line for line in lines if 'DirectoryExist' in line or
              (any(f'[{s}]' in line for s in ('simplehistory', 'simplebookmark', 'smartcopypaste_II'))
               and ('[e]' in line or '[f]' in line))]
    assert not errors, errors
    return [f'{phase} history bookmark path-copy PASS', f'{phase} directory errors 0']


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    work, stage, cwd, _ = BASE['stage_base']('files-')
    assert not (stage / 'portable_config/files').exists(), '首次启动前应没有 files 目录'
    lines = directory_test(work)
    env = BASE['clean_environment'](work)
    cold, warm = (cwd / name for name in SAMPLE['media'])
    subprocess.run([str(stage / 'runtimes/ffmpeg/ffmpeg.exe'), '-hide_banner', '-loglevel', 'error',
                    '-f', 'lavfi', '-i', SAMPLE['video'], '-frames:v', str(SAMPLE['frames']),
                    '-c:v', 'libx264', '-threads:v', '2', '-pix_fmt', 'yuv420p', str(cold)],
                   check=True, cwd=cwd, env=env, timeout=30)
    shutil.copy2(cold, warm)
    lines.extend(playback(stage, cwd, env, cold, 'cold'))
    lines.extend(playback(stage, cwd, env, warm, 'warm'))
    for filename in SAMPLE['state_files'].values():
        wait_entry(stage / 'portable_config/files' / filename, cold)
    actual = '\n'.join(lines) + '\n'
    (OUT / 'actual.txt').write_text(actual, encoding='utf-8', newline='\n')
    assert actual == (FATE / 'ref/first-run-files').read_text(encoding='utf-8'), actual
    print(actual, end='')
    print(f'日志目录 {work}')


if __name__ == '__main__':
    main()
