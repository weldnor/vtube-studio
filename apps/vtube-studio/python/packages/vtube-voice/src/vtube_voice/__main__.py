"""Gives the voice of the user back in the voice of a recording, or without the noise."""

from __future__ import annotations

import argparse
import logging
import signal
import sys

from .server import ROLES, Server


def main() -> int:
    parser = argparse.ArgumentParser(prog="vtube-voice", description=__doc__)
    parser.add_argument("--port", type=int, required=True, help="TCP port for Godot")
    parser.add_argument(
        "--role", choices=ROLES, default="voice", help="voice changer or noise removal"
    )
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(message)s")
    server = Server(args.port, role=args.role)

    def stop(*_: object) -> None:
        server.close()
        sys.exit(0)

    for name in ("SIGINT", "SIGTERM", "SIGBREAK"):
        if hasattr(signal, name):
            signal.signal(getattr(signal, name), stop)
    server.run()
    return 0


if __name__ == "__main__":
    sys.exit(main())
