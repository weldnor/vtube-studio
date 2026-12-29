"""Virtual audio devices that other applications hear as a microphone."""

from __future__ import annotations

import logging
import sys
from collections.abc import Callable, Iterable
from typing import Any, NamedTuple, Protocol

import numpy as np

from .audio_buffer import BLOCK, CHANNELS, RATE, Samples
from .sinks import OutputError

log = logging.getLogger("vtube.output")

INSTALLATION = "https://github.com/weldnor/vtube-studio/blob/main/docs/installation.md"
Pull = Callable[[int], Samples]
"""Gives the next frames to the device. Called from its thread."""

# (what the sound is written to, what the user chooses in the other application). The names are cut in
# some sound systems of Windows, so they are compared by their beginnings.
VB_CABLES = (
    ("CABLE Input", "CABLE Output"),
    ("CABLE In 16", "CABLE Output"),
    ("CABLE-A Input", "CABLE-A Output"),
    ("CABLE-B Input", "CABLE-B Output"),
    ("CABLE-C Input", "CABLE-C Output"),
    ("CABLE-D Input", "CABLE-D Output"),
    ("Hi-Fi Cable Input", "Hi-Fi Cable Output"),
)
BLACKHOLES = (("BlackHole 2ch", "BlackHole 2ch"), ("BlackHole", "BlackHole"))
CABLES = {"win32": VB_CABLES, "darwin": BLACKHOLES}
# The first has the smallest delay. WDM-KS takes the device away from everybody else.
WINDOWS_APIS = ("Windows WASAPI", "Windows DirectSound", "MME")

INSTRUCTIONS = {
    "win32": f"""VB-CABLE is not found. The virtual microphone needs it:
  1. Install VB-CABLE from https://vb-audio.com/Cable/ and restart the computer.
  2. Turn on "Virtual microphone" again.
  3. Choose the microphone "CABLE Output" in Zoom.
See {INSTALLATION}""",
    "darwin": f"""BlackHole 2ch is not found. The virtual microphone needs it:
  1. Install BlackHole 2ch from https://existential.audio/blackhole/ or with
     brew install blackhole-2ch, and restart the computer.
  2. Turn on "Virtual microphone" again.
  3. Choose the microphone "BlackHole 2ch" in Zoom.
See {INSTALLATION}""",
}


class AudioDevice(Protocol):
    name: str
    """What the user chooses as the microphone."""

    @property
    def latency_s(self) -> float:
        """From the call of `pull` until the other application can hear the sound."""
        ...

    @property
    def error(self) -> str:
        """Why the device does not play any more, or an empty text."""
        ...

    def start(self, pull: Pull) -> None: ...

    def close(self) -> None: ...


class Found(NamedTuple):
    number: int
    name: str
    api: str
    microphone: str


def find_cable(
    devices: Iterable[dict[str, Any]], apis: list[str], platform: str, wanted: str = ""
) -> Found | None:
    """The cable in the lists of PortAudio. `wanted` is a part of the name of another one."""
    cables = ((wanted, wanted),) if wanted else CABLES.get(platform, ())
    playing = [
        (index, str(device["name"]), apis[device["hostapi"]])
        for index, device in enumerate(devices)
        if device["max_output_channels"] >= CHANNELS
    ]
    for start, microphone in cables:
        found = []
        for index, name, api in playing:
            if platform == "win32" and api not in WINDOWS_APIS:
                continue
            is_it = start.lower() in name.lower() if wanted else name.startswith(start)
            if is_it:
                found.append(Found(index, name, api, name if wanted else microphone))
        if found:
            if platform == "win32":
                found.sort(key=lambda item: WINDOWS_APIS.index(item.api))
            return found[0]
    return None


class CableDevice:
    """A cable that the user installed: what is played into it comes out as a microphone."""

    def __init__(self, wanted: str = "", platform: str = sys.platform) -> None:
        try:
            import sounddevice
        except (ImportError, OSError) as error:
            raise OutputError(
                f"PortAudio does not work here: {error}\nSee {INSTALLATION}"
            ) from error
        self._sd = sounddevice
        # PortAudio lists the devices once, and the user may have installed the cable just now.
        sounddevice._terminate()
        sounddevice._initialize()
        apis = [str(api["name"]) for api in sounddevice.query_hostapis()]
        found = find_cable(sounddevice.query_devices(), apis, platform, wanted)
        if found is None:
            if wanted:
                raise OutputError(f"There is no audio device '{wanted}'.\nSee {INSTALLATION}")
            raise OutputError(INSTRUCTIONS.get(platform, "There is no virtual audio device."))
        log.info("sound goes to '%s' (%s)", found.name, found.api)
        self.name = found.microphone
        self._found = found
        self._stream: Any = None
        self._is_closing = False
        self._error = ""

    @property
    def latency_s(self) -> float:
        return float(self._stream.latency) if self._stream else 0.0

    @property
    def error(self) -> str:
        return self._error

    def start(self, pull: Pull) -> None:
        def play(out: Samples, frames: int, _time: Any, status: Any) -> None:
            if status:
                log.debug("virtual microphone: %s", status)
            out[:] = pull(frames)

        def finished() -> None:
            if not self._is_closing:
                self._error = f"The audio device '{self._found.name}' was disconnected."

        extra = None
        if self._found.api == "Windows WASAPI":  # the cable may work at another rate
            extra = self._sd.WasapiSettings(auto_convert=True)
        try:
            self._stream = self._sd.OutputStream(
                samplerate=RATE,
                blocksize=BLOCK,
                device=self._found.number,
                channels=CHANNELS,
                dtype="float32",
                latency="low",
                extra_settings=extra,
                callback=play,
                finished_callback=finished,
            )
            self._stream.start()
        except self._sd.PortAudioError as error:
            self.close()
            raise OutputError(
                f"Cannot play into '{self._found.name}': {error}. Check that no application uses it "
                f"in the exclusive mode.\nSee {INSTALLATION}"
            ) from error

    def close(self) -> None:
        self._is_closing = True
        if self._stream:
            self._stream.close()


class NullAudioDevice:
    """Takes the sound without a virtual device, at the speed of a real one."""

    name = "none (dry run)"
    latency_s = 0.0
    error = ""

    def __init__(self) -> None:
        import threading

        self._stopped = threading.Event()
        self._thread: threading.Thread | None = None

    def start(self, pull: Pull) -> None:
        import threading
        import time

        def run() -> None:
            planned = time.perf_counter()
            while not self._stopped.wait(max(0.0, planned - time.perf_counter())):
                pull(BLOCK)
                # After a stall continue from now, as a device does.
                planned = max(planned + BLOCK / RATE, time.perf_counter() - 0.1)

        self._thread = threading.Thread(target=run, name="null-audio", daemon=True)
        self._thread.start()

    def close(self) -> None:
        self._stopped.set()
        if self._thread:
            self._thread.join(timeout=2)


def open_audio_device(wanted: str = "") -> AudioDevice:
    if sys.platform == "linux":
        from .audio_linux import open_linux_device

        return open_linux_device()
    return CableDevice(wanted)


def to_bytes(samples: Samples) -> bytes:
    return samples.astype(np.float32, copy=False).tobytes()
