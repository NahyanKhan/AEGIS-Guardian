extends Node

const EventBus = preload("res://game/autoload/GameEvents.gd")
const SAVE_VERSION: int = 1
const MAX_CHIP_TIER: int = 3
const TIER_COSTS: Array[int] = [2, 3, 4]
const VALID_CHIPS: Array[String] = ["CORE", "ARC", "AI_BOOST", "BATTERY", "SECURE"]
const UPGRADES := ["chassis", "weapons", "capacitor", "thrusters"]
const COSTS := [30, 60, 100]
const REWARDS := {"drone": 15, "saboteur": 20, "vanguard": 25, "titan_grunt": 40,
	"boss_titan": 120, "boss_orchard": 120, "boss_overmind": 120}
signal data_shards_changed(new_amount: int)
signal upgrade_purchased(upgrade_id: String, new_level: int)
signal progression_restored
var data_shards: int = 0
var upgrades := {}

var hp: float = 200.0
var max_hp: float = 200.0:
	get: return max_hp + HP_PER_TIER * get_chip_tier("BATTERY")
	set(value): max_hp = value - HP_PER_TIER * get_chip_tier("BATTERY")
var energy: float = 0.0
var max_energy: float = 100.0:
	get: return max_energy + ENERGY_PER_TIER * get_chip_tier("ARC")
	set(value): max_energy = value - ENERGY_PER_TIER * get_chip_tier("ARC")
var points: int = 0
var chips: Dictionary = {"CORE": 0, "ARC": 0, "AI_BOOST": 0, "BATTERY": 0, "SECURE": 0}


const REWARD_CHIPS := ["cooling_fins", "dust_filter", "lean_memory", "battery_saver"]
const HP_PER_TIER := 20.0
const ENERGY_PER_TIER := 15.0
signal chips_changed
var unlocked_reward_chips: Dictionary = {}
# Only the arena uses this override. Owned tiers, points and rewards stay intact.
var chip_preview := -1


func set_chip_preview(preset: int) -> void:
	chip_preview = clampi(preset, -1, 2)
	hp = minf(hp, max_hp)
	energy = minf(energy, max_energy)
	chips_changed.emit()


func unlock_reward_chip(chip_id: String) -> bool:
	if chip_id not in REWARD_CHIPS or unlocked_reward_chips.has(chip_id):
		return false
	unlocked_reward_chips[chip_id] = true
	chips_changed.emit()
	return true


func revoke_reward_chip(chip_id: String) -> void:
	if unlocked_reward_chips.erase(chip_id):
		chips_changed.emit()


func has_reward_chip(chip_id: String) -> bool:
	if chip_preview >= 0:
		return chip_preview > 0 and chip_id == "cooling_fins"
	return unlocked_reward_chips.get(chip_id, false) == true


func get_unlocked_reward_chips() -> Array[String]:
	var result: Array[String] = []
	for id in REWARD_CHIPS:
		if has_reward_chip(id):
			result.append(id)
	return result


func get_reward_chips() -> Array[String]:
	return get_unlocked_reward_chips()


func get_cpu_mode_heavy_bonus() -> float:
	return 0.25 if get_chip_tier("CORE") == MAX_CHIP_TIER else 0.0


func get_gpu_burst_radius_bonus() -> float:
	return 2.0 if get_chip_tier("ARC") == MAX_CHIP_TIER else 0.0


func get_npu_drain_multiplier() -> float:
	return 1.0 - 0.15 * get_chip_tier("AI_BOOST")


func get_neural_sense_max_targets() -> int:
	return 2 if get_chip_tier("AI_BOOST") == MAX_CHIP_TIER else 1


func get_block_duration_multiplier() -> float:
	return 1.30 if has_reward_chip("dust_filter") else 1.0


func get_energy_gain_multiplier() -> float:
	return 1.20 if has_reward_chip("lean_memory") else 1.0


func get_ooc_hp_regen_multiplier() -> float:
	return 2.0 if has_reward_chip("battery_saver") else 1.0


func get_hp_regen_rate() -> float:
	return (1.0 + get_chip_tier("BATTERY")) * get_ooc_hp_regen_multiplier()


func get_guard_duration() -> float:
	return (1.0 + 0.15 * get_chip_tier("SECURE")) * get_block_duration_multiplier()


func get_stagger_multiplier() -> float:
	return 1.0 - 0.10 * get_chip_tier("SECURE")


func _ready() -> void:
	bind_events()
	bind_events.call_deferred()


func bind_events() -> void:
	if not is_inside_tree():
		return
	var bus := get_node_or_null("/root/GameEvents") as EventBus
	if not bus:
		bus = get_tree().get_first_node_in_group("arena_event_bus") as EventBus
	if bus and not bus.enemy_defeated.is_connected(_award):
		bus.enemy_defeated.connect(_award)


func _award(_eid: Variant, kind: String) -> void:
	add_data_shards(REWARDS.get(kind, 0))


func add_data_shards(amount: int) -> void:
	data_shards = maxi(0, data_shards + amount)
	data_shards_changed.emit(data_shards)


func get_upgrade_level(id: String) -> int:
	return upgrades.get(id, 0)


func get_upgrade_cost(id: String) -> int:
	var level := get_upgrade_level(id)
	return COSTS[level] if id in UPGRADES and level < COSTS.size() else -1


func can_purchase_upgrade(id: String) -> bool:
	var cost := get_upgrade_cost(id)
	return cost > 0 and data_shards >= cost


func purchase_upgrade(id: String) -> bool:
	if not can_purchase_upgrade(id):
		return false
	data_shards -= get_upgrade_cost(id)
	upgrades[id] = get_upgrade_level(id) + 1
	if id == "chassis":
		max_hp += 40.0
		set_hp(hp + 40.0)
	data_shards_changed.emit(data_shards)
	upgrade_purchased.emit(id, upgrades[id])
	if is_inside_tree():
		EventBus.cue(get_tree(), "ui_upgrade", Vector3.ZERO)
	return true


func get_damage_multiplier() -> float:
	return (1.0 + 0.25 * get_upgrade_level("weapons")) * (1.0 + 0.10 * get_chip_tier("CORE"))


func get_special_cost() -> float:
	return maxf(26.0, 50.0 - 8.0 * get_upgrade_level("capacitor"))


func get_special_bonus_damage() -> float:
	return 15.0 * get_upgrade_level("capacitor")


func get_dodge_cooldown_reduction() -> float:
	return 0.12 * get_upgrade_level("thrusters")


func get_stamina_regen_multiplier() -> float:
	return 1.25 if has_reward_chip("cooling_fins") else 1.0


func get_total_stamina_regen_multiplier() -> float:
	return (1.0 + 0.2 * get_upgrade_level("thrusters")) * get_stamina_regen_multiplier()


func set_hp(new_hp: float) -> void:
	hp = clampf(new_hp, 0.0, max_hp)
	if not is_inside_tree():
		return
	var events := get_node_or_null("/root/GameEvents") as EventBus
	if events:
		events.player_hp_changed.emit(hp, max_hp)


func add_energy(amount: float) -> void:
	energy = clampf(energy + amount, 0.0, max_energy)


func get_chip_tier(chip: String) -> int:
	if chip_preview >= 0:
		return 3 if chip_preview == 2 and chip in ["CORE", "ARC", "AI_BOOST"] else 0
	return clampi(int(chips.get(chip, 0)), 0, MAX_CHIP_TIER)


func get_next_upgrade_cost(chip: String) -> int:
	if chip not in VALID_CHIPS:
		return -1
	var tier: int = get_chip_tier(chip)
	if tier < 0 or tier >= MAX_CHIP_TIER:
		return -1
	return TIER_COSTS[tier]


func buy_upgrade(chip: String) -> bool:
	var cost: int = get_next_upgrade_cost(chip)
	if chip_preview >= 0 or cost < 0 or points < cost:
		return false
	var tier: int = get_chip_tier(chip) + 1
	points -= cost
	chips[chip] = tier
	if chip == "BATTERY" and hp > 0:
		set_hp(hp + HP_PER_TIER)
	chips_changed.emit()
	if is_inside_tree():
		var events := get_node_or_null("/root/GameEvents") as EventBus
		if not events:
			events = get_tree().get_first_node_in_group("arena_event_bus") as EventBus
		if events:
			events.upgrade_applied.emit(chip, tier)
		EventBus.cue(get_tree(), "ui_upgrade", Vector3.ZERO)
	return true


func to_dict() -> Dictionary:
	var saved_hp := max_hp + HP_PER_TIER * (int(chips["BATTERY"]) - get_chip_tier("BATTERY"))
	var saved_energy := max_energy + ENERGY_PER_TIER * (int(chips["ARC"]) - get_chip_tier("ARC"))
	return {
		"chip_caps_included": true,
		"reward_chips": unlocked_reward_chips.duplicate(),
		"version": SAVE_VERSION,
		"hp": minf(hp, saved_hp),
		"max_hp": saved_hp,
		"energy": minf(energy, saved_energy),
		"max_energy": saved_energy,
		"points": points,
		"chips": chips.duplicate(true),
		"data_shards": data_shards,
		"upgrades": upgrades.duplicate(),
	}


func from_dict(d: Dictionary) -> void:
	if not _valid_save(d):
		reset_defaults()
		return
	chip_preview = -1
	unlocked_reward_chips = {}
	var rewards = d.get("reward_chips", {})
	if rewards is Dictionary:
		for id in REWARD_CHIPS:
			if rewards.get(id, false) == true:
				unlocked_reward_chips[id] = true
	# Legacy maxima predate chip effects. New saves already include the bonuses.
	chips = {}
	if d.get("chip_caps_included", false) == true:
		for chip in VALID_CHIPS:
			chips[chip] = int(d.chips[chip])
	hp = float(d["hp"])
	max_hp = float(d["max_hp"])
	energy = float(d["energy"])
	max_energy = float(d["max_energy"])
	points = int(d["points"])
	data_shards = int(d.get("data_shards", 0))
	upgrades = {}
	for id in d.get("upgrades", {}):
		upgrades[id] = int(d.upgrades[id])
	for chip in VALID_CHIPS:
		chips[chip] = int(d.chips[chip])
	data_shards_changed.emit(data_shards)
	progression_restored.emit()


func reset_for_mission(keep_upgrades: bool = true) -> void:
	if not keep_upgrades:
		reset_defaults()
	else:
		energy = 0.0
		hp = max_hp
		progression_restored.emit()
	if is_inside_tree():
		bind_events()
		set_hp(max_hp)


func reset_defaults() -> void:
	chip_preview = -1
	unlocked_reward_chips.clear()
	chips = {}
	data_shards = 0
	upgrades.clear()
	data_shards_changed.emit(0)
	hp = 200.0
	max_hp = 200.0
	energy = 0.0
	max_energy = 100.0
	points = 0
	for chip: String in VALID_CHIPS:
		chips[chip] = 0
	progression_restored.emit()


# JSON can decode integer fields as floats. Reject fractional or overflowing values.
func _is_count(value: Variant) -> bool:
	if value is int:
		return value >= 0
	if value is not float:
		return false
	var number: float = value
	return number >= 0.0 and number < 9223372036854775808.0 and number == floorf(number)


func _valid_save(d: Dictionary) -> bool:
	if not _is_count(d.get("data_shards", 0)) or not d.get("upgrades", {}) is Dictionary:
		return false
	for id in d.get("upgrades", {}):
		if id not in UPGRADES or not _is_count(d.upgrades[id]) or d.upgrades[id] > COSTS.size():
			return false
	if not _is_count(d.get("version")) or d["version"] != SAVE_VERSION:
		return false
	for key: String in ["hp", "max_hp", "energy", "max_energy"]:
		var value: Variant = d.get(key)
		if value is not float and value is not int:
			return false
		if not is_finite(float(value)) or value < 0:
			return false
	if d["max_hp"] <= 0 or d["hp"] > d["max_hp"]:
		return false
	if d["max_energy"] <= 0 or d["energy"] > d["max_energy"]:
		return false
	if not _is_count(d.get("points")) or d.get("chips") is not Dictionary:
		return false
	var saved_chips: Dictionary = d["chips"]
	if saved_chips.size() != VALID_CHIPS.size():
		return false
	for chip: String in VALID_CHIPS:
		if not _is_count(saved_chips.get(chip)) or saved_chips[chip] > MAX_CHIP_TIER:
			return false
	return true
