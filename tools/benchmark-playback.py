"""同素材、同窗口与显示条件的播放对比。FEL 默认预热后采样 20 秒媒体时间。"""
import argparse, hashlib, json, time, runpy, re, statistics, tempfile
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


# 两个播放器的自动黑位不同。跨核对照按峰值选取对比度，保持 0.1 nit。
FEL_SDR_TARGETS = {
    'reference': ('gamma2.4', 100, 'auto', 1e-6),
    'matched100': ('gamma2.4', 100, '1000', .1),
    'bright': ('gamma2.2', 200, '2000', .1),
}


def check_fel_target(profile, target):
    gamma, peak, _, black = FEL_SDR_TARGETS[profile]
    assert (target['gamma'], target['primaries'], target['min-luma'], target['max-luma'],
            target['pixelformat']) == (gamma, 'bt.709', black, peak, 'rgb10a2'), target


def check_yao_mapping(profile, status):
    # 对照核心的 CB1 峰值独立于交换链参数，自动档的主画面可能仍在用 200 nit。
    gamma, peak, _, black = FEL_SDR_TARGETS[profile]
    assert status and status['active_branch'] == 'sdr' and status['active'], status
    assert (status['target_peak_nits'], status['target_black_nits'], status['sdr_gamma']) == (
        peak, black, float(gamma.removeprefix('gamma'))), status


def verify_fel_codec(p, result, name):
    # 同一播放核可更换共享运行库，在计时区间外核对真正加载的解码模块。
    info = result['ffmpeg'].get(name)
    if info:
        actual = p.get('ffmpeg-avcodec-sha256')
        assert actual and actual.lower() == info['avcodec'], (name, actual, info)
        info['loaded'] = actual.lower()


def fel_quality(args, result, players):
    import numpy as np
    reader = runpy.run_path(str(ROOT / 'tools/gpu-readback.py'))
    # 从暂停首帧开始计数。采集真实的连续呈现，读回开销与性能测试隔离。
    frames = (125, 240, 445)
    # 登记的 CM4.0 片段在 20 秒后才进入非中性 SDR 调色，原三帧覆盖不到。
    cases = json.loads((ROOT / 'tools/fate/samples/dovi-external.json').read_text(encoding='utf-8'))
    trim_frame = next((c.get('sdr_l2_frame') for c in cases
                       if c['sha256'] == result['media_sha256']), None)
    if trim_frame is not None:
        frames += (trim_frame,)
    for speed in args.speeds:
        for name, exe, mode in players:
            label = f'{name}-{speed}'
            p, probe = reader['create_player']([
                *result['common'], *mode, '--pause', '--speed=' + str(speed),
                '--gpu-shader-cache-dir=' + str(args.output / name)],
                str(args.output / label), executable=exe, idle=True)
            try:
                assert p.command('loadfile', str(args.fel_media))['error'] == 'success'
                p.wait_video()
                deadline = time.monotonic() + 10
                while p.get('seeking') or not p.get('video-target-params') or not probe.script.exports_sync.status()['submitted']:
                    assert time.monotonic() < deadline, '首帧未呈现'
                    time.sleep(.01)
                verify_fel_codec(p, result, name)
                assert p.get('time-pos') == 0 and p.get('pause')
                assert p.get('hwdec-current') == 'd3d11va'
                target = p.get('video-target-params')
                check_fel_target(args.fel_sdr, target)
                if name == 'yao':
                    status = p.get('cb1-tone-map-status') or {}
                    active = status.get('active', False)
                    if not args.fel_standard:
                        check_yao_mapping(args.fel_sdr, status)
                        result['yao_mapping'] = status
                else:
                    active = target.get('cb1-mapping') == 'sdr'
                assert active == (not args.fel_standard), (label, target)
                start = probe.script.exports_sync.status()['submitted']
                started = time.monotonic()
                previous = 0
                for frame in frames:
                    probe.counter += 1
                    probe.script.exports_sync.arm(probe.counter, start + frame)
                    if frame == frames[0]:
                        assert p.command('set_property', 'pause', False)['error'] == 'success'
                    # 低速复验时，等到下一目标帧所需的播放时间也要计入期限。
                    interval = (frame - previous) * 1001 / (24000 * speed)
                    meta, data = probe.results.get(timeout=interval + 10)
                    previous = frame
                    elapsed = time.monotonic() - started
                    assert not meta.get('error') and meta['submitted'] == start + frame, meta
                    assert meta['format'] == 24 and (meta['width'], meta['height']) == (1920, 1080)
                    pixels = np.ndarray((1080, 1920), dtype='<u4', buffer=data,
                                        strides=(meta['stride'], 4)).copy()
                    # 交换链的高两位是 alpha，统计只用三个 10 位通道。
                    pixels &= 0x3fffffff
                    desc = [s['desc'] for s in p.get('vo-passes')['fresh']]
                    assert any('overlay' in d for d in desc) and p.get('sub-start') is not None, desc
                    if name == 'original':
                        assert any('enhancement layer' in d for d in desc), desc
                    else:
                        assert all(any('FEL ' + k + ' reconstruction' in d for d in desc)
                                   for k in ('luma', 'chroma')), desc
                    assert not p.get('frame-drop-count') and not p.get('decoder-frame-drop-count')
                    digest = hashlib.sha256(pixels).hexdigest()
                    pixels.tofile(args.output / f'{label}-{frame}.rgb10')
                    row = dict(case=name, speed=speed, frame=frame, passes=desc, elapsed=elapsed, start=start,
                               observed_time=p.get('time-pos'), sha256=digest)
                    if frame == trim_frame:
                        # 阶段和状态在读回后查询，原始画面仍以交换链提交序号为准。
                        prop = 'cb1-tone-map-status' if name == 'yao' else 'video-target-params'
                        row['mapping_status'] = p.get(prop)
                        if args.fel_present:
                            assert row['mapping_status']['cb1-sdr-l2-applied']
                            assert any('CB1 SDR L2' in d for d in desc), desc
                    if args.fel_present:
                        assert any('[FEL fused]' in d and '[FEL tiled]' in d and 'color decoding' in d
                                   and '(vert) downscaling' in d and '(horiz) downscaling' in d
                                   for d in desc), desc
                        assert any('FEL linear RGB' in d and 'tone map' in d for d in desc), desc
                        print(args.fel_label, args.chroma, frame, digest, flush=True)
                    else:
                        print(label, frame, round(elapsed, 3), row['observed_time'], digest[:12], flush=True)
                    result['rows'].append(row)
            finally:
                probe.close()
                p.close()
            (args.output / 'quality.json').write_text(json.dumps(result, indent=2),
                                                       encoding='utf-8', newline='\n')


def fel_present(args):
    # 读回着色器会强制生成中间纹理。这里直接比对无钩子的实际交换链，覆盖合并路径。
    import sys
    from run_hidden import ensure_hidden_desktop
    # 主进程也会转发隐藏桌面的输出，在两端固定 LF 以匹配 FATE 的 rawdiff。
    sys.stdout.reconfigure(newline='\n')
    ensure_hidden_desktop()
    cases = json.loads((ROOT / 'tools/fate/samples/dovi-external.json').read_text(encoding='utf-8'))
    make_sub = runpy.run_path(str(ROOT / 'tools/make-sub-cache-samples.py'))['subtitle']
    with tempfile.TemporaryDirectory(dir=ROOT / 'tmp', prefix='fel-present-') as folder:
        sup = Path(folder) / 'pgs.sup'
        sup.write_bytes(make_sub(300, stress=True))
        for case, media in zip([c for c in cases if c['fel']], args.fel_present, strict=True):
            with media.open('rb') as src:
                assert hashlib.file_digest(src, 'sha256').hexdigest() == case['sha256']
            for chroma in ('bilinear', 'spline36'):
                check = argparse.Namespace(**vars(args))
                check.sup, check.speeds, check.fel_quality = sup, [2.0], True
                check.fel_media, check.fel_label = media, case['name']
                check.chroma = chroma
                check.output = Path(folder) / (case['name'] + '-' + chroma)
                compare_fel(check)


def thread_times(pid):
    # 只在测量区间两端读取累计时间，线程退出或重建时不计入分项。
    import ctypes as ct
    from ctypes import wintypes as wt

    class Thread(ct.Structure):
        _fields_ = [(name, wt.DWORD) for name in ('size', 'usage', 'tid', 'pid', 'base', 'delta', 'flags')]

    api = ct.WinDLL('kernel32', use_last_error=True)
    api.CreateToolhelp32Snapshot.restype = api.OpenThread.restype = wt.HANDLE
    api.GetThreadDescription.argtypes = (wt.HANDLE, ct.POINTER(wt.LPWSTR))
    api.GetThreadTimes.argtypes = (wt.HANDLE,) + (ct.POINTER(ct.c_ulonglong),) * 4
    api.QueryThreadCycleTime.argtypes = (wt.HANDLE, ct.POINTER(ct.c_ulonglong))
    api.CloseHandle.argtypes = api.LocalFree.argtypes = (wt.HANDLE,)
    snapshot = api.CreateToolhelp32Snapshot(4, 0)
    if snapshot == wt.HANDLE(-1).value:
        raise ct.WinError(ct.get_last_error())
    times = {}
    try:
        item = Thread(ct.sizeof(Thread))
        first = api.Thread32First
        while first(wt.HANDLE(snapshot), ct.byref(item)):
            first = api.Thread32Next
            if item.pid != pid:
                continue
            handle = api.OpenThread(0x800, False, item.tid)
            if not handle:
                continue
            try:
                start, end, kernel, user = (ct.c_ulonglong() for _ in range(4))
                if api.GetThreadTimes(handle, start, end, kernel, user):
                    name = wt.LPWSTR()
                    if api.GetThreadDescription(handle, ct.byref(name)) >= 0:
                        label = name.value or 'unnamed'
                        api.LocalFree(name)
                    else:
                        label = 'unnamed'
                    cycles = ct.c_ulonglong()
                    valid = api.QueryThreadCycleTime(handle, cycles)
                    times[item.tid, start.value] = (label, (kernel.value + user.value) / 1e7,
                                                    cycles.value if valid else None)
            finally:
                api.CloseHandle(handle)
    finally:
        api.CloseHandle(snapshot)
    return times


def fel_audio_report(row, log):
    # 音画不同步会按警告级别记录。单看退出状态和错误数会漏掉这类播放失败。
    gaps = [abs(s['avsync']) for s in row['samples'] if s.get('avsync') is not None]
    warnings = [line for line in log.splitlines()
                if '[w]' in line and re.search(r'Audio/Video desynchroni[sz]ation|underrun', line, re.I)]
    return dict(samples=len(gaps), median_abs=statistics.median(gaps) if gaps else None,
                max_abs=max(gaps, default=None), warnings=warnings)


def compare_fel(args):
    from run_hidden import ensure_hidden_desktop
    ensure_hidden_desktop()
    output = args.output
    output.mkdir(parents=True, exist_ok=True)
    media = args.fel_media
    vanta = args.mpv or ROOT / 'mpv.exe'
    players = [('vanta', vanta, ['--cb1-sdr=yes'])]
    if args.yaoplayer:
        yao_options = ['--cb1-tone-map=sdr']
        if args.fel_sdr == 'matched100':
            yao_options.append('--cb1-target-peak=100')
        players.append(('yao', args.yaoplayer, yao_options))

    def digest(path):
        with path.open('rb') as f:
            return hashlib.file_digest(f, 'sha256').hexdigest()

    # 固定输出和映射目标，保留各核的双层重建及硬解传输实现。
    gamma, peak, contrast, _ = FEL_SDR_TARGETS[args.fel_sdr]
    common = [
        '--no-config', '--load-scripts=no', '--no-osc', '--vo=gpu-next',
        '--gpu-api=d3d11', '--gpu-context=d3d11', '--hwdec=d3d11va', '--focus-on=never',
        '--no-border', '--show-in-taskbar=no', '--osd-level=0', '--no-deband',
        '--scale=spline36', '--cscale=' + args.chroma, '--dscale=catmull_rom',
        '--linear-downscaling=yes', '--correct-downscaling=yes', '--dscale-antiring=0.5',
        '--target-prim=bt.709', '--target-trc=' + gamma, f'--target-peak={peak}',
        '--target-contrast=' + contrast, '--target-colorspace-hint=no', f'--hdr-reference-white={peak}',
        '--hdr-compute-peak=no', '--dither-depth=no', '--d3d11-output-format=rgb10_a2',
        '--framedrop=no' if args.fel_quality or args.fel_throughput or args.fel_no_drop else '--framedrop=vo',
        '--image-subs-colorspace=video', '--image-subs-hdr-peak=video',
        '--blend-subtitles=no', '--fullscreen', '--sub-auto=no',
        '--msg-level=all=warn', '--media-controls=no']
    if args.fel_no_trims:
        common += ['--cb1-sdr-trims=no']
    if args.vd_lavc_threads is not None:
        common += [f'--vd-lavc-threads={args.vd_lavc_threads}']
    if args.hwdec_threads is not None:
        common += [f'--hwdec-threads={args.hwdec_threads}']
    if args.vd_queue_samples is not None:
        if args.vd_queue_samples:
            common += ['--vd-queue-enable=yes', f'--vd-queue-max-samples={args.vd_queue_samples}']
        else:
            common += ['--vd-queue-enable=no']
    if args.no_vsync or args.fel_throughput:
        common += ['--d3d11-sync-interval=0']
    if args.fel_throughput:
        # 不用主动丢帧追赶时钟。此组只评估吞吐，不与有同步的正常倍速结果混算。
        common += ['--untimed=yes']
    if args.with_audio:
        common += ['--ao=wasapi', '--mute=yes', '--audio-pitch-correction=yes']
    else:
        common += ['--no-audio']
    if args.sup:
        common += ['--sub-file=' + str(args.sup), '--sid=1']
    else:
        common += ['--no-sub']
    result = dict(media=media.name, media_sha256=digest(media),
                  sup_sha256=digest(args.sup) if args.sup else None, common=common,
                  vanta_sha256=digest(vanta.parent / 'mpv-core.dll'),
                  yao_sha256=digest(args.yaoplayer) if args.yaoplayer else None, rows=[])
    # GIO 在启动器加载核心前初始化，单看核心散列不能确认启动期 CPU 测试所用的版本。
    result['launchers'] = {}
    result['ffmpeg'] = {}
    for key, binary in [('vanta', vanta), ('original', args.original_mpv)]:
        if binary:
            gio = binary.parent / 'runtimes/gio/libgio-2.0-0.dll'
            result['launchers'][key] = dict(exe=digest(binary), gio=digest(gio) if gio.exists() else None)
            runtime = binary.parent / 'runtimes/ffmpeg'
            if runtime.is_dir():
                result['ffmpeg'][key] = dict(manifest=digest(runtime / 'SHA256SUMS.txt'),
                                              avcodec=digest(runtime / 'runtime/ffmpeg/avcodec-63.dll'))
    if args.original_mpv:
        players.append(('original', args.original_mpv, ['--cb1-sdr=yes']))
        result['original_sha256'] = digest(args.original_mpv.parent / 'mpv-core.dll')
    if args.fel_standard:
        players = [(key, exe, ['--cb1-tone-map=no' if key == 'yao' else '--cb1-sdr=no'])
                   for key, exe, _ in players]
    result['player_options'] = {key: opts for key, _, opts in players}
    if args.fel_quality:
        result['cb1'] = not args.fel_standard
        return fel_quality(args, result, players)
    counters = ('frame-drop-count', 'decoder-frame-drop-count',
                'mistimed-frame-count', 'vo-delayed-frame-count')

    def measure(name, exe, mode, trial, speed, sensors):
        label = f'{name}-{speed}-{trial}'
        launched = time.monotonic()
        p = Player([*common, *mode, '--speed=' + str(speed),
                    '--gpu-shader-cache-dir=' + str(output / name), str(media)],
                   str(output / label), executable=exe, cwd=output)
        try:
            p.wait_video()
            verify_fel_codec(p, result, name)
            deadline = time.monotonic() + max(60, 2 * args.until / speed)

            def wait_media(until):
                while time.monotonic() < deadline:
                    now = p.get('time-pos')
                    if now is not None and now >= until:
                        return now
                    time.sleep(.01)
                raise TimeoutError((label, until, now))

            def checkpoint():
                counts = {k: p.get(k) for k in counters}
                # 播放时钟可能追赶或跳过画面，另从各核心自己的呈现计数器取差。
                # 两次查询之间可能已经输出下一帧，保留各自的计时边界。
                t0 = time.monotonic()
                if name == 'yao':
                    presented = (p.get('dovi-fel-status') or {}).get('fel_presented_frames')
                else:
                    presented = p.get('video-presented-frame-count')
                t1 = time.monotonic()
                pts = p.get('time-pos')
                return pts, time.monotonic(), cpu_seconds(p.process), counts, (presented, (t0+t1)/2)

            wait_media(4)
            threads = thread_times(p.process.pid)
            start, wall, cpu, before, shown0 = checkpoint()
            midpoint = None
            samples = []
            # 用相同媒体区间对比。每次读取整组 fresh，避免把重绘混入新帧。
            while time.monotonic() < deadline:
                now = p.get('time-pos')
                if now >= args.until:
                    break
                if p.get('eof-reached'):
                    raise ValueError(f'{label} 视频在 {now} 秒提前结束')
                # 另记媒体区间后半段的 CPU，区分加载时的单次工作和持续解码开销。
                if midpoint is None and now >= (start + args.until) / 2:
                    midpoint = time.monotonic(), cpu_seconds(p.process)
                passes = p.get('vo-passes')['fresh']
                sub = p.get('sub-start')
                desc = [item['desc'] for item in passes]
                overlay = any('overlay' in d for d in desc)
                if name == 'original':
                    assert any('enhancement layer' in d for d in desc), desc
                else:
                    assert all(any('FEL ' + k + ' reconstruction' in d for d in desc)
                               for k in ('luma', 'chroma')), (label, now, desc)
                assert overlay == bool(args.sup) and (sub is not None) == overlay, (label, now, sub, desc)
                if args.expect_software_el:
                    # 混解诊断仍须重建两张 FEL 平面，只有基础层能出现硬解映射。
                    assert desc[0] == 'map frame (hwdec) [D3D11VA direct]', desc
                    assert not any('map EL (hwdec)' in item for item in desc), desc
                elif name != 'yao':
                    assert desc[:2] == ['map frame (hwdec) [D3D11VA direct]',
                                        'map EL (hwdec) [D3D11VA direct]'], desc
                samples.append(dict(pts=now, sub=sub, passes=[
                    (item['desc'], item['avg']) for item in passes]))
                if args.with_audio:
                    # 带音轨时单独记录播放器报告的音画差，单位为秒。
                    samples[-1]['avsync'] = p.get('avsync')
                if sensors:
                    # 传感器位于整卡，单独保存原始值，不能由频率读数反算单个阶段的周期数。
                    samples[-1]['amd'] = sensors.read()[0]['values']
                # 无时钟组的实际播放速度由解码和渲染决定。接近终点时按已测吞吐缩短轮询间隔。
                rate = speed
                if args.fel_throughput and now > start:
                    rate = max(1.0, (now - start) / (time.monotonic() - wall))
                time.sleep(min(.35, max(0, (args.until - now) / rate - .06)))
            else:
                raise TimeoutError(label)
            end, stop, final_cpu, after, shown1 = checkpoint()
            presented = None
            if shown0[0] is not None and shown1[0] is not None:
                presented = shown1[0] - shown0[0]
                assert presented > 0, (label, shown0, shown1)
            present_seconds = shown1[1] - shown0[1]
            by_thread = {}
            by_cycles = {}
            for key, (name_id, value, cycles) in thread_times(p.process.pid).items():
                if key in threads:
                    by_thread[name_id] = by_thread.get(name_id, 0.) + 100 * (value - threads[key][1]) / (stop - wall)
                    if cycles is not None and threads[key][2] is not None:
                        by_cycles[name_id] = by_cycles.get(name_id, 0) + cycles - threads[key][2]
            target = p.get('video-target-params')
            assert p.get('hwdec-current') == 'd3d11va'
            assert p.get('video-out-params/colormatrix') == 'dolbyvision'
            audio = p.get('audio-out-params')
            if args.with_audio:
                assert audio and p.get('current-ao') == 'wasapi' and p.get('mute'), audio
            dims = p.get('osd-dimensions')
            assert f"{dims['w']}x{dims['h']}" == args.window, dims
            status = p.get('cb1-tone-map-status') if name == 'yao' else None
            fel_status = p.get('dovi-fel-status') if name == 'yao' else None
            check_fel_target(args.fel_sdr, target)
            if name == 'yao':
                assert fel_status and fel_status['fallback_reason'] == 'none', fel_status
                assert status and status['fel_state'] == 'active_fel_cb1', status
                check_yao_mapping(args.fel_sdr, status)
                assert fel_status['el_type'] == 'FEL' and fel_status['fel_presented_frames'] > 0
            else:
                assert target.get('cb1-mapping') == 'sdr', target
            elapsed = stop - wall
            delta = {k: after[k] - before[k] if before[k] is not None else None for k in counters}
            # 有的对照核心会在硬解映射项报出大于整个进程寿命的平均值。
            # 保留原始读数，整组计时标为不可用。另给出对各方都排除硬解映射的渲染耗时。
            invalid = sorted({desc for sample in samples for desc, ns in sample['passes']
                              if not 0 <= ns <= (stop - launched) * 1e9})

            def pass_time(render_only):
                def include(desc):
                    return not render_only or not desc.startswith(('map frame (hwdec)', 'map EL (hwdec)'))
                if any(include(desc) for desc in invalid):
                    return None
                return statistics.median(sum(ns for desc, ns in s['passes'] if include(desc))
                                         for s in samples) / 1e6

            row = dict(case=name, trial=trial, speed=speed, start=start, end=end, seconds=elapsed,
                       rate=(end-start)/elapsed, cpu_percent=100*(final_cpu-cpu)/elapsed, counters=delta,
                       presented_frames=presented, present_seconds=present_seconds,
                       presented_fps=presented / present_seconds if presented is not None else None,
                       gpu_ms=pass_time(False), render_ms=pass_time(True), invalid_timers=invalid,
                       overlay_ms=statistics.median(sum(ns for d, ns in s['passes'] if 'overlay' in d)
                                                    for s in samples)/1e6,
                       late_cpu_percent=(100 * (final_cpu - midpoint[1]) / (stop - midpoint[0])
                                         if midpoint else None),
                       threads=by_thread, thread_cycles=by_cycles, samples=samples,
                       target=target, cb1=status, fel=fel_status, dims=dims, audio=audio)
        finally:
            p.close()
        assert p.process.returncode == 0, p.log
        log = p.log.read_text(encoding='utf-8', errors='replace')
        if args.expect_software_el:
            assert 'Using software decoding.' in log and 'Using hardware decoding (d3d11va)' in log
            assert 'emitting BL ' not in log and 'dropping stale EL ' not in log
            row['software_el'] = True
        row['errors'] = [line for line in log.splitlines() if '[e]' in line or '[f]' in line]
        # 对照核退出时用错误级别打印两路 HEVC 统计。保留原文，只单列乱序、孤帧均为零的汇总。
        summary = re.compile(r'\[ffmpeg/video\]\s+(?:hevc: \[HEVCOutputFrameConstructionContext @ 0x[0-9A-Fa-f]+\]:'
                             r'|(?:DPB|Output):\s+Counter=\d+ POCOutOfOrder=0(?: Orphaned=0)?)$')
        row['diagnostics'] = [line for line in row['errors'] if summary.search(line)]
        row['errors'] = [line for line in row['errors'] if not summary.search(line)]
        def fmt(value):
            return 'n/a' if value is None else f'{value:.3f}'

        if args.with_audio:
            sync = row['audio_sync'] = fel_audio_report(row, log)
            print(label, 'avsync median/max (s)', fmt(sync['median_abs']), fmt(sync['max_abs']),
                  'audio warnings', len(sync['warnings']))
        print(label, 'rate', fmt(row['rate']), 'present fps', fmt(row['presented_fps']),
              'cpu', fmt(row['cpu_percent']), 'gpu', fmt(row['gpu_ms']), 'render', fmt(row['render_ms']),
              'overlay', fmt(row['overlay_ms']), list(delta.values()), 'errors', len(row['errors']),
              'invalid timers', row['invalid_timers'], flush=True)
        return row

    # 按原来的轮换次序补齐被中断的组。新目录只存补跑结果，不改写旧记录。
    skip = args.fel_skip_runs
    if skip:
        result['skipped_runs'] = skip
    sensors = None
    if args.amd_metrics:
        sensors = runpy.run_path(str(ROOT / 'tools/query-amd-metrics.py'))['AMDReader']()
    try:
        for trial in range(1, args.trials + 1):
            for speed in ([1.0] if args.fel_throughput else args.speeds):
                # 轮换起始核心，使各方在每个位置各播放一次。
                shift = (trial - 1) % len(players)
                for name, exe, mode in players[shift:] + players[:shift]:
                    if skip:
                        skip -= 1
                        continue
                    result['rows'].append(measure(name, exe, mode, trial, speed, sensors))
                    (output / 'fel.json').write_text(json.dumps(result, ensure_ascii=False, indent=2),
                                                     encoding='utf-8', newline='\n')
    finally:
        if sensors:
            sensors.close()


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    group=parser.add_mutually_exclusive_group()
    group.add_argument('--verify-direct',action='store_true')
    group.add_argument('--cb1-media',type=lambda p:Path(p).resolve(strict=True))
    group.add_argument('--hq-dovi-media',type=lambda p:Path(p).resolve(strict=True))
    parser.add_argument('--mpv',type=lambda p:Path(p).resolve(strict=True))
    parser.add_argument('--cache-reference',type=lambda p:Path(p).resolve(strict=True))
    parser.add_argument('--output',type=lambda p:Path(p).resolve(),default=OUT)
    group.add_argument('--fel-media',type=lambda p:Path(p).resolve(strict=True))
    group.add_argument('--fel-present', type=lambda p: Path(p).resolve(strict=True), nargs=2,
                       metavar=('P7_CM4', 'P7_CM29'), help='以固定 PGS 和两档色度检查 FEL 合并路径')
    parser.add_argument('--yaoplayer',type=lambda p:Path(p).resolve(strict=True))
    parser.add_argument('--fel-sdr', choices=FEL_SDR_TARGETS, default='bright',
                        help='reference 为 100 nit 自动黑位，matched100 为 100 nit、1000:1，bright 为 200 nit、2000:1')
    parser.add_argument('--expect-software-el', action='store_true',
                        help='仅验证混解诊断核的增强层软解，不改变解码方式')
    parser.add_argument('--vd-lavc-threads', type=int, help='混合解码诊断时指定软件解码线程数')
    parser.add_argument('--hwdec-threads', type=int, help='指定两层各自的硬解线程数，省略时保持播放器默认值')
    parser.add_argument('--vd-queue-samples', type=int, help='两层各自的异步解码队列帧数，0 表示关闭')
    parser.add_argument('--amd-metrics', action='store_true', help='同时记录本机 RX 6600 的只读 ADL 传感器数据')
    parser.add_argument('--fel-throughput', action='store_true', help='关闭时钟等待、垂直同步和丢帧，测试完整视频链路的吞吐量')
    parser.add_argument('--fel-no-drop', action='store_true', help='倍速播放时保留时钟，禁止主动丢帧')
    parser.add_argument('--fel-skip-runs', type=int, default=0,
                        help='保留原轮次与播放顺序，跳过已完成的前 N 次性能测量。补测请使用新输出目录')
    parser.add_argument('--fel-quality', action='store_true', help='独立读回连续播放的 RGB10 交换链')
    parser.add_argument('--fel-standard', action='store_true', help='在画面对照中关闭双方 CB1，单独检查渲染差异')
    parser.add_argument('--fel-no-trims', action='store_true', help='仅在 Vanta 单核画面对照中关闭 CB1 SDR L2 调色')
    parser.add_argument('--original-mpv',type=lambda p:Path(p).resolve(strict=True))
    parser.add_argument('--sup',type=lambda p:Path(p).resolve(strict=True))
    parser.add_argument('--no-vsync',action='store_true',help='额外测量不等待垂直同步时的渲染能力')
    parser.add_argument('--with-audio',action='store_true',help='使用静音 WASAPI 和原音轨复核音画同步负载')
    parser.add_argument('--speeds',nargs='+',type=float,default=[1.5,2,3,4])
    parser.add_argument('--window',help='核对全屏交换链的实际尺寸',choices=['1920x1080','3840x2160'],default='1920x1080')
    parser.add_argument('--chroma',choices=['spline36','bilinear'],default='spline36')
    parser.add_argument('--trials',type=int,default=3)
    parser.add_argument('--until',type=float,default=24)
    args=parser.parse_args()
    if args.expect_software_el and (not args.fel_media or args.fel_quality or args.original_mpv or args.yaoplayer):
        parser.error('--expect-software-el 仅用于单个混解诊断核的 --fel-media 性能测试')
    scheduling = (args.hwdec_threads, args.vd_lavc_threads, args.vd_queue_samples)
    if any(n is not None for n in scheduling) or args.amd_metrics:
        if not args.fel_media or args.amd_metrics and args.fel_quality:
            parser.error('解码调度参数仅用于 --fel-media，传感器采集仅适用于性能对比')
        if any(n is not None and n < 0 for n in scheduling):
            parser.error('解码线程数和解码队列长度不能为负')
    if args.fel_no_trims and (not args.fel_media or not args.fel_quality or args.fel_standard
                              or args.yaoplayer or args.original_mpv):
        parser.error('--fel-no-trims 只适用于单个 Vanta 核心的 --fel-media --fel-quality 对照')
    if args.fel_skip_runs:
        players = 1 + bool(args.yaoplayer) + bool(args.original_mpv)
        count = args.trials * players * (1 if args.fel_throughput else len(args.speeds))
        if not args.fel_media or args.fel_quality or not 0 < args.fel_skip_runs < count:
            parser.error('--fel-skip-runs 仅适用于性能补测，跳过次数需非负且小于本组总次数')
        if (args.output / 'fel.json').exists():
            parser.error('补测需要新的输出目录')
    if args.fel_no_drop and (not args.fel_media or args.fel_quality or args.fel_throughput):
        parser.error('--fel-no-drop 仅适用于 --fel-media 有时钟性能对比')
    if args.fel_throughput and not args.fel_media:
        parser.error('--fel-throughput 需要 --fel-media')
    if args.fel_present:
        if (args.fel_sdr == 'matched100' or args.yaoplayer or args.original_mpv or args.fel_standard or args.fel_throughput
                or args.no_vsync or args.with_audio or args.window != '1920x1080'):
            parser.error('呈现参考仅支持单核、reference 或 bright 档、默认时序和 1080p 桌面')
        fel_present(args)
    elif args.fel_media:
        if args.trials < 1 or min(args.speeds) <= 0 or args.until <= 4:
            parser.error('请指定正倍速、有效轮数和大于 4 秒的结束位置')
        if args.fel_throughput and (args.with_audio or args.fel_quality):
            parser.error('吞吐量测试需关闭音频和画面读回')
        if args.fel_standard and not args.fel_quality:
            parser.error('--fel-standard 仅适用于 --fel-quality')
        if args.fel_quality and (not args.sup or args.window != '1920x1080'):
            parser.error('画面对照需要 1080p 桌面和 --sup')
        compare_fel(args)
    else:
        if args.cache_reference and not args.hq_dovi_media:
            parser.error('--cache-reference 仅适用于 --hq-dovi-media')
        run(args.verify_direct,args.cb1_media,args.mpv,args.output,args.hq_dovi_media,args.cache_reference)
