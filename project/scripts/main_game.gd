class_name MainGame
extends Node3D

const COUNTDOWN_STEP_SECONDS: float = 0.75

var save_mgr: SaveManager = null
var world: BiomeWorld = null
var spawner: TrackSpawner = null
var runner: CharacterVisual = null
var vfx_bridge: VfxDebrisBridge = null
var ai_bridge: ChaserAiBridge = null
var audio: AudioEngine = null
var hud: GameHud = null
var tech_overlay: TechDebugOverlay = null

var state: String = "MENU" # MENU | PLAYING | PAUSED | COUNTDOWN | GAMEOVER
var speed: float = 24.0
var distance: float = 0.0
var score: float = 0.0
var run_coins: int = 0
var run_voxels_smashed: int = 0

# Player physics state (exact Subway Dash 3D feel)
var lane_index: int = 1
var prev_lane_index: int = 1
var lane_queue: Array[int] = []
var player_x: float = 0.0
var player_x_vel: float = 0.0
var player_y: float = 0.0
var player_z: float = 0.0
var vel_y: float = 0.0
var ground_y: float = 0.0
var is_grounded: bool = true
var coyote_timer: float = 0.0
var is_rolling: bool = false
var roll_timer: float = 0.0
var queued_jump: float = 0.0
var queued_roll: float = 0.0
var invuln_timer: float = 0.0
var _on_ramp: bool = false

# Zero-clipping crash recoil & delayed modal
var crash_recoil_target_z: float = 0.0
var crash_recoil_timer: float = 0.0
var pending_gameover_payload: Dictionary = {}

# Chaser & stumble state
var stumble_window_timer: float = 0.0
var intro_chase_timer: float = 0.0
var chaser_target_dist: float = 4.2

# Active power-up timers
var powerups: Dictionary = {
	"jetpack": 0.0,
	"magnet": 0.0,
	"sneakers": 0.0,
	"multiplier": 0.0,
	"hoverboard": 0.0,
}
var powerup_max: Dictionary = {
	"jetpack": 1.0,
	"magnet": 1.0,
	"sneakers": 1.0,
	"multiplier": 1.0,
	"hoverboard": 1.0,
}

# Pause resume countdown
var countdown_timer: float = 0.0
var last_countdown_digit: int = 4

# Touch / Mouse swipe + true Double-Tap Hoverboard state
var _active_pointer_id: int = -999
var _swipe_start_pos: Vector2 = Vector2.ZERO
var _swipe_start_msec: int = 0
var _swipe_handled: bool = false
var _last_tap_msec: int = 0
var _last_tap_pos: Vector2 = Vector2.ZERO
var _jolt_sync_timer: float = 0.0

func _ready() -> void:
	save_mgr = SaveManager.new()

	world = BiomeWorld.new()
	world.name = "BiomeWorld"
	add_child(world)

	spawner = TrackSpawner.new()
	spawner.name = "TrackSpawner"
	add_child(spawner)

	vfx_bridge = VfxDebrisBridge.new()
	vfx_bridge.name = "VfxDebrisBridge"
	add_child(vfx_bridge)

	ai_bridge = ChaserAiBridge.new()
	ai_bridge.name = "ChaserAiBridge"
	add_child(ai_bridge)

	runner = CharacterVisual.new()
	runner.name = "RunnerVisual"
	runner.character_id = String(save_mgr.data["equipped_character"])
	runner.board_id = String(save_mgr.data["equipped_board"])
	add_child(runner)

	audio = AudioEngine.new()
	audio.name = "AudioEngine"
	add_child(audio)
	audio.set_muted(bool(save_mgr.data["muted"]))

	tech_overlay = TechDebugOverlay.new()
	tech_overlay.name = "TechDebugOverlay"
	add_child(tech_overlay)

	hud = GameHud.new()
	hud.name = "GameHud"
	add_child(hud)
	hud.setup(save_mgr)
	hud.update_mute_button(audio.muted)

	hud.play_pressed.connect(start_run)
	hud.pause_pressed.connect(pause_game)
	hud.resume_pressed.connect(resume_with_countdown)
	hud.restart_pressed.connect(start_run)
	hud.menu_pressed.connect(return_to_menu)
	hud.hoverboard_pressed.connect(activate_hoverboard)
	hud.mute_toggled.connect(toggle_mute)
	hud.time_cycle_pressed.connect(cycle_time_phase)
	hud.tech_debug_toggled.connect(toggle_tech_debug)
	hud.shop_changed.connect(refresh_appearance)

	_reset_player_state()
	ai_bridge.reset_positions()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if state == "PLAYING" or state == "COUNTDOWN":
			pause_game()

func refresh_appearance() -> void:
	runner.set_character(String(save_mgr.data["equipped_character"]), String(save_mgr.data["equipped_board"]))
	hud.update_hoverboard_button(int(save_mgr.data["hoverboard_count"]), float(powerups["hoverboard"]) > 0.0)

func toggle_mute() -> void:
	var next_m: bool = not audio.muted
	save_mgr.data["muted"] = next_m
	save_mgr.save()
	audio.set_muted(next_m)
	hud.update_mute_button(next_m)
	if not next_m:
		audio.play_click()

func cycle_time_phase() -> void:
	audio.play_click()
	var ph: String = world.cycle_phase_manual()
	hud.show_toast("%s MODE" % ph)

func toggle_tech_debug() -> void:
	audio.play_click()
	var on: bool = tech_overlay.toggle()
	hud.show_toast("5-TOOL DEBUG: %s" % ("ON" if on else "OFF"))

func _reset_player_state() -> void:
	lane_index = 1
	prev_lane_index = 1
	lane_queue.clear()
	player_x = GameConfig.LANES[1]
	player_x_vel = 0.0
	player_y = 0.0
	player_z = 0.0
	vel_y = 0.0
	ground_y = 0.0
	is_grounded = true
	coyote_timer = 0.0
	is_rolling = false
	roll_timer = 0.0
	queued_jump = 0.0
	queued_roll = 0.0
	invuln_timer = 0.0
	_on_ramp = false

	crash_recoil_target_z = 0.0
	crash_recoil_timer = 0.0
	pending_gameover_payload.clear()

	stumble_window_timer = 0.0
	intro_chase_timer = 0.0
	chaser_target_dist = 4.2
	countdown_timer = 0.0
	last_countdown_digit = 4
	runner.stumble_timer = 0.0
	world.shake_time = 0.0
	world.shake_intensity = 0.0

	for k in powerups.keys():
		powerups[k] = 0.0
		powerup_max[k] = 1.0

func start_run() -> void:
	audio.play_whistle()
	audio.start_music()

	_reset_player_state()
	state = "PLAYING"
	speed = float(GameConfig.PHYSICS["base_speed"])
	distance = 0.0
	score = 0.0
	run_coins = 0
	run_voxels_smashed = 0
	intro_chase_timer = 3.2
	chaser_target_dist = 4.2

	spawner.reset()
	vfx_bridge.clear_all()
	world.reset_cycle()
	ai_bridge.reset_positions()
	runner.position = Vector3.ZERO
	hud.show_playing(int(save_mgr.data["hoverboard_count"]))

func pause_game() -> void:
	if state != "PLAYING" and state != "COUNTDOWN":
		return
	state = "PAUSED"
	countdown_timer = 0.0
	last_countdown_digit = 4
	audio.stop_music()
	hud.hide_countdown()
	hud.show_pause(int(score), run_coins)

func resume_with_countdown() -> void:
	if state != "PAUSED":
		return
	state = "COUNTDOWN"
	countdown_timer = COUNTDOWN_STEP_SECONDS * 3.0
	last_countdown_digit = 4
	hud.hide_pause()

func return_to_menu() -> void:
	state = "MENU"
	audio.stop_music()
	_reset_player_state()
	spawner.reset()
	vfx_bridge.clear_all()
	world.reset_cycle()
	ai_bridge.reset_positions()
	runner.position = Vector3.ZERO
	hud.hide_countdown()
	hud.show_menu()

# --- Input Actions (Keyboard, Gamepad, Android Touch Swipe & Mouse Swipe) ---
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_debug"):
		toggle_tech_debug()
		return
	if event.is_action_pressed("toggle_mute"):
		toggle_mute()
		return
	if event.is_action_pressed("cycle_time") and state == "PLAYING":
		cycle_time_phase()
		return
	if event.is_action_pressed("pause_game"):
		if hud.is_shop_open():
			hud.close_shop()
		elif state == "PLAYING" or state == "COUNTDOWN":
			pause_game()
		elif state == "PAUSED":
			resume_with_countdown()
		return

	if (state == "MENU" or (state == "GAMEOVER" and pending_gameover_payload.is_empty())) and not hud.is_shop_open():
		if event.is_action_pressed("hoverboard") or event.is_action_pressed("ui_accept"):
			start_run()
			return

	if state == "PLAYING":
		if event.is_action_pressed("move_left"):
			move_left()
			return
		elif event.is_action_pressed("move_right"):
			move_right()
			return
		elif event.is_action_pressed("jump"):
			jump()
			return
		elif event.is_action_pressed("roll"):
			roll()
			return
		elif event.is_action_pressed("hoverboard"):
			activate_hoverboard()
			return

	# Android Multi-Touch Swipe + True Double-Tap Hoverboard
	if event is InputEventScreenTouch:
		var te := event as InputEventScreenTouch
		if te.pressed:
			_begin_pointer(te.index, te.position)
		else:
			_end_pointer(te.index, te.position)
	elif event is InputEventScreenDrag:
		var de := event as InputEventScreenDrag
		_drag_pointer(de.index, de.position)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin_pointer(-1, mb.position)
			else:
				_end_pointer(-1, mb.position)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _active_pointer_id == -1:
			_drag_pointer(-1, mm.position)

func _begin_pointer(pid: int, pos: Vector2) -> void:
	if state != "PLAYING" or _active_pointer_id != -999:
		return
	_active_pointer_id = pid
	_swipe_start_pos = pos
	_swipe_start_msec = Time.get_ticks_msec()
	_swipe_handled = false

func _drag_pointer(pid: int, pos: Vector2) -> void:
	if state != "PLAYING" or _swipe_handled or pid != _active_pointer_id:
		return
	var delta: Vector2 = pos - _swipe_start_pos
	var thresh: float = 28.0
	if absf(delta.x) > thresh or absf(delta.y) > thresh:
		_swipe_handled = true
		_last_tap_msec = 0
		if absf(delta.x) > absf(delta.y):
			if delta.x < 0.0:
				move_left()
			else:
				move_right()
		else:
			if delta.y < 0.0:
				jump()
			else:
				roll()

func _end_pointer(pid: int, pos: Vector2) -> void:
	if pid != _active_pointer_id:
		return
	_active_pointer_id = -999
	if _swipe_handled or state != "PLAYING":
		return
	var now: int = Time.get_ticks_msec()
	if now - _swipe_start_msec > 280:
		return
	if now - _last_tap_msec < 320 and pos.distance_squared_to(_last_tap_pos) < 68.0 * 68.0:
		activate_hoverboard()
		_last_tap_msec = 0
	else:
		_last_tap_msec = now
		_last_tap_pos = pos

func _queue_lane_dir(dir: int) -> void:
	if state != "PLAYING":
		return
	var dist_to_target: float = absf(player_x - GameConfig.LANES[lane_index])
	if dist_to_target < 1.35:
		var next_l: int = clampi(lane_index + dir, 0, 2)
		if next_l != lane_index:
			prev_lane_index = lane_index
			lane_index = next_l
			audio.play_lane_switch()
	elif lane_queue.size() < 2:
		lane_queue.append(dir)

func move_left() -> void: _queue_lane_dir(-1)
func move_right() -> void: _queue_lane_dir(1)

func jump() -> void:
	if state != "PLAYING" or float(powerups["jetpack"]) > 0.0:
		return
	if is_grounded or coyote_timer > 0.0:
		_execute_jump()
	else:
		queued_jump = 0.2

func _execute_jump() -> void:
	is_rolling = false
	roll_timer = 0.0
	is_grounded = false
	coyote_timer = 0.0
	_on_ramp = false
	var has_sneakers: bool = float(powerups["sneakers"]) > 0.0
	var bdef := GameConfig.get_board_def(String(save_mgr.data["equipped_board"]))
	var board_bonus: float = 1.18 if (float(powerups["hoverboard"]) > 0.0 and String(bdef["perk"]) == "jump") else 1.0
	var base_vel: float = float(GameConfig.PHYSICS["super_jump_velocity"]) if has_sneakers else float(GameConfig.PHYSICS["jump_velocity"])
	vel_y = base_vel * board_bonus
	audio.play_jump(has_sneakers)

func roll() -> void:
	if state != "PLAYING" or float(powerups["jetpack"]) > 0.0:
		return
	if not is_grounded:
		vel_y = float(GameConfig.PHYSICS["fast_drop_velocity"])
		queued_roll = 0.25
		audio.play_roll()
	else:
		is_rolling = true
		roll_timer = float(GameConfig.PHYSICS["roll_duration"])
		audio.play_roll()

func activate_hoverboard() -> void:
	if state != "PLAYING":
		return
	if float(powerups["hoverboard"]) > 0.0 or float(powerups["jetpack"]) > 0.0:
		return
	if not save_mgr.use_hoverboard():
		hud.show_toast("NO BOARDS LEFT - VISIT SHOP!")
		return
	var bdef := GameConfig.get_board_def(String(save_mgr.data["equipped_board"]))
	var dur: float = float(GameConfig.PHYSICS["hoverboard_duration"]) + (6.0 if String(bdef["perk"]) == "duration" else 0.0)
	powerups["hoverboard"] = dur
	powerup_max["hoverboard"] = dur
	audio.play_hoverboard_activate()
	vfx_bridge.spawn_hoverboard_shockwave(runner.position, bdef["glow"])
	hud.show_toast("%s ACTIVE!" % String(bdef["name"]).to_upper())
	hud.update_hoverboard_button(int(save_mgr.data["hoverboard_count"]), true)

# --- Main Loop ---
func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.001, 0.05)

	if state == "PAUSED":
		return

	if state == "COUNTDOWN":
		countdown_timer -= dt
		var digit: int = int(ceil(countdown_timer / COUNTDOWN_STEP_SECONDS))
		if digit != last_countdown_digit and digit >= 1 and digit <= 3:
			last_countdown_digit = digit
			audio.play_countdown(digit)
			hud.show_countdown(digit)
		if countdown_timer <= 0.0:
			audio.play_countdown(0)
			hud.hide_countdown()
			state = "PLAYING"
			audio.start_music()
		return

	if state == "PLAYING":
		_update_gameplay(dt)
	else:
		var is_go: bool = (state == "GAMEOVER")
		if is_go:
			player_z = lerpf(player_z, crash_recoil_target_z, 1.0 - exp(-16.0 * dt))
			runner.position = Vector3(player_x, player_y, player_z)
			if not pending_gameover_payload.is_empty():
				crash_recoil_timer -= dt
				if crash_recoil_timer <= 0.0:
					var payload := pending_gameover_payload.duplicate()
					pending_gameover_payload.clear()
					hud.show_gameover(payload)

		world.update_world(dt, 0.0, runner.position, false, false, distance, is_go)
		runner.update_animation(dt, {
			"is_playing": false,
			"is_crashed": is_go,
			"speed": 0.0,
			"is_grounded": true,
			"ground_y": ground_y if is_go else 0.0,
			"player_y": player_y if is_go else 0.0,
		})
		var boxes := spawner.get_obstacle_boxes_packed()
		ai_bridge.update_ai(dt, player_x if is_go else 0.0, player_y if is_go else 0.0, chaser_target_dist if is_go else 4.2, 0.0, false, boxes)
		var cam_pos := world.camera.global_position
		var cam_dir := -world.camera.global_transform.basis.z
		vfx_bridge.step(dt, 0.0, cam_pos, cam_dir)

	tech_overlay.update_overlay(vfx_bridge, ai_bridge, world, spawner, Engine.get_frames_per_second())

func _update_gameplay(dt: float) -> void:
	var was_jetpack: bool = float(powerups["jetpack"]) > 0.0
	speed = minf(float(GameConfig.PHYSICS["max_speed"]), speed + float(GameConfig.PHYSICS["accel_per_second"]) * dt)

	for k in powerups.keys():
		var rem: float = float(powerups[k])
		if rem > 0.0:
			rem = maxf(0.0, rem - dt)
			powerups[k] = rem
			if k == "hoverboard" and rem == 0.0:
				hud.update_hoverboard_button(int(save_mgr.data["hoverboard_count"]), false)

	var is_jetpack: bool = float(powerups["jetpack"]) > 0.0
	if was_jetpack and not is_jetpack:
		invuln_timer = maxf(invuln_timer, 1.35)
		spawner.clear_obstacles_ahead(28.0)

	var eff_speed: float = minf(float(GameConfig.PHYSICS["max_speed"]) + 8.0, speed * 1.28) if is_jetpack else speed
	audio.set_tempo_from_speed(eff_speed)

	distance += eff_speed * dt
	var bdef := GameConfig.get_board_def(String(save_mgr.data["equipped_board"]))
	var base_mult: int = 2 if (float(powerups["hoverboard"]) > 0.0 and String(bdef["perk"]) == "score") else 1
	var total_mult: int = base_mult * (2 if float(powerups["multiplier"]) > 0.0 else 1)
	score += eff_speed * dt * 1.15 * float(total_mult)

	if invuln_timer > 0.0: invuln_timer = maxf(0.0, invuln_timer - dt)
	if queued_jump > 0.0: queued_jump = maxf(0.0, queued_jump - dt)
	if queued_roll > 0.0: queued_roll = maxf(0.0, queued_roll - dt)

	if is_rolling:
		roll_timer -= dt
		if roll_timer <= 0.0:
			is_rolling = false

	if intro_chase_timer > 0.0:
		intro_chase_timer = maxf(0.0, intro_chase_timer - dt)
		if intro_chase_timer == 0.0 and stumble_window_timer <= 0.0:
			chaser_target_dist = 11.5

	if stumble_window_timer > 0.0:
		stumble_window_timer = maxf(0.0, stumble_window_timer - dt)
		chaser_target_dist = 3.6
		if stumble_window_timer == 0.0 and intro_chase_timer <= 0.0:
			chaser_target_dist = 11.5

	# Critically-damped horizontal lane spring
	var target_x: float = GameConfig.LANES[lane_index]
	var omega: float = float(GameConfig.PHYSICS["lane_omega"])
	var disp_x: float = player_x - target_x
	var exp_decay: float = exp(-omega * dt)
	var temp_vel: float = (player_x_vel + omega * disp_x) * dt
	player_x_vel = (player_x_vel - omega * temp_vel) * exp_decay
	player_x = target_x + (disp_x + temp_vel) * exp_decay

	if not lane_queue.is_empty() and absf(target_x - player_x) < 0.75:
		var next_dir: int = lane_queue.pop_front()
		var next_l: int = clampi(lane_index + next_dir, 0, 2)
		if next_l != lane_index:
			prev_lane_index = lane_index
			lane_index = next_l
			audio.play_lane_switch()

	# Advance world, biomes & spawner
	var new_biome_name: String = world.update_world(dt, eff_speed, runner.position, is_jetpack, true, distance, false)
	if not new_biome_name.is_empty():
		hud.show_toast("ENTERING: %s" % new_biome_name)
	spawner.update_spawner(dt, eff_speed, world.night_factor, is_jetpack)

	# Ground support height (Track / Ramp / Train Roof)
	var was_grounded: bool = is_grounded
	var support := _compute_support_height(player_x, player_y)
	ground_y = float(support["height"])
	_on_ramp = bool(support["on_ramp"])

	# Vertical physics + Coyote time
	if is_jetpack:
		player_y = lerpf(player_y, float(GameConfig.PHYSICS["jetpack_height"]), 1.0 - exp(-7.0 * dt))
		vel_y = 0.0
		is_grounded = false
		coyote_timer = 0.0
		is_rolling = false
	else:
		if vel_y > 0.0 or player_y > ground_y + 0.01:
			if was_grounded and vel_y <= 0.0:
				coyote_timer = 0.11
			else:
				coyote_timer = maxf(0.0, coyote_timer - dt)
			vel_y += float(GameConfig.PHYSICS["gravity"]) * dt
			player_y += vel_y * dt

			if vel_y <= 0.0 and player_y <= ground_y:
				player_y = ground_y
				vel_y = 0.0
				is_grounded = true
				coyote_timer = 0.0
				if queued_roll > 0.0:
					queued_roll = 0.0
					is_rolling = true
					roll_timer = float(GameConfig.PHYSICS["roll_duration"])
				elif queued_jump > 0.0:
					queued_jump = 0.0
					_execute_jump()
			else:
				is_grounded = false
		else:
			player_y = ground_y
			vel_y = 0.0
			is_grounded = true
			coyote_timer = 0.11
			if queued_jump > 0.0:
				queued_jump = 0.0
				_execute_jump()

	runner.position = Vector3(player_x, player_y, 0.0)

	# Collisions
	_check_coins(dt, total_mult)
	_check_powerups()
	if not is_jetpack and invuln_timer <= 0.0:
		_check_obstacles(eff_speed, total_mult)

	# Animations, Jolt debris, Effekseer VFX, and Recast/DetourCrowd AI
	var has_board: bool = float(powerups["hoverboard"]) > 0.0
	runner.update_animation(dt, {
		"is_playing": true,
		"speed": eff_speed,
		"is_grounded": is_grounded,
		"is_rolling": is_rolling,
		"is_jetpack": is_jetpack,
		"has_hoverboard": has_board,
		"has_sneakers": float(powerups["sneakers"]) > 0.0,
		"has_magnet": float(powerups["magnet"]) > 0.0,
		"lane_velocity": player_x_vel,
		"ground_y": ground_y,
		"player_y": player_y,
	})

	var obs_boxes := spawner.get_obstacle_boxes_packed()
	_jolt_sync_timer -= dt
	if _jolt_sync_timer <= 0.0:
		_jolt_sync_timer = 0.12
		vfx_bridge.sync_obstacle_boxes(obs_boxes)

	vfx_bridge.update_runner_trails(runner.position, is_jetpack, has_board, bdef["glow"])
	var cam_pos := world.camera.global_position
	var cam_dir := -world.camera.global_transform.basis.z
	vfx_bridge.step(dt, eff_speed, cam_pos, cam_dir)
	ai_bridge.update_ai(dt, player_x, player_y, chaser_target_dist, eff_speed, true, obs_boxes)

	hud.update_hud({
		"score": int(score),
		"coins": run_coins,
		"mult": total_mult,
		"phase": world.current_phase_name,
		"biome": world.current_biome_name,
		"powerups": powerups,
		"powerup_max": powerup_max,
	})

func _compute_support_height(px: float, py: float) -> Dictionary:
	var support: float = 0.0
	var on_ramp: bool = false
	for o in spawner.obstacles:
		if String(o["type"]) != "train":
			continue
		if absf(px - float(o["x"])) > float(o["half_width"]) + 0.35:
			continue
		var front_z: float = float(o["z"]) + float(o["half_len"])
		var back_z: float = float(o["z"]) - float(o["half_len"])
		var h: float = float(o["height"])

		if bool(o.get("has_ramp", false)):
			var rlen: float = float(o["ramp_length"])
			var ramp_start_z: float = front_z + rlen
			if 0.0 <= ramp_start_z + 0.5 and 0.0 >= front_z - 0.5:
				var t: float = clampf(ramp_start_z / rlen, 0.0, 1.0)
				var ramp_y: float = t * h
				var climb_tol: float = 1.8 if _on_ramp else 1.45
				if py >= ramp_y - climb_tol and ramp_y >= support:
					support = ramp_y
					on_ramp = true

		if 0.0 <= front_z + 0.48 and 0.0 >= back_z - 0.45:
			if py >= h - 0.65 and h >= support:
				support = h
				on_ramp = false
	return {"height": support, "on_ramp": on_ramp}

func _check_coins(dt: float, total_mult: int) -> void:
	var magnet_on: bool = float(powerups["magnet"]) > 0.0
	var px: float = player_x
	var py: float = player_y + (0.55 if is_rolling else 1.0)
	var pull_xy: float = 1.0 - exp(-14.0 * dt)
	var pull_z: float = 1.0 - exp(-12.0 * dt)

	for i in range(spawner.coins.size() - 1, -1, -1):
		var c := spawner.coins[i]
		if magnet_on and float(c["z"]) > -16.0 and float(c["z"]) < 5.0:
			c["x"] = lerpf(float(c["x"]), px, pull_xy)
			c["y"] = lerpf(float(c["y"]), py, pull_xy)
			c["z"] = lerpf(float(c["z"]), 0.0, pull_z)
		var dx: float = float(c["x"]) - px
		var dy: float = float(c["y"]) - py
		var dz: float = float(c["z"])
		if dx * dx + dy * dy + dz * dz < 1.55 * 1.55:
			run_coins += 1
			score += 15.0 * float(total_mult)
			audio.play_coin()
			vfx_bridge.spawn_coin_pickup(Vector3(float(c["x"]), float(c["y"]), dz))
			spawner.remove_coin_at(i)
	spawner.sync_coin_instances()

func _check_powerups() -> void:
	var px: float = player_x
	var py: float = player_y + 1.0
	for i in range(spawner.powerups.size() - 1, -1, -1):
		var p := spawner.powerups[i]
		var dx: float = float(p["x"]) - px
		var dy: float = float(p["y"]) - py
		var dz: float = float(p["z"])
		if dx * dx + dy * dy + dz * dz < 1.75 * 1.75:
			_collect_powerup(String(p["type"]), Vector3(float(p["x"]), float(p["y"]), dz))
			spawner.remove_powerup_at(i)

func _collect_powerup(ptype: String, pos: Vector3) -> void:
	audio.play_powerup()
	var meta: Dictionary = GameConfig.POWERUP_META.get(ptype, {"label": "POWER UP", "color": Color("#38bdf8")})
	vfx_bridge.spawn_powerup_pickup(pos, meta["color"])

	if ptype == "hoverboard":
		save_mgr.add_hoverboards(1)
		hud.update_hoverboard_button(int(save_mgr.data["hoverboard_count"]), float(powerups["hoverboard"]) > 0.0)
		hud.show_toast("+1 HOVERBOARD!")
		return

	var dur: float = save_mgr.get_powerup_duration(ptype)
	powerups[ptype] = dur
	powerup_max[ptype] = dur
	hud.show_toast("%s ACTIVATED!" % String(meta["label"]))

func _get_safe_bounce_lane(obstacle_lane: int, px: float, obstacle_x: float) -> int:
	if prev_lane_index != obstacle_lane:
		return prev_lane_index
	return maxi(0, obstacle_lane - 1) if px < obstacle_x else mini(2, obstacle_lane + 1)

func _check_obstacles(eff_speed: float, total_mult: int) -> void:
	var px: float = player_x
	var p_bottom: float = player_y
	var p_top: float = player_y + (0.92 if is_rolling else 1.85)
	var p_half_w: float = 0.42
	var p_half_z: float = 0.42

	for o in spawner.obstacles:
		if bool(o.get("smashed", false)):
			continue
		var ox: float = float(o["x"])
		var hw: float = float(o["half_width"])
		if absf(px - ox) > hw + p_half_w:
			continue

		var otype: String = String(o["type"])
		var oz: float = float(o["z"])
		var hlen: float = float(o["half_len"])
		var oh: float = float(o["height"])

		# Prevent side-swiping into tall side of solid ramp
		if otype == "train" and bool(o.get("has_ramp", false)):
			var front_z: float = oz + hlen
			var rlen: float = float(o["ramp_length"])
			var ramp_start_z: float = front_z + rlen
			if 0.0 <= ramp_start_z - 0.3 and 0.0 > front_z:
				var t: float = clampf(ramp_start_z / rlen, 0.0, 1.0)
				var ramp_y: float = t * oh
				if ramp_y > 1.35 and p_bottom < ramp_y - 1.45:
					_handle_stumble(true, _get_safe_bounce_lane(int(o["lane"]), px, ox))
					return

		# Swept Z overlap check
		var sweep_front_z: float = oz + hlen
		var sweep_back_z: float = float(o.get("prev_z", oz)) - hlen
		if sweep_front_z < -p_half_z or sweep_back_z > p_half_z:
			continue

		if otype == "voxel_barrier":
			if p_bottom >= oh - 0.22:
				continue
			# Rolling, Hoverboard, or Super Sneakers SMASHES the cracked godot_voxel barrier!
			var can_smash: bool = is_rolling or float(powerups["hoverboard"]) > 0.0 or float(powerups["sneakers"]) > 0.0
			if can_smash:
				spawner.smash_voxel_obstacle(o, px, p_bottom + 0.9)
				vfx_bridge.spawn_voxel_smash(Vector3(ox, 1.05, oz), Color("#c26d38"), eff_speed)
				audio.play_voxel_smash()
				world.trigger_shake(0.32, 0.28)
				hud.flash_screen("smash")
				run_coins += 15
				run_voxels_smashed += 1
				save_mgr.record_voxel_smash()
				score += 250.0 * float(total_mult)
				hud.show_toast("VOXEL SMASH! +15 COINS")
				continue
			else:
				_handle_crash("You slammed into a cracked voxel wall! (Roll or Board to smash it)", o)
				return

		if otype == "train":
			if p_bottom >= oh - 0.65:
				continue
			var front_z: float = oz + hlen
			var is_side_swipe: bool = front_z > 1.15 and (absf(px - ox) > hw * 0.45 or lane_index != prev_lane_index)
			if is_side_swipe:
				_handle_stumble(true, _get_safe_bounce_lane(int(o["lane"]), px, ox))
				return
			_handle_crash("You slammed straight into a subway train!", o)
			return

		if otype == "low_barrier":
			if p_bottom >= oh - 0.18:
				continue
			if absf(px - ox) > hw * 0.72:
				_handle_stumble(false)
				return
			_handle_crash("You tripped over a track barrier!", o)
			return

		if otype == "high_barrier":
			var min_y: float = float(o["min_y"])
			if p_top <= min_y + 0.12 or p_bottom >= oh - 0.2:
				continue
			if absf(px - ox) > hw * 0.78:
				_handle_stumble(true, _get_safe_bounce_lane(int(o["lane"]), px, ox))
				return
			_handle_crash("You ran into an overhead signal barrier!", o)
			return

func _handle_stumble(bounce_back: bool, bounce_lane: int = -1) -> void:
	if bounce_lane < 0:
		bounce_lane = prev_lane_index
	if bounce_back:
		lane_index = bounce_lane
		prev_lane_index = bounce_lane
		lane_queue.clear()
		player_x_vel *= -0.35

	if stumble_window_timer > 0.0:
		if float(powerups["hoverboard"]) > 0.0:
			_trigger_hoverboard_shield()
			return
		_handle_crash("You stumbled twice and the Inspector caught you!")
		return

	stumble_window_timer = float(GameConfig.PHYSICS["stumble_window"])
	invuln_timer = 0.55
	runner.stumble_timer = 0.55
	chaser_target_dist = 3.6
	audio.play_stumble()
	world.trigger_shake(0.45, 0.32)
	hud.flash_screen("hit")
	hud.show_toast("STUMBLE! WATCH OUT!")

func _trigger_hoverboard_shield() -> void:
	powerups["hoverboard"] = 0.0
	invuln_timer = 1.15
	stumble_window_timer = 0.0
	intro_chase_timer = 0.0
	chaser_target_dist = 11.5
	audio.play_hoverboard_break()
	world.trigger_shake(0.65, 0.35)
	vfx_bridge.spawn_hoverboard_shockwave(runner.position, Color("#ffca28"))
	spawner.clear_obstacles_ahead(34.0)
	hud.flash_screen("board")
	hud.show_toast("HOVERBOARD SAVED YOU!")
	hud.update_hoverboard_button(int(save_mgr.data["hoverboard_count"]), false)

func _handle_crash(reason: String, hit_obstacle: Dictionary = {}) -> void:
	if float(powerups["hoverboard"]) > 0.0:
		_trigger_hoverboard_shield()
		return

	state = "GAMEOVER"
	intro_chase_timer = 0.0
	is_rolling = false
	audio.stop_music()
	audio.play_crash()
	world.trigger_shake(0.85, 0.45)
	hud.flash_screen("hit")

	# Zero-clipping backward recoil clearance (Visual Standard #6)
	var safe_recoil_z: float = 0.85
	if not hit_obstacle.is_empty():
		safe_recoil_z = clampf(float(hit_obstacle["z"]) + float(hit_obstacle["half_len"]) + 0.82, 0.9, 1.95)
	player_z = maxf(0.55, safe_recoil_z * 0.62)
	crash_recoil_target_z = safe_recoil_z
	crash_recoil_timer = 0.34
	runner.position = Vector3(player_x, player_y, player_z)
	chaser_target_dist = safe_recoil_z + 2.55

	vfx_bridge.spawn_crash_burst(runner.position)

	var final_score: int = int(score)
	var is_new_best: bool = save_mgr.record_run(final_score, run_coins)
	pending_gameover_payload = {
		"score": final_score,
		"best": int(save_mgr.data["high_score"]),
		"run_coins": run_coins,
		"bank_coins": int(save_mgr.data["coins"]),
		"voxels_smashed": run_voxels_smashed,
		"is_new_best": is_new_best,
		"reason": reason,
	}
