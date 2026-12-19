"""比较胶囊格式标签及真实 mpv 统计页的软解文字。"""
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
OUT = ROOT / 'tmp/modernization/video-codecs-fate'


def run(*args):
    return subprocess.run(args, cwd=OUT, check=True, stdout=subprocess.PIPE,
                          encoding='utf-8', timeout=30).stdout


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    actual = run(ROOT / 'luajit.exe', FATE / 'samples/video-codecs.lua',
                 ROOT / 'portable_config/script-modules/media-format-info.lua',
                 ROOT / 'portable_config/script-modules/render-precision.lua')
    for encoder, options in [('mpeg4', []), ('libaom-av1', ['-cpu-used', '8'])]:
        clip = encoder + '.mkv'
        run(ROOT / 'runtimes/ffmpeg/ffmpeg.exe', '-v', 'error', '-y', '-f', 'lavfi',
            '-i', 'testsrc2=size=160x96:rate=24:duration=1', '-c:v', encoder, *options, clip)
        output = run(ROOT / 'mpv.com', '--no-config', '--no-load-stats-overlay',
                     '--script=' + str(ROOT / 'portable_config/scripts/stats.lua'),
                     '--vo=null', '--hwdec=no', '--term-osd=force',
                     '--script-opts=stats-ass_formatting=no,stats-term_clip=no,'
                     'stats-no_ass_b0=,stats-no_ass_b1=,stats-redraw_delay=0.1',
                     '--input-commands=script-binding stats/display-stats-toggle', clip)
        lines = {line for line in output.splitlines() if '解码方式:' in line}
        assert len(lines) == 1 and '[libdav1d]' not in next(iter(lines)), output
        actual += encoder + ' ' + lines.pop().split('解码方式:')[-1].strip() + '\n'
    (OUT / 'actual.txt').write_text(actual, encoding='utf-8', newline='\n')
    reference = (FATE / 'ref/video-codecs').read_text(encoding='utf-8')
    if actual != reference:
        raise SystemExit({'actual': actual, 'reference': reference})
    print(actual, end='')


if __name__ == '__main__':
    main()
