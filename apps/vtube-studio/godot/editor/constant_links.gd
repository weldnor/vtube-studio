class_name ConstantLinks
extends Control
## Makes the links into constant inputs dashed: nothing flows through them, see `NodeRegistry`. `GraphEdit`
## draws only whole lines, so this draws gaps over them, under the nodes.

const DASH := 9.0
const GAP := 7.0
const EXTRA_WIDTH := 3.0  # the edge of a line is smoothed

## Lines in points of the graph view: Array of PackedVector2Array.
var lines: Array = []

var _find_lines: Callable
var _width := 2.0


func _init(find_lines: Callable, width: float) -> void:
	_find_lines = find_lines
	_width = width + EXTRA_WIDTH
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## The nodes and the canvas move without telling, so it looks in every frame.
func _process(_delta: float) -> void:
	var now: Array = _find_lines.call()
	if now != lines:
		lines = now
		queue_redraw()


func _draw() -> void:
	for line: PackedVector2Array in lines:
		for gap in gaps(line):
			draw_polyline(gap, AppTheme.CANVAS, _width)


## Pieces of the line, `GAP` long, with `DASH` between them.
static func gaps(line: PackedVector2Array) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	var piece := PackedVector2Array()
	var left := DASH
	var is_gap := false
	for i in range(1, line.size()):
		var from := line[i - 1]
		var length := from.distance_to(line[i])
		var direction := from.direction_to(line[i])
		while length >= left:
			from += direction * left
			length -= left
			if is_gap:
				piece.append(from)
				result.append(piece)
			piece = PackedVector2Array([from])
			is_gap = not is_gap
			left = GAP if is_gap else DASH
		left -= length
		piece.append(line[i])
	return result
