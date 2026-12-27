"""固定样本核对 8/9/10/12/14/16 位 YUV、色彩元数据和 GPU 呈现精度。"""
import argparse
import difflib
import hashlib
import json
import math
import runpy
import struct
import subprocess
import time
import traceback
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools' / 'fate'
OUT = ROOT / 'tmp' / 'modernization' / 'color-depth-matrix-fate'
NAME = 'color-depth-matrix'
FFMPEG = ROOT / 'runtimes/ffmpeg/ffmpeg.exe'
PLAYER = runpy.run_path(str(ROOT / 'tools' / 'validate-modernization.py'))['Player']
KR = 0.2126
KB = 0.0722


def yuv_codes(rgb16, depth, color_range):
    """把 16 位非线性 R'G'B' 码值量化为指定范围与位深的 YCbCr 码值。"""
    maximum = (1 << depth) - 1
    red, green, blue = (value / 65535 for value in rgb16)
    luma = KR * red + (1 - KR - KB) * green + KB * blue
    cb = (blue - luma) / (2 - 2 * KB)
    cr = (red - luma) / (2 - 2 * KR)
    if color_range == 'full':
        # 历史色板按对称区间排布测试码，保留固定平面摘要。解码参考只依赖实际整数。
        return [
            round(luma * maximum),
            round((.5 + cb) * maximum),
            round((.5 + cr) * maximum),
        ]
    scale = 1 << (depth - 8)
    return [
        round((16 + 219 * luma) * scale),
        round((128 + 224 * cb) * scale),
        round((128 + 224 * cr) * scale),
    ]


def decoded_codes(yuv, depth, color_range):
    """从实际量化码值恢复非线性 R'G'B'，避免把理想色块当成实际输入。"""
    maximum = (1 << depth) - 1
    if color_range == 'full':
        luma = yuv[0] / maximum
        # H.273 式 37、38 的中点为整数 2^(n−1)，首尾码的均值会低半码。
        midpoint = 1 << (depth - 1)
        cb = (yuv[1] - midpoint) / maximum
        cr = (yuv[2] - midpoint) / maximum
    else:
        scale = 1 << (depth - 8)
        luma = (yuv[0] - 16 * scale) / (219 * scale)
        cb = (yuv[1] - 128 * scale) / (224 * scale)
        cr = (yuv[2] - 128 * scale) / (224 * scale)
    red = luma + 2 * (1 - KR) * cr
    blue = luma + 2 * (1 - KB) * cb
    green = (luma - KR * red - KB * blue) / (1 - KR - KB)
    return [max(0.0, min(1.0, value)) for value in (red, green, blue)]


def linear_srgb(value):
    return value / 12.92 if value <= .04045 else ((value + .055) / 1.055) ** 2.4


def source_name(chroma, depth, color_range):
    return f'yuv{chroma}p{depth}-{color_range}'


def source_format(chroma, depth):
    suffix = '' if depth == 8 else str(depth) + 'le'
    return f'yuv{chroma}p{suffix}'


def source_cases(sample):
    cases = []
    matrix = sample['yuv_planar']
    for chroma in matrix['chroma']:
        for depth in matrix['limited_depths']:
            cases.append(dict(chroma=chroma, depth=depth, range='limited',
                              name=source_name(chroma, depth, 'limited')))
        for depth in matrix['full_depths']:
            cases.append(dict(chroma=chroma, depth=depth, range='full',
                              name=source_name(chroma, depth, 'full')))
    return cases


def plane_size(size, chroma, plane):
    if plane == 0:
        return size, size
    return {
        420: (size // 2, size // 2),
        422: (size // 2, size),
        444: (size, size),
    }[chroma]


def pack_plane(values, depth):
    if depth == 8:
        return bytes(values)
    return struct.pack('<' + 'H' * len(values), *values)


def build_yuv_frame(sample, chroma, depth, color_range):
    size, block = sample['size'], sample['block_size']
    blocks = [yuv_codes(rgb, depth, color_range) for rgb in sample['palette_16bit']]
    frame = bytearray()
    for plane in range(3):
        values = []
        for y in range(size):
            for x in range(size):
                block_index = (y // block) * 4 + x // block
                values.append(blocks[block_index][plane])
        width, height = plane_size(size, chroma, plane)
        if chroma != 444 and plane != 0:
            # 色度坐标要反算到显示坐标，块边界会落在色度采样网格内。
            horizontal = 2
            vertical = 2 if chroma == 420 else 1
            values = [
                blocks[((y * vertical) // block) * 4 + (x * horizontal) // block][plane]
                for y in range(height) for x in range(width)
            ]
        maximum = (1 << depth) - 1
        if any(not 0 <= value <= maximum for value in values):
            raise AssertionError((chroma, depth, color_range, plane,
                                  min(values), max(values), maximum))
        frame.extend(pack_plane(values, depth))
    return bytes(frame)


def build_semiplanar_frame(sample, chroma, depth, color_range):
    """Pxxx 半平面按高位对齐存放，色度 U/V 交错。"""
    size, block = sample['size'], sample['block_size']
    shift = 16 - depth
    blocks = [yuv_codes(rgb, depth, color_range) for rgb in sample['palette_16bit']]
    words = [
        blocks[(y // block) * 4 + x // block][0] << shift
        for y in range(size) for x in range(size)
    ]
    width, height = plane_size(size, chroma, 1)
    vertical = 2 if chroma == 420 else 1
    horizontal = 1 if chroma == 444 else 2
    for y in range(height):
        for x in range(width):
            values = blocks[((y * vertical) // block) * 4 + (x * horizontal) // block]
            words.extend((values[1] << shift, values[2] << shift))
    return struct.pack('<' + 'H' * len(words), *words)


def build_gbr_frame(sample, depth):
    """Planar GBR 的存储顺序为 G/B/R；色块内部保持原始 RGB 分量。"""
    size, block, maximum = sample['size'], sample['block_size'], (1 << depth) - 1
    rgb = [[round(value / 65535 * maximum) for value in color]
           for color in sample['palette_16bit']]
    frame = bytearray()
    for channel in (1, 2, 0):
        values = [
            rgb[(y // block) * 4 + x // block][channel]
            for y in range(size) for x in range(size)
        ]
        frame.extend(pack_plane(values, depth))
    return bytes(frame)


def color_tags(case, sample):
    colors = case.get('colors', sample['base_color'])
    tags = [
        '-color_range', 'pc' if case['range'] == 'full' else 'tv',
        '-color_primaries', colors['primaries'],
        '-color_trc', colors['transfer'],
    ]
    # FFmpeg 的 GBR planar 像素格式自带 RGB 矩阵语义，不接受 "gbr" 枚举值。
    if colors['matrix'] != 'gbr':
        tags[2:2] = ['-colorspace', colors['matrix']]
    return tags


def make_source(sample, case):
    name = case['name']
    media = OUT / (name + '.mkv')
    raw = OUT / (name + '.yuv')
    depth, chroma = case['depth'], case['chroma']
    kind = case.get('kind', 'yuv_planar')
    fmt = case.get('format') or source_format(str(chroma), depth)
    if kind == 'yuv_semi':
        frame = build_semiplanar_frame(sample, chroma, depth, case['range'])
    elif kind == 'gbr_planar':
        frame = build_gbr_frame(sample, depth)
    else:
        frame = build_yuv_frame(sample, chroma, depth, case['range'])
    raw.write_bytes(frame * sample['frames'])
    tags = color_tags(case, sample)
    subprocess.run([
        str(FFMPEG), '-hide_banner', '-loglevel', 'error', '-y',
        '-f', 'rawvideo', '-pixel_format', fmt, '-video_size',
        f"{sample['size']}x{sample['size']}", '-framerate', str(sample['fps']),
        *tags, '-i', str(raw), '-c:v', 'ffv1', '-threads', '1',
        *tags, str(media),
    ], check=True, timeout=30)
    decoded = subprocess.check_output([
        str(FFMPEG), '-hide_banner', '-loglevel', 'error', '-i', str(media),
        '-frames:v', '1', '-pix_fmt', fmt, '-f', 'rawvideo', '-',
    ], timeout=15)
    if decoded != frame:
        raise AssertionError(name + ' FFV1 无损回读发生变化')
    case.update(media=media, ffmpeg_format=fmt, frame=frame,
                decoded=[yuv_codes(rgb, depth, case['range'])
                         if kind.startswith('yuv') else list(rgb)
                         for rgb in sample['palette_16bit']])
    return case


def wait_path(player, path):
    deadline = time.monotonic() + 10
    expected = str(path)
    while time.monotonic() < deadline:
        if player.get('path') == expected and player.get('video-params'):
            return player.get('video-params')
        time.sleep(.05)
    raise AssertionError('样本切换超时：' + expected)


def mpv_params(case, sample):
    colors = case.get('colors', sample['base_color'])
    expected = {
        'pixelformat': case['mpv_format'],
        'component-depth': case['depth'],
        'colorlevels': case['range'],
        'colormatrix': case.get('mpv_matrix', 'bt.709'),
        'primaries': case.get('mpv_primaries', 'bt.709'),
        'gamma': case.get('mpv_gamma', 'srgb'),
    }
    actual = {key: case['params'].get(key) for key in expected}
    if actual != expected:
        raise AssertionError((case['name'], actual, expected))
    dec = case['dec_params']
    if (dec.get('pixelformat'), dec.get('component-depth')) != (
            case['mpv_format'], case['depth']):
        raise AssertionError((case['name'], 'video-dec-params', dec))


def metadata_lines(sample, executable):
    player = PLAYER([
        '--no-config', '--config-dir=' + str(OUT / 'metadata-config'),
        '--load-scripts=no', '--load-auto-profiles=no',
        '--ao=null', '--hwdec=no', '--pause=yes',
    ], 'color-depth-matrix-metadata', executable=executable)
    lines = []
    try:
        for case in sample['_sources']:
            player.command('loadfile', str(case['media']), 'replace')
            case['params'] = wait_path(player, case['media'])
            case['dec_params'] = player.get('video-dec-params') or {}
            mpv_params(case, sample)
            digest = hashlib.sha256(case['frame']).hexdigest()
            lines.append(
                f"decode {case['name']} exact=yes sha256={digest} "
                f"format={case['params']['pixelformat']} depth={case['params']['component-depth']} "
                f"levels={case['params']['colorlevels']} matrix={case['params']['colormatrix']} "
                f"primaries={case['params']['primaries']} gamma={case['params']['gamma']}"
            )
    finally:
        player.close()
    log = player.log.read_text(encoding='utf-8')
    if 'Lua error:' in log or 'Video format couldn' in log:
        raise AssertionError(log)
    return lines


def expected_linear(codes, depth, color_range):
    return [linear_srgb(value) for value in decoded_codes(codes, depth, color_range)]


def sample_rgb(frame, count, block):
    return [tuple(frame.pixel((index % 4) * block + block // 2,
                              (index // 4) * block + block // 2)[:3])
            for index in range(count)]


def integer_presentation_lines(sample, player, probe, backend, requested_format, target_format,
                               target_depth, tolerance_key, expected_meta):
    lines = []
    player.command('set_property', 'target-trc', 'srgb')
    if backend == 'd3d11':
        player.command('set_property', 'd3d11-output-csp', 'srgb')
        player.command('set_property', 'd3d11-output-format', requested_format)
    else:
        player.command('set_property', 'target-colorspace-hint', 'no')
    cases = [
        next(case for case in sample['_sources']
             if case['name'] == source_name('444', depth, 'limited'))
        for depth in sample['sdr_output_depths']
    ]
    for case in cases:
        player.command('loadfile', str(case['media']), 'replace')
        print(f'整数输出读回 {backend} {target_format} {case["name"]}', flush=True)
        wait_path(player, case['media'])
        presentation_target(player, (target_format, 'srgb'), (case['name'], requested_format))
        frame = probe.read(player)
        if frame.meta['format'] != expected_meta:
            raise AssertionError((case['name'], requested_format, frame.meta))
        actual_codes = [
            [round(channel * ((1 << target_depth) - 1)) for channel in rgb]
            for rgb in sample_rgb(frame, len(case['frame_codes']), sample['block_size'])
        ]
        expected_codes = [
            [round(channel * ((1 << target_depth) - 1))
             for channel in decoded_codes(codes, case['depth'], case['range'])]
            for codes in case['frame_codes']
        ]
        errors = [
            abs(observed - reference)
            for observed_rgb, expected_rgb in zip(actual_codes, expected_codes, strict=True)
            for observed, reference in zip(observed_rgb, expected_rgb, strict=True)
        ]
        tolerance = (
            sample['rgb10_code_error_8bit']
            if target_format == 'rgb10a2' and case['depth'] == 8
            else sample[tolerance_key]
        )
        if max(errors) > tolerance:
            raise AssertionError((case['name'], requested_format, max(errors), actual_codes,
                                  expected_codes))
        lines.append(
            f"{target_depth}bit {backend} {case['name']} output={requested_format} "
            f"finite=yes max-code-error<={tolerance}"
        )
    return lines


def presentation_target(player, expected, label):
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        target = player.get('video-target-params') or {}
        actual = target.get('pixelformat'), target.get('gamma')
        if actual == expected:
            return target
        time.sleep(.05)
    raise AssertionError((label, player.get('video-target-params')))


def fp16_lines(sample, executable, backends):
    lines = []
    presentation = []
    for chroma, depths in sample['fp16_presentation_depths'].items():
        for depth in depths:
            ranges = ['limited', 'full'] if depth in sample['yuv_planar']['full_depths'] \
                else ['limited']
            for color_range in ranges:
                presentation.append(next(
                    case for case in sample['_sources']
                    if case['name'] == source_name(chroma, depth, color_range)
                ))
    for backend in backends:
        reader = 'gpu-readback.py' if backend == 'd3d11' else 'gpu-readback-vulkan.py'
        api = runpy.run_path(str(ROOT / 'tools' / reader))
        args = [
            '--no-config', '--config-dir=' + str(OUT / ('fp16-' + backend)),
            '--load-scripts=no', '--load-auto-profiles=no', '--vo=gpu-next',
            '--gpu-api=' + backend, '--hwdec=no', '--ao=null', '--pause=yes',
            '--geometry=' + str(sample['size']) + 'x' + str(sample['size']),
            '--border=no', '--osc=no', '--osd-level=0', '--input-cursor=no',
            '--hidpi-window-scale=no',
            '--gpu-shader-cache=no', '--target-prim=bt.709', '--target-gamut=bt.709',
            '--sdr-adjust-gamma=no', '--treat-srgb-as-power22=no', '--target-peak=100',
            '--target-contrast=inf', '--target-colorspace-hint=' + ('no' if backend == 'd3d11' else 'yes'),
            '--target-colorspace-hint-strict=yes', '--hdr-compute-peak=no',
            '--hdr-contrast-recovery=0', '--inverse-tone-mapping=no',
            '--dither-depth=no', '--deband=no', '--interpolation=no', '--loop-file=inf',
        ]
        if backend == 'd3d11':
            args.extend([
                '--target-trc=scrgb',
                '--d3d11-output-format=rgba16f',
                '--d3d11-output-csp=linear',
            ])
        else:
            args.extend(['--target-trc=scrgb'])
        expected_target = ('rgba16hf', 'scrgb')
        player, probe = api['create_player'](args, f'color-depth-matrix-{backend}',
                                             executable=executable, idle=True)
        try:
            for case in presentation:
                reply = player.command('loadfile', str(case['media']), 'replace')
                assert reply['error'] == 'success', reply
                print(f'读回 {backend} {case["name"]}', flush=True)
                wait_path(player, case['media'])
                presentation_target(player, expected_target, (case['name'], backend))
                frame = probe.read(player)
                if frame.meta['format'] != 10:
                    raise AssertionError((case['name'], backend, frame.meta))
                actual = sample_rgb(frame, len(case['frame_codes']), sample['block_size'])
                expected = [expected_linear(codes, case['depth'], case['range'])
                            for codes in case['frame_codes']]
                errors = [
                    abs(observed - reference)
                    for observed_rgb, expected_rgb in zip(actual, expected, strict=True)
                    for observed, reference in zip(observed_rgb, expected_rgb, strict=True)
                ]
                limits = [
                    (sample['fp16_absolute_error_8bit'] if case['depth'] == 8
                     else sample['fp16_absolute_error'])
                    + sample['fp16_relative_error'] * abs(reference)
                    for expected_rgb in expected for reference in expected_rgb
                ]
                if not all(math.isfinite(value) for rgb in actual for value in rgb):
                    raise AssertionError((case['name'], backend, 'nonfinite'))
                if any(error > limit for error, limit in zip(errors, limits, strict=True)):
                    raise AssertionError(
                        (case['name'], backend, frame.meta, max(errors), actual, expected,
                         [(index, error, limit) for index, (error, limit)
                          in enumerate(zip(errors, limits, strict=True)) if error > limit])
                    )
                lines.append(
                    f"fp16 {backend} {case['name']} output=rgba16hf "
                    "finite=yes error=fp16-bounded"
                )
            if backend == 'd3d11':
                lines.extend(integer_presentation_lines(
                    sample, player, probe, 'd3d11', 'bgra8', 'rgba8',
                    8, 'bgra8_code_error', 28,
                ))
                lines.extend(integer_presentation_lines(
                    sample, player, probe, 'd3d11', 'rgb10_a2', 'rgb10a2',
                    10, 'rgb10_code_error', 24,
                ))
            else:
                lines.extend(integer_presentation_lines(
                    sample, player, probe, 'vulkan', 'rgb10a2', 'rgb10a2',
                    10, 'rgb10_code_error', 24,
                ))
        finally:
            probe.close()
            player.close()
    return lines


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=lambda path: Path(path).resolve(), default=ROOT / 'mpv.exe')
    parser.add_argument('--backend', choices=('d3d11', 'vulkan'), help='仅验证指定输出后端，默认两个后端都验证')
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / 'metadata-config').mkdir(exist_ok=True)
    backends = (args.backend,) if args.backend else ('d3d11', 'vulkan')
    for backend in backends:
        (OUT / ('fp16-' + backend)).mkdir(exist_ok=True)
    sample = json.loads((FATE / 'samples' / (NAME + '.json')).read_text(encoding='utf-8'))
    cases = source_cases(sample)
    for case in sample['color_metadata_cases']:
        case = dict(case, chroma=444, colors={key: case[key]
                                             for key in ('matrix', 'primaries', 'transfer')})
        cases.append(case)
    supplemental = [dict(case) for case in sample['supplemental_sources']]
    for case in supplemental:
        if 'matrix' in case:
            case['colors'] = {
                'matrix': case['matrix'],
                'primaries': case.get('primaries', 'bt709'),
                'transfer': case.get('transfer', 'iec61966-2-1'),
            }
    cases.extend(supplemental)
    for case in cases:
        make_source(sample, case)
        case.setdefault('mpv_format',
                        source_format(str(case['chroma']), case['depth']).removesuffix('le'))
        case['frame_codes'] = case['decoded']
    sample['_sources'] = cases
    lines = []
    lines.extend(metadata_lines(sample, args.mpv))
    lines.extend(fp16_lines(sample, args.mpv, backends))
    actual = '\n'.join(lines) + '\n'
    actual_path = OUT / ('actual-' + hashlib.sha256(str(args.mpv).encode()).hexdigest()[:12] + '.txt')
    if args.backend:
        actual_path = actual_path.with_stem(actual_path.stem + '-' + args.backend)
    actual_path.write_text(actual, encoding='utf-8', newline='\n')
    reference = (FATE / 'ref' / NAME).read_text(encoding='utf-8')
    if args.backend:
        reference = ''.join(r for r in reference.splitlines(keepends=True)
                            if r.startswith('decode ') or r.split()[1] == args.backend)
    if actual != reference:
        raise SystemExit(''.join(difflib.unified_diff(
            reference.splitlines(keepends=True), actual.splitlines(keepends=True),
            fromfile='ref/' + NAME, tofile=str(actual_path),
        )))
    print(actual, end='')


if __name__ == '__main__':
    try:
        main()
    except BaseException:
        error = traceback.format_exc()
        (OUT / 'last-error.txt').write_text(error, encoding='utf-8', newline='\n')
        print(error, flush=True)
        raise
