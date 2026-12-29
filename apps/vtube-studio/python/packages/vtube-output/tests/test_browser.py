import http.client
import socket
import threading
import time
from collections.abc import Iterator

import numpy as np
import pytest
from vtube_output import browser
from vtube_output.browser import BrowserSource
from vtube_output.output import Output, placeholder
from vtube_output.sinks import Frame, Mode, OutputError
from vtube_protocol import (
    PacketType,
    now_us,
    pack_control,
    pack_image,
    pack_sent,
    read_packet,
    unpack_control,
)

MODE = Mode(4, 2, 30, is_transparent=True)


def picture(value: int) -> Frame:
    return np.full(MODE.shape, value, np.uint8)


class Page:
    """What the script of the page does, on one connection."""

    def __init__(self, source: BrowserSource) -> None:
        port = int(source.name.rstrip("/").rsplit(":", 1)[1])
        self.connection = http.client.HTTPConnection("127.0.0.1", port, timeout=5)

    def get(self, path: str, **headers: str) -> tuple[http.client.HTTPResponse, bytes]:
        self.connection.request("GET", path, headers=headers)
        answer = self.connection.getresponse()
        return answer, answer.read()


@pytest.fixture
def source() -> Iterator[BrowserSource]:
    source = BrowserSource(MODE, 0)
    yield source
    source.close()


def test_page_gets_frames_with_alpha(source: BrowserSource) -> None:
    page = Page(source)
    answer, body = page.get("/")
    assert answer.status == 200
    assert b"premultipliedAlpha: true" in body
    page.get("/frame?after=0")  # the page is here now
    frame = np.arange(32, dtype=np.uint8).reshape(MODE.shape)
    source.send(frame)
    answer, body = page.get("/frame?after=0")
    assert answer.getheader("X-Frame-Size") == "4x2"
    assert body == frame.tobytes()


def test_page_waits_for_a_new_frame_and_skips_old_ones(source: BrowserSource) -> None:
    page = Page(source)
    page.get("/frame?after=0")
    source.send(picture(1))
    number = page.get("/frame?after=0")[0].getheader("X-Frame-Number")
    timer = threading.Timer(0.2, lambda: source.send(picture(2)))
    timer.start()
    started = time.perf_counter()
    answer, body = page.get(f"/frame?after={number}")
    assert time.perf_counter() - started > 0.1
    assert body[0] == 2
    timer.join()
    source.send(picture(3))
    source.send(picture(4))
    assert page.get(f"/frame?after={answer.getheader('X-Frame-Number')}")[1][0] == 4


def test_new_page_does_not_flash_an_old_picture(
    source: BrowserSource, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(browser, "WATCHED_S", 0.2)
    assert not source.is_watched
    page = Page(source)
    page.get("/frame?after=0")
    assert source.is_watched
    old = picture(1)
    source.send(old)
    time.sleep(0.3)
    assert not source.is_watched
    source.send(old)
    assert page.get("/frame?after=0")[0].status == 204


def test_other_sites_cannot_read_the_picture(source: BrowserSource) -> None:
    page = Page(source)
    assert page.get("/", Host="evil.example")[0].status == 403
    answer, _ = page.get("/")
    assert answer.getheader("Access-Control-Allow-Origin") is None
    assert answer.getheader("Cross-Origin-Resource-Policy") == "same-origin"
    assert page.get("/other")[0].status == 404
    assert page.get("/frame?after=x")[0].status == 400


def test_port_is_free_after_closing_and_a_busy_one_is_reported() -> None:
    first = BrowserSource(MODE, 0)
    port = int(first.name.rstrip("/").rsplit(":", 1)[1])
    Page(first).get("/")
    with pytest.raises(OutputError, match=f"port {port}"):
        BrowserSource(MODE, port)
    idle = Page(first)
    idle.get("/")  # its connection stays open
    started = time.perf_counter()
    first.close()
    assert time.perf_counter() - started < 1
    second = BrowserSource(MODE, port)
    assert Page(second).get("/")[0].status == 200
    second.close()


def test_transparent_output_from_godot_to_the_page() -> None:
    sources: list[BrowserSource] = []

    def create(mode: Mode) -> BrowserSource:
        sources.append(BrowserSource(mode, 0))
        return sources[-1]

    output = Output(0, create)
    thread = threading.Thread(target=output.run)
    thread.start()
    with socket.create_connection(("127.0.0.1", output.port), timeout=5) as client:
        stream = client.makefile("rb")

        def expect(kind: str) -> dict[str, object]:
            while True:
                message = unpack_control(read_packet(stream.read)[1])
                if message["type"] == kind:
                    return message

        size = {"width": 4, "height": 2, "fps": 30}
        client.sendall(pack_control({"type": "open", "output": "b", "transparent": True, **size}))
        assert str(expect("ack")["device"]).startswith("http://127.0.0.1:")
        assert expect("watched")["watched"] is False
        page = Page(sources[0])
        page.get("/frame?after=0")
        assert expect("watched")["watched"] is True
        half = bytes([10, 20, 30, 128]) * 8
        client.sendall(
            pack_sent(1, outputs=["b"]) + pack_image(PacketType.VIDEO, 1, now_us(), 4, 2, half)
        )
        deadline = time.monotonic() + 3
        body = b""
        while body != half and time.monotonic() < deadline:
            body = page.get("/frame?after=0")[1]
        assert body == half
    output.stop()
    thread.join(timeout=5)
    assert not thread.is_alive()


def test_placeholder_is_empty() -> None:
    assert not placeholder(MODE).any()


def test_transparent_must_be_a_flag() -> None:
    with pytest.raises(ValueError, match="transparent"):
        Mode.from_control({"width": 4, "height": 2, "fps": 30, "transparent": 1})
