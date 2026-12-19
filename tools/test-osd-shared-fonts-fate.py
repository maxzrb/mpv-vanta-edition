"""固定画面、字体和 OSD 事件，通过真实 mpv 的软件截图验证共享字体生命周期。"""
import argparse
import difflib
import hashlib
import json
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
OUT = ROOT / 'tmp/modernization/osd-shared-fonts-fate'
NAME = 'osd-shared-fonts'
Player = runpy.run_path(str(ROOT / 'tools/validate-modernization.py'))['Player']


def command(player, *args):
    response = player.command(*args)
    assert response['error'] == 'success', (args, response)
    return response.get('data')


def frame_digest(player, path, mode):
    command(player, 'screenshot-to-file', str(path), mode)
    pixels = subprocess.check_output([
        str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-nostdin', '-v', 'error', '-i', str(path),
        '-frames:v', '1', '-pix_fmt', 'rgb24', '-f', 'rawvideo', 'pipe:1',
    ], timeout=15)
    assert len(pixels) == 640 * 360 * 3, len(pixels)
    return hashlib.sha256(pixels).hexdigest()


def trial(executable, sample, folder):
    primary, alternate = folder / 'fonts-primary', folder / 'fonts-alternate'
    bundled = ROOT / 'portable_config/fonts/osd'
    primary.mkdir()
    alternate.mkdir()
    for name in sample['primary_fonts']:
        shutil.copyfile(bundled / name, primary / name)
    shutil.copyfile(bundled / sample['alternate_font'], alternate / sample['alternate_font'])
    subtitle = folder / 'sample.srt'
    subtitle.write_text('1\n00:00:00,000 --> 00:00:02,000\n' + sample['subtitle'] + '\n',
                        encoding='utf-8', newline='\n')
    options = [
        '--no-config', '--load-scripts=no', '--osc=no', '--osd-level=0',
        '--vo=null', '--no-audio', '--pause=yes', '--hwdec=no', '--screenshot-sw=yes',
        '--osd-font-provider=none', '--osd-font=' + sample['font'],
        '--osd-fonts-dir=' + str(primary), '--sub-font-provider=none',
        '--sub-font=' + sample['font'], '--sub-fonts-dir=' + str(primary),
        '--sub-file=' + str(subtitle), 'av://lavfi:' + sample['background'],
    ]
    Player.__init__.__globals__['OUT'] = folder
    player = Player(options, NAME, executable=executable)
    frames = {}

    def capture(name, mode='osd'):
        frames[name] = frame_digest(player, folder / (name + '.png'), mode)

    def show(name):
        layer = sample['layers'][name]
        bounds = command(player, 'osd-overlay', layer['id'], 'ass-events', layer['event'],
                         *layer['resolution'], layer['z'], False, True)
        assert bounds['x0'] < bounds['x1'] and bounds['y0'] < bounds['y1'], (name, bounds)

    def remove(name):
        command(player, 'osd-overlay', sample['layers'][name]['id'], 'none', '')

    try:
        player.wait_video()
        assert player.get('sid') == 1
        capture('empty')
        capture('subtitle', 'subtitles')
        show('text')
        show('icons')
        capture('both')
        remove('text')
        capture('icons')
        command(player, 'set_property', 'options/osd-fonts-dir', str(alternate))
        show('alternate')
        capture('alternate')
        remove('alternate')
        show('alternate')
        capture('alternate-recreated')
        remove('alternate')
        command(player, 'set_property', 'options/osd-fonts-dir', str(primary))
        show('text')
        capture('both-restored')
        remove('icons')
        capture('text')
        remove('text')
        capture('empty-restored')
        capture('subtitle-restored', 'subtitles')
    finally:
        player.close()

    assert len({frames[name] for name in ('empty', 'subtitle', 'both', 'icons', 'alternate', 'text')}) == 6
    log = player.log.read_text(encoding='utf-8')
    assert 'Failed to find any fallback with glyph' not in log, player.log
    osd_loads = [line for line in log.splitlines() if '[osd/libass] Loading font file' in line]
    return '\n'.join([
        *(f'{name} rgb24 {digest}' for name, digest in frames.items()),
        f'primary font files loaded {sum("fonts-primary" in line for line in osd_loads)}',
        f'alternate font files loaded {sum("fonts-alternate" in line for line in osd_loads)}',
    ]) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=lambda path: Path(path).resolve(), default=ROOT / 'mpv.exe')
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    sample = json.loads((FATE / 'samples' / (NAME + '.json')).read_text(encoding='utf-8'))
    folder = Path(tempfile.mkdtemp(prefix='run-', dir=OUT))
    actual = trial(args.mpv, sample, folder)
    (OUT / 'actual.txt').write_text(actual, encoding='utf-8', newline='\n')
    reference = (FATE / 'ref' / NAME).read_text(encoding='utf-8')
    if actual != reference:
        raise SystemExit(''.join(difflib.unified_diff(reference.splitlines(keepends=True),
                                                    actual.splitlines(keepends=True),
                                                    fromfile='ref', tofile='actual')))
    print(actual, end='')


if __name__ == '__main__':
    main()
