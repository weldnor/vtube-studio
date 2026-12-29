"""Talks to Godot: gets the wanted combinations, tells when they are pressed and released."""

from __future__ import annotations

import logging
import socket
import threading
from collections.abc import Callable
from typing import Any

from vtube_protocol import PacketType, ProtocolError, pack_control, read_packet, unpack_control

from .keys import Matcher
from .listener import HotkeyError, listen

log = logging.getLogger("vtube.hotkeys")

HOST = "127.0.0.1"
Listen = Callable[[Callable[[str, bool], None]], Callable[[], None]]


class Hotkeys:
    """Serves one client at a time. Listens to the keyboard only while there is something to find."""

    def __init__(self, port: int, listen: Listen = listen) -> None:
        self._listen = listen
        self._stop_listening: Callable[[], None] | None = None
        self._client: socket.socket | None = None
        # The keyboard reports from a thread of its own.
        self._lock = threading.Lock()
        self._matcher = Matcher(self._report)
        self._listener = socket.create_server((HOST, port))
        self.port = int(self._listener.getsockname()[1])

    def run(self) -> None:
        while True:
            try:
                client, _ = self._listener.accept()
            except OSError:
                return
            client.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            self._client = client
            try:
                self._send({"type": "hello", "role": "hotkeys"})
                self._serve(client)
            except (OSError, ProtocolError) as error:
                log.info("client disconnected: %s", error)
            finally:
                self._client = None
                self._configure([])
                client.close()

    def close(self) -> None:
        try:
            self._listener.shutdown(socket.SHUT_RDWR)  # on Linux close() does not wake accept()
        except OSError:  # not connected: Windows and macOS, where close() is enough
            pass
        self._listener.close()
        if client := self._client:
            try:
                client.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass

    def _serve(self, client: socket.socket) -> None:
        with client.makefile("rb") as stream:

            def read_exactly(size: int) -> bytes:
                data = stream.read(size)
                if len(data) < size:
                    raise ConnectionError("closed by the client")
                return data

            while True:
                header, payload = read_packet(read_exactly)
                if header.type is not PacketType.CONTROL:
                    continue
                message = unpack_control(payload)
                if message.get("type") == "configure":
                    self._answer(message.get("keys"))

    def _answer(self, keys: object) -> None:
        try:
            if not isinstance(keys, list) or not all(isinstance(key, str) for key in keys):
                raise ValueError("'keys' must be a list of texts")
            self._configure(keys)
        except (ValueError, HotkeyError) as error:
            log.warning("%s", error)
            self._send({"type": "error", "message": str(error)})
        else:
            self._send({"type": "ack", "of": "configure"})

    def _configure(self, keys: list[str]) -> None:
        with self._lock:
            self._matcher.set_wanted(keys)
        if keys and self._stop_listening is None:
            self._stop_listening = self._listen(self._on_key)
        elif not keys and self._stop_listening is not None:
            self._stop_listening()
            self._stop_listening = None

    def _on_key(self, name: str, pressed: bool) -> None:
        with self._lock:
            self._matcher.on_key(name, pressed)

    def _report(self, combination: str, pressed: bool) -> None:
        self._send({"type": "key", "key": combination, "pressed": pressed})

    def _send(self, message: dict[str, Any]) -> None:
        if client := self._client:
            try:
                client.sendall(pack_control(message))
            except OSError as error:
                log.info("cannot send: %s", error)
