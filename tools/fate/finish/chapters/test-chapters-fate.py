"""在独立隐藏桌面串行验证片头片尾、章节导航、跨季队列和手动选轨。"""

from __future__ import annotations

import argparse
import contextlib
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import time
import traceback
import uuid
from datetime import datetime

import win32api
import win32con
import win32event
import win32process
import win32service
import pywintypes


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
SAMPLES = HERE / "samples"
REFERENCE = HERE / "ref" / "scenarios"
RUN_ROOT = ROOT / "tmp" / "finish" / "chapters"
CASES = json.loads((SAMPLES / "scenarios.json").read_text(encoding="utf-8"))
MENU = "user-data/uosc/menu/"
STATE = "user-data/episode-preferences/state"
TRACK_STATE = STATE + "/"
AUDIO_CODES = {
    "ja": "ja",
    "jpn": "ja",
    "japanese": "ja",
    "en": "en",
    "eng": "en",
    "english": "en",
    "zh": "zh",
    "chi": "zh",
    "zho": "zh",
    "chinese": "zh",
}


class IsolatedRoot:
    """把现有隔离配置工厂的输出根改写到允许的临时目录。"""

    def __init__(self, config_base: Path):
        self.config_base = config_base

    def __truediv__(self, part: str) -> Path:
        if part == "portable_config":
            return ROOT / "portable_config"
        if part == "tmp/modernization/isolated":
            return self.config_base
        raise KeyError(part)


def fixed_path(relative: str) -> Path:
    path = ROOT / relative
    if not path.is_file():
        raise FileNotFoundError(path)
    return path


def wait(player, prop, predicate, timeout=10.0):
    deadline = time.monotonic() + timeout
    value = None
    while time.monotonic() < deadline:
        try:
            value = player.get(prop)
        except (OSError, RuntimeError, TimeoutError):
            if player.process.poll() is not None:
                raise RuntimeError(f"播放器等待 {prop} 时提前退出")
            time.sleep(0.05)
            continue
        matched = predicate(value) if callable(predicate) else value == predicate
        if matched:
            return value
        time.sleep(0.05)
    raise AssertionError(f"等待 {prop} 超时，最后值：{value!r}")


def command(player, *args):
    reply = player.command(*args)
    if reply.get("error") != "success":
        raise AssertionError((args, reply))
    return reply


def normalized_path(value) -> str:
    return os.path.normcase(os.path.normpath(str(value or "")))


def wait_path(player, path: Path, timeout=10.0):
    return wait(
        player,
        "path",
        lambda value: value and normalized_path(value) == normalized_path(path),
        timeout,
    )


def state_epoch(player):
    state = player.get(STATE)
    return state.get("epoch") if isinstance(state, dict) else None


def wait_ready_after(player, before_epoch, timeout=12.0):
    return wait(
        player,
        STATE,
        lambda value: isinstance(value, dict)
        and value.get("epoch") != before_epoch
        and value.get("ready") is True,
        timeout,
    )


def wait_record(player, key, predicate, timeout=7.0):
    return wait(
        player,
        STATE,
        lambda value: isinstance(value, dict)
        and value.get("ready") is True
        and isinstance(value.get(key), dict)
        and predicate(value[key]),
        timeout,
    )


def stage_media(work: Path, config: dict) -> Path:
    if not config.get("staged"):
        return fixed_path(config["sample"])
    media = work / "media"
    media.mkdir(parents=True, exist_ok=True)
    for item in config["staged"]:
        shutil.copyfile(fixed_path(item["source"]), media / item["name"])
    for name, entries in config["playlists"].items():
        text = "#EXTM3U\n" + "\n".join(entries) + "\n"
        (media / name).write_text(text, encoding="utf-8", newline="\n")
    return media / config["initial"]


def navigate_to(player, title: str) -> dict:
    info = wait(
        player,
        MENU + "context",
        lambda value: isinstance(value, dict) and value.get("count", 0) > 0,
    )
    command(player, "keypress", "HOME")
    info = wait(
        player,
        MENU + "context",
        lambda value: isinstance(value, dict) and value.get("index") == 1,
    )
    for _ in range(int(info.get("count", 0))):
        if info.get("title") == title:
            return info
        previous = info.get("index")
        if previous >= info.get("count", 0):
            break
        command(player, "keypress", "DOWN")
        info = wait(
            player,
            MENU + "context",
            lambda value: isinstance(value, dict)
            and value.get("index") == previous + 1,
        )
    raise AssertionError(f"菜单中找不到项目：{title}，最后项目：{info.get('title')!r}")


def open_episode_menu(player):
    command(player, "script-message-to", "uosc", "show-submenu", "导航")
    wait(player, MENU + "context/path", "导航")
    navigate_to(player, "追剧与选轨")
    command(player, "keypress", "ENTER")
    wait(player, MENU + "type", "episode_preferences")


def press_episode_item(player, title: str):
    navigate_to(player, title)
    command(player, "keypress", "ENTER")


def close_menu(player):
    command(player, "script-message-to", "uosc", "close-menu")
    wait(player, MENU + "type", None)


def open_track_menu(player, kind: str):
    message, expected_type = {
        "audio": ("audio", "audio"),
        "sub": ("subtitles", "sub"),
    }[kind]
    command(player, "script-message-to", "uosc", message)
    wait(player, MENU + "type", expected_type)


def choose_track(player, kind: str, title: str, selected=True):
    open_track_menu(player, kind)
    navigate_to(player, title)
    command(player, "keypress", "ENTER")
    wait(player, MENU + "type", None)
    if selected:
        wait(player, f"current-tracks/{kind}/title", title)
    else:
        wait(player, f"current-tracks/{kind}", lambda value: value is None)


def audio_label(player) -> str:
    track = player.get("current-tracks/audio")
    if not isinstance(track, dict):
        return "none"
    language = str(track.get("lang") or "").lower()
    return AUDIO_CODES.get(language, language or str(track.get("title") or "unknown").lower())


def subtitle_label(player) -> str:
    track = player.get("current-tracks/sub")
    if not isinstance(track, dict):
        return "none"
    return str(track.get("title") or track.get("lang") or "unknown")


def track_pair(player) -> str:
    return f"{audio_label(player)}/{subtitle_label(player)}"


def load_file_ready(player, path: Path):
    before = state_epoch(player)
    command(player, "loadfile", str(path), "replace")
    wait_path(player, path)
    return wait_ready_after(player, before)


def load_list_ready(player, path: Path, first_name: str):
    before = state_epoch(player)
    command(player, "loadlist", str(path), "replace")
    wait(player, "filename", first_name)
    return wait_ready_after(player, before)


def playlist_move_ready(player, action: str, filename: str):
    before = state_epoch(player)
    command(player, action, "force")
    wait(player, "filename", filename)
    return wait_ready_after(player, before)


def poll_position(player, predicate, timeout: float):
    deadline = time.monotonic() + timeout
    position = 0.0
    while time.monotonic() < deadline:
        position = player.get("time-pos") or 0.0
        if predicate(position):
            return position
        if player.get("eof-reached") is True and predicate(9999.0):
            return position
        time.sleep(0.04)
    return player.get("time-pos") or position


def set_pause(player, paused: bool):
    command(player, "set_property", "pause", paused)
    wait(player, "pause", paused)


def scenario_intro_outro(player, work: Path, config: dict):
    wait(player, "duration", lambda value: value and value > 19.9)
    wait(
        player,
        STATE,
        lambda value: isinstance(value, dict) and value.get("skip_enabled") is False,
    )
    open_episode_menu(player)
    press_episode_item(player, "自动跳过片头片尾")
    wait(
        player,
        STATE,
        lambda value: isinstance(value, dict) and value.get("skip_enabled") is True,
    )
    close_menu(player)
    state = wait(
        player,
        STATE,
        lambda value: isinstance(value, dict)
        and isinstance(value.get("ranges"), list)
        and {item.get("kind") for item in value["ranges"]} == {"intro", "outro"},
    )
    ranges = state["ranges"]
    ranges_token = "+".join(item["kind"] for item in ranges)

    set_pause(player, False)
    intro_pos = poll_position(player, lambda pos: pos >= 5.95, 2.4)
    set_pause(player, True)
    intro_result = "skipped" if intro_pos >= 5.95 else "stayed"

    command(player, "seek", "2.0", "absolute+exact")
    wait(
        player,
        "time-pos",
        lambda value: value is not None and 1.5 <= value < 4.0,
    )
    wait(player, "seeking", False)
    time.sleep(0.25)
    set_pause(player, False)
    rewatch_pos = poll_position(player, lambda pos: pos >= 5.95 or pos >= 2.5, 2.0)
    set_pause(player, True)
    if rewatch_pos >= 5.95:
        rewatch_result = "jumped"
    elif rewatch_pos >= 2.2:
        rewatch_result = "kept"
    else:
        rewatch_result = "short"

    command(player, "seek", "13.4", "absolute+exact")
    wait(
        player,
        "time-pos",
        lambda value: value is not None and 12.0 <= value < 14.0,
    )
    wait(player, "seeking", False)
    time.sleep(0.1)
    set_pause(player, False)
    outro_pos = poll_position(player, lambda pos: pos >= 19.5, 2.8)
    eof_reached = player.get("eof-reached") is True
    if player.get("pause") is not True:
        set_pause(player, True)
    outro_result = "skipped" if eof_reached or outro_pos >= 19.5 else "stayed"

    current = player.get(STATE) or {}
    line = (
        f"intro-outro: skip_menu={'on' if current.get('skip_enabled') else 'off'} "
        f"ranges={ranges_token} intro={intro_result} rewatch={rewatch_result} "
        f"outro={outro_result}"
    )
    details = {
        "ranges": ranges,
        "intro_pos": intro_pos,
        "rewatch_pos": rewatch_pos,
        "outro_pos": outro_pos,
        "eof_reached": eof_reached,
    }
    return line, details


def chapter_title(player) -> str:
    chapters = player.get("chapter-list") or []
    index = player.get("chapter")
    if isinstance(index, int) and 0 <= index < len(chapters):
        return str(chapters[index].get("title") or f"chapter-{index}")
    return "none"


def scenario_chapter_navigation(player, work: Path, config: dict):
    player.wait_video()
    wait(player, "duration", lambda value: value and value > 23.9)
    chapters = wait(
        player,
        "chapter-list",
        lambda value: isinstance(value, list) and len(value) == 2,
    )
    wait(player, "chapter", 0)

    command(player, "script-message-to", "uosc", "chapters")
    wait(player, MENU + "type", "chapters")
    navigate_to(player, "Ending")
    command(player, "keypress", "ENTER")
    wait(player, MENU + "type", None)
    wait(player, "chapter", 1)
    wait(player, "time-pos", lambda value: value is not None and abs(value - 18.0) < 0.12)
    menu_title = chapter_title(player)

    command(player, "keypress", "PGDWN")
    wait(player, "chapter", 0)
    wait(player, "time-pos", lambda value: value is not None and value < 0.12)
    previous_title = chapter_title(player)

    command(player, "keypress", "PGUP")
    wait(player, "chapter", 1)
    wait(player, "time-pos", lambda value: value is not None and abs(value - 18.0) < 0.12)
    next_title = chapter_title(player)
    assert player.get("pause") is True

    line = (
        f"chapter-navigation: count={len(chapters)} menu={menu_title} "
        f"prev={previous_title} next={next_title}"
    )
    details = {
        "chapters": chapters,
        "menu_title": menu_title,
        "previous_title": previous_title,
        "next_title": next_title,
    }
    return line, details


def group_season(player) -> str:
    state = player.get(STATE) or {}
    group = str(state.get("group") or "")
    return group.rsplit("|", 1)[-1] if "|" in group else "none"


def scenario_queue_seasons(player, work: Path, config: dict):
    wait(player, "duration", lambda value: value and value > 19.9)
    wait(
        player,
        STATE,
        lambda value: isinstance(value, dict) and value.get("tracks_enabled") is False,
    )
    open_episode_menu(player)
    press_episode_item(player, "同季音轨和字幕记忆")
    wait(
        player,
        STATE,
        lambda value: isinstance(value, dict)
        and value.get("tracks_enabled") is True
        and value.get("ready") is True,
    )
    close_menu(player)
    initial_pair = track_pair(player)

    choose_track(player, "audio", "English")
    wait_record(player, "audio", lambda value: value.get("lang") == "en")
    choose_track(player, "sub", "English")
    wait_record(
        player,
        "subtitle",
        lambda value: value.get("lang") == "en" and value.get("title") == "english",
    )
    manual_pair = track_pair(player)

    media = work / "media"
    load_list_ready(player, media / "same-season.m3u8", "Show.S01E01.mkv")
    same_start = track_pair(player)
    playlist_move_ready(player, "playlist-next", "Show.S01E02.mkv")
    same_season = track_pair(player)

    load_list_ready(player, media / "cross-season.m3u8", "Show.S01E01.mkv")
    cross_start = track_pair(player)
    playlist_move_ready(player, "playlist-next", "Show.S02E01.mkv")
    cross_season = track_pair(player)
    cross_group = group_season(player)
    playlist_move_ready(player, "playlist-prev", "Show.S01E01.mkv")
    returned = track_pair(player)

    line = (
        f"queue-seasons: default={initial_pair} same-season={same_season} "
        f"cross-season={cross_season} cross-group={cross_group} return={returned}"
    )
    details = {
        "manual": manual_pair,
        "same_start": same_start,
        "cross_start": cross_start,
        "cross_group": cross_group,
    }
    return line, details


def scenario_manual_track_priority(player, work: Path, config: dict):
    e01 = fixed_path(config["episodes"][0])
    e02 = fixed_path(config["episodes"][1])
    wait(player, "duration", lambda value: value and value > 19.9)
    open_episode_menu(player)
    press_episode_item(player, "同季音轨和字幕记忆")
    wait(
        player,
        STATE,
        lambda value: isinstance(value, dict)
        and value.get("tracks_enabled") is True
        and value.get("ready") is True,
    )
    close_menu(player)
    default_pair = track_pair(player)

    choose_track(player, "audio", "English")
    wait_record(player, "audio", lambda value: value.get("lang") == "en")
    choose_track(player, "sub", "English")
    wait_record(player, "subtitle", lambda value: value.get("lang") == "en")
    manual_pair = track_pair(player)

    load_file_ready(player, e02)
    restored_pair = track_pair(player)

    choose_track(player, "sub", "English", selected=False)
    wait_record(player, "subtitle", lambda value: value.get("off") is True)
    load_file_ready(player, e01)
    off_pair = track_pair(player)

    choose_track(player, "sub", "繁體中文")
    wait_record(
        player,
        "subtitle",
        lambda value: value.get("lang") == "zh" and value.get("kind") == "hant",
    )
    load_file_ready(player, e02)
    manual_subtitle_pair = track_pair(player)

    choose_track(player, "audio", "Japanese")
    wait_record(player, "audio", lambda value: value.get("lang") == "ja")
    load_file_ready(player, e01)
    latest_pair = track_pair(player)

    line = (
        f"manual-track-priority: default={default_pair} manual={manual_pair} "
        f"off={off_pair} manual-sub={manual_subtitle_pair} latest={latest_pair}"
    )
    details = {
        "restored_manual": restored_pair,
        "manual_pair": manual_pair,
    }
    return line, details


SCENARIOS = {
    "intro-outro": scenario_intro_outro,
    "chapter-navigation": scenario_chapter_navigation,
    "queue-seasons": scenario_queue_seasons,
    "manual-track-priority": scenario_manual_track_priority,
}


def load_runtime(log_dir: Path, config_base: Path):
    player_ns = runpy.run_path(str(ROOT / "tools" / "validate-modernization.py"))
    player_class = player_ns["Player"]
    player_class.__init__.__globals__["OUT"] = log_dir
    isolate_ns = runpy.run_path(str(ROOT / "tools" / "isolated-config.py"))
    isolate_factory = isolate_ns["create_config"]
    isolate_factory.__globals__["ROOT"] = IsolatedRoot(config_base)
    return player_class, isolate_factory


def wait_player_window(desktop, pid: int):
    deadline = time.monotonic() + 20.0
    handles = []
    while time.monotonic() < deadline:
        try:
            windows = desktop.EnumDesktopWindows()
        except pywintypes.error as error:
            if error.winerror == 0:
                windows = []
            else:
                raise
        for window in windows:
            if win32process.GetWindowThreadProcessId(window)[1] == pid:
                handles.append(int(window))
        if handles:
            return handles
        time.sleep(0.05)
    raise RuntimeError(f"未在隐藏桌面找到 PID {pid} 的窗口")


def run_worker(work: Path, name: str, desktop_name: str):
    config = CASES[name]
    work.mkdir(parents=True, exist_ok=True)
    initial_media = stage_media(work, config)
    thread_desktop = win32service.GetThreadDesktop(win32api.GetCurrentThreadId())
    actual_desktop = win32service.GetUserObjectInformation(thread_desktop, 2)
    if actual_desktop != desktop_name:
        raise AssertionError((actual_desktop, desktop_name))

    log_dir = work / "player-logs"
    isolated_base = work / "isolated"
    log_dir.mkdir(parents=True, exist_ok=True)
    isolated_base.mkdir(parents=True, exist_ok=True)
    Player, create_config = load_runtime(log_dir, isolated_base)
    isolated_config = create_config(
        "chapters-" + name,
        exclude_scripts=("simple-mpv-webui", "mpv-torrserver.lua"),
    )
    env = os.environ.copy()
    for key in ("APPDATA", "LOCALAPPDATA", "TEMP", "TMP"):
        directory = work / f"env-{key.lower()}"
        directory.mkdir(exist_ok=True)
        env[key] = str(directory)
    args = [
        "--config-dir=" + str(isolated_config),
        "--pause",
        "--no-resume-playback",
        "--no-ytdl",
        "--ao=null",
        "--input-media-keys=no",
        "--focus-on=never",
        "--force-window=immediate",
        "--gpu-api=d3d11",
        "--gpu-context=d3d11",
        "--hwdec=no",
        "--script-opts-append=webui-disable=yes",
        "--script-opts-append=window_foreground-enabled=no",
        "--no-border",
        "--no-fullscreen",
        "--geometry=960x540",
        str(initial_media),
    ]

    player = None
    closed = False
    try:
        player = Player(
            args,
            f"chapters-{name}",
            executable=ROOT / "mpv.exe",
            cwd=isolated_config, desktop=desktop_name,
            env=env,
        )
        window_handles = wait_player_window(thread_desktop, player.process.pid)
        window_check = {
            "desktop": actual_desktop,
            "mpv_pid": player.process.pid,
            "mpv_windows": window_handles,
        }
        (work / "window-check.json").write_text(
            json.dumps(window_check, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
            newline="\n",
        )
        print(json.dumps(window_check, ensure_ascii=False), flush=True)

        line, details = SCENARIOS[name](player, work, config)
        player.close()
        closed = True
        exit_code = player.process.returncode
        log_text = player.log.read_text(encoding="utf-8", errors="replace")
        errors = [
            item
            for item in log_text.splitlines()
            if "[e]" in item or "[f]" in item or "Lua error:" in item
        ]
        observed = {
            "case": name,
            "desktop": actual_desktop,
            "window_check": window_check,
            "line": line,
            "details": details,
            "exit_code": exit_code,
            "log_errors": errors,
            "isolated_config": str(isolated_config),
        }
        (work / "observed.json").write_text(
            json.dumps(observed, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
            newline="\n",
        )
        (work / "actual.txt").write_text(line + "\n", encoding="utf-8", newline="\n")
        if "[simple_mpv_webui]" in log_text or "[mpv_torrserver]" in log_text:
            raise AssertionError("隔离配置仍加载了 WebUI 或 TorrServer")
        if exit_code != 0:
            raise AssertionError(f"mpv 退出码异常：{exit_code}")
        if errors:
            raise AssertionError("mpv 日志出现错误：" + "\n".join(errors[:5]))
    except BaseException:
        failure = traceback.format_exc()
        (work / "error.txt").write_text(failure, encoding="utf-8", newline="\n")
        raise
    finally:
        if player is not None and not closed:
            player.close()


def run_parent(selected=None):
    RUN_ROOT.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    run_dir = RUN_ROOT / f"run-{stamp}-{os.getpid()}"
    run_dir.mkdir()
    expected_lines = REFERENCE.read_text(encoding="utf-8").splitlines()
    if len(expected_lines) != len(CASES):
        raise AssertionError("样例数与参考行数不一致")
    expected_by_case = dict(zip(CASES, expected_lines))
    names = selected or list(CASES)
    print(run_dir, flush=True)

    summary = []
    all_ok = True
    for name in names:
        work = run_dir / name
        desktop_name = "FateChapters_" + uuid.uuid4().hex
        desktop = None
        process = None
        thread = None
        exit_code = None
        try:
            desktop = win32service.CreateDesktop(
                desktop_name,
                0,
                win32con.GENERIC_ALL,
                None,
            )
            startup = win32process.STARTUPINFO()
            startup.lpDesktop = desktop_name
            startup.dwFlags |= win32process.STARTF_USESHOWWINDOW
            startup.wShowWindow = win32con.SW_HIDE
            child_args = [
                sys.executable,
                "-B",
                "-X",
                "utf8",
                str(Path(__file__).resolve()),
                "--worker",
                str(work),
                name,
                desktop_name,
            ]
            process, thread, _, _ = win32process.CreateProcess(
                None,
                subprocess.list2cmdline(child_args),
                None,
                None,
                False,
                win32con.CREATE_NO_WINDOW,
                None,
                str(run_dir),
                startup,
            )
            thread.Close()
            thread = None
            waited = win32event.WaitForSingleObject(process, 120000)
            if waited != 0:
                win32process.TerminateProcess(process, 1)
                win32event.WaitForSingleObject(process, 10000)
                exit_code = "timeout"
            else:
                exit_code = win32process.GetExitCodeProcess(process)
        finally:
            if process is not None:
                process.Close()
            if thread is not None:
                thread.Close()
            if desktop is not None:
                desktop.CloseDesktop()

        actual_file = work / "actual.txt"
        actual = (
            actual_file.read_text(encoding="utf-8").rstrip("\n")
            if actual_file.is_file()
            else ""
        )
        expected = expected_by_case[name]
        passed = exit_code == 0 and actual == expected
        all_ok = all_ok and passed
        status = "PASS" if passed else "FAIL"
        summary.append(
            f"{name}: {status} exit={exit_code}\n"
            f"  expected: {expected}\n"
            f"  actual:   {actual}"
        )
        print(summary[-1], flush=True)
        if not passed:
            error_file = work / "error.txt"
            if error_file.is_file():
                print(error_file.read_text(encoding="utf-8")[-1600:], flush=True)

    (run_dir / "summary.txt").write_text(
        "\n\n".join(summary) + "\n",
        encoding="utf-8",
        newline="\n",
    )
    return 0 if all_ok else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--case", nargs="+", choices=list(CASES), default=[])
    parser.add_argument("--worker", nargs=3, metavar=("WORK", "CASE", "DESKTOP"))
    args = parser.parse_args()
    if args.worker:
        work, name, desktop_name = args.worker
        work_path = Path(work)
        work_path.mkdir(parents=True, exist_ok=True)
        with (work_path / "driver.log").open(
            "w",
            encoding="utf-8",
            newline="\n",
        ) as stream:
            with contextlib.redirect_stdout(stream), contextlib.redirect_stderr(stream):
                try:
                    run_worker(work_path, name, desktop_name)
                except BaseException:
                    traceback.print_exc(file=stream)
                    raise
        return 0
    return run_parent(args.case or None)


if __name__ == "__main__":
    raise SystemExit(main())
