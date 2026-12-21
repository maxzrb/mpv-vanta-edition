"""在独立隐藏桌面串行验证小窗口、宽高比、搜索和子菜单返回布局。"""

from __future__ import annotations

import argparse
from datetime import datetime
from itertools import combinations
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

import win32api
import win32con
import win32event
import win32gui
import pywintypes
import win32process
import win32service


ROOT = Path(__file__).resolve().parents[4]
FATE = ROOT / "tools/fate"
LAYOUT = FATE / "finish/layout"
SAMPLES = LAYOUT / "samples/scenarios.json"
REFERENCE = LAYOUT / "ref/scenarios"
RUN_ROOT = ROOT / "tmp/finish/layout"
MENU = "user-data/uosc/menu/"
EXCLUDED_SCRIPTS = ("simple-mpv-webui", "mpv-torrserver.lua")


def read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


CASES = read_json(SAMPLES)


def wait(player, prop, expected, timeout=10):
    """等待 mpv 属性满足条件，超时时保留最后一次观测值。"""
    deadline = time.monotonic() + timeout
    value = None
    while time.monotonic() < deadline:
        value = player.get(prop)
        if expected(value) if callable(expected) else value == expected:
            return value
        time.sleep(0.025)
    raise AssertionError((prop, value, expected))


def command(player, *args):
    reply = player.command(*args)
    assert reply.get("error") == "success", (args, reply)
    return reply


def client_windows(desktop, pid):
    """返回指定隐藏桌面中属于目标 PID 的可见顶层窗口。"""
    found = []
    try:
        handles = desktop.EnumDesktopWindows()
    except pywintypes.error:
        # pywin32 对空桌面会返回错误 0，此时按没有窗口处理。
        handles = []
    for hwnd in handles:
        try:
            if not win32gui.IsWindow(hwnd) or not win32gui.IsWindowVisible(hwnd):
                continue
            _, owner = win32process.GetWindowThreadProcessId(hwnd)
            if owner != pid:
                continue
            left, top, right, bottom = win32gui.GetWindowRect(hwnd)
            _, _, width, height = win32gui.GetClientRect(hwnd)
        except Exception:
            # 窗口可能在枚举过程中销毁，跳过失效句柄即可。
            continue
        if width > 0 and height > 0:
            found.append(
                {
                    "hwnd": int(hwnd),
                    "pid": int(owner),
                    "client": [int(width), int(height)],
                    "window": [int(left), int(top), int(right), int(bottom)],
                }
            )
    return found


def rects_inside(player):
    """验证当前所有菜单矩形都在 OSD 视口内且彼此不重叠。"""
    dims = player.get("osd-dimensions")
    rects = player.get(MENU + "rects")
    assert dims and rects, (dims, rects)
    width, height = dims["w"], dims["h"]
    for rect in rects:
        assert 0 <= rect["ax"] < rect["bx"] <= width, (dims, rects)
        assert 0 <= rect["ay"] < rect["by"] <= height, (dims, rects)
    for first, second in combinations(rects, 2):
        separated = (
            first["bx"] <= second["ax"]
            or second["bx"] <= first["ax"]
            or first["by"] <= second["ay"]
            or second["by"] <= first["ay"]
        )
        assert separated, (first, second, rects)
    return dims, rects


def screenshot(player, path):
    """保存当前窗口画面，作为遮挡和视觉层次的复核证据。"""
    command(player, "screenshot-to-file", str(path), "window")
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        if path.is_file() and path.stat().st_size > 24:
            return
        time.sleep(0.05)
    raise TimeoutError(path)


def open_root(player):
    command(player, "script-binding", "uosc/menu")
    wait(player, MENU + "type", "menu")
    wait(player, MENU + "context", lambda value: value and value.get("path") == "{root}")


def open_submenu(player, path):
    command(player, "script-message-to", "uosc", "show-submenu", path)
    wait(player, MENU + "type", "menu")
    wait(player, MENU + "context", lambda value: value and value.get("path") == path)


def close_menu(player):
    command(player, "keypress", "ESC")
    wait(player, MENU + "type", None)
    wait(player, MENU + "context", None)
    wait(player, MENU + "rects", None)


def verify_space_focus(player):
    """菜单关闭后，空格必须重新作用到播放控制。"""
    assert player.get("pause") is True
    before = player.get("time-pos")
    assert before is not None
    command(player, "keypress", "SPACE")
    wait(player, "pause", False)
    wait(
        player,
        "time-pos",
        lambda current: current is not None and current > before + 0.18,
    )
    command(player, "keypress", "SPACE")
    wait(player, "pause", True)
    wait(player, MENU + "rects", None)


def navigate_down(player):
    before = player.get(MENU + "context")
    assert before
    command(player, "keypress", "DOWN")
    after = wait(
        player,
        MENU + "context",
        lambda value: value
        and value.get("searching") == before.get("searching")
        and value.get("index", 0) > before.get("index", 0),
    )
    return before, after


def path_depth(path):
    """把菜单路径换算为包含根菜单的逻辑层数。"""
    if not path:
        return 0
    if path == "{root}":
        return 1
    return len(path.split(" > ")) + 1


def run_small_or_wide(player, case_name, evidence):
    """小窗口、竖屏和超宽矮窗的根菜单布局与滚动导航。"""
    case = CASES[case_name]
    width, height = case["size"]
    expected_columns = case["expected_columns"]
    navigation_steps = case["navigation_steps"]
    open_root(player)
    dims, rects = rects_inside(player)
    assert [dims["w"], dims["h"]] == [width, height], dims
    assert len(rects) == expected_columns, (case_name, rects)
    initial = player.get(MENU + "context")
    assert initial and initial["count"] > 1 + navigation_steps, initial
    for _ in range(navigation_steps):
        navigate_down(player)
        _, current_rects = rects_inside(player)
        assert len(current_rects) == expected_columns, (case_name, current_rects)
    final = player.get(MENU + "context")
    assert final["index"] == 1 + navigation_steps, final
    screenshot(player, evidence / f"{case_name}-menu.png")
    close_menu(player)
    assert player.get("time-pos") is not None
    verify_space_focus(player)
    return (
        f"{width}x{height} cols={len(rects)} inside=yes nav={final['index']} "
        "close=clean space=resumes"
    )


def run_submenu_back(player, evidence):
    """验证三级菜单的可见层级、遮挡、逐级返回和重入。"""
    case = CASES["landscape-submenu-back"]
    width, height = case["size"]
    child, parent = case["child"], case["parent"]
    expected_columns = case["expected_columns"]
    expected_paths = case["expected_paths"]
    depths = []
    columns = []

    def observe(expected_path):
        context = wait(
            player,
            MENU + "context",
            lambda value: value and value.get("path") == expected_path,
        )
        dims, rects = rects_inside(player)
        assert [dims["w"], dims["h"]] == [width, height], dims
        assert len(rects) == expected_columns, (expected_path, rects)
        depths.append(path_depth(context["path"]))
        columns.append(len(rects))
        return context, rects

    open_submenu(player, child)
    before_child, _ = observe(expected_paths[0])
    assert before_child["count"] > 0, before_child
    screenshot(player, evidence / "submenu-3-levels.png")

    command(player, "keypress", "ESC")
    parent_context, _ = observe(expected_paths[1])
    assert parent_context["path"] == parent, parent_context
    screenshot(player, evidence / "submenu-parent-return.png")

    command(player, "keypress", "ENTER")
    reopened, _ = observe(expected_paths[2])
    assert reopened["count"] == before_child["count"], (reopened, before_child)

    command(player, "keypress", "ESC")
    observe(expected_paths[3])

    command(player, "keypress", "ESC")
    observe(expected_paths[4])
    assert depths == case["expected_depths"][:-1], depths

    close_menu(player)
    depths.append(path_depth(player.get(MENU + "context")))
    assert depths == case["expected_depths"], depths
    verify_space_focus(player)
    return (
        f"{width}x{height} cols={'>'.join(map(str, columns))} "
        f"depth={'>'.join(map(str, depths))} bounds=yes overlap=no focus=player"
    )


def run_search_return(player, evidence):
    """搜索筛选后取消，确认焦点回到原菜单行而非直接关闭菜单。"""
    case = CASES["landscape-search-return"]
    width, height = case["size"]
    expected_columns = case["expected_columns"]
    navigation_steps = case["navigation_steps"]
    query = case["query"]
    open_root(player)
    dims, rects = rects_inside(player)
    assert [dims["w"], dims["h"]] == [width, height], dims
    assert len(rects) == expected_columns["root"], rects
    initial = player.get(MENU + "context")
    assert initial and initial["count"] > 1 + navigation_steps, initial
    for _ in range(navigation_steps):
        saved = navigate_down(player)[1]
        _, step_rects = rects_inside(player)
        assert len(step_rects) == expected_columns["root"], step_rects
    saved_index = saved["index"]
    saved_title = saved["title"]
    assert saved_index == case["expected_saved_index"], saved
    assert saved_title == case["expected_saved_title"], saved

    command(player, "keypress", "/")
    wait(player, MENU + "context", lambda value: value and value.get("searching") is True)
    command(player, "script-message-to", "uosc", "menu-action", "search-query-update", query)
    filtered = wait(
        player,
        MENU + "context",
        lambda value: value
        and value.get("searching") is True
        and value.get("count", 0) > 0
        and query in str(value.get("title")),
    )
    assert filtered["count"] >= 1, filtered
    _, filtered_rects = rects_inside(player)
    assert len(filtered_rects) == expected_columns["results"], filtered_rects
    screenshot(player, evidence / "search-window-results.png")

    if filtered["count"] > 1:
        command(player, "keypress", "DOWN")
        moved = wait(
            player,
            MENU + "context",
            lambda value: value
            and value.get("searching") is True
            and value.get("index") != filtered["index"],
        )
        assert moved["count"] == filtered["count"], (moved, filtered)
        _, moved_rects = rects_inside(player)
        assert len(moved_rects) == expected_columns["results"], moved_rects
    command(player, "keypress", "ESC")
    restored = wait(
        player,
        MENU + "context",
        lambda value: value
        and value.get("searching") is False
        and value.get("index") == saved_index,
    )
    assert restored["title"] == saved_title, (restored, saved_title)
    assert player.get(MENU + "type") == "menu"
    _, restored_rects = rects_inside(player)
    assert len(restored_rects) == expected_columns["restored"], restored_rects
    assert player.get("input-ime") in (False, "no", None), player.get("input-ime")

    navigate_down(player)
    close_menu(player)
    verify_space_focus(player)
    columns = ">".join(
        str(value)
        for value in (
            expected_columns["root"],
            expected_columns["results"],
            expected_columns["restored"],
        )
    )
    return (
        f"{width}x{height} cols={columns} search=hits cancel=keeps-menu "
        "focus=row esc=closes space=resumes"
    )


def run_case(player, case_name, evidence):
    if case_name in ("small-window-root", "portrait-root", "wide-short-root"):
        return run_small_or_wide(player, case_name, evidence)
    if case_name == "landscape-submenu-back":
        return run_submenu_back(player, evidence)
    return run_search_return(player, evidence)


def worker(run_dir: Path, case_name: str, desktop_name: str):
    """在父进程创建的隐藏桌面内启动播放器并执行一个场景。"""
    player_ns = runpy.run_path(str(ROOT / "tools/validate-modernization.py"))
    isolated_ns = runpy.run_path(str(ROOT / "tools/isolated-config.py"))
    Player = player_ns["Player"]

    # 复用 isolated-config 的复制逻辑，但把临时根重定向到本测试目录。
    virtual_root = run_dir / "isolated-root"
    link = virtual_root / "portable_config"
    link.parent.mkdir(parents=True, exist_ok=True)
    if not link.exists():
        subprocess.run(
            ["cmd", "/c", "mklink", "/J", str(link), str(ROOT / "portable_config")],
            check=True,
            capture_output=True,
        )
    create_config = isolated_ns["create_config"]
    create_config.__globals__["ROOT"] = virtual_root
    config = create_config(
        "desktop-layout-" + case_name,
        exclude_scripts=EXCLUDED_SCRIPTS,
    )
    # 隔离副本不继承宿主的窗口记忆，确保每个场景使用样例规定的真实尺寸。
    window_options = config / "script-opts/window_size_position.conf"
    window_state = config / "script-opts/window_state.conf"
    window_options.write_text(
        "size=auto\nposition=auto\nremember_size=no\nremember_position=no\n",
        encoding="utf-8",
        newline="\n",
    )
    if window_state.exists():
        window_state.unlink()

    mpv_log_dir = run_dir / "mpv"
    mpv_log_dir.mkdir(parents=True, exist_ok=True)
    Player.__init__.__globals__["OUT"] = mpv_log_dir
    case = CASES[case_name]
    width, height = case["size"]
    args = [
        "--config-dir=" + str(config),
        "--pause",
        "--no-resume-playback",
        "--ao=null",
        "--gpu-api=d3d11",
        "--gpu-context=d3d11",
        "--hwdec=no",
        "--force-window=immediate",
        "--no-ytdl",
        "--input-media-keys=no",
        "--focus-on=never",
        "--no-border",
        "--no-fullscreen",
        "--keepaspect-window=no",
        "--script-opts-append=webui-disable=yes",
        "--script-opts-append=window_foreground-enabled=no",
        f"--geometry={width}x{height}",
        str(FATE / case["media"]),
    ]

    current = win32service.GetThreadDesktop(win32api.GetCurrentThreadId())
    actual_desktop = win32service.GetUserObjectInformation(current, 2)
    assert actual_desktop == desktop_name, (actual_desktop, desktop_name)

    player = Player(
        args,
        case_name,
        executable=ROOT / "mpv.exe",
        cwd=config, desktop=desktop_name,
    )
    details = {
        "case": case_name,
        "desktop": desktop_name,
        "worker_desktop": actual_desktop,
        "mpv_pid": player.process.pid,
        "config": str(config),
        "window_checks": [],
        "geometry": {},
    }
    evidence = run_dir / "evidence"
    evidence.mkdir(parents=True, exist_ok=True)
    failure = None
    try:
        player.wait_video()
        wait(player, "vo-configured", True)
        wait(
            player,
            "gpu-api",
            lambda value: value
            and [entry["name"] for entry in value if entry["enabled"]] == ["d3d11"],
        )
        wait(player, "user-data/config-script-loader/loaded", lambda value: value and len(value) > 70)
        wait(player, "user-data/uosc/window-buttons", True)
        wait(player, "pause", True)
        wait(player, MENU + "type", None)
        windows = []
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            windows = client_windows(current, player.process.pid)
            if windows:
                break
            time.sleep(0.05)
        assert windows, "指定隐藏桌面未找到 mpv 窗口"
        assert all(item["pid"] == player.process.pid for item in windows), windows
        assert any(item["client"] == [width, height] for item in windows), windows
        details["window_checks"].append(windows)
        details["geometry"]["osd_dimensions"] = player.get("osd-dimensions")
        details["geometry"]["client_windows"] = windows
        expected = run_case(player, case_name, evidence)
        details["geometry"]["final_osd"] = player.get("osd-dimensions")
    except BaseException as exc:
        failure = exc
        details["error"] = traceback.format_exc()
        details["failure"] = repr(exc)
        raise
    finally:
        player.close()
        details["mpv_returncode"] = player.process.returncode
        details["output"] = details.get("output", "")
        if player.process.returncode != 0:
            details["failure"] = details.get("failure") or "mpv 未正常退出"
            if failure is None:
                raise AssertionError(("mpv 未正常退出", player.process.returncode))
        log = player.log.read_text(encoding="utf-8")
        details["log_bytes"] = len(log.encode("utf-8"))
        assert "[simple_mpv_webui]" not in log, "隔离配置仍加载 WebUI"
        assert "[mpv_torrserver]" not in log, "隔离配置仍加载 TorrServer"
        errors = [
            line
            for line in log.splitlines()
            if "[e]" in line or "[f]" in line or "Lua error:" in line
        ]
        if errors:
            details["log_errors"] = errors[:30]
            if failure is None:
                raise AssertionError(errors[:5])
        if failure is None:
            details["output"] = expected
        remaining = client_windows(current, player.process.pid)
        details["windows_after_close"] = remaining
        if failure is None:
            assert not remaining, remaining
        (run_dir / "summaries").mkdir(parents=True, exist_ok=True)
        (run_dir / "summaries" / (case_name + ".json")).write_text(
            json.dumps(details, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
            newline="\n",
        )


def spawn_case(run_dir: Path, case_name: str):
    """一次只创建一个隐藏桌面并等待其唯一工作进程正常退出。"""
    desktop_name = "VantaLayout_" + uuid.uuid4().hex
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
    args = [
        sys.executable,
        "-B",
        "-X",
        "utf8",
        str(Path(__file__).resolve()),
        "--worker",
        case_name,
        desktop_name,
        str(run_dir),
    ]
    process = None
    thread = None
    try:
        process, thread, _, _ = win32process.CreateProcess(
            None,
            subprocess.list2cmdline(args),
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
        waited = win32event.WaitForSingleObject(process, 100_000)
        if waited != win32event.WAIT_OBJECT_0:
            raise TimeoutError("隐藏桌面测试子进程超时")
        return int(win32process.GetExitCodeProcess(process))
    finally:
        if process is not None:
            process.Close()
        if thread is not None:
            thread.Close()
        desktop.CloseDesktop()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cases", nargs="+", choices=list(CASES))
    parser.add_argument("--run-dir", type=Path)
    parser.add_argument("--worker", nargs=3, metavar=("CASE", "DESKTOP", "RUN_DIR"))
    args = parser.parse_args()

    if args.worker:
        case_name, desktop_name, run_dir = args.worker
        try:
            worker(Path(run_dir), case_name, desktop_name)
        except BaseException:
            error_dir = Path(run_dir) / "workers"
            error_dir.mkdir(parents=True, exist_ok=True)
            (error_dir / (case_name + ".error")).write_text(
                traceback.format_exc(),
                encoding="utf-8",
                newline="\n",
            )
            raise
        return

    names = args.cases or list(CASES)
    RUN_ROOT.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    run_dir = args.run_dir or (RUN_ROOT / f"run-{stamp}-{uuid.uuid4().hex[:6]}")
    run_dir.mkdir(parents=True, exist_ok=True)
    (run_dir / "workers").mkdir(exist_ok=True)

    expected_lines = REFERENCE.read_text(encoding="utf-8").splitlines()
    assert len(expected_lines) == len(CASES), "参考输出数量必须与样例一致"
    expected = dict(zip(CASES, expected_lines))
    transcript = [f"运行目录: {run_dir}"]
    passed = True
    for case_name in names:
        transcript.append(f"开始: {case_name}")
        start = time.monotonic()
        exit_code = spawn_case(run_dir, case_name)
        elapsed = time.monotonic() - start
        summary_path = run_dir / "summaries" / (case_name + ".json")
        error_path = run_dir / "workers" / (case_name + ".error")
        worker_error = error_path.read_text(encoding="utf-8") if error_path.is_file() else None
        actual = None
        if summary_path.is_file():
            summary = read_json(summary_path)
            actual = summary.get("output")
            transcript.append(
                f"桌面校验: case={case_name} desktop={summary.get('desktop')} "
                f"mpv_pid={summary.get('mpv_pid')} worker_desktop={summary.get('worker_desktop')} "
                f"windows={len(summary.get('window_checks', [[]])[0])} "
                f"returncode={summary.get('mpv_returncode')}"
            )
            if summary.get("error"):
                transcript.extend(summary["error"].splitlines())
            if summary.get("log_errors"):
                transcript.append("日志错误: " + repr(summary["log_errors"][:5]))
        ok = (
            exit_code == 0
            and actual == expected[case_name]
            and summary_path.is_file()
        )
        if worker_error:
            transcript.extend(worker_error.splitlines())
        transcript.append(
            f"结果: {case_name} {'PASS' if ok else 'FAIL'} ({elapsed:.2f}s) "
            f"exit_code={exit_code} expected={expected[case_name]} actual={actual}"
        )
        if not ok:
            passed = False

    transcript.append("总计: " + ("PASS" if passed else "FAIL"))
    (run_dir / "run.log").write_text(
        "\n".join(transcript) + "\n",
        encoding="utf-8",
        newline="\n",
    )
    (RUN_ROOT / "latest.txt").write_text(str(run_dir) + "\n", encoding="utf-8", newline="\n")
    print("\n".join(transcript), flush=True)
    raise SystemExit(0 if passed else 1)


if __name__ == "__main__":
    main()
