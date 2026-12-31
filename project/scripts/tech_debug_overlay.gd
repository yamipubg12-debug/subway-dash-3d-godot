class_name TechDebugOverlay
extends Node3D

var enabled: bool = false

var _nav_mesh_inst: MeshInstance3D = null
var _nav_imm: ImmediateMesh = null
var _path_mesh_inst: MeshInstance3D = null
var _path_imm: ImmediateMesh = null
var _panel: PanelContainer = null
var _label: Label = null
var _ui_layer: CanvasLayer = null

func _ready() -> void:
	_setup_debug_meshes()
	_setup_hud_panel()
	set_enabled(false)

func _setup_debug_meshes() -> void:
	_nav_imm = ImmediateMesh.new()
	_nav_mesh_inst = MeshInstance3D.new()
	_nav_mesh_inst.name = "RecastNavMeshDebug"
	_nav_mesh_inst.mesh = _nav_imm
	_nav_mesh_inst.extra_cull_margin = 90.0
	_nav_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_nav_mesh_inst.material_override = GameConfig.make_curved_material(
		Color("#22d3ee"), "", Vector2.ONE, 0.2, 0.0, Color("#22d3ee"), 2.4
	)
	add_child(_nav_mesh_inst)

	_path_imm = ImmediateMesh.new()
	_path_mesh_inst = MeshInstance3D.new()
	_path_mesh_inst.name = "DetourCrowdPathsDebug"
	_path_mesh_inst.mesh = _path_imm
	_path_mesh_inst.extra_cull_margin = 90.0
	_path_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_path_mesh_inst.material_override = GameConfig.make_curved_material(
		Color("#4ade80"), "", Vector2.ONE, 0.2, 0.0, Color("#4ade80"), 3.0
	)
	add_child(_path_mesh_inst)

func _setup_hud_panel() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 30
	add_child(_ui_layer)

	_panel = PanelContainer.new()
	_panel.position = Vector2(14, 122)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.07, 0.14, 0.84)
	style.border_color = Color("#38bdf8")
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	_panel.add_theme_stylebox_override("panel", style)
	_ui_layer.add_child(_panel)

	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 13)
	_label.add_theme_color_override("font_color", Color("#e2e8f0"))
	_panel.add_child(_label)

func set_enabled(value: bool) -> void:
	enabled = value
	if _nav_mesh_inst != null:
		_nav_mesh_inst.visible = enabled
	if _path_mesh_inst != null:
		_path_mesh_inst.visible = enabled
	if _panel != null:
		_panel.visible = enabled

func toggle() -> bool:
	set_enabled(not enabled)
	return enabled

func update_overlay(
	vfx_bridge: VfxDebrisBridge,
	ai_bridge: ChaserAiBridge,
	world: BiomeWorld,
	spawner: TrackSpawner,
	fps: float
) -> void:
	if not enabled:
		return

	var vs: Dictionary = vfx_bridge.get_stats()
	var ais: Dictionary = ai_bridge.get_stats()
	var ws: Dictionary = world.get_stats()

	_label.text = (
		"=== 5-TOOL LIVE TELEMETRY (F3) | %.0f FPS ===\n"
		+ "[1] JoltPhysics: %d debris / %d bodies (%.2f ms)\n"
		+ "[2] Terrain3D: %s | %d regions | Biome: %s\n"
		+ "[3] godot_voxel: %s | %d VoxelTool carves\n"
		+ "[4] Effekseer: %d .efkefc | %d inst | %d particles\n"
		+ "[5] Recast/Detour: %d polys | %d crowd agents (%.2f ms)"
	) % [
		fps,
		int(vs["jolt_debris"]),
		int(vs["jolt_bodies"]),
		float(vs["jolt_ms"]),
		"ACTIVE" if bool(ws["terrain3d_ready"]) else "STANDBY",
		int(ws["terrain3d_regions"]),
		String(ws["biome"]),
		"ACTIVE" if bool(ws["voxel_ready"]) else "FALLBACK",
		spawner.get_voxel_carves_total(),
		int(vs["efk_loaded"]),
		int(vs["efk_instances"]),
		int(vs["vfx_total"]),
		int(ais["polys"]),
		int(ais["agents"]),
		float(ais["build_ms"]),
	]

	# Draw real Recast navmesh edges and DetourCrowd paths in 3D space
	_nav_imm.clear_surfaces()
	_path_imm.clear_surfaces()
	if ai_bridge.recast_crowd == null:
		return

	var edges: PackedVector3Array = ai_bridge.recast_crowd.call("get_navmesh_debug_edges")
	if edges.size() >= 2:
		_nav_imm.surface_begin(Mesh.PRIMITIVE_LINES)
		for i in range(0, edges.size() - 1, 2):
			_nav_imm.surface_add_vertex(edges[i])
			_nav_imm.surface_add_vertex(edges[i + 1])
		_nav_imm.surface_end()

	var agent_count: int = int(ais["agents"])
	var has_path_lines := false
	for a in range(agent_count):
		var pts: PackedVector3Array = ai_bridge.recast_crowd.call("get_agent_corridor_points", a)
		if pts.size() >= 2:
			if not has_path_lines:
				_path_imm.surface_begin(Mesh.PRIMITIVE_LINES)
				has_path_lines = true
			for j in range(pts.size() - 1):
				_path_imm.surface_add_vertex(pts[j])
				_path_imm.surface_add_vertex(pts[j + 1])
	if has_path_lines:
		_path_imm.surface_end()
