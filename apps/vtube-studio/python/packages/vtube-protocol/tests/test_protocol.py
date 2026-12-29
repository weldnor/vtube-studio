import io

import numpy as np
import pytest
from vtube_protocol import (
    FACE_MOVEMENTS,
    HEADER_SIZE,
    MAGIC,
    Header,
    PacketType,
    PixelFormat,
    ProtocolError,
    now_us,
    pack,
    pack_audio,
    pack_control,
    pack_expression,
    pack_image,
    pack_pose,
    read_packet,
    unpack_audio,
    unpack_control,
    unpack_expression,
    unpack_header,
    unpack_pose,
)


@pytest.mark.parametrize(("ptype", "channels"), [(PacketType.VIDEO, 3), (PacketType.MASK, 1)])
def test_image_roundtrip(ptype: PacketType, channels: int) -> None:
    payload = bytes(range(4 * channels))
    header, body = read_packet(io.BytesIO(pack_image(ptype, 42, 1_000_000, 2, 2, payload)).read)
    assert (header.type, header.frame_id, header.timestamp_us) == (ptype, 42, 1_000_000)
    assert (header.width, header.height, body) == (2, 2, payload)


def test_pose_roundtrip() -> None:
    matrix = tuple(float(i) for i in range(16))
    header, body = read_packet(io.BytesIO(pack_pose(7, 8, matrix, True)).read)
    assert header.type is PacketType.POSE
    assert unpack_pose(body) == (matrix, True)


def test_expression_roundtrip() -> None:
    values = tuple(i / 64 for i in range(51))
    packet = pack_expression(7, 8, values, True)
    header, body = read_packet(io.BytesIO(packet).read)
    assert (header.type, header.frame_id) == (PacketType.EXPRESSION, 7)
    assert len(body) == 205
    assert unpack_expression(body) == (values, True)
    with pytest.raises(ProtocolError):
        unpack_expression(body[:-1])
    with pytest.raises(ProtocolError):
        pack_expression(7, 8, values[:-1], True)


def test_audio_roundtrip() -> None:
    samples = np.linspace(-1, 1, 960, dtype=np.float32).reshape(480, 2)
    packet = pack_audio(3, 1_000_000, samples)
    header, body = read_packet(io.BytesIO(packet).read)
    assert (header.type, header.format) == (PacketType.AUDIO, PixelFormat.F32)
    assert (header.frame_id, header.timestamp_us) == (3, 1_000_000)
    assert (header.width, header.height, header.length) == (2, 480, 3840)
    assert np.array_equal(unpack_audio(header, body), samples)
    assert pack_audio(3, 1_000_000, samples.tobytes()) == packet
    with pytest.raises(ProtocolError):
        unpack_audio(header, body[:-4])
    with pytest.raises(ProtocolError):
        pack_audio(3, 1_000_000, b"12345")


def test_movements_of_the_face_are_unique() -> None:
    assert len(set(FACE_MOVEMENTS)) == 51


def test_control_roundtrip() -> None:
    message = {"type": "configure", "camera": "カメラ"}
    header, body = read_packet(io.BytesIO(pack_control(message)).read)
    assert (header.type, header.format) == (PacketType.CONTROL, PixelFormat.JSON)
    assert unpack_control(body) == message


def test_rejects_other_major_version() -> None:
    header = Header(PacketType.POSE, PixelFormat.F32, 1, 1, 0, 0, 0, version=0x0200)
    with pytest.raises(ProtocolError, match="version 2, expected 1"):
        unpack_header(pack(header, b""))


def test_accepts_other_minor_version() -> None:
    header = Header(PacketType.POSE, PixelFormat.F32, 1, 1, 0, 0, 0, version=0x0105)
    assert unpack_header(pack(header, b"")).version == 0x0105


@pytest.mark.parametrize(
    "data",
    [
        b"XXXX" + bytes(HEADER_SIZE - 4),
        MAGIC,
        MAGIC + b"\x00\x01\x09\x00" + bytes(24),  # unknown packet type
        MAGIC + b"\x00\x01\x01\x01" + bytes(20) + b"\xff" * 4,  # huge payload
    ],
)
def test_rejects_damaged_header(data: bytes) -> None:
    with pytest.raises(ProtocolError):
        unpack_header(data)


def test_rejects_damaged_payloads() -> None:
    with pytest.raises(ProtocolError):
        pack_image(PacketType.VIDEO, 1, 1, 2, 2, b"123")
    with pytest.raises(ProtocolError):
        unpack_control(b"[1]")
    with pytest.raises(ProtocolError):
        unpack_control(b"\xff")
    with pytest.raises(ProtocolError):
        unpack_pose(b"")


def test_clock_is_fine_grained() -> None:
    start = now_us()
    while (step := now_us() - start) == 0:
        pass
    assert step < 5000


def test_godot_fixture_is_up_to_date() -> None:
    from write_fixture import FIXTURE, fixture

    def packets(data: bytes) -> list[tuple[PacketType, bytes]]:
        read = io.BytesIO(data[:-HEADER_SIZE]).read  # the last one has a wrong version
        return [(header.type, body) for header, body in (read_packet(read) for _ in range(5))]

    # The control packet carries the current time, so only the packets before it are the same.
    stable = 4 * HEADER_SIZE + 12 + 4 + 65 + 205
    assert FIXTURE.read_bytes()[:stable] == fixture()[:stable]
    assert packets(FIXTURE.read_bytes()) == packets(fixture())
