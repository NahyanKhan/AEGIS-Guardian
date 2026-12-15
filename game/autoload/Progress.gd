extends Node

signal component_unlocked(component_id: String)
signal side_mission_completed(side_id: String)

const SAVE_VERSION: int = 3
const SAVE_PATH := "user://aegis_v3_progress.json"
const COMPONENTS := {"cpu": false, "gpu": false, "npu": false, "final": false}
const SIDES := {"thermal": false, "dust": false, "startup": false, "battery": false}

var unlocked: Dictionary = COMPONENTS.duplicate()
var sides_done: Dictionary = SIDES.duplicate()
var intro_watched: bool = false
var pending_reveal_id := ""
var secret_unlocked: bool = false
var stamps_lit: Dictionary = COMPONENTS.duplicate()
var reward_chips: int = 0
# v4 rewards. Saved alongside the v3 fields; older v3 saves load with defaults.
var scrap: int = 0
var level_stars: Dictionary = {}
var owned_upgrades: Array[String] = []
var active_paint: String = "default"
var collected_cards: Array[String] = []
# Session only: never written to disk.
var quick_play_mode: bool = false
var quick_play_level: String = ""
var _autosave_path: String


func _init(autosave_path: String = SAVE_PATH) -> void:
	_autosave_path = autosave_path


func _ready() -> void:
	load_progress(_autosave_path)


func _autosave() -> void:
	if not save_progress(_autosave_path):
		push_warning("Progress: could not save " + _autosave_path)


func is_unlocked(id: String) -> bool:
	return unlocked.get(id, false)


func unlock(id: String) -> void:
	if not unlocked.has(id) or is_unlocked(id):
		return
	unlocked[id] = true
	stamps_lit[id] = true
	_autosave()
	component_unlocked.emit(id)
	if is_inside_tree():
		var events := get_node_or_null("/root/GameEvents")
		if events and events.has_signal("stamp_lit"):
			events.emit_signal("stamp_lit", id)


func mark_side_done(side_id: String) -> void:
	if not sides_done.has(side_id) or sides_done[side_id]:
		return
	sides_done[side_id] = true
	_autosave()
	side_mission_completed.emit(side_id)


func add_scrap(amount: int) -> void:
	var total := maxi(0, scrap + amount)
	if total == scrap:
		return
	scrap = total
	_autosave()


func set_level_stars(level_id: String, stars: int) -> void:
	if level_id.is_empty():
		return
	var best := maxi(clampi(stars, 1, 3), int(level_stars.get(level_id, 0)))
	if best == int(level_stars.get(level_id, 0)):
		return
	level_stars[level_id] = best
	_autosave()


func collect_card(card_id: String) -> void:
	if card_id.is_empty() or collected_cards.has(card_id):
		return
	collected_cards.append(card_id)
	_autosave()


func start_quick_play(level_id: String) -> void:
	quick_play_mode = true
	quick_play_level = level_id


func end_quick_play() -> void:
	quick_play_mode = false
	quick_play_level = ""


func has_any_progress() -> bool:
	return unlocked.values().has(true) or sides_done.values().has(true) or secret_unlocked \
		or scrap > 0 or not level_stars.is_empty() or not collected_cards.is_empty() or not owned_upgrades.is_empty()


func to_dict() -> Dictionary:
	return {
		"save_version": SAVE_VERSION,
		"unlocked": unlocked.duplicate(),
		"sides_done": sides_done.duplicate(),
		"intro_watched": intro_watched,
		"pending_reveal_id": pending_reveal_id,
		"secret_unlocked": secret_unlocked,
		"stamps_lit": stamps_lit.duplicate(),
		"reward_chips": reward_chips,
		"scrap": scrap,
		"level_stars": level_stars.duplicate(),
		"owned_upgrades": owned_upgrades.duplicate(),
		"active_paint": active_paint,
		"collected_cards": collected_cards.duplicate(),
	}


func _read_flags(defaults: Dictionary, saved: Variant) -> Dictionary:
	var flags := defaults.duplicate()
	if saved is Dictionary:
		for key in defaults:
			if saved.get(key) is bool:
				flags[key] = saved[key]
	return flags


func _read_ids(saved: Variant) -> Array[String]:
	var ids: Array[String] = []
	if saved is Array:
		for id in saved:
			if id is String and not id.is_empty() and not ids.has(id):
				ids.append(id)
	return ids


func from_dict(data: Dictionary) -> void:
	var version: Variant = data.get("save_version")
	if not (version is int or version is float) or version != SAVE_VERSION:
		data = {}
	unlocked = _read_flags(COMPONENTS, data.get("unlocked"))
	sides_done = _read_flags(SIDES, data.get("sides_done"))
	intro_watched = data.intro_watched if data.get("intro_watched") is bool else false
	var pending: Variant = data.get("pending_reveal_id", "")
	pending_reveal_id = pending if pending in ["cpu", "gpu", "npu"] and is_unlocked(pending) else ""
	secret_unlocked = data.secret_unlocked if data.get("secret_unlocked") is bool else false
	stamps_lit = _read_flags(COMPONENTS, data.get("stamps_lit", unlocked))
	var chips: Variant = data.get("reward_chips")
	reward_chips = maxi(0, int(chips)) if chips is int or chips is float else 0
	var saved_scrap: Variant = data.get("scrap")
	scrap = maxi(0, int(saved_scrap)) if saved_scrap is int or saved_scrap is float else 0
	level_stars = {}
	var stars: Variant = data.get("level_stars")
	if stars is Dictionary:
		for level_id in stars:
			if level_id is String and (stars[level_id] is int or stars[level_id] is float):
				level_stars[level_id] = clampi(int(stars[level_id]), 1, 3)
	owned_upgrades = _read_ids(data.get("owned_upgrades"))
	var paint: Variant = data.get("active_paint")
	active_paint = paint if paint is String and not paint.is_empty() else "default"
	collected_cards = _read_ids(data.get("collected_cards"))


func reset_progress(save_immediately: bool = false) -> void:
	from_dict({})
	if save_immediately:
		_autosave()


func save_progress(path: String = "") -> bool:
	if path.is_empty():
		path = _autosave_path
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if not file:
		return false
	file.store_string(JSON.stringify(to_dict(), "\t"))
	file.flush()
	var success := file.get_error() == OK
	file.close()
	if success and DirAccess.rename_absolute(temp, path) == OK:
		return true
	DirAccess.remove_absolute(temp)
	return false


func load_progress(path: String = SAVE_PATH) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file:
		var json := JSON.new()
		var result := json.parse(file.get_as_text())
		file.close()
		if result == OK and json.data is Dictionary and json.data.get("save_version") == SAVE_VERSION:
			from_dict(json.data)
			return true
	reset_progress()
	return false
