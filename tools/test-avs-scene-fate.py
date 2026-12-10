"""准备 FFmpeg FATE 的固定样本并验证 mpv 实际启用新增组件。"""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
OUT = ROOT / 'tmp/modernization/avs-scene-fate'
SAMPLE = json.loads((FATE / 'samples/avs-scene.json').read_text(encoding='utf-8'))


def run(args, name):
    result = subprocess.run([str(arg) for arg in args], cwd=OUT, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=180)
    text = result.stdout.decode('utf-8', errors='replace')
    (OUT / (name + '.log')).write_text(text, encoding='utf-8')
    assert result.returncode == 0, (name, result.returncode, text[-4000:])
    return text


def sample_file(case, directory):
    path = directory / case['file']
    if not path.is_file():
        with urlopen(case['source'], timeout=120) as response:
            data = response.read()
        assert hashlib.sha256(data).hexdigest() == case['sha256'], path
        path.write_bytes(data)
    assert hashlib.sha256(path.read_bytes()).hexdigest() == case['sha256'], path
    return path


def decoder(mpv, case, path):
    mpv_format = case['pixel_format'].removesuffix('le')
    log = run([mpv, '--no-config', '--untimed', '--no-audio', '--hwdec=no', '--vo=null',
               '--vd=lavc:' + case['decoder'], '--vd-lavc-threads=2', '--msg-level=vd=v',
               '--frames=8', path], 'mpv-' + case['id'])
    assert 'Opening decoder ' + case['decoder'] in log, log
    assert f"VO: [null] {case['size']} {mpv_format}" in log, log
    return f"{case['id']} {case['decoder']} {case['size']} {case['pixel_format']} PASS"


def filter_registered(mpv):
    log = run([mpv, '--no-config', '--load-scripts=no', '--vf=lavfi=help'],
              'mpv-libplacebo-scene-help')
    assert any(line.strip().startswith('libplacebo_scene ')
               for line in log.splitlines()), log
    return 'mpv libplacebo_scene registered'



def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=lambda p: Path(p).resolve())
    parser.add_argument('--samples-dir', default=OUT / 'samples', type=lambda p: Path(p).resolve())
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    args.samples_dir.mkdir(parents=True, exist_ok=True)
    paths = [sample_file(case, args.samples_dir) for case in SAMPLE['decoders']]
    shutil.copyfile(FATE / 'samples/avs-scene-layout.json', args.samples_dir / 'avs-scene-layout.json')
    if args.mpv is None:
        return
    lines = [decoder(args.mpv, case, path) for case, path in zip(SAMPLE['decoders'], paths)]
    lines.append(filter_registered(args.mpv))
    actual = '\n'.join(lines) + '\n'
    (OUT / 'actual.txt').write_text(actual, encoding='utf-8', newline='\n')
    reference = (FATE / 'ref/avs-scene').read_text(encoding='utf-8')
    assert actual == reference, (actual, reference)
    print(actual, end='')


if __name__ == '__main__':
    main()
