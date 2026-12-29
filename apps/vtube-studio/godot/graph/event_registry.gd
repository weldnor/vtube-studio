class_name EventRegistry
extends RefCounted
## Causes, modes and actions of events described as data.
##
## Kinds of fields are those of `ParamSpec` and some more: "key" (see `KeyNames`), "object" and
## "camera" (ids in the scene of the field `scene`), "clip" (of the model in `object`), "node" (its
## id) and "values" (parameters of the node in `node`).

const GESTURES: Dictionary = {
	"palm": "Open palm",
	"point": "Pointing up",
	"victory": "Victory",
	"thumb_up": "Thumb up",
	"thumb_down": "Thumb down",
	"fist": "Fist",
	"pinch": "Pinch",
}
const HANDS: Dictionary = {"any": "Any", "left": "Left", "right": "Right", "both": "Both"}

## An instant cause has no end, so the mode "hold" does not fit it. `analysis` is what
## the tracker has to compute for it.
const TRIGGERS: Dictionary = {
	# An empty key is not chosen yet.
	"key":
	{
		"title": "Key",
		"fields":
		{
			"key": {"kind": "key", "default": ""},
			"global": {"kind": "bool", "default": false, "title": "Works in any app"},
		},
	},
	"smile":
	{
		"title": "Smile",
		"analysis": "expression",
		"fields": {"level": {"kind": "float", "default": 0.5, "min": 0.15, "max": 1.0}},
	},
	"mouth":
	{
		"title": "Open mouth",
		"analysis": "expression",
		"fields": {"level": {"kind": "float", "default": 0.6, "min": 0.15, "max": 1.0}},
	},
	"wink_left":
	{
		"title": "Wink with the left eye",
		"analysis": "expression",
		"fields": {"level": {"kind": "float", "default": 0.4, "min": 0.15, "max": 1.0}},
	},
	"wink_right":
	{
		"title": "Wink with the right eye",
		"analysis": "expression",
		"fields": {"level": {"kind": "float", "default": 0.4, "min": 0.15, "max": 1.0}},
	},
	"brows":
	{
		"title": "Raised eyebrows",
		"analysis": "expression",
		"fields": {"level": {"kind": "float", "default": 0.5, "min": 0.15, "max": 1.0}},
	},
	# Not from the tracker, see `Microphone`.
	"voice":
	{
		"title": "Loud voice",
		"analysis": "voice",
		"fields": {"level": {"kind": "float", "default": 0.7, "min": 0.15, "max": 1.0}},
	},
	"gesture":
	{
		"title": "Gesture",
		"analysis": "hands",
		"fields":
		{
			# The ends of the names of channels, see `Tracking.HAND`.
			"gesture": {"kind": "choice", "default": "thumb_up", "options": GESTURES},
			"hand": {"kind": "choice", "default": "any", "options": HANDS},
			"level": {"kind": "float", "default": 0.5, "min": 0.15, "max": 1.0},
			"hold": {
				"kind": "float", "default": 0.15, "min": 0.0, "max": 3.0, "title": "Hold, s",
			},
		},
	},
	"face_found": {"title": "Face appears", "analysis": "pose", "fields": {}},
	"face_lost": {"title": "Face is lost", "analysis": "pose", "fields": {}},
	"scene_shown":
	{
		"title": "Scene is shown",
		"is_instant": true,
		"fields": {"scene": {"kind": "scene", "default": ""}},
	},
	"timer":
	{
		"title": "Timer",
		"is_instant": true,
		"fields":
		{
			"period": {
				"kind": "float", "default": 60.0, "min": 0.1, "max": 86400.0, "title": "Every, s",
			},
		},
	},
	"signal":
	{
		"title": "Signal",
		"is_instant": true,
		"fields": {"name": {"kind": "text", "default": "signal"}},
	},
}

const MODES: Dictionary = {
	"once": "Once",
	"hold": "While it lasts",
	"timed": "For a time",
	"toggle": "Toggle",
}

const ACTIONS: Dictionary = {
	"object":
	{
		"title": "Show or hide an object",
		"fields":
		{
			"scene": {"kind": "scene", "default": ""},
			"object": {"kind": "object", "default": ""},
			"visible": {"kind": "bool", "default": true},
		},
	},
	"animation":
	{
		"title": "Play a clip",
		"fields":
		{
			"scene": {"kind": "scene", "default": ""},
			"object": {"kind": "object", "default": ""},
			"clip": {"kind": "clip", "default": ""},
		},
	},
	"pose":
	{
		"title": "Move an avatar",
		"fields":
		{
			"scene": {"kind": "scene", "default": ""},
			"object": {"kind": "object", "default": ""},
			"pose": {
				"kind": "pose", "default": "builtin:poses/wave.vrma", "title": "Pose or animation",
			},
			# Kept, it ends together with the event, as everything that an event changes.
			"play":
			{
				"kind": "choice", "default": "once",
				"options": {"once": "Once", "keep": "While the event is on"},
			},
		},
	},
	"camera":
	{
		"title": "Show a camera",
		"fields":
		{
			"scene": {"kind": "scene", "default": ""},
			"camera": {"kind": "camera", "default": ""},
		},
	},
	"scene":
	{"title": "Show a scene", "fields": {"scene": {"kind": "scene", "default": ""}}},
	"node":
	{
		"title": "Change a node",
		"fields":
		{
			"node": {"kind": "node", "default": ""},
			"values": {"kind": "values", "default": {}},
		},
	},
	"mute":
	{
		"title": "Mute or unmute a node",
		"fields":
		{
			"node": {"kind": "node", "default": ""},
			"muted": {"kind": "bool", "default": true},
		},
	},
	"sound":
	{
		"title": "Play a sound",
		"fields":
		{
			# An empty path is not chosen yet, and it is a mistake.
			"file": {"kind": "sound", "default": ""},
			"volume": {
				"kind": "float", "default": 0.0, "min": -60.0, "max": 12.0, "title": "Volume, dB",
			},
		},
	},
	"scene_sound":
	{
		"title": "Play or stop a Sound object",
		"fields":
		{
			"scene": {"kind": "scene", "default": ""},
			"object": {"kind": "object", "default": ""},
			"do": {"kind": "choice", "default": "play", "options": {"play": "Play", "stop": "Stop"}},
		},
	},
	"signal": {"title": "Send a signal", "fields": {"name": {"kind": "text", "default": "signal"}}},
}

## Fields of every event besides `id`, `trigger` and `actions`. An empty scene means any.
const FIELDS: Dictionary = {
	"name": {"kind": "text", "default": ""},
	"enabled": {"kind": "bool", "default": true},
	"scene": {"kind": "text", "default": ""},
	"mode": {"kind": "choice", "default": "once", "options": MODES},
	"time": {"kind": "float", "default": 5.0, "min": 0.1, "max": 3600.0, "title": "Time, s"},
}


static func can_hold(trigger: String) -> bool:
	return TRIGGERS.has(trigger) and not TRIGGERS[trigger].get("is_instant", false)


static func title(event: Dictionary) -> String:
	var name := str(event.get("name", "")).strip_edges()
	return name if name != "" else str(event.get("id", ""))


## What the tracker has to compute for the events.
static func analyses(events: Array) -> PackedStringArray:
	var result: PackedStringArray = []
	for event: Dictionary in events:
		var analysis: String = TRIGGERS[event["trigger"]["type"]].get("analysis", "")
		if not event["enabled"] or analysis == "":
			continue
		for name in Tracking.with_needed(analysis):
			if name not in result:
				result.append(name)
	return result
