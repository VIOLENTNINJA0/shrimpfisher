class_name DriveJoystick
extends Control

@export var max_radius: float = 64.0
@export var knob_radius: float = 28.0
@export var deadzone: float = 0.08

# x: -1 (left) to +1 (right), y: -1 (back) to +1 (forward)
var output := Vector2.ZERO

var _touch_index: int = -1
var _mouse_active: bool = false
var _knob_offset := Vector2.ZERO

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and _touch_index == -1:
			if _hit_test(touch.position):
				_touch_index = touch.index
				_update_knob(touch.position)
				get_viewport().set_input_as_handled()
		elif not touch.pressed and touch.index == _touch_index:
			_touch_index = -1
			_reset_knob()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _touch_index:
			_update_knob(drag.position)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and _touch_index == -1 and not _mouse_active:
				if _hit_test(mb.position):
					_mouse_active = true
					_update_knob(mb.position)
					get_viewport().set_input_as_handled()
			elif not mb.pressed and _mouse_active:
				_mouse_active = false
				_reset_knob()
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if _mouse_active:
			_update_knob(mm.position)
			get_viewport().set_input_as_handled()

func _get_center() -> Vector2:
	return get_global_rect().get_center()

func _hit_test(screen_pos: Vector2) -> bool:
	return screen_pos.distance_to(_get_center()) <= max_radius * 1.35

func _update_knob(screen_pos: Vector2) -> void:
	var delta := screen_pos - _get_center()
	var dist := delta.length()
	if dist > max_radius:
		delta = delta * (max_radius / dist)
	_knob_offset = delta

	var norm := delta / maxf(max_radius, 1.0)
	var mag := norm.length()
	if mag < deadzone:
		output = Vector2.ZERO
	else:
		var scaled := (mag - deadzone) / (1.0 - deadzone)
		var dir := norm / mag
		output = Vector2(dir.x * scaled, -dir.y * scaled)

	queue_redraw()

func _reset_knob() -> void:
	_knob_offset = Vector2.ZERO
	output = Vector2.ZERO
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	draw_circle(center, max_radius, Color(0.0, 0.0, 0.0, 0.25))
	draw_arc(center, max_radius, 0.0, TAU, 48, Color(1.0, 1.0, 1.0, 0.45), 2.5, true)

	var active := _touch_index != -1 or _mouse_active
	var knob_color := Color(1.0, 1.0, 1.0, 0.85) if active else Color(1.0, 1.0, 1.0, 0.55)
	draw_circle(center + _knob_offset, knob_radius, knob_color)
