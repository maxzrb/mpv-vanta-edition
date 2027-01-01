"""按固定帧校验和及运行时参考输出，检查三个 mpv 回归。"""
import array
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
SAMPLES = FATE / 'samples'
REFERENCE = FATE / 'ref'
FFMPEG = ROOT / 'runtimes/ffmpeg/ffmpeg.exe'


def s16le_samples(data):
    if len(data) % 2:
        raise AssertionError('PCM16 数据长度为奇数')
    samples = array.array('h')
    samples.frombytes(data)
    if samples.itemsize != 2:
        raise AssertionError('当前 Python 的 short 不是 16 位')
    if sys.byteorder != 'little':
        samples.byteswap()
    return samples


def read_pcm16_wave(path):
    data = path.read_bytes()
    if len(data) < 12 or data[:4] != b'RIFF' or data[8:12] != b'WAVE':
        raise AssertionError(f'{path.name} 不是 RIFF/WAVE')
    position = 12
    fmt = payload = None
    while position + 8 <= len(data):
        chunk = data[position:position + 4]
        size = int.from_bytes(data[position + 4:position + 8], 'little')
        body = position + 8
        end = body + size
        if end > len(data):
            raise AssertionError(f'{path.name} 的 {chunk!r} 块越界')
        if chunk == b'fmt ':
            fmt = data[body:end]
        elif chunk == b'data':
            payload = data[body:end]
            break
        position = end + (size & 1)
    if fmt is None or payload is None or len(fmt) < 16:
        raise AssertionError(f'{path.name} 缺少 fmt 或 data 块')
    tag, channels, rate, _, block_align, bits = struct.unpack_from('<HHIIHH', fmt)
    if tag not in (1, 0xfffe) or bits != 16 or block_align != channels * 2:
        raise AssertionError(f'{path.name} 不是 16 bit PCM WAVE')
    if len(payload) % block_align:
        raise AssertionError(f'{path.name} 的 PCM 数据不完整')
    return channels, rate, s16le_samples(payload)


def goertzel_power(samples, start, stride, count, frequency, rate):
    coefficient = 2.0 * math.cos(2.0 * math.pi * frequency / rate)
    previous = before_previous = 0.0
    stop = start + count * stride
    for index in range(start, stop, stride):
        current = samples[index] + coefficient * previous - before_previous
        before_previous, previous = previous, current
    return previous * previous + before_previous * before_previous - coefficient * previous * before_previous


def quadratic_energy(samples, start, stride, count):
    stop = start + count * stride
    return float(sum(samples[index] * samples[index]
                     for index in range(start, stop, stride)))


def check_decoders(executable, run, env):
    # 与覆盖层 FATE 使用同一组独立参考帧、PCM 和固定样片。
    overlays = ROOT / 'tools/core-build/overlays'
    mvc = overlays / 'mvc/fate'
    vivid = overlays / 'av3a/fate'
    def decode(*args):
        output = subprocess.run([executable, '--no-config', '--load-scripts=no', '--no-msg-color', *args],
                                cwd=run, env=env, timeout=25, check=True, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT)
        return output.stdout.decode('utf-8', errors='replace')
    # 空 PID 里的伪 PES 不能额外生成视频轨，真正的 24 fps 视频应按原顺序输出。
    log = decode('--vo=null', '--no-audio', '--untimed', '--no-osc', '--term-status-msg=',
                 '--vf=lavfi=[showinfo]', '--msg-level=all=info,ffmpeg=v',
                 '--term-playing-msg=tracks=${track-list/count} pid=${track-list/0/src-id} codec=${track-list/0/codec}',
                 SAMPLES / 'cb1-null.m2ts')
    track = re.search(r'tracks=\d+ pid=\d+ codec=\w+', log)
    stamps = re.findall(r'pts_time:([0-9.]+)', log)
    result = (track.group() if track else 'missing') + '\n' + ' '.join(stamps) + '\n'
    if result != (REFERENCE / 'cb1-null').read_text(encoding='utf-8'):
        raise AssertionError(('M2TS 空 PID', result))
    for case, sample, mode, count in [
            ('pair', 'mvc-pair.ts', 'auto', 9),
            ('auto-raw', 'MVCDS-4.264', 'auto', 9), ('auto-mkv', 'mvc-test.mkv', 'auto', 9),
            ('auto-ts', 'mvc-test.ts', 'auto', 9), ('tab', 'MVCDS-4.264', 'tab', 9),
            ('2d', 'MVCDS-4.264', '2d', 9), ('ordering', 'mvc_display_ordering.264', 'auto', 8),
            ('h264-2d', 'h264_2d.264', 'auto', 3)]:
        opts = ['--demuxer-lavf-format=h264'] if case == 'ordering' else []
        log = decode('--vo=null', '--ao=null', '--msg-level=all=no,vd=v,ffmpeg=v', '--vf=lavfi=[showinfo]',
                     f'--frames={count}', f'--mvc-3d={mode}', *opts, mvc / 'samples' / sample)
        if case == 'pair':
            stamps = [float(v) for v in re.findall(r'pts_time:([0-9.]+)', log)]
            if len(stamps) != 9 or any(abs(t - i / 24) > .000002 for i, t in enumerate(stamps)):
                raise AssertionError(('MVC 双 PID 显示时间戳', stamps))
        values = re.findall(r'Opened edge264-mvc [^ ]+|Decoder format: [0-9]+x[0-9]+|stereo=(?:sbs2l|ab2l|mono)|s:[0-9]+x[0-9]+|checksum:[0-9A-F]{8}', log)
        if case == 'h264-2d' and 'Opened edge264' not in log:
            values.insert(0, 'standard-h264')
        result = '\n'.join(values) + '\n'
        (run / ('mvc-' + case)).write_text(result, encoding='utf-8', newline='\n')
        if result != (mvc / 'ref' / ('mvc-' + case)).read_text(encoding='utf-8'):
            raise AssertionError(f'MVC {case} 与参考帧不一致，见 {run}')
    for ext in ['av3a', 'mp4', 'ts']:
        wav = run / (ext + '.wav')
        decode('--no-video', '--ao=pcm', '--audio-format=s16', '--audio-channels=auto',
               '--ao-pcm-file=' + str(wav), vivid / 'samples' / ('av3a-ref8.' + ext))
        if wav.read_bytes() != (vivid / 'ref/av3a-ref8-yaoplayer.wav').read_bytes():
            raise AssertionError(f'AV3A {ext} 与参考 PCM 不一致，见 {run}')
    for mode, reference in [('speakers', 'av3a-ref8-yaoplayer.wav'), ('binaural', 'av3a-ref8-binaural-hrtf.pcm')]:
        audio = run / reference
        decode('--no-video', '--ao=pcm', '--audio-format=s16', '--audio-channels=auto',
               '--ad-av3a-render=' + mode, '--ao-pcm-waveheader=' + ('no' if mode == 'binaural' else 'yes'),
               '--ao-pcm-file=' + str(audio), vivid / 'samples/av3a-ref8.av3a')
        if audio.read_bytes() != (vivid / 'ref' / reference).read_bytes():
            raise AssertionError(f'AV3A {mode} 与参考音频不一致，见 {run}')

    motion = json.loads((vivid / 'ref/av3a-motion-reference.json').read_text(encoding='utf-8'))
    for name, expected_hash in motion['reference_files'].items():
        actual_hash = hashlib.sha256((vivid / 'ref' / name).read_bytes()).hexdigest()
        if actual_hash != expected_hash:
            raise AssertionError(f'AV3A 运动参考 {name} 哈希变化')

    frame_samples = motion['samples_per_frame']
    decoded_samples = motion['decoded_samples']
    sample_rate = motion['sample_rate']
    minimum_db = motion['minimum_side_advantage_db']
    output_checks = window_checks = lfe_checks = 0
    for case_name, motion_case in motion['cases'].items():
        sample = vivid / 'samples' / motion_case['sample']
        sample_hash = hashlib.sha256(sample.read_bytes()).hexdigest()
        if sample.stat().st_size != motion_case['sample_size'] or sample_hash != motion_case['sample_sha256']:
            raise AssertionError(f'AV3A 运动样本 {sample.name} 与固定参考不一致')
        for mode in ('speakers', 'binaural'):
            output = run / f'av3a-motion-{case_name}-{mode}.{"wav" if mode == "speakers" else "pcm"}'
            decode('--no-video', '--ao=pcm', '--audio-format=s16', '--audio-channels=auto',
                   '--ad-av3a-render=' + mode,
                   '--ao-pcm-waveheader=' + ('yes' if mode == 'speakers' else 'no'),
                   '--ao-pcm-file=' + str(output), sample)
            layout = motion['outputs'][mode]
            if mode == 'speakers':
                channels, rate, samples = read_pcm16_wave(output)
                if (channels, rate) != (layout['channels'], sample_rate):
                    raise AssertionError(f'AV3A 运动 {case_name} 7.1.4 格式错误')
                channels = layout['channels']
                frames = len(samples) // channels
            else:
                samples = s16le_samples(output.read_bytes())
                channels = layout['channels']
                if len(samples) % channels:
                    raise AssertionError(f'AV3A 运动 {case_name} 双耳 PCM 声道不完整')
                frames = len(samples) // channels
            if frames != decoded_samples:
                raise AssertionError(f'AV3A 运动 {case_name} {mode} 帧数 {frames} != {decoded_samples}')
            if mode == 'speakers' and motion_case['lfe_must_be_silent']:
                lfe = motion['outputs']['speakers']['lfe_channel']
                if any(samples[index] != 0 for index in range(lfe, len(samples), channels)):
                    raise AssertionError(f'AV3A 运动 {case_name} 7.1.4 LFE 非静音')
                lfe_checks += 1
            for window in motion_case['windows']:
                left_energy = right_energy = 0.0
                for frame in range(window['frame_start'], window['frame_end']):
                    base = frame * frame_samples * channels
                    for channel in layout['left_channels']:
                        if 'object_tone_hz' in motion_case:
                            left_energy += goertzel_power(
                                samples, base + channel, channels, frame_samples,
                                motion_case['object_tone_hz'], sample_rate)
                        else:
                            left_energy += quadratic_energy(samples, base + channel, channels, frame_samples)
                    for channel in layout['right_channels']:
                        if 'object_tone_hz' in motion_case:
                            right_energy += goertzel_power(
                                samples, base + channel, channels, frame_samples,
                                motion_case['object_tone_hz'], sample_rate)
                        else:
                            right_energy += quadratic_energy(samples, base + channel, channels, frame_samples)
                balance_db = 10.0 * math.log10((left_energy + 1.0) / (right_energy + 1.0))
                advantage = balance_db if window['expected_side'] == 'left' else -balance_db
                if advantage < minimum_db:
                    raise AssertionError(
                        f'AV3A 运动 {case_name} {mode} 帧窗口 '
                        f'{window["frame_start"]}:{window["frame_end"]} 偏向 {window["expected_side"]} '
                        f'优势仅 {advantage:.3f} dB，左/右 {balance_db:.3f} dB，见 {output}')
                window_checks += 1
            output_checks += 1
    print(f'MVC 8/8, AV3A 5/5, AV3A motion {output_checks}/8 outputs, '
          f'{window_checks}/32 direction windows, {lfe_checks}/3 HOA without LFE')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=Path, required=True)
    parser.add_argument('--ffmpeg', type=Path, default=FFMPEG)
    args = parser.parse_args()
    mpv = args.mpv.resolve(strict=True)
    ffmpeg_exe = args.ffmpeg.resolve(strict=True)
    sample = json.loads((SAMPLES / 'core-runtime.json').read_text(encoding='utf-8'))
    work = ROOT / 'tmp/modernization/targeted-core-fixes'
    work.mkdir(parents=True, exist_ok=True)
    run = Path(tempfile.mkdtemp(prefix='fate-', dir=work))
    print(run, flush=True)

    env = os.environ.copy()
    windows = Path(env['SYSTEMROOT'])
    for name in ('LUA_PATH', 'LUA_CPATH', 'LUA_INIT', 'MPV_HOME'):
        env.pop(name, None)
    for name in ('APPDATA', 'LOCALAPPDATA'):
        isolated = run / name
        isolated.mkdir()
        env[name] = str(isolated)
    env['PATH'] = os.pathsep.join(map(str, (windows / 'System32', windows)))
    env['LUA_CPATH'] = str(mpv.parent / '?.dll')

    check_decoders(mpv.with_suffix('.com'), run, env)

    def play(name, options):
        log = run / f'{name}.log'
        command = [str(mpv), '--player-operation-mode=cplayer', '--no-config',
                   '--load-scripts=no', '--no-audio',
                   '--hwdec=no', '--untimed', '--geometry=320x180',
                   '--msg-level=all=v', f'--log-file={log}', *options]
        try:
            status = subprocess.run(command, cwd=run, env=env, timeout=15,
                                    creationflags=subprocess.CREATE_NO_WINDOW).returncode
        except subprocess.TimeoutExpired:
            status = 'timeout'
        trace = log.read_text(encoding='utf-8') if log.exists() else ''
        return status, trace

    def ffmpeg(options, **kwargs):
        return subprocess.run([str(ffmpeg_exe), '-hide_banner', '-v', 'error',
                               *options], cwd=run, check=True, timeout=15, **kwargs)

    scene_tracks = run / 'scene-tracks.mkv'
    source_options = [arg for source in sample['scene_inputs']
                      for arg in ('-f', 'lavfi', '-i', source)]
    ffmpeg([*source_options, '-map', '0:v', '-map', '1:v', '-c:v', 'ffv1',
            '-threads', '1', str(scene_tracks)])
    layout = json.loads((SAMPLES / 'avs-scene-layout.json').read_text(encoding='utf-8'))
    # mpv 的 lavfi-complex 通过 API 解析，直接传入已转义的固定布局。
    layout['params'] = sample['scene_params']
    for layer in layout['inputs']:
        layer['params'] = sample['scene_params']
    scene = json.dumps(layout, separators=(',', ':')).replace(':', r'\:')
    graph = ('[vid1][vid2]libplacebo_scene=w=64:h=48:fps=4:format=rgba:'
             f"scene='{scene}'[vo]")
    output_video = run / 'scene.nut'
    status, _ = play('scene', ['--of=nut', '--ovc=rawvideo', f'--o={output_video}',
                               f'--frames={sample["scene_frames"]}',
                               f'--lavfi-complex={graph}', str(scene_tracks)])
    scene_reference = (REFERENCE / 'libplacebo-scene').read_text(encoding='utf-8')
    actual = ''
    if status == 0 and output_video.is_file():
        output = ffmpeg(['-i', str(output_video),
                         '-c:v', 'rawvideo', '-threads:v', '1', '-pix_fmt', 'rgba',
                         '-f', 'framemd5', '-'], stdout=subprocess.PIPE, text=True,
                        encoding='utf-8').stdout
        actual = re.sub(r'^#software: .*\n', '', output, flags=re.M)
        (run / 'scene.framemd5').write_text(actual, encoding='utf-8', newline='\n')
    if status == 0 and actual == scene_reference:
        lines = [f'libplacebo_scene: {sample["scene_frames"]} frames match libplacebo-scene']
    else:
        lines = [f'libplacebo_scene: exit={status}, framemd5 mismatch']

    angle_sample = run / 'angle.mkv'
    ffmpeg(['-f', 'lavfi', '-i', sample['angle_input'], '-c:v', 'ffv1',
            '-threads', '1', str(angle_sample)])
    gl_options = ['--vo=gpu-next', '--gpu-api=opengl',
                  f'--frames={sample["angle_frames"]}', str(angle_sample)]
    missing_egl = 'Failed to load LIBEGL.DLL'
    if (mpv.parent / 'LIBEGL.DLL').exists():
        parser.error('请指定缺 LIBEGL.DLL 的独立候选目录')
    status, trace = play('angle', ['--gpu-context=angle', *gl_options])
    if status in (1, 2) and missing_egl in trace and 'VO: [gpu-next]' not in trace:
        lines.append('ANGLE without LIBEGL.DLL: initialization failed cleanly')
    else:
        lines.append(f'ANGLE without LIBEGL.DLL: exit={status}')
    status, trace = play('opengl', ['--gpu-context=auto', *gl_options])
    if (status == 0 and missing_egl in trace and "Initializing GPU context 'win'" in trace
            and 'VO: [gpu-next]' in trace):
        lines.append('OpenGL auto without LIBEGL.DLL: WGL presented video')
    else:
        lines.append(f'OpenGL auto without LIBEGL.DLL: exit={status}')

    status, trace = play('luasocket', ['--idle=yes', '--vo=null',
                                      f'--script={SAMPLES / "core-runtime-socket.lua"}'])
    lua = re.search(r'FATE (LuaSocket packet count=.*)', trace)
    lines.append(lua[1] if status == 0 and lua else f'LuaSocket: exit={status}')
    actual = '\n'.join(lines) + '\n'
    (run / 'actual.txt').write_text(actual, encoding='utf-8', newline='\n')
    print(actual, end='')
    return int(actual != (REFERENCE / 'core-runtime').read_text(encoding='utf-8'))


if __name__ == '__main__':
    raise SystemExit(main())
