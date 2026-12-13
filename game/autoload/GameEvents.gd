extends Node

# AudioManager subscribes to sfx_requested. Intensity is 0..1, position is world space.
# Attacks: swing_light, swing_heavy, dodge_whoosh, special_surge
# Contacts: hit_light, hit_heavy, hit_crit, block_clank, guard_break
# Units: enemy_telegraph, boss_phase, legacy_heal, unit_reboot
# Interface: ui_upgrade (non-spatial, Vector3.ZERO)
@warning_ignore_start("unused_signal")
signal sfx_requested(cue_id: String, world_pos: Vector3, intensity: float)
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


static func cue(tree: SceneTree, id: String, pos: Vector3, intensity := 1.0) -> void:
	if not tree:
		return
	var bus := tree.root.get_node_or_null("GameEvents")
	if not bus:
		bus = tree.get_first_node_in_group("arena_event_bus")
	if bus and not bus.is_queued_for_deletion():
		bus.sfx_requested.emit(id, pos, clampf(intensity, 0.0, 1.0))
