"""固定输入与参考输出，验证 3FP 式线程梯子的预测和迟滞升档。"""
import argparse
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FATE = ROOT / 'tools/fate'
OUT = ROOT / 'tmp/modernization/thread-ladder-fate'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--luajit', type=lambda value: Path(value).resolve(),
                        default=ROOT / 'luajit.exe')
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    result = subprocess.run([
        str(args.luajit),
        str(FATE / 'samples/thread-ladder-run.lua'),
        str(FATE / 'samples/thread-ladder.lua'),
    ], cwd=ROOT, capture_output=True, text=True, encoding='utf-8', timeout=30)
    if result.returncode != 0:
        raise SystemExit(result.stderr or result.stdout)
    actual = result.stdout.replace('\r\n', '\n')
    (OUT / 'actual.txt').write_text(actual, encoding='utf-8', newline='\n')
    reference = (FATE / 'ref/thread-ladder').read_text(encoding='utf-8')
    if actual != reference:
        raise SystemExit({'actual': actual, 'reference': reference})
    print(actual, end='')


if __name__ == '__main__':
    main()
