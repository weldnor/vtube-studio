"""Talks to Godot: gets the dry voice, gives the converted one."""

from __future__ import annotations

import logging
import socket
import threading
from collections.abc import Callable
from dataclasses import dataclass
from typing import Any

import numpy as np
from vtube_protocol import (
    PacketType,
    ProtocolError,
    now_us,
    pack_audio,
    pack_control,
    read_packet,
    unpack_audio,
    unpack_control,
)

from .engine import Engine
from .noise import NoiseEngine
from .resample import Samples
from .worker import Give, Tell, Worker

log = logging.getLogger("vtube.voice")

HOST = "127.0.0.1"
BLOCK = 4800  # frames of one packet at most


def _handle_common(engine: Worker, message: dict[str, Any]) -> None:
    match message.get("type"):
        case "download":
            engine.agree(message.get("model"))
        case "retry":
            engine.retry()


def _handle_voice(engine: Engine, message: dict[str, Any]) -> None:
    match message.get("type"):
        case "configure":
            engine.configure(message.get("model"), message.get("sample"))
        case "strength":
            engine.set_strength(message.get("value"))
        case "try":
            engine.try_phrase(str(message.get("file")), str(message.get("result")))
        case _:
            _handle_common(engine, message)


def _handle_noise(engine: NoiseEngine, message: dict[str, Any]) -> None:
    match message.get("type"):
        case "configure":
            engine.configure()
        case "amount":
            engine.set_amount(message.get("value"))
        case _:
            _handle_common(engine, message)


@dataclass(frozen=True, slots=True)
class Role:
    """What a process is for: each node has one of its own."""

    make_engine: Callable[[Tell, Give], Any]
    handle: Callable[[Any, dict[str, Any]], None]


ROLES = {"voice": Role(Engine, _handle_voice), "noise": Role(NoiseEngine, _handle_noise)}


class Server:
    """Serves one client at a time. The model goes away with the client."""

    def __init__(
        self,
        port: int,
        make_engine: Callable[[Tell, Give], Any] | None = None,
        role: str = "voice",
    ) -> None:
        self._role = role
        self._make_engine = make_engine or ROLES[role].make_engine
        self._client: socket.socket | None = None
        self._lock = threading.Lock()  # the engine sends from a thread of its own
        self._sequence = 0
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
            self._sequence = 0
            self._send(pack_control({"type": "hello", "role": self._role}))
            engine = self._make_engine(self._tell, self._give)
            try:
                self._serve(client, engine)
            except (OSError, ProtocolError) as error:
                log.info("client disconnected: %s", error)
            finally:
                self._client = None
                client.close()  # before the engine: it may be waiting to send
                engine.close()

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

    def _serve(self, client: socket.socket, engine: Worker) -> None:
        with client.makefile("rb") as stream:

            def read_exactly(size: int) -> bytes:
                data = stream.read(size)
                if len(data) < size:
                    raise ConnectionError("closed by the client")
                return data

            while True:
                header, payload = read_packet(read_exactly)
                if header.type is PacketType.AUDIO:
                    engine.write(unpack_audio(header, payload).mean(axis=1, dtype=np.float32))
                elif header.type is PacketType.CONTROL:
                    try:
                        ROLES[self._role].handle(engine, unpack_control(payload))
                    except ValueError as error:
                        log.warning("%s", error)
                        self._tell({"type": "error", "message": str(error)})

    def _tell(self, message: dict[str, Any]) -> None:
        self._send(pack_control(message))

    def _give(self, samples: Samples) -> None:
        for start in range(0, len(samples), BLOCK):
            block = np.repeat(samples[start : start + BLOCK, None], 2, axis=1)
            self._send(pack_audio(self._sequence, now_us(), block))
            self._sequence += 1

    def _send(self, data: bytes) -> None:
        if client := self._client:
            try:
                with self._lock:
                    client.sendall(data)
            except OSError as error:
                log.info("cannot send: %s", error)
