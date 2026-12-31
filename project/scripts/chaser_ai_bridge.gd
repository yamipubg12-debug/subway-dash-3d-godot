class_name ChaserAiBridge
extends Node3D

var recast_crowd: Node = null
var guard_node: Node3D = null
var dog_node: Node3D = null
var drone_nodes: Array[Node3D] = []

var _guard_anim: AnimationPlayer = null
var _dog_anim: AnimationPlayer = null
var _nav_rebuild_timer: float = 0.0
var _drone_phase: float = 0.0

func _ready() -> void:
	if ClassDB.class_exists("SubwayRecastCrowd"):
		recast_crowd = ClassDB.instantiate("SubwayRecastCrowd")
		recast_crowd.name = "SubwayRecastCrowd"
		add_child(recast_crowd)
	else:
		push_warning("SubwayRecastCrowd GDExtension class not loaded")

	_build_guard_and_hound()
	_build_patrol_drones()
	if recast_crowd != null:
		recast_crowd.call("rebuild_navmesh", PackedFloat32Array())

func _build_guard_and_hound() -> void:
	guard_node = _load_chaser_glb("res://assets/models/guard.glb", 1.92, PI, Color("#1e3a8a"))
	guard_node.name = "InspectorGuard"
	guard_node.position = Vector3(-1.45, 0.0, 4.2)
	add_child(guard_node)
	_guard_anim = _find_anim(guard_node)

	dog_node = _load_chaser_glb("res://assets/models/hound.glb", 0.96, PI, Color("#92400e"))
	dog_node.name = "Bulldog"
	dog_node.position = Vector3(1.45, 0.0, 4.5)
	add_child(dog_node)
	_dog_anim = _find_anim(dog_node)

func _load_chaser_glb(path: String, target_h: float, yaw: float, fallback_color: Color) -> Node3D:
	var holder := Node3D.new()

	# Grounded contact-shadow AO under each chaser
	var ao := MeshInstance3D.new()
	var aq := QuadMesh.new()
	aq.size = Vector2(1.5, 1.5)
	aq.orientation = PlaneMesh.FACE_Y
	ao.mesh = aq
	ao.material_override = GameConfig.make_ao_material(0.45, Color.BLACK, true)
	ao.position = Vector3(0.0, 0.04, 0.0)
	ao.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(ao)

	var loaded := false
	if ResourceLoader.exists(path):
		var packed: PackedScene = load(path) as PackedScene
		if packed != null:
			var inst := packed.instantiate()
			if inst is Node3D:
				var n3 := inst as Node3D
				holder.add_child(n3)
				var aabb := _calc_aabb(n3)
				if aabb.size.y > 0.05:
					var s: float = target_h / aabb.size.y
					n3.scale = Vector3(s, s, s)
					n3.position.y = -aabb.position.y * s
				n3.rotation.y = yaw
				GameConfig.apply_curved_world_to_glb(n3)
				loaded = true

	if not loaded:
		var m := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = target_h * 0.18
		cap.height = target_h * 0.85
		m.mesh = cap
		m.material_override = GameConfig.make_curved_material(fallback_color)
		m.position.y = target_h * 0.48
		holder.add_child(m)
	return holder

func _calc_aabb(root: Node3D) -> AABB:
	var acc := AABB()
	var first := true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var b := (cur as MeshInstance3D).get_aabb()
			if b.size.length() > 0.001:
				acc = b if first else acc.merge(b)
				first = false
		for c in cur.get_children():
			stack.append(c)
	return acc

func _find_anim(root: Node) -> AnimationPlayer:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is AnimationPlayer:
			return cur as AnimationPlayer
		for c in cur.get_children():
			stack.append(c)
	return null

func _build_patrol_drones() -> void:
	var body_mat := GameConfig.make_curved_material(Color("#1e293b"), "", Vector2.ONE, 0.3, 0.75)
	var eye_mat := GameConfig.make_curved_material(Color("#38bdf8"), "", Vector2.ONE, 0.15, 0.2, Color("#38bdf8"), 2.8)
	var beacon_mat := GameConfig.make_curved_material(Color("#ef4444"), "", Vector2.ONE, 0.15, 0.2, Color("#ff3b30"), 2.6)

	for i in range(3):
		var d := Node3D.new()
		d.name = "DetourPatrolDrone_%d" % i

		var hull := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.42
		sm.height = 0.52
		hull.mesh = sm
		hull.material_override = body_mat
		hull.position.y = 2.65
		hull.extra_cull_margin = 40.0
		d.add_child(hull)

		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.45
		tm.outer_radius = 0.58
		ring.mesh = tm
		ring.material_override = eye_mat if i != 1 else beacon_mat
		ring.position.y = 2.65
		ring.extra_cull_margin = 40.0
		d.add_child(ring)

		add_child(d)
		drone_nodes.append(d)

func reset_positions() -> void:
	if recast_crowd != null:
		recast_crowd.call("rebuild_navmesh", PackedFloat32Array())
		recast_crowd.call("teleport_agent", 0, Vector3(-1.45, 0.0, 4.2))
		recast_crowd.call("teleport_agent", 1, Vector3(1.45, 0.0, 4.5))
		for i in range(3):
			recast_crowd.call("teleport_agent", 2 + i, Vector3(GameConfig.LANES[i], 0.0, -14.0 - float(i) * 9.0))

func update_ai(dt: float, player_x: float, player_y: float, chaser_dist: float, speed: float, is_playing: bool, obstacle_boxes: PackedFloat32Array) -> void:
	_drone_phase += dt

	# Rebuild dynamic Recast navmesh around live trains/barriers at ~7 Hz
	_nav_rebuild_timer -= dt
	if recast_crowd != null and _nav_rebuild_timer <= 0.0:
		_nav_rebuild_timer = 0.14
		recast_crowd.call("rebuild_navmesh", obstacle_boxes)

	# Visual Standard #5: Guard & Bulldog flank laterally behind runner, shifting inward on outer lanes so they NEVER occlude runner
	var flank_left: float = clampf(player_x - 1.45, -4.7, 4.7)
	var flank_right: float = clampf(player_x + 1.45, -4.7, 4.7)
	if player_x < -2.0:
		flank_left = player_x + 1.15
		flank_right = player_x + 2.35
	elif player_x > 2.0:
		flank_right = player_x - 1.15
		flank_left = player_x - 2.35

	var guard_target := Vector3(flank_left, 0.0, chaser_dist)
	var dog_target := Vector3(flank_right, 0.0, chaser_dist + 0.35)

	if recast_crowd != null:
		recast_crowd.call("set_agent_target", 0, guard_target)
		recast_crowd.call("set_agent_target", 1, dog_target)

		# Patrol drones sweep smoothly across open corridor lanes avoiding trains via DetourCrowd!
		for i in range(3):
			var target_lane_x: float = sin(_drone_phase * (0.65 + float(i) * 0.22) + float(i) * 2.1) * 3.4
			var target_z: float = -12.0 - float(i) * 10.5 + cos(_drone_phase * 0.8 + float(i)) * 4.5
			recast_crowd.call("set_agent_target", 2 + i, Vector3(target_lane_x, 0.0, target_z))

		recast_crowd.call("step_crowd", dt)

		var gp: Vector3 = recast_crowd.call("get_agent_position", 0)
		var dp: Vector3 = recast_crowd.call("get_agent_position", 1)
		guard_node.position = guard_node.position.lerp(Vector3(gp.x, player_y * 0.15, gp.z), 1.0 - exp(-12.0 * dt))
		dog_node.position = dog_node.position.lerp(Vector3(dp.x, player_y * 0.12, dp.z), 1.0 - exp(-14.0 * dt))

		for i in range(drone_nodes.size()):
			var ap: Vector3 = recast_crowd.call("get_agent_position", 2 + i)
			var av: Vector3 = recast_crowd.call("get_agent_velocity", 2 + i)
			var dn: Node3D = drone_nodes[i]
			dn.visible = is_playing
			dn.position = dn.position.lerp(Vector3(ap.x, sin(_drone_phase * 3.5 + float(i)) * 0.28, ap.z), 1.0 - exp(-9.0 * dt))
			dn.rotation.z = clampf(-av.x * 0.06, -0.35, 0.35)
			dn.rotation.y += dt * 1.8
	else:
		guard_node.position = guard_node.position.lerp(guard_target, 1.0 - exp(-10.0 * dt))
		dog_node.position = dog_node.position.lerp(dog_target, 1.0 - exp(-12.0 * dt))

	# Drive chaser GLB animations
	var anim_spd: float = clampf(speed / 22.0, 1.0, 2.0) if is_playing else 1.0
	if _guard_anim != null:
		var g_anim: String = "Run" if is_playing else "Idle"
		if _guard_anim.has_animation(g_anim) and _guard_anim.current_animation != g_anim:
			_guard_anim.play(g_anim, 0.15)
		_guard_anim.speed_scale = anim_spd
	if _dog_anim != null:
		var d_anim: String = "Run" if is_playing else "Survey"
		if _dog_anim.has_animation(d_anim) and _dog_anim.current_animation != d_anim:
			_dog_anim.play(d_anim, 0.15)
		_dog_anim.speed_scale = anim_spd * 1.15

func get_stats() -> Dictionary:
	if recast_crowd == null:
		return {"polys": 0, "agents": 0, "build_ms": 0.0}
	return {
		"polys": int(recast_crowd.call("get_navmesh_poly_count")),
		"agents": int(recast_crowd.call("get_agent_count")),
		"build_ms": float(recast_crowd.call("get_last_build_ms")),
	}
