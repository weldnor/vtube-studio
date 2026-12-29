"""Command line of the tracker."""

from __future__ import annotations

import argparse
import logging
import signal
import sys

DEFAULT_PORT = 7710


def _list_cameras() -> int:
    from .cameras import list_cameras, probe_modes

    cameras = list_cameras()
    if not cameras:
        print("No cameras found.")
        return 1
    for camera in cameras:
        modes = ", ".join(f"{w}x{h}" for w, h in probe_modes(camera.index))
        print(f"{camera.index}: {camera.name} ({modes or 'busy or not accessible'})")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(prog="vtube-tracker", description=__doc__)
    parser.add_argument("--list-cameras", action="store_true", help="show the cameras and exit")
    parser.add_argument("--check", action="store_true", help="run every model once and exit")
    parser.add_argument("--camera", help="camera index or name, overrides the project")
    parser.add_argument("--video", help="play this video file in a loop instead of a camera")
    parser.add_argument("--port", type=int, default=DEFAULT_PORT, help="TCP port for Godot")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(message)s")
    if args.list_cameras:
        return _list_cameras()
    if args.check:
        from .check import run_models

        run_models()
        return 0

    from .tracker import Tracker

    try:
        tracker = Tracker(args.port, video=args.video, camera_override=args.camera)
    except OSError as error:
        print(f"Cannot listen on port {args.port}: {error}", file=sys.stderr)
        return 1
    for name in ("SIGINT", "SIGTERM", "SIGBREAK"):
        if hasattr(signal, name):
            signal.signal(getattr(signal, name), lambda *_: tracker.stop())
    tracker.run()
    return 0


if __name__ == "__main__":
    sys.exit(main())
