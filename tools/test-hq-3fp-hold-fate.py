"""用有 B 帧的稀疏 SEI 样本核对实际呈现帧的 MaxCLL。"""
import argparse
import json
import re
import runpy
import subprocess
import time
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SUITE = runpy.run_path(str(ROOT / 'tools/test-hq-3fp-output-fate.py'))
OUT = SUITE['OUT']


def fixture():
    base = next(path for path in SUITE['STATIC_HDR']['fixtures']() if path.stem == 'pq-cll-97')
    ffmpeg = [str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-v', 'error']
    annex = subprocess.check_output(ffmpeg + ['-i', str(base), '-c', 'copy', '-bsf:v',
                                             'hevc_mp4toannexb', '-f', 'hevc', '-'])
    nals = [n for n in re.split(rb'\x00\x00\x00?\x01', annex) if n]
    assert sum(16 <= ((n[0] >> 1) & 63) < 24 for n in nals) == 1
    sample = json.loads((ROOT / 'tools/fate/samples/hq-3fp-hold.json').read_text(encoding='utf-8'))
    stream = bytearray()
    for peak in sample['gop_maxcll']:
        for n in nals:
            if peak and 16 <= (n[0] >> 1) & 63 < 24:
                settings = dict(SUITE['SAMPLE']['hdr10plus_active'], maxscl=[peak * 10] * 3)
                stream.extend(SUITE['hdr10plus_sei'](settings))
            stream.extend(b'\x00\x00\x00\x01' + n)
    source, media = OUT / 'sparse.hevc', OUT / 'sparse.mkv'
    source.write_bytes(stream)
    # mkvmerge 从 HEVC POC 恢复显示时间戳，保留 B 帧重排。
    subprocess.run(['mkvmerge', '--quiet', '-o', str(media), '--default-duration', '0:24fps', str(source)],
                   check=True, timeout=20)
    frames = json.loads(subprocess.check_output(['ffprobe', '-v', 'error', '-select_streams', 'v:0',
                        '-show_entries', 'frame=pts_time,pict_type', '-of', 'json', str(media)], timeout=20))['frames']
    assert any(frame['pict_type'] == 'B' for frame in frames)
    assert [round(float(frame['pts_time']) * 24) for frame in frames] == list(range(24 * len(sample['gop_maxcll'])))
    return media


def trial(executable, media, ref, thin):
    create = runpy.run_path(str(ROOT / 'tools/gpu-readback.py'))['create_player']
    # FFmpeg 的 HEVC 解码器会逐帧重复已经解析的 SEI。用源 PTS 在 VO 前构造真正的空帧。
    sample = json.loads((ROOT / 'tools/fate/samples/hq-3fp-hold.json').read_text(encoding='utf-8'))
    keep = '+'.join(f'eq(round(t*24),{i * 24})' for i, peak in enumerate(sample['gop_maxcll']) if peak)
    filters = [f"--vf=lavfi=[sidedata=mode=delete:type=DYNAMIC_HDR_PLUS:enable='not({keep})']"] if thin else []
    p, probe = create(['--no-config', '--vo=gpu-next', '--gpu-api=d3d11', '--hwdec=no', '--no-audio',
                       '--pause', '--geometry=256x256', '--osd-level=0', '--osc=no', '--target-trc=scrgb',
                       '--target-prim=bt.709', '--target-peak=1000', '--target-colorspace-hint=yes',
                       '--target-colorspace-hint-mode=target', '--target-colorspace-hint-strict=yes',
                       '--hq-3fp-color=yes', *filters], 'hq-3fp-sparse', executable=executable, idle=True)
    try:
        # 先等脚本启动和读回挂载结束，再创建首个 D3D11 设备，沿用输出测试的时序。
        reply = p.command('loadfile', str(media), 'replace')
        assert reply['error'] == 'success', reply
        p.wait_video()
        last_frame = max(map(int, ref))
        for frame in range(last_frame + 1):
            deadline = time.monotonic() + 5
            while round(p.get('time-pos') * 24) != frame:
                assert time.monotonic() < deadline, frame
                time.sleep(.01)
            if str(frame) in ref:
                expected = ref[str(frame)]
                while True:
                    signal = probe.script.exports_sync.hdrsignal()
                    if signal and signal.get('max_cll') == expected:
                        break
                    assert time.monotonic() < deadline, (frame, expected, signal)
                    time.sleep(.02)
                print(f'{frame} {expected}', flush=True)
            if frame < last_frame:
                assert p.command('frame-step')['error'] == 'success'
        if not thin:
            return
        # 在末段刚收到新的场景后跳回无 SEI 的 IDR，队列应丢弃旧保持值。
        assert p.command('seek', 2, 'absolute+exact')['error'] == 'success'
        deadline = time.monotonic() + 5
        while True:
            pos = p.get('time-pos')
            signal = probe.script.exports_sync.hdrsignal()
            if pos == 2 and signal and signal.get('max_cll') == 97:
                break
            assert time.monotonic() < deadline, (pos, signal)
            time.sleep(.02)
        print('seek 97', flush=True)
    finally:
        p.close()
        probe.close()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=Path, default=ROOT / 'mpv.exe')
    parser.add_argument('--declared-mpv', type=Path, help='通过 FFmpeg codecpar 提供流级声明的维护构建')
    args = parser.parse_args()
    reference = json.loads((ROOT / 'tools/fate/ref/hq-3fp-hold').read_text(encoding='utf-8'))
    sparse = fixture()
    trial(args.mpv.resolve(), sparse, reference['decoder_repeat'], False)
    trial(args.mpv.resolve(), sparse, reference['undeclared'], True)
    if args.declared_mpv:
        trial(args.declared_mpv.resolve(), sparse, reference['declared'], True)
