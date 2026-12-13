extends Node

signal player_hp_changed(current: float, max_hp: float)
signal enemy_defeated(enemy_id: int, enemy_type: String)
signal civilian_rescued(count: int, total: int)
signal objective_updated(text: String)
signal timer_updated(seconds_left: float)
signal building_hp_changed(building_id: String, current: float, max_hp: float)
signal mission_started(mission_id: int)
signal mission_completed(mission_id: int, rewards: Dictionary)
signal mission_failed(mission_id: int, reason: String)
signal upgrade_applied(chip: String, tier: int)
signal habit_detected(habit_text: String, percent: float)
signal cloud_boost_taken(accepted: bool)
