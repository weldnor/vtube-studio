"""Global hotkeys: tells vtube-studio when its own key combinations are pressed."""

from __future__ import annotations

import argparse
import logging
import signal
import sys

from .server import Hotkeys


def main() -> int:
    parser = argparse.ArgumentParser(prog="vtube-hotkeys", description=__doc__)
    parser.add_argument("--port", type=int, required=True, help="TCP port for Godot")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(message)s")
    hotkeys = Hotkeys(args.port)

    def stop(*_: object) -> None:
        hotkeys.close()
        sys.exit(0)

    for name in ("SIGINT", "SIGTERM", "SIGBREAK"):
        if hasattr(signal, name):
            signal.signal(getattr(signal, name), stop)
    hotkeys.run()
    return 0


if __name__ == "__main__":
    sys.exit(main())
