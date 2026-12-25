"""验证12-bit 4:4:4 AV1的自动软解事务、精确跳转和手动解码选择。"""
import json,runpy,time,shutil
from pathlib import Path
root=Path(__file__).resolve().parents[1];out=root/'tmp/modernization/performance-lossless-20261010'
out.mkdir(parents=True,exist_ok=True)
Player=runpy.run_path(str(root/'tools/validate-modernization.py'))['Player']
config=runpy.run_path(str(root/'tools/isolated-config.py'))['create_config']('performance-lifecycle',exclude_scripts=[
    'simple-mpv-webui','mpv-torrserver.lua','manager.lua','display-rate.lua',
    'sponsorblock_minimal.lua','thumbfast.lua','autoload.lua','window-size-position.lua','window-foreground.lua'])
import argparse
parser=argparse.ArgumentParser()
parser.add_argument('media',type=Path)
parser.add_argument('--mpv',type=Path,default=root/'mpv.exe')
parser.add_argument('--reserve',type=int,default=-1)
parser.add_argument('--processors',type=int,help='测试进程的已知逻辑处理器数，默认取当前进程亲和性')
args=parser.parse_args()
if args.processors is not None:
    cores=args.processors
else:
    import ctypes
    kernel=runpy.run_path(str(root/'tools/benchmark-av1-scheduling.py'))['kernel']
    allowed,system=ctypes.c_size_t(),ctypes.c_size_t()
    assert kernel.GetProcessAffinityMask(-1,ctypes.byref(allowed),ctypes.byref(system))
    cores=allowed.value.bit_count()
expected=max(1,min(32,cores-max(args.reserve,0)))
regular=min(4,max(1,cores-(min(4,cores//4) if args.reserve<0 else args.reserve)))
extra=['--script-opts-append=decode-performance-thread_ladder_reserve='+str(args.reserve)]
media=args.media.resolve()
p=Player(['--config-dir='+str(config),'--pause=yes','--start=10','--ao=null','--no-ytdl','--sid=no',
          '--geometry=1280x720',*extra,str(media)],'performance-auto-lifecycle',executable=args.mpv.resolve())
rows=[]
def wait(pred):
    deadline=time.monotonic()+30
    while time.monotonic()<deadline:
        if pred():return
        time.sleep(.1)
    raise AssertionError({'status':p.get('user-data/decode-performance'),'options':p.get('vd-lavc-o'),'params':p.get('video-params')})
def state(name):
    row={'phase':name,**{k:p.get(k) for k in ['path','time-pos','hwdec','hwdec-current','vd-lavc-threads','vd-lavc-o','vd-lavc-dav1d-frame-delay','video-params','user-data/decode-performance']}}
    rows.append(row);print(json.dumps(row,ensure_ascii=False),flush=True)
try:
    wait(lambda:(p.get('video-params') or {}).get('pixelformat') == 'yuv444p12'
         and p.get('vd-lavc-threads') == expected and not p.get('seeking'))
    wait(lambda:p.get('user-data/decode-performance/state')=='软解并行')
    state('auto-fallback')
    assert rows[-1]['hwdec-current']=='no' and rows[-1]['vd-lavc-o']=={}
    assert rows[-1]['user-data/decode-performance']['logical-processors']==cores
    delay=expected if expected>2 else 0
    assert rows[-1]['vd-lavc-dav1d-frame-delay']==delay
    assert rows[-1]['user-data/decode-performance'].get('frame_delay',0)==delay
    # 3840×2160、每像素 6 字节、47.952 帧/秒，在 512 MiB 预算内可容纳 10 帧。
    params=rows[0]['video-params']
    if (params['w'],params['h'])==(3840,2160) and abs((p.get('container-fps') or 0)-48000/1001)<.001:
        p.command('script-message','decode-performance-catchup','on')
        wait(lambda:p.get('user-data/decode-performance/catchup-enabled') is True)
        for mode,limit in ((False,3),(True,10),(False,3)):
            position=p.get('time-pos')
            p.command('script-message','decode-performance-reference','yes' if mode else 'no')
            wait(lambda:p.get('user-data/decode-performance/catchup-active') is mode)
            assert p.get('vd-queue-max-bytes')==512*1024*1024
            assert p.get('vd-queue-max-samples')==p.get('user-data/decode-performance/pool-samples')==limit
            assert p.get('pause') and p.get('time-pos')==position
            p.command('set_property','pause',False)
            wait(lambda:p.get('video-queue-max-samples')==limit and p.get('time-pos')>position)
            p.command('set_property','pause',True)
        p.command('script-message','decode-performance-catchup','off')
        wait(lambda:p.get('user-data/decode-performance/catchup-enabled') is False)
    p.command('set_property','pause',False)
    wait(lambda:(p.get('time-pos') or 0)>rows[0]['time-pos']+2)
    p.command('set_property','pause',True)
    state('auto-fallback-stable')
    assert rows[-1]['vd-lavc-threads']==expected
    assert p.log.read_text(encoding='utf-8').count('[vd] Opening decoder libdav1d')==1
    p.command('seek',25,'absolute+exact');wait(lambda:not p.get('seeking') and 24.9<(p.get('time-pos') or 0)<25.1)
    state('seek');assert rows[-1]['vd-lavc-o']==rows[-2]['vd-lavc-o']
    small=root/'tmp/modernization/validation/compat-hevc10.mkv'
    assert small.exists(),small
    p.command('loadfile',str(small),'replace',-1,{'start':'0'})
    wait(lambda:(p.get('path') or '')==str(small) and (p.get('video-params') or {}).get('pixelformat') is not None)
    wait(lambda:p.get('user-data/decode-performance/state')==
         ('硬解播放' if p.get('hwdec-current') not in (None,'no') else '软解并行'))
    state('hevc');assert rows[-1]['vd-lavc-o']=={} and rows[-1]['vd-lavc-threads']==regular and rows[-1]['vd-lavc-dav1d-frame-delay']==0
    p.command('loadfile',str(media),'replace')
    wait(lambda:(p.get('video-params') or {}).get('pixelformat') is not None
         and p.get('vd-lavc-threads') == expected and p.get('vd-lavc-dav1d-frame-delay')==delay)
    state('reload')
    log_offset=len(p.log.read_text(encoding='utf-8'))
    p.command('script-message','decode-performance-hwdec','no')
    wait(lambda:'playback restart complete @' in p.log.read_text(encoding='utf-8')[log_offset:] and p.get('hwdec-current')=='no' and p.get('vd-lavc-threads')==expected and p.get('vd-lavc-dav1d-frame-delay')==delay and p.get('time-pos') is not None)
    state('manual-soft')
    subtitle=out/'external-lifecycle.srt'
    subtitle.write_text('1\n00:00:00,000 --> 00:01:30,000\n字幕保留验证\n',encoding='utf-8')
    p.command('sub-add',str(subtitle),'select')
    selected=p.get('sid')
    p.command('loadfile',str(small),'append')
    playlist=[t['filename'] for t in p.get('playlist')]
    p.command('set_property','file-local-options/vf',[])
    log_offset=len(p.log.read_text(encoding='utf-8'))
    p.command('script-message','decode-performance-hwdec','no')
    wait(lambda:'playback restart complete @' in p.log.read_text(encoding='utf-8')[log_offset:] and p.get('sid')==selected and not p.get('seeking'))
    assert [t['filename'] for t in p.get('playlist')]==playlist
    assert p.get('option-info/vf/set-locally') is True and p.get('pause') is True
    assert any(t.get('external-filename')==str(subtitle) and t.get('selected') for t in p.get('track-list'))
    state('playlist-external-subtitle-preserved')
    p.command('loadfile',str(small),'replace',-1,{'start':'0'})
    wait(lambda:(p.get('path') or '')==str(small) and 'no' in (p.get('hwdec') or []) and (p.get('video-params') or {}).get('pixelformat')=='yuv420p10')
    state('manual-soft-next-file')
    p.command('script-message','decode-performance-hwdec','auto-safe')
    wait(lambda:p.get('hwdec-current')=='d3d11va')
    state('manual-hardware')
    assert rows[-1]['vd-lavc-dav1d-frame-delay']==0
finally:p.close()
log=p.log.read_text(encoding='utf-8')
assert 'Lua error:' not in log and "AVOption 'max_frame_delay' not found" not in log
assert 'No frames available to take screenshot' not in log
assert 'Error while decoding frame!' not in log
(out/'lifecycle.json').write_text(json.dumps(rows,ensure_ascii=False,indent=2)+'\n',encoding='utf-8',newline='\n')
shutil.copy2(p.log,out/'lifecycle.log')
print('PASS automatic fallback, seek, HEVC restoration, reload, screenshot readiness',flush=True)
