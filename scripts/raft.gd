class_name Raft
extends MeshInstance3D

@export var ocean: Ocean

const DOOR_WIDTH := 1.1
const DOOR_HEIGHT := 0.08
const DOOR_LENGTH := 2.2

const HALF_W := DOOR_WIDTH * 0.5
const HALF_L := DOOR_LENGTH * 0.5
const DRAFT := 0.02

var current_pitch := 0.0
var current_roll := 0.0
var current_y := 1.0

func _ready() -> void:
	if not ocean:
		ocean = get_node_or_null("../Ocean") as Ocean

func _process(delta: float) -> void:
	if not ocean:
		return

	var center_x := global_position.x
	var center_z := global_position.z

	var pts: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(-HALF_W, -HALF_L),
		Vector2(HALF_W, -HALF_L),
		Vector2(-HALF_W, HALF_L),
		Vector2(HALF_W, HALF_L),
		Vector2(-HALF_W, 0.0),
		Vector2(HALF_W, 0.0),
		Vector2(0.0, -HALF_L),
		Vector2(0.0, HALF_L)
	]

	var sum_h := 0.0
	var h_samples: Array[float] = []
	h_samples.resize(9)

	for i in 9:
		var pt: Vector2 = pts[i]
		var px: float = center_x + pt.x
		var pz: float = center_z + pt.y
		var h: float = ocean.get_height(px, pz)
		h_samples[i] = h
		sum_h += h

	var avg_h: float = sum_h / 9.0
	var target_y: float = avg_h + (DOOR_HEIGHT * 0.5 - DRAFT)

	var h_right: float = (h_samples[2] + h_samples[4] + h_samples[6]) / 3.0
	var h_left: float = (h_samples[1] + h_samples[3] + h_samples[5]) / 3.0
	var dx: float = (h_right - h_left) / (2.0 * HALF_W)

	var h_back: float = (h_samples[3] + h_samples[4] + h_samples[8]) / 3.0
	var h_front: float = (h_samples[1] + h_samples[2] + h_samples[7]) / 3.0
	var dz: float = (h_back - h_front) / (2.0 * HALF_L)

	var target_roll: float = atan2(dx, 1.0)
	var target_pitch: float = -atan2(dz, 1.0)

	for i in 9:
		var pt: Vector2 = pts[i]
		var pt_top_y: float = target_y + (pt.x * sin(target_roll) - pt.y * sin(target_pitch)) + (DOOR_HEIGHT * 0.5)
		if h_samples[i] > pt_top_y:
			target_y += (h_samples[i] - pt_top_y)

	var weight_y: float = 1.0 - exp(-30.0 * delta)
	current_y = lerp(current_y, target_y, weight_y)

	var weight_tilt: float = 1.0 - exp(-6.67 * delta)
	current_pitch = lerp(current_pitch, target_pitch, weight_tilt)
	current_roll = lerp(current_roll, target_roll, weight_tilt)

	position.y = current_y
	rotation = Vector3(current_pitch, 0.0, current_roll)
