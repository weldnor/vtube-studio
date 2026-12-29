class_name SceneRegistry
extends RefCounted
## Types of scene objects and the fields of a scene, described as data, see `ParamSpec`.
##
## Objects in 3D are placed in centimetres: +X right in the image, +Y up, +Z to the viewer.
## Images and texts lie over the frame, in percent of its height from the centre: +X right, +Y up.
## Positions, rotations and scales are relative to the parent. An empty `parent` is the scene.

const RANGE_CM := 10000.0
const POSITION := {
	"kind": "vector3", "default": [0.0, 0.0, 0.0], "min": -RANGE_CM, "max": RANGE_CM,
	"title": "Position, cm",
}
const ROTATION := {
	"kind": "vector3", "default": [0.0, 0.0, 0.0], "min": -360.0, "max": 360.0,
	"title": "Rotation, degrees",
}
const POSITION_2D := {
	"kind": "vector2", "default": [0.0, 0.0], "min": -1000.0, "max": 1000.0,
	"title": "Position, % of frame height",
}
const ROTATION_2D := {
	"kind": "float", "default": 0.0, "min": -360.0, "max": 360.0, "title": "Rotation, degrees",
}
## One number: with different scales along the axes a rotated child would be skewed.
const SCALE := {"kind": "float", "default": 1.0, "min": 0.001, "max": 1000.0}

## What moves the object or the scene, see `ScriptHost`.
const SCRIPT := {"kind": "script", "default": ""}

## Fields of an avatar that only scripts change and no project has: this and the name of a bone, as in
## `SkeletonProfileHumanoid`. The turn is added to everything that the bone does.
const BONE := "bone:"
const BONE_TURN := {"kind": "vector3", "default": [0.0, 0.0, 0.0], "min": -36000.0, "max": 36000.0}

## Every type also has the fields of `COMMON`. `is_flat` marks objects that lie over the frame,
## `moves` gives the type the fields of `MOTION`. `is_logic` marks objects without a picture and a
## place: `SceneRuntime` does not know them.
const TYPES: Dictionary = {
	"model":
	{
		"title": "Model",
		"is_flat": false,
		"moves": true,
		"fields":
		{
			"position": POSITION,
			"rotation": ROTATION,
			"scale": SCALE,
			"model": {"kind": "model", "default": ""},
			"animation": {"kind": "animation", "default": ""},
			"play":
			{
				"kind": "choice",
				"default": "loop",
				"options": {"loop": "In a loop", "once": "Once when shown", "event": "Only by an event"},
			},
			"speed": {"kind": "float", "default": 1.0, "min": 0.0, "max": 10.0},
		},
	},
	# A character that follows the face and the hands, see `SceneAvatar`.
	"avatar":
	{
		"title": "Avatar",
		"is_flat": false,
		"fields":
		{
			"position": POSITION,
			"rotation": ROTATION,
			"scale": SCALE,
			"avatar": {"kind": "avatar", "default": "builtin:avatars/godette.vrm"},
			# The common emotions, and the own expressions of the file, see `AvatarFace.own`.
			"expression":
			{
				"kind": "expression",
				"default": "none",
				"options":
				{
					"none": "None", "happy": "Happy", "angry": "Angry", "sad": "Sad",
					"relaxed": "Relaxed", "surprised": "Surprised",
				},
			},
			# What moves the mouth. Only the user turns the microphone on, so it is not the default.
			"mouth":
			{
				"kind": "choice",
				"default": "camera",
				"options": {
					"camera": "Camera", "voice": "Microphone", "both": "Camera and microphone",
				},
			},
			# The character keeps it and follows the user on top of it. An animation is repeated.
			"pose": {
				"kind": "pose", "default": "", "optional": true, "title": "Pose or animation",
			},
			"strength": {
				"kind": "float", "default": 1.0, "min": 0.0, "max": 2.0,
				"title": "Strength of movements",
			},
			"hands": {"kind": "bool", "default": true, "title": "Arms follow your hands"},
			"physics": {"kind": "bool", "default": true},
			# Materials of characters cannot be half transparent.
			"appear":
			{
				"kind": "choice",
				"default": "pop",
				"options": {"none": "At once", "pop": "Pop", "drop": "Drop"},
			},
			"appear_time": {
				"kind": "float", "default": 0.2, "min": 0.0, "max": 10.0, "title": "Appear time, s",
			},
		},
	},
	"light":
	{
		"title": "Light",
		"is_flat": false,
		"fields":
		{
			"position": POSITION,
			"rotation": ROTATION,
			"scale": SCALE,
			"kind":
			{
				"kind": "choice",
				"default": "point",
				"options": {"directional": "Directional", "point": "Point", "spot": "Spot"},
			},
			"color": {"kind": "color", "default": "#ffffff"},
			"energy": {"kind": "float", "default": 1.0, "min": 0.0, "max": 16.0},
		},
	},
	"camera":
	{
		"title": "Camera",
		"is_flat": false,
		"fields":
		{
			"position": POSITION,
			"rotation": ROTATION,
			"scale": SCALE,
			"fov": {
				"kind": "float", "default": 63.0, "min": 5.0, "max": 150.0, "title": "Field of view",
			},
		},
	},
	"webcam":
	{
		"title": "Webcam",
		"is_flat": false,
		"fields":
		{
			"position": POSITION,
			"rotation": ROTATION,
			"scale": SCALE,
			"height": {
				"kind": "float", "default": 75.0, "min": 1.0, "max": 1000.0, "title": "Height, cm",
			},
		},
	},
	# The tracker places it.
	"head":
	{
		"title": "Head",
		"is_flat": false,
		"fields":
		{
			"hide_after":
			{
				"kind": "float", "default": 0.5, "min": 0.0, "max": 60.0,
				"title": "Hide after the face is lost, s",
			},
		},
	},
	# The tracker places it too: the centre of the palm, +Y to the fingers, +Z out of the palm.
	"hand":
	{
		"title": "Hand",
		"is_flat": false,
		"fields":
		{
			"side":
			{
				"kind": "choice",
				"default": "right",
				"options": {"left": "Left", "right": "Right"},
			},
			"hide_after":
			{
				"kind": "float", "default": 0.5, "min": 0.0, "max": 60.0,
				"title": "Hide after the hand is lost, s",
			},
		},
	},
	"particles":
	{
		"title": "Particles",
		"is_flat": false,
		"moves": true,
		"fields":
		{
			"position": POSITION,
			"rotation": ROTATION,
			"scale": SCALE,
			"image": {"kind": "image", "default": "builtin:particles/snowflake.png"},
			"amount": {
				"kind": "int", "default": 1500, "min": 0, "max": SceneParticles.MAX_AMOUNT,
			},
			"size": {
				"kind": "float", "default": 2.0, "min": 0.1, "max": 100.0, "title": "Size, cm",
			},
			# Below zero they rise.
			"speed": {
				"kind": "float", "default": 30.0, "min": -1000.0, "max": 1000.0,
				"title": "Falling speed, cm/s",
			},
			"spin": {
				"kind": "float", "default": 45.0, "min": 0.0, "max": 1000.0,
				"title": "Spin, degrees/s",
			},
			"sway": {
				"kind": "float", "default": 4.0, "min": 0.0, "max": 100.0, "title": "Sway, cm",
			},
			"area": {
				"kind": "vector3", "default": [360.0, 220.0, 170.0], "min": 1.0, "max": RANGE_CM,
				"title": "Area, cm",
			},
		},
	},
	"image":
	{
		"title": "Image",
		"is_flat": true,
		"moves": true,
		"fields":
		{
			"position": POSITION_2D,
			"rotation": ROTATION_2D,
			"scale": SCALE,
			"image": {"kind": "image", "default": ""},
			"height": {
				"kind": "float", "default": 12.0, "min": 0.1, "max": 1000.0,
				"title": "Height, % of frame",
			},
		},
	},
	"text":
	{
		"title": "Text",
		"is_flat": true,
		"moves": true,
		"fields":
		{
			"position": POSITION_2D,
			"rotation": ROTATION_2D,
			"scale": SCALE,
			"text": {"kind": "text", "default": "Text"},
			"size": {
				"kind": "float", "default": 8.0, "min": 0.1, "max": 200.0,
				"title": "Size, % of frame",
			},
			"color": {"kind": "color", "default": "#ffffff"},
		},
	},
	# See `SceneTimers`.
	"timer":
	{
		"title": "Timer",
		"is_flat": false,
		"is_logic": true,
		"fields":
		{
			"wait_time": {
				"kind": "float", "default": 1.0, "min": 0.05, "max": 86400.0,
				"title": "Wait time, s",
			},
			"one_shot": {"kind": "bool", "default": false},
			"autostart": {"kind": "bool", "default": false},
		},
	},
	# See `SceneSounds`.
	"sound":
	{
		"title": "Sound",
		"is_flat": false,
		"is_logic": true,
		"fields":
		{
			# An empty path is not chosen yet: silence.
			"file": {"kind": "sound", "default": ""},
			"volume": {
				"kind": "float", "default": 0.0, "min": -60.0, "max": 12.0, "title": "Volume, dB",
			},
			"loop": {"kind": "bool", "default": false},
			"autostart": {"kind": "bool", "default": true, "title": "Play when the scene is shown"},
			"fade_in": {
				"kind": "float", "default": 0.0, "min": 0.0, "max": 60.0, "title": "Fade in, s",
			},
			"fade_out": {
				"kind": "float", "default": 0.5, "min": 0.0, "max": 60.0, "title": "Fade out, s",
			},
		},
	},
}

const COMMON: Dictionary = {
	"name": {"kind": "text", "default": ""},
	"parent": {"kind": "text", "default": ""},
	"visible": {"kind": "bool", "default": true},
	"script": SCRIPT,
	# Fields that follow the face or a hand, see `ObjectLinks`.
	"links": {"kind": "links", "default": []},
}

## How an object moves without clips. The strength is degrees for "sway", centimetres (percent of the
## frame for images and texts) for "bob" and percent of the size for "pulse"; "spin" does not use it.
const MOTION: Dictionary = {
	"motion":
	{
		"kind": "choice",
		"default": "none",
		"options": {"none": "None", "sway": "Sway", "bob": "Bob", "spin": "Spin", "pulse": "Pulse"},
	},
	"motion_amount": {
		"kind": "float", "default": 10.0, "min": 0.0, "max": 100.0, "title": "Motion strength",
	},
	"motion_period": {
		"kind": "float", "default": 2.0, "min": 0.1, "max": 60.0, "title": "Motion period, s",
	},
	"appear":
	{
		"kind": "choice",
		"default": "fade",
		"options": {"none": "At once", "fade": "Fade", "pop": "Pop", "drop": "Drop"},
	},
	"appear_time": {
		"kind": "float", "default": 0.2, "min": 0.0, "max": 10.0, "title": "Appear time, s",
	},
}

## Fields of the scene itself, besides "id" and "objects".
const SCENE_FIELDS: Dictionary = {
	"name": {"kind": "text", "default": ""},
	"camera": {"kind": "text", "default": ""},
	# How long the picture moves to another camera. Zero: it jumps.
	"camera_time": {
		"kind": "float", "default": 0.0, "min": 0.0, "max": 60.0, "title": "Camera move time, s",
	},
	"background": {"kind": "background", "default": "video"},
	"ambient": {
		"kind": "float", "default": 0.5, "min": 0.0, "max": 4.0, "title": "Ambient light",
	},
	"script": SCRIPT,
}


static var _bones: PackedStringArray = []


## Every field of the type: field -> description. Empty for an unknown type.
static func fields(type: String) -> Dictionary:
	if not TYPES.has(type):
		return {}
	var result: Dictionary = COMMON.merged(TYPES[type]["fields"])
	if is_logic(type):
		result.erase("visible")
		result.erase("links")
	else:
		result["links"] = {"kind": "links", "default": [], "type": type}
	return result.merged(MOTION) if TYPES[type].get("moves", false) else result


## The description of one field, faster than all of them.
static func field(type: String, name: String) -> Dictionary:
	var own: Dictionary = TYPES[type]["fields"]
	return own.get(name, COMMON.get(name, MOTION.get(name, {})))


## Names of the bones that a character may have.
static func bones() -> PackedStringArray:
	if _bones.is_empty():
		var profile := SkeletonProfileHumanoid.new()
		for i in profile.bone_size:
			if profile.get_bone_name(i) != &"Root":
				_bones.append(profile.get_bone_name(i))
	return _bones


## Whether it is one of the fields of `BONE`.
static func is_bone(type: String, name: String) -> bool:
	return type == "avatar" and name.begins_with(BONE) and name.trim_prefix(BONE) in bones()


static func title(type: String) -> String:
	return TYPES[type]["title"] if TYPES.has(type) else type


static func is_flat(type: String) -> bool:
	return TYPES.has(type) and TYPES[type]["is_flat"]


## Whether the tracker places the object, so it has no place of its own.
static func is_tracked(type: String) -> bool:
	return type in ["head", "hand"]


static func is_logic(type: String) -> bool:
	return TYPES.has(type) and TYPES[type].get("is_logic", false)


## Why an object of the type cannot be a child of `parent_type`, or an empty string.
## An empty parent type is the scene.
static func check_parent(type: String, parent_type: String) -> String:
	if type == "head" and parent_type not in ["webcam", "avatar"]:
		return "a head must be inside of a Webcam or an Avatar object"
	if type == "hand" and parent_type not in ["webcam", "avatar"]:
		return "a hand must be inside of a Webcam or an Avatar object"
	if is_logic(parent_type):
		return "nothing can be inside of a %s object" % title(parent_type)
	if is_logic(type):
		return ""
	if parent_type != "" and is_flat(type) != is_flat(parent_type):
		return "images and texts cannot be mixed with 3D objects in one branch"
	return ""


## Distance from which a camera sees exactly this height, in the same units.
static func fit_distance(height: float, fov: float) -> float:
	return height / 2.0 / tan(deg_to_rad(fov) / 2.0)


## A camera, a person who fills the frame, and their head: the picture is the video itself.
static func new_scene(id: String, name: String) -> Dictionary:
	var fov: float = TYPES["camera"]["fields"]["fov"]["default"]
	var height: float = TYPES["webcam"]["fields"]["height"]["default"]
	var distance := snappedf(fit_distance(height, fov), 0.0001)
	return {
		"id": id,
		"name": name,
		"camera": "camera",
		"objects":
		[
			{
				"id": "camera", "type": "camera", "name": "Camera",
				"position": [0.0, 0.0, distance], "fov": fov,
			},
			{"id": "you", "type": "webcam", "name": "You", "height": height},
			{"id": "head", "type": "head", "name": "Head", "parent": "you"},
		],
	}
