"""Write the packets that godot/tests/test_protocol.gd reads back.

Run after a protocol change: uv run python packages/vtube-protocol/tests/write_fixture.py
"""

import struct
from pathlib import Path

from vtube_protocol import (
    FACE_MOVEMENTS,
    Header,
    PacketType,
    PixelFormat,
    pack,
    pack_audio,
    pack_control,
    pack_expression,
    pack_image,
    pack_pose,
)

FIXTURE = Path(__file__).parents[4] / "godot" / "tests" / "packets.bin"


def fixture() -> bytes:
    return b"".join(
        [
            pack_image(PacketType.VIDEO, 42, 1_700_000_000_123_456, 2, 2, bytes(range(12))),
            pack_image(PacketType.MASK, 41, 1_700_000_000_000_001, 2, 2, bytes([0, 1, 128, 255])),
            pack_pose(40, 7, [i / 2 for i in range(16)], True),
            pack_expression(39, 8, [i / 64 for i in range(len(FACE_MOVEMENTS))], True),
            # The names are here only to compare their order with `protocol.gd`.
            pack_control({"type": "status", "text": "Grüße", "movements": FACE_MOVEMENTS}),
            pack_audio(38, 9, struct.pack("<6f", 0.5, -0.5, 0.25, -0.25, 0.0, 1.0)),
            # Must be last: the reader stops at an incompatible version.
            pack(Header(PacketType.POSE, PixelFormat.F32, 1, 1, 0, 0, 0, version=0x0200), b""),
        ]
    )


if __name__ == "__main__":
    FIXTURE.write_bytes(fixture())
    print(f"wrote {FIXTURE}")
