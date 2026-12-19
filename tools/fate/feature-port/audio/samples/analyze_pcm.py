"""读取 mpv PCM 输出，输出各声道 RMS 与活动声道号；仅用于 FATE 观测。"""
import math
import struct
import sys


def chunks(blob):
    offset = 12
    while offset + 8 <= len(blob):
        name = blob[offset:offset + 4]
        size = struct.unpack_from('<I', blob, offset + 4)[0]
        yield name, offset + 8, size
        offset += 8 + size + (size & 1)


path, part = sys.argv[1], (sys.argv[2] if len(sys.argv) > 2 else 'all')
blob = open(path, 'rb').read()
fmt = data = None
for name, offset, size in chunks(blob):
    if name == b'fmt ':
        fmt = (offset, size)
    elif name == b'data':
        data = (offset, size)
if not fmt or not data:
    raise SystemExit('missing fmt/data')
offset, _ = fmt
tag, channels, rate, _, align, bits = struct.unpack_from('<HHIIHH', blob, offset)
subtag = struct.unpack_from('<I', blob, offset + 24)[0] if tag == 0xFFFE else tag
offset, size = data
frames = size // align
start = int(frames * 0.75) if part == 'tail' else 0
frames -= start
step = bits // 8
if subtag not in (3, 1) or step not in (2, 4):
    raise SystemExit(f'unsupported pcm {subtag}/{bits}')
rms = []
for channel in range(channels):
    total = 0.0
    count = 0
    for frame in range(start, start + frames, 2):
        position = offset + frame * align + channel * step
        if subtag == 3:
            value = struct.unpack_from('<f', blob, position)[0]
        else:
            value = struct.unpack_from('<h', blob, position)[0] / 32768.0
        total += value * value
        count += 1
    rms.append(round(math.sqrt(total / max(count, 1)), 4))
active = [index + 1 for index, value in enumerate(rms) if value >= 0.005]
print('channels=' + str(channels))
print('rate=' + str(rate))
print('rms=' + ','.join(str(value) for value in rms))
print('active=' + ','.join(str(value) for value in active))
