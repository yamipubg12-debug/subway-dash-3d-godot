class_name VfxDebrisBridge
extends Node3D

const MAX_DEBRIS_INSTANCES: int = 160
const MAX_VFX_INSTANCES: int = 2048

var jolt_sim: Node = null
var effekseer_vfx: Node = null
var debris_multimesh_node: MultiMeshInstance3D = null
var vfx_multimesh_node: MultiMeshInstance3D = null
var _debris_mm: MultiMesh = null
var _vfx_mm: MultiMesh = null

var _jetpack_efk_handle: int = -1
var _hoverboard_efk_handle: int = -1

func _ready() -> void:
	_setup_native_nodes()
	_setup_multimeshes()
	_load_effekseer_effects()

func _setup_native_nodes() -> void:
	if ClassDB.class_exists("SubwayJoltSim"):
		jolt_sim = ClassDB.instantiate("SubwayJoltSim")
		jolt_sim.name = "SubwayJoltSim"
		add_child(jolt_sim)
		jolt_sim.call("init_world")
	else:
		push_warning("SubwayJoltSim GDExtension class not loaded")

	if ClassDB.class_exists("SubwayEffekseerVFX"):
		effekseer_vfx = ClassDB.instantiate("SubwayEffekseerVFX")
		effekseer_vfx.name = "SubwayEffekseerVFX"
		add_child(effekseer_vfx)
		effekseer_vfx.call("init_manager", MAX_VFX_INSTANCES)
	else:
		push_warning("SubwayEffekseerVFX GDExtension class not loaded")

func _setup_multimeshes() -> void:
	# 1. JoltPhysics rigid-body debris chunks (1 draw call)
	_debris_mm = MultiMesh.new()
	_debris_mm.transform_format = MultiMesh.TRANSFORM_3D
	_debris_mm.use_colors = true
	_debris_mm.instance_count = MAX_DEBRIS_INSTANCES
	_debris_mm.visible_instance_count = 0

	var cube := BoxMesh.new()
	cube.size = Vector3.ONE
	_debris_mm.mesh = cube

	debris_multimesh_node = MultiMeshInstance3D.new()
	debris_multimesh_node.name = "JoltDebrisMultiMesh"
	debris_multimesh_node.multimesh = _debris_mm
	debris_multimesh_node.extra_cull_margin = 64.0
	debris_multimesh_node.material_override = GameConfig.make_curved_material(
		Color.WHITE, "", Vector2.ONE, 0.52, 0.14, Color("#ff8a2a"), 0.28, true
	)
	add_child(debris_multimesh_node)

	# 2. Effekseer VFX sprites & sparks (1 draw call, Forward+/Mobile safe)
	_vfx_mm = MultiMesh.new()
	_vfx_mm.transform_format = MultiMesh.TRANSFORM_3D
	_vfx_mm.use_colors = true
	_vfx_mm.instance_count = MAX_VFX_INSTANCES
	_vfx_mm.visible_instance_count = 0

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	_vfx_mm.mesh = quad

	var vfx_shader := load("res://shaders/curved_vfx.gdshader") as Shader
	var vfx_mat := ShaderMaterial.new()
	vfx_mat.shader = vfx_shader

	vfx_multimesh_node = MultiMeshInstance3D.new()
	vfx_multimesh_node.name = "EffekseerVfxMultiMesh"
	vfx_multimesh_node.multimesh = _vfx_mm
	vfx_multimesh_node.extra_cull_margin = 64.0
	vfx_multimesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	vfx_multimesh_node.material_override = vfx_mat
	add_child(vfx_multimesh_node)

func _load_effekseer_effects() -> void:
	if effekseer_vfx == null:
		return
	var files: Dictionary = {
		"laser": "res://assets/effects/Laser01.efkefc",
		"burst_gold": "res://assets/effects/square_g.efkefc",
		"burst_cyan": "res://assets/effects/square_b.efkefc",
		"burst_red": "res://assets/effects/square_r.efkefc",
		"spark": "res://assets/effects/CullingSprite.efkefc",
	}
	for key in files.keys():
		var path: String = files[key]
		if FileAccess.file_exists(path):
			var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
			effekseer_vfx.call("load_effect_bytes", key, bytes)

func clear_all() -> void:
	if jolt_sim != null:
		jolt_sim.call("clear_debris")
	if effekseer_vfx != null:
		effekseer_vfx.call("clear_all")
	_jetpack_efk_handle = -1
	_hoverboard_efk_handle = -1
	if _debris_mm != null:
		_debris_mm.visible_instance_count = 0
	if _vfx_mm != null:
		_vfx_mm.visible_instance_count = 0

func sync_obstacle_boxes(boxes: PackedFloat32Array) -> void:
	if jolt_sim != null:
		jolt_sim.call("sync_obstacle_boxes", boxes)

func spawn_voxel_smash(origin: Vector3, base_color: Color, forward_speed: float) -> void:
	if jolt_sim != null:
		jolt_sim.call("spawn_voxel_debris", origin, 22, base_color, Vector3(0.0, 3.8, -forward_speed * 0.25))
	if effekseer_vfx != null:
		effekseer_vfx.call("play_effect", "burst_cyan", origin, 0.45, Color("#38f9ff"), true)
		effekseer_vfx.call("spawn_burst", origin, Color("#ffb703"), 24, 11.5, true)
		effekseer_vfx.call("spawn_shockwave", origin, Color("#22d3ee"), 3.2)

func spawn_coin_pickup(pos: Vector3) -> void:
	if effekseer_vfx != null:
		effekseer_vfx.call("play_effect", "spark", pos, 0.22, Color("#ffd43b"), true)
		effekseer_vfx.call("spawn_burst", pos, Color("#ffd43b"), 7, 5.2, true)

func spawn_powerup_pickup(pos: Vector3, color: Color) -> void:
	if effekseer_vfx != null:
		effekseer_vfx.call("play_effect", "burst_gold", pos, 0.35, color, true)
		effekseer_vfx.call("spawn_burst", pos, color, 16, 8.5, true)
		effekseer_vfx.call("spawn_shockwave", pos, color, 2.4)

func spawn_hoverboard_shockwave(pos: Vector3, color: Color) -> void:
	if jolt_sim != null:
		jolt_sim.call("spawn_impact_burst", pos + Vector3(0.0, 0.6, 0.0), 10, color)
	if effekseer_vfx != null:
		effekseer_vfx.call("play_effect", "laser", pos + Vector3(0.0, 0.6, 0.0), 0.35, color, false)
		effekseer_vfx.call("spawn_shockwave", pos, color, 3.6)
		effekseer_vfx.call("spawn_burst", pos + Vector3(0.0, 0.6, 0.0), color, 18, 10.0, false)

func spawn_crash_burst(pos: Vector3) -> void:
	if jolt_sim != null:
		jolt_sim.call("spawn_impact_burst", pos + Vector3(0.0, 1.0, 0.0), 14, Color("#ef4444"))
	if effekseer_vfx != null:
		effekseer_vfx.call("play_effect", "burst_red", pos + Vector3(0.0, 1.0, 0.0), 0.45, Color("#ff4f38"), false)
		effekseer_vfx.call("spawn_burst", pos + Vector3(0.0, 1.0, 0.0), Color("#ff4f38"), 20, 9.5, false)

func update_runner_trails(runner_pos: Vector3, is_jetpack: bool, has_hoverboard: bool, board_glow: Color) -> void:
	if effekseer_vfx == null:
		return
	if is_jetpack:
		var flame_pos := runner_pos + Vector3(0.0, 0.65, 0.55)
		if _jetpack_efk_handle < 0:
			_jetpack_efk_handle = int(effekseer_vfx.call("play_effect", "burst_red", flame_pos, 0.25, Color("#ff8800"), false))
		else:
			effekseer_vfx.call("set_effect_position", _jetpack_efk_handle, flame_pos)
		effekseer_vfx.call("spawn_burst", flame_pos, Color("#ff9800") if randf() > 0.4 else Color("#ffeb3b"), 2, 3.4, true)
	elif _jetpack_efk_handle >= 0:
		effekseer_vfx.call("stop_effect", _jetpack_efk_handle)
		_jetpack_efk_handle = -1

	if has_hoverboard and not is_jetpack:
		var trail_pos := runner_pos + Vector3(0.0, 0.14, 0.45)
		if randf() < 0.45:
			effekseer_vfx.call("spawn_burst", trail_pos, board_glow, 1, 2.2, true)
		if _hoverboard_efk_handle < 0:
			_hoverboard_efk_handle = int(effekseer_vfx.call("play_effect", "burst_cyan", trail_pos, 0.18, board_glow, false))
		else:
			effekseer_vfx.call("set_effect_position", _hoverboard_efk_handle, trail_pos)
	elif _hoverboard_efk_handle >= 0:
		effekseer_vfx.call("stop_effect", _hoverboard_efk_handle)
		_hoverboard_efk_handle = -1

func step(dt: float, scroll_speed: float, cam_pos: Vector3, cam_dir: Vector3) -> void:
	if jolt_sim != null:
		jolt_sim.call("step_world", dt, scroll_speed)
		var buf: PackedFloat32Array = jolt_sim.call("get_debris_multimesh_buffer")
		var count: int = mini(int(buf.size() / 16), MAX_DEBRIS_INSTANCES)
		_debris_mm.visible_instance_count = count
		if count > 0:
			buf.resize(MAX_DEBRIS_INSTANCES * 16)
			_debris_mm.buffer = buf

	if effekseer_vfx != null:
		effekseer_vfx.call("step_vfx", dt, scroll_speed, cam_pos, cam_dir)
		var vbuf: PackedFloat32Array = effekseer_vfx.call("get_multimesh_buffer")
		var vcount: int = mini(int(vbuf.size() / 16), MAX_VFX_INSTANCES)
		_vfx_mm.visible_instance_count = vcount
		if vcount > 0:
			vbuf.resize(MAX_VFX_INSTANCES * 16)
			_vfx_mm.buffer = vbuf

func get_stats() -> Dictionary:
	return {
		"jolt_debris": int(jolt_sim.call("get_active_debris_count")) if jolt_sim != null else 0,
		"jolt_bodies": int(jolt_sim.call("get_total_body_count")) if jolt_sim != null else 0,
		"jolt_ms": float(jolt_sim.call("get_last_step_ms")) if jolt_sim != null else 0.0,
		"efk_instances": int(effekseer_vfx.call("get_effekseer_instance_count")) if effekseer_vfx != null else 0,
		"efk_rendered": int(effekseer_vfx.call("get_effekseer_rendered_count")) if effekseer_vfx != null else 0,
		"vfx_total": int(effekseer_vfx.call("get_rendered_particle_count")) if effekseer_vfx != null else 0,
		"efk_loaded": int(effekseer_vfx.call("get_loaded_effect_count")) if effekseer_vfx != null else 0,
	}
