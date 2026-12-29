"""Key combinations: their names, as Godot writes them, and which of them are pressed."""

from __future__ import annotations

from collections.abc import Callable, Iterable

MODIFIERS = ("Ctrl", "Alt", "Shift", "Cmd")
FUNCTION_KEYS = tuple(f"F{i}" for i in range(1, 25))
NAMED_KEYS = (
    "Space",
    "Home",
    "End",
    "Insert",
    "PageUp",
    "PageDown",
    "Left",
    "Right",
    "Up",
    "Down",
)
LETTERS_AND_DIGITS = tuple("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
KEYS = frozenset((*LETTERS_AND_DIGITS, *FUNCTION_KEYS, *NAMED_KEYS))

Combination = tuple[frozenset[str], str]


def parse(text: str) -> Combination:
    """Raises ValueError with a readable text."""
    *modifiers, key = text.split("+")
    if key not in KEYS or len(set(modifiers)) < len(modifiers) or set(modifiers) - set(MODIFIERS):
        raise ValueError(f"'{text}' cannot be a global hotkey")
    # Otherwise the event would start while the user types.
    if not {"Ctrl", "Alt", "Cmd"} & set(modifiers) and key not in FUNCTION_KEYS:
        raise ValueError(f"'{text}' needs Ctrl, Alt or Cmd to be a global hotkey")
    return frozenset(modifiers), key


class Matcher:
    """Turns single keys into presses and releases of the wanted combinations, forgets the rest."""

    def __init__(self, report: Callable[[str, bool], None]) -> None:
        self._report = report
        self._wanted: dict[Combination, str] = {}
        self._modifiers: set[str] = set()
        self._active: set[Combination] = set()

    def set_wanted(self, texts: Iterable[str]) -> None:
        wanted = {parse(text): text for text in texts}
        for combination in self._active - wanted.keys():
            self._release(combination)
        self._wanted = wanted

    def on_key(self, name: str, pressed: bool) -> None:
        if name in MODIFIERS:
            if pressed:
                self._modifiers.add(name)
                return
            self._modifiers.discard(name)
        elif pressed:
            combination = (frozenset(self._modifiers), name)
            # The system repeats a key that is held.
            if combination in self._wanted and combination not in self._active:
                self._active.add(combination)
                self._report(self._wanted[combination], True)
            return
        for combination in [c for c in self._active if name == c[1] or name in c[0]]:
            self._release(combination)

    def _release(self, combination: Combination) -> None:
        self._active.discard(combination)
        self._report(self._wanted[combination], False)
