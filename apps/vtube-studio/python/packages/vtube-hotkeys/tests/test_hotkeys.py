import logging
import socket
import threading
from collections.abc import Callable, Iterator
from types import SimpleNamespace
from typing import Any

import pytest
from vtube_hotkeys.keys import Matcher, parse
from vtube_hotkeys.listener import MACOS_HELP, HotkeyError, find_problem, key_name
from vtube_hotkeys.server import Hotkeys
from vtube_protocol import pack_control, read_packet, unpack_control


class Keyboard:
    """Stands for the keyboard of the system."""

    def __init__(self) -> None:
        self.on_key: Callable[[str, bool], None] | None = None
        self.error = ""
        self.stopped = threading.Event()

    def listen(self, on_key: Callable[[str, bool], None]) -> Callable[[], None]:
        if self.error:
            raise HotkeyError(self.error)
        self.on_key = on_key
        self.stopped.clear()
        return self.stopped.set

    def type(self, *names: str) -> None:
        assert self.on_key
        for name in names:
            self.on_key(name, True)
        for name in reversed(names):
            self.on_key(name, False)


class Client:
    def __init__(self, port: int) -> None:
        self.sock = socket.create_connection(("127.0.0.1", port), timeout=5)
        self.stream = self.sock.makefile("rb")

    def ask(self, keys: object) -> dict[str, Any]:
        self.sock.sendall(pack_control({"type": "configure", "keys": keys}))
        return self.read()

    def read(self) -> dict[str, Any]:
        return unpack_control(read_packet(self.stream.read)[1])

    def close(self) -> None:
        self.stream.close()
        self.sock.close()


@pytest.fixture
def keyboard() -> Keyboard:
    return Keyboard()


@pytest.fixture
def client(keyboard: Keyboard) -> Iterator[Client]:
    hotkeys = Hotkeys(0, keyboard.listen)
    thread = threading.Thread(target=hotkeys.run)
    thread.start()
    result = Client(hotkeys.port)
    assert result.read() == {"type": "hello", "role": "hotkeys"}
    yield result
    result.close()
    hotkeys.close()
    thread.join(timeout=5)
    assert not thread.is_alive()


def test_only_the_wanted_combinations_are_told(
    keyboard: Keyboard, client: Client, caplog: pytest.LogCaptureFixture
) -> None:
    with caplog.at_level(logging.DEBUG):
        assert client.ask(["Ctrl+Alt+1", "F9"]) == {"type": "ack", "of": "configure"}
        for name in "SECRET":
            keyboard.type(name)
        keyboard.type("Ctrl", "1")
        keyboard.type("Ctrl", "Alt", "Shift", "1")
        keyboard.type("Ctrl", "Alt", "1")
        assert client.read() == {"type": "key", "key": "Ctrl+Alt+1", "pressed": True}
        assert client.read() == {"type": "key", "key": "Ctrl+Alt+1", "pressed": False}
        keyboard.type("F9")
        assert client.read() == {"type": "key", "key": "F9", "pressed": True}
    assert caplog.text == ""


def test_the_keyboard_is_heard_only_when_it_is_needed(keyboard: Keyboard, client: Client) -> None:
    assert client.ask([])["type"] == "ack"
    assert keyboard.on_key is None
    client.ask(["F9"])
    assert keyboard.on_key is not None
    client.ask([])
    assert keyboard.stopped.is_set()
    client.ask(["F9"])
    assert not keyboard.stopped.is_set()
    client.close()
    assert keyboard.stopped.wait(5)


def test_a_refusal_of_the_system_is_told(keyboard: Keyboard, client: Client) -> None:
    keyboard.error = MACOS_HELP
    assert client.ask(["F9"]) == {"type": "error", "message": MACOS_HELP}
    keyboard.error = ""
    assert client.ask(["F9"])["type"] == "ack"


@pytest.mark.parametrize("keys", [["A"], ["Shift+A"], ["Ctrl+Nothing"], "F9", [1]])
def test_wrong_keys_are_refused(client: Client, keys: object) -> None:
    assert client.ask(keys)["type"] == "error"


def test_a_held_key_is_one_press() -> None:
    told: list[tuple[str, bool]] = []
    matcher = Matcher(lambda key, pressed: told.append((key, pressed)))
    matcher.set_wanted(["Ctrl+A"])
    for name in ("Ctrl", "A", "A", "A"):
        matcher.on_key(name, True)
    assert told == [("Ctrl+A", True)]
    matcher.on_key("Ctrl", False)  # the combination ends with any of its keys
    matcher.on_key("A", False)
    assert told == [("Ctrl+A", True), ("Ctrl+A", False)]


def test_parse() -> None:
    assert parse("Ctrl+Alt+1") == ({"Ctrl", "Alt"}, "1")
    assert parse("F5") == (frozenset(), "F5")


@pytest.mark.parametrize(
    ("platform", "key", "expected"),
    [
        ("win32", {"vk": 0x51, "char": "\u03c2"}, "Q"),  # another layout
        ("win32", {"vk": 0x31, "char": None}, "1"),
        ("win32", {"vk": 0xBA, "char": ";"}, None),
        ("darwin", {"vk": 12, "char": "\u03c2"}, "Q"),
        ("darwin", {"vk": 29, "char": "0"}, "0"),
        ("linux", {"vk": 1, "char": "\u03c2", "x11_code": 24}, "Q"),
        ("linux", {"vk": 1, "char": "a", "x11_code": 24}, "A"),  # AZERTY
        ("linux", {"vk": 1, "char": "!"}, "1"),
        ("linux", {"name": "ctrl_l"}, "Ctrl"),
        ("linux", {"name": "f12"}, "F12"),
        ("linux", {"name": "caps_lock"}, None),
    ],
)
def test_key_names(platform: str, key: dict[str, Any], expected: str | None) -> None:
    assert key_name(SimpleNamespace(**key), platform) == expected


def test_wayland_is_explained() -> None:
    assert "Wayland" in str(find_problem("linux", {"XDG_SESSION_TYPE": "wayland", "DISPLAY": ":0"}))
    assert "X11" in str(find_problem("linux", {}))
    assert find_problem("linux", {"DISPLAY": ":0"}) is None
    assert find_problem("win32", {}) is None
