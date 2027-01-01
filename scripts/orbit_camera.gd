extends Camera3D

@export var target_node: Node3D

const DEFAULT_YAW := 0.0
const DEFAULT_PITCH := deg_to_rad(25.0)
const DEFAULT_DISTANCE := 4.5
const MIN_PITCH := deg_to_rad(12.0)
const MAX_PITCH := deg_to_rad(68.0)
const MIN_DISTANCE := 2.4
const MAX_DISTANCE := 9.5
const ROTATION_SENSITIVITY := 0.005
const MOUSE_WHEEL_SENSITIVITY := 0.5
const DOUBLE_TAP_TIME := 0.3
const DOUBLE_TAP_MAX_DIST := 30.0
const DAMPING := 15.0

var pivot := Vector3(0.0, 1.35, 0.0)

var target_yaw := DEFAULT_YAW
var target_pitch := DEFAULT_PITCH
var target_distance := DEFAULT_DISTANCE

var current_yaw := DEFAULT_YAW
var current_pitch := DEFAULT_PITCH
var current_distance := DEFAULT_DISTANCE

var touches := {}
var single_touch_last_pos := Vector2.ZERO
var prev_pinch_dist := -1.0
var last_tap_time := 0.0
var last_tap_pos := Vector2.ZERO

var is_mouse_dragging := false
var last_mouse_pos := Vector2.ZERO

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if not target_node:
		target_node = get_node_or_null("../Box") as Node3D

	if target_node:
		pivot = Vector3(target_node.global_position.x, target_node.global_position.y + 0.35, target_node.global_position.z)

	current_yaw = target_yaw
	current_pitch = target_pitch
	current_distance = target_distance
	_update_camera_transform()

func _process(delta: float) -> void:
	if target_node:
		var target_pos: Vector3 = target_node.get_global_transform_interpolated().origin
		var target_pivot_y := target_pos.y + 0.35
		pivot.y = lerp(pivot.y, target_pivot_y, 1.0 - exp(-3.0 * delta))
		pivot.x = target_pos.x
		pivot.z = target_pos.z

	var weight := 1.0 - exp(-DAMPING * delta)
	current_yaw = lerp_angle(current_yaw, target_yaw, weight)
	current_pitch = lerp(current_pitch, target_pitch, weight)
	current_distance = lerp(current_distance, target_distance, weight)
	_update_camera_transform()

func _update_camera_transform() -> void:
	var cos_p := cos(current_pitch)
	var sin_p := sin(current_pitch)
	var sin_y := sin(current_yaw)
	var cos_y := cos(current_yaw)

	var offset := Vector3(
		current_distance * cos_p * sin_y,
		current_distance * sin_p,
		current_distance * cos_p * cos_y
	)

	global_position = pivot + offset
	look_at(pivot, Vector3.UP)

func reset_to_defaults() -> void:
	target_yaw = DEFAULT_YAW
	target_pitch = DEFAULT_PITCH
	target_distance = DEFAULT_DISTANCE

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_handle_screen_touch(event)
	elif event is InputEventScreenDrag:
		_handle_screen_drag(event)
	elif event is InputEventMouseButton:
		_handle_mouse_button(event)
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event)

func _handle_screen_touch(event: InputEventScreenTouch) -> void:
	if event.pressed:
		touches[event.index] = event.position
		if touches.size() == 1:
			single_touch_last_pos = event.position
			_check_double_tap(event.position)
		elif touches.size() == 2:
			prev_pinch_dist = _get_pinch_distance()
	else:
		touches.erase(event.index)
		if touches.size() == 1:
			var remaining_key: int = touches.keys()[0]
			single_touch_last_pos = touches[remaining_key]
			prev_pinch_dist = -1.0
		elif touches.size() == 0:
			prev_pinch_dist = -1.0

func _handle_screen_drag(event: InputEventScreenDrag) -> void:
	touches[event.index] = event.position

	if touches.size() == 1:
		var delta := event.position - single_touch_last_pos
		single_touch_last_pos = event.position
		_apply_rotation(delta)
	elif touches.size() == 2:
		var current_pinch_dist := _get_pinch_distance()
		if prev_pinch_dist > 0.0 and current_pinch_dist > 0.0:
			var zoom_delta := (prev_pinch_dist - current_pinch_dist) * 0.01
			target_distance = clamp(target_distance + zoom_delta, MIN_DISTANCE, MAX_DISTANCE)
		prev_pinch_dist = current_pinch_dist

func _get_pinch_distance() -> float:
	var keys: Array = touches.keys()
	if keys.size() >= 2:
		var p1: Vector2 = touches[keys[0]]
		var p2: Vector2 = touches[keys[1]]
		return p1.distance_to(p2)
	return -1.0

func _check_double_tap(pos: Vector2) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if (now - last_tap_time) < DOUBLE_TAP_TIME and pos.distance_to(last_tap_pos) < DOUBLE_TAP_MAX_DIST:
		reset_to_defaults()
		last_tap_time = 0.0
	else:
		last_tap_time = now
		last_tap_pos = pos

func _handle_mouse_button(event: InputEventMouseButton) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION or touches.size() > 0:
		return

	if event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			is_mouse_dragging = true
			last_mouse_pos = event.position
			_check_double_tap(event.position)
		else:
			is_mouse_dragging = false
	elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
		target_distance = clamp(target_distance - MOUSE_WHEEL_SENSITIVITY, MIN_DISTANCE, MAX_DISTANCE)
	elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
		target_distance = clamp(target_distance + MOUSE_WHEEL_SENSITIVITY, MIN_DISTANCE, MAX_DISTANCE)

func _handle_mouse_motion(event: InputEventMouseMotion) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION or touches.size() > 0:
		return

	if is_mouse_dragging:
		var delta := event.position - last_mouse_pos
		last_mouse_pos = event.position
		_apply_rotation(delta)

func _apply_rotation(delta: Vector2) -> void:
	target_yaw -= delta.x * ROTATION_SENSITIVITY
	target_pitch += delta.y * ROTATION_SENSITIVITY
	target_pitch = clamp(target_pitch, MIN_PITCH, MAX_PITCH)
