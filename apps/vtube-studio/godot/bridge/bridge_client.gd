class_name BridgeClient
extends RefCounted
## Connection to the tracker or to the output. A thread keeps it open and moves the data, so
## a slow frame in Godot never fills the socket: only the latest packet of each type is kept. Sound is
## kept as a whole.

const HOST := "127.0.0.1"
const RETRY_MS := 300
const CONNECT_TIMEOUT_MS := 3000
const CHUNK := 1 << 20
const IDLE_US := 500


class Received:
	var packet: Protocol.Packet
	var received_us: int


var port: int
## Half a second of sound for the virtual microphone. Later it would only be late.
var max_audio_blocks := 50

var _name: String
var _thread := Thread.new()
var _mutex := Mutex.new()
# Everything below is shared with the thread and guarded by the mutex.
var _stopping := false
var _latest: Dictionary = {}  # packet type -> Received
var _sound := PackedVector2Array()  # that came
var _controls: Array[Dictionary] = []
var _outgoing: Array[PackedByteArray] = []
# Receivers of the frame -> [frame_id, timestamp_us, width, height, payload].
var _frames: Dictionary = {}
var _audio: Array[PackedByteArray] = []
# Used only by the thread.
var _header: Protocol.Packet
var _buffer: PackedByteArray = []


func _init(name: String, server_port: int) -> void:
	_name = name
	port = server_port


func start() -> void:
	_thread.start(_run)


func stop() -> void:
	_mutex.lock()
	_stopping = true
	_mutex.unlock()
	if _thread.is_started():
		_thread.wait_to_finish()


## The newest packet of this type that was not taken yet, or null.
func take(type: Protocol.PacketType) -> Received:
	_mutex.lock()
	var result: Received = _latest.get(type)
	_latest.erase(type)
	_mutex.unlock()
	return result


## All sound that was not taken yet.
func take_audio() -> PackedVector2Array:
	_mutex.lock()
	var result := _sound
	_sound = PackedVector2Array()
	_mutex.unlock()
	return result


## Control messages in order. {"type": "hello"} starts every connection,
## {"type": "disconnected"} ends it.
func take_controls() -> Array[Dictionary]:
	_mutex.lock()
	var result := _controls
	_controls = []
	_mutex.unlock()
	return result


func send_control(message: Dictionary) -> void:
	_mutex.lock()
	_outgoing.append(Protocol.pack_control(message))
	_mutex.unlock()


## Replaces a frame that is still waiting: old frames are dropped when the receiver is slow.
## `outputs` are the ids of the outputs that the frame is for: a big frame takes long to send, so it
## goes once for all of them. An image with alpha goes as RGBA8.
func send_frame(outputs: PackedStringArray, frame_id: int, timestamp_us: int, image: Image) -> void:
	var format := (
		Protocol.PixelFormat.RGBA8
		if image.get_format() == Image.FORMAT_RGBA8
		else Protocol.PixelFormat.RGB8
	)
	var frame := [
		frame_id, timestamp_us, image.get_width(), image.get_height(), image.get_data(), format
	]
	_mutex.lock()
	_frames[outputs] = frame
	_mutex.unlock()


## Sound goes ahead of the frames, and no block replaces another one. When the receiver is stuck, the
## oldest are dropped.
func send_audio(sequence: int, timestamp_us: int, frames: PackedVector2Array) -> void:
	var data := Protocol.pack_audio(sequence, timestamp_us, frames)
	_mutex.lock()
	_audio.append(data)
	if _audio.size() > max_audio_blocks:
		_audio.pop_front()
	_mutex.unlock()


func _is_stopping() -> bool:
	_mutex.lock()
	var result := _stopping
	_mutex.unlock()
	return result


func _run() -> void:
	while not _is_stopping():
		var peer := StreamPeerTCP.new()
		if peer.connect_to_host(HOST, port) == OK and _wait_for_connection(peer):
			peer.set_no_delay(true)
			var error := _exchange(peer)
			if error != "":
				push_error("%s: closing the connection: %s" % [_name, error])
			_mutex.lock()
			_latest.clear()
			_sound.clear()
			_outgoing.clear()
			_frames.clear()
			_audio.clear()
			if error != "":
				_controls.append({"type": "error", "message": "%s: %s" % [_name, error]})
			_controls.append({"type": "disconnected"})
			_mutex.unlock()
		peer.disconnect_from_host()
		OS.delay_msec(RETRY_MS)


func _wait_for_connection(peer: StreamPeerTCP) -> bool:
	var deadline := Time.get_ticks_msec() + CONNECT_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline and not _is_stopping():
		peer.poll()
		if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			return true
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTING:
			return false
		OS.delay_msec(5)
	return false


## Works until the connection ends. Returns an error text when it was not a normal end.
func _exchange(peer: StreamPeerTCP) -> String:
	_header = null
	_buffer = PackedByteArray()
	var pending: PackedByteArray = []
	var position := 0
	while not _is_stopping():
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return ""
		var progress := false
		if position >= pending.size():
			pending = _next_outgoing()
			position = 0
		if position < pending.size():
			var result := peer.put_partial_data(pending.slice(position, position + CHUNK))
			if result[0] != OK:
				return ""
			position += result[1]
			progress = result[1] > 0
		var available := peer.get_available_bytes()
		if available > 0:
			var wanted := _header.length if _header != null else Protocol.HEADER_SIZE
			var result := peer.get_data(mini(available, wanted - _buffer.size()))
			if result[0] != OK:
				return ""
			_buffer.append_array(result[1])
			var error := _parse()
			if error != "":
				return error
			progress = true
		if not progress:
			OS.delay_usec(IDLE_US)
	return ""


func _next_outgoing() -> PackedByteArray:
	_mutex.lock()
	var data := PackedByteArray()
	var frame := []
	var outputs: PackedStringArray = []
	if not _outgoing.is_empty():
		data = _outgoing.pop_front()
	elif not _audio.is_empty():
		data = _audio.pop_front()
	elif not _frames.is_empty():
		# The one that waits longest, so outputs take turns.
		outputs = _frames.keys()[0]
		frame = _frames[outputs]
		_frames.erase(outputs)
	_mutex.unlock()
	if not frame.is_empty():
		var payload: PackedByteArray = frame[4]
		data = Protocol.pack_control(
			{
				"type": "sent",
				"outputs": outputs,
				"frame_id": frame[0],
				"time_us": Protocol.now_us(),
			}
		)
		data.append_array(
			Protocol.pack_header(
				Protocol.PacketType.VIDEO,
				frame[5],
				frame[0],
				frame[1],
				frame[2],
				frame[3],
				payload.size()
			)
		)
		data.append_array(payload)
	return data


func _parse() -> String:
	if _header == null:
		if _buffer.size() < Protocol.HEADER_SIZE:
			return ""
		var header := Protocol.Packet.new()
		var error := Protocol.parse_header(_buffer, header)
		if error != "":
			return error
		_header = header
		_buffer = PackedByteArray()
	if _buffer.size() < _header.length:
		return ""
	var received := Received.new()
	received.packet = _header
	received.packet.payload = _buffer
	received.received_us = Protocol.now_us()
	_header = null
	_buffer = PackedByteArray()
	_mutex.lock()
	if received.packet.type == Protocol.PacketType.CONTROL:
		_controls.append(Protocol.unpack_control(received.packet.payload))
	elif received.packet.type == Protocol.PacketType.AUDIO:
		_sound.append_array(Protocol.unpack_audio(received.packet.payload))
	else:
		_latest[received.packet.type] = received
	_mutex.unlock()
	return ""
