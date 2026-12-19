"""由固定参数生成切轨用的 MKV、蓝光目录与 ISO。"""
import argparse
import json
from pathlib import Path
import struct
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SAMPLE = json.loads((ROOT / 'tools/fate/samples/sub-cache.json').read_text(encoding='utf-8'))


def segment(pts, kind, payload):
    return struct.pack('>2sIIBH', b'PG', int(pts * 90000), 0, kind, len(payload)) + payload


def subtitle(x, stress=False):
    # 两轨白块分居左右，避开画面内容。压力样本改用逐像素交错的调色板索引。
    y = SAMPLE['y']
    width, height = (480, 96) if stress else (96, 48)
    palette = bytes.fromhex('000001eb8080ff02808080ff')
    line = bytes([1, 2]) * 240 if stress else bytes.fromhex('00c06001')
    bitmap = struct.pack('>HH', width, height) + (line + b'\0\0') * height
    obj = bytes.fromhex('000000c0') + len(bitmap).to_bytes(3, 'big') + bitmap
    window = struct.pack('>BBHHHH', 1, 0, x, y, width, height)
    starts = [i + .15 for i in range(36)] if stress else SAMPLE['starts']
    packets = []
    for i, pts in enumerate(starts):
        pcs = struct.pack('>HHBHB3B', 1920, 1080, 0x20, 2 * i, 128, 0, 0, 1)
        pcs += struct.pack('>HBBHH', 0, 0, 0, x, y)
        for kind, data in [(22, pcs), (23, window), (20, palette), (21, obj), (128, b'')]:
            packets.append(segment(pts, kind, data))
        if not stress:
            end = pts + SAMPLE['duration']
            clear = struct.pack('>HHBHB3B', 1920, 1080, 0x20, 2 * i + 1, 0, 0, 0, 0)
            packets.extend([segment(end, 22, clear), segment(end, 128, b'')])
    return b''.join(packets)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--output', type=Path, required=True)
    cli.add_argument('--tsmuxer', type=Path, required=True)
    args = cli.parse_args()
    folder = args.output.resolve()
    folder.mkdir(parents=True, exist_ok=False)

    def encode(*opts):
        subprocess.run([ROOT / 'runtimes/ffmpeg/ffmpeg.exe', '-nostdin', '-v', 'error', *opts],
                       cwd=folder, check=True, timeout=180)

    for label, x in zip('AB', SAMPLE['positions'], strict=True):
        (folder / (label + '.sup')).write_bytes(subtitle(x))
        cues = []
        for i, start in enumerate(SAMPLE['starts'], 1):
            end = start + SAMPLE['duration']
            times = f'00:00:{start:06.3f} --> 00:00:{end:06.3f}'.replace('.', ',')
            cues.append(f'{i}\n{times}\n{label}-{i}\n')
        (folder / (label + '.srt')).write_text('\n'.join(cues), encoding='utf-8', newline='\n')

    encode('-f', 'lavfi', '-i', SAMPLE['video'], '-c:v', 'libx264', '-preset', 'veryfast',
           '-profile:v', 'high', '-level', '4.1', '-threads', '4', '-b:v', '12M',
           '-maxrate', '16M', '-bufsize', '16M', '-x264-params',
           'keyint=24:min-keyint=24:scenecut=0:bframes=0:aud=1:repeat-headers=1', 'video.mkv')
    # 先保留视频时间戳再混流，避免裸 H.264 起始数秒的音视频包交错失真。
    encode('-i', 'video.mkv', '-c:v', 'copy', '-bsf:v', 'h264_mp4toannexb', 'clip.h264')
    encode('-f', 'lavfi', '-i', SAMPLE['audio'], '-c:a', 'ac3', '-b:a', '192k', 'silent.ac3')
    for ext in ('sup', 'srt'):
        encode('-i', 'video.mkv', '-i', 'silent.ac3', '-i', 'A.' + ext, '-i', 'B.' + ext,
               '-map', '0:v', '-map', '1:a', '-map', '2:s', '-map', '3:s', '-c', 'copy', f'clip-{ext}.mkv')
    encode('-i', 'clip-srt.mkv', '-map', '0:v', '-map', '0:a', '-map', '0:s:0', '-c', 'copy', 'single.mkv')
    (folder / 'load.sup').write_bytes(subtitle(300, stress=True))
    tracks = ['-map', '1:s'] * (SAMPLE['stress_tracks'] - 1)
    encode('-i', 'clip-sup.mkv', '-i', 'load.sup', '-map', '0:v', '-map', '0:a', '-map', '0:s:0',
           *tracks, '-c', 'copy', 'many.mkv')
    (folder / 'input.meta').write_text('''MUXOPT --blu-ray --vbr --vbv-len=500
V_MPEG4/ISO/AVC, "clip.h264", fps=24, insertSEI, contSPS
A_AC3, "silent.ac3", lang=eng
S_HDMV/PGS, "A.sup", lang=eng
S_HDMV/PGS, "B.sup", lang=chi
''', encoding='utf-8', newline='\n')
    meta = (folder / 'input.meta').read_text(encoding='utf-8')
    (folder / 'split.meta').write_text(meta.replace('--vbr', '--split-duration=12s --vbr'),
                                       encoding='utf-8', newline='\n')
    for target in ('disc', 'disc.iso', 'split'):
        options = 'split.meta' if target == 'split' else 'input.meta'
        subprocess.run([args.tsmuxer.resolve(), options, target], cwd=folder,
                       check=True, timeout=90, stdout=subprocess.DEVNULL)


if __name__ == '__main__':
    main()
