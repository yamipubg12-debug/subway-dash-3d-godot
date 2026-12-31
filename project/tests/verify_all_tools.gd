extends SceneTree

func _init() -> void:
	print("=== SUBWAY DASH 3D (GODOT 4.6) 5-TOOL VERIFICATION ===")
	var errors: Array[String] = []

	# 1. Verify all 3 GDExtensions registered their C++ classes
	var required_classes: Array[String] = [
		"SubwayJoltSim",
		"SubwayEffekseerVFX",
		"SubwayRecastCrowd",
		"Terrain3D",
		"VoxelTerrain",
		"VoxelBuffer",
		"VoxelMesherCubes",
	]
	for cls in required_classes:
		var ok: bool = ClassDB.class_exists(cls)
		print("  [CLASS] %s -> %s" % [cls, "OK" if ok else "MISSING"])
		if not ok:
			errors.append("Missing GDExtension class: %s" % cls)

	# 2. Load and instantiate Main.tscn
	var packed: PackedScene = load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		errors.append("Failed to load res://scenes/Main.tscn")
		_finish(errors)
		return

	var main: MainGame = packed.instantiate() as MainGame
	root.add_child(main)
	await process_frame

	# 3. Verify all 5 tools live inside MainGame
	main.start_run()
	main.toggle_tech_debug()

	# Spawn a voxel barrier smash + hoverboard shockwave + step 20 frames
	main.vfx_bridge.spawn_voxel_smash(Vector3(0.0, 1.0, -4.0), Color("#c26d38"), 26.0)
	main.vfx_bridge.spawn_coin_pickup(Vector3(0.0, 1.0, -2.0))
	main.activate_hoverboard()

	for i in range(20):
		if i == 5:
			main.move_left()
		elif i == 10:
			main.jump()
		elif i == 15:
			main.roll()
		await process_frame

	# Explicitly test carving a real godot_voxel barrier via VoxelTool
	var carved_one: bool = false
	for o in main.spawner.obstacles:
		if String(o["type"]) == "voxel_barrier":
			main.spawner.smash_voxel_obstacle(o, float(o["x"]), 1.0)
			carved_one = true
			break
	if not carved_one:
		# Spawn one directly and carve it
		main.spawner._spawn_voxel_barrier(1, -10.0)
		var last_o: Dictionary = main.spawner.obstacles[main.spawner.obstacles.size() - 1]
		main.spawner.smash_voxel_obstacle(last_o, 0.0, 1.0)
		carved_one = main.spawner.get_voxel_carves_total() > 0

	var vfx_stats: Dictionary = main.vfx_bridge.get_stats()
	var ai_stats: Dictionary = main.ai_bridge.get_stats()
	var world_stats: Dictionary = main.world.get_stats()

	print("  [TOOL 1: JoltPhysics] debris=%d total_bodies=%d step_ms=%.3f" % [
		int(vfx_stats["jolt_debris"]), int(vfx_stats["jolt_bodies"]), float(vfx_stats["jolt_ms"])
	])
	print("  [TOOL 2: Terrain3D] ready=%s regions=%d" % [
		str(world_stats["terrain3d_ready"]), int(world_stats["terrain3d_regions"])
	])
	print("  [TOOL 3: godot_voxel] tunnel_ready=%s voxel_carves=%d" % [
		str(world_stats["voxel_ready"]), main.spawner.get_voxel_carves_total()
	])
	print("  [TOOL 4: Effekseer] loaded_efkefc=%d active_instances=%d rendered_efk=%d total_vfx=%d" % [
		int(vfx_stats["efk_loaded"]), int(vfx_stats["efk_instances"]), int(vfx_stats["efk_rendered"]), int(vfx_stats["vfx_total"])
	])
	print("  [TOOL 5: Recast/Detour] nav_polys=%d crowd_agents=%d build_ms=%.3f guard_pos=%s" % [
		int(ai_stats["polys"]), int(ai_stats["agents"]), float(ai_stats["build_ms"]), str(main.ai_bridge.guard_node.position)
	])

	if int(vfx_stats["jolt_debris"]) <= 0:
		errors.append("JoltPhysics debris did not spawn")
	if not bool(world_stats["terrain3d_ready"]) or int(world_stats["terrain3d_regions"]) <= 0:
		errors.append("Terrain3D failed to initialize regions")
	if not bool(world_stats["voxel_ready"]) or not carved_one:
		errors.append("godot_voxel tunnel or VoxelTool carve failed")
	if int(vfx_stats["efk_loaded"]) < 4 or int(vfx_stats["efk_instances"]) <= 0:
		errors.append("Effekseer .efkefc loading or simulation failed")
	if int(ai_stats["polys"]) <= 0 or int(ai_stats["agents"]) < 5:
		errors.append("Recast/DetourCrowd navmesh or crowd agents failed")

	# Verify crash recoil + gameover flow
	main._handle_crash("Verification test crash")
	for _i in range(4):
		await process_frame
	if main.state != "GAMEOVER" and float(main.powerups["hoverboard"]) <= 0.0:
		# First crash consumed hoverboard shield (expected!), trigger second crash
		main._handle_crash("Verification second crash")
		await process_frame
	if main.state != "GAMEOVER":
		errors.append("Expected GAMEOVER state after shieldless crash, got: %s" % main.state)

	_finish(errors)

func _finish(errors: Array[String]) -> void:
	if errors.is_empty():
		print("=== ALL 5 TOOLS & GAME LOOP VERIFIED SUCCESSFULLY ===")
		quit(0)
	else:
		for e in errors:
			printerr("FAIL: %s" % e)
		quit(1)
