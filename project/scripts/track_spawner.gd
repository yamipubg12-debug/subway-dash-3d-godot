class_name TrackSpawner
extends Node3D

const SPAWN_HORIZON_Z: float = -182.0
const DESPAWN_Z: float = 22.0
const MOVING_TRAIN_ACTIVATE_Z: float = -80.0
const MOVING_TRAIN_EXTRA_SPEED: float = 14.0
const MAX_COINS: int = 256

var obstacles: Array[Dictionary] = []
var coins: Array[Dictionary] = []
var powerups: Array[Dictionary] = []

var next_chunk_z: float = -34.0
var chunks_spawned: int = 0
var powerup_cooldown: int = 2
var sky_coin_z: float = -42.0
var _was_jetpack: bool = false
var _last_sky_lane: int = 1
var _elapsed: float = 0.0

var _coin_mm_node: MultiMeshInstance3D = null
var _coin_mm: MultiMesh = null
var _train_themes: Array[Dictionary] = []
var _voxel_wall_mat: ShaderMaterial = null
var _voxel_carves_total: int = 0

func _ready() -> void:
	_init_shared_materials()
	_init_coin_multimesh()

func _init_shared_materials() -> void:
	_train_themes = [
		{
			"side": GameConfig.make_curved_material(Color.WHITE, "res://assets/textures/train_side_blue.jpg", Vector2(1.0, 1.0), 0.55, 0.2),
			"front": GameConfig.make_curved_material(Color.WHITE, "res://assets/textures/train_front_blue.jpg", Vector2(1.0, 1.0), 0.5, 0.22, Color("#fff3c4"), 0.12),
		},
		{
			"side": GameConfig.make_curved_material(Color.WHITE, "res://assets/textures/train_side_red.jpg", Vector2(1.0, 1.0), 0.55, 0.2),
			"front": GameConfig.make_curved_material(Color.WHITE, "res://assets/textures/train_front_red.jpg", Vector2(1.0, 1.0), 0.5, 0.22, Color("#fff3c4"), 0.12),
		},
		{
			"side": GameConfig.make_curved_material(Color.WHITE, "res://assets/textures/train_side_green.jpg", Vector2(1.0, 1.0), 0.55, 0.2),
			"front": GameConfig.make_curved_material(Color.WHITE, "res://assets/textures/train_front_green.jpg", Vector2(1.0, 1.0), 0.5, 0.22, Color("#fff3c4"), 0.12),
		},
		{
			"side": GameConfig.make_curved_material(Color.WHITE, "res://assets/textures/train_side_teal.jpg", Vector2(1.0, 1.0), 0.55, 0.2),
			"front": GameConfig.make_curved_material(Color.WHITE, "res://assets/textures/train_front_teal.jpg", Vector2(1.0, 1.0), 0.5, 0.22, Color("#fff3c4"), 0.12),
		},
	]

	var vshader := load("res://shaders/curved_voxel.gdshader") as Shader
	_voxel_wall_mat = ShaderMaterial.new()
	_voxel_wall_mat.shader = vshader
	_voxel_wall_mat.set_shader_parameter("is_destructible_wall", true)
	_voxel_wall_mat.set_shader_parameter("crack_glow", Color("#ff8800"))

func _init_coin_multimesh() -> void:
	_coin_mm = MultiMesh.new()
	_coin_mm.transform_format = MultiMesh.TRANSFORM_3D
	_coin_mm.instance_count = MAX_COINS
	_coin_mm.visible_instance_count = 0

	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.42
	cyl.height = 0.14
	cyl.radial_segments = 12
	_coin_mm.mesh = cyl

	_coin_mm_node = MultiMeshInstance3D.new()
	_coin_mm_node.name = "CoinMultiMesh"
	_coin_mm_node.multimesh = _coin_mm
	_coin_mm_node.extra_cull_margin = 190.0
	_coin_mm_node.material_override = GameConfig.make_curved_material(
		Color("#ffd43b"), "", Vector2.ONE, 0.22, 0.82, Color("#ffaa00"), 0.48
	)
	add_child(_coin_mm_node)

func reset() -> void:
	for o in obstacles:
		if is_instance_valid(o["node"]):
			(o["node"] as Node).queue_free()
	for p in powerups:
		if is_instance_valid(p["node"]):
			(p["node"] as Node).queue_free()
	obstacles.clear()
	coins.clear()
	powerups.clear()
	sync_coin_instances()
	next_chunk_z = -34.0
	chunks_spawned = 0
	powerup_cooldown = 2
	sky_coin_z = -42.0
	_was_jetpack = false
	_last_sky_lane = 1
	_elapsed = 0.0

func remove_coin_at(idx: int) -> void:
	if idx >= 0 and idx < coins.size():
		coins.remove_at(idx)

func remove_powerup_at(idx: int) -> void:
	if idx >= 0 and idx < powerups.size():
		var n: Node = powerups[idx]["node"]
		if is_instance_valid(n):
			n.queue_free()
		powerups.remove_at(idx)

func clear_sky_coins() -> void:
	for i in range(coins.size() - 1, -1, -1):
		if bool(coins[i]["is_sky"]) and float(coins[i]["z"]) < -8.0:
			coins.remove_at(i)
	sync_coin_instances()

func clear_obstacles_ahead(max_distance: float = 34.0) -> void:
	for i in range(obstacles.size() - 1, -1, -1):
		var o := obstacles[i]
		var front_with_ramp: float = float(o["z"]) + float(o["half_len"]) + float(o.get("ramp_length", 0.0))
		var back: float = float(o["z"]) - float(o["half_len"])
		if front_with_ramp > -max_distance and back < 12.0:
			if is_instance_valid(o["node"]):
				(o["node"] as Node).queue_free()
			obstacles.remove_at(i)

func sync_coin_instances() -> void:
	var count: int = mini(coins.size(), MAX_COINS)
	_coin_mm.visible_instance_count = count
	var rot_z_90 := Basis(Vector3.FORWARD, PI * 0.5)
	for i in range(count):
		var c := coins[i]
		var b := Basis(Vector3.UP, float(c["rot_y"])) * rot_z_90
		_coin_mm.set_instance_transform(i, Transform3D(b, Vector3(float(c["x"]), float(c["y"]), float(c["z"]))))

func smash_voxel_obstacle(o: Dictionary, impact_x: float, impact_y: float) -> void:
	if bool(o.get("smashed", false)):
		return
	o["smashed"] = true
	_voxel_carves_total += 1

	# Real godot_voxel VoxelTool carving into the barrier's VoxelBuffer!
	var vbuf: RefCounted = o.get("voxel_buffer", null)
	var vmesh_node: MeshInstance3D = o.get("voxel_mesh_node", null)
	if vbuf != null and is_instance_valid(vmesh_node) and ClassDB.class_exists("VoxelMesherCubes"):
		var vt: RefCounted = vbuf.call("get_voxel_tool") as RefCounted
		if vt != null:
			vt.set("channel", 0)
			vt.set("mode", 1) # MODE_REMOVE
			vt.set("value", 0)
			# Carve a wide ragged blast tunnel right through the center of the voxel wall
			var local_x: float = clampf((impact_x - float(o["x"])) / 0.35 + 4.5, 2.0, 7.0)
			var local_y: float = clampf(impact_y / 0.35 + 2.0, 1.5, 5.5)
			vt.call("do_sphere", Vector3(local_x, local_y, 2.0), 3.1)

			var mesher: Resource = ClassDB.instantiate("VoxelMesherCubes") as Resource
			if mesher != null:
				_configure_wall_palette(mesher)
				var rebuilt: Mesh = mesher.call("build_mesh", vbuf, []) as Mesh
				if rebuilt != null and rebuilt.get_surface_count() > 0:
					vmesh_node.mesh = _center_wall_mesh(rebuilt)
				else:
					vmesh_node.visible = false
	elif is_instance_valid(vmesh_node):
		vmesh_node.visible = false

func update_spawner(dt: float, speed: float, night_factor: float, is_jetpack: bool) -> void:
	_elapsed += dt

	for i in range(obstacles.size() - 1, -1, -1):
		var o := obstacles[i]
		o["prev_z"] = float(o["z"])

		if bool(o.get("is_moving", false)) and not bool(o.get("moving_active", false)) and float(o["z"]) >= MOVING_TRAIN_ACTIVATE_Z:
			o["moving_active"] = true

		# Anti-collision safeguard for oncoming trains
		if bool(o.get("is_moving", false)) and bool(o.get("moving_active", false)) and float(o.get("extra_speed", 0.0)) > 0.0:
			var my_front: float = float(o["z"]) + float(o["half_len"])
			for j in range(obstacles.size()):
				if j == i:
					continue
				var other := obstacles[j]
				if int(other["lane"]) != int(o["lane"]):
					continue
				var other_back: float = float(other["z"]) - float(other["half_len"])
				if other_back >= my_front - 2.0 and other_back - my_front < 3.0:
					o["extra_speed"] = 0.0
					o["is_moving"] = false
					o["moving_active"] = false
					break

		var move_spd: float = speed + float(o.get("extra_speed", 0.0)) if (bool(o.get("is_moving", false)) and bool(o.get("moving_active", false))) else speed
		o["z"] = float(o["z"]) + move_spd * dt
		var node: Node3D = o["node"]
		if is_instance_valid(node):
			node.position.z = float(o["z"])

		var fmat: ShaderMaterial = o.get("front_mat", null)
		if fmat != null:
			fmat.set_shader_parameter("emission_energy", 0.08 + night_factor * 0.55)
		var bmat: ShaderMaterial = o.get("beam_mat", null)
		if bmat != null:
			var base_a: float = 0.24 if bool(o.get("is_moving", false)) else 0.06
			bmat.set_shader_parameter("tint_color", Color(1.0, 0.96, 0.72, base_a + night_factor * 0.30))

		if float(o["z"]) - float(o["half_len"]) > DESPAWN_Z:
			if is_instance_valid(node):
				node.queue_free()
			obstacles.remove_at(i)

	for i in range(coins.size() - 1, -1, -1):
		var c := coins[i]
		c["z"] = float(c["z"]) + speed * dt
		c["rot_y"] = float(c["rot_y"]) + dt * 3.6
		if float(c["z"]) > DESPAWN_Z:
			coins.remove_at(i)

	for i in range(powerups.size() - 1, -1, -1):
		var p := powerups[i]
		p["z"] = float(p["z"]) + speed * dt
		var pnode: Node3D = p["node"]
		if is_instance_valid(pnode):
			pnode.position.z = float(p["z"])
			pnode.position.y = float(p["base_y"]) + sin(_elapsed * 5.0 + float(p["phase"])) * 0.24
			pnode.rotation.y += dt * 2.5
		if float(p["z"]) > DESPAWN_Z:
			remove_powerup_at(i)

	next_chunk_z += speed * dt
	while next_chunk_z > SPAWN_HORIZON_Z:
		_spawn_next_chunk(next_chunk_z)

	if is_jetpack:
		if not _was_jetpack:
			sky_coin_z = -42.0
			_last_sky_lane = 1
		sky_coin_z += speed * dt
		while sky_coin_z > -145.0:
			var delta: int = randi_range(-1, 1)
			_last_sky_lane = clampi(_last_sky_lane + delta, 0, 2)
			_spawn_coin_line(_last_sky_lane, sky_coin_z, 7, 3.0, float(GameConfig.PHYSICS["jetpack_height"]) + 0.4, true)
			sky_coin_z -= 24.0
	elif _was_jetpack:
		clear_sky_coins()
		sky_coin_z = -42.0
	_was_jetpack = is_jetpack

func get_obstacle_boxes_packed() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for o in obstacles:
		if bool(o.get("smashed", false)):
			continue
		var cz: float = float(o["z"])
		if cz < -46.0 or cz > 20.0:
			continue
		var h: float = float(o["height"])
		out.append(float(o["x"]))
		out.append(h * 0.5)
		out.append(cz)
		out.append(float(o["half_width"]))
		out.append(h * 0.5)
		out.append(float(o["half_len"]))
	return out

func get_voxel_carves_total() -> int:
	return _voxel_carves_total

func _shuffle_lanes() -> Array[int]:
	var arr: Array[int] = [0, 1, 2]
	arr.shuffle()
	return arr

func _spawn_next_chunk(start_z: float) -> void:
	chunks_spawned += 1
	var lanes := _shuffle_lanes()
	var pattern: int = randi_range(0, 5)
	var chunk_len: float = 28.0

	match pattern:
		0:
			# Train with climbable ramp + low barrier + coin trail over roof
			_spawn_train(lanes[0], start_z - 10.0, true, false)
			_spawn_coin_line(lanes[0], start_z - 4.0, 6, 2.3, float(GameConfig.PHYSICS["train_height"]) + 1.0, false)
			_spawn_low_barrier(lanes[1], start_z - 11.0)
			_spawn_coin_arc(lanes[1], start_z - 11.0, 5, 1.5, 2.45)
			chunk_len = 32.0
		1:
			# Destructible godot_voxel Cracked Barrier showcase + adjacent train
			_spawn_voxel_barrier(lanes[0], start_z - 9.0)
			_spawn_coin_line(lanes[0], start_z - 5.0, 4, 2.2, 1.0, false)
			_spawn_train(lanes[1], start_z - 12.0, false, chunks_spawned > 2 and randf() < 0.45)
			_spawn_high_barrier(lanes[2], start_z - 11.0)
			chunk_len = 30.0
		2:
			# Classic 2-lane train squeeze with coin ribbon down the open escape lane
			_spawn_train(lanes[0], start_z - 11.0, false, false)
			_spawn_train(lanes[1], start_z - 11.0, true, false)
			_spawn_coin_line(lanes[2], start_z - 4.0, 7, 2.3, 1.05, false)
			chunk_len = 31.0
		3:
			# Alternating low / high barriers + destructible voxel wall on 3rd lane
			_spawn_low_barrier(lanes[0], start_z - 8.0)
			_spawn_high_barrier(lanes[1], start_z - 8.0)
			_spawn_voxel_barrier(lanes[2], start_z - 15.0)
			_spawn_coin_line(lanes[1], start_z - 4.0, 5, 2.2, 0.85, false)
			chunk_len = 27.0
		4:
			# Oncoming express train + ramp train + coins
			_spawn_train(lanes[0], start_z - 14.0, false, chunks_spawned > 1)
			_spawn_low_barrier(lanes[1], start_z - 12.0)
			_spawn_coin_arc(lanes[1], start_z - 12.0, 5, 1.6, 2.4)
			_spawn_train(lanes[2], start_z - 12.0, true, false)
			chunk_len = 34.0
		_:
			# Triple challenge with guaranteed jumpable / rollable / smashable paths
			_spawn_voxel_barrier(lanes[0], start_z - 10.0)
			_spawn_low_barrier(lanes[1], start_z - 10.0)
			_spawn_high_barrier(lanes[2], start_z - 16.0)
			_spawn_coin_line(lanes[0], start_z - 3.0, 6, 2.2, 1.05, false)
			chunk_len = 28.0

	powerup_cooldown -= 1
	if powerup_cooldown <= 0:
		powerup_cooldown = randi_range(3, 5)
		var ptypes: Array[String] = ["jetpack", "magnet", "sneakers", "multiplier", "hoverboard"]
		var pt: String = ptypes[randi() % ptypes.size()]
		_spawn_powerup(lanes[2], start_z - 4.5, 1.35, pt)

	next_chunk_z -= chunk_len

func _spawn_train(lane_idx: int, center_z: float, has_ramp: bool, is_moving: bool) -> void:
	var half_len: float = float(GameConfig.PHYSICS["train_length"]) * 0.5
	var train_w: float = float(GameConfig.PHYSICS["train_width"])
	var train_h: float = float(GameConfig.PHYSICS["train_height"])
	var ramp_len: float = float(GameConfig.PHYSICS["ramp_length"]) if has_ramp else 0.0
	var x: float = GameConfig.LANES[lane_idx]

	var root := Node3D.new()
	root.position = Vector3(x, 0.0, center_z)
	var theme: Dictionary = _train_themes[randi() % _train_themes.size()]

	# Main carriage body
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(train_w, train_h, half_len * 2.0)
	bm.subdivide_depth = 6
	body.mesh = bm
	body.material_override = theme["side"]
	body.position = Vector3(0.0, train_h * 0.5, 0.0)
	body.extra_cull_margin = 40.0
	root.add_child(body)

	# Front windshield/headlight faceplate (+Z facing player)
	var fmat: ShaderMaterial = (theme["front"] as ShaderMaterial).duplicate()
	var front := MeshInstance3D.new()
	var fm := QuadMesh.new()
	fm.size = Vector2(train_w * 0.96, train_h * 0.96)
	front.mesh = fm
	front.material_override = fmat
	front.position = Vector3(0.0, train_h * 0.5, half_len + 0.03)
	front.extra_cull_margin = 40.0
	root.add_child(front)

	# Roof trim
	var roof := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(train_w * 0.88, 0.22, half_len * 1.92)
	rm.subdivide_depth = 6
	roof.mesh = rm
	roof.material_override = GameConfig.make_curved_material(Color("#cbd5e1"), "", Vector2.ONE, 0.6, 0.25)
	roof.position = Vector3(0.0, train_h + 0.08, 0.0)
	roof.extra_cull_margin = 40.0
	root.add_child(roof)

	# Grounded contact-shadow AO under train (Visual Standard #3)
	var ao := MeshInstance3D.new()
	var aom := PlaneMesh.new()
	aom.size = Vector2(train_w + 0.55, half_len * 2.0 + 0.8)
	aom.subdivide_depth = 6
	ao.mesh = aom
	ao.material_override = GameConfig.make_ao_material(0.50, Color.BLACK, false)
	ao.position = Vector3(0.0, 0.03, 0.0)
	ao.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ao.extra_cull_margin = 40.0
	root.add_child(ao)

	# Headlight cone for moving / stationary trains
	var beam_mat := GameConfig.make_ao_material(0.24 if is_moving else 0.06, Color("#fff5b8"), false)
	var beam := MeshInstance3D.new()
	var beam_mesh := PlaneMesh.new()
	beam_mesh.size = Vector2(train_w * 0.9, 9.0 if is_moving else 4.5)
	beam_mesh.subdivide_depth = 4
	beam.mesh = beam_mesh
	beam.material_override = beam_mat
	beam.position = Vector3(0.0, 0.05, half_len + (4.5 if is_moving else 2.25))
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.extra_cull_margin = 40.0
	root.add_child(beam)

	# Climbable yellow-chevron ramp attached to front (+Z)
	if has_ramp:
		var ramp := MeshInstance3D.new()
		var rmesh := BoxMesh.new()
		var slope_len := sqrt(ramp_len * ramp_len + train_h * train_h)
		rmesh.size = Vector3(train_w * 0.92, 0.28, slope_len)
		rmesh.subdivide_depth = 4
		ramp.mesh = rmesh
		ramp.material_override = GameConfig.make_curved_material(Color("#f59e0b"), "", Vector2.ONE, 0.52, 0.18, Color("#fbbf24"), 0.25)
		ramp.position = Vector3(0.0, train_h * 0.5 - 0.1, half_len + ramp_len * 0.5)
		ramp.rotation.x = atan2(train_h, ramp_len)
		ramp.extra_cull_margin = 40.0
		root.add_child(ramp)

	add_child(root)
	obstacles.append({
		"type": "train",
		"lane": lane_idx,
		"x": x,
		"z": center_z,
		"prev_z": center_z,
		"half_width": train_w * 0.5,
		"half_len": half_len,
		"height": train_h,
		"min_y": 0.0,
		"has_ramp": has_ramp,
		"ramp_length": ramp_len,
		"is_moving": is_moving,
		"moving_active": false,
		"extra_speed": MOVING_TRAIN_EXTRA_SPEED if is_moving else 0.0,
		"node": root,
		"front_mat": fmat,
		"beam_mat": beam_mat,
	})

func _spawn_low_barrier(lane_idx: int, center_z: float) -> void:
	var x: float = GameConfig.LANES[lane_idx]
	var root := Node3D.new()
	root.position = Vector3(x, 0.0, center_z)

	var bar := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.45, 0.58, 0.34)
	bar.mesh = bm
	bar.material_override = GameConfig.make_curved_material(Color("#ef4444"), "", Vector2.ONE, 0.45, 0.15, Color("#ff6b35"), 0.18)
	bar.position = Vector3(0.0, 0.92, 0.0)
	bar.extra_cull_margin = 40.0
	root.add_child(bar)

	var post_mat := GameConfig.make_curved_material(Color("#e2e8f0"), "", Vector2.ONE, 0.4, 0.5)
	for sx in [-1.05, 1.05]:
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.18, 1.25, 0.24)
		post.mesh = pm
		post.material_override = post_mat
		post.position = Vector3(sx, 0.62, 0.0)
		post.extra_cull_margin = 40.0
		root.add_child(post)

	var ao := MeshInstance3D.new()
	var aom := PlaneMesh.new()
	aom.size = Vector2(2.7, 0.9)
	ao.mesh = aom
	ao.material_override = GameConfig.make_ao_material(0.45, Color.BLACK, false)
	ao.position = Vector3(0.0, 0.03, 0.0)
	ao.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ao)

	add_child(root)
	obstacles.append({
		"type": "low_barrier",
		"lane": lane_idx,
		"x": x,
		"z": center_z,
		"prev_z": center_z,
		"half_width": 1.22,
		"half_len": 0.35,
		"height": 1.26,
		"min_y": 0.0,
		"node": root,
	})

func _spawn_high_barrier(lane_idx: int, center_z: float) -> void:
	var x: float = GameConfig.LANES[lane_idx]
	var root := Node3D.new()
	root.position = Vector3(x, 0.0, center_z)

	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.65, 1.25, 0.34)
	board.mesh = bm
	board.material_override = GameConfig.make_curved_material(Color("#0284c7"), "", Vector2.ONE, 0.42, 0.18, Color("#38bdf8"), 0.25)
	board.position = Vector3(0.0, 2.02, 0.0)
	board.extra_cull_margin = 40.0
	root.add_child(board)

	var post_mat := GameConfig.make_curved_material(Color("#f8fafc"), "", Vector2.ONE, 0.4, 0.5)
	for sx in [-1.22, 1.22]:
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.18, 2.75, 0.24)
		post.mesh = pm
		post.material_override = post_mat
		post.position = Vector3(sx, 1.38, 0.0)
		post.extra_cull_margin = 40.0
		root.add_child(post)

	var ao := MeshInstance3D.new()
	var aom := PlaneMesh.new()
	aom.size = Vector2(2.8, 1.0)
	ao.mesh = aom
	ao.material_override = GameConfig.make_ao_material(0.42, Color.BLACK, false)
	ao.position = Vector3(0.0, 0.03, 0.0)
	ao.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ao)

	add_child(root)
	obstacles.append({
		"type": "high_barrier",
		"lane": lane_idx,
		"x": x,
		"z": center_z,
		"prev_z": center_z,
		"half_width": 1.32,
		"half_len": 0.36,
		"height": 2.72,
		"min_y": 1.28,
		"node": root,
	})

func _configure_wall_palette(mesher: Resource) -> void:
	if ClassDB.class_exists("VoxelColorPalette"):
		var pal: Resource = ClassDB.instantiate("VoxelColorPalette") as Resource
		if pal != null:
			pal.call("set_color", 1, Color("#7c4a2d"))
			pal.call("set_color", 2, Color("#9a5b32"))
			pal.call("set_color", 3, Color("#ff8800"))
			mesher.set("palette", pal)
			mesher.set("color_mode", 1)

func _center_wall_mesh(src: Mesh) -> ArrayMesh:
	var arr_mesh := ArrayMesh.new()
	if src == null or src.get_surface_count() == 0:
		return arr_mesh
	var arrays := src.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in range(verts.size()):
		var v: Vector3 = verts[i]
		verts[i] = Vector3((v.x - 4.5) * 0.34, (v.y - 1.0) * 0.34, (v.z - 2.0) * 0.34)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return arr_mesh

func _spawn_voxel_barrier(lane_idx: int, center_z: float) -> void:
	var x: float = GameConfig.LANES[lane_idx]
	var root := Node3D.new()
	root.position = Vector3(x, 0.0, center_z)

	var vbuf: RefCounted = null
	var vmesh_inst := MeshInstance3D.new()
	vmesh_inst.material_override = _voxel_wall_mat
	vmesh_inst.extra_cull_margin = 40.0

	# Build real destructible voxel block using godot_voxel VoxelBuffer + VoxelTool + VoxelMesherCubes
	if ClassDB.class_exists("VoxelBuffer") and ClassDB.class_exists("VoxelMesherCubes"):
		vbuf = ClassDB.instantiate("VoxelBuffer") as RefCounted
		if vbuf != null:
			vbuf.call("create", 9, 8, 4)
			var vt: RefCounted = vbuf.call("get_voxel_tool") as RefCounted
			if vt != null:
				vt.set("channel", 0)
				for z in range(1, 3):
					for y in range(1, 7):
						for vx in range(1, 8):
							var is_crack: bool = ((vx == 4 and y >= 2 and y <= 5) or (y == 3 and vx >= 3 and vx <= 5))
							vt.call("set_voxel", Vector3i(vx, y, z), 3 if is_crack else (1 if (vx + y) % 2 == 0 else 2))
			var mesher: Resource = ClassDB.instantiate("VoxelMesherCubes") as Resource
			if mesher != null:
				_configure_wall_palette(mesher)
				var raw_mesh: Mesh = mesher.call("build_mesh", vbuf, []) as Mesh
				if raw_mesh != null and raw_mesh.get_surface_count() > 0:
					vmesh_inst.mesh = _center_wall_mesh(raw_mesh)

	if vmesh_inst.mesh == null:
		var fallback := BoxMesh.new()
		fallback.size = Vector3(2.4, 2.05, 0.72)
		vmesh_inst.mesh = fallback
		vmesh_inst.position.y = 1.02

	root.add_child(vmesh_inst)

	# Grounded AO under voxel barrier
	var ao := MeshInstance3D.new()
	var aom := PlaneMesh.new()
	aom.size = Vector2(2.7, 1.2)
	ao.mesh = aom
	ao.material_override = GameConfig.make_ao_material(0.48, Color.BLACK, false)
	ao.position = Vector3(0.0, 0.03, 0.0)
	ao.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ao)

	add_child(root)
	obstacles.append({
		"type": "voxel_barrier",
		"lane": lane_idx,
		"x": x,
		"z": center_z,
		"prev_z": center_z,
		"half_width": 1.22,
		"half_len": 0.48,
		"height": 2.15,
		"min_y": 0.0,
		"smashed": false,
		"voxel_buffer": vbuf,
		"voxel_mesh_node": vmesh_inst,
		"node": root,
	})

func _spawn_coin_line(lane_idx: int, start_z: float, count: int, spacing: float, y: float, is_sky: bool) -> void:
	var x: float = GameConfig.LANES[lane_idx]
	for i in range(count):
		if coins.size() >= MAX_COINS:
			break
		coins.append({
			"x": x,
			"y": y,
			"z": start_z - float(i) * spacing,
			"rot_y": float(i) * 0.45,
			"is_sky": is_sky,
		})

func _spawn_coin_arc(lane_idx: int, center_z: float, count: int, spacing: float, peak_y: float) -> void:
	var x: float = GameConfig.LANES[lane_idx]
	var half: float = float(count - 1) * 0.5
	for i in range(count):
		if coins.size() >= MAX_COINS:
			break
		var norm: float = (float(i) - half) / maxf(1.0, half)
		var y: float = 0.95 + (1.0 - norm * norm) * (peak_y - 0.95)
		coins.append({
			"x": x,
			"y": y,
			"z": center_z - (float(i) - half) * spacing,
			"rot_y": float(i) * 0.45,
			"is_sky": false,
		})

func _spawn_powerup(lane_idx: int, center_z: float, base_y: float, ptype: String) -> void:
	var x: float = GameConfig.LANES[lane_idx]
	var meta: Dictionary = GameConfig.POWERUP_META.get(ptype, {"color": Color("#38bdf8")})
	var col: Color = meta["color"]

	var node := Node3D.new()
	node.position = Vector3(x, base_y, center_z)

	var orb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.46
	sm.height = 0.92
	orb.mesh = sm
	orb.material_override = GameConfig.make_curved_material(col, "", Vector2.ONE, 0.2, 0.3, col, 1.8)
	orb.extra_cull_margin = 40.0
	node.add_child(orb)

	var halo := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.54
	tm.outer_radius = 0.66
	halo.mesh = tm
	halo.material_override = GameConfig.make_curved_material(Color.WHITE, "", Vector2.ONE, 0.15, 0.5, col, 2.2)
	halo.rotation_degrees.x = 65.0
	halo.extra_cull_margin = 40.0
	node.add_child(halo)

	add_child(node)
	powerups.append({
		"type": ptype,
		"x": x,
		"y": base_y,
		"base_y": base_y,
		"z": center_z,
		"phase": randf() * TAU,
		"node": node,
	})
