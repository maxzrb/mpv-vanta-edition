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
if __name__=='__main__':main()
