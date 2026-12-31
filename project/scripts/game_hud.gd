class_name GameHud
extends CanvasLayer

signal play_pressed
signal pause_pressed
signal resume_pressed
signal restart_pressed
signal menu_pressed
signal hoverboard_pressed
signal mute_toggled
signal time_cycle_pressed
signal tech_debug_toggled
signal shop_changed

var save_mgr: SaveManager = null
var _shop_open: bool = false
var _shop_tab: String = "characters"

# Root containers
var _flash_rect: ColorRect = null
var _flash_alpha: float = 0.0
var _toast_label: Label = null
var _toast_timer: float = 0.0
var _countdown_label: Label = null

# Playing HUD
var _hud_root: Control = null
var _score_label: Label = null
var _mult_label: Label = null
var _coin_label: Label = null
var _phase_btn: Button = null
var _biome_label: Label = null
var _mute_btn: Button = null
var _board_btn: Button = null
var _powerup_box: VBoxContainer = null
var _powerup_bars: Dictionary = {}

# Menu Overlay
var _menu_root: Control = null
var _menu_best_label: Label = null
var _menu_coins_label: Label = null

# Pause Overlay
var _pause_root: Control = null
var _pause_stats_label: Label = null

# Game Over Overlay
var _gameover_root: Control = null
var _go_reason_label: Label = null
var _go_stats_label: Label = null
var _go_best_badge: Label = null

# Shop Overlay
var _shop_root: Control = null
var _shop_coins_label: Label = null
var _shop_list: VBoxContainer = null

func setup(save: SaveManager) -> void:
	save_mgr = save
	layer = 10
	_build_ui()
	show_menu()

func _styled_box(bg: Color, border: Color = Color(1, 1, 1, 0.16), radius: int = 12, pad: int = 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(2)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s

func _make_button(text: String, bg: Color, min_size: Vector2 = Vector2(120, 46), font_sz: int = 18) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.add_theme_font_size_override("font_size", font_sz)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", _styled_box(bg, bg.lightened(0.25), 12, 10))
	b.add_theme_stylebox_override("hover", _styled_box(bg.lightened(0.12), Color.WHITE, 12, 10))
	b.add_theme_stylebox_override("pressed", _styled_box(bg.darkened(0.14), Color.WHITE, 12, 10))
	b.focus_mode = Control.FOCUS_NONE
	return b

func _build_ui() -> void:
	# Screen Flash overlay
	_flash_rect = ColorRect.new()
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_rect.color = Color(1, 0.2, 0.2, 0.0)
	add_child(_flash_rect)

	_build_playing_hud()
	_build_menu_overlay()
	_build_pause_overlay()
	_build_gameover_overlay()
	_build_shop_overlay()

	# Toast banner
	_toast_label = Label.new()
	_toast_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_label.position = Vector2(-220, 86)
	_toast_label.custom_minimum_size = Vector2(440, 44)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 22)
	_toast_label.add_theme_color_override("font_color", Color("#fef08a"))
	_toast_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast_label.add_theme_constant_override("outline_size", 6)
	_toast_label.visible = false
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast_label)

	# Countdown big digit
	_countdown_label = Label.new()
	_countdown_label.set_anchors_preset(Control.PRESET_CENTER)
	_countdown_label.position = Vector2(-80, -60)
	_countdown_label.custom_minimum_size = Vector2(160, 120)
	_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_countdown_label.add_theme_font_size_override("font_size", 76)
	_countdown_label.add_theme_color_override("font_color", Color("#fde047"))
	_countdown_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_countdown_label.add_theme_constant_override("outline_size", 10)
	_countdown_label.visible = false
	_countdown_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_countdown_label)

func _build_playing_hud() -> void:
	_hud_root = Control.new()
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud_root)

	# Top-left controls (Pause, Audio, Time, Tech F3)
	var top_left := HBoxContainer.new()
	top_left.position = Vector2(14, 14)
	top_left.add_theme_constant_override("separation", 8)
	_hud_root.add_child(top_left)

	var pause_btn := _make_button("||", Color("#1e293b"), Vector2(52, 46), 18)
	pause_btn.pressed.connect(func(): pause_pressed.emit())
	top_left.add_child(pause_btn)

	_mute_btn = _make_button("SFX", Color("#0f766e"), Vector2(64, 46), 14)
	_mute_btn.pressed.connect(func(): mute_toggled.emit())
	top_left.add_child(_mute_btn)

	_phase_btn = _make_button("DAY", Color("#2563eb"), Vector2(88, 46), 14)
	_phase_btn.pressed.connect(func(): time_cycle_pressed.emit())
	top_left.add_child(_phase_btn)

	var tech_btn := _make_button("F3", Color("#334155"), Vector2(56, 46), 14)
	tech_btn.pressed.connect(func(): tech_debug_toggled.emit())
	top_left.add_child(tech_btn)

	_biome_label = Label.new()
	_biome_label.position = Vector2(16, 68)
	_biome_label.add_theme_font_size_override("font_size", 14)
	_biome_label.add_theme_color_override("font_color", Color("#bae6fd"))
	_biome_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_biome_label.add_theme_constant_override("outline_size", 4)
	_biome_label.text = "URBAN GRAFFITI YARDS"
	_hud_root.add_child(_biome_label)

	# Top-right score & coins panel
	var top_right := PanelContainer.new()
	top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_right.offset_left = -224
	top_right.offset_top = 14
	top_right.offset_right = -14
	top_right.offset_bottom = 114
	top_right.add_theme_stylebox_override("panel", _styled_box(Color(0.06, 0.1, 0.2, 0.78), Color("#fbbf24"), 14, 10))
	_hud_root.add_child(top_right)

	var score_vbox := VBoxContainer.new()
	top_right.add_child(score_vbox)

	var top_row := HBoxContainer.new()
	score_vbox.add_child(top_row)
	_mult_label = Label.new()
	_mult_label.text = "x1"
	_mult_label.add_theme_font_size_override("font_size", 18)
	_mult_label.add_theme_color_override("font_color", Color("#38bdf8"))
	top_row.add_child(_mult_label)

	_score_label = Label.new()
	_score_label.text = "000000"
	_score_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_score_label.add_theme_font_size_override("font_size", 28)
	_score_label.add_theme_color_override("font_color", Color.WHITE)
	top_row.add_child(_score_label)

	_coin_label = Label.new()
	_coin_label.text = "COINS: 0"
	_coin_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_coin_label.add_theme_font_size_override("font_size", 18)
	_coin_label.add_theme_color_override("font_color", Color("#fde047"))
	score_vbox.add_child(_coin_label)

	# Bottom-left Hoverboard quick trigger (ideal for Android thumb tap!)
	_board_btn = _make_button("BOARD (3)", Color("#0284c7"), Vector2(156, 56), 17)
	_board_btn.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_board_btn.offset_left = 18
	_board_btn.offset_top = -78
	_board_btn.offset_right = 184
	_board_btn.offset_bottom = -18
	_board_btn.pressed.connect(func(): hoverboard_pressed.emit())
	_hud_root.add_child(_board_btn)

	# Bottom-right active power-up timers
	_powerup_box = VBoxContainer.new()
	_powerup_box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_powerup_box.offset_left = -210
	_powerup_box.offset_top = -220
	_powerup_box.offset_right = -16
	_powerup_box.offset_bottom = -18
	_powerup_box.alignment = BoxContainer.ALIGNMENT_END
	_powerup_box.add_theme_constant_override("separation", 6)
	_hud_root.add_child(_powerup_box)

	for pk in GameConfig.POWERUP_META.keys():
		var meta: Dictionary = GameConfig.POWERUP_META[pk]
		var holder := PanelContainer.new()
		holder.add_theme_stylebox_override("panel", _styled_box(Color(0.05, 0.08, 0.16, 0.8), meta["color"], 8, 6))
		holder.visible = false
		var vb := VBoxContainer.new()
		holder.add_child(vb)
		var lbl := Label.new()
		lbl.text = String(meta["label"])
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", meta["color"])
		vb.add_child(lbl)
		var pb := ProgressBar.new()
		pb.custom_minimum_size = Vector2(170, 12)
		pb.max_value = 1.0
		pb.value = 1.0
		pb.show_percentage = false
		vb.add_child(pb)
		_powerup_box.add_child(holder)
		_powerup_bars[pk] = {"holder": holder, "bar": pb}

func _build_menu_overlay() -> void:
	_menu_root = Control.new()
	_menu_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_menu_root)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_root.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(360, 0)
	card.add_theme_stylebox_override("panel", _styled_box(Color(0.05, 0.09, 0.19, 0.88), Color("#38bdf8"), 20, 22))
	center.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	card.add_child(vb)

	var title := Label.new()
	title.text = "SUBWAY DASH 3D"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color("#fde047"))
	vb.add_child(title)

	var badge := Label.new()
	badge.text = "Godot 4.6 | Jolt | Terrain3D | Voxel | Effekseer | Recast"
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	badge.add_theme_font_size_override("font_size", 13)
	badge.add_theme_color_override("font_color", Color("#7dd3fc"))
	vb.add_child(badge)

	var stats_row := HBoxContainer.new()
	stats_row.alignment = BoxContainer.ALIGNMENT_CENTER
	stats_row.add_theme_constant_override("separation", 18)
	vb.add_child(stats_row)

	_menu_best_label = Label.new()
	_menu_best_label.add_theme_font_size_override("font_size", 17)
	_menu_best_label.add_theme_color_override("font_color", Color.WHITE)
	stats_row.add_child(_menu_best_label)

	_menu_coins_label = Label.new()
	_menu_coins_label.add_theme_font_size_override("font_size", 17)
	_menu_coins_label.add_theme_color_override("font_color", Color("#fde047"))
	stats_row.add_child(_menu_coins_label)

	var play_btn := _make_button("PLAY RUN", Color("#16a34a"), Vector2(280, 58), 24)
	play_btn.pressed.connect(func(): play_pressed.emit())
	vb.add_child(play_btn)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 10)
	vb.add_child(btn_row)

	var shop_btn := _make_button("SHOP", Color("#ea580c"), Vector2(135, 48), 18)
	shop_btn.pressed.connect(func(): open_shop())
	btn_row.add_child(shop_btn)

	var tech_btn := _make_button("F3 TECH", Color("#334155"), Vector2(135, 48), 16)
	tech_btn.pressed.connect(func(): tech_debug_toggled.emit())
	btn_row.add_child(tech_btn)

	var hint := Label.new()
	hint.text = "Swipe / WASD+Arrows to move, jump & roll\nDouble-Tap / Space = Hoverboard | Roll/Board smashes Voxel Walls!"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color("#cbd5e1"))
	vb.add_child(hint)

func _build_pause_overlay() -> void:
	_pause_root = Control.new()
	_pause_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_root.visible = false
	add_child(_pause_root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.04, 0.1, 0.55)
	_pause_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_root.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(320, 0)
	card.add_theme_stylebox_override("panel", _styled_box(Color(0.06, 0.1, 0.22, 0.94), Color("#38bdf8"), 18, 22))
	center.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	card.add_child(vb)

	var title := Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color("#fde047"))
	vb.add_child(title)

	_pause_stats_label = Label.new()
	_pause_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_stats_label.add_theme_font_size_override("font_size", 17)
	vb.add_child(_pause_stats_label)

	var resume_btn := _make_button("RESUME", Color("#16a34a"), Vector2(240, 50), 20)
	resume_btn.pressed.connect(func(): resume_pressed.emit())
	vb.add_child(resume_btn)

	var restart_btn := _make_button("RESTART", Color("#2563eb"), Vector2(240, 46), 18)
	restart_btn.pressed.connect(func(): restart_pressed.emit())
	vb.add_child(restart_btn)

	var menu_btn := _make_button("MAIN MENU", Color("#475569"), Vector2(240, 46), 18)
	menu_btn.pressed.connect(func(): menu_pressed.emit())
	vb.add_child(menu_btn)

func _build_gameover_overlay() -> void:
	_gameover_root = Control.new()
	_gameover_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gameover_root.visible = false
	add_child(_gameover_root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.08, 0.02, 0.04, 0.56)
	_gameover_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gameover_root.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(340, 0)
	card.add_theme_stylebox_override("panel", _styled_box(Color(0.08, 0.08, 0.16, 0.94), Color("#ef4444"), 18, 22))
	center.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	card.add_child(vb)

	var title := Label.new()
	title.text = "CAUGHT!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", Color("#f87171"))
	vb.add_child(title)

	_go_best_badge = Label.new()
	_go_best_badge.text = "NEW HIGH SCORE!"
	_go_best_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_go_best_badge.add_theme_font_size_override("font_size", 18)
	_go_best_badge.add_theme_color_override("font_color", Color("#fde047"))
	_go_best_badge.visible = false
	vb.add_child(_go_best_badge)

	_go_reason_label = Label.new()
	_go_reason_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_go_reason_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_go_reason_label.add_theme_font_size_override("font_size", 15)
	_go_reason_label.add_theme_color_override("font_color", Color("#cbd5e1"))
	vb.add_child(_go_reason_label)

	_go_stats_label = Label.new()
	_go_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_go_stats_label.add_theme_font_size_override("font_size", 18)
	vb.add_child(_go_stats_label)

	var again_btn := _make_button("RUN AGAIN", Color("#16a34a"), Vector2(260, 54), 22)
	again_btn.pressed.connect(func(): play_pressed.emit())
	vb.add_child(again_btn)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	vb.add_child(row)

	var shop_btn := _make_button("SHOP", Color("#ea580c"), Vector2(125, 46), 17)
	shop_btn.pressed.connect(func(): open_shop())
	row.add_child(shop_btn)

	var menu_btn := _make_button("MENU", Color("#475569"), Vector2(125, 46), 17)
	menu_btn.pressed.connect(func(): menu_pressed.emit())
	row.add_child(menu_btn)

func _build_shop_overlay() -> void:
	_shop_root = Control.new()
	_shop_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shop_root.visible = false
	add_child(_shop_root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.04, 0.1, 0.72)
	_shop_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shop_root.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(370, 500)
	card.add_theme_stylebox_override("panel", _styled_box(Color(0.06, 0.09, 0.18, 0.96), Color("#f59e0b"), 18, 16))
	center.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	card.add_child(vb)

	var header := HBoxContainer.new()
	vb.add_child(header)

	var title := Label.new()
	title.text = "SUBWAY SHOP"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color("#fde047"))
	header.add_child(title)

	_shop_coins_label = Label.new()
	_shop_coins_label.add_theme_font_size_override("font_size", 18)
	_shop_coins_label.add_theme_color_override("font_color", Color("#fde047"))
	header.add_child(_shop_coins_label)

	var close_btn := _make_button("X", Color("#dc2626"), Vector2(44, 38), 16)
	close_btn.pressed.connect(func(): close_shop())
	header.add_child(close_btn)

	# Shop Tabs
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	vb.add_child(tabs)

	var t_chars := _make_button("RUNNERS", Color("#2563eb"), Vector2(106, 38), 14)
	t_chars.pressed.connect(func(): _switch_shop_tab("characters"))
	tabs.add_child(t_chars)

	var t_boards := _make_button("BOARDS", Color("#0891b2"), Vector2(106, 38), 14)
	t_boards.pressed.connect(func(): _switch_shop_tab("boards"))
	tabs.add_child(t_boards)

	var t_upg := _make_button("UPGRADES", Color("#059669"), Vector2(106, 38), 14)
	t_upg.pressed.connect(func(): _switch_shop_tab("upgrades"))
	tabs.add_child(t_upg)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(scroll)

	_shop_list = VBoxContainer.new()
	_shop_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shop_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_shop_list)

func _switch_shop_tab(tab: String) -> void:
	_shop_tab = tab
	_refresh_shop()

func is_shop_open() -> bool:
	return _shop_open

func open_shop() -> void:
	_shop_open = true
	_shop_root.visible = true
	_refresh_shop()

func close_shop() -> void:
	_shop_open = false
	_shop_root.visible = false
	_refresh_menu_stats()

func _refresh_shop() -> void:
	if save_mgr == null:
		return
	_shop_coins_label.text = "%d COINS  " % int(save_mgr.data["coins"])
	for c in _shop_list.get_children():
		c.queue_free()

	if _shop_tab == "characters":
		for ch in GameConfig.CHARACTERS:
			var cid: String = String(ch["id"])
			var owned: bool = save_mgr.is_character_owned(cid)
			var equipped: bool = String(save_mgr.data["equipped_character"]) == cid
			var btn_txt: String = "EQUIPPED" if equipped else ("EQUIP" if owned else ("%d C" % int(ch["price"])))
			var btn_col: Color = Color("#16a34a") if equipped else (Color("#2563eb") if owned else Color("#d97706"))
			_add_shop_row(String(ch["name"]), String(ch["tagline"]), btn_txt, btn_col, func():
				var res := save_mgr.buy_or_equip_character(cid)
				if res == "insufficient":
					show_toast("NEED MORE COINS!")
				else:
					shop_changed.emit()
					_refresh_shop()
			)
	elif _shop_tab == "boards":
		_add_shop_row(
			"Hoverboard x%d Pack" % GameConfig.HOVERBOARD_PACK_AMOUNT,
			"Owned: %d boards" % int(save_mgr.data["hoverboard_count"]),
			"%d C" % GameConfig.HOVERBOARD_PACK_PRICE,
			Color("#0284c7"),
			func():
				if save_mgr.buy_hoverboard_pack():
					show_toast("+%d HOVERBOARDS!" % GameConfig.HOVERBOARD_PACK_AMOUNT)
					shop_changed.emit()
					_refresh_shop()
				else:
					show_toast("NEED MORE COINS!")
		)
		for bd in GameConfig.HOVERBOARDS:
			var bid: String = String(bd["id"])
			var owned: bool = save_mgr.is_board_owned(bid)
			var equipped: bool = String(save_mgr.data["equipped_board"]) == bid
			var btn_txt: String = "EQUIPPED" if equipped else ("EQUIP" if owned else ("%d C" % int(bd["price"])))
			var btn_col: Color = Color("#16a34a") if equipped else (Color("#0891b2") if owned else Color("#d97706"))
			_add_shop_row(String(bd["name"]), String(bd["tagline"]), btn_txt, btn_col, func():
				var res := save_mgr.buy_or_equip_board(bid)
				if res == "insufficient":
					show_toast("NEED MORE COINS!")
				else:
					shop_changed.emit()
					_refresh_shop()
			)
	else:
		for upg in GameConfig.UPGRADE_DEFS:
			var uid: String = String(upg["id"])
			var lvl: int = save_mgr.get_upgrade_level(uid)
			var max_l: int = int(upg["max_level"])
			var btn_txt: String = "MAX" if lvl >= max_l else ("%d C" % int((upg["costs"] as Array)[lvl]))
			var btn_col: Color = Color("#475569") if lvl >= max_l else Color("#059669")
			_add_shop_row(
				"%s (Lv.%d/%d)" % [String(upg["name"]), lvl, max_l],
				String(upg["tagline"]),
				btn_txt,
				btn_col,
				func():
					var res := save_mgr.buy_upgrade(uid)
					if res == "insufficient":
						show_toast("NEED MORE COINS!")
					elif res == "upgraded":
						show_toast("%s UPGRADED!" % String(upg["name"]).to_upper())
						shop_changed.emit()
						_refresh_shop()
			)

func _add_shop_row(title: String, subtitle: String, btn_text: String, btn_color: Color, callback: Callable) -> void:
	var row_panel := PanelContainer.new()
	row_panel.add_theme_stylebox_override("panel", _styled_box(Color(0.11, 0.16, 0.28, 0.92), Color(1, 1, 1, 0.12), 10, 10))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	row_panel.add_child(hb)

	var text_vb := VBoxContainer.new()
	text_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(text_vb)

	var tl := Label.new()
	tl.text = title
	tl.add_theme_font_size_override("font_size", 16)
	tl.add_theme_color_override("font_color", Color.WHITE)
	text_vb.add_child(tl)

	var sl := Label.new()
	sl.text = subtitle
	sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sl.add_theme_font_size_override("font_size", 12)
	sl.add_theme_color_override("font_color", Color("#94a3b8"))
	text_vb.add_child(sl)

	var btn := _make_button(btn_text, btn_color, Vector2(96, 40), 14)
	btn.pressed.connect(callback)
	hb.add_child(btn)

	_shop_list.add_child(row_panel)

func _refresh_menu_stats() -> void:
	if save_mgr == null:
		return
	_menu_best_label.text = "BEST: %d" % int(save_mgr.data["high_score"])
	_menu_coins_label.text = "COINS: %d" % int(save_mgr.data["coins"])

func show_menu() -> void:
	_refresh_menu_stats()
	_menu_root.visible = true
	_hud_root.visible = false
	_pause_root.visible = false
	_gameover_root.visible = false
	_countdown_label.visible = false

func show_playing(board_count: int) -> void:
	_menu_root.visible = false
	_hud_root.visible = true
	_pause_root.visible = false
	_gameover_root.visible = false
	_countdown_label.visible = false
	close_shop()
	update_hoverboard_button(board_count, false)

func show_pause(score: int, run_coins: int) -> void:
	_pause_stats_label.text = "Score: %d  |  Coins: %d" % [score, run_coins]
	_pause_root.visible = true

func hide_pause() -> void:
	_pause_root.visible = false

func show_countdown(digit: int) -> void:
	_countdown_label.text = str(digit) if digit > 0 else "GO!"
	_countdown_label.visible = true

func hide_countdown() -> void:
	_countdown_label.visible = false

func show_gameover(payload: Dictionary) -> void:
	_hud_root.visible = false
	_pause_root.visible = false
	_go_best_badge.visible = bool(payload.get("is_new_best", false))
	_go_reason_label.text = String(payload.get("reason", ""))
	_go_stats_label.text = "Score: %d  |  Best: %d\nRun Coins: +%d  |  Bank: %d\nVoxels Smashed: %d" % [
		int(payload.get("score", 0)),
		int(payload.get("best", 0)),
		int(payload.get("run_coins", 0)),
		int(payload.get("bank_coins", 0)),
		int(payload.get("voxels_smashed", 0)),
	]
	_gameover_root.visible = true

func update_hud(info: Dictionary) -> void:
	_score_label.text = "%06d" % int(info.get("score", 0))
	_mult_label.text = "x%d" % int(info.get("mult", 1))
	_coin_label.text = "COINS: %d" % int(info.get("coins", 0))
	_phase_btn.text = String(info.get("phase", "DAY"))
	_biome_label.text = String(info.get("biome", "URBAN GRAFFITI YARDS"))

	var pups: Dictionary = info.get("powerups", {})
	var pmax: Dictionary = info.get("powerup_max", {})
	for pk in _powerup_bars.keys():
		var rem: float = float(pups.get(pk, 0.0))
		var entry: Dictionary = _powerup_bars[pk]
		var holder: Control = entry["holder"]
		var bar: ProgressBar = entry["bar"]
		holder.visible = rem > 0.01
		if holder.visible:
			bar.value = clampf(rem / maxf(0.1, float(pmax.get(pk, 1.0))), 0.0, 1.0)

func update_hoverboard_button(count: int, active: bool) -> void:
	_board_btn.text = "SHIELD ON" if active else ("BOARD (%d)" % count)

func update_mute_button(is_muted: bool) -> void:
	_mute_btn.text = "MUTE" if is_muted else "SFX"

func show_toast(msg: String) -> void:
	_toast_label.text = msg
	_toast_label.visible = true
	_toast_timer = 1.9

func flash_screen(kind: String) -> void:
	if kind == "hit":
		_flash_rect.color = Color(0.95, 0.18, 0.18, 0.42)
	elif kind == "smash":
		_flash_rect.color = Color(0.14, 0.85, 0.96, 0.34)
	else:
		_flash_rect.color = Color(1.0, 0.82, 0.16, 0.36)
	_flash_alpha = _flash_rect.color.a

func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_timer <= 0.0:
			_toast_label.visible = false
	if _flash_alpha > 0.0:
		_flash_alpha = maxf(0.0, _flash_alpha - delta * 1.45)
		_flash_rect.color.a = _flash_alpha
