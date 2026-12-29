"""Command line of the output."""

from __future__ import annotations

import argparse
import logging
import signal
import sys

from . import driver
from .browser import DEFAULT_BROWSER_PORT, BrowserSource
from .environment import find_problem

DEFAULT_PORT = 7711


def main() -> int:
    parser = argparse.ArgumentParser(prog="vtube-output", description=__doc__)
    parser.add_argument("--port", type=int, default=DEFAULT_PORT, help="TCP port for Godot")
    parser.add_argument(
        "--browser-port",
        type=int,
        default=DEFAULT_BROWSER_PORT,
        help="port of the page for a Browser source of OBS (default: %(default)s)",
    )
    parser.add_argument("--check", action="store_true", help="check the driver and exit")
    parser.add_argument("--install", action="store_true", help="install the driver and exit")
    parser.add_argument(
        "--dry-run", action="store_true", help="receive frames and sound without virtual devices"
    )
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(message)s")
    if args.install:
        try:
            left = driver.install(print) if find_problem() else ""
        except driver.DriverError as error:
            print(error, file=sys.stderr)
            return 1
        print(left or "The virtual camera driver is installed.")
        return 0
    problem = None if args.dry_run else find_problem()
    if args.check:
        works = "The output works." if args.dry_run else "The virtual camera driver is installed."
        print(problem or works)
        return 1 if problem else 0
    if problem:
        logging.getLogger("vtube.output").warning("%s", problem)

    from .audio_device import AudioDevice, NullAudioDevice, open_audio_device
    from .output import Output
    from .recording import Recording
    from .sinks import Mode, NullSink, Sink, VirtualCamera

    def create_sink(mode: Mode) -> Sink:
        if mode.file:
            return Recording(mode)
        if mode.is_transparent:
            return BrowserSource(mode, args.browser_port)
        return NullSink(mode) if args.dry_run else VirtualCamera(mode)

    def open_audio(wanted: str) -> AudioDevice:
        return NullAudioDevice() if args.dry_run else open_audio_device(wanted)

    if sys.platform == "linux":
        from .audio_linux import remove_stale_devices

        remove_stale_devices()
    try:
        output = Output(args.port, create_sink, open_audio)
    except OSError as error:
        print(f"Cannot listen on port {args.port}: {error}", file=sys.stderr)
        return 1
    for name in ("SIGINT", "SIGTERM", "SIGBREAK"):
        if hasattr(signal, name):
            signal.signal(getattr(signal, name), lambda *_: output.stop())
    output.run()
    return 0


if __name__ == "__main__":
    sys.exit(main())
