extends TestCase


func test_reads_packets_written_by_python() -> void:
	var data := FileAccess.get_file_as_bytes("res://tests/packets.bin")
	var packets: Array[Protocol.Packet] = []
	var offset := 0
	var error := ""
	while offset < data.size():
		var packet := Protocol.Packet.new()
		error = Protocol.parse_header(data.slice(offset, offset + Protocol.HEADER_SIZE), packet)
		if error != "":
			break
		offset += Protocol.HEADER_SIZE
		packet.payload = data.slice(offset, offset + packet.length)
		offset += packet.length
		packets.append(packet)
	check_eq(error, "incompatible protocol version 2, expected 1", "last packet")
	check_eq(packets.size(), 5, "packet count")
	if packets.size() != 5:
		return
	var video := packets[0]
	check_eq(video.type, Protocol.PacketType.VIDEO, "video type")
	check_eq(video.format, Protocol.PixelFormat.RGB8, "video format")
	check_eq(video.frame_id, 42, "video frame_id")
	check_eq(video.timestamp_us, 1_700_000_000_123_456, "video timestamp")
	check_eq(Vector2i(video.width, video.height), Vector2i(2, 2), "video size")
	check_eq(video.payload, PackedByteArray(range(12)), "video payload")
	check_eq(packets[1].payload, PackedByteArray([0, 1, 128, 255]), "mask payload")
	var matrix := Protocol.unpack_pose_matrix(packets[2].payload)
	check_eq(matrix.size(), 16, "pose matrix size")
	check_eq(matrix[15], 7.5, "pose matrix value")
	check(Protocol.unpack_pose_found(packets[2].payload), "face is found")
	check_eq(Protocol.unpack_control(packets[4].payload).get("text"), "Grüße", "control text")
	check_eq(packets[3].type, Protocol.PacketType.EXPRESSION, "expression type")
	var values := Protocol.unpack_expression(packets[3].payload)
	check_eq(values.size(), 51, "movements of the face")
	for i in values.size():
		check_eq(values[i], i / 64.0, Protocol.FACE_MOVEMENTS[i])
	check(Protocol.unpack_expression_found(packets[3].payload), "the face of the expression")
	check_eq(
		Array(Protocol.unpack_control(packets[4].payload)["movements"]),
		Array(Protocol.FACE_MOVEMENTS),
		"the order of the movements"
	)


func test_header_roundtrip() -> void:
	var packet := Protocol.Packet.new()
	var data := Protocol.pack_header(1, 1, 9, 1_700_000_000_123_456, 4, 2, 24)
	check_eq(Protocol.parse_header(data, packet), "", "error")
	check_eq(packet.frame_id, 9, "frame_id")
	check_eq(packet.timestamp_us, 1_700_000_000_123_456, "timestamp")


func test_rejects_damaged_header() -> void:
	var packet := Protocol.Packet.new()
	var data := Protocol.pack_header(1, 1, 9, 1, 4, 2, 23)
	check(Protocol.parse_header(data, packet) != "", "wrong length accepted")
	data = Protocol.pack_header(5, 3, 9, 1, 0, 0, 20)
	check_eq(Protocol.parse_header(data, packet), "expression payload has a wrong size", "error")
	data.encode_u8(0, 0)
	check_eq(Protocol.parse_header(data, packet), "bad magic", "error")
