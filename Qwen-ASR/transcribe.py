"""为 Vanta 当前音轨生成 UTF-8 SRT。"""
import argparse
from pathlib import Path
import subprocess
import sys

HOME = Path(__file__).resolve().parent
sys.path.insert(0, str(HOME / 'vendor'))
sys.path.insert(0, str(HOME))
import numpy as np
import sherpa_onnx as asr
from inference import DEVICES, backend, own_children
from asr_worker import SubtitleAssembler, subtitle_audio_spans
from cpu_policy import configure_threads

RATE = 16000


def timestamp(samples):
    seconds, ms = divmod(round(samples * 1000 / RATE), 1000)
    minutes, seconds = divmod(seconds, 60)
    hours, minutes = divmod(minutes, 60)
    return f'{hours:02}:{minutes:02}:{seconds:02},{ms:03}'


PRESETS = {'economy': (8, 6), 'balanced': (6, 4), 'long': (8, 5), 'quick': (4, 2)}


def subtitles(source, infer, args):
    config = asr.VadModelConfig()
    config.sample_rate = RATE
    config.silero_vad.model = str(HOME / 'silero_vad.onnx')
    config.silero_vad.min_silence_duration = 0.4
    config.silero_vad.max_speech_duration = 10
    vad = asr.VoiceActivityDetector(config, buffer_size_in_seconds=45)
    if args.preset == 'speech':
        while True:
            chunk = source.read(2 * 8192)
            if chunk:
                vad.accept_waveform(np.frombuffer(chunk, dtype='<i2').astype(np.float32) / 32768)
            else:
                vad.flush()
            while not vad.empty():
                segment = vad.front
                samples, start = segment.samples, segment.start
                vad.pop()
                for offset in range(0, len(samples), 15 * RATE):
                    block = samples[offset:offset + 15 * RATE]
                    yield start + offset, start + offset + len(block), infer(block)[1]
            if not chunk: return

    window, step = PRESETS.get(args.preset, (args.window, args.step))
    if not 0.5 <= step <= window <= 30:
        raise ValueError('自定义窗口需为 0.5 至 30 秒，步长需在 0.5 秒与窗口长度之间')
    size, advance = round(window * RATE), round(step * RATE)
    assembler = SubtitleAssembler(round((window-step) * 10_000_000))
    start, buf = 0, b''
    while True:
        new = source.read(2 * size - len(buf))
        if not new: break
        buf += new
        samples = np.frombuffer(buf, dtype='<i2').astype(np.float32) / 32768
        begin, end = start * 625, (start + len(samples)) * 625
        vad.reset()
        vad.accept_waveform(samples)
        vad.flush()
        lang, text = ('', '') if vad.empty() else infer(samples)
        for cue in assembler.accept(begin, end, lang, text, subtitle_audio_spans(samples, begin, end)):
            yield cue.start / 625, cue.end / 625, cue.text
        if len(samples) < size: break
        buf = buf[2 * advance:]
        start += advance
    for cue in assembler.finish():
        yield cue.start / 625, cue.end / 625, cue.text


def recognize_range(args, infer, start, stop=None):
    ffmpeg = Path(sys.executable).parent.parent / 'ffmpeg' / 'ffmpeg.exe'
    if not ffmpeg.is_file():
        ffmpeg = HOME.parent / 'ffmpeg' / 'ffmpeg.exe'
    command = [str(ffmpeg), '-nostdin', '-hide_banner', '-loglevel', 'error',
               '-copyts', '-start_at_zero']
    if start: command.extend(['-ss', str(start / RATE)])
    command.extend(['-i', args.source, '-map', args.stream, '-vn', '-sn', '-dn'])
    if stop is not None: command.extend(['-t', str((stop-start) / RATE)])
    # 输入 seek 保留原片时间。将裁取点归零，同时保留音轨自身的起始延迟。
    command.extend(['-af', f'asetpts=PTS-({start}/{RATE})/TB,aresample=16000:async=1:first_pts=0',
                    '-ac', '1', '-f', 's16le', 'pipe:1'])
    with subprocess.Popen(command, stdout=subprocess.PIPE, creationflags=subprocess.CREATE_NO_WINDOW) as decoder:
        try:
            for begin, end, text in subtitles(decoder.stdout, infer, args):
                text = ' '.join(text.split())
                if text:
                    yield start + begin, start + end, text
            if decoder.wait():
                raise ValueError('FFmpeg 未能读完选定音轨')
        finally:
            decoder.stdout.close()
            if decoder.poll() is None:
                decoder.kill()
def write_cue(out, number, cue):
    begin, end, text = cue
    out.write(f'{number}\n{timestamp(begin)} --> {timestamp(end)}\n{text}\n\n')


def transcribe(args):
    threads = configure_threads(args.threads, own_children())
    def report(text):
        text += f' · {threads} 线程' + ('（仅大核）' if args.threads in ('8', '12') else '')
        print(text, file=sys.stderr, flush=True)
        if args.status: args.status.write_text(text, encoding='utf-8')
    start = max(0, round(args.offset * RATE))
    tail = []
    with backend(args.pack, args.device, threads, report) as infer:
        with args.stage.open('x', encoding='utf-8', newline='\n') as out:
            for cue in recognize_range(args, infer, start):
                tail.append(cue)
                write_cue(out, len(tail), cue)
                out.flush()
        if start:
            # 播放中的临时字幕继续使用后半段，完整文件单独按时间顺序生成。
            count = 0
            with Path(str(args.stage)+'.full').open('x', encoding='utf-8', newline='\n') as out:
                for cue in recognize_range(args, infer, 0, start):
                    count += 1
                    write_cue(out, count, cue)
                for cue in tail:
                    count += 1
                    write_cue(out, count, cue)
            return 0 if count else 2
    return 0 if tail else 2


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--threads', default='auto')
    parser.add_argument('--offset', type=float, default=0)
    parser.add_argument('--pack', choices=('cpu-gpu','npu'), default='cpu-gpu')
    parser.add_argument('--device', choices=DEVICES, default='auto')
    parser.add_argument('--preset', choices=('speech', *PRESETS, 'custom'), default='speech')
    parser.add_argument('--window', type=float, default=6)
    parser.add_argument('--step', type=float, default=4)
    parser.add_argument('--status', type=Path)
    parser.add_argument('--stream', required=True)
    parser.add_argument('--stage', type=Path, required=True)
    parser.add_argument('source')
    args = parser.parse_args()
    sys.stderr.reconfigure(encoding='utf-8')
    try:
        sys.exit(transcribe(args))
    except Exception as error:
        print(error, file=sys.stderr)
        sys.exit(1)
