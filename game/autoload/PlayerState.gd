extends Node

const EventBus = preload("res://game/autoload/GameEvents.gd")
const SAVE_VERSION: int = 1
const MAX_CHIP_TIER: int = 3
const TIER_COSTS: Array[int] = [2, 3, 4]
const VALID_CHIPS: Array[String] = ["CORE", "ARC", "AI_BOOST", "BATTERY", "SECURE"]

var hp: float = 200.0
var max_hp: float = 200.0
var energy: float = 0.0
var max_energy: float = 100.0
var points: int = 0
var chips: Dictionary = {"CORE": 0, "ARC": 0, "AI_BOOST": 0, "BATTERY": 0, "SECURE": 0}


func set_hp(new_hp: float) -> void:
	hp = clampf(new_hp, 0.0, max_hp)
	var events := get_node_or_null("/root/GameEvents") as EventBus
	if events:
		events.player_hp_changed.emit(hp, max_hp)


func add_energy(amount: float) -> void:
	energy = clampf(energy + amount, 0.0, max_energy)


func get_chip_tier(chip: String) -> int:
	return int(chips.get(chip, 0))


func get_next_upgrade_cost(chip: String) -> int:
	if chip not in VALID_CHIPS:
		return -1
	var tier: int = get_chip_tier(chip)
	if tier < 0 or tier >= MAX_CHIP_TIER:
		return -1
	return TIER_COSTS[tier]


func buy_upgrade(chip: String) -> bool:
	var cost: int = get_next_upgrade_cost(chip)
	if cost < 0 or points < cost:
		return false
	var tier: int = get_chip_tier(chip) + 1
	points -= cost
	chips[chip] = tier
	var events: EventBus = get_node("/root/GameEvents") as EventBus
	events.upgrade_applied.emit(chip, tier)
	return true


func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"hp": hp,
		"max_hp": max_hp,
		"energy": energy,
		"max_energy": max_energy,
		"points": points,
		"chips": chips.duplicate(true),
	}


func from_dict(d: Dictionary) -> void:
	if not _valid_save(d):
		reset_defaults()
		return
	hp = float(d["hp"])
	max_hp = float(d["max_hp"])
	energy = float(d["energy"])
	max_energy = float(d["max_energy"])
	points = int(d["points"])
	var saved_chips: Dictionary = d["chips"]
	chips = {}
	for chip: String in VALID_CHIPS:
		chips[chip] = int(saved_chips[chip])


func reset_defaults() -> void:
	hp = 200.0
	max_hp = 200.0
	energy = 0.0
	max_energy = 100.0
	points = 0
	chips = {}
	for chip: String in VALID_CHIPS:
		chips[chip] = 0


# JSON can decode integer fields as floats. Reject fractional or overflowing values.
func _is_count(value: Variant) -> bool:
	if value is int:
		return value >= 0
	if value is not float:
		return false
	var number: float = value
	return number >= 0.0 and number < 9223372036854775808.0 and number == floorf(number)


func _valid_save(d: Dictionary) -> bool:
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
