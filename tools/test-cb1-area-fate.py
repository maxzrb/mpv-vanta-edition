"""固定画面逐帧切换杜比 L5 与 L1，核对 CB1 的画幅边界、自动黑位及片内保护。"""
import argparse
import hashlib
from pathlib import Path
import runpy
import struct
import subprocess
import sys
import tempfile

from run_hidden import ensure_hidden_desktop

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
MEDIA = FATE / 'samples/cb1-area.mkv'
CAPTURE = runpy.run_path(str(ROOT / 'tools/test-cb1-fidelity-fate.py'))['capture']


def read_frames(args, folder, name, count, stable, *extra):
    out = folder / name
    out.mkdir()
    options = ['--cb1-stability=' + ('yes' if stable else 'no'), *extra]
    pts, frames = CAPTURE(args.mpv, args.mode, MEDIA, out, 0, count, args.hwdec, 320, 192,
                          extra=options)
    assert all(abs(t - i / 24) < .001 for i, t in enumerate(pts)), pts
    return frames


def rgb(frame, x, y):
    return struct.unpack_from('<3H', frame, (320 * y + x) * 6)


def pq_code(white):
    p = (white / 10000) ** (2610 / 16384)
    return 4095 * ((3424 / 4096 + 2413 / 128 * p) / (1 + 2392 / 128 * p)) ** (2523 / 32)


def check_l2(white, frames):
    # 样本的 L2 偏移为 2048 + 168，锚点为 2081 PQ，母版中性锚点为 3696 PQ。
    # 独立按 ST 2084 换算目标位置。容许两次 RGB48 量化和 GPU 幂运算舍入。
    pq = pq_code(white)
    delta = 65535 * (168 / 4096) * min(1, (3696 - pq) / (3696 - 2081))
    def lifted(source, applied, x, y):
        return all(abs(b-a-delta) <= 2 for a, b in zip(rgb(source, x, y), rgb(applied, x, y)))
    # 6 和 14 帧的亮度、调色值完全相同，只有有效画幅不同。
    off, full, crop = frames[12], frames[6], frames[14]
    midtone = all(lifted(off, crop, x, 90) for x in (184, 216, 248, 280))
    subtitle = rgb(off, 130, 11) == rgb(crop, 130, 11) and lifted(off, full, 130, 11)
    toe = all(rgb(off, x, 90) == rgb(crop, x, 90) for x in (8, 24, 40, 56))
    restored = frames[16] == off and frames[15] == crop
    print(f'{white} l2={midtone} bars={subtitle} near-black={toe} restored={restored}')


def check_controls(args, folder, white, rotate=False):
    media = FATE / 'samples/cb1-trim.mkv'
    assert hashlib.sha256(media.read_bytes()).hexdigest() == '5d8f1b7957800c64ecf6f2c4b2e00a868c48ca9bff412a129724bb4e69ad7c21'
    w, h = (192, 288) if rotate else (320, 192)
    gamma = 2.4 if white == 100 else 2.2
    options = ['--target-trc=gamma' + str(gamma), f'--target-peak={white}',
               f'--hdr-reference-white={white}', '--target-contrast=inf']
    if rotate:
        options += ['--video-crop=288x192+16+0', '--video-rotate=90']
    with tempfile.TemporaryDirectory(dir=folder) as tmp:
        pts, images = CAPTURE(args.mpv, 'sdr', media, Path(tmp), 0, 8, args.hwdec, w, h, extra=options)
    assert all(abs(t-i/24) < .001 for i, t in enumerate(pts)), pts
    def point(i, x, y):
        if rotate:
            x, y = 191-y, x-16
        return struct.unpack_from('<3H', images[i], 6 * (w * y + x))
    def error(index, x, y, transform):
        prior = [c / 65535 for c in point(0, x, y)]
        return max(abs(a * 65535 - b) for a, b in zip(transform(prior), point(index, x, y)))
    # 单锚点的所有控制值均向母版中性值过渡，斜率、幂和饱和度也使用相同权重。
    unit = min(1, (3696 - pq_code(white)) / (3696 - 2081)) / 4096
    def sop(codes):
        return [(v * (1 + 128*unit) - 24*unit) ** (1 - 96*unit) for v in codes]
    def saturation(codes):
        linear = [v ** gamma for v in codes]
        y = sum(c*k for c, k in zip(linear, (.2126, .7152, .0722)))
        return [min(1, v * (v/y) ** (256*unit)) ** (1/gamma) for v in linear]
    def dual(codes):
        weight = max(0, (pq_code(white) - 2081) / (2700 - 2081))
        return [v + 64 * (1-2*weight)/4096 for v in codes]
    sop_ok = max(error(1, x, 90, sop) for x in (184, 216, 248, 280)) <= 2
    sat_ok = max(error(2, x, 132, saturation) for x in range(112, 288, 32)) <= 2
    dual_ok = error(3, 248, 90, dual) <= 2 and images[3] == images[4]
    bars = all(point(i, 130, 11) == point(0, 130, 11) and point(i, 130, 179) == point(0, 130, 179)
               for i in range(1, 8))
    assert point(0, 130, 11)[0] > point(0, 130, 179)[0] > 0
    print(f'{white} rotate={int(rotate)*90} sop={sop_ok} saturation={sat_ok} dual={dual_ok} '
          f'hdr-only={images[0] == images[5] == images[7]} bars={bars}')


def verify(args, folder):
    # 24 帧基底完全相同，排除画面本身变化触发切镜。提前检查样本没有重新压制。
    source = subprocess.check_output([
        ROOT / 'runtimes/ffmpeg/ffmpeg.exe', '-v', 'error', '-nostdin', '-i', MEDIA,
        '-pix_fmt', '+yuv420p10le', '-f', 'rawvideo', '-'], cwd=folder, timeout=20)
    assert hashlib.sha256(source).hexdigest() == '6172dfd75ff64dcfa89f60737224a563b9153b4d55483ff32ad16bc2dfdd0285'
    assert source == source[:320 * 192 * 3] * 24
    single = read_frames(args, folder, 'original', 24, False)
    guarded = read_frames(args, folder, 'guarded', 24, True)
    # 2、4、8、10 帧的亮度统计与画幅同时变化。18、19 帧为同画幅下的异常脉冲。
    changes = (2, 4, 8, 10)
    assert all(single[i] != single[i - 1] for i in changes), '输入没有形成可区分的映射'
    stale = [i for i in range(24) if i not in (18, 19) and guarded[i] != single[i]]
    print(f'area transitions={len(changes)} stale={stale}')
    print('bars content=' + str(sum(
        min(rgb(frame, 130, 11)) > min(rgb(frame, 130, 179)) > max(rgb(frame, 2, 2))
        for frame in guarded)))
    if args.mode == 'sdr':
        assert single[18] != single[16] and single[19] != single[17]
        print('same-area protected=' + str(sum(guarded[i] == single[16] for i in (18, 19))))
        for white, gamma in [(100, '2.4'), (200, '2.2')]:
            options = [f'--target-peak={white}', f'--hdr-reference-white={white}',
                       '--target-trc=gamma' + gamma]
            mapped = guarded if white == 100 else read_frames(args, folder, 'bright', 17, True, *options)
            check_l2(white, mapped)
            auto = mapped[:3]
            zero = read_frames(args, folder, f'zero-{white}', 3, False, *options, '--target-contrast=inf')
            manual = read_frames(args, folder, f'manual-{white}', 3, False, *options,
                                 f'--target-contrast={white * 200}')
            # 黑边与画面中的中性黑均为合法范围 Y=64。非黑灰阶按输入亮度严格递增。
            for label, frames in [('auto', auto), ('manual', manual)]:
                black = max(max(rgb(frame, x, y)) for frame in frames
                            for x, y in ((2, 2), (8, 90), (294, 186)))
                ramps = [[rgb(f, x, 90) for x in range(88, 320, 16)] for f in frames]
                rising = all(all(a < b for a, b in zip(channel, channel[1:]))
                             for ramp in ramps for channel in zip(*ramp))
                print(f'{white} {label} black={black} increasing={rising}')
            print(f'{white} reference={auto == zero} calibrated={manual != auto}')
        plain = read_frames(args, folder, 'no-l2', 20, True, '--cb1-sdr-trims=no')
        print('bypass=' + str(plain[6] == plain[14] == plain[0] == single[0])
              + ' guard=' + str(plain[18] == plain[19] == guarded[16]))
        check_controls(args, folder, 100)
        check_controls(args, folder, 200)
        check_controls(args, folder, 100, rotate=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=Path, default=ROOT / 'mpv.exe')
    parser.add_argument('--mode', choices=['sdr', 'hdr10'], required=True)
    parser.add_argument('--hwdec', choices=['no', 'd3d11va'], default='no')
    args = parser.parse_args()
    args.mpv = args.mpv.resolve(strict=True)
    with tempfile.TemporaryDirectory(dir=ROOT / 'tmp', prefix='cb1-area-') as tmp:
        verify(args, Path(tmp))


if __name__ == '__main__':
    ensure_hidden_desktop()
    sys.stdout.reconfigure(newline='\n')
    main()
