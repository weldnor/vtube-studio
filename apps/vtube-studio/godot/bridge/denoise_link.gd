class_name DenoiseLink
extends ProcessLink
## Connection to the process that removes the noise for the "Noise removal" node. The sound of the user is
## no secret here, so it goes through unchanged whenever the noise cannot be removed.

var _amount := 1.0


func _init() -> void:
	super("noise", "noise removal")


func passes() -> bool:
	return state != WORKING


## `amount` is from 0, the sound that came in, to 1, only what the model keeps.
func use(amount: float) -> void:
	if amount != _amount:
		_amount = amount
		if _is_ready:
			_send_value()
	_want({"type": "configure"})


func _send_value() -> void:
	_client.send_control({"type": "amount", "value": _amount})
