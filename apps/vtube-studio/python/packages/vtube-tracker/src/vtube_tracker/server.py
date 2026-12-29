"""TCP server of the tracker. Only the freshest packet of each type waits for sending."""

from __future__ import annotations

import logging
import socket
import threading
from collections import deque
from collections.abc import Callable
from functools import partial
from typing import Any

from vtube_protocol import (
    PacketType,
    ProtocolError,
    pack_control,
    pack_sent,
    read_packet,
    unpack_control,
    unpack_header,
)

log = logging.getLogger("vtube.tracker")

HOST = "127.0.0.1"


class Connection:
    """One connected client: a sender thread and a receiver loop."""

    def __init__(self, sock: socket.socket) -> None:
        self._sock = sock
        self._condition = threading.Condition()
        self._latest: dict[PacketType, bytes] = {}
        self._control: deque[bytes] = deque()
        self._closed = False
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        threading.Thread(target=self._send_loop, name="sender", daemon=True).start()

    def publish(self, ptype: PacketType, packet: bytes) -> None:
        with self._condition:
            self._latest[ptype] = packet
            self._condition.notify()

    def control(self, message: dict[str, Any]) -> None:
        with self._condition:
            self._control.append(pack_control(message))
            self._condition.notify()

    def close(self) -> None:
        with self._condition:
            self._closed = True
            self._condition.notify()
        try:
            self._sock.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        self._sock.close()

    def receive(self, on_control: Callable[[dict[str, Any]], None]) -> None:
        """Handle incoming packets until the client leaves."""
        stream = self._sock.makefile("rb")

        def read_exactly(size: int) -> bytes:
            data = stream.read(size)
            if len(data) < size:
                raise ConnectionError("closed by the client")
            return data

        while True:
            header, payload = read_packet(read_exactly)
            if header.type is PacketType.CONTROL:
                on_control(unpack_control(payload))

    def _send_loop(self) -> None:
        try:
            while True:
                with self._condition:
                    self._condition.wait_for(lambda: self._closed or self._control or self._latest)
                    if self._closed:
                        return
                    packets = [*self._control, *self._latest.values()]
                    self._control.clear()
                    self._latest.clear()
                for packet in packets:
                    if (header := unpack_header(packet)).type is PacketType.VIDEO:
                        self._sock.sendall(pack_sent(header.frame_id))
                    self._sock.sendall(packet)
        except OSError:
            self.close()


class Server:
    """Serves one client at a time."""

    def __init__(
        self,
        port: int,
        on_control: Callable[[Connection, dict[str, Any]], None],
        on_disconnect: Callable[[], None],
    ) -> None:
        self._on_control = on_control
        self._on_disconnect = on_disconnect
        self._listener = socket.create_server((HOST, port))
        self.port = int(self._listener.getsockname()[1])
        self.connection: Connection | None = None

    def serve_forever(self) -> None:
        log.info("listening on %s:%d", HOST, self.port)
        while True:
            try:
                sock, _ = self._listener.accept()
            except OSError:
                return
            connection = Connection(sock)
            # The greeting lets the client check the protocol version at once.
            connection.control({"type": "hello", "role": "tracker"})
            log.info("client connected")
            self.connection = connection
            try:
                connection.receive(partial(self._on_control, connection))
            except ProtocolError as error:
                log.error("closing the connection: %s", error)
            except (OSError, ValueError) as error:
                log.info("client disconnected: %s", error)
            finally:
                self.connection = None
                connection.close()
                self._on_disconnect()

    def publish(self, ptype: PacketType, packet: bytes) -> None:
        if connection := self.connection:
            connection.publish(ptype, packet)

    def control(self, message: dict[str, Any]) -> None:
        if connection := self.connection:
            connection.control(message)

    def close(self) -> None:
        self._listener.close()
        if connection := self.connection:
            connection.close()
