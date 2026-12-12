import difflib
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "VantaInstaller/tests/RescanRegression/RescanRegression.csproj"
SAMPLE = ROOT / "tools/fate/samples/vanta-release-metadata.json"
REFERENCE = ROOT / "tools/fate/ref/vanta-release-metadata"


def main():
    subprocess.run(["dotnet", "build", str(PROJECT), "--nologo", "--verbosity", "quiet"], cwd=ROOT, check=True)
    actual = subprocess.check_output(
        ["dotnet", "run", "--no-build", "--project", str(PROJECT), "--", "--release-metadata-fate", str(SAMPLE)],
        cwd=ROOT,
        encoding="utf-8",
    )
    expected = REFERENCE.read_text(encoding="utf-8")
    if actual != expected:
        sys.stderr.writelines(difflib.unified_diff(
            expected.splitlines(keepends=True), actual.splitlines(keepends=True),
            fromfile="ref/vanta-release-metadata", tofile="actual",
        ))
        return 1
    print(f"vanta-release-metadata: {len(expected.splitlines())} cases passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
