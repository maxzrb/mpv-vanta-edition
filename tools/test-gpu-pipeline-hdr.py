"""逐阶段灰阶、广色域、HDR 数学与线性缩小独立参考。"""
import json,runpy,math,struct,subprocess
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
test=runpy.run_path(str(ROOT/'tools/test-gpu-pipeline.py'))
OUT=test['OUT'];pixel=test['pixel'];capture=test['capture'];output=test['output']
hdr=output['hdr'];hdr['fixture'].__globals__['OUT']=OUT
ref=output['reference']


def stages(rows):return [r for r in rows if r[0]['phase'] in ('output','present')]


def reference_case(backend,kind):
    if kind=='pq':
        colors=[(ref['pq_encode'](v),)*3 for v in [0,.01,1,10,80,100,203,1000]]
        colors += [tuple(ref['pq_encode'](v) for v in rgb) for rgb in [(100,0,0),(0,100,0),(0,0,100),(1000,1000,1000),(4000,4000,4000),(10000,10000,10000),(80,203,1000),(10,20,30)]]
        transfer='smpte2084'
    else:
        colors=[(v,)*3 for v in [0,.01,.05,.1,.25,.5,.75,1]]+[(.75,0,0),(0,.75,0),(0,0,.75),(.75,.5,.25),(.5,.75,.25),(.25,.5,.75),(.5,.5,.5),(.75,.75,.75)]
        transfer='arib-std-b67' if kind=='hlg' else 'iec61966-2-1'
    media,decoded=hdr['fixture']('stage-'+kind,colors,transfer)
    expected=[]
    for rgb in decoded:
        if kind=='pq':linear=[ref['pq_decode'](v)/80 for v in rgb]
        elif kind=='hlg':linear=[v/80 for v in ref['hlg_reference'](rgb,1000)]
        else:linear=[output['sdr_linear'](v) for v in rgb]
        expected.append([sum(a*b for a,b in zip(row,linear)) for row in hdr['MATRIX']])
    rows,status=capture(media,'stage-'+kind,backend,hdr_transfer=transfer if kind!='wide' else None)
    errors=[];values=[]
    for row in stages(rows):
        assert row[0]['format']==10,row[0]
        actual=[pixel(row,i%4*64+32,i//4*64+32) for i in range(16)]
        differences=[abs(a-b) for rgb,target in zip(actual,expected) for a,b in zip(rgb,target)]
        limits=[.00125+.002*abs(v) for rgb in expected for v in rgb]
        assert all(e<=limit for e,limit in zip(differences,limits)),(kind,backend,actual,expected,differences)
        errors.append(max(differences));values.append(actual)
    assert any(v<0 for rgb in values[-1] for v in rgb),'广色域负分量被截断'
    assert values[0]==values[-1],'中间至交换链额外改变色块'
    return dict(test=kind,backend=backend,stage_max_errors=errors,expected=expected,observed=values[-1],negative_preserved=True,
                high_value_preserved=max(v for rgb in values[-1] for v in rgb)>1 if kind!='wide' else None,software_mode=status['mode'])


def gray_case(backend):
    media=output['png']('stage-gray',1024,64,lambda x,y:(round(x/1023*65535),)*3)
    rows,status=capture(media,'stage-gray',backend,size='1024x64')
    expected=[output['sdr_linear'](round(x/1023*65535)/65535) for x in range(1024)]
    errors=[]
    for row in stages(rows):
        if row[0]['format']==11:
            actual=[pixel(row,x,32)[0] for x in range(1024)]
            assert actual==[round(x/1023*65535)/65535 for x in range(1024)],'上传重排丢失 RGB16 源精度'
            continue
        assert row[0]['format']==10
        actual=[pixel(row,x,32)[0] for x in range(1024)]
        assert len(set(actual))==1024
        error=max(abs(a-b) for a,b in zip(actual,expected));assert error<.00125,error
        errors.append(error)
    return dict(test='1024-gray',backend=backend,stage_max_errors=errors,unique_levels=1024)


def scale_case(backend):
    media=output['png']('stage-checker',1024,256,lambda x,y:(65535 if x%2 else 0,)*3)
    rows,status=capture(media,'stage-checker',backend,size='512x128')
    final=stages(rows)[-1]
    values=[pixel(final,x,64)[0] for x in range(64,448)]
    assert max(abs(v-.5) for v in values)<.002,values[:8]
    return dict(test='linear-downscale',backend=backend,maximum_error=max(abs(v-.5) for v in values),
                graph=[{'phase':m['phase'],'format':m['format'],'size':[m['width'],m['height']]} for m,b in rows])


FATE = ROOT / 'tools/fate'
GRAY = json.loads((FATE / 'samples/hq-dense-gray.json').read_text(encoding='utf-8'))


def linear_ramp(rows, encoded):
    # 一次写成 FP16 后，同尺寸的后续写回和交换链不能再损失灰阶。
    width, height = GRAY['size']
    expected = [output['sdr_linear'](v) for v in encoded]
    first = None
    errors, lightness_errors, unique = [], [], []

    def lightness(v):
        return 116 * v**(1/3) - 16 if v > 216/24389 else 24389/27 * v

    for row in stages(rows):
        meta = row[0]
        if meta['format'] == 11:
            continue
        assert (meta['format'], meta['width'], meta['height']) == (10, width, height)
        rgb = [pixel(row, i % width, i // width) for i in range(len(encoded))]
        if first is None:
            first = rgb
        assert rgb == first, '中间写回与交换链不一致'
        separated = [(i, v) for i, v in enumerate(rgb) if v[0] != v[1] or v[0] != v[2]]
        if separated:
            worst = max(separated, key=lambda item: max(item[1]) - min(item[1]))
            raise AssertionError(('中性灰通道分离', len(separated), worst, separated[:4],
                                  [len(set(ch)) for ch in zip(*rgb)]))
        values = [v[0] for v in rgb]
        assert all(a <= b for a, b in zip(values, values[1:])), '灰阶出现逆序'
        error = max(abs(a - b) for a, b in zip(values, expected, strict=True))
        # 以相邻半精度表示数的间距覆盖向零取整，另留与广色域 SDR 相同的 FP32 运算预算。
        for i, (value, target) in enumerate(zip(values, expected, strict=True)):
            spacing = 2.0 ** max(-24, math.frexp(target)[1] - 11) if target else 2.0 ** -24
            assert abs(value - target) <= spacing + GRAY['linear_arithmetic_error'], (i, value, target)
        de = max(abs(lightness(a) - lightness(b)) for a, b in zip(values, expected, strict=True))
        assert de < .1 and error < .00125, (de, error)
        errors.append(error)
        lightness_errors.append(de)
        unique.append(len(set(values)))
    assert len(errors) >= 2 and rows[-1][0]['phase'] == 'present' and rows[-1][0]['format'] == 10
    return errors, lightness_errors, unique


def dense_gray_case(backend, executable=None):
    width, height = GRAY['size']
    low, high = GRAY['rgb16']
    assert high - low + 1 == width * height
    media = output['png']('stage-gray16-all', width, height, lambda x, y: (low + y * width + x,) * 3)
    rows, status = capture(media, 'stage-gray16-all', backend, size=f'{width}x{height}', executable=executable)
    assert status['mode'] == 'sdr-acm'
    encoded = [i / 65535 for i in range(low, high + 1)]
    sources = [row for row in rows if row[0]['format'] == 11]
    assert sources, '缺少整数 RGB16 纹理'
    for row in sources:
        assert (row[0]['width'], row[0]['height']) == (width, height)
        assert all(pixel(row, i % width, i // width) == (v, v, v) for i, v in enumerate(encoded)), 'RGB16 上传丢码'
    errors, lightness_errors, unique = linear_ramp(rows, encoded)
    return dict(test='65536-gray', backend=backend, stage_max_errors=errors, stage_max_delta_L=lightness_errors,
                stage_unique_linear_levels=unique, source_16bit_all_codes_exact=True, reference_passed=True)


def hdr_709_case():
    media,decoded=test['fixtures']['fixture']('stage-pq709',16,1,False,False,transfer='smpte2084')
    rows,status=capture(media,'stage-pq709','d3d11',hdr_transfer='smpte2084')
    expected=[[ref['pq_decode'](v)/80 for v in rgb] for rgb in decoded]
    errors=[]
    for row in stages(rows):
        actual=[pixel(row,i%4*64+32,i//4*64+32) for i in range(16)]
        diff=[abs(a-b) for rgb,target in zip(actual,expected) for a,b in zip(rgb,target)]
        limits=[.00125+.002*abs(v) for rgb in expected for v in rgb]
        assert all(e<=limit for e,limit in zip(diff,limits)),(actual,expected,diff)
        errors.append(max(diff))
    return dict(test='pq-bt709',backend='d3d11',stage_max_errors=errors,source_gamut='bt.709')


def rgb_case(backend):
    colors=test['fixtures']['COLORS']
    media=output['png']('stage-rgb16',256,256,lambda x,y:tuple(round(v*65535) for v in colors[y//64*4+x//64]))
    rows,status=capture(media,'stage-rgb16',backend)
    expected=[[output['sdr_linear'](round(v*65535)/65535) for v in rgb] for rgb in colors]
    errors=[];checked=False
    for row in stages(rows):
        actual=[pixel(row,i%4*64+32,i//4*64+32) for i in range(16)]
        if row[0]['format']==11:
            assert actual==[tuple(round(v*65535)/65535 for v in rgb) for rgb in colors]
            checked=True;continue
        diff=max(abs(a-b) for rgb,target in zip(actual,expected) for a,b in zip(rgb,target));assert diff<.00125,diff
        errors.append(diff)
    assert checked,'未捕获真实 RGB16 上传重排'
    return dict(test='rgb16-colors',backend=backend,source_rgb_channels_exact=True,stage_max_errors=errors)


def video_gray12_case(backend, executable=None):
    low, high = GRAY['yuv12']
    count = high - low + 1
    w, h = GRAY['size']
    luma = [min(i, count-1) + low for i in range(w*h)]
    raw=struct.pack('<'+'H'*(w*h),*luma)+struct.pack('<H',2048)*(w*h*2)
    raw_path=OUT/'gray12-tv.yuv';raw_path.write_bytes(raw*48)
    media=OUT/'gray12-tv.mkv'
    subprocess.run([str(ROOT/'runtimes/ffmpeg/ffmpeg.exe'),'-hide_banner','-loglevel','error','-y','-f','rawvideo',
        '-pixel_format','yuv444p12le','-video_size',f'{w}x{h}','-framerate','24','-color_range','tv',
        '-colorspace','bt709','-color_primaries','bt709','-color_trc','bt709','-i',str(raw_path),'-c:v','ffv1',str(media)],check=True,timeout=20)
    rows,status=capture(media, 'video-gray12', backend, size=f'{w}x{h}', executable=executable)
    sources=[r for r in rows if r[0]['phase']=='input' and r[0]['format']==56]
    assert len(sources)==3
    for plane,(m,b) in enumerate(sources):
        visible=b''.join(b[y*m['stride']:y*m['stride']+w*2] for y in range(h))
        assert visible==raw[plane*w*h*2:(plane+1)*w*h*2]
    def ramp(row):
        data = [pixel(row, i % w, i // w)[0] for i in range(count)]
        assert all(a <= b for a, b in zip(data, data[1:])), '灰阶出现逆序'
        return data

    # BT.709 SDR 的目标是保留原码。普通窗口写出归一化码值，ACM 按 sRGB 解到线性光。
    # 与现有 HQ 12 位色块参考相同，此处用全部合法 12 位输入直接算，不经过 RGB10 取整。
    assert status['mode'] == 'sdr-acm' and status['actual_settings']['hq-3fp-color'] is True
    assert rows[-1][0]['format'] == 10
    encoded = [i / (count - 1) for i in range(count)]
    errors, _, unique = linear_ramp(rows, encoded)
    classic, state = capture(media, 'video-gray12-sdr', backend, size=f'{w}x{h}', mode='sdr', executable=executable)
    assert state['mode'] == 'sdr' and classic[-1][0]['format'] == 24
    code_error = max(abs(v - x) for v, x in zip(ramp(classic[-1]), encoded))
    assert code_error <= .5 / 1023 + 1e-6, code_error

    # 缩小时单独核对 BT.1886 工作域。首次写回按 203 nit 为单位，参考白为 80 nit。
    scaled, _ = capture(media, 'video-gray12-downscale', backend, size=f'{w//2}x{h//2}', executable=executable)
    first = next(row for row in scaled if row[0]['phase'] == 'output' and row[0]['format'] == 10
                 and (row[0]['width'], row[0]['height']) == (w, h))
    working = max(abs(v * 203 / 80 - x ** 2.4) for v, x in zip(ramp(first), encoded))
    assert working < .00125, working
    return dict(test='12bit-TV-all-gray',backend=backend,input_legal_gray_levels=count,output_unique_levels=unique[-1],
                max_linear_error=max(errors),max_sdr_code_error=code_error,bt1886_working_error=working,integer_source_exact=True)


def dense_fate(executable):
    lines = []
    for backend in ('d3d11', 'vulkan'):
        rgb = dense_gray_case(backend, executable)
        yuv = video_gray12_case(backend, executable)
        counts = [('rgb16', rgb['stage_unique_linear_levels'][-1]),
                  ('yuv12', yuv['output_unique_levels'])]
        for name, levels in counts:
            low, high = GRAY[name]
            line = f'{backend} {name} source={high - low + 1} linear={levels} monotone=yes copies=exact'
            lines.append(line)
            print(line, flush=True)
    assert lines == (FATE / 'ref/hq-dense-gray').read_text(encoding='utf-8').splitlines()


def main():
    results=[]
    for backend in ('d3d11','vulkan'):
        for kind in ('wide','pq','hlg'):
            row=reference_case(backend,kind);results.append(row);print('PASS',backend,kind,max(row['stage_max_errors']),flush=True)
        row=gray_case(backend);results.append(row);print('PASS',backend,'gray',max(row['stage_max_errors']),flush=True)
        row=scale_case(backend);results.append(row);print('PASS',backend,'scale',row['maximum_error'],flush=True)
        row=dense_gray_case(backend);results.append(row);print('PASS',backend,'65536 gray',max(row['stage_max_errors']),row['stage_unique_linear_levels'],flush=True)
        row=rgb_case(backend);results.append(row);print('PASS',backend,'RGB16 全通道',max(row['stage_max_errors']),flush=True)
        row=video_gray12_case(backend);results.append(row);print('PASS',backend,'12bit TV gray',row['output_unique_levels'],row['max_linear_error'],flush=True)
    row=hdr_709_case();results.append(row);print('PASS PQ 709',max(row['stage_max_errors']),flush=True)
    (OUT/'pipeline-hdr-results.json').write_text(json.dumps(results,ensure_ascii=False,indent=2)+'\n',encoding='utf-8',newline='\n')


if __name__ == '__main__':
    import argparse
    import sys
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dense-gray', action='store_true')
    parser.add_argument('--mpv', type=Path)
    args = parser.parse_args()
    if args.dense_gray:
        sys.stdout.reconfigure(newline='\n')
        dense_fate(args.mpv.resolve(strict=True) if args.mpv else None)
    elif args.mpv:
        parser.error('--mpv 仅用于 --dense-gray')
    else:
        main()
