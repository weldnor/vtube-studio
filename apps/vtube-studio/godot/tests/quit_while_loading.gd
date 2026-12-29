extends SceneTree
## Run by `test_avatars.gd` in a process of its own: closes the application while a character is loading.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	AvatarLoader.start("res://assets/avatars/godette.vrm")
	await process_frame
	quit()
