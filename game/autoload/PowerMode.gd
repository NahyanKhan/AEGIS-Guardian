extends Node

signal mode_changed(new_mode: String)
signal overdrive_started(duration_s: float)
signal overdrive_ended()

const MODES: Array[String] = ["none", "cpu", "gpu", "npu"]
var current: String = "none"
var overdrive_active: bool = false
var debug_unlocked_modes: Array[String] = []
var _remaining := 0.0


func _ready() -> void:
	set_process(overdrive_active)


func available() -> Array[String]:
	var progress := get_node_or_null("/root/Progress") if is_inside_tree() else null
	if not progress or not progress.has_method("is_unlocked"):
		return debug_unlocked_modes.duplicate()
	var unlocked: Array[String] = []
	for mode in MODES:
		if mode != "none" and progress.is_unlocked(mode):
			unlocked.append(mode)
	return unlocked


func set_mode(mode: String) -> bool:
	if mode not in MODES or (mode != "none" and mode not in available()):
		return false
	current = mode
	mode_changed.emit(current)
	return true


func trigger_overdrive(duration_s: float = 8.0) -> bool:
	if overdrive_active:
		return false
	overdrive_active = true
	_remaining = maxf(0.0, duration_s) if is_finite(duration_s) else 0.0
	set_process(true)
	overdrive_started.emit(duration_s)
	return true


func _process(delta: float) -> void:
	_remaining -= delta
	if _remaining <= 0.000001:
		set_process(false)
		overdrive_active = false
		overdrive_ended.emit()
