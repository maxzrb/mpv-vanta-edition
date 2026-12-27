"""比较逐阶段诊断与仅交换链读回，防止探针改变被测输出。"""
import argparse, hashlib, json, os, runpy, sys, tempfile, time
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
t=runpy.run_path(str(ROOT/'tools/test-gpu-pipeline.py'))
OUT=t['OUT']


def packed(metadata,data):
    row_bytes = metadata['width'] * {10: 8, 24: 4}[metadata['format']]
    assert metadata['stride'] >= row_bytes and len(data) >= metadata['stride'] * metadata['height']
    return b''.join(data[y*metadata['stride']:y*metadata['stride']+row_bytes] for y in range(metadata['height']))


def seek_stamp(sample, frame):
    # 当前 MKV 的时间基为毫秒，正半毫秒向上取整。
    return (frame * 1000 + sample['fps'] // 2) // sample['fps'] / 1000


def ictcp_seeks(media, sample, backend, transfer, executable, *, monitor):
    # 同一个无损色板，暂停后在前几帧与片尾之间往返。普通播放进程不挂任何读回工具。
    hdr = transfer is not None
    hwdec = sample['hardware'][backend] if hdr else 'no'
    frames = sample['seek_frames' if hdr else 'sdr_seek_frames']
    size = f"{sample['size']}x{sample['size']}"
    cfg = t['CONFIGS'][backend]
    args = ['--config-dir=' + str(cfg), '--gpu-api=' + backend, '--hwdec=' + hwdec,
            '--force-window=no', '--media-controls=no', '--pause=yes', '--ao=null', '--sid=no',
            '--osd-level=0', '--osd-bar=no', '--osd-on-seek=no', '--osc=no', '--gpu-shader-cache=no',
            '--geometry=' + size, '--autofit=' + size, '--autofit-smaller=' + size, '--loop-file=inf',
            '--script-opts-append=color-target-pipeline=hq']
    name = media.stem + ('' if hdr else '-sdr') + '-' + backend + '-' + monitor
    probe = None
    if monitor == 'pipeline':
        player, probe = t['pipeline']['api']['create_player'](
            args, name, idle=True, executable=executable, probe=t['pipeline']['Probe'](backend))
    elif monitor == 'present':
        reader = 'gpu-readback-vulkan.py' if backend == 'vulkan' else 'gpu-readback.py'
        player, probe = runpy.run_path(str(ROOT / 'tools' / reader))['create_player'](
            args, name, idle=True, executable=executable)
    else:
        player = t['pipeline']['api']['Player'](args, name, executable=executable)
    hashes = []
    try:
        def send(*args):
            result = player.command(*args)
            assert result['error'] == 'success', (args, result)

        send('loadfile', str(media), 'replace')
        player.wait_video()
        send('set_property', 'user-data/display-info', {
            'uid': 'pipeline-software', 'hdr-status': 'on' if hdr else 'off', 'hdr-supported': hdr,
            **({'bit-depth': 10} if hdr else {}),
            'max-luminance': 1000 if transfer == 'arib-std-b67' else 10000 if hdr else 80, 'min-luminance': 0})
        send('set_property', 'user-data/display-color', {
            'mode': 'hdr' if hdr else 'sdr', 'identity': 'pipeline-software', 'sdr_white_nits': sample['scrgb_white']})
        send('set_property', 'pause', False)
        t['output']['wait'](player, lambda s: s['mode'] == ('hdr-scrgb' if hdr else 'sdr'))
        send('set_property', 'pause', True)
        for index, frame in enumerate(frames, 1):
            stamp = seek_stamp(sample, frame)
            if monitor == 'present':
                probe.script.exports_sync.arm(index)
            send('seek', stamp, 'absolute+exact')
            deadline = time.monotonic() + 10
            while player.get('seeking') or player.get('time-pos') != stamp or not player.get('pause'):
                assert time.monotonic() < deadline, (name, index, stamp, player.get('time-pos'))
                time.sleep(.01)
            player.get('vo-passes')
            assert player.get('hwdec-current') == hwdec
            assert player.get('video-target-params/gamma') == ('scrgb' if hdr else 'srgb')
            if monitor == 'plain':
                continue
            if monitor == 'pipeline':
                # 复现逐阶段读回的同帧第二次精确定位，跨 16 次重用同一设备与命令池。
                rows = probe.read(player)
                meta, data = next(row for row in rows if row[0]['phase'] == 'present')
                assert player.get('time-pos') == stamp, (name, index, stamp)
            else:
                meta, data = probe.results.get(timeout=10)
            assert 'error' not in meta and meta['capture'] == index, meta
            assert (meta['format'], meta['width'], meta['height']) == (10 if hdr else 24, sample['size'], sample['size'])
            hashes.append(hashlib.sha256(packed(meta, data)).digest())
    finally:
        player.close()
        if probe:
            probe.close()
    assert player.process.returncode == 0, (name, player.process.returncode)
    log = player.log.read_text(encoding='utf-8', errors='replace')
    errors = [line for line in log.splitlines() if 'VK_ERROR_' in line or 'Failed presenting frame' in line
              or 'DXGI_ERROR_' in line or 'Lua error:' in line or '[f]' in line]
    assert not errors, (name, errors[:3])
    return hashes


def compare_seeks(media, sample, backend, transfer, executable):
    args = (media, sample, backend, transfer, executable)
    ictcp_seeks(*args, monitor='plain')
    hashes = ictcp_seeks(*args, monitor='present')
    stages = ictcp_seeks(*args, monitor='pipeline')
    count = len(sample['seek_frames' if transfer else 'sdr_seek_frames'])
    # 48 帧的码值相同，既要逐次相等，也要排除回看时随帧号漂移。
    assert len(set(hashes)) == 1, (media.stem, backend, '提交帧随定位变化')
    matched = sum(a == b for a, b in zip(hashes, stages, strict=True))
    return f'plain={count} present={len(hashes)} stages={len(stages)} stages-exact={matched}'


def seek_invariance(executable):
    fate = ROOT / 'tools/fate'
    sample = json.loads((fate / 'samples/ictcp.json').read_text(encoding='utf-8'))
    paths = runpy.run_path(str(ROOT / 'tools/test-color-input-paths-fate.py'))
    lines = []
    with tempfile.TemporaryDirectory(prefix='seek-ictcp-', dir=OUT) as folder:
        for gamma, transfer in sample['transfers'].items():
            for levels in ('limited', 'full'):
                media = paths['lossless_tiles'](sample, f'seek-{gamma}-{levels}', sample['ictcp10'], levels,
                    matrix='ictcp', primaries='unknown' if levels == 'full' else 'bt2020',
                    transfer=transfer, directory=Path(folder))
                for backend in sample['hardware']:
                    if backend not in t['CONFIGS']:
                        t['CONFIGS'][backend] = t['output']['create_config'](
                            'pipeline-seek-' + backend, exclude_scripts=t['EXCLUDED'])
                    cases = [('', transfer)]
                    if gamma == 'pq' and levels == 'limited':
                        cases.append((' sdr-soft', None))
                    for route, trc in cases:
                        result = compare_seeks(media, sample, backend, trc, executable)
                        line = f'{backend} {gamma} {levels}{route} {result}'
                        print(line, flush=True)
                        lines.append(line)
    assert lines == (fate / 'ref/ictcp-seek').read_text(encoding='utf-8').splitlines(), lines


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ictcp-seek', action='store_true')
    parser.add_argument('--mpv', type=Path, default=os.environ.get('MPV_COLOR_TEST_EXE', ROOT / 'mpv.exe'))
    args = parser.parse_args()
    executable = args.mpv.resolve(strict=True)
    if args.ictcp_seek:
        return seek_invariance(executable)
    results=[]
    media,_=t['fixtures']['fixture']('probe-invariance',12,9,False,True)
    for backend in ('d3d11','vulkan'):
        rows,status=t['capture'](media,'probe-invariance',backend,executable=executable)
        stage=next(r for r in rows if r[0]['phase']=='present')
        cfg=t['capture'].__globals__['CONFIGS'][backend]
        api=runpy.run_path(str(ROOT/('tools/gpu-readback-vulkan.py' if backend=='vulkan' else 'tools/gpu-readback.py')))
        p,probe=api['create_player'](['--config-dir='+str(cfg),'--gpu-api='+backend,'--hwdec=no','--ao=null','--pause=yes',
            '--sid=no','--osd-level=0','--osd-bar=no','--osd-on-seek=no','--osc=no','--gpu-shader-cache=no',
            '--geometry=256x256','--autofit=256x256','--autofit-smaller=256x256','--loop-file=inf',
            '--script-opts-append=color-target-pipeline=hq'],'probe-baseline-'+backend,idle=True,executable=executable)
        try:
            # 与逐阶段读回保持相同的目标设置和挂载顺序，仅更换读回层级。
            p.command('loadfile',str(media))
            p.wait_video()
            p.command('set_property','user-data/display-info',{'uid':'pipeline-software','hdr-status':'off','hdr-supported':False,'max-luminance':80,'min-luminance':0})
            p.command('set_property','user-data/display-color',{'mode':'wcg','identity':'pipeline-software','sdr_white_nits':80})
            p.command('set_property','pause',False)
            t['output']['wait'](p,lambda s:s['mode']=='sdr-acm')
            time.sleep(.5)
            frame=probe.read(p)
            assert frame.meta['format']==10
            assert packed(*stage)==packed(frame.meta,frame.data),'逐阶段诊断改变实际输出'
            results.append(dict(backend=backend,all_rgba_pixels_exact=True,pixels=65536))
            print('PASS',backend,'诊断前后全部 RGBA 像素逐字节相等',flush=True)
        finally:p.close();probe.close()
    (OUT/'readback-invariance.json').write_text(json.dumps(results,ensure_ascii=False,indent=2)+'\n',encoding='utf-8',newline='\n')


if __name__ == '__main__':
    sys.stdout.reconfigure(newline='\n')
    main()
