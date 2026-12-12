extends Node

# Subscribers and emitters live outside this signals-only autoload.
@warning_ignore_start("unused_signal")
signal player_hp_changed(current_hp: float, max_hp: float)
signal enemy_defeated(enemy_id: int, enemy_type: String)
signal civilian_rescued(civilian_id: String)
signal objective_updated(objective_text: String, progress: float)
signal timer_updated(seconds_left: float)
signal building_hp_changed(building_id: String, current_hp: float, max_hp: float)
signal mission_started(mission_id: int)
signal mission_completed(mission_id: int, stats: Dictionary)
signal mission_failed(mission_id: int, reason: String)
signal upgrade_applied(chip_name: String, new_tier: int)
signal habit_detected(habit_text: String, confidence_pct: float)
signal cloud_boost_taken(duration_sec: float)
@warning_ignore_restore("unused_signal")
