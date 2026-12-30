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
## Sound flows, but the outputs in `constants` are known as a whole. An input with `constant` takes only
## them; the other inputs take both.
## A color parameter with `pick` gets the eyedropper of the editor.
## Numbers of sound nodes can follow channels, see `NodeLinks`.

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
	# Sound. These nodes make audio buses instead of pictures, see `AudioGraphRunner`.
	"AudioMicrophone":
	{
		"title": "Microphone",
		"keywords": "voice sound input",
		"category": "Sound",
		"inputs": {},
		"outputs": {"audio": "audio"},
		"params": {},
		"max_count": 1,
	},
	"AudioSounds":
	{
		"title": "Sounds",
		"keywords": "sound player event script music",
		"category": "Sound",
		"inputs": {},
		"outputs": {"audio": "audio"},
		"params":
		{
			"volume": {"kind": "float", "default": 0.0, "min": -60.0, "max": 12.0, "title": "Volume, dB"},
		},
		"max_count": 1,
	},
	# Dropped files become this node. The button on it plays the file without saving anything.
	"AudioFile":
	{
		"title": "Sound file",
		"keywords": "import music track wav mp3 ogg player",
		"category": "Sound",
		"inputs": {},
		"outputs": {"audio": "audio"},
		"constants": ["audio"],
		"params":
		{
			# Without a file the node is silent: the user chooses or records one later.
			"file": {"kind": "sound", "default": "", "may_be_empty": true},
			"volume": {"kind": "float", "default": 0.0, "min": -60.0, "max": 12.0, "title": "Volume, dB"},
			"loop": {"kind": "bool", "default": false},
			"plays":
			{
				"kind": "choice",
				"default": "button",
				"options": {"button": "By the button", "always": "All the time"},
			},
		},
	},
	# Shows the sound and lets the user, and nobody else, hear it. Listening is not saved.
	"AudioPreview":
	{
		"title": "Sound preview",
		"keywords": "listen waveform meter headphones solo",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params": {},
	},
	# Writes the sound of this place to a WAV file, by the button on the node.
	"AudioRecorder":
	{
		"title": "Sound recording",
		"keywords": "record take wav capture",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params": {},
	},
	"AudioMix":
	{
		"title": "Mix",
		"keywords": "mixer volume add",
		"category": "Sound",
		"inputs": {
			"a": {"type": "audio", "optional": true},
			"b": {"type": "audio", "optional": true},
			"c": {"type": "audio", "optional": true},
			"d": {"type": "audio", "optional": true},
		},
		"outputs": {"audio": "audio"},
		"params":
		{
			"volume_a": {"kind": "float", "default": 0.0, "min": -60.0, "max": 12.0, "title": "Volume a, dB"},
			"volume_b": {"kind": "float", "default": 0.0, "min": -60.0, "max": 12.0, "title": "Volume b, dB"},
			"volume_c": {"kind": "float", "default": 0.0, "min": -60.0, "max": 12.0, "title": "Volume c, dB"},
			"volume_d": {"kind": "float", "default": 0.0, "min": -60.0, "max": 12.0, "title": "Volume d, dB"},
		},
	},
	"AudioGate":
	{
		"title": "Noise gate",
		"keywords": "silence background noise",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params":
		{
			"threshold": {"kind": "float", "default": 9.0, "min": 0.0, "max": 40.0, "title": "Over noise, dB"},
			"attack": {"kind": "float", "default": 5.0, "min": 1.0, "max": 100.0, "title": "Attack, ms"},
			"release": {"kind": "float", "default": 150.0, "min": 10.0, "max": 1000.0, "title": "Release, ms"},
			"reduction": {"kind": "float", "default": -60.0, "min": -80.0, "max": 0.0, "title": "Reduction, dB"},
		},
	},
	"AudioEq":
	{
		"title": "Equalizer",
		"keywords": "eq bass treble tone",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params":
		{
			"gain_32": {"kind": "float", "default": 0.0, "min": -24.0, "max": 24.0, "title": "32 Hz, dB"},
			"gain_100": {"kind": "float", "default": 0.0, "min": -24.0, "max": 24.0, "title": "100 Hz, dB"},
			"gain_320": {"kind": "float", "default": 0.0, "min": -24.0, "max": 24.0, "title": "320 Hz, dB"},
			"gain_1000": {"kind": "float", "default": 0.0, "min": -24.0, "max": 24.0, "title": "1 kHz, dB"},
			"gain_3200": {"kind": "float", "default": 0.0, "min": -24.0, "max": 24.0, "title": "3.2 kHz, dB"},
			"gain_10000": {"kind": "float", "default": 0.0, "min": -24.0, "max": 24.0, "title": "10 kHz, dB"},
		},
	},
	"AudioLowPass":
	{
		"title": "Low-pass filter",
		"keywords": "filter muffled",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params":
		{
			"cutoff": {"kind": "float", "default": 8000.0, "min": 20.0, "max": 20000.0, "title": "Cutoff, Hz"},
			"resonance": {"kind": "float", "default": 0.5, "min": 0.0, "max": 1.0},
		},
	},
	"AudioHighPass":
	{
		"title": "High-pass filter",
		"keywords": "filter rumble low cut",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params":
		{
			"cutoff": {"kind": "float", "default": 100.0, "min": 20.0, "max": 20000.0, "title": "Cutoff, Hz"},
			"resonance": {"kind": "float", "default": 0.5, "min": 0.0, "max": 1.0},
		},
	},
	"AudioCompressor":
	{
		"title": "Compressor",
		"keywords": "loudness dynamics",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params":
		{
			"threshold": {"kind": "float", "default": -18.0, "min": -60.0, "max": 0.0, "title": "Threshold, dB"},
			"ratio": {"kind": "float", "default": 4.0, "min": 1.0, "max": 48.0},
			"gain": {"kind": "float", "default": 0.0, "min": -20.0, "max": 20.0, "title": "Gain, dB"},
			"attack": {"kind": "float", "default": 5.0, "min": 0.02, "max": 50.0, "title": "Attack, ms"},
			"release": {"kind": "float", "default": 250.0, "min": 20.0, "max": 2000.0, "title": "Release, ms"},
		},
	},
	"AudioLimiter":
	{
		"title": "Limiter",
		"keywords": "clipping loudness",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params":
		{
			"ceiling": {"kind": "float", "default": -0.3, "min": -24.0, "max": 0.0, "title": "Ceiling, dB"},
			"gain": {"kind": "float", "default": 0.0, "min": -24.0, "max": 24.0, "title": "Gain, dB"},
			"release": {"kind": "float", "default": 100.0, "min": 10.0, "max": 1000.0, "title": "Release, ms"},
		},
	},
	"AudioReverb":
	{
		"title": "Reverb",
		"keywords": "room hall echo",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params":
		{
			"room_size": {"kind": "float", "default": 0.8, "min": 0.0, "max": 1.0},
			"damping": {"kind": "float", "default": 0.5, "min": 0.0, "max": 1.0},
			"spread": {"kind": "float", "default": 1.0, "min": 0.0, "max": 1.0},
			"dry": {"kind": "float", "default": 1.0, "min": 0.0, "max": 1.0},
			"wet": {"kind": "float", "default": 0.3, "min": 0.0, "max": 1.0},
		},
	},
	"AudioDelay":
	{
		"title": "Delay",
		"keywords": "echo repeat",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params":
		{
			"time": {"kind": "float", "default": 250.0, "min": 1.0, "max": 1500.0, "title": "Time, ms"},
			"level": {"kind": "float", "default": -6.0, "min": -60.0, "max": 0.0, "title": "Level, dB"},
			"feedback": {"kind": "float", "default": -60.0, "min": -60.0, "max": -3.0, "title": "Feedback, dB"},
		},
	},
	"AudioChorus":
	{
		"title": "Chorus",
		"keywords": "voices thick",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params":
		{
			"rate": {"kind": "float", "default": 1.0, "min": 0.1, "max": 20.0, "title": "Rate, Hz"},
			"depth": {"kind": "float", "default": 2.0, "min": 0.0, "max": 20.0, "title": "Depth, ms"},
			"dry": {"kind": "float", "default": 1.0, "min": 0.0, "max": 1.0},
			"wet": {"kind": "float", "default": 0.5, "min": 0.0, "max": 1.0},
		},
	},
	"AudioDistortion":
	{
		"title": "Distortion",
		"keywords": "overdrive radio clip",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params":
		{
			"mode":
			{
				"kind": "choice",
				"default": "overdrive",
				"options":
				{
					"clip": "Clip", "atan": "Soft clip", "lofi": "Lo-fi", "overdrive": "Overdrive",
					"waveshape": "Wave shape",
				},
			},
			"drive": {"kind": "float", "default": 0.3, "min": 0.0, "max": 1.0},
			"keep_highs":
			{
				"kind": "float", "default": 16000.0, "min": 1.0, "max": 20500.0,
				"title": "Keep highs, Hz",
			},
			"gain": {"kind": "float", "default": 0.0, "min": -60.0, "max": 24.0, "title": "Gain, dB"},
		},
	},
	"AudioPitchShift":
	{
		"title": "Pitch shift",
		"keywords": "voice high low semitones",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params":
		{
			"semitones": {"kind": "float", "default": 0.0, "min": -12.0, "max": 12.0},
			"quality":
			{
				"kind": "choice",
				"default": "best",
				"options": {"fast": "Low latency", "best": "Best sound"},
			},
		},
	},
	# These two need the library of addons/voice_dsp, see `AudioEffects.is_available`.
	"AudioFormantShift":
	{
		"title": "Formant shift",
		"keywords": "voice timbre child giant gender",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params": {"semitones": {"kind": "float", "default": 0.0, "min": -12.0, "max": 12.0}},
	},
	"AudioRobot":
	{
		"title": "Robot",
		"keywords": "voice ring modulation machine",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params":
		{
			"frequency":
			{
				"kind": "float", "default": 50.0, "min": 10.0, "max": 1000.0,
				"title": "Frequency, Hz",
			},
			"mix": {"kind": "float", "default": 1.0, "min": 0.0, "max": 1.0},
		},
	},
	# Another process removes the noise, see `DenoiseLink`.
	"AudioDenoise":
	{
		"title": "Noise removal",
		"keywords": "voice noise suppression cancellation denoise background keyboard mouse knocks ai neural",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {"audio": "audio"},
		"params": {"amount": {"kind": "float", "default": 1.0, "min": 0.0, "max": 1.0}},
		"max_count": 1,
	},
	# Another process changes the voice to the one of the recording at "sample", see `VoiceLink`.
	"AudioVoice":
	{
		"title": "Voice changer",
		"keywords": "voice replacement clone conversion ai neural speaker",
		"category": "Sound",
		"inputs":
		{
			"audio": {"type": "audio"},
			"sample": {"type": "audio", "optional": true, "constant": true},
		},
		"outputs": {"audio": "audio"},
		"params":
		{
			"model":
			{
				"kind": "choice",
				"default": "auto",
				"options": {
					"auto": "Automatic", "openvoice": "OpenVoice V2 (GPU)", "meanvc2": "MeanVC2 (processor)",
				},
			},
			# Less is closer to the voice of the user, and the words are clearer. Only OpenVoice V2 can do it.
			"strength": {"kind": "float", "default": 1.0, "min": 0.3, "max": 1.0},
		},
		"max_count": 1,
	},
	"AudioOutput":
	{
		"title": "Voice output",
		"keywords": "virtual microphone monitor speakers",
		"category": "Sound",
		"inputs": {"audio": {"type": "audio"}},
		"outputs": {},
		"params":
		{
			"monitor": {"kind": "bool", "default": false},
		},
		"max_count": 1,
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


## Whether the node works with sound, not with the picture.
static func is_audio(type: String) -> bool:
	return TYPES.has(type) and TYPES[type]["category"] == "Sound"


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


## Video, a mask or sound goes through a muted node unchanged.
static func can_mute(type: String) -> bool:
	return pass_port(type) != ""


## The port, the same for the input and the output, that goes through the node when it is muted.
## Empty when there is none.
static func pass_port(type: String) -> String:
	if TYPES.has(type):
		for port: String in ["video", "mask", "audio"]:
			if TYPES[type]["inputs"].has(port) and TYPES[type]["outputs"].has(port):
				return port
	return ""


## Whether the input takes only a sound that is known as a whole, and the output gives a stream.
static func is_stream_into_constant(
	source_type: String, output: String, target_type: String, input: String
) -> bool:
	return is_constant_input(target_type, input) and output not in TYPES[source_type].get("constants", [])


static func is_constant_input(type: String, input: String) -> bool:
	return TYPES.has(type) and TYPES[type]["inputs"].get(input, {}).get("constant", false)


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
	elif is_stream_into_constant(source_type, output, target_type, input):
		problems.append("input '%s' takes only a %s" % [input, title("AudioFile")])
	return problems
