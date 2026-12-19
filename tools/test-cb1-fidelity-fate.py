"""用真实 D3D11 窗口输出对照原始 CB1 的逐帧 RGB48 参考。"""
import argparse
import hashlib
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
PLAYER = runpy.run_path(str(ROOT / 'tools/validate-modernization.py'))['Player']
FFMPEG = ROOT / 'runtimes/ffmpeg/ffmpeg.exe'


def capture(exe, mode, media, folder, start, count, hwdec, width, height):
    args = ['--no-config', '--load-scripts=no', '--no-audio', '--no-sub', '--no-osc',
            '--osd-level=0', '--framedrop=no', '--hwdec=' + hwdec, '--vo=gpu-next',
            '--gpu-api=d3d11', '--gpu-context=d3d11', '--focus-on=never',
            f'--geometry={width}x{height}', '--no-border', '--pause', '--start=' + str(start),
            '--screenshot-format=png', '--screenshot-png-compression=0',
            '--screenshot-high-bit-depth=yes', '--target-colorspace-hint=no',
            '--msg-level=vo/gpu-next=trace,vo/gpu-next/libplacebo=error',
            '--hdr-compute-peak=no', '--dither-depth=no', '--cb1-' + mode + '=yes']
    if mode == 'hdr10':
        args += ['--target-prim=bt.2020', '--target-trc=pq', '--target-peak=1000',
                 '--target-contrast=200000']
    else:
        args += ['--target-prim=bt.709', '--target-trc=gamma2.4', '--target-peak=100',
                 '--hdr-reference-white=100']
    if os.environ.get('CB1_OFF'):
        args.append('--cb1-stability=no')
    player = PLAYER([*args, str(media)], str(folder / mode), executable=exe)
    pts = []
    try:
        player.wait_video()
        if os.environ.get('CB1_DESKTOP'):
            import win32api
            import win32service
            import win32process
            desk = win32service.GetThreadDesktop(win32api.GetCurrentThreadId())
            assert win32service.GetUserObjectInformation(desk, 2) == os.environ['CB1_DESKTOP']
            assert any(win32process.GetWindowThreadProcessId(w)[1] == player.process.pid
                       for w in desk.EnumDesktopWindows()), '播放器未在指定桌面'
        for i in range(count):
            if i:
                step = player.command('frame-step')
                assert step['error'] == 'success'
            deadline = time.monotonic() + 8
            while True:
                t = player.get('time-pos')
                if (t is not None and (not i or t > pts[-1]) and player.get('pause')
                        and not player.get('seeking') and player.get('vo-configured')
                        and player.get('video-target-params/cb1-mapping') == mode):
                    break
                if time.monotonic() > deadline:
                    raise TimeoutError((i, t))
            pts.append(t)
            assert player.get('video-target-params/cb1-mapping') == mode, (i, t)
            if media.name == 'cb1-cm4.mkv' and mode == 'hdr10':
                assert player.get('video-target-params/cb1-l8-applied'), (i, t, 'L8')
            if hwdec != 'no':
                assert player.get('hwdec-current') == hwdec
            png = folder / f'{i:03}.png'
            shot = player.command('screenshot-to-file', str(png), 'window')
            assert shot['error'] == 'success'
            with png.open('rb') as f:
                assert f.read(25)[24] == 16
    finally:
        player.close()
    log = player.log.read_text(encoding='utf8')
    assert 'probe unavailable' not in log and 'Failed rendering frame' not in log
    if 'CB1 stability pts=' in log and media.name in ('cb1-fidelity.mkv', 'cb1-cm4.mkv'):
        assert 'guard=1' not in log, '正常输入发生误拦截'
    # 固定通道顺序，不对像素应用色彩转换，也不使用带时间标记的容器哈希。
    rgb = subprocess.check_output([FFMPEG, '-v', 'error', '-nostdin', '-threads', '1',
                                   '-i', folder / '%03d.png', '-pix_fmt', 'rgb48le',
                                   '-f', 'rawvideo', '-'], timeout=30)
    stride = width * height * 6
    assert len(rgb) == count * stride
    return pts, [rgb[i:i+stride] for i in range(0, len(rgb), stride)]


def main():
    sys.stdout.reconfigure(newline='\n')
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=Path, required=True)
    parser.add_argument('--mode', choices=['sdr', 'hdr10'], required=True)
    parser.add_argument('--hwdec', default='no', choices=['no', 'd3d11va'])
    inputs = parser.add_mutually_exclusive_group()
    inputs.add_argument('--sunrise', action='store_true')
    inputs.add_argument('--cm4', action='store_true')
    inputs.add_argument('--stability-sample', action='store_true')
    parser.add_argument('--off', action='store_true')
    args = parser.parse_args()
    if args.off:
        os.environ['CB1_OFF']='1'
    out = ROOT / 'tmp/modernization/cb1-fidelity'
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        if args.stability_sample:
            media = FATE / 'samples/cb1-stability.mkv'
            pts, frames = capture(args.mpv.resolve(strict=True), args.mode, media,
                                  Path(tmp), 0, 24, args.hwdec, 320, 192)
        elif args.sunrise:
            media = Path(os.environ['CB1_SUNRISE']).resolve(strict=True)
            pts, frames = capture(args.mpv.resolve(strict=True), args.mode, media,
                                  Path(tmp), 6309.303, 80, args.hwdec, 480, 200)
        else:
            media = FATE / 'samples' / ('cb1-cm4.mkv' if args.cm4 else 'cb1-fidelity.mkv')
            pts, frames = capture(args.mpv.resolve(strict=True), args.mode, media,
                                  Path(tmp), 0, 64, args.hwdec, 320, 192)
        for i, (t, rgb) in enumerate(zip(pts, frames)):
            expected = (6309.303 + i * 1001 / 24000 if args.sunrise else i / 24)
            assert abs(t - expected) <= .0011, (i, t)
            print(f'{i:02} {hashlib.sha256(rgb).hexdigest()}')


if __name__ == '__main__':
    main()
