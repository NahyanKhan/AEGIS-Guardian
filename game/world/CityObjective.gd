extends Node3D

var objective_hp := 100.0:
	set(value):
		objective_hp = clampf(value, 0, 100)
		if has_node("Beacon"):
			$Beacon.visible = objective_hp > 0


func take_damage(amount: float) -> void:
	var manager := get_node_or_null("/root/MissionManager")
	if manager and manager.has_method("damage_target") and manager.has_method("get_active_mission_state"):
		var info: Dictionary = manager.call("get_active_mission_state")
		if (info.mission_id == 2) == (name != &"RelayCore"):
			manager.call("damage_target", 1 if name == &"PowerNodeB" else 0, amount)
