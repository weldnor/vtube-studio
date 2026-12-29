"""Binary protocol of vtube-studio."""

from __future__ import annotations

import json
import struct
import sys
import time
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from enum import IntEnum
from typing import Any

MAGIC = b"VTUB"
VERSION = 0x0100  # 1.0: the major version is in the high byte
HEADER = struct.Struct("<4sHBBQQHHI")
HEADER_SIZE = HEADER.size  # 32 bytes
POSE = struct.Struct("<16fB")
# The movements of the face in an `expression` packet, in this order; `protocol.gd` repeats it.
# Left is the left side of the user, not of the picture.
FACE_MOVEMENTS = (
    "browDownLeft",
    "browDownRight",
    "browInnerUp",
    "browOuterUpLeft",
    "browOuterUpRight",
    "cheekPuff",
    "cheekSquintLeft",
    "cheekSquintRight",
    "eyeBlinkLeft",
    "eyeBlinkRight",
    "eyeLookDownLeft",
    "eyeLookDownRight",
    "eyeLookInLeft",
    "eyeLookInRight",
    "eyeLookOutLeft",
    "eyeLookOutRight",
    "eyeLookUpLeft",
    "eyeLookUpRight",
    "eyeSquintLeft",
    "eyeSquintRight",
    "eyeWideLeft",
    "eyeWideRight",
    "jawForward",
    "jawLeft",
    "jawOpen",
    "jawRight",
    "mouthClose",
    "mouthDimpleLeft",
    "mouthDimpleRight",
    "mouthFrownLeft",
    "mouthFrownRight",
    "mouthFunnel",
    "mouthLeft",
    "mouthLowerDownLeft",
    "mouthLowerDownRight",
    "mouthPressLeft",
    "mouthPressRight",
    "mouthPucker",
    "mouthRight",
    "mouthRollLower",
    "mouthRollUpper",
    "mouthShrugLower",
    "mouthShrugUpper",
    "mouthSmileLeft",
    "mouthSmileRight",
    "mouthStretchLeft",
    "mouthStretchRight",
    "mouthUpperUpLeft",
    "mouthUpperUpRight",
    "noseSneerLeft",
    "noseSneerRight",
)
EXPRESSION = struct.Struct(f"<{len(FACE_MOVEMENTS)}fB")
# A `hands` packet has the left hand of the user and then the right one. The numbers of a hand,
# 0 to 1, come in this order; `protocol.gd` repeats it.
HAND_SIDES = ("left", "right")
HAND_NUMBERS = (
    "thumb",
    "index",
    "middle",
    "ring",
    "pinky",
    "pinch",
    "palm",
    "point",
    "victory",
    "thumb_up",
    "thumb_down",
)
HAND = struct.Struct(f"<16f{len(HAND_NUMBERS)}fB")
HANDS_SIZE = HAND.size * len(HAND_SIDES)  # 218 bytes
# The 4x4 matrix in column-major order, in centimetres, and the values of `HAND_NUMBERS`.
Hand = tuple[Sequence[float], Sequence[float]]
MAX_PAYLOAD = 64 * 1024 * 1024


class PacketType(IntEnum):
    VIDEO = 1
    MASK = 2
    POSE = 3
    CONTROL = 4
    EXPRESSION = 5
    HANDS = 6
    AUDIO = 7


class PixelFormat(IntEnum):
    NONE = 0
    RGB8 = 1
    R8 = 2
    F32 = 3
    JSON = 4
    RGBA8 = 5  # colors are multiplied by alpha


class ProtocolError(ValueError):
    """The packet is damaged or the protocol version is incompatible."""


@dataclass(frozen=True, slots=True)
class Header:
    type: PacketType
    format: PixelFormat
    frame_id: int
    timestamp_us: int
    width: int
    height: int
    length: int
    version: int = VERSION


def _make_clock() -> Callable[[], int]:
    if sys.platform == "win32":
        # time.time() ticks only every ~16 ms on Windows before Python 3.13.
        import ctypes

        kernel32 = ctypes.windll.kernel32

        def precise() -> int:
            ticks = ctypes.c_ulonglong()
            kernel32.GetSystemTimePreciseAsFileTime(ctypes.byref(ticks))
            return ticks.value // 10 - 11_644_473_600_000_000

        return precise
    return lambda: time.time_ns() // 1000


now_us = _make_clock()
"""Wall clock in microseconds, comparable between processes of one machine."""


def pack_header(header: Header) -> bytes:
    return HEADER.pack(
        MAGIC,
        header.version,
        int(header.type),
        int(header.format),
        header.frame_id,
        header.timestamp_us,
        header.width,
        header.height,
        header.length,
    )


def pack(header: Header, payload: bytes) -> bytes:
    if header.length != len(payload):
        raise ProtocolError(f"length={header.length}, but the payload has {len(payload)} bytes")
    return pack_header(header) + payload


def unpack_header(data: bytes) -> Header:
    if len(data) < HEADER_SIZE:
        raise ProtocolError("header is too short")
    magic, version, ptype, fmt, frame_id, ts, w, h, length = HEADER.unpack_from(data)
    if magic != MAGIC:
        raise ProtocolError(f"bad magic: {magic!r}")
    if version >> 8 != VERSION >> 8:
        raise ProtocolError(
            f"incompatible protocol version {version >> 8}, expected {VERSION >> 8}"
        )
    if length > MAX_PAYLOAD:
        raise ProtocolError(f"payload of {length} bytes is too large")
    try:
        return Header(PacketType(ptype), PixelFormat(fmt), frame_id, ts, w, h, length, version)
    except ValueError as error:
        raise ProtocolError(str(error)) from error


def pack_image(
    ptype: PacketType, frame_id: int, timestamp_us: int, width: int, height: int, payload: bytes
) -> bytes:
    """Pack a `video` (RGB8, or RGBA8 when the payload has four channels) or `mask` (R8) packet."""
    fmt, channels = (PixelFormat.R8, 1) if ptype is PacketType.MASK else (PixelFormat.RGB8, 3)
    if ptype is PacketType.VIDEO and len(payload) == width * height * 4:
        fmt, channels = PixelFormat.RGBA8, 4
    if len(payload) != width * height * channels:
        raise ProtocolError(f"{len(payload)} bytes do not match {width}x{height}x{channels}")
    return pack(Header(ptype, fmt, frame_id, timestamp_us, width, height, len(payload)), payload)


def pack_pose(frame_id: int, timestamp_us: int, matrix: Sequence[float], found: bool) -> bytes:
    """Pack a `pose` packet; `matrix` is 4x4 in column-major order."""
    payload = POSE.pack(*matrix, int(found))
    header = Header(PacketType.POSE, PixelFormat.F32, frame_id, timestamp_us, 0, 0, len(payload))
    return pack(header, payload)


def unpack_pose(payload: bytes) -> tuple[tuple[float, ...], bool]:
    if len(payload) != POSE.size:
        raise ProtocolError(f"pose payload has {len(payload)} bytes, expected {POSE.size}")
    values = POSE.unpack(payload)
    return values[:16], bool(values[16])


def pack_expression(
    frame_id: int, timestamp_us: int, values: Sequence[float], found: bool
) -> bytes:
    """Pack an `expression` packet: the strength 0..1 of every movement in `FACE_MOVEMENTS`."""
    if len(values) != len(FACE_MOVEMENTS):
        raise ProtocolError(f"{len(values)} movements of the face, expected {len(FACE_MOVEMENTS)}")
    payload = EXPRESSION.pack(*values, int(found))
    header = Header(
        PacketType.EXPRESSION, PixelFormat.F32, frame_id, timestamp_us, 0, 0, len(payload)
    )
    return pack(header, payload)


def unpack_expression(payload: bytes) -> tuple[tuple[float, ...], bool]:
    if len(payload) != EXPRESSION.size:
        raise ProtocolError(
            f"expression payload has {len(payload)} bytes, expected {EXPRESSION.size}"
        )
    values = EXPRESSION.unpack(payload)
    return values[:-1], bool(values[-1])


def pack_hands(frame_id: int, timestamp_us: int, left: Hand | None, right: Hand | None) -> bytes:
    """Pack a `hands` packet; None is a hand that was not found."""
    payload = b""
    for hand in (left, right):
        matrix, numbers = hand or ((0.0,) * 16, (0.0,) * len(HAND_NUMBERS))
        if len(matrix) != 16 or len(numbers) != len(HAND_NUMBERS):
            raise ProtocolError(
                f"a hand has {len(matrix)} and {len(numbers)} numbers, "
                f"expected 16 and {len(HAND_NUMBERS)}"
            )
        payload += HAND.pack(*matrix, *numbers, int(hand is not None))
    header = Header(PacketType.HANDS, PixelFormat.F32, frame_id, timestamp_us, 0, 0, len(payload))
    return pack(header, payload)


def unpack_hands(payload: bytes) -> tuple[Hand | None, Hand | None]:
    """The left and the right hand, None for one that was not found."""
    if len(payload) != HANDS_SIZE:
        raise ProtocolError(f"hands payload has {len(payload)} bytes, expected {HANDS_SIZE}")
    left, right = (
        (values[:16], values[16:-1]) if values[-1] else None for values in HAND.iter_unpack(payload)
    )
    return left, right


def pack_audio(sequence: int, timestamp_us: int, samples: Any, channels: int = 2) -> bytes:
    """Pack an `audio` packet: interleaved float32 at 48 kHz, as bytes or as an array that numpy made.

    `sequence` is the number of the block, `timestamp_us` is when its first sample was captured.
    """
    payload = samples if isinstance(samples, bytes) else samples.astype("<f4").tobytes()
    frames, rest = divmod(len(payload), channels * 4)
    if rest:
        raise ProtocolError(f"{len(payload)} bytes do not match {channels} channels of float32")
    if frames > 0xFFFF:
        raise ProtocolError(f"a block of {frames} frames is too long")
    header = Header(
        PacketType.AUDIO,
        PixelFormat.F32,
        sequence,
        timestamp_us,
        channels,
        frames,
        len(payload),
    )
    return pack(header, payload)


def unpack_audio(header: Header, payload: bytes) -> Any:
    """A numpy array of float32, frames x channels."""
    import numpy as np  # only the users of the sound have it

    if header.format is not PixelFormat.F32:
        raise ProtocolError("sound must be float32")
    if not header.width or len(payload) != header.width * header.height * 4:
        raise ProtocolError("audio payload does not match its size")
    return np.frombuffer(payload, "<f4").reshape(header.height, header.width)


def pack_control(message: dict[str, Any]) -> bytes:
    payload = json.dumps(message, ensure_ascii=False).encode()
    header = Header(PacketType.CONTROL, PixelFormat.JSON, 0, now_us(), 0, 0, len(payload))
    return pack(header, payload)


def pack_sent(frame_id: int, **extra: Any) -> bytes:
    """Sent right before a `video` packet, so that the receiver can measure the transfer.

    Frames for the outputs also tell here where they go: `outputs=["<id>", ...]`.
    """
    return pack_control({"type": "sent", "frame_id": frame_id, "time_us": now_us(), **extra})


def summarize_ms(values_us: Sequence[float]) -> dict[str, float]:
    """Mean and 95th percentile in milliseconds."""
    if not values_us:
        return {"mean": 0.0, "p95": 0.0}
    ordered = sorted(values_us)
    p95 = ordered[min(len(ordered) - 1, int(len(ordered) * 0.95))]
    return {"mean": round(sum(ordered) / len(ordered) / 1000, 2), "p95": round(p95 / 1000, 2)}


def unpack_control(payload: bytes) -> dict[str, Any]:
    try:
        message = json.loads(payload)
    except ValueError as error:
        raise ProtocolError(f"bad control payload: {error}") from error
    if not isinstance(message, dict):
        raise ProtocolError("control payload is not a JSON object")
    return message


def read_packet(read_exactly: Callable[[int], bytes]) -> tuple[Header, bytes]:
    """Read one packet; `read_exactly(n)` returns n bytes or raises."""
    header = unpack_header(read_exactly(HEADER_SIZE))
    return header, read_exactly(header.length) if header.length else b""


# QOS_CLASS_USER_INTERACTIVE from <sys/qos.h>.
_QOS_CLASS_USER_INTERACTIVE = 0x21


def prefer_low_latency() -> bool:
    """Ask the OS to wake the calling thread on time; for threads that keep a frame rate.

    macOS lets the timers of processes without a window run late by several milliseconds
    (timer coalescing), more so for a process started in the background; at 30 FPS that
    loses frames. Other systems wake threads on time already. Returns whether it applied.
    """
    if sys.platform != "darwin":
        return False
    import ctypes

    try:
        libc = ctypes.CDLL("/usr/lib/libSystem.B.dylib", use_errno=True)
        result: int = libc.pthread_set_qos_class_self_np(_QOS_CLASS_USER_INTERACTIVE, 0)
    except (OSError, AttributeError):
        return False
    return result == 0
