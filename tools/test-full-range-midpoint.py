"""用固定整数 YCbCr 输入，验证 H.273 色度跨度、位深中点和最终 RGB10 舍入。"""
import argparse
import json
import math
import sys
from pathlib import Path
import runpy

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
pipeline = runpy.run_path(str(ROOT / 'tools/test-gpu-pipeline.py'))
OUT = pipeline['OUT']


def check(rows, expected, raw, bits):
    source = [row for row in rows if row[0]['phase'] == 'input' and row[0]['format'] in (56, 61)]
    assert len(source) == 3
    row_size = 256 * (1 if bits == 8 else 2)
    for i, (meta, plane) in enumerate(source):
        assert (meta['width'], meta['height']) == (256, 256)
        visible = b''.join(plane[y*meta['stride']:y*meta['stride']+row_size] for y in range(256))
        assert visible == raw[i*256*row_size:(i+1)*256*row_size]
    cache = next(row for row in rows if row[0]['phase'] == 'output' and row[0]['format'] == 2)
    frame = next(row for row in rows if row[0]['phase'] == 'present')
    assert frame[0]['format'] == 24
    assert all((m['width'], m['height']) == (256, 256) for m, _ in (cache, frame))
    errors, codes = [], []
    for i, rgb in enumerate(expected):
        x, y = i % 4 * 64 + 32, i // 4 * 64 + 32
        before = pipeline['pixel'](cache, x, y)
        after = pipeline['pixel'](frame, x, y)
        for c, (v, a, goal) in enumerate(zip(before, after, rgb, strict=True)):
            assert math.isfinite(v) and math.isfinite(a)
            # BT.709 原色和 sRGB 传递不变，编码域应直接等于标准矩阵反算出的 RGB。
            # 缓存需要保留越界信号；仅在写入 RGB10 时钳位。
            errors.append((abs(v - goal), i, c, v, goal))
            codes.append((abs(a - min(1, max(0, v))) * 1023, i, c))
    return dict(max_float_error=max(errors)[0], worst_float=max(errors)[1:],
                max_rgb10_rounding_codes=max(codes)[0], exact_source=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=Path)
    args = parser.parse_args()
    executable = args.mpv.resolve(strict=True) if args.mpv else None
    sample = json.loads((FATE / 'samples/full-range-chroma.json').read_text(encoding='utf-8'))
    results, lines = [], []
    for bits in sample['depths']:
        for full in (True, False):
            levels = 'full' if full else 'limited'
            # 全范围使用最高有效码与居中码，限幅按信号位深左移。
            codes = [[(2**bits-1 if full and code == 255 else code << (bits-8)) for code in row]
                     for row in sample[levels]]
            for matrix in sample['matrices']:
                name = f'chroma-{bits}-{levels}-{matrix}'
                media, expected = pipeline['fixtures']['fixture_codes'](name, bits, matrix, full, False, codes)
                raw = (OUT / (name + '.yuv')).read_bytes()
                for backend in ('d3d11', 'vulkan'):
                    rows, status = pipeline['capture'](media, name, backend, mode='sdr',
                                                       executable=executable)
                    assert status['mode'] == 'sdr' and status['actual_settings']['hq-3fp-color'] is True
                    assert status['actual_settings']['dither-depth'] in ('no', False)
                    result = check(rows, expected, raw, bits)
                    # 1023 乘法的最大半个 FP32 间隔小于 2^-14 码。
                    passed = (result['max_float_error'] <= sample['arithmetic_error']
                              and result['max_rgb10_rounding_codes'] <= .5 + 2**-14)
                    results.append(dict(backend=backend, case=name, passed=passed, **result))
                    line = f'{backend} {levels} depth={bits} matrix={matrix} source=exact colors={len(codes)}'
                    lines.append(line + (' fp32=ok rgb10=ok' if passed else ' FAIL ' + str(result)))
                    print(lines[-1], flush=True)
    (OUT / 'full-range-midpoint.json').write_text(
        json.dumps(results, ensure_ascii=False, indent=2) + '\n', encoding='utf-8', newline='\n')
    assert lines == (FATE / 'ref/full-range-chroma').read_text(encoding='utf-8').splitlines()


if __name__ == '__main__':
    sys.stdout.reconfigure(newline='\n')
    main()
