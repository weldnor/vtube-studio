"""The keyboard of the whole system through pynput."""

from __future__ import annotations

import os
import sys
from collections.abc import Callable, Mapping
from typing import Any

from .keys import FUNCTION_KEYS, LETTERS_AND_DIGITS

MACOS_HELP = (
    "macOS does not allow global hotkeys yet. Open System Settings > Privacy & Security >"
    " Accessibility, and also Input Monitoring, turn on the program that started vtube-studio"
    " (for example Terminal), and start vtube-studio again."
)
WAYLAND_HELP = (
    "Global hotkeys do not work under Wayland. Log in with an X11 session, or use the keys while"
    " the window of vtube-studio is active."
)

_SPECIAL = {
    "ctrl": "Ctrl", "ctrl_l": "Ctrl", "ctrl_r": "Ctrl",
    "alt": "Alt", "alt_l": "Alt", "alt_r": "Alt", "alt_gr": "Alt",
    "shift": "Shift", "shift_l": "Shift", "shift_r": "Shift",
    "cmd": "Cmd", "cmd_l": "Cmd", "cmd_r": "Cmd",
    "space": "Space", "home": "Home", "end": "End", "insert": "Insert",
    "page_up": "PageUp", "page_down": "PageDown",
    "left": "Left", "right": "Right", "up": "Up", "down": "Down",
    **{name.lower(): name for name in FUNCTION_KEYS},
}  # fmt: skip
# Virtual key codes of macOS are places on the keyboard, whatever the layout is.
_MACOS = dict(
    zip(
        (0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6)
        + (29, 18, 19, 20, 21, 23, 22, 26, 28, 25),
        LETTERS_AND_DIGITS,
        strict=True,
    )
)  # fmt: skip
# X11 gives the character of the layout. When it is not a Latin one, the key is found by its
# place: key codes of X11 are places on the keyboard, whatever the layout is.
_X11 = dict(
    zip(
        (*range(10, 20), *range(24, 34), *range(38, 47), *range(52, 59)),
        "1234567890QWERTYUIOPASDFGHJKLZXCVBNM",
        strict=True,
    )
)
_X11_SHIFTED = dict(zip("!@#$%^&*()", "1234567890", strict=True))


class HotkeyError(RuntimeError):
    """The system does not let the application listen; the text is shown to the user."""


def find_problem(platform: str, environment: Mapping[str, str]) -> str | None:
    if platform.startswith("linux"):
        if environment.get("XDG_SESSION_TYPE") == "wayland" or environment.get("WAYLAND_DISPLAY"):
            return WAYLAND_HELP
        if not environment.get("DISPLAY"):
            return "Global hotkeys need an X11 session."
    return None


def key_name(key: Any, platform: str = sys.platform) -> str | None:
    """The name of a pynput key, or None when it can never be a hotkey."""
    if special := getattr(key, "name", None):
        return _SPECIAL.get(special)
    code = getattr(key, "vk", None)
    if platform == "win32":
        # The same as ASCII, whatever the layout is.
        name = chr(code) if code is not None and code < 128 else ""
    elif platform == "darwin":
        name = _MACOS.get(code, "") if code is not None else ""
    else:
        char = getattr(key, "char", None) or ""
        if char.isascii() and char:
            name = _X11_SHIFTED.get(char, char.upper())
        else:
            name = _X11.get(getattr(key, "x11_code", None), "")
    return name if name in LETTERS_AND_DIGITS else None


def _with_x11_codes(listener: Any) -> Any:
    """The X11 listener of pynput that also tells the place of a key, as `x11_code`."""

    class Listener(listener):  # type: ignore[misc]
        def _event_to_key(self, display: Any, event: Any) -> Any:
            key = super()._event_to_key(display, event)
            # Special keys are shared objects and have a name, they do not need the code.
            if getattr(key, "name", None) is None:
                key.x11_code = event.detail
            return key

    return Listener


def listen(on_key: Callable[[str, bool], None]) -> Callable[[], None]:
    """Reports the names of keys until the result is called. Raises HotkeyError."""
    if problem := find_problem(sys.platform, os.environ):
        raise HotkeyError(problem)
    try:
        from pynput import keyboard
    except ImportError as error:
        raise HotkeyError(f"Global hotkeys do not work here: {error}") from error

    def handle(key: Any, pressed: bool) -> None:
        if name := key_name(key):
            on_key(name, pressed)

    listener_type: Any = keyboard.Listener
    if sys.platform.startswith("linux"):
        listener_type = _with_x11_codes(listener_type)
    listener = listener_type(
        on_press=lambda key: handle(key, True), on_release=lambda key: handle(key, False)
    )
    listener.start()
    listener.wait()
    if sys.platform == "darwin" and not listener.IS_TRUSTED:
        listener.stop()
        raise HotkeyError(MACOS_HELP)
    return listener.stop  # type: ignore[no-any-return]
