"""用固定 IAMF 样本和参考输出验证真实 mpv 的片长与 seek。"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
SAMPLES = HERE / 'fate/samples/iamf'
REFERENCE = HERE / 'fate/ref/iamf-audio'
RUNS = HERE.parent / 'tmp/modernization/iamf'


def read_wave(path):
    """读取 mpv PCM 输出的 WAVE 数据块和格式。"""
    data = path.read_bytes()
    pos = 12
    fmt = None
    pcm = None
    while pos + 8 <= len(data):
        name = data[pos:pos + 4]
        size = int.from_bytes(data[pos + 4:pos + 8], 'little')
        value = data[pos + 8:pos + 8 + size]
        if name == b'fmt ':
            fmt = value
        elif name == b'data':
            pcm = value
            break
        pos += 8 + size + (size & 1)
    if fmt is None or pcm is None or len(fmt) < 16:
        raise RuntimeError(f'{path} 不是完整的 PCM WAVE')
    channels = int.from_bytes(fmt[2:4], 'little')
    rate = int.from_bytes(fmt[4:8], 'little')
    bits = int.from_bytes(fmt[14:16], 'little')
    if not channels or not rate or not bits or bits % 8:
        raise RuntimeError(f'{path} 的 WAVE 格式无效')
    return {
        'frames': len(pcm) // (channels * bits // 8),
        'rate': rate,
        'channels': channels,
        'sha256': hashlib.sha256(pcm).hexdigest(),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=Path, required=True,
                        help='候选目录中的 mpv.com')
    args = parser.parse_args()
    mpv = args.mpv.resolve(strict=True)
    definition = json.loads(
        (SAMPLES / 'iamf-audio.json').read_text(encoding='utf-8'))
    RUNS.mkdir(parents=True, exist_ok=True)
    run = Path(tempfile.mkdtemp(prefix='fate-', dir=RUNS))
    print(run, flush=True)

    env = os.environ.copy()
    system = Path(env['SYSTEMROOT'])
    for name in ('LUA_PATH', 'LUA_CPATH', 'LUA_INIT', 'MPV_HOME'):
        env.pop(name, None)
    for name in ('APPDATA', 'LOCALAPPDATA'):
        isolated = run / name
        isolated.mkdir()
        env[name] = str(isolated)
    env['PATH'] = os.pathsep.join((str(system / 'System32'), str(system)))

    outputs = {}
    traces = {}

    def play(case):
        name = case['name']
        source = SAMPLES / case['source']
        output = run / f'{name}.wav'
        log = run / f'{name}.log'
        command = [
            str(mpv), '--no-config', '--load-scripts=no', '--no-video',
            '--ad-orender-output=' + case.get('output', 'binaural'), '--ao=pcm',
            f'--ao-pcm-file={output}', '--msg-level=all=v',
            f'--log-file={log}',
        ]
        if 'start' in case:
            command.extend((f'--start={case["start"]}',
                            f'--end={case["end"]}', '--hr-seek=yes'))
        command.append(str(source))
        result = subprocess.run(
            command, cwd=run, env=env, capture_output=True, timeout=90,
            creationflags=subprocess.CREATE_NO_WINDOW)
        trace = log.read_text(encoding='utf-8', errors='replace') \
            if log.exists() else ''
        if result.returncode:
            raise RuntimeError(
                f'{name}: mpv exit={result.returncode}\n'
                f'{result.stderr.decode(errors="replace")}\n{trace[-2000:]}')
        errors = re.findall(
            r'^\[[^]]+\]\[e\].*|render failed|invalid temporal unit',
            trace, flags=re.MULTILINE)
        if errors:
            raise RuntimeError(f'{name}: 解码错误\n' + '\n'.join(errors))
        if not output.is_file():
            raise RuntimeError(f'{name}: 没有生成 PCM 输出')
        outputs[name] = read_wave(output)
        traces[name] = trace

    for case in definition['cases']:
        play(case)

    raw = outputs['tone-iamf']
    mp4 = outputs['tone-mp4']
    lines = [
        f'tone-iamf: frames={raw["frames"]} rate={raw["rate"]} '
        f'channels={raw["channels"]}',
        f'tone-mp4: frames={mp4["frames"]} rate={mp4["rate"]} '
        f'channels={mp4["channels"]}',
        'tone-pcm: identical' if raw['sha256'] == mp4['sha256']
        else 'tone-pcm: different',
        f'multi-pcm: frames={outputs["multi-pcm"]["frames"]} '
        f'channels={outputs["multi-pcm"]["channels"]}',
        f'multi-opus4: frames={outputs["multi-opus4"]["frames"]} '
        f'channels={outputs["multi-opus4"]["channels"]}',
        f'multi-opus16: frames={outputs["multi-opus16"]["frames"]} '
        f'channels={outputs["multi-opus16"]["channels"]}',
    ]
    for name in ('seek-quarter-half', 'seek-tail'):
        starts = re.findall(r'execute seek \(to ([0-9.]+) flags 32\)',
                            traces[name])
        targets = [float(value) for value in starts if float(value) > 0]
        start = targets[-1] if targets else float('nan')
        start_ms = int(round(start * 1000))
        lines.append(
            f'{name}: frames={outputs[name]["frames"]} '
            f'start_ms={start_ms}')

    actual = '\n'.join(lines) + '\n'
    (run / 'actual.txt').write_text(actual, encoding='utf-8', newline='\n')
    print(actual, end='')
    expected = REFERENCE.read_text(encoding='utf-8')
    if actual != expected:
        raise SystemExit(f'IAMF audio FATE 参考不一致\n实际：\n{actual}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
