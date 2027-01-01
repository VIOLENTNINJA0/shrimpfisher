extends Node3D

@onready var box: MeshInstance3D = $Box
@onready var fps_label: Label = $CanvasLayer/FPSLabel

func _process(_delta: float) -> void:
	fps_label.text = "Camera test\nFPS: %d" % Engine.get_frames_per_second()
