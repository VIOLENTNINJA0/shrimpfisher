@tool
extends SceneTree

func _init() -> void:
	print("physics_ticks_per_second: ", ProjectSettings.get_setting("physics/common/physics_ticks_per_second"))
	print("physics_interpolation: ", ProjectSettings.get_setting("physics/common/physics_interpolation"))
	quit()
