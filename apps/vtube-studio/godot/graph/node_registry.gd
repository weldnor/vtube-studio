class_name NodeRegistry
extends RefCounted
## Node types described as data: ports, parameters, ranges and defaults.
##
## `kind` of a parameter is explained in `ParamSpec`.
## An `optional` input may stay without a link, unless the parameters need it.
## `video` may be transparent, then its colors are multiplied by alpha: (0, 0, 0, 0) is an empty place.
## A node that does not look at alpha sees black there.
## `max_count` limits how many nodes of the type one project may have, `analysis` names what
## the tracker must compute, `camera_only` marks an input that takes only the camera frame,
## `title` is the name for the user, `keywords` are other words that find the node, `category` groups
## nodes in the menu of the editor, `has_view` marks nodes that show a picture on the canvas.
## A color parameter with `pick` gets the eyedropper of the editor.

const TYPES: Dictionary = {
	"CameraSource":
	{
		"title": "Camera",
		"category": "Sources",
		"inputs": {},
		"outputs": {"video": "video"},
		"params":
		{
			"device": {"kind": "device", "default": 0},
			"fov": {"kind": "float", "default": 63.0, "min": 10.0, "max": 150.0},
			"pose_smoothing": {"kind": "float", "default": 0.5, "min": 0.0, "max": 1.0},
		},
		"max_count": 1,
	},
	"ImageSource":
	{
		"title": "Image",
		"category": "Sources",
		"inputs": {},
		"outputs": {"video": "video"},
		"params":
		{
			"image": {"kind": "image", "default": ""},
			"fit":
			{
				"kind": "choice",
				"default": "cover",
				"options": {"cover": "Cover", "contain": "Contain"},
			},
		},
	},
	"PersonMask":
	{
		"title": "Person mask",
		"category": "Analysis",
		"inputs": {"video": {"type": "video", "camera_only": true}},
		"outputs": {"mask": "mask"},
		"params":
		{
			"quality":
			{
				"kind": "choice",
				"default": "fast",
				"options": {"fast": "Fast", "accurate": "Accurate"},
			},
		},
		"analysis": "mask",
	},
	"ShapeMask":
	{
		"title": "Shape mask",
		"keywords": "rectangle ellipse circle oval gradient vignette area",
		"category": "Masks",
		"inputs": {},
		"outputs": {"mask": "mask"},
		"params":
		{
			"shape":
			{
				"kind": "choice",
				"default": "ellipse",
				"options": {"rectangle": "Rectangle", "ellipse": "Ellipse", "gradient": "Gradient"},
			},
			"center": {"kind": "vector2", "default": [0.5, 0.5], "min": 0.0, "max": 1.0},
			"size": {"kind": "vector2", "default": [0.5, 0.8], "min": 0.0, "max": 2.0},
			"angle": {"kind": "float", "default": 0.0, "min": -180.0, "max": 180.0},
			"softness": {"kind": "float", "default": 0.05, "min": 0.0, "max": 1.0},
			"invert": {"kind": "bool", "default": false},
		},
	},
	"AlphaMask":
	{
		"title": "Transparency mask",
		"keywords": "alpha opacity cutout picture",
		"category": "Masks",
		"inputs": {"video": {"type": "video"}},
		"outputs": {"mask": "mask"},
		"params": {"invert": {"kind": "bool", "default": false}},
	},
	"MaskInvert":
	{
		"title": "Invert mask",
		"keywords": "not reverse logic",
		"category": "Masks",
		"inputs": {"mask": {"type": "mask"}},
		"outputs": {"mask": "mask"},
		"params": {},
	},
	"MaskCombine":
	{
		"title": "Combine masks",
		"keywords": "and or subtract xor logic",
		"category": "Masks",
		"inputs": {"mask": {"type": "mask"}, "other": {"type": "mask"}},
		"outputs": {"mask": "mask"},
		"params":
		{
			"mode":
			{
				"kind": "choice",
				"default": "and",
				"options": {"and": "And", "or": "Or", "subtract": "Subtract", "xor": "Xor"},
			},
		},
	},
	"BackgroundBlur":
	{
		"title": "Background blur",
		"category": "Effects",
		"inputs": {"video": {"type": "video"}, "mask": {"type": "mask"}},
		"outputs": {"video": "video"},
		"params":
		{
			"radius": {"kind": "float", "default": 12.0, "min": 0.0, "max": 64.0},
			"feather": {"kind": "float", "default": 0.08, "min": 0.0, "max": 0.5},
		},
	},
	"Blend":
	{
		"title": "Blend",
		"category": "Effects",
		"inputs":
		{
			"video": {"type": "video"},
			"overlay": {"type": "video"},
			"mask": {"type": "mask", "optional": true},
		},
		"outputs": {"video": "video"},
		"params":
		{
			"mode":
			{
				"kind": "choice",
				"default": "normal",
				"options":
				{"normal": "Normal", "add": "Add", "multiply": "Multiply", "screen": "Screen"},
			},
			"opacity": {"kind": "float", "default": 1.0, "min": 0.0, "max": 1.0},
			"feather": {"kind": "float", "default": 0.08, "min": 0.0, "max": 0.5},
		},
	},
	"Transform":
	{
		"title": "Transform",
		"keywords": "move position scale size rotate crop picture in picture split",
		"category": "Effects",
		"inputs": {"video": {"type": "video"}},
		"outputs": {"video": "video"},
		"params":
		{
			"center": {"kind": "vector2", "default": [0.5, 0.5], "min": -2.0, "max": 3.0},
			"scale": {"kind": "float", "default": 1.0, "min": 0.01, "max": 10.0},
			"angle": {"kind": "float", "default": 0.0, "min": -180.0, "max": 180.0},
			"crop_x":
			{
				"kind": "vector2", "default": [0.0, 0.0], "min": 0.0, "max": 1.0,
				"title": "Crop left, right",
			},
			"crop_y":
			{
				"kind": "vector2", "default": [0.0, 0.0], "min": 0.0, "max": 1.0,
				"title": "Crop top, bottom",
			},
		},
	},
	"ColorSource":
	{
		"title": "Color",
		"keywords": "solid fill gradient background",
		"category": "Color",
		"inputs": {},
		"outputs": {"video": "video"},
		"params":
		{
			"fill":
			{
				"kind": "choice",
				"default": "solid",
				"options": {"solid": "Solid", "linear": "Linear gradient", "radial": "Radial gradient"},
			},
			"color": {"kind": "color", "default": "#1f3a46", "pick": true},
			"color_2": {"kind": "color", "default": "#0b1418", "pick": true},
			"angle": {"kind": "float", "default": 90.0, "min": 0.0, "max": 360.0},
			"center": {"kind": "vector2", "default": [0.5, 0.5], "min": 0.0, "max": 1.0},
			"radius": {"kind": "float", "default": 0.75, "min": 0.01, "max": 2.0},
		},
	},
	"ColorCorrection":
	{
		"title": "Color correction",
		"keywords": "grade exposure brightness contrast saturation gamma hue temperature white balance",
		"category": "Color",
		"inputs": {"video": {"type": "video"}, "mask": {"type": "mask", "optional": true}},
		"outputs": {"video": "video"},
		"params":
		{
			"exposure": {"kind": "float", "default": 0.0, "min": -4.0, "max": 4.0},
			"contrast": {"kind": "float", "default": 1.0, "min": 0.0, "max": 2.0},
			"saturation": {"kind": "float", "default": 1.0, "min": 0.0, "max": 2.0},
			"gamma": {"kind": "float", "default": 1.0, "min": 0.2, "max": 5.0},
			"hue": {"kind": "float", "default": 0.0, "min": -180.0, "max": 180.0},
			"temperature": {"kind": "float", "default": 0.0, "min": -1.0, "max": 1.0},
			"tint": {"kind": "float", "default": 0.0, "min": -1.0, "max": 1.0},
			"feather": {"kind": "float", "default": 0.08, "min": 0.0, "max": 0.5},
		},
	},
	"ApplyLut":
	{
		"title": "LUT",
		"keywords": "lookup table cube grade film look",
		"category": "Color",
		"inputs": {"video": {"type": "video"}, "mask": {"type": "mask", "optional": true}},
		"outputs": {"video": "video"},
		"params":
		{
			"lut": {"kind": "lut", "default": ""},
			"strength": {"kind": "float", "default": 1.0, "min": 0.0, "max": 1.0},
			"feather": {"kind": "float", "default": 0.08, "min": 0.0, "max": 0.5},
		},
	},
	"ColorKey":
	{
		"title": "Color key",
		"keywords": "chroma key green screen keyer",
		"category": "Color",
		"inputs": {"video": {"type": "video"}},
		"outputs": {"mask": "mask"},
		"params":
		{
			"color": {"kind": "color", "default": "#00b140", "pick": true},
			"similarity": {"kind": "float", "default": 0.2, "min": 0.0, "max": 1.0},
			"smoothness": {"kind": "float", "default": 0.08, "min": 0.0, "max": 0.5},
			"invert": {"kind": "bool", "default": true},
		},
	},
	"SceneRender":
	{
		"title": "Scene",
		"category": "3D",
		"inputs": {"video": {"type": "video"}, "mask": {"type": "mask", "optional": true}},
		"outputs": {"video": "video"},
		"params":
		{
			"scene": {"kind": "scene", "default": ""},
			"camera": {"kind": "scene_camera", "default": ""},
			"background":
			{
				"kind": "choice",
				"default": "scene",
				"options": {"scene": "As in the scene", "transparent": "Transparent"},
			},
			"overlays": {"kind": "bool", "default": true, "title": "Images and texts"},
			"resolution":
			{
				"kind": "choice",
				"default": "full",
				"options": {"full": "Full", "half": "Half", "quarter": "Quarter"},
			},
		},
		# Only when the scene has a head, see `Project.analyses`.
		"analysis": "pose",
	},
	"VideoPreview":
	{
		"title": "Video preview",
		"category": "Previews",
		"inputs": {"video": {"type": "video"}},
		"outputs": {"video": "video"},
		"params": {"mirror": {"kind": "bool", "default": true}},
		"has_view": true,
	},
	"MaskPreview":
	{
		"title": "Mask preview",
		"category": "Previews",
		"inputs": {"mask": {"type": "mask"}},
		"outputs": {"mask": "mask"},
		"params": {"mirror": {"kind": "bool", "default": true}},
		"has_view": true,
	},
	# The result of the project: the preview and the outputs of `Session` get the same picture.
	"Output":
	{
		"title": "Output",
		"category": "Outputs",
		"keywords": "preview virtual camera",
		"inputs": {"video": {"type": "video"}},
		"outputs": {},
		"params":
		{
			"mirror_preview": {"kind": "bool", "default": true},
			"mirror_output": {"kind": "bool", "default": false},
		},
		"max_count": 1,
	},
}


static func title(type: String) -> String:
	return TYPES[type]["title"]


## Types whose title, name or keywords contain the text, in menu order.
static func search(text: String) -> PackedStringArray:
	var wanted := text.strip_edges().to_lower()
	var result: PackedStringArray = []
	for type: String in TYPES:
		var words := "%s\n%s\n%s" % [title(type), type, TYPES[type].get("keywords", "")]
		if wanted == "" or wanted in words.to_lower():
			result.append(type)
	return result


static func has_view(type: String) -> bool:
	return TYPES.has(type) and TYPES[type].get("has_view", false)


## Video or a mask goes through a muted node unchanged.
static func can_mute(type: String) -> bool:
	return pass_port(type) != ""


## The port, the same for the input and the output, that goes through the node when it is muted.
## Empty when there is none.
static func pass_port(type: String) -> String:
	if TYPES.has(type):
		for port: String in ["video", "mask"]:
			if TYPES[type]["inputs"].has(port) and TYPES[type]["outputs"].has(port):
				return port
	return ""


## Checks the types of a link between known node types. Returns error texts.
static func check_link(
	source_type: String, output: String, target_type: String, input: String
) -> PackedStringArray:
	var problems: PackedStringArray = []
	var outputs: Dictionary = TYPES[source_type]["outputs"]
	var inputs: Dictionary = TYPES[target_type]["inputs"]
	if not outputs.has(output):
		problems.append("%s has no output '%s'" % [source_type, output])
	if not inputs.has(input):
		problems.append("%s has no input '%s'" % [target_type, input])
	if not problems.is_empty():
		return problems
	var spec: Dictionary = inputs[input]
	if outputs[output] != spec["type"]:
		problems.append(
			"expects %s on input '%s', but gets %s" % [spec["type"], input, outputs[output]]
		)
	elif spec.get("camera_only", false) and source_type != "CameraSource":
		problems.append("analysis nodes must be connected directly to CameraSource")
	return problems
