class_name GameConfig
extends RefCounted

const LANE_WIDTH: float = 3.2
const LANES: Array[float] = [-3.2, 0.0, 3.2]

const PHYSICS: Dictionary = {
	"base_speed": 24.0,
	"max_speed": 56.0,
	"accel_per_second": 0.34,
	"lane_omega": 17.5,
	"jump_velocity": 17.8,
	"super_jump_velocity": 25.2,
	"gravity": -49.0,
	"fast_drop_velocity": -36.0,
	"roll_duration": 0.62,
	"jetpack_height": 9.2,
	"train_height": 3.35,
	"train_width": 2.65,
	"train_length": 14.5,
	"ramp_length": 7.4,
	"stumble_window": 5.5,
	"hoverboard_duration": 22.0,
}

const CHARACTERS: Array[Dictionary] = [
	{
		"id": "jake",
		"name": "Jake",
		"tagline": "Street graffiti legend",
		"price": 0,
		"glb": "res://assets/models/jake.glb",
		"yaw_offset": PI,
		"colors": {
			"hoodie": Color("#2396e8"),
			"pants": Color("#3b628c"),
			"shoes": Color("#f4be2a"),
			"hat": Color("#dd3d32"),
			"skin": Color("#f6c39d"),
			"accent": Color("#ffffff"),
		},
		"hat_type": "cap",
	},
	{
		"id": "tricky",
		"name": "Tricky",
		"tagline": "Fast thinker, sharper turns",
		"price": 450,
		"glb": "",
		"yaw_offset": 0.0,
		"colors": {
			"hoodie": Color("#f7fafc"),
			"pants": Color("#0d9488"),
			"shoes": Color("#f97316"),
			"hat": Color("#e11d48"),
			"skin": Color("#f6cba8"),
			"accent": Color("#fbbf24"),
		},
		"hat_type": "beanie",
	},
	{
		"id": "fresh",
		"name": "Fresh",
		"tagline": "Beats & high-top style",
		"price": 1100,
		"glb": "",
		"yaw_offset": 0.0,
		"colors": {
			"hoodie": Color("#ff5733"),
			"pants": Color("#2d3748"),
			"shoes": Color("#10b981"),
			"hat": Color("#1a202c"),
			"skin": Color("#8d5524"),
			"accent": Color("#fde047"),
		},
		"hat_type": "hightop",
	},
	{
		"id": "yutani",
		"name": "Yutani",
		"tagline": "Tech-obsessed night runner",
		"price": 2200,
		"glb": "res://assets/models/runner_bot.glb",
		"yaw_offset": PI,
		"colors": {
			"hoodie": Color("#16a34a"),
			"pants": Color("#14532d"),
			"shoes": Color("#bef264"),
			"hat": Color("#22c55e"),
			"skin": Color("#f3c6a5"),
			"accent": Color("#38bdf8"),
		},
		"hat_type": "visor",
	},
	{
		"id": "king",
		"name": "King",
		"tagline": "Royalty of the rails",
		"price": 4000,
		"glb": "",
		"yaw_offset": 0.0,
		"colors": {
			"hoodie": Color("#b91c1c"),
			"pants": Color("#1f2937"),
			"shoes": Color("#fbbf24"),
			"hat": Color("#fbbf24"),
			"skin": Color("#c68642"),
			"accent": Color("#fef08a"),
		},
		"hat_type": "crown",
	},
]

const HOVERBOARDS: Array[Dictionary] = [
	{
		"id": "classic",
		"name": "Street Classic",
		"tagline": "Reliable crash shield",
		"price": 0,
		"primary": Color("#ffca28"),
		"secondary": Color("#ef4444"),
		"glow": Color("#fbbf24"),
		"perk": "none",
	},
	{
		"id": "bouncer",
		"name": "Sky Bouncer",
		"tagline": "+18% jump boost while riding",
		"price": 750,
		"primary": Color("#10b981"),
		"secondary": Color("#06b6d4"),
		"glow": Color("#34d399"),
		"perk": "jump",
	},
	{
		"id": "starlight",
		"name": "Sunset Comet",
		"tagline": "Extended board shield (+6s)",
		"price": 1600,
		"primary": Color("#f97316"),
		"secondary": Color("#fde047"),
		"glow": Color("#fb923c"),
		"perk": "duration",
	},
	{
		"id": "daredevil",
		"name": "Turbo Ace",
		"tagline": "+1x Score Bonus while riding",
		"price": 3200,
		"primary": Color("#ef4444"),
		"secondary": Color("#f8fafc"),
		"glow": Color("#f87171"),
		"perk": "score",
	},
]

const UPGRADE_DEFS: Array[Dictionary] = [
	{
		"id": "jetpack",
		"name": "Jetpack",
		"tagline": "Fly high & collect sky coin trails",
		"color": Color("#ff5733"),
		"base_duration": 8.0,
		"step_seconds": 2.2,
		"max_level": 5,
		"costs": [300, 650, 1200, 2000, 3200],
	},
	{
		"id": "magnet",
		"name": "Coin Magnet",
		"tagline": "Pulls coins from all 3 lanes",
		"color": Color("#ef4444"),
		"base_duration": 10.0,
		"step_seconds": 2.5,
		"max_level": 5,
		"costs": [250, 550, 1000, 1800, 2800],
	},
	{
		"id": "sneakers",
		"name": "Super Sneakers",
		"tagline": "Leap onto train roofs & smash voxels",
		"color": Color("#10b981"),
		"base_duration": 10.0,
		"step_seconds": 2.5,
		"max_level": 5,
		"costs": [250, 550, 1000, 1800, 2800],
	},
	{
		"id": "multiplier",
		"name": "2x Multiplier",
		"tagline": "Doubles every point earned",
		"color": Color("#f59e0b"),
		"base_duration": 10.0,
		"step_seconds": 2.5,
		"max_level": 5,
		"costs": [300, 650, 1200, 2000, 3200],
	},
]

const HOVERBOARD_PACK_AMOUNT: int = 3
const HOVERBOARD_PACK_PRICE: int = 150

const POWERUP_META: Dictionary = {
	"jetpack": {"label": "JETPACK", "color": Color("#ff6b35")},
	"magnet": {"label": "MAGNET", "color": Color("#ef4444")},
	"sneakers": {"label": "SNEAKERS", "color": Color("#10b981")},
	"multiplier": {"label": "2X SCORE", "color": Color("#fbbf24")},
	"hoverboard": {"label": "HOVERBOARD", "color": Color("#38bdf8")},
}

const DAY_CYCLE_PERIOD: float = 75.0
const DAY_PHASES: Array[Dictionary] = [
	{
		"name": "DAY",
		"sky_top": Color("#1884e6"),
		"sky_fog": Color("#aedcff"),
		"sun_color": Color("#fff1d0"),
		"sun_energy": 2.15,
		"ambient_color": Color("#86c8ef"),
		"ambient_energy": 0.62,
		"fog_density": 0.0055,
		"night_factor": 0.0,
	},
	{
		"name": "SUNSET",
		"sky_top": Color("#ea6a34"),
		"sky_fog": Color("#ffa65c"),
		"sun_color": Color("#ff9442"),
		"sun_energy": 1.85,
		"ambient_color": Color("#f49664"),
		"ambient_energy": 0.56,
		"fog_density": 0.0068,
		"night_factor": 0.45,
	},
	{
		"name": "NIGHT",
		"sky_top": Color("#0b1730"),
		"sky_fog": Color("#16294b"),
		"sun_color": Color("#8bb4ff"),
		"sun_energy": 0.92,
		"ambient_color": Color("#3b5e96"),
		"ambient_energy": 0.44,
		"fog_density": 0.0078,
		"night_factor": 1.0,
	},
]

const BIOME_DISTANCE: float = 360.0
const BIOMES: Array[Dictionary] = [
	{
		"id": "urban",
		"name": "URBAN GRAFFITI YARDS",
		"accent": Color("#38bdf8"),
	},
	{
		"id": "canyon",
		"name": "TERRAIN3D CANYON PASS",
		"accent": Color("#f59e0b"),
	},
	{
		"id": "voxel",
		"name": "CRYSTAL VOXEL TUNNELS",
		"accent": Color("#22d3ee"),
	},
]

static var _curved_std_shader: Shader = null
static var _curved_ao_shader: Shader = null
static var _tex_cache: Dictionary = {}

static func get_character_def(char_id: String) -> Dictionary:
	for c in CHARACTERS:
		if c["id"] == char_id:
			return c
	return CHARACTERS[0]

static func get_board_def(board_id: String) -> Dictionary:
	for b in HOVERBOARDS:
		if b["id"] == board_id:
			return b
	return HOVERBOARDS[0]

static func get_upgrade_def(upg_id: String) -> Dictionary:
	for u in UPGRADE_DEFS:
		if u["id"] == upg_id:
			return u
	return UPGRADE_DEFS[0]

static func load_tex(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if _tex_cache.has(path):
		return _tex_cache[path]
	var tex: Texture2D = load(path) as Texture2D
	_tex_cache[path] = tex
	return tex

static func make_curved_material(
	albedo: Color = Color.WHITE,
	tex_path: String = "",
	uv_scale: Vector2 = Vector2.ONE,
	roughness: float = 0.72,
	metallic: float = 0.08,
	emission: Color = Color.BLACK,
	emission_energy: float = 0.0,
	use_instance_color: bool = false
) -> ShaderMaterial:
	if _curved_std_shader == null:
		_curved_std_shader = load("res://shaders/curved_standard.gdshader") as Shader
	var mat := ShaderMaterial.new()
	mat.shader = _curved_std_shader
	mat.set_shader_parameter("albedo_color", albedo)
	var tex := load_tex(tex_path)
	if tex != null:
		mat.set_shader_parameter("albedo_texture", tex)
		mat.set_shader_parameter("use_albedo_texture", true)
	else:
		mat.set_shader_parameter("use_albedo_texture", false)
	mat.set_shader_parameter("uv_scale", uv_scale)
	mat.set_shader_parameter("roughness_val", roughness)
	mat.set_shader_parameter("metallic_val", metallic)
	mat.set_shader_parameter("emission_color", emission)
	mat.set_shader_parameter("emission_energy", emission_energy)
	mat.set_shader_parameter("use_instance_color", use_instance_color)
	return mat

static func make_ao_material(alpha: float = 0.42, tint: Color = Color.BLACK, radial: bool = true) -> ShaderMaterial:
	if _curved_ao_shader == null:
		_curved_ao_shader = load("res://shaders/curved_translucent.gdshader") as Shader
	var mat := ShaderMaterial.new()
	mat.shader = _curved_ao_shader
	mat.set_shader_parameter("tint_color", Color(tint.r, tint.g, tint.b, alpha))
	mat.set_shader_parameter("radial_soft_shadow", radial)
	return mat

static func apply_curved_world_to_glb(root: Node) -> void:
	if root == null:
		return
	if _curved_std_shader == null:
		_curved_std_shader = load("res://shaders/curved_standard.gdshader") as Shader
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			mi.extra_cull_margin = 16.0
			var mesh := mi.mesh
			if mesh != null:
				for s in range(mesh.get_surface_count()):
					var src_mat := mi.get_active_material(s)
					if src_mat is StandardMaterial3D:
						var sm := src_mat as StandardMaterial3D
						var cm := ShaderMaterial.new()
						cm.shader = _curved_std_shader
						cm.set_shader_parameter("albedo_color", sm.albedo_color)
						if sm.albedo_texture != null:
							cm.set_shader_parameter("albedo_texture", sm.albedo_texture)
							cm.set_shader_parameter("use_albedo_texture", true)
						else:
							cm.set_shader_parameter("use_albedo_texture", false)
						cm.set_shader_parameter("roughness_val", sm.roughness)
						cm.set_shader_parameter("metallic_val", sm.metallic)
						if sm.emission_enabled:
							cm.set_shader_parameter("emission_color", sm.emission)
							cm.set_shader_parameter("emission_energy", sm.emission_energy_multiplier)
						mi.set_surface_override_material(s, cm)
		for child in cur.get_children():
			stack.append(child)
