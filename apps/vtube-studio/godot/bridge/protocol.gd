class_name Protocol
extends RefCounted
## Binary protocol of vtube-studio, the GDScript side of `vtube_protocol`.

enum PacketType { VIDEO = 1, MASK = 2, POSE = 3, CONTROL = 4, EXPRESSION = 5, HANDS = 6, AUDIO = 7 }
enum PixelFormat { NONE = 0, RGB8 = 1, R8 = 2, F32 = 3, JSON = 4, RGBA8 = 5 }

const MAGIC := 0x42555456  # "VTUB", little-endian
const VERSION := 0x0100  # 1.0: the major version is in the high byte
const HEADER_SIZE := 32
const POSE_SIZE := 65
const EXPRESSION_SIZE := 205
## The movements of the face in an `expression` packet, in this order; `vtube_protocol` has the same.
## Left is the left side of the user.
const FACE_MOVEMENTS: Array[String] = [
	"browDownLeft", "browDownRight", "browInnerUp", "browOuterUpLeft",
	"browOuterUpRight", "cheekPuff", "cheekSquintLeft", "cheekSquintRight",
	"eyeBlinkLeft", "eyeBlinkRight", "eyeLookDownLeft", "eyeLookDownRight",
	"eyeLookInLeft", "eyeLookInRight", "eyeLookOutLeft", "eyeLookOutRight",
	"eyeLookUpLeft", "eyeLookUpRight", "eyeSquintLeft", "eyeSquintRight",
	"eyeWideLeft", "eyeWideRight", "jawForward", "jawLeft",
	"jawOpen", "jawRight", "mouthClose", "mouthDimpleLeft",
	"mouthDimpleRight", "mouthFrownLeft", "mouthFrownRight", "mouthFunnel",
	"mouthLeft", "mouthLowerDownLeft", "mouthLowerDownRight", "mouthPressLeft",
	"mouthPressRight", "mouthPucker", "mouthRight", "mouthRollLower",
	"mouthRollUpper", "mouthShrugLower", "mouthShrugUpper", "mouthSmileLeft",
	"mouthSmileRight", "mouthStretchLeft", "mouthStretchRight", "mouthUpperUpLeft",
	"mouthUpperUpRight", "noseSneerLeft", "noseSneerRight",
]
## A `hands` packet has the left hand of the user and then the right one, `vtube_protocol` has the same.
const HAND_SIDES: Array[String] = ["left", "right"]
## The numbers of a hand, 0 to 1, in this order.
const HAND_NUMBERS: Array[String] = [
	"thumb", "index", "middle", "ring", "pinky", "pinch",
	"palm", "point", "victory", "thumb_up", "thumb_down",
]
const HAND_SIZE := 109
const HANDS_SIZE := 218
const MAX_PAYLOAD := 64 * 1024 * 1024


class Packet:
	var type: int
	var format: int
	var frame_id: int
	var timestamp_us: int
	var width: int
	var height: int
	var length: int
	var payload: PackedByteArray


class Hand:
	var is_found := false
	## 4x4, column-major, in centimetres: the centre of the palm, Y to the fingers, Z out of the palm.
	var matrix: PackedFloat32Array
	## The values of `HAND_NUMBERS`.
	var numbers: PackedFloat32Array


## Wall clock in microseconds, comparable with `vtube_protocol.now_us()`.
static func now_us() -> int:
	return int(Time.get_unix_time_from_system() * 1_000_000.0)


## Returns an error text, or an empty string when `packet` was filled in.
static func parse_header(data: PackedByteArray, packet: Packet) -> String:
	if data.size() < HEADER_SIZE:
		return "header is too short"
	if data.decode_u32(0) != MAGIC:
		return "bad magic"
	var version := data.decode_u16(4)
	if version >> 8 != VERSION >> 8:
		return "incompatible protocol version %d, expected %d" % [version >> 8, VERSION >> 8]
	packet.type = data.decode_u8(6)
	packet.format = data.decode_u8(7)
	packet.frame_id = data.decode_u64(8)
	packet.timestamp_us = data.decode_u64(16)
	packet.width = data.decode_u16(24)
	packet.height = data.decode_u16(26)
	packet.length = data.decode_u32(28)
	if packet.type < PacketType.VIDEO or packet.type > PacketType.AUDIO:
		return "unknown packet type %d" % packet.type
	if packet.length > MAX_PAYLOAD:
		return "payload of %d bytes is too large" % packet.length
	match packet.type:
		PacketType.VIDEO:
			if packet.length != packet.width * packet.height * 3:
				return "video payload does not match its size"
		PacketType.MASK:
			if packet.length != packet.width * packet.height:
				return "mask payload does not match its size"
		PacketType.POSE:
			if packet.length != POSE_SIZE:
				return "pose payload has a wrong size"
		PacketType.EXPRESSION:
			if packet.length != EXPRESSION_SIZE:
				return "expression payload has a wrong size"
		PacketType.HANDS:
			if packet.length != HANDS_SIZE:
				return "hands payload has a wrong size"
		PacketType.AUDIO:
			if packet.format != PixelFormat.F32:
				return "sound must be float32"
			if packet.width == 0 or packet.length != packet.width * packet.height * 4:
				return "audio payload does not match its size"
	return ""


static func pack_header(
	type: int, format: int, frame_id: int, timestamp_us: int, width: int, height: int, length: int
) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(HEADER_SIZE)
	data.encode_u32(0, MAGIC)
	data.encode_u16(4, VERSION)
	data.encode_u8(6, type)
	data.encode_u8(7, format)
	data.encode_u64(8, frame_id)
	data.encode_u64(16, timestamp_us)
	data.encode_u16(24, width)
	data.encode_u16(26, height)
	data.encode_u32(28, length)
	return data


## A block of stereo sound at 48 kHz. `sequence` is its number, `timestamp_us` is when its first
## frame was captured.
static func pack_audio(
	sequence: int, timestamp_us: int, frames: PackedVector2Array
) -> PackedByteArray:
	var payload := frames.to_byte_array()  # two float32 for a frame
	var data := pack_header(
		PacketType.AUDIO, PixelFormat.F32, sequence, timestamp_us, 2, frames.size(), payload.size()
	)
	data.append_array(payload)
	return data


static func unpack_audio(payload: PackedByteArray) -> PackedVector2Array:
	return payload.to_vector2_array()


static func pack_control(message: Dictionary) -> PackedByteArray:
	var payload := JSON.stringify(message).to_utf8_buffer()
	var data := pack_header(
		PacketType.CONTROL, PixelFormat.JSON, 0, now_us(), 0, 0, payload.size()
	)
	data.append_array(payload)
	return data


## Returns an empty dictionary when the payload is not a JSON object.
static func unpack_control(payload: PackedByteArray) -> Dictionary:
	var message: Variant = JSON.parse_string(payload.get_string_from_utf8())
	return message if message is Dictionary else {}


## The 4x4 column-major matrix of a `pose` packet.
static func unpack_pose_matrix(payload: PackedByteArray) -> PackedFloat32Array:
	return payload.slice(0, 64).to_float32_array()


static func unpack_pose_found(payload: PackedByteArray) -> bool:
	return payload.decode_u8(64) != 0


## Strength 0..1 of every movement in `FACE_MOVEMENTS`.
static func unpack_expression(payload: PackedByteArray) -> PackedFloat32Array:
	return payload.slice(0, 204).to_float32_array()


static func unpack_expression_found(payload: PackedByteArray) -> bool:
	return payload.decode_u8(204) != 0


## Side of the user -> Hand, both sides are always there.
static func unpack_hands(payload: PackedByteArray) -> Dictionary:
	var result := {}
	for i in HAND_SIDES.size():
		var start := i * HAND_SIZE
		var hand := Hand.new()
		hand.matrix = payload.slice(start, start + 64).to_float32_array()
		hand.numbers = payload.slice(start + 64, start + HAND_SIZE - 1).to_float32_array()
		hand.is_found = payload.decode_u8(start + HAND_SIZE - 1) != 0
		result[HAND_SIDES[i]] = hand
	return result
