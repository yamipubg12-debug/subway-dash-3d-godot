class_name CharacterVisual
extends Node3D

var character_id: String = "jake"
var board_id: String = "classic"
var stumble_timer: float = 0.0

var _model_root: Node3D = null
var _anim_player: AnimationPlayer = null
var _current_anim: String = ""
var _proc_parts: Dictionary = {}

var _board_node: Node3D = null
var _board_mat_primary: ShaderMaterial = null
var _board_mat_glow: ShaderMaterial = null
var _jetpack_node: Node3D = null
var _magnet_ring: MeshInstance3D = null
var _sneaker_glow_l: MeshInstance3D = null
var _sneaker_glow_r: MeshInstance3D = null
var _shadow_disc: MeshInstance3D = null
var _run_cycle: float = 0.0

func _ready() -> void:
	_build_shadow_disc()
	_build_accessories()
	set_character(character_id, board_id)

func _build_shadow_disc() -> void:
	_shadow_disc = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(1.7, 1.7)
	quad.orientation = PlaneMesh.FACE_Y
	_shadow_disc.mesh = quad
	_shadow_disc.material_override = GameConfig.make_ao_material(0.46, Color.BLACK, true)
	_shadow_disc.position = Vector3(0.0, 0.04, 0.0)
	_shadow_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shadow_disc)

func _build_accessories() -> void:
	# Hoverboard underneath runner
	_board_node = Node3D.new()
	_board_node.name = "Hoverboard"
	_board_node.visible = false
	add_child(_board_node)

	var deck := MeshInstance3D.new()
	var deck_mesh := BoxMesh.new()
	deck_mesh.size = Vector3(0.76, 0.1, 1.92)
	deck.mesh = deck_mesh
	_board_mat_primary = GameConfig.make_curved_material(Color("#ffca28"), "", Vector2.ONE, 0.35, 0.25)
	deck.material_override = _board_mat_primary
	deck.position = Vector3(0.0, 0.12, 0.0)
	_board_node.add_child(deck)

	var glow_strip := MeshInstance3D.new()
	var glow_mesh := BoxMesh.new()
	glow_mesh.size = Vector3(0.82, 0.05, 1.72)
	glow_strip.mesh = glow_mesh
	_board_mat_glow = GameConfig.make_curved_material(Color("#38bdf8"), "", Vector2.ONE, 0.2, 0.1, Color("#38bdf8"), 2.2)
	glow_strip.material_override = _board_mat_glow
	glow_strip.position = Vector3(0.0, 0.07, 0.0)
	_board_node.add_child(glow_strip)

	# Dual-thruster Jetpack
	_jetpack_node = Node3D.new()
	_jetpack_node.name = "Jetpack"
	_jetpack_node.visible = false
	_jetpack_node.position = Vector3(0.0, 1.05, 0.36)
	add_child(_jetpack_node)

	var tank_mat := GameConfig.make_curved_material(Color("#ff5733"), "", Vector2.ONE, 0.35, 0.45)
	var nozzle_mat := GameConfig.make_curved_material(Color("#fbbf24"), "", Vector2.ONE, 0.2, 0.5, Color("#ff7b00"), 2.4)
	for side in [-0.18, 0.18]:
		var tank := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.11
		cyl.bottom_radius = 0.12
		cyl.height = 0.62
		tank.mesh = cyl
		tank.material_override = tank_mat
		tank.position = Vector3(side, 0.0, 0.0)
		_jetpack_node.add_child(tank)

		var noz := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.09
		cone.bottom_radius = 0.14
		cone.height = 0.16
		noz.mesh = cone
		noz.material_override = nozzle_mat
		noz.position = Vector3(side, -0.35, 0.0)
		_jetpack_node.add_child(noz)

	# Coin Magnet glowing ring
	_magnet_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.68
	torus.outer_radius = 0.80
	_magnet_ring.mesh = torus
	_magnet_ring.material_override = GameConfig.make_curved_material(Color("#ef4444"), "", Vector2.ONE, 0.25, 0.4, Color("#ff3b30"), 2.0)
	_magnet_ring.position = Vector3(0.0, 1.15, 0.0)
	_magnet_ring.visible = false
	add_child(_magnet_ring)

	# Super Sneakers glowing feet rings
	var sneak_mat := GameConfig.make_curved_material(Color("#10b981"), "", Vector2.ONE, 0.2, 0.2, Color("#34d399"), 2.2)
	var sneak_mesh := BoxMesh.new()
	sneak_mesh.size = Vector3(0.28, 0.18, 0.46)
	_sneaker_glow_l = MeshInstance3D.new()
	_sneaker_glow_l.mesh = sneak_mesh
	_sneaker_glow_l.material_override = sneak_mat
	_sneaker_glow_l.position = Vector3(-0.18, 0.12, 0.0)
	_sneaker_glow_l.visible = false
	add_child(_sneaker_glow_l)

	_sneaker_glow_r = MeshInstance3D.new()
	_sneaker_glow_r.mesh = sneak_mesh
	_sneaker_glow_r.material_override = sneak_mat
	_sneaker_glow_r.position = Vector3(0.18, 0.12, 0.0)
	_sneaker_glow_r.visible = false
	add_child(_sneaker_glow_r)

func set_character(char_id: String, new_board_id: String) -> void:
	character_id = char_id
	board_id = new_board_id

	if _model_root != null:
		_model_root.queue_free()
		_model_root = null
	_anim_player = null
	_current_anim = ""
	_proc_parts.clear()

	var def := GameConfig.get_character_def(char_id)
	var glb_path: String = String(def.get("glb", ""))

	_model_root = Node3D.new()
	_model_root.name = "CharacterModel"
	add_child(_model_root)

	var loaded_glb: bool = false
	if not glb_path.is_empty() and ResourceLoader.exists(glb_path):
		var packed: PackedScene = load(glb_path) as PackedScene
		if packed != null:
			var inst: Node = packed.instantiate()
			if inst is Node3D:
				var inst3d := inst as Node3D
				_model_root.add_child(inst3d)
				_normalize_glb_height(inst3d, 1.82)
				inst3d.rotation.y = float(def.get("yaw_offset", PI))
				GameConfig.apply_curved_world_to_glb(inst3d)
				_anim_player = _find_animation_player(inst3d)
				loaded_glb = true

	if not loaded_glb:
		_build_procedural_runner(_model_root, def)

	# Refresh hoverboard palette
	var bdef := GameConfig.get_board_def(board_id)
	if _board_mat_primary != null:
		_board_mat_primary.set_shader_parameter("albedo_color", bdef["primary"])
	if _board_mat_glow != null:
		_board_mat_glow.set_shader_parameter("albedo_color", bdef["secondary"])
		_board_mat_glow.set_shader_parameter("emission_color", bdef["glow"])

func _normalize_glb_height(root: Node3D, target_h: float) -> void:
	var aabb := _compute_combined_aabb(root)
	if aabb.size.y > 0.05:
		var s: float = target_h / aabb.size.y
		root.scale = Vector3(s, s, s)
		root.position.y = -aabb.position.y * s

func _compute_combined_aabb(root: Node3D) -> AABB:
	var combined := AABB()
	var has_any := false
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			var b := mi.get_aabb()
			if b.size.length() > 0.001:
				if not has_any:
					combined = b
					has_any = true
				else:
					combined = combined.merge(b)
		for child in cur.get_children():
			stack.append(child)
	return combined

func _find_animation_player(root: Node) -> AnimationPlayer:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is AnimationPlayer:
			return cur as AnimationPlayer
		for child in cur.get_children():
			stack.append(child)
	return null

func _build_procedural_runner(parent: Node3D, def: Dictionary) -> void:
	var cols: Dictionary = def["colors"]
	var mat_hoodie := GameConfig.make_curved_material(cols["hoodie"], "", Vector2.ONE, 0.65, 0.05)
	var mat_pants := GameConfig.make_curved_material(cols["pants"], "", Vector2.ONE, 0.78, 0.04)
	var mat_shoes := GameConfig.make_curved_material(cols["shoes"], "", Vector2.ONE, 0.52, 0.1)
	var mat_hat := GameConfig.make_curved_material(cols["hat"], "", Vector2.ONE, 0.58, 0.08)
	var mat_skin := GameConfig.make_curved_material(cols["skin"], "", Vector2.ONE, 0.62, 0.02)
	var mat_accent := GameConfig.make_curved_material(cols["accent"], "", Vector2.ONE, 0.4, 0.25)

	var body := Node3D.new()
	parent.add_child(body)
	_proc_parts["body"] = body

	# Torso (hoodie)
	var torso := MeshInstance3D.new()
	var tm := CapsuleMesh.new()
	tm.radius = 0.26
	tm.height = 0.72
	torso.mesh = tm
	torso.material_override = mat_hoodie
	torso.position = Vector3(0.0, 1.02, 0.0)
	body.add_child(torso)

	# Head
	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.23
	hm.height = 0.46
	head.mesh = hm
	head.material_override = mat_skin
	head.position = Vector3(0.0, 1.56, 0.0)
	body.add_child(head)

	# Signature hat/headgear
	var hat := MeshInstance3D.new()
	var hat_type: String = String(def.get("hat_type", "cap"))
	if hat_type == "crown":
		var cm := CylinderMesh.new()
		cm.top_radius = 0.24
		cm.bottom_radius = 0.20
		cm.height = 0.22
		hat.mesh = cm
		hat.position = Vector3(0.0, 1.78, 0.0)
	elif hat_type == "visor":
		var vm := BoxMesh.new()
		vm.size = Vector3(0.46, 0.14, 0.24)
		hat.mesh = vm
		hat.position = Vector3(0.0, 1.60, -0.14)
	else:
		var capm := SphereMesh.new()
		capm.radius = 0.25
		capm.height = 0.28
		hat.mesh = capm
		hat.position = Vector3(0.0, 1.68, 0.02)
	hat.material_override = mat_hat
	body.add_child(hat)

	# Backpack accent
	var pack := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.34, 0.40, 0.18)
	pack.mesh = pm
	pack.material_override = mat_accent
	pack.position = Vector3(0.0, 1.08, 0.24)
	body.add_child(pack)

	# Limbs with pivots for lively arcade sprint animation
	var limb_specs: Array = [
		["arm_l", Vector3(-0.34, 1.26, 0.0), Vector3(0.14, 0.52, 0.14), mat_hoodie],
		["arm_r", Vector3(0.34, 1.26, 0.0), Vector3(0.14, 0.52, 0.14), mat_hoodie],
		["leg_l", Vector3(-0.15, 0.68, 0.0), Vector3(0.18, 0.58, 0.18), mat_pants],
		["leg_r", Vector3(0.15, 0.68, 0.0), Vector3(0.18, 0.58, 0.18), mat_pants],
	]
	for spec in limb_specs:
		var pivot := Node3D.new()
		pivot.position = spec[1]
		body.add_child(pivot)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = spec[2]
		mi.mesh = bm
		mi.material_override = spec[3]
		mi.position = Vector3(0.0, -spec[2].y * 0.42, 0.0)
		pivot.add_child(mi)
		if String(spec[0]).begins_with("leg"):
			var shoe := MeshInstance3D.new()
			var sm := BoxMesh.new()
			sm.size = Vector3(0.20, 0.14, 0.34)
			shoe.mesh = sm
			shoe.material_override = mat_shoes
			shoe.position = Vector3(0.0, -spec[2].y * 0.85, -0.06)
			pivot.add_child(shoe)
		_proc_parts[spec[0]] = pivot

func _play_best_anim(candidates: Array[String], speed_scale: float = 1.0) -> void:
	if _anim_player == null:
		return
	for cand in candidates:
		for anim_name in _anim_player.get_animation_list():
			if anim_name.to_lower() == cand.to_lower():
				if _current_anim != anim_name:
					_anim_player.play(anim_name, 0.14)
					_current_anim = anim_name
				_anim_player.speed_scale = speed_scale
				return

func update_animation(dt: float, state: Dictionary) -> void:
	var is_playing: bool = bool(state.get("is_playing", false))
	var is_crashed: bool = bool(state.get("is_crashed", false))
	var speed: float = float(state.get("speed", 24.0))
	var is_grounded: bool = bool(state.get("is_grounded", true))
	var is_rolling: bool = bool(state.get("is_rolling", false))
	var is_jetpack: bool = bool(state.get("is_jetpack", false))
	var has_hoverboard: bool = bool(state.get("has_hoverboard", false))
	var has_sneakers: bool = bool(state.get("has_sneakers", false))
	var has_magnet: bool = bool(state.get("has_magnet", false))
	var lane_vel: float = float(state.get("lane_velocity", 0.0))
	var ground_y: float = float(state.get("ground_y", 0.0))
	var player_y: float = float(state.get("player_y", 0.0))

	if stumble_timer > 0.0:
		stumble_timer = maxf(0.0, stumble_timer - dt)

	_run_cycle += dt * clampf(speed * 0.52, 6.0, 22.0)

	# Accessory visibility & bobbing
	_board_node.visible = has_hoverboard and not is_jetpack
	if _board_node.visible:
		_board_node.position.y = 0.04 + sin(_run_cycle * 0.8) * 0.04
	_jetpack_node.visible = is_jetpack
	_magnet_ring.visible = has_magnet
	if _magnet_ring.visible:
		_magnet_ring.rotation.y += dt * 4.5
		_magnet_ring.rotation.x = sin(_run_cycle * 0.4) * 0.25
	_sneaker_glow_l.visible = has_sneakers and not is_jetpack
	_sneaker_glow_r.visible = has_sneakers and not is_jetpack

	# Grounded contact shadow tracks ground height underneath player
	if _shadow_disc != null:
		var height_above := maxf(0.0, player_y - ground_y)
		_shadow_disc.position.y = ground_y - player_y + 0.04
		var sc: float = clampf(1.0 - height_above * 0.075, 0.32, 1.0)
		_shadow_disc.scale = Vector3(sc, 1.0, sc)

	if _model_root == null:
		return

	# Tilt into lane switches, squash on roll, lean backward on crash recoil
	var target_roll_z: float = clampf(-lane_vel * 0.025, -0.32, 0.32)
	var target_pitch_x: float = 0.0
	var target_scale_y: float = 1.0
	var target_y_offset: float = 0.20 if (has_hoverboard and not is_jetpack) else 0.0

	if is_crashed:
		target_pitch_x = 0.42
		target_roll_z = 0.14
	elif is_jetpack:
		target_pitch_x = -0.36
		target_y_offset = 0.18 + sin(_run_cycle * 0.6) * 0.1
	elif is_rolling:
		target_scale_y = 0.52
		target_pitch_x = -0.45
	elif not is_grounded:
		target_pitch_x = -0.14
	elif stumble_timer > 0.0:
		target_roll_z += sin(stumble_timer * 28.0) * 0.22

	_model_root.rotation.z = lerpf(_model_root.rotation.z, target_roll_z, 1.0 - exp(-14.0 * dt))
	_model_root.rotation.x = lerpf(_model_root.rotation.x, target_pitch_x, 1.0 - exp(-14.0 * dt))
	_model_root.scale.y = lerpf(_model_root.scale.y, target_scale_y, 1.0 - exp(-18.0 * dt))
	_model_root.position.y = lerpf(_model_root.position.y, target_y_offset, 1.0 - exp(-14.0 * dt))

	# Drive GLB AnimationPlayer if present
	if _anim_player != null:
		if is_crashed:
			_play_best_anim(["sad_pose", "Death", "Idle", "idle"], 1.0)
		elif not is_playing:
			_play_best_anim(["idle", "Idle", "Standing"], 1.0)
		elif is_rolling:
			_play_best_anim(["sneak_pose", "Sitting", "run", "Running"], 1.4)
		elif not is_grounded or is_jetpack:
			_play_best_anim(["Jump", "WalkJump", "run", "Running"], 1.1)
		else:
			_play_best_anim(["run", "Run", "Running"], clampf(speed / 22.0, 1.0, 2.2))

	# Drive procedural limb swing if using procedural rig
	if _proc_parts.has("leg_l"):
		var amp: float = 0.85 if (is_playing and is_grounded and not has_hoverboard and not is_jetpack) else 0.14
		var swing: float = sin(_run_cycle) * amp
		(_proc_parts["leg_l"] as Node3D).rotation.x = swing
		(_proc_parts["leg_r"] as Node3D).rotation.x = -swing
		(_proc_parts["arm_l"] as Node3D).rotation.x = -swing * 0.85
		(_proc_parts["arm_r"] as Node3D).rotation.x = swing * 0.85
		if _proc_parts.has("body"):
			(_proc_parts["body"] as Node3D).position.y = absf(sin(_run_cycle)) * (0.10 if amp > 0.3 else 0.02)
