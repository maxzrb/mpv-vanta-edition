"""固定窗口与视频源，验证 CPU/GPU 采样前后统计面板字号和行位不变。"""
import argparse
import json
from pathlib import Path
import runpy
import time

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
OUT = ROOT / 'tmp/modernization/stats-layout-fate'
NAME = 'stats-layout'
Player = runpy.run_path(str(ROOT / 'tools/validate-modernization.py'))['Player']
create_config = runpy.run_path(str(ROOT / 'tools/isolated-config.py'))['create_config']


def wait_value(getter, predicate, deadline, label):
    while time.monotonic() < deadline:
        value = getter()
        if predicate(value):
            return value
        time.sleep(.02)
    raise AssertionError((label, getter()))


def gpu_count(sample):
    gpu = (sample or {}).get('gpu') or {}
    return len(gpu) if isinstance(gpu, dict) else len(gpu)


def open_and_sample(player, deadline):
    wait_value(lambda: player.get('osd-dimensions'), lambda value: value and value.get('h'),
               deadline, 'OSD 尺寸')
    player.command('script-binding', 'stats/display-stats-toggle')
    layout = wait_value(lambda: player.get('user-data/stats/layout'),
                        lambda value: isinstance(value, dict) and value.get('canvas_height'),
                        deadline, '首次排版')
    state = player.get('user-data/stats/system-sample')
    opened = f'gpu={gpu_count(state)} canvas={layout["canvas_height"]:.6f}'
    sampled = wait_value(
        lambda: (player.get('user-data/stats/layout'),
                 player.get('user-data/stats/system-sample')),
        lambda value: isinstance(value[0], dict) and
            value[0].get('canvas_height') == layout['canvas_height'] and
            gpu_count(value[1]) > 0,
        deadline, 'CPU/GPU 采样')
    sampled_layout, sampled_state = sampled
    sampled_line = f'gpu={gpu_count(sampled_state)} canvas={sampled_layout["canvas_height"]:.6f}'
    return opened, sampled_line


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv', type=lambda value: Path(value).resolve(), default=ROOT / 'mpv.exe')
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    sample = json.loads((FATE / 'samples' / (NAME + '.json')).read_text(encoding='utf-8'))
    config = create_config('stats-layout-fate', exclude_scripts=['window-size-position.lua'])
    player = Player([
        '--config-dir=' + str(config), '--gpu-api=d3d11', '--geometry=' + sample['geometry'],
        '--pause=yes', '--script-opts=stats-font_size=' + str(sample['font_size']),
        sample['source'],
    ], NAME, executable=args.mpv)
    deadline = time.monotonic() + sample['wait_seconds']
    try:
        player.wait_video()
        opened, sampled = open_and_sample(player, deadline)
    finally:
        player.close()
    assert opened.split()[0] == 'gpu=0', opened
    lines = [
        f'd3d11 open {opened}',
        f'd3d11 sampled {sampled}',
        'd3d11 stable PASS',
    ]
    actual = '\n'.join(lines) + '\n'
    (OUT / 'actual.txt').write_text(actual, encoding='utf-8', newline='\n')
    reference = (FATE / 'ref' / NAME).read_text(encoding='utf-8')
    if actual != reference:
        raise SystemExit((actual, reference))
    log = player.log.read_text(encoding='utf-8', errors='replace')
    errors = [line for line in log.splitlines()
              if '[e]' in line or '[f]' in line or 'Lua error:' in line]
    assert not errors, errors[:10]
    print(actual, end='')


if __name__ == '__main__':
    main()
