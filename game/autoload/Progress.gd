extends Node

signal component_unlocked(component_id: String)
signal side_mission_completed(side_id: String)

const SAVE_VERSION: int = 3
const COMPONENTS := {"cpu": false, "gpu": false, "npu": false, "final": false}
const SIDES := {"thermal": false, "dust": false, "startup": false, "battery": false}

var unlocked: Dictionary = COMPONENTS.duplicate()
var sides_done: Dictionary = SIDES.duplicate()
var intro_watched: bool = false
var secret_unlocked: bool = false


func is_unlocked(id: String) -> bool:
	return unlocked.get(id, false)


func unlock(id: String) -> void:
	if not unlocked.has(id) or is_unlocked(id):
		return
	unlocked[id] = true
	component_unlocked.emit(id)
	if is_inside_tree():
		var events := get_node_or_null("/root/GameEvents")
		if events and events.has_signal("stamp_lit"):
			events.emit_signal("stamp_lit", id)


func mark_side_done(side_id: String) -> void:
	if not sides_done.has(side_id) or sides_done[side_id]:
		return
	sides_done[side_id] = true
	side_mission_completed.emit(side_id)


func to_dict() -> Dictionary:
	return {
		"save_version": SAVE_VERSION,
		"unlocked": unlocked.duplicate(),
		"sides_done": sides_done.duplicate(),
		"intro_watched": intro_watched,
		"secret_unlocked": secret_unlocked,
	}


func _read_flags(defaults: Dictionary, saved: Variant) -> Dictionary:
	var flags := defaults.duplicate()
	if saved is Dictionary:
		for key in defaults:
			if saved.get(key) is bool:
				flags[key] = saved[key]
	return flags


func from_dict(data: Dictionary) -> void:
	var version: Variant = data.get("save_version")
	if not (version is int or version is float) or version != SAVE_VERSION:
		data = {}
	unlocked = _read_flags(COMPONENTS, data.get("unlocked"))
	sides_done = _read_flags(SIDES, data.get("sides_done"))
	intro_watched = data.intro_watched if data.get("intro_watched") is bool else false
	secret_unlocked = data.secret_unlocked if data.get("secret_unlocked") is bool else false
