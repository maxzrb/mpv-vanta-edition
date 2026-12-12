"""按固定帧校验和及运行时参考输出，检查三个 mpv 回归。"""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
SAMPLES = FATE / 'samples'
REFERENCE = FATE / 'ref'
FFMPEG = ROOT / 'ffmpeg/ffmpeg.exe'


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
