"""对固定灰阶渐变、L1 跃迁、场景切换以及正常动态素材核对 CB1 的逐帧响应。"""
import argparse
import hashlib
import json
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile

import numpy as np

from run_hidden import ensure_hidden_desktop

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
CAPTURE = runpy.run_path(str(ROOT / 'tools/test-cb1-fidelity-fate.py'))['capture']
RAMP = FATE / 'samples/cb1-ramp.mkv'


def frames(args, work, media, count, guard, white=None):
    options = ['--cb1-stability=' + ('yes' if guard else 'no')]
    if white and args.mode == 'sdr':
        options += [f'--target-peak={white}', f'--hdr-reference-white={white}',
                    '--target-trc=gamma' + ('2.4' if white == 100 else '2.2')]
    elif white:
        options += [f'--target-peak={white}', f'--target-contrast={white * 200}']
    if args.dense:
        options.append('--libplacebo-opts=lut3d_size_I=96,lut3d_size_C=64,lut3d_size_h=256')
    w, h, rate = (638, 354, 24000 / 1001) if media == RAMP else (320, 192, 24)
    with tempfile.TemporaryDirectory(dir=work) as folder:
        pts, rgb = CAPTURE(args.mpv, args.mode, media, Path(folder), 0, count,
                           args.hwdec, w, h, extra=options)
    assert all(abs(t - i / rate) < .0011 for i, t in enumerate(pts)), pts
    return rgb


def verify_ramp(args, work):
    raw = subprocess.check_output([ROOT / 'runtimes/ffmpeg/ffmpeg.exe', '-v', 'error', '-nostdin',
        '-i', RAMP, '-pix_fmt', '+yuv420p10le', '-f', 'rawvideo', '-'], cwd=work, timeout=20)
    # 编码前生成的 78 张 YUV420P10 色板，禁止色彩矩阵变换和再次有损编码。
    assert hashlib.sha256(raw).hexdigest() == '5e4f742c66bc68aab7a12de64632fde2e1cb78e0bc71a627c18735e6c42ea736'
    yuv = np.frombuffer(raw, '<u2').reshape(78, -1)
    y = yuv[:, :638 * 354].astype(np.int32)
    assert np.all((0 <= np.diff(y[1:76], axis=0)) & (np.diff(y[1:76], axis=0) <= 1))
    assert all(np.mean(abs(y[i] - y[i-1])) > 100 for i in (1, 76))
    transitions = [20, 35, 48]
    assert all(np.array_equal(yuv[i-1], yuv[i]) for i in transitions)
    # L1 最高 2767/4095 PQ，低于 1000 nit。中性调色在该档直通，250 nit 档才跨越映射拐点。
    for white in ([100, 200] if args.mode == 'sdr' else [250, 1000]):
        free = frames(args, work, RAMP, 78, False, white)
        protected = frames(args, work, RAMP, 78, True, white)
        means = [[np.frombuffer(f, '<u2').mean() / 257 for f in stream] for stream in (free, protected)]
        jumps = np.diff(means, axis=1)[:, 1:75]
        # 不比较不同曲线的风格。相同底图的亮度突变应被压制，实际换镜立即采用新曲线。
        name = f'{args.mode}-{white}'
        # 三处输入的 Y、U、V 全部相同，且 L2 为中性。仅检查均值无法发现局部色偏。
        stable = sum(protected[i] == protected[i-1] for i in transitions)
        cuts = sum(free[i] == protected[i] for i in (1, 76))
        outside = all(free[i] == protected[i] for i in [*range(20), 76, 77])
        print(f'{name} input-changes={sum(free[i] != free[i-1] for i in transitions)} '
              f'identical={stable} ramp={bool(np.abs(jumps[1]).max() <= 1)} cuts={cuts} outside={outside}')
        if args.report:
            args.report.mkdir(parents=True, exist_ok=True)
            data = dict(raw=means[0], guarded=means[1], transitions=transitions,
                        raw_sha256=[hashlib.sha256(frame).hexdigest() for frame in free],
                        guarded_sha256=[hashlib.sha256(frame).hexdigest() for frame in protected],
                        max_step=np.abs(jumps).max(axis=1).tolist())
            (args.report / f'{name}.json').write_text(json.dumps(data, indent=2) + '\n', encoding='utf-8')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=Path, default=ROOT / 'mpv.exe')
    parser.add_argument('--mode', choices=['sdr', 'hdr10'], required=True)
    parser.add_argument('--hwdec', choices=['no', 'd3d11va'], default='no')
    parser.add_argument('--dense', action='store_true')
    parser.add_argument('--report', type=Path)
    args = parser.parse_args()
    args.mpv = args.mpv.resolve(strict=True)
    with tempfile.TemporaryDirectory(dir=ROOT / 'tmp', prefix='cb1-temporal-') as folder:
        work = Path(folder)
        verify_ramp(args, work)
        for name in ('cb1-fidelity', 'cb1-cm4'):
            sample = FATE / 'samples' / (name + '.mkv')
            raw = frames(args, work, sample, 64, False)
            guarded = frames(args, work, sample, 64, True)
            print(f'{name} unchanged={sum(a == b for a, b in zip(raw, guarded))}/64')


if __name__ == '__main__':
    ensure_hidden_desktop()
    sys.stdout.reconfigure(newline='\n')
    main()
