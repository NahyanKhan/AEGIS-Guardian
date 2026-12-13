extends Node

const UPGRADE_COSTS: Array[int] = [2, 3, 4]

var hp: float = 100.0
var max_hp: float = 100.0
var energy: float = 0.0
var max_energy: float = 100.0
var points: int = 0
var chips: Dictionary = {"CORE": 0, "ARC": 0, "AI_BOOST": 0, "BATTERY": 0, "SECURE": 0}


func buy_upgrade(chip: String) -> bool:
	if not chips.has(chip):
		return false

	var tier: int = int(chips[chip])
	if tier < 0 or tier >= UPGRADE_COSTS.size():
		return false

	var cost: int = UPGRADE_COSTS[tier]
	if points < cost:
		return false

	points -= cost
	chips[chip] = tier + 1
	GameEvents.upgrade_applied.emit(chip, tier + 1)
	return true


func to_dict() -> Dictionary:
	return {
		"hp": hp,
		"max_hp": max_hp,
		"energy": energy,
		"max_energy": max_energy,
		"points": points,
		"chips": chips.duplicate(),
	}


func from_dict(d: Dictionary) -> void:
	hp = float(d.get("hp", hp))
	max_hp = float(d.get("max_hp", max_hp))
	energy = float(d.get("energy", energy))
	max_energy = float(d.get("max_energy", max_energy))
	points = int(d.get("points", points))
	var saved_chips: Dictionary = d.get("chips", {})
	for chip: String in chips:
		if saved_chips.has(chip):
			chips[chip] = clampi(int(saved_chips[chip]), 0, UPGRADE_COSTS.size())
