"""跨两API的广覆盖色域数值验收；色差对连续算法，表示误差对离散表。"""
import argparse, csv, json, math, os, runpy, time, struct, sys, tempfile
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'tmp/modernization/gamut-general-20261012';OUT.mkdir(parents=True,exist_ok=True)
os.environ['MPV_PIPELINE_OUT']=str(OUT)
t=runpy.run_path(str(ROOT/'tools/test-gpu-pipeline.py'));t['EXCLUDED'].remove('color-range-fix.lua')
r=runpy.run_path(str(ROOT/'tools/color-map-reference.py'))
m=runpy.run_path(str(ROOT/'tools/color-metrics.py'))
f=runpy.run_path(str(ROOT/'tools/gamut-study-fixture.py'))
VARIANTS={'default':(48,32,256),'middle':(64,48,256),'dense':(96,64,256),'production':(96,64,256)}


def means(final,fixture):
    values=[]
    for i in range(len(fixture['samples'])):
        x=i%fixture['columns']*fixture['tile'];y=i//fixture['columns']*fixture['tile']
        pixels=[t['pixel'](final,a,b) for b in range(y+4,y+12) for a in range(x+4,x+12)]
        values.append([sum(v[c] for v in pixels)/len(pixels) for c in range(3)])
    return values


def references(fixture,kind,size):
    rgb=fixture['decoded']
    if kind in ('hlg','pq'):
        # 经典SDR走1000nit源HLG与自适应映射；ACM/scRGB的HLG目标适配是另一分支。
        adaptive=runpy.run_path(str(ROOT/'tools/test-hdr-adaptive-reference.py'))
        os.environ['MPV_PIPELINE_OUT']=str(OUT)
        decode=(lambda item:[r['unpq'](max(v,0))*10000 for v in item]) if kind=='pq' else (lambda item:t['output']['reference']['hlg_reference']([max(v,0) for v in item],1000))
        source=[decode(item) for item in rgb]
        scene=adaptive['scene_measure'](source,99.995003)
        def half(v):
            bits=struct.unpack('<H',struct.pack('<e',v))[0]
            if abs(struct.unpack('<e',struct.pack('<H',bits))[0])>abs(v):bits-=1
            return struct.unpack('<e',struct.pack('<H',bits))[0]
        rendered=[decode([half(v) for v in item]) for item in rgb]
        inverse=r['inv'](adaptive['hdr']['MATRIX'])
        def mapped(item,lut):
            # 源HLG名义母版峰值1000nit；实测场景未越1.1倍峰值时，默认先作95%膝点软折返。
            def master_clip(value):
                x=value/1000;over=max(x-.95,0)/.05
                return (min(x,.95)+.05*over/(1+over))*1000
            clipped=[master_clip(v) for v in item] if kind=='hlg' else item
            return [v*80/10000 for v in r['matvec'](inverse,adaptive['reference'](clipped,scene,lut)[0])]
        rgb=[mapped(item,None) for item in source]
        quantized_rgb=[mapped(item,256) for item in rendered]
    else:
        rgb=[[t['output']['sdr_linear'](max(v,0))*80/10000 for v in item] for item in rgb]
        quantized_rgb=rgb
    src=r['Gamut']('2020',0,80/10000);dst=r['Gamut']('709',0,80/10000);table=r['PerceptualTable'](80/10000,size)
    if kind=='icc':
        helper=runpy.run_path(str(ROOT/'tools/test-gpu-pipeline-icc.py'));helper['profile'].__globals__['OUT']=OUT
        transform=m['icc_linear_transform'](helper['profile']())
    def encode(item):
        if kind=='icc':
            target=r['matvec'](transform,[max(v*10000/80,0) for v in item])
            return [math.sqrt(max(v,0)) for v in target]
        return [t['fixtures']['encode_srgb'](max(v*10000/80,0)) for v in item]
    continuous=[];discrete=[]
    for i,item in enumerate(rgb):
        continuous.append(encode(dst.ipt_rgb(r['perceptual_ipt'](src.rgb_ipt(item),src,dst))))
        discrete.append(encode(table.sample(quantized_rgb[i])))
        if i%500==0:print('参考',kind,size,i,'/',len(rgb),flush=True)
    return continuous,discrete


def check_source(rows, fixture):
    source=[v for v in rows if v[0]['phase']=='input' and v[0]['format']==56 and v[0]['width']==fixture['width'] and v[0]['height']==fixture['height']]
    assert len(source)==3
    plane_bytes=fixture['width']*fixture['height']*2
    for index,(meta,data) in enumerate(source):
        actual=b''.join(data[y*meta['stride']:y*meta['stride']+fixture['width']*2] for y in range(fixture['height']))
        assert actual==fixture['raw'][index*plane_bytes:(index+1)*plane_bytes]


def hq_static_reference(decoded, transfer, source_peak, target_peak):
    ref = t['output']['reference']
    if transfer == 'pq':
        light = [[ref['pq_decode'](v) for v in rgb] for rgb in decoded]
    else:
        assert transfer == 'hlg'
        light = [ref['hlg_reference'](rgb, source_peak) for rgb in decoded]
    return hq_map_light(light, source_peak, target_peak)


def hq_map_light(colors, source_peak, target_peak):
    # 静态 3FP 使用 PQ 域的三次压缩曲线。在 0 < 膝点 < 目标 < 源峰值时，
    # 满足两端值和斜率的三次曲线可直接写成离目标白的剩余距离之立方。
    ref = t['output']['reference']
    peak = ref['pq_encode'](source_peak)
    white = ref['pq_encode'](target_peak)
    knee = (3 * white - peak) / 2
    assert 0 < knee <= white <= peak
    # 直接从两套原色和 D65 白点推导 LMS 矩阵。压缩后 I 不增，色度约束取
    # I'/I 和 I'(3-I')² / (I(3-I)²) 的较小者，故三个 PQ 锥体分量同乘 I'/I。
    to_lms = r['Gamut']('2020', 0, source_peak / 10000).forward
    from_lms = r['Gamut']('709', 0, target_peak / 10000).backward
    result = []
    for light in colors:
        cones = [ref['pq_encode'](v) for v in r['matvec'](to_lms, light)]
        intensity = (2 * cones[0] + 2 * cones[1] + cones[2]) / 5
        if white == peak and intensity > peak:
            cones = [v * peak / intensity for v in cones]
        elif intensity > knee:
            remaining = max(0, peak - intensity) / (peak - knee)
            mapped = white - (white - knee) * remaining ** 3
            cones = [v * mapped / intensity for v in cones]
        target = r['matvec'](from_lms, [ref['pq_decode'](v) for v in cones])
        result.append([r['clamp'](v / target_peak) for v in target])
    return result


def hdr_self_test(fate):
    # 先按项目原版 3FP 的固定 10 位样本复核公式。未标峰值按 1000，低于纸白按 203。
    source = json.loads((fate / 'samples/hq-3fp-static-hdr.json').read_text(encoding='utf-8'))
    table = json.loads((fate / 'ref/hq-3fp-static-hdr').read_text(encoding='utf-8'))
    ref = t['output']['reference']
    colors = [ref['rgb_reference'](row, 10, 9, False) for row in source['color_tiles_yuv10']]
    for key, values in table.items():
        trc = 'hlg' if key.endswith('hlg') else 'pq'
        target = 203 if key.startswith('mapping-203-') else 120 if key == 'system-white-120' else 80
        maximum = 203 if key == 'system-white-120' or key.endswith('cll-97') else (
            400 if key.endswith('cll-400') else 1000)
        predicted = hq_static_reference(colors, trc, maximum, target)
        error = max(abs(round(t['fixtures']['encode_srgb'](v) * 1023) - code)
                    for rgb, codes in zip(predicted, values, strict=True)
                    for v, code in zip(rgb, codes, strict=True))
        assert error <= (0 if target == 203 else 1), (key, error)
    return source['max_code_error']


def select_white(backend, white):
    # 读取整张色板时，运行中弹出的白位提示会覆盖左上方灰阶。在隔离配置启动前写入。
    if backend not in t['CONFIGS']:
        t['CONFIGS'][backend] = t['output']['create_config']('pipeline-' + backend, exclude_scripts=t['EXCLUDED'])
    path = t['CONFIGS'][backend] / 'files/color-pipeline-preferences.json'
    path.write_text(json.dumps({'pipeline': 'hq', 'custom': {'sdr_white': white}}) + '\n',
                    encoding='utf-8', newline='\n')


def native_hdr():
    fate = ROOT / 'tools/fate'
    sample = json.loads((fate / 'samples/hq-wide-hdr.json').read_text(encoding='utf-8'))
    max_codes = hdr_self_test(fate)
    details, lines = {}, []
    for gamma, transfer in sample['transfers'].items():
        fixture = f['fixture'](transfer, sample['matrix'])
        assert fixture['source_sha256'] == sample['source_sha256']
        assert len(fixture['samples']) == sample['samples']
        gray = [i for i, tile in enumerate(fixture['samples']) if tile['kind'] == 'gray']
        for white in sample['mapping_white']:
            linear = hq_static_reference(fixture['decoded'], gamma, sample['source_peak'], white)
            encode = t['fixtures']['encode_srgb']
            encoded = [[encode(v) for v in rgb] for rgb in linear]

            for backend in ('d3d11', 'vulkan'):
                select_white(backend, white)
                for desktop in sample['desktops']:
                    tag = f'{gamma}-{white}-{backend}-{desktop}'
                    rows, state = t['capture'](fixture['path'], 'wide-' + tag, backend, mode=desktop,
                        size=f"{fixture['width']}x{fixture['height']}")
                    settings = state['actual_settings']
                    assert state['reference_control']['value'] == settings['hq-3fp-sdr-peak'] == white
                    assert settings['hq-3fp-color'] is True and settings['dither-depth'] in ('no', False)
                    source, target = state['validation_source'], state['actual_target']
                    acm = desktop == 'wcg'
                    assert (source['gamma'], source['colorlevels']) == (gamma, 'full')
                    assert (target['hq-peak-origin'], target['hq-source-peak']) == ('default', sample['source_peak'])
                    assert target['gamma'] == ('scrgb' if acm else 'srgb')
                    assert target['primaries'] == 'bt.709'
                    check_source(rows, fixture)
                    frame = next(row for row in rows if row[0]['phase'] == 'present')
                    meta = frame[0]
                    assert (meta['width'], meta['height']) == (fixture['width'], fixture['height'])
                    assert meta['format'] == (10 if acm else 24)
                    actual = means(frame, fixture)
                    assert all(math.isfinite(v) and 0 <= v <= 1 for pixel in actual for v in pixel)
                    rgb = [[encode(v) for v in pixel] for pixel in actual] if acm else actual
                    codes = [(abs(round(x * 1023) - round(y * 1023)), i, c, x, y)
                             for i, (pixel, goal) in enumerate(zip(rgb, encoded, strict=True))
                             for c, (x, y) in enumerate(zip(pixel, goal, strict=True))]
                    de = [m['delta_e_2000'](m['lab_from_srgb'](pixel), m['lab_from_linear'](goal))
                          for pixel, goal in zip(rgb, linear, strict=True)]
                    # 峰值以上会形成白色平台。按同一 RGB10 精度检查灰阶不逆转。
                    grays = [round(sum(rgb[i]) / 3 * 1023) for i in gray]
                    monotone = all(a <= b for a, b in zip(grays, grays[1:]))
                    stats = dict(delta_e_00=m['statistics'](de), worst_code=max(codes),
                                 gray_monotone=monotone, gray_levels=len(set(grays)), format=meta['format'])
                    details[tag] = stats
                    (OUT / 'native-hdr-results.json').write_text(json.dumps(details, indent=2) + '\n',
                                                                 encoding='utf-8', newline='\n')
                    valid = max(codes)[0] <= max_codes and max(de) <= sample['max_de00']
                    order = monotone and grays[0] == 0 and grays[-1] == 1023
                    line = f'{tag} source=exact colors={len(actual)} gray={order} reference={valid}'
                    lines.append(line)
                    print(line, flush=True)
    assert lines == (fate / 'ref/hq-wide-hdr').read_text(encoding='utf-8').splitlines(), details


def ictcp_light(codes, gamma, levels):
    # 由 BT.2100 表 7 的正向整数系数求逆，分别还原 PQ 显示光和 HLG 场景光。
    def inverse(rows):
        return r['inv']([[v / 4096 for v in row] for row in rows])

    ref = t['output']['reference']
    rgb = inverse([[1688, 2146, 262], [683, 2951, 462], [99, 309, 3688]])
    differences = {
        'pq': [[6610, -13613, 7003], [17933, -17390, -543]],
        'hlg': [[3625, -7465, 3840], [9500, -9212, -288]],
    }
    cones = inverse([[2048, 2048, 0], *differences[gamma]])
    offset, y_span, c_span = (0, 1023, 1023) if levels == 'full' else (64, 876, 896)
    result = []
    for i, ct, cp in codes:
        norm = [(i - offset) / y_span, (ct - 512) / c_span, (cp - 512) / c_span]
        encoded = r['matvec'](cones, norm)
        assert 0 <= min(encoded) <= max(encoded) <= 1
        if gamma == 'pq':
            light = r['matvec'](rgb, [ref['pq_decode'](v) for v in encoded])
        else:
            scene = r['matvec'](rgb, ref['hlg_scene'](encoded))
            light = ref['hlg_display'](scene)
        assert min(light) >= 0, (gamma, levels, i, ct, cp, light)
        result.append(light)
    return result


def check_ictcp_source(rows, sample, backend, codec, hardware):
    # FFV1 和软件 Main10 按低 10 位分平面，P010 按高 10 位交织存放 Ct、Cp。
    planes = [(meta, data) for meta, data in rows if meta['phase'] == 'input' and meta['format'] in (56, 35)]
    assert [meta['format'] for meta, _ in planes] == ([56, 35] if hardware else [56, 56, 56])
    if hardware and backend == 'd3d11':
        assert all(meta['resource_format'] == 104 for meta, _ in planes)
        assert len({(m['resource'], m['subresource']) for m, _ in planes}) == 1
    total = 0
    for plane, (meta, data) in enumerate(planes):
        size = sample['size'] // (2 if plane and codec == 'hevc' else 1)
        assert (meta['width'], meta['height']) == (size, size)
        indices = (1, 2) if plane and hardware else (plane,)
        pitch, block = meta['stride'], size // 4
        for y in range(4):
            expected = b''.join(struct.pack('<' + len(indices) * 'H',
                                          *(row[i] << (6 if hardware else 0) for i in indices)) * block
                                for row in sample['ictcp10'][4*y:4*y+4])
            for line in range(y * block, (y + 1) * block):
                actual = data[line * pitch:line * pitch + len(expected)]
                assert actual == expected, (backend, codec, plane, line, actual[:8], expected[:8])
            total += len(expected) * block // 2
    return total


def ictcp(directory):
    fate = ROOT / 'tools/fate'
    paths = runpy.run_path(str(ROOT / 'tools/test-color-input-paths-fate.py'))
    sample = json.loads((fate / 'samples/ictcp.json').read_text(encoding='utf-8'))
    with (fate / 'ref/ictcp-light.csv').open(encoding='utf-8', newline='') as file:
        known = list(csv.DictReader(file))
    max_codes = hdr_self_test(fate)
    white = sample['mapping_white']
    to_709 = r['matmul'](r['inv'](r['rgb_xyz']('709')), r['rgb_xyz']('2020'))
    encode = t['fixtures']['encode_srgb']
    lines, details = [], {}
    for gamma, transfer in sample['transfers'].items():
        for levels in ('limited', 'full'):
            light = ictcp_light(sample['ictcp10'], gamma, levels)
            fixed = [row for row in known if row['transfer'] == gamma and row['levels'] == levels]
            for index, (rgb, row) in enumerate(zip(light, fixed, strict=True), 1):
                assert int(row['tile']) == index
                assert all(abs(v - float(row[c + '_nits'])) < 1e-8 for v, c in zip(rgb, 'rgb'))
            mapped = hq_map_light(light, sample['source_peak'], white)
            encoded = [[encode(v) for v in rgb] for rgb in mapped]
            extended = [[v / sample['scrgb_white'] for v in r['matvec'](to_709, rgb)] for rgb in light]
            assert sum(min(rgb) < 0 for rgb in extended) == sample['extended']
            media = {}
            for codec in ('ffv1', 'hevc'):
                # FFV1 只靠 MKV 提供矩阵，Main10 还带码流 VUI。交替省略原色以验证推断。
                primaries = 'unknown' if (levels == 'full') == (codec == 'hevc') else 'bt2020'
                media[codec] = paths['lossless_tiles'](
                    sample, f'ictcp-{gamma}-{levels}-{codec}', sample['ictcp10'], levels, hevc=codec == 'hevc',
                    matrix='ictcp', primaries=primaries, transfer=transfer, directory=directory)
            for backend, hardware in sample['hardware'].items():
                select_white(backend, white)
                for case in ('ffv1-sdr', 'ffv1-null-wcg', 'hevc-sdr', 'hevc-hw-wcg', 'hevc-hw-hdr'):
                    codec = case.split('-')[0]
                    tag = f'{gamma} {levels} {backend} {case}'
                    hdr, acm = case.endswith('hdr'), case.endswith('wcg')
                    hwdec = hardware if '-hw-' in case else 'no'
                    args = ['--hwdec=' + hwdec]
                    if '-null-' in case:
                        args.append('--vf=lavfi=[null]')
                    rows, state = t['capture'](media[codec], 'ictcp-' + tag.replace(' ', '-'), backend,
                        mode='wcg' if acm else 'sdr', hdr_transfer=transfer if hdr else None, extra_args=args)
                    assert state['validation_hwdec'] == hwdec, (tag, state['validation_hwdec'])
                    count = check_ictcp_source(rows, sample, backend, codec, hwdec != 'no')
                    source, output = state['validation_source'], state['validation_filtered']
                    for params in (source, output):
                        assert (params['gamma'], params['colorlevels']) == (gamma, levels), (tag, params)
                        assert params['colormatrix'] == source['colormatrix'] and params['primaries'] == source['primaries']
                    if codec == 'hevc':
                        assert state['validation_decoder']['colormatrix'] == source['colormatrix']
                    target = state['actual_target']
                    assert target['gamma'] == ('scrgb' if hdr or acm else 'srgb')
                    if not hdr:
                        assert state['actual_settings']['hq-3fp-sdr-peak'] == white
                    frame = next(row for row in rows if row[0]['phase'] == 'present')
                    meta = frame[0]
                    assert meta['format'] == (10 if hdr or acm else 24)
                    assert meta['width'] == meta['height'] == sample['size']
                    block = sample['size'] // 4
                    actual = [t['pixel'](frame, i % 4 * block + block // 2, i // 4 * block + block // 2)
                              for i in range(len(light))]
                    assert all(math.isfinite(v) for rgb in actual for v in rgb)
                    if hdr:
                        # 沿用 HDR 线性链路的逐通道绝对／相对误差，另核对不能裁掉的负通道。
                        errors = [(abs(a - b), b, i, c) for i, rgb in enumerate(actual)
                                  for c, (a, b) in enumerate(zip(rgb, extended[i], strict=True))]
                        valid = all(e <= .00125 + .002 * abs(b) for e, b, _, _ in errors)
                        kept = sum(min(rgb) < 0 for rgb in actual)
                        valid = valid and kept == sample['extended']
                        stats = dict(negative=kept, worst_linear=max(errors))
                    else:
                        pixels = [[encode(v) for v in rgb] for rgb in actual] if acm else actual
                        errors = [(abs(round(x * 1023) - round(y * 1023)), i, c, x, y)
                                  for i, rgb in enumerate(pixels)
                                  for c, (x, y) in enumerate(zip(rgb, encoded[i], strict=True))]
                        de = [m['delta_e_2000'](m['lab_from_srgb'](rgb), m['lab_from_linear'](goal))
                              for rgb, goal in zip(pixels, mapped, strict=True)]
                        # 旧核经空滤镜时还可能误取 10000 nit，和矩阵错误分别保留记录。
                        peak = target['hq-source-peak']
                        valid = peak == sample['source_peak'] and max(errors)[0] <= max_codes and max(de) <= 1
                        stats = dict(delta_e_00=m['statistics'](de), worst_code=max(errors), source_peak=peak)
                    details[tag] = dict(**stats, hwdec=hwdec, source_values=count,
                                        matrix=source['colormatrix'], primaries=source['primaries'])
                    line = (f"{tag} matrix={source['colormatrix']} primaries={source['primaries']} "
                            f"tiles={len(actual)} reference={valid}")
                    lines.append(line)
                    print(line, flush=True)
    (OUT / 'ictcp-results.json').write_text(json.dumps(details, indent=2) + '\n', encoding='utf-8', newline='\n')
    assert lines == (fate / 'ref/ictcp').read_text(encoding='utf-8').splitlines(), details


def native_sdr():
    # 原生 3FP 的 SDR 走色度矩阵。经典整数窗口有编码边界，ACM 要保留越界的线性分量。
    fate = ROOT / 'tools/fate'
    sample = json.loads((fate / 'samples/hq-wide-sdr.json').read_text(encoding='utf-8'))
    fixture = f['fixture'](sample['transfer'], sample['matrix'])
    assert fixture['source_sha256'] == sample['source_sha256']
    assert len(fixture['samples']) == sample['samples']
    # 由两组 xy 原色与 D65 白点建立矩阵，不读取渲染器常量。
    matrix = r['matmul'](r['inv'](r['rgb_xyz']('709')), r['rgb_xyz']('2020'))
    linear = [r['matvec'](matrix, [m['srgb_decode'](v) for v in rgb]) for rgb in fixture['decoded']]
    encoded = [[t['fixtures']['encode_srgb'](min(1, max(0, v))) for v in rgb] for rgb in linear]
    margin = sample['extended_margin']
    outside = [i for i, rgb in enumerate(linear) if min(rgb) < -margin or max(rgb) > 1 + margin]
    gray = [i for i, tile in enumerate(fixture['samples']) if tile['kind'] == 'gray']
    results, lines = {}, []
    for backend in ('d3d11', 'vulkan'):
        for desktop in sample['desktops']:
            acm = desktop == 'wcg'
            rows, status = t['capture'](fixture['path'], 'native-wide-' + desktop, backend,
                size=f"{fixture['width']}x{fixture['height']}", mode=desktop)
            assert status['mode'] == ('sdr-acm' if acm else 'sdr')
            assert status['actual_settings']['hq-3fp-color'] is True
            assert status['actual_settings']['dither-depth'] in ('no', False)
            check_source(rows, fixture)
            frame = next(row for row in rows if row[0]['phase'] == 'present')
            meta = frame[0]
            assert (meta['width'], meta['height']) == (fixture['width'], fixture['height'])
            assert meta['format'] == (10 if acm else 24), meta
            observed = means(frame, fixture)
            target = linear if acm else encoded
            max_float_error = quantization = None
            if not acm:
                # 单独核实舍入前的浮点画面，防止整数半码掩盖色度跨度偏差。
                cache = next(row for row in rows if row[0]['phase'] == 'output' and row[0]['format'] == 2)
                assert (cache[0]['width'], cache[0]['height']) == (fixture['width'], fixture['height'])
                cached = means(cache, fixture)
                arithmetic, rounding = [], []
                for i, (before, after, goal) in enumerate(zip(cached, observed, encoded, strict=True)):
                    for v, a, b in zip(before, after, goal, strict=True):
                        assert math.isfinite(v)
                        clipped = min(1, max(0, v))
                        arithmetic.append((abs(clipped - b), i, v, b))
                        rounding.append((abs(clipped - a) * 1023, i, v, a))
                max_float_error = max(arithmetic)[0]
                quantization = max(rounding)[0]
                assert max_float_error <= sample['rgb10_arithmetic_error'], (backend, max(arithmetic))
                assert quantization <= .5 + 2 ** -14, (backend, max(rounding))
            lab = m['lab_from_linear'] if acm else m['lab_from_srgb']
            de = [m['delta_e_2000'](lab(a), lab(b)) for a, b in zip(observed, target, strict=True)]
            errors, excess = [], []
            for i, (actual, expected) in enumerate(zip(observed, target, strict=True)):
                for a, b in zip(actual, expected, strict=True):
                    assert math.isfinite(a)
                    # 半精度按当前量级的一格计入截断，整数按半码计入四舍五入。
                    if acm:
                        step = 2 ** max(-24, math.frexp(abs(b))[1] - 11) if b else 2 ** -24
                        limit = step + sample['linear_arithmetic_error']
                    else:
                        limit = .5 / 1023 + sample['rgb10_arithmetic_error']
                    errors.append(abs(a - b))
                    excess.append((abs(a - b) - limit, i, a, b))
            assert max(excess)[0] <= 0, (backend, desktop, max(excess))
            assert all(sum(observed[i]) < sum(observed[j]) for i, j in zip(gray, gray[1:]))
            kept = sum(min(observed[i]) < 0 or max(observed[i]) > 1 for i in outside)
            assert kept == (len(outside) if acm else 0)
            phase = 'fp16' if acm else 'rgb10'
            line = (f'{backend} {desktop} source=exact colors={len(observed)} gray={len(gray)} '
                    f'extended={kept} {phase}=ok')
            lines.append(line)
            print(line, flush=True)
            results[backend + '-' + desktop] = dict(max_error=max(errors), extended=kept,
                max_float_error=max_float_error, max_rgb10_rounding_codes=quantization,
                delta_e_00=m['statistics'](de), format=meta['format'], color_space=meta['color_space'])
    assert lines == (fate / 'ref/hq-wide-sdr').read_text(encoding='utf-8').splitlines()
    (OUT / 'native-wide-results.json').write_text(json.dumps(results, indent=2) + '\n',
                                                   encoding='utf-8', newline='\n')


def trial(fixture,kind,backend,variant,continuous,discrete):
    size=VARIANTS[variant];extra=[] if variant=='production' else ['--libplacebo-opts=lut3d_size_I=%d,lut3d_size_C=%d,lut3d_size_h=%d'%size]
    if kind=='icc':
        helper=runpy.run_path(str(ROOT/'tools/test-gpu-pipeline-icc.py'));helper['profile'].__globals__['OUT']=OUT
        icc=helper['profile']()
    else:icc=None
    options={}
    def configure(player):
        player.command('set_property','target-contrast','inf')
        options.update(player.get('libplacebo-opts'))
        for key,value in zip(('lut3d_size_I','lut3d_size_C','lut3d_size_h'),size):assert int(options[key])==value
    rows,status=t['capture'](fixture['path'],f'general-{kind}-{variant}',backend,
        size=f"{fixture['width']}x{fixture['height']}",mode='icc' if kind=='icc' else 'sdr',icc_profile=icc,extra_args=extra,
        post_configure=configure)
    check_source(rows, fixture)
    final=rows[-1];assert final[0]['format']==24 and (final[0]['width'],final[0]['height'])==(fixture['width'],fixture['height'])
    actual=means(final,fixture)
    inverse=r['inv'](m['icc_linear_transform'](icc)) if kind=='icc' else None
    lab=lambda rgb:m['lab_from_linear'](r['matvec'](inverse,[v*v for v in rgb])) if kind=='icc' else m['lab_from_srgb'](rgb)
    de00=[m['delta_e_2000'](lab(a),lab(b)) for a,b in zip(actual,continuous)]
    model_de00=[m['delta_e_2000'](lab(a),lab(b)) for a,b in zip(actual,discrete)]
    encoded=[max(abs(a-b) for a,b in zip(x,y)) for x,y in zip(actual,discrete)]
    groups={key:m['statistics']([v for v,item in zip(de00,fixture['samples']) if item['kind']==key]) for key in ('gray','near-gray','hsv','rgb-grid')}
    grays=[a for a,item in zip(actual,fixture['samples']) if item['kind']=='gray']
    result=dict(kind=kind,backend=backend,variant=variant,size=size,source_sha256=fixture['source_sha256'],source_all_integer_samples_exact=True,
        count=len(actual),continuous_delta_e_00=m['statistics'](de00),by_group=groups,
        discrete_max_encoded_error=max(encoded),discrete_delta_e_00=m['statistics'](model_de00),
        # ICC的17阶四面体表/黑点近似不等于解析矩阵；用实际ICC物理色差验收，保留编码误差。
        discrete_model_passed=max(model_de00)<.25 if kind=='icc' else max(encoded)<.004,
        discrete_acceptance='ICC物理ΔE00<0.25（包含内部ICC表近似）' if kind=='icc' else '编码值最大绝对误差<0.004',
        gray_max_encoded_channel_spread=max(max(v)-min(v) for v in grays),
        gray_luminance_monotonic=all(sum(a)<=sum(b)+1e-8 for a,b in zip(grays,grays[1:])),
        actual=actual,continuous_reference=continuous,discrete_reference=discrete,delta_e_00_by_sample=de00,
        target=status['actual_target'],options=options,production_default_verified=variant=='production')
    print('GPU',kind,backend,variant,'ΔE00',result['continuous_delta_e_00'],'表误差',max(encoded),'灰通道差',result['gray_max_encoded_channel_spread'],flush=True)
    return result


def main():
    parser=argparse.ArgumentParser();parser.add_argument('--kind',choices=['sdr','hlg','pq','icc','native-sdr','native-hdr','ictcp'],default='sdr')
    parser.add_argument('--production', action='store_true')
    parser.add_argument('--mpv', type=Path)
    args = parser.parse_args()
    if args.mpv:
        os.environ['MPV_COLOR_TEST_EXE'] = str(args.mpv.resolve(strict=True))
    if args.kind == 'ictcp':
        with tempfile.TemporaryDirectory(prefix='ictcp-', dir=OUT) as folder:
            return ictcp(Path(folder))
    if args.kind == 'native-sdr':
        return native_sdr()
    if args.kind == 'native-hdr':
        return native_hdr()
    metric_test=m['self_test'](OUT/'ciede2000testdata.txt')
    fixture=f['fixture']('arib-std-b67' if args.kind=='hlg' else 'smpte2084' if args.kind=='pq' else 'iec61966-2-1')
    results=[]
    variants={'production':VARIANTS['production']} if args.production else {key:value for key,value in VARIANTS.items() if key!='production'}
    for variant,size in variants.items():
        continuous,discrete=references(fixture,args.kind,size)
        for backend in ('d3d11','vulkan'):
            results.append(trial(fixture,args.kind,backend,variant,continuous,discrete))
            prefix='production' if args.production else 'general'
            (OUT/f'{prefix}-{args.kind}-results.json').write_text(json.dumps(dict(metric_test=metric_test,samples=fixture['samples'],trials=results),ensure_ascii=False,indent=2)+'\n',encoding='utf-8',newline='\n')
    if not all(v['discrete_model_passed'] and v['gray_luminance_monotonic'] for v in results):raise SystemExit(1)


if __name__ == '__main__':
    sys.stdout.reconfigure(newline='\n')
    main()
