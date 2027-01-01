class_name Ocean
extends MeshInstance3D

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

func _ready() -> void:
	if material_override is ShaderMaterial:
		_material = material_override as ShaderMaterial
	elif get_surface_override_material(0) is ShaderMaterial:
		_material = get_surface_override_material(0) as ShaderMaterial
	elif mesh and mesh.material is ShaderMaterial:
		_material = mesh.material as ShaderMaterial

	_update_shader_params()

func _process(delta: float) -> void:
	time += delta
	if _material:
		_material.set_shader_parameter("time", time)

func _update_shader_params() -> void:
	if _material:
		_material.set_shader_parameter("wave_height", wave_height)
		_material.set_shader_parameter("choppiness", choppiness)
		_material.set_shader_parameter("wind_direction_deg", wind_direction_deg)

func get_height(world_x: float, world_z: float) -> float:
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

	var height := 0.0
	for i in NUM_WAVES:
		var wl := WAVELENGTHS[i]
		var k := 2.0 * PI / wl
		var w := sqrt(G * k)
		var amp := total_amp * WEIGHTS[i]
		var angle := wind_rad + ANGLE_OFFSETS[i]
		var dir := Vector2(cos(angle), sin(angle))

		var phi := k * (dir.x * u + dir.y * v) - w * time
		height += amp * sin(phi)

	return height
