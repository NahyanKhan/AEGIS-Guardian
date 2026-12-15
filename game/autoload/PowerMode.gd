extends Node

signal mode_changed(new_mode: String)
signal overdrive_started(duration_s: float)
signal overdrive_ended()

const MODES: Array[String] = ["none", "cpu", "gpu", "npu"]
var mode_disable_remaining: float = 0.0
var current: String = "none"
var overdrive_active: bool = false
var debug_unlocked_modes: Array[String] = []
var _remaining := 0.0
const Config := preload("res://game/powers/PowerModeConfig.gd")
const State := preload("res://game/autoload/PlayerState.gd")
var stats: State
var overdrive_used_this_fight := false
var is_final_level_context := false
var allow_overdrive_in_test := false
var arc_radius_bonus := 0.0


func _ready() -> void:
	stats = get_node_or_null("/root/PlayerState") as State
	set_process(overdrive_active or is_mode_disabled())


func disable_modes(duration_s: float = 10.0) -> void:
	if overdrive_active or not is_finite(duration_s) or duration_s <= 0.0:
		return
	mode_disable_remaining = maxf(mode_disable_remaining, duration_s)
	if is_inside_tree():
		var scene := get_tree().current_scene
		if scene and not scene.tree_exiting.is_connected(clear_mode_disable):
			scene.tree_exiting.connect(clear_mode_disable, CONNECT_ONE_SHOT)
		var pilot := get_tree().get_first_node_in_group("player")
		var combat := pilot.get_node_or_null("CombatComponent") if pilot else null
		if combat and combat.has_signal("defeated") and not combat.is_connected("defeated", clear_mode_disable):
			combat.connect("defeated", clear_mode_disable, CONNECT_ONE_SHOT)
	set_process(true)
	set_mode("none")


func is_mode_disabled() -> bool:
	return mode_disable_remaining > 0.0 and not overdrive_active


func get_mode_disable_remaining() -> float:
	return mode_disable_remaining


func clear_mode_disable() -> void:
	mode_disable_remaining = 0.0
	set_process(overdrive_active)


func _exit_tree() -> void:
	clear_mode_disable()


func available() -> Array[String]:
	var progress := get_node_or_null("/root/Progress") if is_inside_tree() else null
	var unlocked: Array[String] = []
	for mode in Config.COMPONENTS:
		if mode in debug_unlocked_modes or (progress and progress.has_method("is_unlocked") and progress.is_unlocked(mode)):
			unlocked.append(mode)
	return unlocked


func set_mode(mode: String) -> bool:
	if mode != "none" and is_mode_disabled():
		return false
	if mode not in MODES or (mode != "none" and mode not in available()):
		return false
	current = mode
	mode_changed.emit(current)
	return true


func is_mode_active(mode: String) -> bool:
	if mode == "none":
		return current == mode and not overdrive_active
	return mode in Config.COMPONENTS and (current == mode or overdrive_active)


func is_neural_sense_active() -> bool:
	return is_mode_active("npu")


func get_heavy_damage_multiplier() -> float:
	var bonus := stats.get_cpu_mode_heavy_bonus() if is_instance_valid(stats) else 0.0
	return Config.HEAVY_MULT + bonus if is_mode_active("cpu") else 1.0


func get_empowered_strike_cost() -> float:
	return 8.0 if is_instance_valid(stats) and stats.get_chip_tier("CORE") == 3 else Config.CPU_COST


func get_neural_sense_max_targets() -> int:
	if overdrive_active:
		return 8
	return stats.get_neural_sense_max_targets() if is_instance_valid(stats) else 1


func get_max_light_combo() -> int:
	return 4 if is_mode_active("cpu") else 3


func get_special_radius_override(base_radius: float) -> float:
	var bonus := stats.get_gpu_burst_radius_bonus() if is_instance_valid(stats) else 0.0
	return Config.GPU_RADIUS + arc_radius_bonus + bonus if is_mode_active("gpu") else base_radius


func get_mode_color(mode: String = "") -> Color:
	return Config.COLORS.get(current if mode.is_empty() else mode, Config.COLORS.none)


func special_cost(base: float) -> float:
	if overdrive_active:
		return 0.0
	return base + Config.GPU_COST - Config.BASE_COST if current == "gpu" else base


func empower_strike() -> bool:
	if overdrive_active:
		return true
	var cost := get_empowered_strike_cost()
	if current != "cpu" or not stats or stats.energy < cost:
		return false
	stats.add_energy(-cost)
	return true


func tick_combat(delta: float, in_combat: bool) -> void:
	if current != "npu" or overdrive_active or not stats:
		return
	if in_combat:
		stats.add_energy(-Config.NPU_DRAIN * stats.get_npu_drain_multiplier() * delta)
	if stats.energy <= 0.000001:
		stats.add_energy(-stats.energy)
		set_mode("none")


func set_final_level_context(active: bool) -> void:
	is_final_level_context = active


func _final_level() -> bool:
	if is_final_level_context or allow_overdrive_in_test:
		return true
	if is_inside_tree():
		for path in ["/root/MissionManager", "/root/LevelLoader"]:
			var source := get_node_or_null(path)
			if not source:
				continue
			if source.has_method("is_final_level") and source.call("is_final_level"):
				return true
			if "is_final_level" in source and source.get("is_final_level") == true:
				return true
	return false


func can_trigger_overdrive(hp: float, max_hp: float, energy: float, max_energy: float) -> bool:
	return not overdrive_used_this_fight and not overdrive_active and hp > 0.0 \
		and hp < max_hp * Config.CRITICAL_HP and max_energy > 0.0 and energy >= max_energy and _final_level()


func trigger_overdrive(duration_s: float = Config.OVERDRIVE_SECONDS) -> bool:
	if not stats or not is_finite(duration_s) or duration_s <= 0.0:
		return false
	if not can_trigger_overdrive(stats.hp, stats.max_hp, stats.energy, stats.max_energy):
		return false
	overdrive_used_this_fight = true
	overdrive_active = true
	clear_mode_disable()
	stats.add_energy(-stats.energy)
	_remaining = duration_s
	set_process(true)
	overdrive_started.emit(duration_s)
	return true


func reset_fight_state() -> void:
	clear_mode_disable()
	overdrive_used_this_fight = false
	_end_overdrive()


func _end_overdrive() -> void:
	if not overdrive_active:
		return
	set_process(false)
	_remaining = 0.0
	overdrive_active = false
	tick_combat(0.0, false)
	overdrive_ended.emit()


func _process(delta: float) -> void:
	if is_mode_disabled():
		mode_disable_remaining -= delta
		if mode_disable_remaining <= 0.000001 or (is_instance_valid(stats) and stats.hp <= 0.0):
			clear_mode_disable()
		return
	_remaining -= delta
	if _remaining <= 0.000001:
		_end_overdrive()
