extends Node

signal activated
const Cover := preload("res://game/enemies/final/FinalMarkerHelper.gd")
const GOLD := Color("ffbc22")
const CYAN := Color("43ffff")
const METER := "BATTERY (%)"
var battery_pct := 80.0
var monitoring := false
var _sending := false
var _named: Array[Node3D] = []
var _hud: Node
var _last_value := -1
var _bus: Node



func _ready() -> void:
	var tree := get_tree()
	var scene := tree.current_scene if tree.current_scene else tree.root
	for node in scene.find_children("charge_node_*", "Node3D", true, false):
		_track(node)
	tree.node_added.connect(_track)
	tree.node_removed.connect(_forget)
	_bus = get_node_or_null("/root/GameEvents")
	if not _bus:
		_bus = tree.get_first_node_in_group("arena_event_bus")
	if _bus and _bus.has_signal("charge_node_activated"):
		_bus.connect("charge_node_activated", _external)


func _track(node: Node) -> void:
	if node is Node3D and node.name.begins_with("charge_node_") and not _named.has(node):
		_named.append(node)


func _forget(node: Node) -> void:
	if node is Node3D:
		_named.erase(node)


func get_charge_nodes() -> Array[Node3D]:
	var result: Array[Node3D] = []
	for marker in _named + get_tree().get_nodes_in_group("charge_node"):
		if is_instance_valid(marker) and marker is Node3D and marker.is_inside_tree() and not marker.is_queued_for_deletion() and not result.has(marker):
			result.append(marker)
	return result


static func charged(marker: Node3D) -> bool:
	if marker.has_method("is_charged"):
		return marker.call("is_charged")
	return marker.get_meta("charged", true)


static func set_charged(marker: Node3D, value: bool) -> void:
	marker.set_meta("charged", value)
	if marker.has_method("set_charged"):
		marker.call("set_charged", value)


func get_charged_nodes() -> Array[Node3D]:
	return get_charge_nodes().filter(charged)


func get_drained_nodes() -> Array[Node3D]:
	return get_charge_nodes().filter(func(m: Node3D) -> bool: return not charged(m))


func get_nearest_node(pos: Vector3) -> Node3D:
	var nearest: Node3D
	for marker in get_charge_nodes():
		if not nearest or pos.distance_squared_to(marker.global_position) < pos.distance_squared_to(nearest.global_position):
			nearest = marker
	return nearest


# Only the meter owner accepts map events. Direct activation and the map
# callback share one credit, including the last pad that breaks the shield.
func _external(id: Variant = null, _extra: Variant = null) -> void:
	if not monitoring or _sending:
		return
	for marker in get_charge_nodes():
		if str(id) == str(marker.name) or (id is Node and id == marker) \
				or (id is int and id == marker.name.get_slice("_", 2).to_int()) \
				or (id is Vector3 and marker.global_position.is_equal_approx(id)):
			activate(marker, false)
			return


func activate(marker: Node3D, announce := true) -> void:
	if _sending or not is_instance_valid(marker):
		return
	_sending = true
	set_charged(marker, true)
	battery_pct = minf(100.0, battery_pct + 25.0)
	activated.emit()
	display()
	if announce:
		_publish("charge_node_activated", marker)
	_publish("battery_recharged", marker)
	_sending = false


func _publish(event: String, marker: Node3D) -> void:
	if not is_instance_valid(_bus) or not _bus.has_signal(event) or not is_instance_valid(marker):
		return
	for info in _bus.get_signal_list():
		if info.name != event:
			continue
		var args: Array = [event]
		for arg in info.args:
			match arg.type:
				TYPE_INT: args.append(25 if event == "battery_recharged" else marker.name.get_slice("_", 2).to_int())
				TYPE_FLOAT: args.append(25.0)
				TYPE_VECTOR3: args.append(marker.global_position)
				TYPE_OBJECT: args.append(marker)
				TYPE_STRING_NAME: args.append(marker.name)
				_: args.append(str(marker.name))
		_bus.callv("emit_signal", args)
		return


func drain(delta: float, base := 0.0) -> void:
	var rate := base
	for unit in get_tree().get_nodes_in_group("enemies"):
		if not unit.is_queued_for_deletion() and unit.has_method("get_battery_pressure"):
			rate += unit.get_battery_pressure()
	battery_pct = maxf(0.0, battery_pct - rate * delta)
	display()


static func find_hud(tree: SceneTree) -> Node:
	if tree.current_scene:
		for layer in tree.current_scene.find_children("*", "CanvasLayer", true, false):
			if layer.has_method("show_meter") and layer.has_method("toast"):
				return layer
	return null


func display() -> void:
	monitoring = true
	if not is_instance_valid(_hud):
		_hud = find_hud(get_tree())
		_last_value = -1
	if _hud and _last_value != roundi(battery_pct):
		_hud.set_meta("battery_meter_owner", get_instance_id())
		_hud.show_meter(METER, battery_pct, 100.0)
		_last_value = roundi(battery_pct)


func hide_meter() -> void:
	monitoring = false
	if is_instance_valid(_hud) and _hud.get_meta("battery_meter_owner", 0) == get_instance_id():
		_hud.remove_meta("battery_meter_owner")
		_hud.hide_meter(METER)
	_last_value = -1


func _exit_tree() -> void:
	hide_meter()


static func finish(color: Color, glow := false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = glow
	mat.emission = color
	mat.roughness = 0.48
	return mat



static func paint(body: MeshInstance3D, color: Color) -> void:
	var shell := finish(color)
	for i in body.mesh.get_surface_count():
		var mat := body.get_active_material(i) as StandardMaterial3D
		if not mat or not mat.emission_enabled:
			body.set_surface_override_material(i, shell)


static func beam(parent: Node3D) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var tube := CylinderMesh.new()
	tube.height = 1.0
	tube.radial_segments = 8
	tube.rings = 0
	part.mesh = tube
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.material_override = finish(GOLD, true)
	part.top_level = true
	part.hide()
	parent.add_child(part)
	return part


static func link(part: MeshInstance3D, start: Vector3, end: Vector3, width: float) -> bool:
	if Cover.clear_path(part, start, end):
		Cover.span(part, start, end, width)
		return true
	part.hide()
	return false


static func sever(part: MeshInstance3D) -> void:
	if is_instance_valid(part):
		part.hide()
		part.queue_free()



static func size_badge(label: Label3D) -> void:
	var camera := label.get_viewport().get_camera_3d()
	if camera:
		var distance := label.global_position.distance_to(camera.global_position)
		label.pixel_size = clampf(distance * 0.00071, 0.004, 0.013)
