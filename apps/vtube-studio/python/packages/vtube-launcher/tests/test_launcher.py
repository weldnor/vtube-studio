import json
import logging
import socket
import sys
import threading
import time
from pathlib import Path

import pytest
from vtube_launcher import __main__ as launcher
from vtube_launcher import bundle, settings
from vtube_launcher.processes import MAX_CRASHES, Child, OnDemand, stop_all
from vtube_launcher.version import app_version

FOREVER = "import time; time.sleep(60)"


@pytest.fixture(autouse=True)
def settings_dir(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    """Tests never read the settings of the person who runs them."""
    folder = tmp_path / "settings"
    monkeypatch.setenv("VTUBE_SETTINGS_DIR", str(folder))
    return folder


def child(name: str, code: str) -> Child:
    result = Child(name, [sys.executable, "-c", code])
    result.start()
    return result


def test_closing_godot_stops_everything() -> None:
    children = [child("tracker", FOREVER), child("godot", "")]
    assert launcher.watch(children, threading.Event()) == 0
    stop_all(children)
    assert children[0].poll() is not None


def test_bad_project_code_is_passed_on() -> None:
    children = [child("godot", f"raise SystemExit({launcher.EXIT_BAD_PROJECT})")]
    assert launcher.watch(children, threading.Event()) == launcher.EXIT_BAD_PROJECT


def test_crashed_godot_is_restarted(tmp_path: Path) -> None:
    marker = tmp_path / "started"
    code = f"""
import pathlib, sys
marker = pathlib.Path({str(marker)!r})
if marker.exists(): sys.exit(0 if sys.argv[1:] == ["--restart"] else 3)
marker.touch(); sys.exit(139 if sys.argv[1:] == [] else 0)
"""
    godot = Child("godot", [sys.executable, "-c", code], restart_arguments=["--restart"])
    godot.start()
    assert launcher.watch([godot], threading.Event()) == 0
    assert len(godot.crashes) == 1


def test_endless_crashes_end_the_launcher() -> None:
    tracker = child("tracker", "raise SystemExit(1)")
    assert launcher.watch([tracker], threading.Event()) == 1
    assert len(tracker.crashes) == MAX_CRASHES + 1


def test_stop_event_and_quick_stop() -> None:
    children = [child("tracker", FOREVER), child("godot", FOREVER)]
    stop = threading.Event()
    stop.set()
    assert launcher.watch(children, stop) == 0
    started = time.monotonic()
    stop_all(children)
    assert time.monotonic() - started < 5
    assert all(c.poll() is not None for c in children)


def test_a_process_on_demand(tmp_path: Path) -> None:
    request = tmp_path / "wanted"
    extra = OnDemand(Child("hotkeys", [sys.executable, "-c", FOREVER]), request)
    extra.update()
    assert extra.child.process is None
    request.touch()
    extra.update()
    process = extra.child.process
    assert process is not None and process.poll() is None
    request.unlink()
    extra.update()
    assert process.poll() is not None
    assert extra.child.process is None


def test_crashes_on_demand_do_not_end_the_launcher(tmp_path: Path) -> None:
    request = tmp_path / "wanted"
    request.touch()
    extra = OnDemand(Child("hotkeys", [sys.executable, "-c", "raise SystemExit(1)"]), request)
    deadline = time.monotonic() + 20
    while len(extra.child.crashes) <= MAX_CRASHES and time.monotonic() < deadline:
        extra.update()
        time.sleep(0.01)
    extra.update()
    assert len(extra.child.crashes) == MAX_CRASHES + 1
    assert extra.child.process is None


def test_missing_project(monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture) -> None:
    monkeypatch.setattr(sys, "argv", ["vtube", "--project", "nowhere.vtube"])
    assert launcher.main() == launcher.EXIT_BAD_PROJECT
    assert "nowhere.vtube" in capsys.readouterr().err


def test_project_is_found_from_the_application_folder() -> None:
    assert launcher.find_project("godot/project.godot") is not None


def run_launcher(monkeypatch: pytest.MonkeyPatch, arguments: list[str]) -> dict[str, list[str]]:
    """Commands of the processes that the launcher would start."""
    commands: dict[str, list[str]] = {}

    class FakeChild:
        def __init__(self, name: str, command: list[str], **_: object) -> None:
            commands[name] = command

        def start(self) -> None:
            pass

    monkeypatch.setattr(sys, "argv", ["vtube", *arguments])
    monkeypatch.setattr(launcher, "find_godot", lambda _: "godot")
    monkeypatch.setattr(launcher, "import_assets", lambda _: True)
    monkeypatch.setattr(launcher, "Child", FakeChild)
    monkeypatch.setattr(launcher, "watch", lambda *_: 0)
    monkeypatch.setattr(launcher, "stop_all", lambda _: None)
    monkeypatch.setattr(launcher.signal, "signal", lambda *_: None)
    assert launcher.main() == 0
    return commands


def option(command: list[str], name: str) -> list[str]:
    return [a for a in command if a.startswith(name)]


@pytest.mark.parametrize(
    ("arguments", "expected"),
    [([], ["--mcp-port=7713"]), (["--mcp-port", "7800"], ["--mcp-port=7800"]), (["--no-mcp"], [])],
)
def test_mcp_is_on_by_default(
    monkeypatch: pytest.MonkeyPatch, arguments: list[str], expected: list[str]
) -> None:
    commands = run_launcher(monkeypatch, arguments)
    assert option(commands["godot"], "--mcp-port") == expected
    assert option(commands["godot"], "--app-version") == [f"--app-version={app_version()}"]


def test_helpers_get_their_ports_and_requests(monkeypatch: pytest.MonkeyPatch) -> None:
    commands = run_launcher(monkeypatch, [])
    ports, requests = set(), set()
    for name in ("hotkeys", "voice", "noise"):
        [port] = option(commands["godot"], f"--{name}-port=")
        [request] = option(commands["godot"], f"--{name}-request=")
        assert commands[name][-2:] == ["--port", port.split("=")[1]]
        ports.add(port.split("=")[1])
        requests.add(request.split("=")[1])
    assert len(ports) == len(requests) == 3
    assert commands["voice"][-4:-2] == ["--role", "voice"]
    assert commands["noise"][-4:-2] == ["--role", "noise"]


def test_the_noise_process_runs_only_while_it_is_requested(tmp_path: Path) -> None:
    request = tmp_path / "wanted"
    command = [*bundle.python_command("vtube_voice"), "--role", "noise"]
    extra = OnDemand(Child("noise", [*command, "--port", str(launcher.free_port())]), request)
    port = int(extra.child.command[-1])
    extra.update()
    assert extra.child.process is None
    request.touch()
    try:
        extra.update()
        deadline = time.monotonic() + 20
        while True:
            try:
                client = socket.create_connection(("127.0.0.1", port), timeout=1)
                break
            except OSError:
                assert extra.child.poll() is None and time.monotonic() < deadline
                time.sleep(0.05)
        with client:
            client.settimeout(5)
            assert b'"noise"' in client.recv(1000)
        process = extra.child.process
        request.unlink()
        extra.update()
        assert process is not None and process.poll() is not None
        assert extra.child.process is None
    finally:
        stop_all([extra.child])


def write_settings(folder: Path, data: object) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    (folder / settings.FILE_NAME).write_text(json.dumps(data), encoding="utf-8")


def test_ports_and_mcp_come_from_the_settings(
    monkeypatch: pytest.MonkeyPatch, settings_dir: Path
) -> None:
    write_settings(
        settings_dir, {"tracker_port": 7720, "output_port": 7721, "mcp": False, "mcp_port": 7722}
    )
    commands = run_launcher(monkeypatch, [])
    assert commands["tracker"][-2:] == ["--port", "7720"]
    assert commands["output"][-2:] == ["--port", "7721"]
    assert option(commands["godot"], "--tracker-port") == ["--tracker-port=7720"]
    assert option(commands["godot"], "--output-port") == ["--output-port=7721"]
    assert option(commands["godot"], "--mcp-port") == []
    assert option(commands["godot"], "--settings") == [
        f"--settings={settings_dir / settings.FILE_NAME}"
    ]


def test_options_win_over_the_settings(monkeypatch: pytest.MonkeyPatch, settings_dir: Path) -> None:
    write_settings(settings_dir, {"tracker_port": 7720, "mcp": False})
    commands = run_launcher(monkeypatch, ["--tracker-port", "7730", "--mcp"])
    assert commands["tracker"][-2:] == ["--port", "7730"]
    assert option(commands["godot"], "--mcp-port") == ["--mcp-port=7713"]


def test_settings_file_option(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> None:
    other = tmp_path / "other.json"
    other.write_text(json.dumps({"output_port": 7740}), encoding="utf-8")
    commands = run_launcher(monkeypatch, ["--settings", str(other)])
    assert commands["output"][-2:] == ["--port", "7740"]
    assert option(commands["godot"], "--settings") == [f"--settings={other.resolve()}"]


@pytest.mark.parametrize("text", ["not json", "[1, 2]", ""])
def test_damaged_settings_give_the_defaults(
    settings_dir: Path, text: str, caplog: pytest.LogCaptureFixture
) -> None:
    settings_dir.mkdir()
    path = settings_dir / settings.FILE_NAME
    path.write_text(text, encoding="utf-8")
    with caplog.at_level(logging.WARNING):
        assert settings.launch_settings(settings.read(path)) == settings.DEFAULTS
    assert "settings" in caplog.text


def test_missing_settings_are_quiet(tmp_path: Path, caplog: pytest.LogCaptureFixture) -> None:
    with caplog.at_level(logging.WARNING):
        assert settings.read(tmp_path / "missing.json") == {}
    assert caplog.text == ""


def test_bad_values_fall_back_one_by_one(caplog: pytest.LogCaptureFixture) -> None:
    data = {"tracker_port": "abc", "output_port": 80, "mcp": "yes", "mcp_port": 7800.0}
    with caplog.at_level(logging.WARNING):
        result = settings.launch_settings(data)
    assert result == settings.LaunchSettings(7710, 7711, True, 7800)
    for key in ("tracker_port", "output_port", "'mcp'"):
        assert key in caplog.text


def test_equal_ports_give_the_default_ports() -> None:
    result = settings.launch_settings({"tracker_port": 7711, "mcp": False})
    assert result == settings.LaunchSettings(mcp=False)


@pytest.mark.parametrize(
    ("platform", "environment", "expected"),
    [
        ("win32", {"APPDATA": "C:/Users/a/AppData/Roaming"}, "C:/Users/a/AppData/Roaming"),
        ("darwin", {}, "~/Library/Application Support"),
        ("linux", {"XDG_CONFIG_HOME": "/tmp/config"}, "/tmp/config"),
        ("linux", {}, "~/.config"),
    ],
)
def test_settings_folder_of_each_system(
    monkeypatch: pytest.MonkeyPatch, platform: str, environment: dict[str, str], expected: str
) -> None:
    monkeypatch.delenv("VTUBE_SETTINGS_DIR")
    for name in ("APPDATA", "XDG_CONFIG_HOME"):
        monkeypatch.delenv(name, raising=False)
    for name, value in environment.items():
        monkeypatch.setenv(name, value)
    monkeypatch.setattr(settings.sys, "platform", platform)
    assert settings.settings_dir() == Path(expected).expanduser() / "vtube-studio"
