class_name Raft
extends RigidBody3D

@export var ocean: Ocean
@export var live_water: LiveWater

const DOOR_WIDTH := 1.1
const DOOR_HEIGHT := 0.08
const DOOR_LENGTH := 2.2
const HALF_H := DOOR_HEIGHT * 0.5
const HALF_L := DOOR_LENGTH * 0.5

const DEFAULT_MASS := 35.0
const WATER_DENSITY := 1025.0

const PROBES_X := 3
const PROBES_Z := 5
const PROBE_COUNT := PROBES_X * PROBES_Z
const AREA_PER_PROBE := (DOOR_WIDTH * DOOR_LENGTH) / float(PROBE_COUNT)

const WATER_DAMPING_Y := 110.0
const WATER_DRAG_SIDE := 18.0
const ANGULAR_DRAG := 6.0
const DAMP_FULL_DEPTH := 0.01

const PLANING_LIFT_STRENGTH := 0.08
const SLOPE_EPS := 0.05
const MAX_SLOPE_VY := 2.0

const ACCEL_TIME_CONSTANT := 2.3
const TURN_TORQUE := 150.0
const TURN_SPEED_FALLOFF := 16.0

const RIPPLE_BUOYANCY_POS_SCALE := 0.5
const RIPPLE_BUOYANCY_NEG_SCALE := 0.15
const RIPPLE_BUOYANCY_CLAMP := 0.12
const RIPPLE_SMOOTH_RATE := 8.0

var top_speed: float = 5.0:
	set(val):
		top_speed = clampf(val, 2.0, 50.0)

var extra_load: float = 0.0:
	set(val):
		extra_load = maxf(val, 0.0)
		mass = DEFAULT_MASS + extra_load

var show_probes: bool = false:
	set(val):
		show_probes = val
		if _markers_root:
			_markers_root.visible = show_probes

var _throttle: float = 0.0
var _steer: float = 0.0

var _probe_local_offsets: Array[Vector3] = []
var _probe_markers: Array[MeshInstance3D] = []
var _probe_ripple_h: Array[float] = []
var _markers_root: Node3D
var _stern_local := Vector3(0.0, -HALF_H, HALF_L)

func set_controls(throttle: float, steer: float) -> void:
	_throttle = clampf(throttle, -1.0, 1.0)
	_steer = clampf(steer, -1.0, 1.0)

func _ready() -> void:
	if not ocean:
		ocean = get_node_or_null("../Ocean") as Ocean

	mass = DEFAULT_MASS + extra_load

	for ix in PROBES_X:
		var lx := ((float(ix) + 0.5) / float(PROBES_X) - 0.5) * DOOR_WIDTH
		for iz in PROBES_Z:
			var lz := ((float(iz) + 0.5) / float(PROBES_Z) - 0.5) * DOOR_LENGTH
			_probe_local_offsets.append(Vector3(lx, -HALF_H, lz))
			_probe_ripple_h.append(0.0)

	_create_probe_markers()

func _create_probe_markers() -> void:
	_markers_root = Node3D.new()
	_markers_root.name = "ProbeMarkers"
	_markers_root.top_level = true
	_markers_root.visible = show_probes
	_markers_root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_markers_root)

	var marker_mesh := SphereMesh.new()
	marker_mesh.radius = 0.04
	marker_mesh.height = 0.08
	marker_mesh.radial_segments = 12
	marker_mesh.rings = 6

	var marker_mat := StandardMaterial3D.new()
	marker_mat.albedo_color = Color(1.0, 0.85, 0.1, 1.0)
	marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker_mesh.material = marker_mat

	for i in PROBE_COUNT:
		var marker := MeshInstance3D.new()
		marker.mesh = marker_mesh
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_markers_root.add_child(marker)
		_probe_markers.append(marker)

func _physics_process(delta: float) -> void:
	if not ocean:
		return

	var gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	var submerged_sum := 0.0
	var any_submerged := false

	var effective_linear_damp := linear_damp
	if linear_damp_mode == RigidBody3D.DAMP_MODE_COMBINE:
		effective_linear_damp += float(ProjectSettings.get_setting("physics/3d/default_linear_damp", 0.1))

	var c_total := mass / ACCEL_TIME_CONSTANT
	var c_fwd_total := maxf(c_total - effective_linear_damp * mass, 0.0)
	var drag_forward := c_fwd_total / float(PROBE_COUNT)
	var thrust_force := c_total * top_speed

	var fwd_xz := -global_transform.basis.z
	fwd_xz.y = 0.0
	if fwd_xz.length_squared() > 0.0001:
		fwd_xz = fwd_xz.normalized()
	else:
		fwd_xz = Vector3.FORWARD
	var right_xz := Vector3(-fwd_xz.z, 0.0, fwd_xz.x)

	var fwd_speed := maxf(linear_velocity.dot(fwd_xz), 0.0)
	var planing_fade := smoothstep(2.5, 5.0, fwd_speed)
	var planing_speed_factor := PLANING_LIFT_STRENGTH * fwd_speed * fwd_speed * planing_fade
	var probe_lifts: Array[float] = []
	var probe_offsets: Array[Vector3] = []
	var total_lift := 0.0

	for i in PROBE_COUNT:
		var offset: Vector3 = global_transform.basis * _probe_local_offsets[i]
		var probe_world: Vector3 = global_position + offset

		var sample: Vector4 = ocean.sample_surface(probe_world.x, probe_world.z)
		var water_vel := Vector3(sample.x, sample.y, sample.z)
		var water_y := sample.w

		if live_water and live_water.enabled:
			var raw_r := clampf(live_water.get_ripple_height(probe_world.x, probe_world.z), -RIPPLE_BUOYANCY_CLAMP, RIPPLE_BUOYANCY_CLAMP)
			# Attenuate negative self-dip and low-pass filter readback to prevent feedback shaking.
			var scaled_r := raw_r * (RIPPLE_BUOYANCY_POS_SCALE if raw_r >= 0.0 else RIPPLE_BUOYANCY_NEG_SCALE)
			var weight := 1.0 - exp(-RIPPLE_SMOOTH_RATE * delta)
			_probe_ripple_h[i] = lerpf(_probe_ripple_h[i], scaled_r, weight)
			water_y += _probe_ripple_h[i]
		elif _probe_ripple_h[i] != 0.0:
			_probe_ripple_h[i] = 0.0

		var submerged := clampf(water_y - probe_world.y, 0.0, DOOR_HEIGHT)
		if submerged <= 0.0:
			continue

		any_submerged = true
		submerged_sum += submerged / DOOR_HEIGHT

		var buoyancy_force := WATER_DENSITY * gravity * AREA_PER_PROBE * submerged

		var point_vel := linear_velocity + angular_velocity.cross(offset)
		var rel_vel := water_vel - point_vel
		var damp_fade := clampf(submerged / DAMP_FULL_DEPTH, 0.0, 1.0)

		var h_xp: float = ocean.get_height(probe_world.x + SLOPE_EPS, probe_world.z)
		var h_zp: float = ocean.get_height(probe_world.x, probe_world.z + SLOPE_EPS)
		var slope_x: float = (h_xp - water_y) / SLOPE_EPS
		var slope_z: float = (h_zp - water_y) / SLOPE_EPS
		var slope_vy: float = clampf(slope_x * (point_vel.x - water_vel.x) + slope_z * (point_vel.z - water_vel.z), -MAX_SLOPE_VY, MAX_SLOPE_VY)
		var water_surface_vy: float = water_vel.y + slope_vy
		var rel_vy: float = water_surface_vy - point_vel.y

		var rel_fwd: float = rel_vel.x * fwd_xz.x + rel_vel.z * fwd_xz.z
		var rel_side: float = rel_vel.x * right_xz.x + rel_vel.z * right_xz.z
		var drag_horiz: Vector3 = (fwd_xz * (rel_fwd * drag_forward) + right_xz * (rel_side * WATER_DRAG_SIDE)) * damp_fade

		var vert_force := buoyancy_force + rel_vy * WATER_DAMPING_Y * damp_fade
		apply_force(Vector3(0.0, vert_force, 0.0), offset)
		apply_force(drag_horiz, Vector3(offset.x, 0.0, offset.z))

		if planing_speed_factor > 0.0:
			var lift := planing_speed_factor * (submerged / DOOR_HEIGHT)
			probe_lifts.append(lift)
			probe_offsets.append(offset)
			total_lift += lift

	if total_lift > 0.0:
		var max_total_lift := 2.0 * mass * gravity
		var lift_scale := 1.0 if total_lift <= max_total_lift else max_total_lift / total_lift
		for j in probe_lifts.size():
			apply_force(Vector3(0.0, probe_lifts[j] * lift_scale, 0.0), probe_offsets[j])

	if any_submerged:
		var submerged_ratio := submerged_sum / float(PROBE_COUNT)
		apply_torque(-angular_velocity * ANGULAR_DRAG * submerged_ratio)

	if not is_zero_approx(_throttle):
		var stern_offset: Vector3 = global_transform.basis * _stern_local
		var stern_world: Vector3 = global_position + stern_offset
		var stern_water_y: float = ocean.get_height(stern_world.x, stern_world.z)
		if stern_water_y > stern_world.y:
			var thrust_offset := Vector3(stern_offset.x, 0.0, stern_offset.z)
			apply_force(fwd_xz * (_throttle * thrust_force), thrust_offset)

	if not is_zero_approx(_steer):
		var horiz_speed := Vector2(linear_velocity.x, linear_velocity.z).length()
		var turn_scale := 1.0 / (1.0 + horiz_speed / TURN_SPEED_FALLOFF)
		apply_torque(global_transform.basis.y * (-_steer * TURN_TORQUE * turn_scale))

func _process(_delta: float) -> void:
	if not show_probes or not ocean:
		return

	var tf := get_global_transform_interpolated()
	for i in PROBE_COUNT:
		var probe_world: Vector3 = tf * _probe_local_offsets[i]
		var water_y: float = ocean.get_height(probe_world.x, probe_world.z)
		_probe_markers[i].global_position = Vector3(probe_world.x, water_y, probe_world.z)
