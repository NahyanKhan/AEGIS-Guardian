extends Node

const LIME := Color("A3E635")
const TEAL := Color("14B8A6")
const AMBER := Color("F59E0B")
const INK := Color("152837")
const METER := "MEMORY USAGE (%)"
const FLAG := &"autostart_active"
var memory_pct := 20.0
var _named: Array[Node3D] = []
var _hud: Node
var _last_value := -1
var _bus: Node
var _args: Array = []


func _ready() -> void:
	var tree := get_tree()
	var scene := tree.current_scene if tree.current_scene else tree.root
	for node in scene.find_children("autostart_node_*", "Node3D", true, false):
		_track(node)
	tree.node_added.connect(_track)
	tree.node_removed.connect(_forget)
	_bus = get_node_or_null("/root/GameEvents")
	if not _bus or not _bus.has_signal("autostart_disabled"):
		_bus = tree.get_first_node_in_group("arena_event_bus")
	if _bus and _bus.has_signal("autostart_disabled"):
		for info in _bus.get_signal_list():
			if info.name == &"autostart_disabled":
				_args = info.args
				_bus.connect("autostart_disabled", _disabled)
				break


func _track(node: Node) -> void:
	if node is Node3D and node.name.begins_with("autostart_node_") and not _named.has(node):
		_named.append(node)


func _forget(node: Node) -> void:
	if node is Node3D:
		_named.erase(node)


func get_autostart_nodes() -> Array[Node3D]:
	var result: Array[Node3D] = []
	for marker in _named + get_tree().get_nodes_in_group("autostart_node"):
		if is_instance_valid(marker) and marker is Node3D and marker.is_inside_tree() and not marker.is_queued_for_deletion() and not result.has(marker):
			result.append(marker)
	return result


static func active(marker: Node3D) -> bool:
	if marker.has_method("is_autostart_active"):
		return marker.call("is_autostart_active")
	return marker.get_meta(FLAG, true)


static func set_active(marker: Node3D, enabled: bool) -> void:
	marker.set_meta(FLAG, enabled)
	if marker.has_method("set_autostart_active"):
		marker.call("set_autostart_active", enabled)


func get_active_autostart_nodes() -> Array[Node3D]:
	var result: Array[Node3D] = []
	for marker in get_autostart_nodes():
		if active(marker):
			result.append(marker)
	return result


func get_active_count() -> int:
	return get_active_autostart_nodes().size()


func get_nearest_active_node(pos: Vector3) -> Node3D:
	var nearest: Node3D
	for marker in get_active_autostart_nodes():
		if not nearest or pos.distance_squared_to(marker.global_position) < pos.distance_squared_to(nearest.global_position):
			nearest = marker
	return nearest


func activate_nodes() -> void:
	var nodes := get_autostart_nodes()
	for i in nodes.size():
		set_active(nodes[i], i < 3)


# Direct interaction and incoming map events share the same state. Never
# re-emit the event from this receiver, even when two helpers share a map.
func _disabled(id: Variant = null, _position: Variant = null) -> void:
	for marker in get_active_autostart_nodes():
		if str(id) == str(marker.name) or (id is Node and id == marker) \
				or (id is int and id == marker.name.get_slice("_", 2).to_int()) \
				or (id is Vector3 and marker.global_position.is_equal_approx(id)):
			set_active(marker, false)
			break
	get_tree().call_group("startup_hydras", "sync_autostart")


func disable(marker: Node3D) -> void:
	if not is_instance_valid(marker) or not active(marker):
		return
	var id := str(marker.name)
	var at := marker.global_position
	set_active(marker, false)
	memory_pct = maxf(0.0, memory_pct - 20.0)
	get_tree().call_group("startup_hydras", "sync_autostart")
	if is_instance_valid(_bus) and _bus.has_signal("autostart_disabled"):
		var args: Array = [&"autostart_disabled"]
		for arg in _args:
			match arg.type:
				TYPE_INT: args.append(id.get_slice("_", 2).to_int())
				TYPE_VECTOR3: args.append(at)
				TYPE_OBJECT: args.append(marker if is_instance_valid(marker) else null)
				TYPE_STRING_NAME: args.append(StringName(id))
				_: args.append(id)
		_bus.callv("emit_signal", args)


func get_memory_pressure() -> float:
	var rate := 0.0
	for unit in get_tree().get_nodes_in_group("enemies"):
		if not unit.is_queued_for_deletion() and unit.has_method("get_memory_pressure"):
			rate += unit.get_memory_pressure()
	return rate


static func find_hud(tree: SceneTree) -> Node:
	if tree.current_scene:
		for layer in tree.current_scene.find_children("*", "CanvasLayer", true, false):
			if layer.has_method("show_meter") and layer.has_method("toast"):
				return layer
	return null


func display() -> void:
	if not is_instance_valid(_hud):
		_hud = find_hud(get_tree())
		_last_value = -1
	if _hud and _last_value != roundi(memory_pct):
		_hud.set_meta("startup_meter_owner", get_instance_id())
		_hud.show_meter(METER, memory_pct, 100.0)
		_last_value = roundi(memory_pct)


func hide_meter() -> void:
	if is_instance_valid(_hud) and _hud.get_meta("startup_meter_owner", 0) == get_instance_id():
		_hud.remove_meta("startup_meter_owner")
		_hud.hide_meter(METER)
	_last_value = -1


func _exit_tree() -> void:
	hide_meter()


# Check each reservation immediately before spawning, including when multiple
# slimes finish in the same physics tick.
static func spawn_slimes(source: Node3D, factory: Node, amount: int, mini: bool) -> void:
	if not is_instance_valid(factory) or not source.is_inside_tree() or source.is_queued_for_deletion():
		return
	var root := source.get_parent() as Node3D
	if not root or root.is_queued_for_deletion():
		return
	for i in amount:
		if factory.active_count() >= factory.MAX_ACTIVE_ENEMIES:
			break
		var dir := source.global_basis.x * (-1.0 if i == 0 else 1.0)
		var at := source.global_position + dir * (1.2 if mini else 2.1)
		var child: CharacterBody3D = factory.spawn("bloat_slime", root.to_local(at), {"is_mini": mini})
		if child:
			root.add_child(child)


static func finish(color: Color, glow := false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = glow
	mat.emission = color
	mat.roughness = 0.48
	return mat
