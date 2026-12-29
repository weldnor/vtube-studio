class_name StillFrame
extends RefCounted
## The camera frame with its mask, its pose and its hands, for the scene editor. It follows the camera, or stays
## still, so that objects can be placed on a face that does not move. Only in memory. Without a camera
## there is a drawn figure.

signal taken

## How long to wait for a frame where the mask and the face are found.
const PATIENCE_MS := 700
## The tracker analyses only some frames; a few frames apart the person has hardly moved.
const MAX_GAP := 3
const KEPT_FRAMES := 12
const FIGURE_HEIGHT := 720
const FIGURE := (
	'<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="720"><g transform="translate(%d 0)">'
	+ '<g fill="%s"><path d="M-250 720c0-150 70-190 170-215v-80h160v80c100 25 170 65 170 215z"/></g>'
	+ '<g fill="%s"><ellipse cx="0" cy="330" rx="98" ry="132"/></g>'
	+ '<g fill="%s"><circle cx="-36" cy="310" r="9"/><circle cx="36" cy="310" r="9"/>'
	+ '<path d="M-34 384q34 26 68 0v7q-34 28-68 0z"/></g></g></svg>'
)

var video: ImageTexture
## Null when nothing analyses the frame: then the whole of it is shown.
var mask: ImageTexture
var mask_image: Image
## The visible part of the camera frame, see `GraphRunner.cover_crop`.
var crop := Vector2.ONE
var pose := PackedFloat32Array()
## Side -> matrix. A hand that was not seen yet is raised next to the head.
var hands: Dictionary = {}
var is_figure := true
## Every frame of the camera is taken.
var is_live := true:
	set(value):
		is_live = value
		_wanted_since = -1
		_forget_packets()

var _size := Vector2i.ZERO
var _fov := 63.0
var _wanted_since := -1  # when a new frame was asked for; negative: it is not wanted
var _videos: Array[Protocol.Packet] = []
var _masks: Array[Protocol.Packet] = []
var _pose: Protocol.Packet
var _hands: Array[Protocol.Packet] = []
var _taken_id := -1  # the frame that stays, its hands may come later
# For the live picture: when the last packet and the last mask came.
var _received_ms := 0
var _masked_ms := 0


## `fov` is that of the real camera. The frame is cut to the proportions of the output.
func setup(size: Vector2i, fov: float) -> void:
	if size == _size and fov == _fov:
		return
	_size = size
	_fov = fov
	if is_figure or video == null:
		_draw_figure()
	elif not is_live:
		request()


## Takes a new frame as soon as there is a good one.
func request() -> void:
	_wanted_since = Time.get_ticks_msec()
	_forget_packets()


func is_waiting() -> bool:
	return _wanted_since >= 0


## Everything that comes from the tracker while the editor is open.
func receive(packet: Protocol.Packet) -> void:
	if is_live:
		_follow(packet)
		return
	if is_figure and not is_waiting():
		request()
	if not is_waiting():
		if packet.type == Protocol.PacketType.HANDS and _taken_id >= 0:
			if absi(packet.frame_id - _taken_id) <= MAX_GAP:
				_use_hands(packet)
				_taken_id = -1
		return
	match packet.type:
		Protocol.PacketType.HANDS:
			_hands.append(packet)
			if _hands.size() > KEPT_FRAMES:
				_hands.pop_front()
		Protocol.PacketType.VIDEO:
			_videos.append(packet)
			if _videos.size() > KEPT_FRAMES:
				_videos.pop_front()
		Protocol.PacketType.MASK:
			_masks.append(packet)
			if _masks.size() > KEPT_FRAMES:
				_masks.pop_front()
		Protocol.PacketType.POSE:
			if Protocol.unpack_pose_found(packet.payload):
				_pose = packet
	if _videos.is_empty():
		return
	if _pose != null:
		var frame := _nearest(_videos, _pose.frame_id)
		var its_mask := _nearest(_masks, _pose.frame_id)
		if frame != null and its_mask != null:
			_take(frame, its_mask, _pose)
			return
	if Time.get_ticks_msec() - _wanted_since > PATIENCE_MS:
		var last: Protocol.Packet = _videos[-1]
		if _pose != null and _nearest(_videos, _pose.frame_id) != null:
			last = _nearest(_videos, _pose.frame_id)
		elif not _masks.is_empty() and _nearest(_videos, _masks[-1].frame_id) != null:
			last = _nearest(_videos, _masks[-1].frame_id)
		_take(last, _nearest(_masks, last.frame_id), _pose)


## The person covers this point of the picture (0..1).
func has_person(uv: Vector2) -> bool:
	if not Rect2(0, 0, 1, 1).has_point(uv):
		return false
	if mask_image == null:
		return true
	var at := ((uv - Vector2.ONE / 2.0) * crop + Vector2.ONE / 2.0) * Vector2(mask_image.get_size())
	return mask_image.get_pixelv(Vector2i(at).clamp(Vector2i.ZERO, mask_image.get_size() - Vector2i.ONE)).r > 0.5


## A frame is shown together with its mask. Without masks, for example when the graph does not ask
## for them, it is shown whole.
func _follow(packet: Protocol.Packet) -> void:
	var now := Time.get_ticks_msec()
	if now - _received_ms > PATIENCE_MS:
		_masked_ms = now  # after a break the first mask is still on its way
	_received_ms = now
	match packet.type:
		Protocol.PacketType.HANDS:
			# A hand that is gone leaves its objects where it was.
			if not is_figure:
				_use_hands(packet)
		Protocol.PacketType.VIDEO:
			if now - _masked_ms > PATIENCE_MS:
				_show(packet, null)
				return
			_videos.append(packet)
			if _videos.size() > KEPT_FRAMES:
				_videos.pop_front()
		Protocol.PacketType.MASK:
			_masked_ms = now
			var frame := _nearest(_videos, packet.frame_id)
			if frame != null:
				_videos = _videos.slice(_videos.find(frame) + 1)
				_show(frame, packet)
		Protocol.PacketType.POSE:
			# Without a face the objects stay where the head was.
			if not is_figure and Protocol.unpack_pose_found(packet.payload):
				pose = Protocol.unpack_pose_matrix(packet.payload)


func _forget_packets() -> void:
	_videos.clear()
	_masks.clear()
	_hands.clear()
	_pose = null
	_taken_id = -1


func _use_hands(packet: Protocol.Packet) -> void:
	var found := Protocol.unpack_hands(packet.payload)
	for side: String in found:
		if found[side].is_found:
			hands[side] = found[side].matrix


static func _nearest(list: Array[Protocol.Packet], frame_id: int) -> Protocol.Packet:
	var best: Protocol.Packet = null
	for packet in list:
		var gap := absi(packet.frame_id - frame_id)
		if gap <= MAX_GAP and (best == null or gap < absi(best.frame_id - frame_id)):
			best = packet
	return best


func _take(frame: Protocol.Packet, its_mask: Protocol.Packet, its_pose: Protocol.Packet) -> void:
	_wanted_since = -1
	var its_hands := _nearest(_hands, frame.frame_id)
	_forget_packets()
	_show(frame, its_mask)
	hands = _figure_hands(crop.y)
	if its_hands != null:
		_use_hands(its_hands)
	else:
		_taken_id = frame.frame_id
	# Without a face the objects on the head are still somewhere near.
	pose = Protocol.unpack_pose_matrix(its_pose.payload) if its_pose != null else _figure_pose(crop.y)


func _show(frame: Protocol.Packet, its_mask: Protocol.Packet) -> void:
	var image := Image.create_from_data(
		frame.width, frame.height, false, Image.FORMAT_RGB8, frame.payload
	)
	crop = GraphRunner.cover_crop(Vector2(image.get_size()), Vector2(_size))
	var visible := Vector2i((Vector2(image.get_size()) * crop).round())
	if visible != image.get_size():
		image = image.get_region(Rect2i((image.get_size() - visible) / 2, visible))
	EffectNode.update_texture(video, image)
	if its_mask == null:
		mask = null
		mask_image = null
	else:
		mask_image = Image.create_from_data(
			its_mask.width, its_mask.height, false, Image.FORMAT_R8, its_mask.payload
		)
		if mask == null:
			mask = ImageTexture.new()
		EffectNode.update_texture(mask, mask_image)
	if is_figure:
		pose = _figure_pose(crop.y)  # until a face is found
		hands = _figure_hands(crop.y)
	is_figure = false
	taken.emit()


func _draw_figure() -> void:
	is_figure = true
	crop = Vector2.ONE
	var width := roundi(FIGURE_HEIGHT * float(_size.x) / _size.y)
	video = ImageTexture.create_from_image(_draw(width, "#6d7480", "#a9b0ba", "#3a3f47"))
	mask_image = _draw(width, "#fff", "#fff", "#fff")
	mask_image.convert(Image.FORMAT_R8)
	mask = ImageTexture.create_from_image(mask_image)
	pose = _figure_pose(1.0)
	hands = _figure_hands(1.0)
	taken.emit()


static func _draw(width: int, body: String, head: String, face: String) -> Image:
	var image := Image.new()
	image.load_svg_from_string(FIGURE % [width, width / 2, body, head, face])
	var result := Image.create_empty(width, FIGURE_HEIGHT, false, Image.FORMAT_RGBA8)
	result.fill(Color.BLACK)
	result.blend_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i.ZERO)
	result.convert(Image.FORMAT_RGB8)
	return result


## The head of the figure: 15 cm are 196 of the 720 lines, the eyes are 50 lines above the middle.
func _figure_pose(visible_part: float) -> PackedFloat32Array:
	var per_cm := 196.0 / 15.0
	var distance := FIGURE_HEIGHT / per_cm / 2.0 / (tan(deg_to_rad(_fov) / 2.0) * visible_part)
	return PackedFloat32Array(
		[1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 22.0 / per_cm, -distance, 1]
	)


## Open palms at both sides of the head, as far from the camera. The left hand of the user is on the
## right of the picture.
func _figure_hands(visible_part: float) -> Dictionary:
	var result := {}
	for side in Protocol.HAND_SIDES:
		var matrix := _figure_pose(visible_part)
		matrix[12] = 22.0 if side == "left" else -22.0
		matrix[13] = -4.0
		result[side] = matrix
	return result
