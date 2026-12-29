extends EffectNode
## Shows the video on the canvas and passes it on unchanged.


func setup(_params: Dictionary, inputs: Dictionary, _context: Context) -> String:
	output = inputs["video"]
	view = output
	return ""
