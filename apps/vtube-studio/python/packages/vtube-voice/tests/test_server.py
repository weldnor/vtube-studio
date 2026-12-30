import socket
import threading
from pathlib import Path
from typing import Any

import numpy as np
from vtube_protocol import (
    PacketType,
    pack_audio,
    pack_control,
    read_packet,
    unpack_audio,
    unpack_control,
)
from vtube_voice.resample import Samples
from vtube_voice.server import Server


class FakeEngine:
    """Gives the sound back at once."""

    def __init__(self, tell: Any, give: Any) -> None:
        self.give = give
        self.calls: list[tuple[object, ...]] = []
        self.is_closed = threading.Event()

    def configure(self, model: object, sample: object) -> None:
        if model == "wrong":
            raise ValueError("unknown model 'wrong'")
        self.calls.append(("configure", model, sample))

    def set_strength(self, value: object) -> None:
        self.calls.append(("strength", value))

    def agree(self, model: object) -> None:
        self.calls.append(("agree", model))

    def retry(self) -> None:
        self.calls.append(("retry",))

    def try_phrase(self, file: str, result: str) -> None:
        self.calls.append(("try", file, result))

    def write(self, samples: Samples) -> None:
        self.give(samples)

    def close(self) -> None:
        self.is_closed.set()


def test_a_connection() -> None:
    engines: list[FakeEngine] = []

    def make(tell: Any, give: Any) -> Any:
        engines.append(FakeEngine(tell, give))
        return engines[-1]

    server = Server(0, make)
    assert server._listener.getsockname()[0] == "127.0.0.1"
    thread = threading.Thread(target=server.run)
    thread.start()
    try:
        for _ in range(2):  # a client may come again
            with (
                socket.create_connection(("127.0.0.1", server.port), timeout=5) as client,
                client.makefile("rb") as stream,
            ):

                def control(stream: Any = stream) -> dict[str, Any]:
                    return unpack_control(read_packet(stream.read)[1])

                assert control() == {"type": "hello", "role": "voice"}
                client.sendall(pack_control({"type": "configure", "model": "wrong", "sample": ""}))
                assert control() == {"type": "error", "message": "unknown model 'wrong'"}
                for message in (
                    {"type": "configure", "model": "auto", "sample": "a.wav"},
                    {"type": "strength", "value": 0.7},
                    {"type": "download", "model": "openvoice"},
                    {"type": "retry"},
                    {"type": "try", "file": "a", "result": "b"},
                ):
                    client.sendall(pack_control(message))
                sound = np.arange(12_000, dtype=np.float32)
                client.sendall(pack_audio(0, 0, np.repeat(sound[:, None], 2, axis=1)))
                got: list[Samples] = []
                sequences = []
                while sum(map(len, got)) < len(sound):
                    header, payload = read_packet(stream.read)
                    assert header.type is PacketType.AUDIO
                    sequences.append(header.frame_id)
                    got.append(unpack_audio(header, payload)[:, 0])
                assert np.array_equal(np.concatenate(got), sound)
                assert sequences == list(range(len(sequences)))
            assert engines[-1].is_closed.wait(5)
        assert engines[0].calls == [
            ("configure", "auto", "a.wav"),
            ("strength", 0.7),
            ("agree", "openvoice"),
            ("retry",),
            ("try", "a", "b"),
        ]
    finally:
        server.close()
        thread.join(timeout=5)
    assert not thread.is_alive()


def test_the_role_of_noise_removal() -> None:
    class FakeNoiseEngine(FakeEngine):
        def configure(self) -> None:  # type: ignore[override]
            self.calls.append(("configure",))

        def set_amount(self, value: object) -> None:
            self.calls.append(("amount", value))

    engines: list[FakeNoiseEngine] = []

    def make(tell: Any, give: Any) -> Any:
        engines.append(FakeNoiseEngine(tell, give))
        return engines[-1]

    server = Server(0, make, "noise")
    thread = threading.Thread(target=server.run)
    thread.start()
    try:
        with (
            socket.create_connection(("127.0.0.1", server.port), timeout=5) as client,
            client.makefile("rb") as stream,
        ):
            hello = unpack_control(read_packet(stream.read)[1])
            assert hello == {"type": "hello", "role": "noise"}
            for message in (
                {"type": "amount", "value": 0.7},
                {"type": "configure"},
                {"type": "download", "model": "dpdfnet"},
                {"type": "retry"},
                {"type": "strength", "value": 0.1},  # not for this role
            ):
                client.sendall(pack_control(message))
        assert engines[0].is_closed.wait(5)
        assert engines[0].calls == [
            ("amount", 0.7),
            ("configure",),
            ("agree", "dpdfnet"),
            ("retry",),
        ]
    finally:
        server.close()
        thread.join(timeout=5)


def test_the_package_does_not_import_the_runtime() -> None:
    source = Path(__file__).parents[1] / "src" / "vtube_voice"
    for path in source.glob("*.py"):
        assert "\nimport onnxruntime" not in path.read_text(encoding="utf-8")
