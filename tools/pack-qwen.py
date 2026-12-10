"""构建包含 CPU、Vulkan 和 Intel NPU 后端的单一 03 语音字幕包。"""
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
output = Path(sys.argv[1]).resolve()
version = sys.argv[2]
if not re.fullmatch(r'\d+\.\d+\.\d+', version):
    raise ValueError('版本号应为 X.Y.Z')
output.mkdir(parents=True, exist_ok=True)
name = f'03-mpv-qwen-asr-v{version}.7z'
build = root / 'tmp' / 'package-build'
build.mkdir(parents=True, exist_ok=True)
ignore = shutil.ignore_patterns('__pycache__', '*.pyc', '*.pyo', 'cache', '*.log')
with tempfile.TemporaryDirectory(dir=build) as temp:
    stage = Path(temp) / 'files'
    qwen = stage / 'Qwen-ASR'
    qwen.mkdir(parents=True)
    for item in ['transcribe.py','inference.py','cpu_policy.py','asr_worker.py','qwen3_ort.py',
                 'LICENSE-3FP.txt','silero_vad.onnx','licenses','model','vendor',
                 'packs/cpu-gpu/model','packs/cpu-gpu/vulkan','packs/npu/vendor']:
        src = root / 'Qwen-ASR' / item
        if src.is_dir(): shutil.copytree(src, qwen/item, ignore=ignore)
        else: shutil.copy2(src, qwen/item)
    runtime = qwen / 'runtime'
    runtime.mkdir()
    for filename in ('python.exe','python314.dll','python3.dll','python314.zip','vcruntime140.dll',
                     'vcruntime140_1.dll','libffi-8.dll','libcrypto-3.dll','libssl-3.dll','sqlite3.dll'):
        shutil.copy2(root/filename, runtime)
    for pyd in root.glob('*.pyd'): shutil.copy2(pyd, runtime)
    (runtime/'python314._pth').write_text('python314.zip\n.\n../vendor\n', encoding='utf-8')
    site = root/'Lib/site-packages'
    for package in [site/'numpy', site/'numpy.libs', *site.glob('numpy-*.dist-info')]:
        destination = qwen/'vendor'/package.name
        # Qwen-ASR/vendor 可能已包含同版本 numpy，先清掉再复制，保证重复构建一致。
        if destination.exists():
            shutil.rmtree(destination)
        shutil.copytree(package, destination, ignore=ignore)
    for required in ['model/encoder.int8.onnx','model/decoder.int8.onnx','model/conv_frontend.onnx',
                     'model/tokenizer/vocab.json','model/tokenizer/tokenizer_config.json','model/tokenizer/merges.txt',
                     'packs/cpu-gpu/model/Qwen3-ASR-0.6B-Q8_0.gguf','packs/cpu-gpu/model/mmproj-Qwen3-ASR-0.6B-Q8_0.gguf',
                     'packs/cpu-gpu/vulkan/llama-server.exe','packs/npu/vendor/openvino/libs/openvino_intel_npu_plugin.dll']:
        if not (qwen/required).is_file(): raise FileNotFoundError(required)
    script = stage/'portable_config/scripts/sub-qwen.lua'
    script.parent.mkdir(parents=True)
    shutil.copy2(root/'portable_config/scripts/sub-qwen.lua', script)
    (qwen/'PACKAGE.txt').write_text(f'Vanta Qwen ASR v{version}\nCPU / Vulkan / Intel NPU\n', encoding='utf-8')
    archive = Path(temp)/name
    subprocess.run([root/'7z.exe','a','-t7z','-mx=3','-mmt=4','-bd',archive,'.'], cwd=stage, check=True)
    subprocess.run([root/'7z.exe','t','-bd',archive], check=True)
    archive.replace(output/name)
print(output/name)
