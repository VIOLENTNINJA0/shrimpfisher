extends Node3D

@onready var box: Raft = $Box
@onready var fps_label: Label = $CanvasLayer/FPSLabel
@onready var joystick: DriveJoystick = $CanvasLayer/Joystick

func _physics_process(_delta: float) -> void:
	var kb_throttle := float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))
	var kb_steer := float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	var joy: Vector2 = joystick.output if joystick else Vector2.ZERO
	var throttle := clampf(joy.y + kb_throttle, -1.0, 1.0)
	var steer := clampf(joy.x + kb_steer, -1.0, 1.0)
	box.set_controls(throttle, steer)

func _process(_delta: float) -> void:
	var vel := box.linear_velocity
	var speed := Vector2(vel.x, vel.z).length()
	fps_label.text = "Drive test\nSpeed: %.1f m/s\nFPS: %d" % [speed, Engine.get_frames_per_second()]
