class_name BiomeWorld
extends Node3D

const TRACK_SEGMENTS: int = 8
const TRACK_SEG_LEN: float = 34.0
const URBAN_PROP_SLOTS: int = 12
const URBAN_SLOT_STEP: float = 22.0

var curved_world := CurvedWorldManager.new()

var camera: Camera3D = null
var sun_light: DirectionalLight3D = null
var world_env: WorldEnvironment = null
var sky_mat: ProceduralSkyMaterial = null

var current_phase_name: String = "DAY"
var current_biome_index: int = 0
var current_biome_name: String = "URBAN GRAFFITI YARDS"
var night_factor: float = 0.0

var shake_time: float = 0.0
var shake_intensity: float = 0.0

var _cycle_timer: float = 0.0
var _manual_phase_offset: float = 0.0
var _elapsed: float = 0.0

var _track_segments: Array[Node3D] = []
var _urban_root: Node3D = null
var _urban_slots: Array[Node3D] = []
var _lamp_glow_mats: Array[ShaderMaterial] = []

# Tool #2: Terrain3D Canyon/Coastal Pass
var terrain3d_node: Node3D = null
var terrain3d_ready: bool = false
var terrain3d_region_count: int = 0
var _canyon_root: Node3D = null

# Tool #3: godot_voxel Underground Crystal Tunnels
var voxel_terrain_node: Node3D = null
var voxel_viewer_node: Node3D = null
var voxel_tunnel_ready: bool = false
var _voxel_root: Node3D = null
var _voxel_arch_slices: Array[Node3D] = []

func _ready() -> void:
	_setup_lighting_and_camera()
	_build_track_corridor()
	_build_urban_biome()
	_build_terrain3d_biome()
	_build_voxel_tunnel_biome()
	_apply_biome_visibility(0)
	curved_world.apply_globals()

func _setup_lighting_and_camera() -> void:
	# Lower-third runner framing camera (Visual Standard #5)
	camera = Camera3D.new()
	camera.name = "RunnerCamera"
	camera.fov = 60.0
	camera.near = 0.15
	camera.far = 230.0
	camera.position = Vector3(0.0, 5.15, 9.4)
	camera.rotation_degrees = Vector3(-16.5, 0.0, 0.0)
	camera.current = true
	add_child(camera)

	# Directional sunlight
	sun_light = DirectionalLight3D.new()
	sun_light.name = "SunLight"
	sun_light.rotation_degrees = Vector3(-48.0, 32.0, 0.0)
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_max_distance = 120.0
	add_child(sun_light)

	# Sky & horizon-locked Fog Environment
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#1884e6")
	sky_mat.sky_horizon_color = Color("#aedcff")
	sky_mat.ground_horizon_color = Color("#aedcff")
	sky_mat.ground_bottom_color = Color("#3a4b5c")

	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#86c8ef")
	env.ambient_light_energy = 0.62
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color("#aedcff")
	env.fog_density = 0.0055
	env.fog_sky_affect = 0.25

	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)

func _build_track_corridor() -> void:
	var track_mat := GameConfig.make_curved_material(
		Color("#f0f4f8"), "res://assets/textures/track_3lane_user.jpg", Vector2(1.0, 3.4), 0.82, 0.05
	)
	var wall_mat := GameConfig.make_curved_material(
		Color("#f5ece6"), "res://assets/textures/brick_graffiti.jpg", Vector2(2.6, 1.0), 0.84, 0.04
	)
	var rail_mat := GameConfig.make_curved_material(Color("#a6b5c4"), "", Vector2.ONE, 0.32, 0.78)
	var cap_mat := GameConfig.make_curved_material(Color("#9aa5b1"), "", Vector2.ONE, 0.76, 0.08)
	var ao_mat := GameConfig.make_ao_material(0.42, Color.BLACK, false)

	var deck_mesh := PlaneMesh.new()
	deck_mesh.size = Vector2(12.4, TRACK_SEG_LEN)
	deck_mesh.subdivide_width = 4
	deck_mesh.subdivide_depth = 12

	var wall_mesh := BoxMesh.new()
	wall_mesh.size = Vector3(0.85, 3.4, TRACK_SEG_LEN)
	wall_mesh.subdivide_depth = 8

	var cap_mesh := BoxMesh.new()
	cap_mesh.size = Vector3(1.15, 0.32, TRACK_SEG_LEN)
	cap_mesh.subdivide_depth = 6

	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(0.11, 0.14, TRACK_SEG_LEN)
	rail_mesh.subdivide_depth = 6

	var ao_strip_mesh := PlaneMesh.new()
	ao_strip_mesh.size = Vector2(0.95, TRACK_SEG_LEN)
	ao_strip_mesh.subdivide_depth = 6

	for i in range(TRACK_SEGMENTS):
		var seg := Node3D.new()
		seg.position.z = 26.0 - float(i) * TRACK_SEG_LEN

		var deck := MeshInstance3D.new()
		deck.mesh = deck_mesh
		deck.material_override = track_mat
		deck.extra_cull_margin = 40.0
		seg.add_child(deck)

		# 3 pairs of metallic train rails
		for lane_x in GameConfig.LANES:
			for r_off in [-0.82, 0.82]:
				var rail := MeshInstance3D.new()
				rail.mesh = rail_mesh
				rail.material_override = rail_mat
				rail.position = Vector3(lane_x + r_off, 0.07, 0.0)
				rail.extra_cull_margin = 40.0
				seg.add_child(rail)

		# Flanking retaining walls with concrete cap & grounded AO strips
		for side in [-1.0, 1.0]:
			var wx: float = side * 6.55
			var wall := MeshInstance3D.new()
			wall.mesh = wall_mesh
			wall.material_override = wall_mat
			wall.position = Vector3(wx, 1.7, 0.0)
			wall.extra_cull_margin = 40.0
			seg.add_child(wall)

			var cap := MeshInstance3D.new()
			cap.mesh = cap_mesh
			cap.material_override = cap_mat
			cap.position = Vector3(wx, 3.55, 0.0)
			cap.extra_cull_margin = 40.0
			seg.add_child(cap)

			var ao := MeshInstance3D.new()
			ao.mesh = ao_strip_mesh
			ao.material_override = ao_mat
			ao.position = Vector3(side * 5.75, 0.03, 0.0)
			ao.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ao.extra_cull_margin = 40.0
			seg.add_child(ao)

		add_child(seg)
		_track_segments.append(seg)

func _build_urban_biome() -> void:
	_urban_root = Node3D.new()
	_urban_root.name = "UrbanGraffitiBiome"
	add_child(_urban_root)

	var facade_paths: Array[String] = [
		"res://assets/textures/city_facade_1.jpg",
		"res://assets/textures/city_facade_2.jpg",
		"res://assets/textures/facade_user_gold.jpg",
		"res://assets/textures/facade_user_teal.jpg",
		"res://assets/textures/facade_user_warm.jpg",
	]
	var facade_mats: Array[ShaderMaterial] = []
	for fp in facade_paths:
		facade_mats.append(GameConfig.make_curved_material(Color.WHITE, fp, Vector2(1.4, 2.2), 0.78, 0.06))

	var pole_mat := GameConfig.make_curved_material(Color("#334155"), "", Vector2.ONE, 0.45, 0.65)
	var trunk_mat := GameConfig.make_curved_material(Color("#5c3a21"), "", Vector2.ONE, 0.88, 0.02)
	var leaf_olive := GameConfig.make_curved_material(Color("#3f7d20"), "", Vector2.ONE, 0.76, 0.02)
	var leaf_emerald := GameConfig.make_curved_material(Color("#2ea043"), "", Vector2.ONE, 0.72, 0.02)
	var leaf_lime := GameConfig.make_curved_material(Color("#7cc532"), "", Vector2.ONE, 0.68, 0.02)
	var ao_mat := GameConfig.make_ao_material(0.42, Color.BLACK, true)

	for i in range(URBAN_PROP_SLOTS):
		var slot := Node3D.new()
		slot.position.z = 16.0 - float(i) * URBAN_SLOT_STEP

		for side in [-1.0, 1.0]:
			# Stylized city building behind retaining wall
			var b_h: float = 12.0 + float((i * 7 + (1 if side > 0 else 3)) % 14)
			var b_w: float = 8.0 + float((i * 3) % 4)
			var b_d: float = 14.0
			var bld := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(b_w, b_h, b_d)
			bm.subdivide_depth = 4
			bld.mesh = bm
			bld.material_override = facade_mats[(i + (0 if side < 0 else 2)) % facade_mats.size()]
			bld.position = Vector3(side * (12.8 + b_w * 0.5), b_h * 0.5, 0.0)
			bld.extra_cull_margin = 40.0
			slot.add_child(bld)

			# Stylized multi-cluster foliage tree (Visual Standard #4: 5 overlapping clusters)
			var tree := Node3D.new()
			tree.position = Vector3(side * 8.6, 3.4, -5.5 if side < 0 else 5.5)
			var trunk := MeshInstance3D.new()
			var tmesh := CylinderMesh.new()
			tmesh.top_radius = 0.24
			tmesh.bottom_radius = 0.44
			tmesh.height = 2.8
			trunk.mesh = tmesh
			trunk.material_override = trunk_mat
			trunk.position = Vector3(0.0, 1.4, 0.0)
			trunk.extra_cull_margin = 30.0
			tree.add_child(trunk)

			var tree_ao := MeshInstance3D.new()
			var ao_q := QuadMesh.new()
			ao_q.size = Vector2(3.0, 3.0)
			ao_q.orientation = PlaneMesh.FACE_Y
			tree_ao.mesh = ao_q
			tree_ao.material_override = ao_mat
			tree_ao.position = Vector3(0.0, 0.05, 0.0)
			tree_ao.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			tree.add_child(tree_ao)

			var clusters: Array = [
				[Vector3(0.0, 3.1, 0.0), 1.45, leaf_olive],
				[Vector3(-0.85, 3.45, 0.45), 1.15, leaf_emerald],
				[Vector3(0.85, 3.5, -0.35), 1.20, leaf_emerald],
				[Vector3(0.25, 4.15, 0.35), 1.10, leaf_lime],
				[Vector3(-0.35, 4.35, -0.45), 0.92, leaf_lime],
			]
			for cspec in clusters:
				var cl := MeshInstance3D.new()
				var sph := SphereMesh.new()
				sph.radial_segments = 8
				sph.rings = 5
				sph.radius = float(cspec[1])
				sph.height = float(cspec[1]) * 1.75
				cl.mesh = sph
				cl.material_override = cspec[2]
				cl.position = cspec[0]
				cl.extra_cull_margin = 30.0
				tree.add_child(cl)
			slot.add_child(tree)

			# Streetlight with dynamic night emissive bulb
			if i % 2 == 0:
				var pole := MeshInstance3D.new()
				var pmesh := CylinderMesh.new()
				pmesh.top_radius = 0.08
				pmesh.bottom_radius = 0.12
				pmesh.height = 5.4
				pole.mesh = pmesh
				pole.material_override = pole_mat
				pole.position = Vector3(side * 6.4, 6.2, 6.5)
				pole.extra_cull_margin = 30.0
				slot.add_child(pole)

				var bulb := MeshInstance3D.new()
				var bmesh := SphereMesh.new()
				bmesh.radius = 0.24
				bmesh.height = 0.48
				bulb.mesh = bmesh
				var lmat := GameConfig.make_curved_material(Color("#fff3c4"), "", Vector2.ONE, 0.2, 0.0, Color("#ffdf8e"), 0.5)
				bulb.material_override = lmat
				bulb.position = Vector3(side * 5.8, 8.8, 6.5)
				bulb.extra_cull_margin = 30.0
				slot.add_child(bulb)
				_lamp_glow_mats.append(lmat)

		_urban_root.add_child(slot)
		_urban_slots.append(slot)

func _build_terrain3d_biome() -> void:
	_canyon_root = Node3D.new()
	_canyon_root.name = "Terrain3DCanyonBiome"
	add_child(_canyon_root)

	# Instantiate real Terrain3D GDExtension node (Tool #2)
	if ClassDB.class_exists("Terrain3D"):
		var t3d: Node = ClassDB.instantiate("Terrain3D")
		if t3d is Node3D:
			terrain3d_node = t3d as Node3D
			terrain3d_node.name = "CanyonTerrain3D"
			terrain3d_node.set("free_editor_textures", false)
			# Position Terrain3D slightly below track level so sculpted cliffs rise majestically on both sides
			terrain3d_node.position = Vector3(0.0, -1.2, -96.0)
			_canyon_root.add_child(terrain3d_node)

			# Configure Terrain3DMaterial with Android-safe max_regions = 128
			var tmat: Variant = terrain3d_node.get("material")
			if tmat != null:
				tmat.set("max_regions", 128)
				tmat.set("world_background", 0) # NONE outside sculpted regions

			# Sculpt scenic Canyon / Coastal cliffs via Terrain3DData API
			var tdata: Variant = terrain3d_node.get("data")
			if tdata != null:
				# Import a procedural 256x256 RF heightmap image for a canyon flanking the 3-lane track
				var res: int = 256
				var h_img := Image.create(res, res, false, Image.FORMAT_RF)
				var c_img := Image.create(res, res, false, Image.FORMAT_RGBA8)
				for y in range(res):
					for x in range(res):
						var wx: float = float(x - res / 2)
						var wz: float = float(y - res / 2)
						var abs_x: float = absf(wx)
						var h: float = 0.0
						var col := Color("#b86b35")
						if abs_x < 10.5:
							h = -1.8 # Clear recessed channel for subway corridor
							col = Color("#6c584c")
						else:
							var ridge: float = clampf((abs_x - 10.5) / 28.0, 0.0, 1.0)
							var strata: float = sin(wz * 0.08 + wx * 0.05) * 4.5 + cos(wz * 0.17) * 2.2
							h = ridge * ridge * 24.0 + ridge * (5.0 + strata)
							if h > 16.0:
								col = Color("#d98a4e")
							elif h > 7.5:
								col = Color("#a85532")
							else:
								col = Color("#7f6a46")
						h_img.set_pixel(x, y, Color(h, 0.0, 0.0, 1.0))
						c_img.set_pixel(x, y, col)

				# Terrain3DData.import_images([height_img, control_img, color_img], pos, offset, scale)
				var imgs: Array[Image] = [h_img, null, c_img]
				tdata.call("import_images", imgs, Vector3(-128.0, 0.0, -128.0), 0.0, 1.0)
				tdata.call("update_maps")
				terrain3d_region_count = int(tdata.call("get_region_count"))
				terrain3d_ready = terrain3d_region_count > 0

	# Curved-world canyon mesa silhouettes flanking the tracks so horizon bend matches seamlessly
	var mesa_mat := GameConfig.make_curved_material(Color("#c46d3b"), "", Vector2.ONE, 0.88, 0.03)
	var rock_mat := GameConfig.make_curved_material(Color("#8c4a2b"), "", Vector2.ONE, 0.9, 0.02)
	for i in range(10):
		for side in [-1.0, 1.0]:
			var cliff := MeshInstance3D.new()
			var cm := BoxMesh.new()
			var h: float = 11.0 + float((i * 5) % 12)
			cm.size = Vector3(11.0, h, 22.0)
			cm.subdivide_depth = 4
			cliff.mesh = cm
			cliff.material_override = mesa_mat if i % 2 == 0 else rock_mat
			cliff.position = Vector3(side * 14.5, h * 0.5 - 0.5, 18.0 - float(i) * 23.0)
			cliff.extra_cull_margin = 40.0
			_canyon_root.add_child(cliff)

func _build_voxel_tunnel_biome() -> void:
	_voxel_root = Node3D.new()
	_voxel_root.name = "GodotVoxelTunnelBiome"
	add_child(_voxel_root)

	var voxel_shader := load("res://shaders/curved_voxel.gdshader") as Shader
	var tunnel_mat := ShaderMaterial.new()
	tunnel_mat.shader = voxel_shader
	tunnel_mat.set_shader_parameter("is_destructible_wall", false)
	tunnel_mat.set_shader_parameter("crystal_glow_strength", 1.15)

	# Tool #3: Real godot_voxel VoxelTerrain + VoxelMesherCubes + VoxelTool sculpting!
	if ClassDB.class_exists("VoxelTerrain") and ClassDB.class_exists("VoxelMesherCubes"):
		var vt: Node = ClassDB.instantiate("VoxelTerrain")
		if vt is Node3D:
			voxel_terrain_node = vt as Node3D
			voxel_terrain_node.name = "CrystalVoxelTerrain"
			voxel_terrain_node.set("generate_collisions", false)
			voxel_terrain_node.set("max_view_distance", 96)
			voxel_terrain_node.set("bounds", AABB(Vector3(-24, -4, -144), Vector3(48, 24, 176)))

			var mesher: Resource = ClassDB.instantiate("VoxelMesherCubes") as Resource
			if mesher != null:
				if ClassDB.class_exists("VoxelColorPalette"):
					var pal: Resource = ClassDB.instantiate("VoxelColorPalette") as Resource
					if pal != null:
						pal.call("set_color", 0, Color(0, 0, 0, 0))
						pal.call("set_color", 1, Color("#293245"))
						pal.call("set_color", 2, Color("#3a4660"))
						pal.call("set_color", 3, Color("#22d3ee"))
						pal.call("set_color", 4, Color("#a855f7"))
						mesher.set("palette", pal)
						mesher.set("color_mode", 1) # COLOR_RAW / PALETTE
				voxel_terrain_node.set("mesher", mesher)

			if ClassDB.class_exists("VoxelGeneratorFlat"):
				var gen: Resource = ClassDB.instantiate("VoxelGeneratorFlat") as Resource
				if gen != null:
					gen.set("height", -8.0)
					voxel_terrain_node.set("generator", gen)

			voxel_terrain_node.set("material_override", tunnel_mat)
			_voxel_root.add_child(voxel_terrain_node)

			if ClassDB.class_exists("VoxelViewer"):
				var viewer: Node = ClassDB.instantiate("VoxelViewer")
				if viewer is Node3D:
					voxel_viewer_node = viewer as Node3D
					voxel_viewer_node.set("view_distance", 96)
					voxel_viewer_node.position = Vector3(0.0, 4.0, -32.0)
					_voxel_root.add_child(voxel_viewer_node)

			voxel_tunnel_ready = true

	# Also generate curved voxel cavern arches directly via godot_voxel VoxelBuffer + VoxelMesherCubes
	# so scrolling underground crystal tunnels curve seamlessly at 60 FPS with zero chunk pop-in!
	var arch_mesh: Mesh = _build_voxel_arch_mesh()
	for i in range(9):
		var slice := MeshInstance3D.new()
		slice.mesh = arch_mesh
		slice.material_override = tunnel_mat
		slice.position = Vector3(0.0, 0.0, 18.0 - float(i) * 24.0)
		slice.extra_cull_margin = 40.0
		_voxel_root.add_child(slice)
		_voxel_arch_slices.append(slice)

func _build_voxel_arch_mesh() -> Mesh:
	if ClassDB.class_exists("VoxelBuffer") and ClassDB.class_exists("VoxelMesherCubes"):
		var buf: RefCounted = ClassDB.instantiate("VoxelBuffer") as RefCounted
		if buf != null:
			buf.call("create", 22, 13, 8)
			var vt: RefCounted = buf.call("get_voxel_tool") as RefCounted
			if vt != null:
				vt.set("channel", 0) # CHANNEL_TYPE
				# Build rocky cavern pillars on both sides and crystal-studded ceiling arch
				for z in range(1, 7):
					for y in range(1, 12):
						for x in range(1, 21):
							var dx: float = float(x) - 10.5
							var is_wall: bool = absf(dx) >= 7.2
							var is_roof: bool = y >= 9 and (absf(dx) + float(12 - y) * 1.4 > 5.0)
							if is_wall or is_roof:
								var is_crystal: bool = ((x * 7 + y * 13 + z * 5) % 11 == 0)
								vt.call("set_voxel", Vector3i(x, y, z), 3 if is_crystal else (1 if (x + y) % 2 == 0 else 2))
			var mesher: Resource = ClassDB.instantiate("VoxelMesherCubes") as Resource
			if mesher != null:
				if ClassDB.class_exists("VoxelColorPalette"):
					var pal: Resource = ClassDB.instantiate("VoxelColorPalette") as Resource
					if pal != null:
						pal.call("set_color", 1, Color("#2a3448"))
						pal.call("set_color", 2, Color("#3b4a66"))
						pal.call("set_color", 3, Color("#22d3ee"))
						mesher.set("palette", pal)
						mesher.set("color_mode", 1)
				var m: Mesh = mesher.call("build_mesh", buf, []) as Mesh
				if m != null:
					# Shift centered mesh via ArrayMesh? Instead center by scaling/offsetting slice
					var st := SurfaceTool.new()
					st.create_from(m, 0)
					var arr_mesh := ArrayMesh.new()
					# Re-center voxel vertices around X=0, Y=0, Z=0 with 1.15m voxel scale
					var arrays := m.surface_get_arrays(0)
					var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					for vi in range(verts.size()):
						var v: Vector3 = verts[vi]
						verts[vi] = Vector3((v.x - 10.5) * 1.05, (v.y - 1.0) * 1.05, (v.z - 4.0) * 3.0)
					arrays[Mesh.ARRAY_VERTEX] = verts
					arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
					return arr_mesh

	# Fallback archway mesh if VoxelMesherCubes wasn't available
	var box := BoxMesh.new()
	box.size = Vector3(16.0, 2.0, 12.0)
	return box

func _apply_biome_visibility(biome_idx: int) -> void:
	current_biome_index = biome_idx
	current_biome_name = String(GameConfig.BIOMES[biome_idx]["name"])
	if _urban_root != null:
		_urban_root.visible = (biome_idx == 0)
	if _canyon_root != null:
		_canyon_root.visible = (biome_idx == 1)
	if _voxel_root != null:
		_voxel_root.visible = (biome_idx == 2)

func reset_cycle() -> void:
	_cycle_timer = 0.0
	_manual_phase_offset = 0.0
	_apply_biome_visibility(0)
	_update_day_cycle(0.0)

func cycle_phase_manual() -> String:
	_manual_phase_offset += GameConfig.DAY_CYCLE_PERIOD / 3.0
	_update_day_cycle(0.0)
	return current_phase_name

func trigger_shake(duration: float, intensity: float) -> void:
	shake_time = maxf(shake_time, duration)
	shake_intensity = maxf(shake_intensity, intensity)

func update_world(dt: float, speed: float, runner_pos: Vector3, is_jetpack: bool, is_playing: bool, distance: float, is_gameover: bool = false) -> String:
	_elapsed += dt
	curved_world.update(distance, is_playing, _elapsed, is_jetpack)

	# Multi-biome transition every BIOME_DISTANCE meters
	var new_biome: int = int(floor(distance / GameConfig.BIOME_DISTANCE)) % GameConfig.BIOMES.size()
	var biome_changed_name: String = ""
	if new_biome != current_biome_index:
		_apply_biome_visibility(new_biome)
		biome_changed_name = current_biome_name

	# Scroll track corridor segments seamlessly
	if speed > 0.0:
		var dz: float = speed * dt
		var total_track_len: float = float(TRACK_SEGMENTS) * TRACK_SEG_LEN
		for seg in _track_segments:
			seg.position.z += dz
			if seg.position.z > 42.0:
				seg.position.z -= total_track_len

		if _urban_root.visible:
			var total_urban_len: float = float(URBAN_PROP_SLOTS) * URBAN_SLOT_STEP
			for slot in _urban_slots:
				slot.position.z += dz
				if slot.position.z > 32.0:
					slot.position.z -= total_urban_len

		if _canyon_root.visible:
			for child in _canyon_root.get_children():
				if child == terrain3d_node:
					# Loop Terrain3D smoothly within sculpted canyon strip
					child.position.z += dz * 0.45
					if child.position.z > -32.0:
						child.position.z -= 96.0
				elif child is MeshInstance3D:
					child.position.z += dz
					if child.position.z > 34.0:
						child.position.z -= 230.0

		if _voxel_root.visible:
			for sl in _voxel_arch_slices:
				sl.position.z += dz
				if sl.position.z > 34.0:
					sl.position.z -= float(_voxel_arch_slices.size()) * 24.0

	# Day / Sunset / Night cycle
	_update_day_cycle(dt if is_playing else 0.0)

	# Smooth trailing lower-third camera with shake & jetpack elevation
	var target_cam_x: float = runner_pos.x * 0.52
	var target_cam_y: float = (13.6 if is_jetpack else (5.15 + runner_pos.y * 0.56))
	var target_cam_z: float = 11.2 if is_jetpack else (10.6 if is_gameover else 9.4)

	camera.position.x = lerpf(camera.position.x, target_cam_x, 1.0 - exp(-8.5 * dt))
	camera.position.y = lerpf(camera.position.y, target_cam_y, 1.0 - exp(-6.5 * dt))
	camera.position.z = lerpf(camera.position.z, target_cam_z, 1.0 - exp(-6.5 * dt))

	if shake_time > 0.0:
		shake_time = maxf(0.0, shake_time - dt)
		var amp: float = shake_intensity * clampf(shake_time * 2.4, 0.0, 1.0)
		camera.position.x += randf_range(-amp, amp)
		camera.position.y += randf_range(-amp * 0.7, amp * 0.7)

	var look_target := Vector3(runner_pos.x * 0.35, runner_pos.y + (1.5 if is_jetpack else 1.85), -14.0)
	camera.look_at(look_target, Vector3.UP)

	return biome_changed_name

func _update_day_cycle(dt: float) -> void:
	_cycle_timer += dt
	var total_t: float = fposmod(_cycle_timer + _manual_phase_offset, GameConfig.DAY_CYCLE_PERIOD)
	var phases := GameConfig.DAY_PHASES
	var seg_len: float = GameConfig.DAY_CYCLE_PERIOD / float(phases.size())
	var idx_a: int = int(floor(total_t / seg_len)) % phases.size()
	var idx_b: int = (idx_a + 1) % phases.size()
	var local_t: float = fposmod(total_t, seg_len) / seg_len
	# Hold each phase cleanly before smoothly blending in the final 30%
	var blend: float = smoothstep(0.70, 1.0, local_t)

	var a: Dictionary = phases[idx_a]
	var b: Dictionary = phases[idx_b]
	current_phase_name = String(a["name"]) if blend < 0.5 else String(b["name"])

	var sky_top: Color = (a["sky_top"] as Color).lerp(b["sky_top"] as Color, blend)
	var sky_fog: Color = (a["sky_fog"] as Color).lerp(b["sky_fog"] as Color, blend)
	var sun_col: Color = (a["sun_color"] as Color).lerp(b["sun_color"] as Color, blend)
	var sun_en: float = lerpf(float(a["sun_energy"]), float(b["sun_energy"]), blend)
	var amb_col: Color = (a["ambient_color"] as Color).lerp(b["ambient_color"] as Color, blend)
	var amb_en: float = lerpf(float(a["ambient_energy"]), float(b["ambient_energy"]), blend)
	var fog_d: float = lerpf(float(a["fog_density"]), float(b["fog_density"]), blend)
	night_factor = lerpf(float(a["night_factor"]), float(b["night_factor"]), blend)

	# Darken atmosphere subtly inside underground Crystal Voxel Tunnels
	if current_biome_index == 2:
		sky_top = sky_top.lerp(Color("#081426"), 0.72)
		sky_fog = sky_fog.lerp(Color("#0d2238"), 0.72)
		sun_en *= 0.65

	if sky_mat != null:
		sky_mat.sky_top_color = sky_top
		sky_mat.sky_horizon_color = sky_fog
		sky_mat.ground_horizon_color = sky_fog

	if world_env != null and world_env.environment != null:
		world_env.environment.ambient_light_color = amb_col
		world_env.environment.ambient_light_energy = amb_en
		world_env.environment.fog_light_color = sky_fog
		world_env.environment.fog_density = fog_d

	if sun_light != null:
		sun_light.light_color = sun_col
		sun_light.light_energy = sun_en

	var lamp_e: float = 0.25 + night_factor * 2.8
	for lmat in _lamp_glow_mats:
		lmat.set_shader_parameter("emission_energy", lamp_e)

func get_stats() -> Dictionary:
	return {
		"biome": current_biome_name,
		"phase": current_phase_name,
		"terrain3d_ready": terrain3d_ready,
		"terrain3d_regions": terrain3d_region_count,
		"voxel_ready": voxel_tunnel_ready,
	}
