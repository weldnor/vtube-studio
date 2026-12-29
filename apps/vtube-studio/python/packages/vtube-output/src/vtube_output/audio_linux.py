"""A microphone of our own on Linux, without a driver.

The sound is played into a sink that nobody hears, and a source shows it as a microphone. PipeWire has
`pw-loopback` for this, PulseAudio (and PipeWire that works as PulseAudio) has modules.

The players are the tools of the same packages and not PortAudio: it cannot play into a PipeWire device
by its name, and its library would be one more thing to install.
"""

from __future__ import annotations

import logging
import os
import re
import shutil
import subprocess
import threading
import time
from collections.abc import Callable
from pathlib import Path

from .audio_buffer import BLOCK, CHANNELS, RATE
from .audio_device import INSTALLATION, Pull, to_bytes
from .sinks import OutputError

log = logging.getLogger("vtube.output")

TITLE = "vtube-studio microphone"
# The same at every start, so that a browser remembers the choice of the user.
SOURCE = "vtube-studio-microphone"
SINK = (
    "vtube-studio-voice"  # and the id of our process: it tells whether the device is still in use
)
LATENCY_MS = 20
PIPE_BYTES = 4096  # the smallest pipe, a longer one only adds latency
START_S = 3.0

INSTRUCTIONS = f"""The virtual microphone needs the tools of PipeWire or PulseAudio. To set it up:
  1. Install them, for example: sudo apt install pipewire-bin pulseaudio-utils
     (Fedora: pipewire-utils pulseaudio-utils, Arch: pipewire libpulse).
  2. Check that sound works: "pactl info" must show a server.
  3. Turn on "Virtual microphone" again.
See {INSTALLATION}"""


def environment() -> dict[str, str]:
    """The single-file build puts its own libraries first, the programs of the system need theirs."""
    result = dict(os.environ)
    original = result.pop("LD_LIBRARY_PATH_ORIG", None)
    if original is not None:
        result["LD_LIBRARY_PATH"] = original
    elif "_MEIPASS2" in result or "_PYI_ARCHIVE_FILE" in result:
        result.pop("LD_LIBRARY_PATH", None)
    return result


def run(*command: str) -> str:
    """The output of a tool. Raises OSError or SubprocessError."""
    return subprocess.run(
        command, capture_output=True, text=True, timeout=5, check=True, env=environment()
    ).stdout


def spawn(command: list[str], has_input: bool) -> subprocess.Popen[bytes]:
    if shutil.which("setpriv"):  # the device must not outlive a killed vtube-output
        command = ["setpriv", "--pdeathsig", "TERM", *command]
    return subprocess.Popen(
        command,
        stdin=subprocess.PIPE if has_input else subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        env=environment(),
        bufsize=0,
    )


def end(process: subprocess.Popen[bytes] | None) -> None:
    if process is None:
        return
    if process.stdin:
        try:
            process.stdin.close()
        except OSError:
            pass
    process.terminate()
    try:
        process.wait(timeout=2)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait()


class PipeWire:
    """The device lives as long as its `pw-loopback`."""

    def __init__(self, sink: str) -> None:
        self._sink = sink
        self._loopback: subprocess.Popen[bytes] | None = None

    @staticmethod
    def is_available() -> bool:
        if not all(shutil.which(tool) for tool in ("pw-loopback", "pw-cat", "pw-cli")):
            return False
        try:
            # Older versions cannot read raw sound from a pipe.
            return "--raw" in run("pw-cat", "--help") and bool(run("pw-cli", "ls", "Node"))
        except (OSError, subprocess.SubprocessError):
            return False

    @staticmethod
    def _properties(kind: str, name: str, title: str) -> str:
        return (
            f'{{ media.class = "{kind}" node.name = "{name}" node.description = "{title}"'
            " audio.position = [ FL FR ] }"
        )

    def loopback_command(self) -> list[str]:
        return [
            "pw-loopback",
            f"--channels={CHANNELS}",
            f"--latency={LATENCY_MS}",
            "--capture-props=" + self._properties("Audio/Sink", self._sink, "vtube-studio voice"),
            "--playback-props=" + self._properties("Audio/Source", SOURCE, TITLE),
        ]

    def player_command(self) -> list[str]:
        # Otherwise the voice would go to the speakers when the sink disappears.
        stay = "{ node.dont-fallback = true node.dont-reconnect = true node.dont-move = true }"
        return [
            "pw-cat",
            "--playback",
            "--raw",
            f"--target={self._sink}",
            f"--properties={stay}",
            f"--rate={RATE}",
            f"--channels={CHANNELS}",
            "--format=f32",
            f"--latency={LATENCY_MS}ms",
            "-",
        ]

    def create(self) -> None:
        self._loopback = spawn(self.loopback_command(), has_input=False)
        deadline = time.monotonic() + START_S
        while time.monotonic() < deadline and self._loopback.poll() is None:
            nodes = run("pw-cli", "ls", "Node")
            if f'"{self._sink}"' in nodes and f'"{SOURCE}"' in nodes:
                return
            time.sleep(0.05)
        raise OutputError(f"PipeWire did not create the microphone.\nSee {INSTALLATION}")

    def remove(self) -> None:
        end(self._loopback)
        self._loopback = None


class PulseAudio:
    """The modules stay in the sound server until somebody unloads them."""

    def __init__(self, sink: str) -> None:
        self._sink = sink
        self._modules: list[str] = []

    @staticmethod
    def is_available() -> bool:
        if not all(shutil.which(tool) for tool in ("pactl", "pacat")):
            return False
        try:
            return bool(run("pactl", "info"))
        except (OSError, subprocess.SubprocessError):
            return False

    def module_commands(self) -> list[list[str]]:
        return [
            [
                "module-null-sink",
                f"sink_name={self._sink}",
                f"rate={RATE}",
                f"channels={CHANNELS}",
                "sink_properties=\"device.description='vtube-studio voice'\"",
            ],
            [
                "module-remap-source",
                f"master={self._sink}.monitor",
                f"source_name={SOURCE}",
                f"source_properties=\"device.description='{TITLE}'\"",
            ],
        ]

    def player_command(self) -> list[str]:
        return [
            "pacat",
            "--playback",
            "--raw",
            f"--device={self._sink}",
            f"--rate={RATE}",
            f"--channels={CHANNELS}",
            "--format=float32le",
            f"--latency-msec={LATENCY_MS}",
            f"--client-name={TITLE}",
        ]

    def create(self) -> None:
        for command in self.module_commands():
            self._modules.append(run("pactl", "load-module", *command).strip())

    def remove(self) -> None:
        for module in reversed(self._modules):
            _unload(module)
        self._modules = []


def _unload(module: str) -> None:
    try:
        run("pactl", "unload-module", module)
    except (OSError, subprocess.SubprocessError) as error:
        log.warning("cannot remove the audio module %s: %s", module, error)


def _is_alive(pid: int) -> bool:
    try:
        # Another program may have the id now.
        return b"vtube" in Path(f"/proc/{pid}/cmdline").read_bytes()
    except OSError:
        return False


def stale_modules(listing: str, is_alive: Callable[[int], bool] = _is_alive) -> list[str]:
    """Modules of `pactl list modules short` that a killed vtube-output left, the last one first."""
    result = []
    for line in listing.splitlines():
        owner = re.search(rf"{re.escape(SINK)}-(\d+)", line)
        if owner and not is_alive(int(owner[1])):
            result.append(line.split()[0])
    return result[::-1]


def remove_stale_devices() -> None:
    """The loopback of PipeWire ends with its parent, only the modules can stay."""
    if not shutil.which("pactl"):
        return
    try:
        listing = run("pactl", "list", "modules", "short")
    except (OSError, subprocess.SubprocessError):
        return
    for module in stale_modules(listing):
        log.info("removing the audio module %s of a previous run", module)
        _unload(module)


class LinuxDevice:
    name = TITLE
    latency_s = (LATENCY_MS + PIPE_BYTES * 1000 / (RATE * CHANNELS * 4)) / 1000

    def __init__(self, backend: PipeWire | PulseAudio) -> None:
        self._backend = backend
        self._player: subprocess.Popen[bytes] | None = None
        self._thread: threading.Thread | None = None
        self._is_closing = False
        self.error = ""
        try:
            backend.create()
        except (OSError, subprocess.SubprocessError) as error:
            backend.remove()
            details = getattr(error, "stderr", None) or error
            raise OutputError(
                f"Cannot create the microphone: {str(details).strip()}\nSee {INSTALLATION}"
            ) from error
        except OutputError:
            backend.remove()
            raise

    def start(self, pull: Pull) -> None:
        self._player = spawn(self._backend.player_command(), has_input=True)
        assert self._player.stdin
        self._shrink_pipe(self._player.stdin.fileno())
        self._thread = threading.Thread(
            target=self._play, args=(self._player, pull), name="audio-player", daemon=True
        )
        self._thread.start()

    @staticmethod
    def _shrink_pipe(descriptor: int) -> None:
        import fcntl

        set_pipe_size = getattr(fcntl, "F_SETPIPE_SZ", None)
        if set_pipe_size is not None:
            getattr(fcntl, "fcntl")(descriptor, set_pipe_size, PIPE_BYTES)  # noqa: B009

    def _play(self, player: subprocess.Popen[bytes], pull: Pull) -> None:
        """The player takes the sound at the speed of the device, so writing sets the pace."""
        assert player.stdin
        try:
            while not self._is_closing:
                data = memoryview(to_bytes(pull(BLOCK)))
                while data:
                    data = data[player.stdin.write(data) or 0 :]
        except (OSError, ValueError):
            if not self._is_closing:
                self.error = "The sound server closed the microphone."

    def close(self) -> None:
        self._is_closing = True
        # First the player: without the sink it could go on to the speakers.
        end(self._player)
        if self._thread:
            self._thread.join(timeout=2)
        self._backend.remove()


def open_linux_device() -> LinuxDevice:
    remove_stale_devices()
    sink = f"{SINK}-{os.getpid()}"
    for backend in (PipeWire, PulseAudio):
        if backend.is_available():
            return LinuxDevice(backend(sink))
    raise OutputError(INSTRUCTIONS)
