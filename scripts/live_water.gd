class_name LiveWater
extends Node

@export var ocean: Ocean
@export var raft: Raft

const GRID_SIZE := 256
const WORLD_SIZE := 30.0
const CELL_SIZE := WORLD_SIZE / float(GRID_SIZE)
const FIXED_DT := 1.0 / 60.0
const MAX_STEPS_PER_FRAME := 4

const WAVE_COEFF := 1.00
const SMOOTH_COEFF := 0.12
const GLOBAL_DAMPING := 0.974
const PUSH_GAIN := 0.04
const MAX_RIPPLE_HEIGHT := 0.08

var enabled: bool = false:
	set(val):
		if enabled == val:
			return
		enabled = val
		_on_enabled_changed()

var wake_strength: float = 1.0:
	set(val):
		wake_strength = clampf(val, 0.0, 2.0)

var _rd: RenderingDevice
var _shader_rid: RID
var _pipeline_rid: RID
var _tex_rids: Array[RID] = []
var _uniform_sets: Array[RID] = []
var _display_tex: Texture2DRD
var _ocean_mat: ShaderMaterial
var _zero_bytes: PackedByteArray

var _initialized: bool = false
var _supported: bool = true

var _prev_idx: int = 0
var _curr_idx: int = 1
var _next_idx: int = 2

var _origin_cell := Vector2i.ZERO
var _origin_xz := Vector2.ZERO
var _accumulator: float = 0.0

var _has_prev_raft: bool = false
var _prev_raft_pos := Vector3.ZERO
var _prev_raft_fwd := Vector2(0.0, -1.0)
var _prev_submersion: float = 0.0

var _readback_pending: bool = false
var _has_cpu_data: bool = false
var _cpu_heights := PackedFloat32Array()
var _cpu_origin_xz := Vector2.ZERO

func _ready() -> void:
	if not ocean:
		ocean = get_node_or_null("../Ocean") as Ocean
	if not raft:
		raft = get_node_or_null("../Box") as Raft

	_ocean_mat = _find_ocean_material()
	if _ocean_mat:
		_ocean_mat.set_shader_parameter("live_water_enabled", false)
		_ocean_mat.set_shader_parameter("ripple_world_size", WORLD_SIZE)
		_ocean_mat.set_shader_parameter("ripple_grid_size", float(GRID_SIZE))

	if enabled:
		_on_enabled_changed()

func _find_ocean_material() -> ShaderMaterial:
	if not ocean:
		return null
	if ocean.material_override is ShaderMaterial:
		return ocean.material_override as ShaderMaterial
	if ocean.get_surface_override_material(0) is ShaderMaterial:
		return ocean.get_surface_override_material(0) as ShaderMaterial
	if ocean.mesh and ocean.mesh.material is ShaderMaterial:
		return ocean.mesh.material as ShaderMaterial
	return null

func _on_enabled_changed() -> void:
	if not is_inside_tree():
		return
	if not _ocean_mat:
		_ocean_mat = _find_ocean_material()

	if enabled:
		if not _initialized and _supported:
			_init_gpu()
		if not _initialized:
			return
		_reset_simulation()
		if _ocean_mat:
			_ocean_mat.set_shader_parameter("ripple_tex", _display_tex)
			_ocean_mat.set_shader_parameter("ripple_origin", _origin_xz)
			_ocean_mat.set_shader_parameter("ripple_world_size", WORLD_SIZE)
			_ocean_mat.set_shader_parameter("ripple_grid_size", float(GRID_SIZE))
			_ocean_mat.set_shader_parameter("raft_half_size", Vector2(Raft.DOOR_WIDTH * 0.5, Raft.DOOR_LENGTH * 0.5))
			_update_raft_shader_params()
			_ocean_mat.set_shader_parameter("live_water_enabled", true)
	else:
		_has_cpu_data = false
		_accumulator = 0.0
		if _ocean_mat:
			_ocean_mat.set_shader_parameter("live_water_enabled", false)

func _init_gpu() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		_supported = false
		return

	var shader_file := load("res://shaders/ripple_sim.glsl") as RDShaderFile
	if not shader_file:
		push_warning("LiveWater: failed to load res://shaders/ripple_sim.glsl")
		_supported = false
		return

	var spirv := shader_file.get_spirv()
	if not spirv:
		push_warning("LiveWater: shader SPIR-V unavailable")
		_supported = false
		return

	_shader_rid = _rd.shader_create_from_spirv(spirv)
	if not _shader_rid.is_valid():
		_supported = false
		return

	_pipeline_rid = _rd.compute_pipeline_create(_shader_rid)
	if not _pipeline_rid.is_valid():
		_rd.free_rid(_shader_rid)
		_shader_rid = RID()
		_supported = false
		return

	_zero_bytes = PackedByteArray()
	_zero_bytes.resize(GRID_SIZE * GRID_SIZE * 4)

	var fmt := RDTextureFormat.new()
	fmt.width = GRID_SIZE
	fmt.height = GRID_SIZE
	fmt.format = RenderingDevice.DATA_FORMAT_R32_SFLOAT
	fmt.texture_type = RenderingDevice.TEXTURE_TYPE_2D
	fmt.usage_bits = (
		RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
		| RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
		| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	)
	var view := RDTextureView.new()

	_tex_rids.clear()
	for i in 3:
		var tex_rid := _rd.texture_create(fmt, view, [_zero_bytes])
		_tex_rids.append(tex_rid)

	_uniform_sets.clear()
	var orders: Array[Array] = [[0, 1, 2], [1, 2, 0], [2, 0, 1]]
	for order in orders:
		var uniforms: Array[RDUniform] = []
		for binding in 3:
			var u := RDUniform.new()
			u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
			u.binding = binding
			u.add_id(_tex_rids[int(order[binding])])
			uniforms.append(u)
		_uniform_sets.append(_rd.uniform_set_create(uniforms, _shader_rid, 0))

	_display_tex = Texture2DRD.new()
	_display_tex.texture_rd_rid = _tex_rids[_curr_idx]
	_initialized = true

func _reset_simulation() -> void:
	if not _initialized:
		return
	for i in 3:
		_rd.texture_update(_tex_rids[i], 0, _zero_bytes)
	_prev_idx = 0
	_curr_idx = 1
	_next_idx = 2
	_accumulator = 0.0
	_has_cpu_data = false
	_has_prev_raft = false
	if raft:
		var pos := raft.global_position
		_origin_cell = Vector2i(roundi(pos.x / CELL_SIZE), roundi(pos.z / CELL_SIZE))
	else:
		_origin_cell = Vector2i.ZERO
	_update_origin_xz()
	if _display_tex:
		_display_tex.texture_rd_rid = _tex_rids[_curr_idx]

func _update_origin_xz() -> void:
	var half := float(GRID_SIZE) * 0.5
	_origin_xz = Vector2(
		(float(_origin_cell.x) - half) * CELL_SIZE,
		(float(_origin_cell.y) - half) * CELL_SIZE
	)

func _update_raft_shader_params() -> void:
	if not _ocean_mat or not raft:
		return
	var tf := raft.get_global_transform_interpolated()
	var pos := tf.origin
	var fwd3 := -tf.basis.z
	var fwd := Vector2(fwd3.x, fwd3.z)
	if fwd.length_squared() > 0.0001:
		fwd = fwd.normalized()
	else:
		fwd = Vector2(0.0, -1.0)
	var right := Vector2(-fwd.y, fwd.x)
	_ocean_mat.set_shader_parameter("raft_xz", Vector2(pos.x, pos.z))
	_ocean_mat.set_shader_parameter("raft_fwd", fwd)
	_ocean_mat.set_shader_parameter("raft_right", right)

func _process(delta: float) -> void:
	if not enabled or not _initialized or not _rd or not raft or not ocean:
		return

	_update_raft_shader_params()

	_accumulator += minf(delta, FIXED_DT * float(MAX_STEPS_PER_FRAME))
	if _accumulator < FIXED_DT:
		return

	var tf := raft.get_global_transform_interpolated()
	var target_pos := tf.origin
	var new_cell := Vector2i(roundi(target_pos.x / CELL_SIZE), roundi(target_pos.z / CELL_SIZE))
	var shift := new_cell - _origin_cell
	var teleported := absi(shift.x) >= GRID_SIZE or absi(shift.y) >= GRID_SIZE
	if teleported:
		for i in 3:
			_rd.texture_update(_tex_rids[i], 0, _zero_bytes)
		_origin_cell = new_cell
		shift = Vector2i.ZERO
	else:
		_origin_cell = new_cell
	_update_origin_xz()

	var fwd3 := -tf.basis.z
	var curr_fwd := Vector2(fwd3.x, fwd3.z)
	if curr_fwd.length_squared() > 0.0001:
		curr_fwd = curr_fwd.normalized()
	else:
		curr_fwd = Vector2(0.0, -1.0)

	var half_size := Vector2(
		(Raft.DOOR_WIDTH * 0.5) / CELL_SIZE,
		(Raft.DOOR_LENGTH * 0.5) / CELL_SIZE
	)
	var wave_h := ocean.get_height(target_pos.x, target_pos.z)
	var curr_submersion := clampf((wave_h - (target_pos.y - Raft.HALF_H)) / Raft.DOOR_HEIGHT, 0.0, 1.0)

	if not _has_prev_raft or teleported:
		_prev_raft_pos = target_pos
		_prev_raft_fwd = curr_fwd
		_prev_submersion = curr_submersion
		_has_prev_raft = true

	var steps_to_run := mini(int(floor(_accumulator / FIXED_DT)), MAX_STEPS_PER_FRAME)
	var groups := GRID_SIZE / 8
	for s in steps_to_run:
		_accumulator -= FIXED_DT
		var t0 := float(s) / float(steps_to_run)
		var t1 := float(s + 1) / float(steps_to_run)

		var prev_pos := _prev_raft_pos.lerp(target_pos, t0)
		var curr_pos := _prev_raft_pos.lerp(target_pos, t1)

		var prev_fwd := _prev_raft_fwd.lerp(curr_fwd, t0)
		prev_fwd = prev_fwd.normalized() if prev_fwd.length_squared() > 0.0001 else curr_fwd
		var step_fwd := _prev_raft_fwd.lerp(curr_fwd, t1)
		step_fwd = step_fwd.normalized() if step_fwd.length_squared() > 0.0001 else curr_fwd

		var prev_right := Vector2(-prev_fwd.y, prev_fwd.x)
		var step_right := Vector2(-step_fwd.y, step_fwd.x)

		var prev_cell := Vector2(
			(prev_pos.x - _origin_xz.x) / CELL_SIZE - 0.5,
			(prev_pos.z - _origin_xz.y) / CELL_SIZE - 0.5
		)
		var curr_cell := Vector2(
			(curr_pos.x - _origin_xz.x) / CELL_SIZE - 0.5,
			(curr_pos.z - _origin_xz.y) / CELL_SIZE - 0.5
		)

		var prev_sub := lerpf(_prev_submersion, curr_submersion, t0)
		var curr_sub := lerpf(_prev_submersion, curr_submersion, t1)

		var step_shift := shift if s == 0 else Vector2i.ZERO
		var push_bytes := _pack_push_constants(
			step_shift, curr_cell, step_fwd, step_right,
			prev_cell, prev_fwd, prev_right, half_size,
			curr_sub, prev_sub
		)

		var uniform_set_idx := _prev_idx
		var cl := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _pipeline_rid)
		_rd.compute_list_bind_uniform_set(cl, _uniform_sets[uniform_set_idx], 0)
		_rd.compute_list_set_push_constant(cl, push_bytes, push_bytes.size())
		_rd.compute_list_dispatch(cl, groups, groups, 1)
		_rd.compute_list_end()

		var old_prev := _prev_idx
		_prev_idx = _curr_idx
		_curr_idx = _next_idx
		_next_idx = old_prev

	_prev_raft_pos = target_pos
	_prev_raft_fwd = curr_fwd
	_prev_submersion = curr_submersion

	_display_tex.texture_rd_rid = _tex_rids[_curr_idx]
	if _ocean_mat:
		_ocean_mat.set_shader_parameter("ripple_origin", _origin_xz)

	if not _readback_pending:
		_readback_pending = true
		var snapshot_origin := _origin_xz
		var err := _rd.texture_get_data_async(_tex_rids[_curr_idx], 0, func(data: PackedByteArray) -> void:
			_on_readback_done(data, snapshot_origin)
		)
		if err != OK:
			_readback_pending = false

func _pack_push_constants(
	shift: Vector2i,
	raft_cell: Vector2,
	raft_fwd: Vector2,
	raft_right: Vector2,
	prev_raft_cell: Vector2,
	prev_raft_fwd: Vector2,
	prev_raft_right: Vector2,
	raft_half_size: Vector2,
	submersion: float,
	prev_submersion: float
) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(96)
	bytes.encode_s32(0, shift.x)
	bytes.encode_s32(4, shift.y)
	bytes.encode_float(8, raft_cell.x)
	bytes.encode_float(12, raft_cell.y)
	bytes.encode_float(16, raft_fwd.x)
	bytes.encode_float(20, raft_fwd.y)
	bytes.encode_float(24, raft_right.x)
	bytes.encode_float(28, raft_right.y)
	bytes.encode_float(32, prev_raft_cell.x)
	bytes.encode_float(36, prev_raft_cell.y)
	bytes.encode_float(40, prev_raft_fwd.x)
	bytes.encode_float(44, prev_raft_fwd.y)
	bytes.encode_float(48, prev_raft_right.x)
	bytes.encode_float(52, prev_raft_right.y)
	bytes.encode_float(56, raft_half_size.x)
	bytes.encode_float(60, raft_half_size.y)
	bytes.encode_float(64, submersion)
	bytes.encode_float(68, prev_submersion)
	bytes.encode_float(72, wake_strength)
	bytes.encode_float(76, WAVE_COEFF)
	bytes.encode_float(80, SMOOTH_COEFF)
	bytes.encode_float(84, GLOBAL_DAMPING)
	bytes.encode_float(88, PUSH_GAIN)
	bytes.encode_float(92, MAX_RIPPLE_HEIGHT)
	return bytes

func _on_readback_done(data: PackedByteArray, snapshot_origin: Vector2) -> void:
	_readback_pending = false
	if not enabled:
		return
	var floats := data.to_float32_array()
	if floats.size() == GRID_SIZE * GRID_SIZE:
		_cpu_heights = floats
		_cpu_origin_xz = snapshot_origin
		_has_cpu_data = true

func get_ripple_height(world_x: float, world_z: float) -> float:
	if not enabled or not _has_cpu_data:
		return 0.0

	var fx := (world_x - _cpu_origin_xz.x) / CELL_SIZE - 0.5
	var fz := (world_z - _cpu_origin_xz.y) / CELL_SIZE - 0.5
	if fx < 0.0 or fz < 0.0 or fx >= float(GRID_SIZE - 1) or fz >= float(GRID_SIZE - 1):
		return 0.0

	var x0 := int(floor(fx))
	var z0 := int(floor(fz))
	var tx := fx - float(x0)
	var tz := fz - float(z0)

	var row0 := z0 * GRID_SIZE
	var row1 := (z0 + 1) * GRID_SIZE
	var h00 := _cpu_heights[row0 + x0]
	var h10 := _cpu_heights[row0 + x0 + 1]
	var h01 := _cpu_heights[row1 + x0]
	var h11 := _cpu_heights[row1 + x0 + 1]

	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)

func _exit_tree() -> void:
	if _ocean_mat:
		_ocean_mat.set_shader_parameter("live_water_enabled", false)
		_ocean_mat.set_shader_parameter("ripple_tex", null)
	if _display_tex:
		_display_tex.texture_rd_rid = RID()
	if _rd:
		for uset in _uniform_sets:
			if uset.is_valid():
				_rd.free_rid(uset)
		for rid in _tex_rids:
			if rid.is_valid():
				_rd.free_rid(rid)
		if _pipeline_rid.is_valid():
			_rd.free_rid(_pipeline_rid)
		if _shader_rid.is_valid():
			_rd.free_rid(_shader_rid)
	_uniform_sets.clear()
	_tex_rids.clear()
	_initialized = false
