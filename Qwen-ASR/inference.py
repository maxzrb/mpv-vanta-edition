"""选择 Qwen 推理设备并报告实际绑定。"""
import ctypes as ct
from ctypes import wintypes as wt
from contextlib import contextmanager
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

import numpy as np
import asr_worker as upstream

ROOT = Path(__file__).resolve().parent
GPU = ROOT / 'packs' / 'cpu-gpu'
NPU = ROOT / 'packs' / 'npu'
DEVICES = ('auto', 'cpu', 'nvidia', 'amd', 'intel', 'npu')


def own_children():
    # mpv 取消任务时会终止 Python。用作业句柄让推理服务与 FFmpeg 一同退出。
    kernel = ct.WinDLL('kernel32', use_last_error=True)
    kernel.CreateJobObjectW.restype = wt.HANDLE
    kernel.GetCurrentProcess.restype = wt.HANDLE
    handle = wt.HANDLE(kernel.CreateJobObjectW(None, None))
    class Basic(ct.Structure):
        _fields_ = [('times', ct.c_int64 * 2), ('flags', wt.DWORD), ('min_ws', ct.c_size_t),
                    ('max_ws', ct.c_size_t), ('active', wt.DWORD), ('affinity', ct.c_size_t),
                    ('priority', wt.DWORD), ('scheduling', wt.DWORD)]
    class Extended(ct.Structure):
        _fields_ = [('basic', Basic), ('io', ct.c_uint64 * 6), ('memory', ct.c_size_t * 4)]
    limit = Extended()
    limit.basic.flags = 0x2000
    if not (handle and kernel.SetInformationJobObject(handle, 9, ct.byref(limit), ct.sizeof(limit))
            and kernel.AssignProcessToJobObject(handle, wt.HANDLE(kernel.GetCurrentProcess()))):
        raise ct.WinError(ct.get_last_error())
    return handle


class Vulkan(upstream.LlamaBackend):
    def load_on(self, card):
        exe = self._exe()
        main, projector = upstream._llama_weights(self.model_dir)
        self._port = upstream._free_port()
        args = [exe, '-m', main, '--mmproj', projector, '--host', '127.0.0.1', '--port', str(self._port),
                '--ctx-size', '4096', '--parallel', '1', '--threads', str(self.threads), '--threads-batch',
                str(self.threads), '--poll', '0', '--poll-batch', '0', '--temp', '0', '--n-predict',
                '256', '--cache-ram', '0', '--device', card['idx'], '--mmproj-device', card['idx'],
                '--split-mode', 'none', '--n-gpu-layers', 'all', '--verbosity', '4', '--cors-origins', 'http://127.0.0.1']
        with tempfile.TemporaryFile() as log:
            self._proc = subprocess.Popen(args, cwd=exe.parent, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                          stderr=log, creationflags=subprocess.CREATE_NO_WINDOW)
            try:
                self._wait_ready()
            finally:
                log.seek(0)
                startup = log.read().decode('utf-8', 'replace')
            if not re.search(r'offloaded\s+[1-9]\d*/\d+ layers to GPU', startup) or not re.search(
                    re.escape(card['idx']) + r'\s+model buffer size', startup):
                raise RuntimeError('llama.cpp 未确认在指定显卡加载模型层')
        self.provider = card['idx']

    def close(self):
        if self._proc is not None:
            self._proc.kill()
            self._proc.wait()
            self._proc = None


def cpu(threads):
    import sherpa_onnx as asr
    model = ROOT / 'model'
    recognizer = asr.OfflineRecognizer.from_qwen3_asr(
        conv_frontend=str(model/'conv_frontend.onnx'), encoder=str(model/'encoder.int8.onnx'),
        decoder=str(model/'decoder.int8.onnx'), tokenizer=str(model/'tokenizer'),
        num_threads=threads, provider='cpu', max_new_tokens=256)
    def decode(samples):
        stream = recognizer.create_stream()
        stream.accept_waveform(16000, samples)
        recognizer.decode_stream(stream)
        return '', stream.result.text
    return decode


@contextmanager
def backend(pack, device, threads, report):
    selected = None
    reason = ''
    try:
        if pack == 'npu' and device in ('auto', 'npu'):
            sys.path.insert(0, str(NPU / 'vendor'))
            try:
                import qwen3_ort as qv
                _, core = qv.openvino_core()
                if not any(d.split('.')[0] == 'NPU' for d in core.available_devices):
                    raise RuntimeError('OpenVINO 未检测到 Intel NPU')
                os.environ.setdefault('OV_CACHE_DIR', str(NPU/'cache'))
                engine = qv.Engine(str(ROOT/'model'), device='ov-npu', encoder_device='ov-cpu',
                                   decoder_device='ov-cpu', threads=threads, conv_bounded_frames=3200)
                bound = engine.conv.cm.get_property('EXECUTION_DEVICES')
                if not any(d.split('.')[0] == 'NPU' for d in bound) or not engine.verify(stages=['conv'])['conv']['ok']:
                    raise RuntimeError('NPU 前端未通过设备与数值核对')
            except Exception as exc:
                if device != 'auto': raise
                reason = str(exc)
            else:
                report('Intel NPU（卷积前端）＋ CPU（编码、解码）')
                def infer(samples):
                    r = engine.transcribe(np.asarray(samples, dtype=np.float32), max_new=256, pad30=False)
                    return r.get('language', ''), r.get('text', '')
                yield infer
                return
        elif pack == 'cpu-gpu' and device not in ('cpu','npu'):
            selected = Vulkan('vulkan', 'Vulkan', GPU/'model', GPU/'vulkan', threads, True)
            try:
                cards = selected._list_devices(selected._exe())
                vendor = {'amd': r'AMD|Radeon', 'intel': 'Intel', 'nvidia': 'NVIDIA',
                          'auto': r'NVIDIA|Radeon RX|Intel.*Arc'}[device]
                matches = [c for c in cards if re.search(vendor, c['name'], re.I)]
                if not matches: raise RuntimeError('未找到匹配的 Vulkan 显卡：' + device)
                card = max(matches, key=lambda c:c['vram_mb'])
                selected.load_on(card)
            except Exception as exc:
                selected.close()
                if device != 'auto': raise
                reason = str(exc)
            else:
                report(f"{card['name']}（{card['idx']}）")
                yield selected.transcribe
                return
        elif device != 'cpu':
            raise ValueError('所选设备与推理包不匹配')
        decode = cpu(threads)
        report('CPU（sherpa-onnx）' + ('，自动回退：' + reason if reason else ''))
        yield decode
    finally:
        if selected: selected.close()
