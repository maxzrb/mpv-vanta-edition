"""验证完整 FFmpeg Shared 包、PATH 隔离和 mpv 动态核心解码。"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import shutil
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SAMPLES = ROOT / 'tools/fate/samples'
REFERENCE = ROOT / 'tools/fate/ref/ffmpeg-runtime'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, required=True)
    args = parser.parse_args()
    root = args.root.resolve(strict=True)
    runtime = root / 'runtimes/ffmpeg'
    work = ROOT / 'tmp/modernization/ffmpeg-runtime-fate'
    work.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix='独立目录 ', dir=work))
    env = os.environ.copy()
    system = Path(env['SYSTEMROOT'])
    trap = work / 'path-trap'
    trap.mkdir(exist_ok=True)
    for name in ('ffmpeg.exe', 'ffprobe.exe', 'ffplay.exe'):
        (trap / name).write_bytes(b'invalid PATH decoy')
    env['PATH'] = os.pathsep.join((str(trap), str(system / 'System32'), str(system)))
    sample = json.loads((SAMPLES / 'ffmpeg-runtime.json').read_text(encoding='utf-8'))
    clip = work / 'runtime-sample.mkv'
    subprocess.run([str(runtime / 'ffmpeg.exe'), '-v', 'error', '-y', '-f', 'lavfi',
                    '-i', sample['lavfi'], '-c:v', sample['codec'], '-threads', '1',
                    str(clip)], env=env, cwd=work, check=True, timeout=30)
    metadata = subprocess.run([str(runtime / 'ffprobe.exe'), '-v', 'error',
                               '-count_frames', '-select_streams', 'v:0',
                               '-show_entries', 'stream=codec_name,width,height,nb_read_frames',
                               '-of', 'json', str(clip)], env=env, cwd=work,
                              capture_output=True, check=True, timeout=20)
    stream = json.loads(metadata.stdout)['streams'][0]
    fields = ('codec_name', 'width', 'height', 'nb_read_frames')
    actual = '\n'.join(f'{key}={stream[key]}' for key in fields) + '\n'
    reference = REFERENCE.read_text(encoding='utf-8')
    if actual != reference:
        raise SystemExit(f'FFmpeg Shared FATE reference mismatch {actual}')
    subprocess.run([str(runtime / 'ffplay.exe'), '-version'], env=env, cwd=work,
                   stdout=subprocess.DEVNULL, check=True, timeout=20)
    libraries = runtime / 'runtime/ffmpeg'
    for name in sample['libraries']:
        # PATH 中放入真正可用的同名 DLL，探测缺失时序。
        shutil.copy2(libraries / name, trap)
    # 只复制启动器，按加载顺序补齐。检查程序明确报告第一个缺失的文件。
    isolated = work / 'missing'
    target = isolated / 'runtimes/ffmpeg/runtime/ffmpeg'
    target.mkdir(parents=True)
    shutil.copy2(root / 'mpv.exe', isolated)
    for name in sample['libraries']:
        result = subprocess.run([isolated / 'mpv.exe', '--no-config', '--version'],
                                cwd=trap, env=env, capture_output=True, timeout=10)
        if result.returncode != 125 or name.encode() not in result.stderr:
            raise SystemExit((name, result.returncode, result.stderr))
        shutil.copy2(libraries / name, target)
    log = work / 'mpv.log'
    command = [str(root / 'mpv.com'), '--no-config', '--load-scripts=no',
               '--no-audio', '--vo=null', '--hwdec=no', '--frames=1',
               f'--log-file={log}', str(clip)]
    result = subprocess.run(command, env=env, cwd=trap, capture_output=True,
                            timeout=20)
    text = log.read_text(encoding='utf-8', errors='replace') if log.exists() else ''
    if result.returncode or 'Using software decoding.' not in text:
        raise SystemExit(f'mpv runtime decode failed ({result.returncode}) {result.stderr} {text[-1500:]}')
    print('ffmpeg, ffprobe, ffplay and mpv runtime FATE PASS')


if __name__ == '__main__':
    main()
