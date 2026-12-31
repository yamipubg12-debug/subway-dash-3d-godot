class_name SaveManager
extends RefCounted

const SAVE_PATH: String = "user://subway_dash_save.json"

var data: Dictionary = {}

func _init() -> void:
	load_save()

func _default_data() -> Dictionary:
	return {
		"high_score": 0,
		"coins": 250,
		"hoverboard_count": 3,
		"owned_characters": ["jake"],
		"equipped_character": "jake",
		"owned_boards": ["classic"],
		"equipped_board": "classic",
		"upgrades": {
			"jetpack": 0,
			"magnet": 0,
			"sneakers": 0,
			"multiplier": 0,
		},
		"muted": false,
		"voxels_smashed": 0,
	}

func load_save() -> void:
	data = _default_data()
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		for k in data.keys():
			if parsed.has(k):
				if k == "upgrades" and parsed[k] is Dictionary:
					for uk in data["upgrades"].keys():
						if parsed[k].has(uk):
							data["upgrades"][uk] = int(parsed[k][uk])
				else:
					data[k] = parsed[k]

func save() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()

func record_run(final_score: int, run_coins: int) -> bool:
	data["coins"] = int(data["coins"]) + run_coins
	var is_new_best: bool = final_score > int(data["high_score"])
	if is_new_best:
		data["high_score"] = final_score
	save()
	return is_new_best

func record_voxel_smash() -> void:
	data["voxels_smashed"] = int(data["voxels_smashed"]) + 1

func use_hoverboard() -> bool:
	var cnt: int = int(data["hoverboard_count"])
	if cnt <= 0:
		return false
	data["hoverboard_count"] = cnt - 1
	save()
	return true

func add_hoverboards(amount: int) -> void:
	data["hoverboard_count"] = int(data["hoverboard_count"]) + amount
	save()

func buy_hoverboard_pack() -> bool:
	var c: int = int(data["coins"])
	if c < GameConfig.HOVERBOARD_PACK_PRICE:
		return false
	data["coins"] = c - GameConfig.HOVERBOARD_PACK_PRICE
	data["hoverboard_count"] = int(data["hoverboard_count"]) + GameConfig.HOVERBOARD_PACK_AMOUNT
	save()
	return true

func is_character_owned(char_id: String) -> bool:
	return (data["owned_characters"] as Array).has(char_id)

func buy_or_equip_character(char_id: String) -> String:
	var def := GameConfig.get_character_def(char_id)
	if is_character_owned(char_id):
		data["equipped_character"] = char_id
		save()
		return "equipped"
	var price: int = int(def["price"])
	if int(data["coins"]) < price:
		return "insufficient"
	data["coins"] = int(data["coins"]) - price
	(data["owned_characters"] as Array).append(char_id)
	data["equipped_character"] = char_id
	save()
	return "bought"

func is_board_owned(board_id: String) -> bool:
	return (data["owned_boards"] as Array).has(board_id)

func buy_or_equip_board(board_id: String) -> String:
	var def := GameConfig.get_board_def(board_id)
	if is_board_owned(board_id):
		data["equipped_board"] = board_id
		save()
		return "equipped"
	var price: int = int(def["price"])
	if int(data["coins"]) < price:
		return "insufficient"
	data["coins"] = int(data["coins"]) - price
	(data["owned_boards"] as Array).append(board_id)
	data["equipped_board"] = board_id
	save()
	return "bought"

func get_upgrade_level(upg_id: String) -> int:
	return int((data["upgrades"] as Dictionary).get(upg_id, 0))

func get_powerup_duration(upg_id: String) -> float:
	var def := GameConfig.get_upgrade_def(upg_id)
	var lvl: int = get_upgrade_level(upg_id)
	return float(def["base_duration"]) + float(lvl) * float(def["step_seconds"])

func buy_upgrade(upg_id: String) -> String:
	var def := GameConfig.get_upgrade_def(upg_id)
	var lvl: int = get_upgrade_level(upg_id)
	if lvl >= int(def["max_level"]):
		return "maxed"
	var cost: int = int((def["costs"] as Array)[lvl])
	if int(data["coins"]) < cost:
		return "insufficient"
	data["coins"] = int(data["coins"]) - cost
	data["upgrades"][upg_id] = lvl + 1
	save()
	return "upgraded"
