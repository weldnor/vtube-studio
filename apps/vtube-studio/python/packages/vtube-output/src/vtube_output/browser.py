"""The picture with its transparency on a local web page, for a Browser source of OBS."""

from __future__ import annotations

import logging
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from importlib.resources import files
from socketserver import TCPServer, ThreadingMixIn
from typing import Any
from urllib.parse import parse_qs, urlsplit

import numpy as np

from .sinks import HOST, Frame, Mode, OutputError

log = logging.getLogger("vtube.output")

DEFAULT_BROWSER_PORT = 7714
# A page asks for the next frame right after the last one, so silence means that it is gone.
WATCHED_S = 2.0
# An answer without a frame, so that the threads of pages that are gone do not wait forever.
WAIT_S = 1.0
# A connection without requests is closed after this time. Closing the output waits for them.
IDLE_S = 0.5


class BrowserSource:
    """Serves the page and its frames. A page asks for a frame newer than the one it has, so a slow
    page skips frames instead of falling behind."""

    def __init__(self, mode: Mode, port: int = DEFAULT_BROWSER_PORT) -> None:
        self._condition = threading.Condition()
        self._frame: Frame | None = None
        self._number = 0
        self._last: Frame | None = None  # the channel repeats the same frame
        self._asked = -WATCHED_S
        self._closed = False
        self._page = files(__package__).joinpath("browser.html").read_bytes()
        try:
            self._server = _Server((HOST, port), self._create_handler())
        except OSError as error:
            raise OutputError(
                f"Cannot open port {port} for the browser source: {error}\n"
                "Close the program that uses it, or start vtube with another --browser-port."
            ) from error
        self.name = f"http://{HOST}:{self._server.server_port}/"
        self._thread = threading.Thread(
            target=self._server.serve_forever, args=(0.05,), name="browser-source", daemon=True
        )
        self._thread.start()

    @property
    def is_watched(self) -> bool:
        with self._condition:
            return self._has_viewers()

    def send(self, frame: Frame, timestamp_us: int = 0) -> None:
        with self._condition:
            if frame is not self._last:
                self._last = self._frame = frame
                self._number += 1
                self._condition.notify_all()
            if not self._has_viewers():
                # Godot stops sending now; the next page must not flash an old picture.
                self._frame = None

    def close(self) -> None:
        with self._condition:
            self._closed = True
            self._condition.notify_all()
        self._server.shutdown()
        self._server.server_close()
        self._thread.join(timeout=5)

    def _has_viewers(self) -> bool:
        return time.monotonic() - self._asked < WATCHED_S

    def _next(self, after: int) -> tuple[Frame, int] | None:
        """The current frame when it is not number `after`, otherwise waits for a new one."""
        with self._condition:
            self._asked = time.monotonic()
            self._condition.wait_for(
                lambda: self._closed or (self._frame is not None and self._number != after), WAIT_S
            )
            self._asked = time.monotonic()
            if self._closed or self._frame is None or self._number == after:
                return None
            return self._frame, self._number

    def _create_handler(self) -> type[BaseHTTPRequestHandler]:
        source = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"
            disable_nagle_algorithm = True
            timeout = IDLE_S

            def do_GET(self) -> None:
                port = source._server.server_port
                # Other names lead here only when a web site tries to read the picture (DNS rebinding).
                if self.headers.get("Host") not in (f"{HOST}:{port}", f"localhost:{port}"):
                    self._answer(403)
                    return
                url = urlsplit(self.path)
                if url.path == "/":
                    self._answer(200, source._page, {"Content-Type": "text/html; charset=utf-8"})
                elif url.path == "/frame":
                    self._answer_frame(parse_qs(url.query).get("after", ["0"])[0])
                else:
                    self._answer(404)

            def _answer_frame(self, after: str) -> None:
                if not (after.isascii() and after.isdigit()):
                    self._answer(400)
                    return
                found = source._next(int(after))
                if found is None:
                    self._answer(204)
                    return
                frame, number = found
                height, width = frame.shape[:2]
                self._answer(
                    200,
                    np.ascontiguousarray(frame).tobytes(),
                    {
                        "Content-Type": "application/octet-stream",
                        "X-Frame-Number": str(number),
                        "X-Frame-Size": f"{width}x{height}",
                    },
                )

            def _answer(
                self, code: int, body: bytes = b"", headers: dict[str, str] | None = None
            ) -> None:
                self.send_response(code)
                for name, value in (headers or {}).items():
                    self.send_header(name, value)
                self.send_header("Cache-Control", "no-store")
                # Without this and CORS headers, pages of other sites cannot use the frames.
                self.send_header("Cross-Origin-Resource-Policy", "same-origin")
                if source._closed:
                    self.send_header("Connection", "close")
                if code != 204:
                    self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, format: str, *args: Any) -> None:
                pass  # one line per frame is too much

        return Handler


class _Server(ThreadingMixIn, HTTPServer):
    # On Windows it would let two programs share the port.
    allow_reuse_address = sys.platform != "win32"
    daemon_threads = False  # `server_close` waits for them, then the port is free again

    def server_bind(self) -> None:
        # HTTPServer also looks up the name of the computer, which may take seconds.
        TCPServer.server_bind(self)
        self.server_name, self.server_port = HOST, int(self.server_address[1])

    def handle_error(self, request: Any, client_address: Any) -> None:
        error = sys.exception()
        if isinstance(error, OSError):
            log.debug("a page of the browser source is gone: %s", error)
        else:
            log.error("browser source", exc_info=error)
