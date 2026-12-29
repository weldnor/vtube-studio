extends EffectNode
## The person mask of the tracker. Its crop is handled by the nodes that read it.

var _texture := ImageTexture.new()


func setup(_params: Dictionary, _inputs: Dictionary, _context: Context) -> String:
	forget_mask()
	output = _texture
	return ""


func update_mask(image: Image) -> void:
	update_texture(_texture, image)


## Everything is background, so that nothing private is shown sharp.
func forget_mask() -> void:
	_texture.set_image(Image.create_empty(16, 16, false, Image.FORMAT_R8))
