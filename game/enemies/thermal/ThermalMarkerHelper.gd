extends Node

const Parts := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
const Cover := preload("res://game/enemies/final/FinalMarkerHelper.gd")
const Unit := preload("res://game/enemies/EnemyBase.gd")
const HOT := Color("ff5500")
const GOLD := Color("ffb703")
const ROCK := Color("2b2d33")
const COOL := Color("59eaff")
const BURN_KEY := &"thermal_burn_timer"

var _fans: Array[Node3D] = []
var _lava: Array[Node3D] = []


func _ready() -> void:
	var tree := get_tree()
	tree.node_added.connect(_index)
	tree.node_removed.connect(_forget)
	for kind in ["fan_tower", "lava_zone"]:
		for marker in tree.get_nodes_in_group(kind):
			_index(marker)
		if tree.current_scene:
			for marker in tree.current_scene.find_children(kind + "_*", "Node3D", true, false):
				_index(marker)


func _index(node: Node) -> void:
	if node is Node3D:
		if node.is_in_group("fan_tower") or str(node.name).begins_with("fan_tower_"):
			if node not in _fans:
				_fans.append(node)
		if node.is_in_group("lava_zone") or str(node.name).begins_with("lava_zone_"):
			if node not in _lava:
				_lava.append(node)


func _forget(node: Node) -> void:
	if node is Node3D:
		_fans.erase(node)
		_lava.erase(node)


func get_fan_towers() -> Array[Node3D]:
	return _fans.duplicate()


func get_lava_zones() -> Array[Node3D]:
	return _lava.duplicate()


func get_nearest_marker(pos: Vector3, kind: String) -> Node3D:
	if kind not in ["fan_tower", "lava_zone"]:
		return null
	var nearest: Node3D
	var best := INF
	for marker in (_fans if kind == "fan_tower" else _lava):
		var distance := pos.distance_squared_to(marker.global_position)
		if not marker.is_queued_for_deletion() and distance < best:
			best = distance
			nearest = marker
	return nearest


func is_fan_blocked(fan_node: Node3D, radius: float = 2.6) -> bool:
	if not is_instance_valid(fan_node) or not fan_node.is_inside_tree():
		return false
	for unit in get_tree().get_nodes_in_group("enemies"):
		if unit is Unit and unit.enemy_type == "vent_blocker" and unit.hp > 0 and not unit.is_queued_for_deletion():
			if unit.get("is_blocking_fan") and unit.global_position.distance_squared_to(fan_node.global_position) <= radius * radius:
				return true
	return false


static func bus(tree: SceneTree) -> Node:
	var events := tree.root.get_node_or_null("GameEvents")
	return events if events else tree.get_first_node_in_group("arena_event_bus")


static func fan_args(events: Node) -> Array:
	for entry in events.get_signal_list():
		if entry.name == &"fan_restarted":
			return entry.args
	return []


static func restart(fan: Node3D) -> void:
	fan.set_meta("restarted", true)
	var tree := fan.get_tree()
	var events := bus(tree)
	if events and events.has_signal("fan_restarted"):
		var args := fan_args(events)
		if args.is_empty():
			events.emit_signal("fan_restarted")
		else:
			var id: Variant = str(fan.name)
			if args[0].type == TYPE_INT:
				id = str(fan.name).get_slice("_", 2).to_int()
			elif args[0].type == TYPE_OBJECT:
				id = fan
			events.emit_signal("fan_restarted", id)
	else:
		tree.call_group("thermal_bosses", "apply_fan_cooling")


# All patches and the test lava share one cooldown on each player.
static func burn(body: Node3D, source: Node) -> void:
	var hurt := body.get_node_or_null("PlayerHurtbox") as Unit.Receiver
	if not hurt or hurt.is_invincible:
		return
	var timer := body.get_meta(BURN_KEY, null) as SceneTreeTimer if body.has_meta(BURN_KEY) else null
	if timer and timer.time_left > 0.0:
		return
	body.set_meta(BURN_KEY, body.get_tree().create_timer(0.75, false, true))
	var hit := Unit.Hit.new()
	hit.attacker = source
	hit.damage = 4.0
	hurt.receive(hit)


static func forge(unit: Unit) -> StandardMaterial3D:
	Cover.guard_contacts(unit)
	var stone := Parts.material(ROCK, false)
	var glow := Parts.material(HOT)
	var edge := Parts.material(GOLD, false)
	for part: MeshInstance3D in unit.animator.get_parent().find_children("*", "MeshInstance3D", true, false):
		if not part.mesh:
			continue
		for i in part.mesh.get_surface_count():
			var old := part.get_active_material(i) as StandardMaterial3D
			part.set_surface_override_material(i, glow if old and old.emission_enabled else stone)
	var suit := Parts.Plating.new(unit)
	var chest := suit.socket("Chest")
	var s := unit.size_factor
	suit.fit(chest, Vector3(0,0,-0.23)*s, Vector3(0.36,0.36,0.16)*s, stone, 45)
	suit.fit(chest, Vector3(0,0,-0.30)*s, Vector3(0.22,0.22,0.07)*s, glow, 45)
	var head := suit.socket("Head")
	for side: int in [-1, 1]:
		var arm := suit.socket("LowerArm", side)
		if unit.enemy_type == "heat_imp":
			suit.fit(head, Vector3(0.14*side,0.16,0)*s, Vector3(0.11,0.28,0.16)*s, glow, -side*24, "blade")
			suit.fit(arm, Vector3(0,-0.1,0), Vector3(0.18,0.22,0.21), glow, 0, "hex")
			continue
		var shoulder := suit.socket("UpperArm", side)
		suit.fit(shoulder, Vector3(side*0.11,0,0)*s, Vector3(0.51,0.4,0.53)*s, stone, 0, "hex")
		if unit.enemy_type == "vent_blocker":
			for i in 4:
				var pos := Vector3(side*(0.01+0.09*i),0.18,0)*s
				suit.fit(shoulder, pos, Vector3(0.055,0.24,0.44)*s, edge)
				suit.fit(shoulder, pos + Vector3.UP*0.12*s, Vector3(0.06,0.025,0.46)*s, glow)
		else:
			suit.fit(arm, Vector3(0,-0.15,0)*s, Vector3(0.46,0.43,0.47)*s, stone, 0, "hex")
			for i in 3:
				suit.fit(arm, Vector3(0,-0.06-i*0.1,0)*s, Vector3(0.475,0.029,0.49)*s, glow, side*9, "hex")
				suit.fit(shoulder, Vector3(side*(0.06+i*0.09),0.22,0)*s, Vector3(0.08,0.38-i*0.065,0.21)*s, glow, -side*20, "blade")
	return glow
