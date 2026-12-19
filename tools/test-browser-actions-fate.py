"""真实文件浏览器按键与固定 UTF-8 播放列表参考。"""
from pathlib import Path
import json
import runpy
import shutil
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate/finish/browser'
Player = runpy.run_path(str(ROOT / 'tools/validate-modernization.py'))['Player']


def wait_for(read, expected):
    deadline = time.monotonic() + 6
    while time.monotonic() < deadline:
        actual = read()
        if actual == expected:
            return
        time.sleep(.03)
    raise AssertionError((actual, expected))


def main():
    work = Path(tempfile.mkdtemp(dir=ROOT / 'tmp', prefix='browser-'))
    src = ROOT / 'portable_config'
    for part in ['script-opts', 'script-modules', 'scripts/file-browser']:
        shutil.copytree(src / part, work / part, ignore=shutil.ignore_patterns('backup'))
    folder = work / '本地 [选集]'
    folder.mkdir()
    for name in json.loads((FATE / 'samples/selection.json').read_text(encoding='utf-8')):
        shutil.copyfile(ROOT / 'tools/fate/feature-port/video/samples/sample.mkv', folder / name)
    playlist = folder / '.ordered-chapters.m3u'
    ref = (FATE / 'ref/selection.m3u').read_bytes()
    player = Player(['--no-config', '--config-dir=' + str(work), '--load-scripts=no',
                     '--script=' + str(work / 'scripts/file-browser'), '--vo=gpu-next', '--ao=null',
                     '--pause', '--focus-on=never', str(next(folder.glob('*.mkv')))],
                    str(work / 'file-browser'), cwd=work)
    try:
        player.wait_video()
        player.command('script-message-to', 'file_browser', 'browse-directory', folder.as_posix() + '/')
        wait_for(lambda: player.get('user-data/file_browser/open'), True)
        wait_for(lambda: player.get('user-data/file_browser/count'), 2)
        player.command('keypress', 'Ctrl+a')
        player.command('keypress', 'INS')
        wait_for(lambda: playlist.read_bytes() if playlist.exists() else None, ref)
        wait_for(lambda: player.get('user-data/file_browser/count'), 3)
        player.command('keypress', 'Ctrl+INS')
        wait_for(lambda: player.get('user-data/mpv/console/open'), True)
        player.command('keypress', 'ESC')
        wait_for(lambda: player.get('user-data/file_browser/open'), True)
        assert playlist.read_bytes() == ref
        playlist.write_bytes(b'old\n')
        player.command('keypress', 'Ctrl+a')
        player.command('keypress', 'INS')
        wait_for(lambda: player.get('user-data/mpv/console/open'), True)
        player.command('keypress', 'DOWN')
        player.command('keypress', 'ENTER')
        wait_for(playlist.read_bytes, ref)
    finally:
        player.close()
        print(work)
    assert 'Lua error:' not in player.log.read_text(encoding='utf-8')
    print('PASS UTF-8 playlist, multi-selection, cancel and confirmed replacement')


if __name__ == '__main__':
    main()
