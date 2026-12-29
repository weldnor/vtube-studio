extends TestCase
## BridgeClient against a server in the same process.


var server := TCPServer.new()


func accept() -> StreamPeerTCP:
	await until(server.is_connection_available)
	return server.take_connection()


func read_control(peer: StreamPeerTCP) -> Dictionary:
	peer.poll()
	var ready := func() -> bool:
		peer.poll()
		return peer.get_available_bytes() >= Protocol.HEADER_SIZE
	if not await until(ready):
		return {}
	var header := Protocol.Packet.new()
	Protocol.parse_header(peer.get_data(Protocol.HEADER_SIZE)[1], header)
	return Protocol.unpack_control(peer.get_data(header.length)[1])


func video(frame_id: int, value: int) -> PackedByteArray:
	var payload := PackedByteArray()
	payload.resize(64 * 36 * 3)
	payload.fill(value)
	var data := Protocol.pack_header(1, 1, frame_id, 5, 64, 36, payload.size())
	data.append_array(payload)
	return data


func test_keeps_the_latest_frame_and_reconnects() -> void:
	server.listen(0, "127.0.0.1")
	var client := BridgeClient.new("test", server.get_local_port())
	client.start()
	for attempt in 2:
		var peer := await accept()
		check(peer != null, "no connection %d" % attempt)
		if peer == null:
			break
		peer.put_data(Protocol.pack_control({"type": "hello"}))
		var controls: Array[Dictionary] = []
		var collect := func() -> bool:
			controls.append_array(client.take_controls())
			return not controls.is_empty()
		await until(collect)
		check_eq(controls[0].get("type"), "hello", "greeting")
		client.send_control({"type": "configure", "attempt": attempt})
		var answer := await read_control(peer)
		check_eq(answer.get("attempt"), float(attempt), "settings")

		# Godot is stuck while frames arrive: only the last one is left.
		for i in 10:
			peer.put_data(video(i, i))
		OS.delay_msec(300)
		var received := client.take(Protocol.PacketType.VIDEO)
		check(received != null, "no frame")
		if received != null:
			check_eq(received.packet.frame_id, 9, "frame_id")
			check_eq(received.packet.payload[100], 9, "payload")
		check(client.take(Protocol.PacketType.VIDEO) == null, "the frame is taken once")
		peer.disconnect_from_host()
		controls.clear()
		await until(collect)
		check_eq(controls[0].get("type"), "disconnected", "end")
	client.stop()
	server.stop()


func test_sends_frames_with_the_capture_time() -> void:
	server.listen(0, "127.0.0.1")
	var client := BridgeClient.new("test", server.get_local_port())
	client.start()
	var peer := await accept()
	var image := Image.create_empty(64, 36, false, Image.FORMAT_RGB8)
	image.fill(Color.RED)
	client.send_frame(["out"], 7, 1_700_000_000_123_456, image)
	var sent := await read_control(peer)
	check_eq(sent.get("type"), "sent", "message before the frame")
	check_eq(sent.get("frame_id"), 7.0, "its frame")
	check_eq(sent.get("outputs"), ["out"], "its outputs")
	var header := Protocol.Packet.new()
	check_eq(Protocol.parse_header(peer.get_data(Protocol.HEADER_SIZE)[1], header), "", "header")
	check_eq(header.timestamp_us, 1_700_000_000_123_456, "timestamp")
	var payload: PackedByteArray = peer.get_data(header.length)[1]
	check_eq(payload, image.get_data(), "payload")
	check_eq(header.format, Protocol.PixelFormat.RGB8, "format")

	image.convert(Image.FORMAT_RGBA8)
	client.send_frame(["out"], 8, 1_700_000_000_123_456, image)
	await read_control(peer)
	var raw: PackedByteArray = peer.get_data(Protocol.HEADER_SIZE)[1]
	check_eq(raw.decode_u8(7), Protocol.PixelFormat.RGBA8, "with alpha")
	check_eq(raw.decode_u32(28), 64 * 36 * 4, "four channels")
	client.stop()
	server.stop()


func test_sound_goes_in_order_and_ahead_of_frames() -> void:
	var client := BridgeClient.new("test", 1)  # the thread does not run
	var image := Image.create_empty(64, 36, false, Image.FORMAT_RGB8)
	client.send_frame(["out"], 1, 5, image)
	for i in BridgeClient.MAX_AUDIO_BLOCKS + 3:
		client.send_audio(i, 5, PackedVector2Array([Vector2(i, 0)]))
	client.send_control({"type": "close"})
	var types: Array[int] = []
	var numbers: Array[int] = []
	while true:
		var data := client._next_outgoing()
		if data.is_empty():
			break
		types.append(data.decode_u8(6))
		if types[-1] == Protocol.PacketType.AUDIO:
			numbers.append(data.decode_u64(8))
	check_eq(types[0], Protocol.PacketType.CONTROL, "commands are first")
	check_eq(types[-1], Protocol.PacketType.CONTROL, "the frame with its message is last")
	check_eq(numbers, Array(range(3, BridgeClient.MAX_AUDIO_BLOCKS + 3)), "the oldest are dropped")


func test_other_version_is_reported() -> void:
	server.listen(0, "127.0.0.1")
	var client := BridgeClient.new("test", server.get_local_port())
	client.start()
	var peer := await accept()
	var data := Protocol.pack_header(4, 4, 0, 0, 0, 0, 0)
	data.encode_u16(4, 0x0200)
	peer.put_data(data)
	var controls: Array[Dictionary] = []
	var collect := func() -> bool:
		controls.append_array(client.take_controls())
		return not controls.is_empty()
	await until(collect)
	check("version 2" in str(controls[0].get("message")), "error text %s" % [controls])
	client.stop()
	server.stop()
