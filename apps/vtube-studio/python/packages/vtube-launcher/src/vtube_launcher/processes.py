"""Child processes that never outlive the launcher."""

from __future__ import annotations

import logging
import os
import signal
import subprocess
import sys
import time
from collections.abc import Sequence
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

log = logging.getLogger("vtube.launcher")

STOP_TIMEOUT_S = 3.0
# More crashes than this within the window mean that a restart does not help.
MAX_CRASHES = 5
CRASH_WINDOW_S = 60.0


def _create_kill_on_close_job() -> Any:
    """Windows ends every process of the job when the launcher ends, however it ends."""
    if sys.platform != "win32":
        return None
    import ctypes
    from ctypes import wintypes

    class BasicLimits(ctypes.Structure):
        _fields_ = (
            ("PerProcessUserTimeLimit", ctypes.c_int64),
            ("PerJobUserTimeLimit", ctypes.c_int64),
            ("LimitFlags", wintypes.DWORD),
            ("MinimumWorkingSetSize", ctypes.c_size_t),
            ("MaximumWorkingSetSize", ctypes.c_size_t),
            ("ActiveProcessLimit", wintypes.DWORD),
            ("Affinity", ctypes.c_size_t),
            ("PriorityClass", wintypes.DWORD),
            ("SchedulingClass", wintypes.DWORD),
        )

    class ExtendedLimits(ctypes.Structure):
        _fields_ = (
            ("BasicLimitInformation", BasicLimits),
            ("IoInfo", ctypes.c_uint64 * 6),
            ("ProcessMemoryLimit", ctypes.c_size_t),
            ("JobMemoryLimit", ctypes.c_size_t),
            ("PeakProcessMemoryUsed", ctypes.c_size_t),
            ("PeakJobMemoryUsed", ctypes.c_size_t),
        )

    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel32.CreateJobObjectW.restype = wintypes.HANDLE
    kernel32.SetInformationJobObject.argtypes = (
        wintypes.HANDLE,
        ctypes.c_int,
        ctypes.c_void_p,
        wintypes.DWORD,
    )
    kernel32.AssignProcessToJobObject.argtypes = (wintypes.HANDLE, wintypes.HANDLE)
    job = kernel32.CreateJobObjectW(None, None)
    limits = ExtendedLimits()
    limits.BasicLimitInformation.LimitFlags = 0x2000  # JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
    extended_limit_information = 9
    if not kernel32.SetInformationJobObject(
        job, extended_limit_information, ctypes.byref(limits), ctypes.sizeof(limits)
    ):
        log.warning("cannot set up the job object: error %d", ctypes.get_last_error())
        return None
    return lambda handle: kernel32.AssignProcessToJobObject(job, handle)


_assign_to_job = _create_kill_on_close_job()


@dataclass
class Child:
    name: str
    command: Sequence[str]
    process: subprocess.Popen[bytes] | None = None
    crashes: list[float] = field(default_factory=list)
    # Added to the command when the process is started again after a crash.
    restart_arguments: Sequence[str] = ()
    environment: dict[str, str] | None = None  # None is the same as here

    def start(self) -> None:
        # In its own group, so that Ctrl+C reaches only the launcher, which stops the children.
        options: dict[str, Any] = {"env": self.environment}
        if sys.platform == "win32":
            options["creationflags"] = subprocess.CREATE_NEW_PROCESS_GROUP
        else:
            options["start_new_session"] = True
        command = [*self.command, *(self.restart_arguments if self.crashes else ())]
        self.process = subprocess.Popen(command, **options)
        if sys.platform == "win32" and _assign_to_job:
            _assign_to_job(int(self.process._handle))  # type: ignore[attr-defined]
        log.info("started %s (pid %d)", self.name, self.process.pid)

    def poll(self) -> int | None:
        return self.process.poll() if self.process else None

    def may_restart(self) -> bool:
        """Count a crash and tell whether another start makes sense."""
        now = time.monotonic()
        self.crashes = [t for t in self.crashes if now - t < CRASH_WINDOW_S] + [now]
        return len(self.crashes) <= MAX_CRASHES

    def request_stop(self) -> None:
        if self.process and self.process.poll() is None:
            try:
                if sys.platform == "win32":
                    self.process.send_signal(signal.CTRL_BREAK_EVENT)
                else:
                    os.killpg(self.process.pid, signal.SIGTERM)
            except OSError as error:
                log.debug("cannot signal %s: %s", self.name, error)

    def finish(self, deadline: float) -> None:
        if not self.process:
            return
        try:
            self.process.wait(max(0.0, deadline - time.monotonic()))
        except subprocess.TimeoutExpired:
            log.warning("%s did not stop in time, killing it", self.name)
            if sys.platform == "win32":
                self.process.kill()
            else:
                os.killpg(self.process.pid, signal.SIGKILL)
            self.process.wait()


class OnDemand:
    """A child that runs only while the file `request` exists. Godot creates it when it needs the
    child. Unlike the others, it may keep crashing without ending the application."""

    def __init__(self, child: Child, request: Path) -> None:
        self.child = child
        self._request = request
        self._gave_up = False

    def update(self) -> None:
        wanted = self._request.exists()
        running = self.child.process is not None
        if not wanted:
            self._gave_up = False
            if running:
                log.info("%s is not needed any more", self.child.name)
                self.child.request_stop()
                self.child.finish(time.monotonic() + 1.0)
                self.child.process = None
                self.child.crashes.clear()
        elif not running and not self._gave_up:
            self.child.start()
        elif running and (code := self.child.poll()) is not None:
            log.error("%s stopped with code %d", self.child.name, code)
            self.child.process = None
            if not self.child.may_restart():
                log.error("%s keeps crashing, giving up", self.child.name)
                self._gave_up = True


def stop_all(children: Sequence[Child]) -> None:
    for child in children:
        child.request_stop()
    deadline = time.monotonic() + STOP_TIMEOUT_S
    for child in children:
        child.finish(deadline)
