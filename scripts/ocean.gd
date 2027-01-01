class_name Ocean
extends MeshInstance3D

@export var follow_target: Node3D
@export var far_sea: Node3D

@export var wave_height: float = 0.35:
	set(val):
		wave_height = val
		_update_shader_params()

@export var choppiness: float = 0.4:
	set(val):
		choppiness = val
		_update_shader_params()

@export var wind_direction_deg: float = 45.0:
	set(val):
		wind_direction_deg = val
		_update_shader_params()

var time: float = 0.0

const NUM_WAVES := 5
const G := 9.81
const WAVELENGTHS: Array[float] = [24.0, 15.0, 9.0, 5.0, 2.5]
const WEIGHTS: Array[float] = [0.40, 0.25, 0.18, 0.10, 0.07]
const ANGLE_OFFSETS: Array[float] = [-0.52, 0.26, -0.17, 0.48, -0.35]

var _material: ShaderMaterial
var _snap_x: float = 1.0
var _snap_z: float = 1.0

func _ready() -> void:
	if material_override is ShaderMaterial:
		_material = material_override as ShaderMaterial
	elif get_surface_override_material(0) is ShaderMaterial:
		_material = get_surface_override_material(0) as ShaderMaterial
	elif mesh and mesh.material is ShaderMaterial:
		_material = mesh.material as ShaderMaterial

	var pm := mesh as PlaneMesh
	if pm:
		_snap_x = pm.size.x / float(pm.subdivide_width + 1)
		_snap_z = pm.size.y / float(pm.subdivide_depth + 1)

	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if far_sea:
		far_sea.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

	_update_shader_params()
	if _material:
		_material.set_shader_parameter("time", time)

func _physics_process(delta: float) -> void:
	time += delta
	if _material:
		_material.set_shader_parameter("time", time)

func _process(_delta: float) -> void:
	if not follow_target:
		return

	var target_pos: Vector3 = follow_target.get_global_transform_interpolated().origin
	var snapped_x := snappedf(target_pos.x, _snap_x)
	var snapped_z := snappedf(target_pos.z, _snap_z)

	global_position.x = snapped_x
	global_position.z = snapped_z

	if far_sea:
		far_sea.global_position.x = snapped_x
		far_sea.global_position.z = snapped_z

func _update_shader_params() -> void:
	if _material:
		_material.set_shader_parameter("wave_height", wave_height)
		_material.set_shader_parameter("choppiness", choppiness)
		_material.set_shader_parameter("wind_direction_deg", wind_direction_deg)

func _solve_rest_uv(world_x: float, world_z: float) -> Vector2:
	var total_amp := wave_height * 0.5
	var wind_rad := deg_to_rad(wind_direction_deg)

	var u := world_x
	var v := world_z

	for iter in 5:
		var dx := 0.0
		var dz := 0.0
		for i in NUM_WAVES:
			var wl := WAVELENGTHS[i]
			var k := 2.0 * PI / wl
			var w := sqrt(G * k)
			var amp := total_amp * WEIGHTS[i]
			var angle := wind_rad + ANGLE_OFFSETS[i]
			var dir := Vector2(cos(angle), sin(angle))

			var max_q: float = 1.0 / maxf(k * amp * float(NUM_WAVES), 0.0001)
			var q: float = choppiness * minf(1.0, max_q)

			var phi := k * (dir.x * u + dir.y * v) - w * time
			dx += q * amp * dir.x * cos(phi)
			dz += q * amp * dir.y * cos(phi)

		u = world_x - dx
		v = world_z - dz

	return Vector2(u, v)

func get_height(world_x: float, world_z: float) -> float:
	var total_amp := wave_height * 0.5
	var wind_rad := deg_to_rad(wind_direction_deg)
	var rest := _solve_rest_uv(world_x, world_z)

	var height := 0.0
	for i in NUM_WAVES:
		var wl := WAVELENGTHS[i]
		var k := 2.0 * PI / wl
		var w := sqrt(G * k)
		var amp := total_amp * WEIGHTS[i]
		var angle := wind_rad + ANGLE_OFFSETS[i]
		var dir := Vector2(cos(angle), sin(angle))

		var phi := k * (dir.x * rest.x + dir.y * rest.y) - w * time
		height += amp * sin(phi)

	return height

# Returns Vector4(vel_x, vel_y, vel_z, height) at world (x, z).
func sample_surface(world_x: float, world_z: float) -> Vector4:
	var total_amp := wave_height * 0.5
	var wind_rad := deg_to_rad(wind_direction_deg)
	var rest := _solve_rest_uv(world_x, world_z)

	var height := 0.0
	var vel_x := 0.0
	var vel_y := 0.0
	var vel_z := 0.0

	for i in NUM_WAVES:
		var wl := WAVELENGTHS[i]
		var k := 2.0 * PI / wl
		var w := sqrt(G * k)
		var amp := total_amp * WEIGHTS[i]
		var angle := wind_rad + ANGLE_OFFSETS[i]
		var dir := Vector2(cos(angle), sin(angle))

		var max_q: float = 1.0 / maxf(k * amp * float(NUM_WAVES), 0.0001)
		var q: float = choppiness * minf(1.0, max_q)

		var phi := k * (dir.x * rest.x + dir.y * rest.y) - w * time
		var c := cos(phi)
		var s := sin(phi)

		height += amp * s
		vel_x += q * amp * dir.x * w * s
		vel_z += q * amp * dir.y * w * s
		vel_y -= amp * w * c

	return Vector4(vel_x, vel_y, vel_z, height)
