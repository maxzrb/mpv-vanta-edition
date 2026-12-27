"""同素材、同窗口与显示条件的三轮实际播放对比；每轮预热后采样至少 20 秒。"""
import argparse, hashlib, json, time, runpy, re, statistics
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'tmp/modernization/optimization-20261005'
helper=runpy.run_path(str(ROOT/'tools/validate-modernization.py'))
Player, cpu_seconds=helper['Player'],helper['process_cpu_seconds']
def run(verify_direct=False, cb1_media=None, executable=None, output=OUT, hq_media=None,
        cache_reference=None):
    output.mkdir(parents=True, exist_ok=True)
    rows=[]
    cases=[('direct','d3d11va','Performance-Balanced',[]),
           ('copy','d3d11va-copy','Performance-Balanced',[]),
           ('high-quality','d3d11va','Performance-HighQuality',[])]
    if verify_direct: cases=cases[:1]
    dovi_media=cb1_media or hq_media
    if dovi_media:
        # CB1 只改变纹理传输。HQ 在直采下只改变保护开关，测试本身不修改用户偏好。
        common=['--hdr-compute-peak=no',
            '--libplacebo-opts=lut3d_size_I=96,lut3d_size_C=64,lut3d_size_h=256',
            '--no-audio','--no-sub','--no-border','--focus-on=never','--media-controls=no','--load-scripts=no',
            '--gpu-shader-cache-dir='+str(output/'cache')]
        if cb1_media:
            cases=[('cb1-'+path,'d3d11va','Performance-HighQuality',common+[
                '--d3d11va-zero-copy='+enabled,'--cb1-sdr=yes','--cb1-stability=yes',
                '--target-trc=gamma2.4','--target-peak=100','--hdr-reference-white=100',
                '--target-contrast=auto','--target-colorspace-hint=no']) for path,enabled in [('direct','yes'),('copy','no')]]
        else:
            cases=[('hq-'+path,'d3d11va','Performance-HighQuality',common+[
                '--d3d11va-zero-copy=yes','--cb1-stability='+enabled,
                '--hq-3fp-color=yes','--hq-3fp-sdr-peak=200','--hdr-reference-white=120',
                '--target-contrast=inf','--target-colorspace-hint=yes','--dither-depth=no',
                '--d3d11-output-format=rgb10_a2','--d3d11-output-csp=srgb'])
                for path,enabled in [('guard','yes'),('raw','no')]]
            if cache_reference:
                # 同一片源和保护设置，切换两份核心。重复刷新时由 mpv 自行决定是否使用缓存。
                memory=runpy.run_path(str(ROOT/'tools/test-filter-gpu-memory.py'))['GPUProcessMemory']
                cache_options=cases[0][3]+['--video-sync=display-resample','--interpolation=no']
                cases=[(key,'d3d11va',cases[0][2],cache_options) for key in ('hq-before','hq-after')]
    for trial in range(1,4):
        # 交替次序，减小温度及缓存对单一候选的偏差。
        for name,hwdec,profile,extra in cases if trial%2 else list(reversed(cases)):
            binary=cache_reference if name=='hq-before' else executable
            p=Player(['--no-config','--include='+str(ROOT/'portable_config/profiles.conf'),'--profile='+profile,
                '--vo=gpu-next','--gpu-api=d3d11','--hwdec='+hwdec,'--d3d11va-zero-copy=no',
                '--ao=wasapi','--mute=yes','--geometry=1920x1080','--autofit=1920x1080',
                '--osc=no','--osd-level=0','--target-prim=bt.709','--target-trc=srgb',
                '--treat-srgb-as-power22=no','--hdr-contrast-recovery=0','--loop-file=inf',
                *extra,str(dovi_media or OUT/'performance-2160.mkv')],f'{"verify" if verify_direct else "performance"}-{name}-{trial}',
                executable=binary, cwd=output)
            counter=None
            try:
                if cache_reference:counter=memory(p.process.pid)
                p.wait_video();time.sleep(5)
                keys=['frame-drop-count','decoder-frame-drop-count','mistimed-frame-count','vo-delayed-frame-count']
                if dovi_media:
                    keys+=['video-presented-frame-count','video-decoded-frame-count']
                before={k:p.get(k) for k in keys}; wall=time.monotonic(); c0=cpu_seconds(p.process)
                start=p.get('time-pos');last=start;advance=0;samples=[];duration=p.get('duration')
                while time.monotonic()-wall<20:
                    time.sleep(.5);now=p.get('time-pos')
                    if now is not None and last is not None:
                        delta=now-last
                        if delta<-.5:delta+=duration
                        advance+=max(0,delta)
                    last=now
                    sample={'wall':time.monotonic()-wall,'media':now}
                    if verify_direct: sample['drops']=p.get('frame-drop-count') or 0
                    if dovi_media:
                        passes=p.get('vo-passes')['fresh']
                        desc=passes[0]['desc']
                        assert desc.startswith('map frame (hwdec)'),desc
                        direct='[D3D11VA direct]' in desc
                        assert direct==(name!='cb1-copy'),desc
                        sample['transfer']=desc
                        target=p.get('video-target-params')
                        assert target.get('cb1-mapping')==('sdr' if cb1_media else None), target
                        guard='cb1' if cb1_media else 'hq' if name!='hq-raw' else None
                        assert target.get('dovi-stability')==guard, target
                        sample.update(map_ns=passes[0]['avg'],gpu_ns=sum(item['avg'] for item in passes))
                        if counter:
                            sample.update(gpu_memory_mib=counter.sample(),synced=p.get('display-sync-active'))
                    samples.append(sample)
                elapsed=time.monotonic()-wall
                row={'case':name,'trial':trial,'hwdec':hwdec,'actual_hwdec':p.get('hwdec-current'),
                     'profile':profile,'sample_seconds':elapsed,'media_advance':advance,
                     'clock_ratio':advance/elapsed,'cpu_core_percent':100*(cpu_seconds(p.process)-c0)/elapsed,
                     'counters':{k:(p.get(k) or 0)-(before[k] or 0) for k in keys},
                     'vo_passes':p.get('vo-passes'),'output':p.get('video-target-params'),
                     'video_output':p.get('video-out-params'),'audio':p.get('audio-out-params'),
                     'samples':samples}
                if counter:
                    assert p.command('set_property','pause',True)['error']=='success'
                    assert p.command('seek',6,'absolute+exact')['error']=='success'
                    deadline=time.monotonic()+10
                    while p.get('seeking') or abs((p.get('time-pos') or 0)-6)>.05:
                        assert time.monotonic()<deadline,'未定位到相同暂停画面'
                        time.sleep(.01)
                    row['paused_gpu_memory_mib']=counter.sample()
                    row['paused_target']=p.get('video-target-params')
                rows.append(row); print(json.dumps({k:row[k] for k in ['case','trial','clock_ratio','cpu_core_percent','counters']},ensure_ascii=False),flush=True)
            finally:
                p.close()
                if counter:counter.close()
            log=p.log.read_text(encoding='utf-8',errors='replace')
            rows[-1]['errors']=[line for line in log.splitlines() if '[e]' in line or '[f]' in line]
            rows[-1]['audio_underruns']=[line for line in log.splitlines() if re.search(r'underrun|underflow',line,re.I)]
            if verify_direct:
                row=rows[-1]
                assert .98<row['clock_ratio']<1.02 and not row['errors'] and not row['audio_underruns'],row
                counts=[before['frame-drop-count'] or 0]+[s['drops'] for s in row['samples']]
                streak=0
                for a,b in zip(counts,counts[1:]):
                    streak=streak+1 if b>a else 0
                    assert streak<4,'连续两秒仍增加掉帧，不推广默认'
            filename='direct-stability-results.json' if verify_direct else 'performance-results.json'
            if dovi_media:
                assert row['actual_hwdec']=='d3d11va' and not row['errors'],row['errors'][:2]
                wanted='gamma2.4' if cb1_media else 'srgb'
                assert abs(row['clock_ratio']-1)<.02 and row['output']['gamma']==wanted
                assert row['video_output']['colormatrix']=='dolbyvision'
                filename='cb1-transfer-results.json' if cb1_media else 'hq-guard-results.json'
                if cache_reference:filename='hq-cache-results.json'
                with (Path(binary or ROOT/'mpv.exe').parent/'mpv-core.dll').open('rb') as core:
                    row['core_sha256']=hashlib.file_digest(core, 'sha256').hexdigest()
                for key in ('map_ns','gpu_ns'):
                    row[key]=statistics.median(s[key] for s in samples)
            (output/filename).write_text(json.dumps(rows,ensure_ascii=False,indent=2),encoding='utf-8')
    print('DONE',len(rows),flush=True)
if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    group=parser.add_mutually_exclusive_group()
    group.add_argument('--verify-direct',action='store_true')
    group.add_argument('--cb1-media',type=lambda p:Path(p).resolve(strict=True))
    group.add_argument('--hq-dovi-media',type=lambda p:Path(p).resolve(strict=True))
    parser.add_argument('--mpv',type=lambda p:Path(p).resolve(strict=True))
    parser.add_argument('--cache-reference',type=lambda p:Path(p).resolve(strict=True))
    parser.add_argument('--output',type=lambda p:Path(p).resolve(),default=OUT)
    args=parser.parse_args()
    if args.cache_reference and not args.hq_dovi_media:
        parser.error('--cache-reference 仅适用于 --hq-dovi-media')
    run(args.verify_direct,args.cb1_media,args.mpv,args.output,args.hq_dovi_media,args.cache_reference)
