"""Run vtube-studio: camera tracker, editor and virtual camera output."""

from __future__ import annotations

import argparse
import logging
import os
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
from collections.abc import Sequence
from pathlib import Path

from . import bundle, libraries
from . import settings as app_settings
from .processes import Child, OnDemand, stop_all
from .version import app_version

log = logging.getLogger("vtube.launcher")

# The single-file build carries the example projects next to its Python modules.
APP_ROOT = bundle.bundle_dir() or Path(__file__).resolve().parents[5]
EXIT_BAD_PROJECT = 2  # the same code in godot/main.gd


def find_godot(explicit: str | None) -> str | None:
    """The Godot executable: --godot, the export in the single-file build, $GODOT, then PATH."""
    if explicit:
        return shutil.which(explicit)
    # Before $GODOT: the build has no sources of the Godot project to open with another Godot.
    if exported := bundle.bundled_godot():
        return str(exported)
    if variable := os.environ.get("GODOT"):
        return shutil.which(variable)
    for name in ("godot", "godot4"):
        if found := shutil.which(name):
            return found
    # Official builds keep the version in the file name, for example with winget.
    for folder in os.environ.get("PATH", "").split(os.pathsep):
        if folder and (builds := sorted(Path(folder).glob("Godot_v4*"))):
            builds = [b for b in builds if "console" not in b.name] or builds
            if found := shutil.which(str(builds[-1])):
                return found
    application = Path("/Applications/Godot.app/Contents/MacOS/Godot")
    return str(application) if application.exists() else None


def find_project(path: str) -> Path | None:
    """Relative paths work from the current folder and from the application folder."""
    for candidate in (Path(path), APP_ROOT / path):
        if candidate.is_file():
            return candidate.resolve()
    return None


def import_assets(godot: str, folder: Path = APP_ROOT / "godot") -> bool:
    """Let Godot index its scripts and models after a clone or an update."""
    stamp = folder / ".godot" / "vtube_import_stamp"
    sources = [
        path.stat().st_mtime
        for path in folder.rglob("*")
        if path.suffix in (".gd", ".gdshader", ".glb", ".ttf") and ".godot" not in path.parts
    ]
    if stamp.is_file() and stamp.stat().st_mtime >= max(sources, default=0.0):
        return True
    log.info("importing the Godot project, this happens once")
    command = [godot, "--headless", "--path", str(folder), "--import"]
    result = subprocess.run(
        command, check=False, capture_output=True, text=True, errors="replace", timeout=300
    )
    if result.returncode != 0:
        log.error("Godot cannot import the project:\n%s%s", result.stdout, result.stderr)
        return False
    stamp.touch()
    return True


def free_port() -> int:
    """A port that nobody uses now."""
    with socket.create_server(("127.0.0.1", 0)) as server:
        return int(server.getsockname()[1])


def watch(children: list[Child], stop: threading.Event, on_demand: Sequence[OnDemand] = ()) -> int:
    """Restart crashed processes until Godot is closed or `stop` is set."""
    while not stop.wait(0.1):
        for extra in on_demand:
            extra.update()
        for child in children:
            code = child.poll()
            if code is None:
                continue
            if child.name == "godot" and code in (0, EXIT_BAD_PROJECT):
                return code
            log.error("%s stopped with code %d", child.name, code)
            if not child.may_restart():
                log.error("%s keeps crashing, giving up", child.name)
                return 1
            child.start()
    return 0


def check(godot: str, python: dict[str, str] | None, native: dict[str, str] | None) -> int:
    """Run every part for a moment: a build must have all that it needs."""
    commands = {
        "tracker": ([*bundle.python_command("vtube_tracker"), "--check"], python),
        "output": ([*bundle.python_command("vtube_output"), "--check", "--dry-run"], python),
        "godot": ([godot, "--headless", "--version"], native),
    }
    failed = 0
    for name, (command, environment) in commands.items():
        result = subprocess.run(command, check=False, env=environment, timeout=120)
        print(f"{name}: {'ok' if result.returncode == 0 else f'failed ({result.returncode})'}")
        failed += result.returncode != 0
    return 1 if failed else 0


def main() -> int:
    if len(sys.argv) > 1 and sys.argv[1] == bundle.RUN_MODULE:
        return bundle.run_module(sys.argv)
    version = app_version()
    parser = argparse.ArgumentParser(prog="vtube", description=__doc__)
    parser.add_argument("--version", action="version", version=f"vtube-studio {version}")
    parser.add_argument(
        "--check",
        action="store_true",
        help="check that every part of the application runs and exit",
    )
    parser.add_argument(
        "--project", help="project file (.vtube) to open and run (default: the start screen)"
    )
    parser.add_argument("--godot", help="Godot 4 executable (default: $GODOT or PATH)")
    parser.add_argument("--camera", help="camera index or name, overrides the project")
    parser.add_argument("--video", help="play this video file in a loop instead of a camera")
    parser.add_argument(
        "--dry-run-output", action="store_true", help="run without a virtual camera"
    )
    parser.add_argument(
        "--tracker-port", type=int, help="default: from the settings, otherwise 7710"
    )
    parser.add_argument(
        "--output-port", type=int, help="default: from the settings, otherwise 7711"
    )
    parser.add_argument("--browser-port", type=int, help="port of the page for OBS, default: 7714")
    parser.add_argument(
        "--mcp",
        action=argparse.BooleanOptionalAction,
        help="let the MCP server (vtube-mcp) edit the open project (default: from the settings, on)",
    )
    parser.add_argument("--mcp-port", type=int, help="default: from the settings, otherwise 7713")
    parser.add_argument(
        "--settings",
        help=f"settings file of the application (default: {app_settings.settings_path()})",
    )
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(message)s")
    log.info("vtube-studio %s", version)
    settings_file = Path(args.settings).resolve() if args.settings else app_settings.settings_path()
    launch = app_settings.resolve(
        app_settings.launch_settings(app_settings.read(settings_file)),
        tracker_port=args.tracker_port,
        output_port=args.output_port,
        mcp=args.mcp,
        mcp_port=args.mcp_port,
    )

    project = find_project(args.project) if args.project is not None else None
    if project is None and args.project is not None:
        print(f"Project file '{args.project}' was not found.", file=sys.stderr)
        return EXIT_BAD_PROJECT
    godot = find_godot(args.godot)
    if godot is None:
        print(
            "Godot 4 was not found. Install it from https://godotengine.org/ and add it to PATH,"
            " or pass its location with --godot.",
            file=sys.stderr,
        )
        return 1
    python_environment, godot_environment = libraries.child_environments()
    if args.check:
        return check(godot, python_environment, godot_environment)
    # An export carries its scripts and models already imported, in the executable.
    exported = godot == str(bundle.bundled_godot())
    if not exported and not import_assets(godot):
        return 1

    tracker = [*bundle.python_command("vtube_tracker"), "--port", str(launch.tracker_port)]
    if args.camera is not None:
        tracker += ["--camera", args.camera]
    if args.video:
        tracker += ["--video", str(Path(args.video).resolve())]
    output = [*bundle.python_command("vtube_output"), "--port", str(launch.output_port)]
    if args.browser_port is not None:
        output += ["--browser-port", str(args.browser_port)]
    if args.dry_run_output:
        output.append("--dry-run")
    hotkeys_port, voice_port = free_port(), free_port()
    hotkeys_request, voice_request = (
        Path(tempfile.gettempdir()) / f"vtube-{name}-{os.getpid()}" for name in ("hotkeys", "voice")
    )
    hotkeys_request.unlink(missing_ok=True)
    voice_request.unlink(missing_ok=True)
    hotkeys = Child(
        "hotkeys",
        [*bundle.python_command("vtube_hotkeys"), "--port", str(hotkeys_port)],
        environment=python_environment,
    )
    voice = Child(
        "voice",
        [*bundle.python_command("vtube_voice"), "--port", str(voice_port)],
        environment=python_environment,
    )
    children = [
        Child("tracker", tracker, environment=python_environment),
        Child("output", output, environment=python_environment),
        Child(
            "godot",
            [
                godot,
                *([] if exported else ["--path", str(APP_ROOT / "godot")]),
                "--",
                f"--app-version={version}",
                *([f"--project={project}"] if project else []),
                f"--tracker-port={launch.tracker_port}",
                f"--output-port={launch.output_port}",
                *([f"--mcp-port={launch.mcp_port}"] if launch.mcp else []),
                f"--settings={settings_file}",
                f"--hotkeys-port={hotkeys_port}",
                f"--hotkeys-request={hotkeys_request}",
                f"--voice-port={voice_port}",
                f"--voice-request={voice_request}",
            ],
            restart_arguments=["--restart"],
            environment=godot_environment,
        ),
    ]

    stop = threading.Event()
    for name in ("SIGINT", "SIGTERM", "SIGBREAK", "SIGHUP"):
        if hasattr(signal, name):
            signal.signal(getattr(signal, name), lambda *_: stop.set())
    try:
        for child in children:
            child.start()
        on_demand = [OnDemand(hotkeys, hotkeys_request), OnDemand(voice, voice_request)]
        return watch(children, stop, on_demand)
    finally:
        stop_all([*children, hotkeys, voice])
        hotkeys_request.unlink(missing_ok=True)
        voice_request.unlink(missing_ok=True)


if __name__ == "__main__":
    sys.exit(main())
