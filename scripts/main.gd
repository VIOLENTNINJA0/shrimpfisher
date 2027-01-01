extends Node3D

@onready var box: MeshInstance3D = $Box
@onready var fps_label: Label = $CanvasLayer/FPSLabel

func _process(delta: float) -> void:
	box.rotate_y(0.5 * delta)
	fps_label.text = "Pipeline test 1\nFPS: %d" % Engine.get_frames_per_second()
