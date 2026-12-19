"""G7 侧边悬停缩略图播放列表的标准 FATE 回归。

固定样例来自 samples/ 下的三段纯色短片。测试在 tmp/finish/skip/ 内建立
隔离配置并启动真实 mpv，只通过 IPC 和只读状态检查默认关闭、侧边布局、
缩略图缓存、观看进度、悬停展开/收起以及关闭后的原有行为。
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import time
from pathlib import Path
from typing import Any, Callable


HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
SAMPLES = HERE / "samples"
REFERENCE = HERE / "ref" / "playlist-preview"
RUN_ROOT = (REPO / "tmp" / "finish" / "skip").resolve()


class MpvIPC:
    def __init__(self, command: list[str], pipe_path: str, cwd: Path, env: dict[str, str]):
        self.pipe_path = pipe_path
        self.process = subprocess.Popen(
            command,
            cwd=cwd,
            env=env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )
        self.file = None
        for _ in range(500):
            if self.process.poll() is not None:
                break
            try:
                self.file = open(pipe_path, "r+b", buffering=0)
                break
            except FileNotFoundError:
                time.sleep(0.02)
        if self.file is None:
            self.close()
            raise RuntimeError("隔离 mpv 的 IPC 未启动")
        self.request_id = 0

    def command(self, *args: Any) -> Any:
        self.request_id += 1
        request_id = self.request_id
        payload = json.dumps(
            {"command": list(args), "request_id": request_id},
            ensure_ascii=False,
        ).encode("utf-8") + b"\n"
        self.file.write(payload)
        while True:
            line = self.file.readline()
            if not line:
                raise RuntimeError("mpv IPC 提前关闭")
            value = json.loads(line)
            if value.get("request_id") != request_id:
                continue
            if value.get("error") != "success":
                raise RuntimeError(f"mpv 命令失败：{args!r} -> {value!r}")
            return value.get("data")

    def get(self, name: str) -> Any:
        return self.command("get_property", name)

    def optional(self, name: str, default: Any = None) -> Any:
        try:
            return self.get(name)
        except RuntimeError as error:
            if "property not found" in str(error) or "property unavailable" in str(error):
                return default
            raise

    def message(self, target: str, *args: Any) -> Any:
        return self.command("script-message-to", target, *args)

    def close(self) -> None:
        try:
            if self.file:
                self.command("quit")
        except Exception:
            pass
        if self.file:
            self.file.close()
            self.file = None
        try:
            self.process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait(timeout=5)


def wait_value(ipc: MpvIPC, name: str, predicate: Callable[[Any], bool], timeout: float = 12) -> Any:
    deadline = time.monotonic() + timeout
    value = None
    while time.monotonic() < deadline:
        value = ipc.optional(name)
        if predicate(value):
            return value
        time.sleep(0.05)
    raise RuntimeError(f"等待 {name} 超时，最后值：{value!r}")


def copy_isolated_runtime(run: Path, mpv_dir: Path) -> tuple[Path, Path]:
    config = run / "config"
    scripts = config / "scripts" / "uosc"
    modules = config / "script-modules"
    options = config / "script-opts"
    scripts.parent.mkdir(parents=True)
    options.mkdir(parents=True)
    shutil.copytree(mpv_dir / "portable_config" / "scripts" / "uosc", scripts)
    shutil.copytree(mpv_dir / "portable_config" / "script-modules", modules)
    # 空配置使用 uosc 代码内默认值，避免读取用户偏好。
    (options / "uosc.conf").write_text("", encoding="utf-8", newline="\n")
    themes = mpv_dir / "portable_config" / "script-opts" / "uosc-themes.json"
    if themes.exists():
        shutil.copyfile(themes, options / themes.name)
    return config, scripts


def parse_rects(value: Any) -> list[dict[str, float]]:
    if not isinstance(value, list):
        return []
    return [item for item in value if isinstance(item, dict)]


def number_equals(expected: int) -> Callable[[Any], bool]:
    def predicate(value: Any) -> bool:
        try:
            return int(value) == expected
        except (TypeError, ValueError):
            return False

    return predicate


def classify_bgra_files(cache_dir: Path) -> tuple[int, bool, bool]:
    files = sorted(cache_dir.glob("*.bgra")) if cache_dir.exists() else []
    colors: set[str] = set()
    rounded = True
    for path in files:
        raw = path.read_bytes()
        width = height = 0
        for candidate_width in range(32, 202, 2):
            for candidate_height in range(18, 122, 2):
                if candidate_width * candidate_height * 4 == len(raw):
                    width, height = candidate_width, candidate_height
                    break
            if width:
                break
        if not width:
            rounded = False
            continue
        corner_alpha = raw[3]
        center = ((height // 2) * width + width // 2) * 4
        blue, green, red, alpha = raw[center : center + 4]
        if corner_alpha > 8 or alpha < 240:
            rounded = False
        if red > green + 90 and red > blue + 90:
            colors.add("red")
        elif green > red + 90 and green > blue + 90:
            colors.add("green")
        elif blue > red + 90 and blue > green + 90:
            colors.add("blue")
    return len(files), rounded, colors == {"red", "green", "blue"}


def build_actual(mpv:Path, run: Path) -> list[str]:
    mpv_dir = mpv.parent
    if RUN_ROOT not in run.resolve().parents:
        raise RuntimeError(f"测试目录不在 tmp/finish/skip 内：{run}")
    if run.exists():
        shutil.rmtree(run)
    run.mkdir(parents=True)
    work = run / "work"
    work.mkdir()
    config, uosc_main = copy_isolated_runtime(run, mpv_dir)

    media = work / "media"
    media.mkdir()
    for name in ("red.mkv", "green.mkv", "blue.mkv"):
        shutil.copyfile(SAMPLES / name, media / name)
    playlist = work / "playlist.m3u"
    playlist.write_text(
        "\n".join(str(media / name) for name in ("red.mkv", "green.mkv", "blue.mkv")) + "\n",
        encoding="utf-8",
        newline="\n",
    )

    watch_later = work / "watch_later"
    watch_later.mkdir()
    green = (media / "green.mkv").resolve()
    (watch_later / "GREEN.conf").write_text(
        f"# {green}\nstart=2.500000\nvid=1\nsid=0\n",
        encoding="utf-8",
        newline="\n",
    )

    log = run / "mpv.log"
    pipe_name = f"mpv-finish-skip-{os.getpid()}"
    pipe_path = r"\\.\pipe" + "\\" + pipe_name
    env = os.environ.copy()
    system_root = env.get("SYSTEMROOT", r"C:\Windows")
    env["PATH"] = os.pathsep.join((str(Path(system_root) / "System32"), system_root))
    for key in ("APPDATA", "LOCALAPPDATA"):
        isolated = work / f"env-{key}"
        isolated.mkdir()
        env[key] = str(isolated)
    temp = work / "temp"
    temp.mkdir()
    env["TEMP"] = env["TMP"] = str(temp)

    command = [
        str(mpv),
        "--no-config",
        "--idle=yes",
        f"--config-dir={config}",
        "--load-scripts=no",
        f"--script={uosc_main}",
        "--vo=gpu",
        "--gpu-api=d3d11",
        "--force-window=yes",
        "--geometry=960x540",
        "--border=no",
        "--window-minimized=yes",
        "--pause=yes",
        "--keep-open=yes",
        "--ao=null",
        "--osc=no",
        f"--osd-fonts-dir={mpv_dir / 'portable_config' / 'fonts'}",
        f"--watch-later-dir={watch_later}",
        f"--input-ipc-server={pipe_path}",
        f"--log-file={log}",
        "--msg-level=all=info",
        "--script-opts=uosc-menu_frosted=no",
    ]

    player = MpvIPC(command, pipe_path, work, env)
    lines: list[str] = []
    try:
        default_enabled = wait_value(
            player,
            "user-data/uosc/playlist-preview/enabled",
            lambda value: value == "no",
        )
        lines.append(f"default-enabled={default_enabled}")
        wait_value(
            player,
            "user-data/uosc/playlist-preview/side",
            lambda value: value == "right",
        )
        lines.append("default-side=right")

        player.command("loadlist", str(playlist), "replace")
        wait_value(player, "playlist-count", lambda value: value == 3)
        wait_value(
            player,
            "path",
            lambda value: isinstance(value, str) and Path(value).name.lower() == "red.mkv",
        )
        width = int(wait_value(player, "osd-width", lambda value: isinstance(value, int) and value >= 640))
        height = int(wait_value(player, "osd-height", lambda value: isinstance(value, int) and value >= 360))

        # 默认关闭时，普通播放列表保持 uosc 原有的居中面板。
        player.command("script-binding", "uosc/playlist")
        wait_value(player, "user-data/uosc/menu/type", lambda value: value == "playlist")
        default_rects = parse_rects(wait_value(
            player,
            "user-data/uosc/menu/rects",
            lambda value: isinstance(value, list) and len(value) > 0,
        ))
        default_open = player.optional("user-data/uosc/playlist-preview/open", "no")
        default_panel = player.optional("user-data/uosc/playlist-preview/panel", {})
        centered = bool(default_rects) and (
            default_rects[0].get("ax", width) + default_rects[0].get("bx", 0)
        ) / 2 < width * 0.68
        lines.append(f"default-open={default_open}")
        lines.append("default-menu=playlist")
        lines.append(f"normal-panel-centered={'yes' if centered and not default_panel else 'no'}")
        player.command("script-binding", "uosc/playlist")
        wait_value(player, "user-data/uosc/menu/type", lambda value: value is None)

        # 开启后显式打开侧边预览，等待真实 FFmpeg 抽帧覆盖层就绪。
        player.message("uosc", "playlist-preview-enable", "right")
        wait_value(player, "user-data/uosc/playlist-preview/enabled", lambda value: value == "yes")
        player.message("uosc", "playlist-preview-open")
        wait_value(player, "user-data/uosc/playlist-preview/open", lambda value: value == "yes")
        wait_value(player, "user-data/uosc/menu/type", lambda value: value == "playlist")
        thumbs = int(wait_value(
            player,
            "user-data/uosc/playlist-preview/thumbs",
            number_equals(3),
            timeout=25,
        ))
        durations = int(wait_value(
            player,
            "user-data/uosc/playlist-preview/durations",
            number_equals(3),
            timeout=15,
        ))
        watched = int(wait_value(
            player,
            "user-data/uosc/playlist-preview/watched",
            number_equals(1),
            timeout=5,
        ))
        rows = int(player.get("user-data/uosc/playlist-preview/rows"))
        panel = player.get("user-data/uosc/playlist-preview/panel")
        on_right = panel["x"] > width / 2
        safe = (
            panel["x"] >= 8
            and panel["x"] + panel["width"] <= width - 8
            and panel["y"] >= 24
            and panel["y"] + panel["height"] <= height - 32
        )
        lines.extend([
            "enabled=yes",
            "open=yes",
            "preview-menu=playlist",
            f"preview-thumbs={thumbs}",
            f"preview-durations={durations}",
            f"preview-watched={watched}",
            f"preview-rows-enough={'yes' if rows >= 3 else 'no'}",
            f"preview-right-side={'yes' if on_right else 'no'}",
            f"preview-safe-area={'yes' if safe else 'no'}",
        ])
        preview_state = player.optional("user-data/uosc/playlist-preview", {})
        settings_state_ok = (
            isinstance(preview_state, dict)
            and preview_state.get("enabled") == "yes"
            and preview_state.get("side") == "right"
        )
        lines.append(f"settings-state={'yes' if settings_state_ok else 'no'}")

        cache_count, rounded, colors_ok = classify_bgra_files(config / "cache" / "playlist-preview")
        lines.extend([
            f"cache-bgra={cache_count}",
            f"sample-colors={'yes' if colors_ok else 'no'}",
            f"rounded-corners={'yes' if rounded else 'no'}",
        ])

        # 关闭消息必须收起面板，且重新启用 uosc 原入口时不再套用侧边样式。
        player.message("uosc", "playlist-preview-disable")
        wait_value(player, "user-data/uosc/playlist-preview/enabled", lambda value: value == "no")
        wait_value(player, "user-data/uosc/playlist-preview/open", lambda value: value == "no")
        wait_value(player, "user-data/uosc/menu/type", lambda value: value is None)
        lines.extend([
            "disabled-enabled=no",
            "disabled-open=no",
            "disabled-menu-closed=yes",
        ])

        # 左侧切换与 toggle 关闭。
        player.message("uosc", "playlist-preview-enable", "left")
        wait_value(player, "user-data/uosc/playlist-preview/enabled", lambda value: value == "yes")
        wait_value(player, "user-data/uosc/playlist-preview/side", lambda value: value == "left")
        player.message("uosc", "playlist-preview-open")
        wait_value(player, "user-data/uosc/playlist-preview/open", lambda value: value == "yes")
        wait_value(player, "user-data/uosc/menu/type", lambda value: value == "playlist")
        left_panel = wait_value(
            player,
            "user-data/uosc/playlist-preview/panel",
            lambda value: isinstance(value, dict) and value.get("width", 0) > 0,
        )
        left_side = left_panel["x"] < width / 2
        lines.append(f"left-side={'yes' if left_side else 'no'}")
        player.message("uosc", "playlist-preview-toggle")
        wait_value(player, "user-data/uosc/playlist-preview/enabled", lambda value: value == "no")
        wait_value(player, "user-data/uosc/playlist-preview/open", lambda value: value == "no")
        lines.append("toggle-from-enabled=no")

        # 真实鼠标命令触发右缘悬停展开，移开后自动收起。
        player.message("uosc", "playlist-preview-side", "right")
        player.message("uosc", "playlist-preview-enable", "right")
        wait_value(player, "user-data/uosc/playlist-preview/enabled", lambda value: value == "yes")
        player.command("mouse", width // 2, height // 2)
        time.sleep(0.15)
        player.command("mouse", width - 4, height // 2)
        hover_opened = False
        try:
            wait_value(
                player,
                "user-data/uosc/playlist-preview/open",
                lambda value: value == "yes",
                timeout=3,
            )
            hover_opened = True
        except RuntimeError:
            pass
        lines.append(f"hover-open={'yes' if hover_opened else 'no'}")
        if hover_opened:
            player.command("mouse", width // 2, height // 2)
            hover_closed = False
            try:
                wait_value(
                    player,
                    "user-data/uosc/playlist-preview/open",
                    lambda value: value == "no",
                    timeout=3,
                )
                wait_value(player, "user-data/uosc/menu/type", lambda value: value is None, timeout=3)
                hover_closed = True
            except RuntimeError:
                pass
            lines.append(f"hover-auto-close={'yes' if hover_closed else 'no'}")
        else:
            lines.append("hover-auto-close=no")
    finally:
        player.close()

    time.sleep(0.15)
    log_text = log.read_text(encoding="utf-8", errors="replace") if log.exists() else ""
    bad_markers = (
        "Lua error",
        "stack traceback",
        "[e] [uosc]",
        "播放列表预览：",
        "overlay-add:",
        "overlay-remove:",
        "invalid id",
    )
    clean = not any(marker in log_text for marker in bad_markers)
    lines.append(f"log-clean={'yes' if clean else 'no'}")
    return lines


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mpv", type=Path, default=REPO / "mpv.exe")
    args = parser.parse_args()

    mpv = args.mpv.resolve()
    run = RUN_ROOT / "run"
    lines = build_actual(mpv, run)
    actual = "\n".join(lines) + "\n"
    (RUN_ROOT / "actual.txt").write_text(actual, encoding="utf-8", newline="\n")
    print(actual, end="")

    if not REFERENCE.exists():
        raise SystemExit(f"缺少固定参考输出：{REFERENCE}")
    expected = REFERENCE.read_text(encoding="utf-8")
    if actual != expected:
        raise SystemExit("G7 播放列表预览 FATE 与固定参考不一致")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
