"""一次选择真实播放回归；普通流程必须没有组件扫描与模拟试跑进程。"""
import json,time,runpy,os,subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
Player=runpy.run_path(str(ROOT/'tools/validate-modernization.py'))['Player']
OUT=ROOT/'tmp/modernization/validation'
def state(p):return p.get('user-data/quality') or {}
def enable(p,preset):
    assert p.command('script-message','quality-select',preset)['error']=='success'
    deadline=time.monotonic()+90
    while time.monotonic()<deadline:
        s=state(p)
        if s.get('state')=='失败':raise AssertionError(s)
        if s.get('state')=='已添加' and preset in (s.get('active') or {}).values():return s
        time.sleep(.2)
    raise AssertionError(state(p))
def main():
    # 固定 24 fps 输入使倍帧与恢复到原始帧率可直接区分。
    OUT.mkdir(parents=True, exist_ok=True)
    subprocess.run([ROOT/'runtimes/ffmpeg/ffmpeg.exe','-nostdin','-v','error','-f','lavfi','-i',
                    'testsrc2=size=320x180:rate=24','-t','30','-pix_fmt','yuv420p10le','-c:v','libx264',
                    '-preset','ultrafast','-color_primaries','bt709','-color_trc','bt709','-colorspace','bt709',
                    '-color_range','tv','-y',OUT/'quality-sdr10.mkv'],cwd=OUT,check=True)
    config=runpy.run_path(str(ROOT/'tools/isolated-config.py'))['create_config']('quality-real')
    p=Player(['--no-config','--config-dir='+str(config),'--load-scripts=no','--focus-on=never','--vo=gpu-next','--gpu-api=d3d11','--hwdec=auto-safe','--ao=null',
        '--loop-file=inf','--geometry=640x360','--script='+str(config/'scripts/quality.lua'),
        str(OUT/'quality-sdr10.mkv')],'quality-one-click',cwd=config,
        env=dict(os.environ,VSSCRIPT_PATH=str(config/'missing-vsscript.dll')))
    rows=[]
    try:
        p.wait_video();p.command('script-message','quality-menu','memc')
        for id in ['mvt','rife-dml','rife-dml-426','rife-dml-heavy','drba-dml','svp','ccd']:
            p.command('script-message','quality-reset');time.sleep(.2);s=enable(p,id);time.sleep(2)
            t0=p.get('time-pos');time.sleep(1);t1=p.get('time-pos')
            assert t1>t0,(id,t0,t1)
            rows.append({'id':id,'state':s,'fps':p.get('estimated-vf-fps'),'output':p.get('video-out-params')})
        p.command('script-message','quality-reset');enable(p,'rife-dml-426')
        # STD 缺失时保留原链，若本机具备该后端则验证切换再切回。
        p.command('script-message','quality-select','rife-std')
        deadline=time.monotonic()+15
        while time.monotonic()<deadline:
            ai=p.get('user-data/ai-interpolation') or {}
            if ai.get('preset')=='rife-std' and ai.get('state')=='fallback':
                assert ai.get('missing') and state(p)['active']['memc']=='rife-dml-426',ai
                rows.append({'id':'rife-std','unavailable':ai})
                break
            if state(p)['state']=='已添加' and state(p)['active'].get('memc')=='rife-std':
                rows.append({'id':'rife-std','state':state(p)})
                enable(p,'rife-dml-426')
                break
            time.sleep(.05)
        else: raise AssertionError((state(p),ai))
        enable(p,'uai-dml')
        assert state(p)['active']['memc']=='rife-dml-426'
        deadline=time.monotonic()+30
        while p.get('video-out-params')['w']!=640 and time.monotonic()<deadline:time.sleep(.2)
        assert p.get('video-out-params')['w']==640
        enable(p,'ccd')
        labels=[f.get('label') for f in p.get('vf')]
        assert labels==['quality-denoise','quality-upscale','quality-memc'],labels
        assert [stage['group'] for stage in state(p)['chain']]==['denoise','upscale','memc']
        # D3D11 首帧需要编译 ArtCNN 的多段着色器。编译阶段单独计时，稳定播放仍按原时钟核验。
        started=time.monotonic()
        p.ipc_timeout=60
        enable(p,'artcnn')
        first=p.get('time-pos')
        while p.get('time-pos')==first:
            if time.monotonic()-started>60: raise TimeoutError('ArtCNN 未输出首帧')
        p.ipc_timeout=10
        print('ArtCNN 首帧 %.2f 秒'%(time.monotonic()-started),flush=True)
        assert [f.get('label') for f in p.get('vf')]==['quality-denoise','quality-memc']
        assert p.get('glsl-shaders') and not state(p)['active'].get('upscale')
        # 首次初始化结束后确认组合持续按正常时钟推进，而非仅有滤镜列表。
        t0=p.get('time-pos');start=time.monotonic();duration=p.get('duration')
        advance=0;last=t0
        while time.monotonic()-start<20:
            time.sleep(.5);now=p.get('time-pos');delta=now-last
            if delta<-.5:delta+=duration
            advance+=max(0,delta);last=now
        assert .9<advance/(time.monotonic()-start)<1.1,advance
        p.command('seek',5,'absolute+exact');time.sleep(1)
        assert p.get('time-pos')>=5
        rows.append({'id':'denoise+memc+shader','state':state(p),'output':p.get('video-out-params')})
        p.command('loadfile',str(OUT/'hdr10.mkv'));time.sleep(1);p.wait_video()
        assert not p.get('vf') and not state(p)['active']
        enable(p,'artcnn');assert state(p)['warning'] and p.get('glsl-shaders')
        rows.append({'id':'hdr-warning-only','state':state(p)})
        p.command('script-message','quality-reset')
        p.command('loadfile',str(OUT/'compat-hevc10.mkv'));time.sleep(1);p.wait_video()
        assert p.get('hwdec-current')=='d3d11va'
        enable(p,'mvt');time.sleep(2)
        assert p.get('video-out-params') and p.get('hwdec-current')=='d3d11va'
        rows.append({'id':'direct-hwdec+cpu-filter','fps':p.get('estimated-vf-fps')})
    finally:p.close()
    text=p.log.read_text(encoding='utf-8',errors='replace')
    assert not any(x in text for x in ['prepare_filter.py','capabilities.py','component_inventory','--probe-frames'])
    assert 'Run command: subprocess,' not in text,'起播、菜单或滤镜选择启动了子进程'
    assert not any('Lua error:' in x for x in text.splitlines())
    (OUT/'quality-results.json').write_text(json.dumps(rows,ensure_ascii=False,indent=2),encoding='utf-8')
    print('PASS',len(rows),'一次启用／DML／MVT／SVP／组合／失败恢复／HDR 提示／无预检子进程')

def motion_menu_fate(executable, tag, spec, config, media):
    # 在独立的完整配置中读取 uosc 最终呈现的菜单，不能用原生菜单的值代替。
    with (config/'scripts/uosc/main.lua').open('a',encoding='utf-8',newline='\n') as out:
        out.write("""
mp.register_script_message('fate-motion-menu',function(id)
    mp.set_property_native('user-data/fate-motion-menu',{id=id,items=get_menu_items()})
end)
""")
    args=['--config-dir='+str(config),'--vo=gpu-next','--gpu-api=d3d11','--ao=null','--pause=yes',
          '--focus-on=never','--geometry=640x360','--show-in-taskbar=no','--stop-screensaver=no',
          '--input-media-keys=no','--media-controls=no','--no-audio',str(media)]
    prefs=config/'files/playback-preferences.json'
    commands={'off':'script-message quality-disable vs-memc',
              'yes':'script-message quality-interpolation',
              'motion':'script-message quality-interpolation motion'}
    def selection(items):
        for title in ('视频滤镜','补帧'):
            node=next((i for i in items if i.get('title','').strip()==title),{})
            items=node.get('items',node.get('submenu',[]))
        states={}
        for node in items:
            cmd=node.get('cmd',node.get('value',''))
            if not isinstance(cmd,str):
                continue
            cmd=cmd.split('#menu:',1)[0].strip()
            if cmd in commands.values():
                assert cmd not in states
                states[cmd]='checked' in node.get('state',[]) or node.get('checked') is True
        assert set(states)==set(commands.values()),states
        return [k for k,v in commands.items() if states[v]]
    def wait_for(read,expected):
        deadline=time.monotonic()+8
        while time.monotonic()<deadline:
            value=read()
            if expected(value):return value
            time.sleep(.03)
        raise AssertionError(value)
    player=Player(args,'motion-menu-'+tag,cwd=config,executable=executable)
    lines=[]
    try:
        player.wait_video()
        wait_for(lambda:player.get('user-data/quality'),lambda v:bool(v))
        assert player.command('script-message-to','playback_preferences','set','video-sync','audio')['error']=='success'
        wait_for(lambda:json.loads(prefs.read_text(encoding='utf-8-sig')) if prefs.exists() else {},
                 lambda v:v.get('video-sync')=='audio')
        for idx,mode in enumerate(['off',*spec['actions']]):
            if idx:
                assert player.command(*commands[mode].split())['error']=='success'
            target={'off':False,'yes':True,'motion':'motion'}[mode]
            wait_for(lambda:player.get('interpolation'),lambda v:v==target)
            native=wait_for(lambda:selection(player.get('menu-data') or []),lambda v:v==[mode])
            assert player.command('script-message-to','uosc','fate-motion-menu',str(idx))['error']=='success'
            uosc=wait_for(lambda:player.get('user-data/fate-motion-menu'),lambda v:v and v.get('id')==str(idx))
            checked=selection(uosc['items'])
            sync=player.get('video-sync')
            saved=json.loads(prefs.read_text(encoding='utf-8-sig'))['video-sync']
            lines.append(f"{mode} native={','.join(native)} uosc={','.join(checked)} sync={sync} saved={saved}")
    finally:
        player.close()
    text='\n'.join(lines)+'\n'
    (OUT/('motion-menu-'+tag+'.actual')).write_text(text,encoding='utf-8',newline='\n')
    assert text==(ROOT/'tools/fate/ref/mpv-motion-menu').read_text(encoding='utf-8'),text
    print(text,end='')


def motion_dovi_fate(executable, tag, spec, config):
    # 每帧 RPU 只描述对应的原始画面。两种内置插值都不能让直通或 CB1 退成普通混帧。
    sample=ROOT/'tools/fate/samples'/spec['dolby_source']
    lines=[]
    evidence=[]
    for decoder,route,mode in spec['dolby_paths']:
        option='dovi-tunnel' if route=='tv-led' else 'cb1-'+route
        args=['--no-config','--config-dir='+str(config),'--load-scripts=no','--no-audio','--ao=null',
              '--vo=gpu-next','--gpu-api=d3d11','--d3d11-warp=no','--hwdec='+decoder,
              '--video-sync=display-resample','--interpolation='+mode,'--geometry=640x384',
              '--no-border','--display-fps-override='+str(spec['display_hz']),'--focus-on=never',
              '--osc=no','--osd-level=0','--input-media-keys=no','--media-controls=no',
              '--show-in-taskbar=no','--stop-screensaver=no','--gpu-shader-cache-dir='+str(config/'cache'),
              '--target-colorspace-hint=no','--hdr-compute-peak=no','--loop-file=inf','--'+option+'=yes']
        if route=='hdr10':
            args+=['--target-prim=bt.2020','--target-trc=pq','--target-peak=1000','--target-contrast=200000']
        else:
            args+=['--target-prim=bt.709','--target-trc=gamma2.4','--target-peak=100','--hdr-reference-white=100']
        p=Player([*args,str(sample)],'motion-dv-'+tag+'-'+route+'-'+mode,cwd=config,executable=executable)
        try:
            p.wait_video()
            assert p.get('video-params/colormatrix')=='dolbyvision',p.get('video-params')
            assert p.get('hwdec-current')==decoder and p.get(option) is True
            target='motion' if mode=='motion' else True
            for on in (True,False):
                if not on:
                    assert p.command('set',option,'no')['error']=='success'
                deadline=time.monotonic()+12
                frames={}
                while time.monotonic()<deadline:
                    t=p.get('time-pos')
                    if t is None or not p.get('display-sync-active') or t in frames:
                        continue
                    params=p.get('video-target-params') or {}
                    passes=p.get('vo-passes') or {}
                    render=[row['desc'] for row in passes.get('redraw',[])]
                    # libplacebo 的单帧缓存重画也叫 frame mixing (1 frame)。实际混合须有两帧输入。
                    mixes=[d for d in render if 'frame mixing' in d]
                    assert all('frame mixing (1 frame)' in d or 'frame mixing (2 frames)' in d for d in mixes),mixes
                    compose=('motion' if passes.get('motion') or any('frame interpolation' in d for d in render)
                             else 'yes' if any('frame mixing (2 frames)' in d for d in mixes) else 'plain')
                    frames[t]=[params.get('cb1-mapping'),params.get('cb1-fallback'),compose,render]
                    if on and len(frames)>=10:
                        break
                    if not on and not frames[t][0] and compose==mode:
                        break
                evidence.append([decoder,route,mode,on,frames])
                assert p.get('interpolation')==target and p.get(option)==on
                if on:
                    assert len(frames)>=10,frames
                    # 没有外接杜比电视时只能核查直通请求保留原帧，不能据此认定电视已收到信号。
                    actual='original' if all(c=='plain' and not why and
                        (m==route or route=='tv-led' and m is None) for m,why,c,_ in frames.values()) else 'fallback'
                else:
                    assert frames,frames
                    m,why,actual,_=list(frames.values())[-1]
                    assert not m and not why and actual==mode,frames
                lines.append(f"{decoder} {route} {mode} {option}={'yes' if on else 'no'} {actual}")
        finally:
            p.close()
            (OUT/('motion-dv-'+tag+'.json')).write_text(json.dumps(evidence,ensure_ascii=False,indent=2)+'\n',
                                                        encoding='utf-8',newline='\n')
        log=p.log.read_text(encoding='utf-8')
        assert not any(k in log for k in ['[e][','[f][','Lua error:', 'Failed rendering frame',
                                          'No decoder surfaces left','Static surface pool size exceeded']),p.log
    text='\n'.join(lines)+'\n'
    (OUT/('motion-dv-'+tag+'.actual')).write_text(text,encoding='utf-8',newline='\n')
    assert text==(ROOT/'tools/fate/ref/mpv-motion-dovi').read_text(encoding='utf-8'),text
    print(text,end='')


def motion_fate(executable, tag):
    # 直接复用播放器和测试配置，固定显示时钟，原片和播放器都不使用音频设备。
    spec=json.loads((ROOT/'tools/fate/samples/mpv-motion.json').read_text(encoding='utf-8'))
    config=runpy.run_path(str(ROOT/'tools/isolated-config.py'))['create_config']('motion-'+tag)
    media=config/'motion.mkv'
    ffmpeg=ROOT/'runtimes/ffmpeg/ffmpeg.exe'
    subprocess.run([str(ffmpeg),'-nostdin','-v','error','-f','lavfi','-i',spec['source'],
                    '-pix_fmt','yuv420p','-g','24','-c:v','libx264','-threads','3',
                    '-preset','fast','-crf','14',str(media)],cwd=config,timeout=45,check=True)
    lines=[]
    evidence=[]
    for decoder,hq in spec['paths']:
        route='hq' if hq else 'standard'
        args=['--no-config','--config-dir='+str(config),'--load-scripts=no','--no-audio','--ao=null',
              '--vo=gpu-next','--gpu-api=d3d11','--d3d11-warp=no','--hwdec='+decoder,
              '--hq-3fp-color='+('yes' if hq else 'no'),'--video-sync=audio','--geometry=640x360',
              '--no-border','--display-fps-override='+str(spec['display_hz']),'--focus-on=never',
              '--osc=no','--osd-level=0','--input-media-keys=no','--media-controls=no',
              '--show-in-taskbar=no','--stop-screensaver=no','--gpu-shader-cache-dir='+str(config/'cache'),
              '--script='+str(config/'scripts/quality.lua'),'--loop-file=inf',str(media)]
        p=Player(args,'motion-'+tag+'-'+decoder+'-'+route,cwd=config,executable=executable)
        try:
            p.wait_video()
            assert p.get('option-info/interpolation/choices')==['no','yes','motion']
            assert p.get('interpolation') is False and p.get('video-sync')=='audio'
            assert p.get('hq-3fp-color')==hq and p.get('hwdec-extra-frames')=='auto'
            for action in spec['actions']:
                cmd=['quality-disable','vs-memc'] if action=='off' else ['quality-interpolation',action]
                assert p.command('script-message',*cmd)['error']=='success'
                # Lua 异步切换，须等到新图像提交，避免把前一状态缓存的性能数据算进去。
                start=p.get('time-pos')
                end=time.monotonic()+15
                seen={}
                while time.monotonic()<end:
                    passes=p.get('vo-passes') or {}
                    fresh=passes.get('fresh',[])
                    redraw=[row['desc'] for row in passes.get('redraw',[])]
                    motion=[row['desc'] for row in passes.get('motion',[])]
                    cur=p.get('time-pos')
                    sync=p.get('video-sync')
                    mode=p.get('interpolation')
                    gathered=any('frame interpolation (gather)' in d for d in redraw)
                    blended=any('frame mixing (2 frames)' in d for d in redraw)
                    seen=dict(action=action,decoder=decoder,route=route,position=cur,mode=mode,
                              sync=sync,display_sync=p.get('display-sync-active'),motion=motion,
                              redraw=redraw,hwdec=p.get('hwdec-current'))
                    assert not state(p).get('error'),state(p).get('error')
                    if cur is None or cur==start or not fresh:
                        continue
                    if action=='motion':
                        if mode=='motion' and gathered and motion:
                            break
                    elif action=='yes':
                        if mode is True and blended and not motion and not gathered:
                            break
                    elif mode is False and not gathered and not motion and sync=='audio':
                        break
                else:
                    raise AssertionError(seen)
                assert seen['hwdec']==decoder and p.get('pause') is False
                assert p.get('vf')==[] and not p.get('user-data/quality/active/memc')
                if action!='off':
                    assert seen['display_sync'] and sync=='display-resample'
                render='gather' if gathered else 'mix' if blended else 'plain'
                lines.append(f"{decoder} {route} {action} {sync} {render}")
                evidence.append(seen)
        finally:
            p.close()
            (OUT/('motion-'+tag+'.json')).write_text(json.dumps(evidence,ensure_ascii=False,indent=2)+'\n',
                                                       encoding='utf-8',newline='\n')
        log=p.log.read_text(encoding='utf-8')
        assert not any(k in log for k in ['[e][','[f][','Lua error:', 'Failed rendering frame',
                                          'No decoder surfaces left','Static surface pool size exceeded']),p.log
    text='\n'.join(lines)+'\n'
    (OUT/('motion-'+tag+'.actual')).write_text(text,encoding='utf-8',newline='\n')
    assert text==(ROOT/'tools/fate/ref/mpv-motion').read_text(encoding='utf-8'),text
    print(text,end='')
    motion_menu_fate(executable,tag,spec,config,media)
    motion_dovi_fate(executable,tag,spec,config)


if __name__=='__main__':
    import argparse
    from run_hidden import ensure_hidden_desktop
    ensure_hidden_desktop()
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--motion', action='store_true', help='只验证 mpv 内置补帧与切换')
    parser.add_argument('--mpv', type=Path)
    parser.add_argument('--tag', default='actual')
    args=parser.parse_args()
    if args.motion:
        OUT.mkdir(parents=True,exist_ok=True)
        motion_fate((args.mpv or ROOT/'mpv.exe').resolve(strict=True),args.tag)
    elif args.mpv:
        parser.error('--mpv 仅用于 --motion')
    else:
        main()
