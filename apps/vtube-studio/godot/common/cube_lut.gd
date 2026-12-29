class_name CubeLut
extends RefCounted
## A 3D color table from an Adobe / Resolve `.cube` file.
##
## Entries go with red changing fastest, then green, then blue. In the texture red is x,
## green is y and blue is the depth.

const MIN_SIZE := 2
const MAX_SIZE := 128

## Null when the file could not be read, then `error` says why.
var texture: ImageTexture3D
var size := 0
var domain_min := Vector3.ZERO
var domain_max := Vector3.ONE
var error := ""


static func load_file(path: String) -> CubeLut:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		var result := CubeLut.new()
		result.error = "cannot open '%s'" % path
		return result
	var text := file.get_as_text()
	file.close()
	return parse(text)


## Reads the text of a `.cube` file. Errors name the line, counting from 1.
static func parse(text: String) -> CubeLut:
	var result := CubeLut.new()
	var values := PackedFloat32Array()
	var lines := text.split("\n")
	var last_line := 0
	for i in lines.size():
		var line := lines[i].replace("\t", " ").strip_edges()
		if line == "" or line.begins_with("#"):
			continue
		var number := i + 1
		var words := line.split(" ", false)
		var keyword := words[0]
		if keyword == "TITLE":
			continue
		if keyword == "LUT_1D_SIZE":
			return result._fail(number, "1D tables are not supported, use a 3D table")
		if keyword == "LUT_3D_SIZE":
			if words.size() != 2 or not words[1].is_valid_int():
				return result._fail(number, "LUT_3D_SIZE must be one whole number")
			result.size = words[1].to_int()
			if result.size < MIN_SIZE or result.size > MAX_SIZE:
				return result._fail(
					number,
					(
						"LUT_3D_SIZE is %d, but must be between %d and %d"
						% [result.size, MIN_SIZE, MAX_SIZE]
					)
				)
			continue
		if keyword in ["DOMAIN_MIN", "DOMAIN_MAX"]:
			var bound: Variant = _vector(words, 1)
			if bound == null:
				return result._fail(number, "%s must have three numbers" % keyword)
			if keyword == "DOMAIN_MIN":
				result.domain_min = bound
			else:
				result.domain_max = bound
			continue
		var entry: Variant = _vector(words, 0)
		if entry == null:
			return result._fail(number, "expected three numbers, got '%s'" % line)
		if result.size == 0:
			return result._fail(number, "LUT_3D_SIZE must come before the table")
		var color: Vector3 = entry
		values.append(color.x)
		values.append(color.y)
		values.append(color.z)
		last_line = number
	if result.size == 0:
		return result._fail(lines.size(), "the file has no LUT_3D_SIZE")
	var expected := result.size * result.size * result.size
	if values.size() != expected * 3:
		return result._fail(
			last_line,
			(
				"LUT_3D_SIZE %d needs %d entries, but the table has %d"
				% [result.size, expected, values.size() / 3]
			)
		)
	for axis in 3:
		if result.domain_max[axis] <= result.domain_min[axis]:
			return result._fail(last_line, "DOMAIN_MAX must be larger than DOMAIN_MIN")
	result._make_texture(values)
	return result


## Exactly three numbers from `start` to the end of the words as a vector, or null.
static func _vector(words: PackedStringArray, start: int) -> Variant:
	if words.size() != start + 3:
		return null
	for k in range(start, start + 3):
		if not words[k].is_valid_float():
			return null
	return Vector3(words[start].to_float(), words[start + 1].to_float(), words[start + 2].to_float())


func _fail(line: int, text: String) -> CubeLut:
	error = "line %d: %s" % [line, text]
	texture = null
	return self


func _make_texture(values: PackedFloat32Array) -> void:
	var images: Array[Image] = []
	for b in size:
		var image := Image.create_empty(size, size, false, Image.FORMAT_RGBAH)
		for g in size:
			for r in size:
				var i := ((b * size + g) * size + r) * 3
				image.set_pixel(r, g, Color(values[i], values[i + 1], values[i + 2]))
		images.append(image)
	texture = ImageTexture3D.new()
	var status := texture.create(Image.FORMAT_RGBAH, size, size, size, false, images)
	if status != OK:
		texture = null
		error = "cannot make a texture of the table"
