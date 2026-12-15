extends Node

const Link := preload("res://game/autoload/AILink.gd")
const Combat := preload("res://game/combat/CombatComponent.gd")
const Hit := preload("res://game/combat/HitData.gd")
const Parts := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
const Palette := preload("res://game/characters/FactionMaterials.gd")
const RED := Color("ff2a6d")
const VIOLET := Color("9d4edd")
const MOVES := {"light": "rush", "heavy": "heavy_punish", "block": "block",
	"dodge": "dodge_back", "special": "guard_break"}
var _markers := {"orb_spawn": [], "exit_portal": []}
var hud: CanvasLayer


func _ready() -> void:
	var scene := get_tree().current_scene
	if scene:
		for node in scene.find_children("*", "", true, false):
			_track(node)
	for kind: String in _markers:
		for node in get_tree().get_nodes_in_group(kind):
			_track(node)
	get_tree().node_added.connect(_track)
	get_tree().node_removed.connect(_forget)


func _track(node: Node) -> void:
	if node is CanvasLayer and node.has_method("toast") and node.has_method("show_meter"):
		hud = node
	if node is Node3D:
		for kind: String in _markers:
			if node.is_in_group(kind) or String(node.name).begins_with(kind + "_"):
				if node not in _markers[kind]:
					_markers[kind].append(node)


func _forget(node: Node) -> void:
	if hud == node:
		hud = null
	for kind: String in _markers:
		_markers[kind].erase(node)


func _available(kind: String) -> Array[Node3D]:
	var result: Array[Node3D] = []
	for pad in _markers.get(kind, []):
		if is_instance_valid(pad) and pad.is_inside_tree() and not pad.is_queued_for_deletion():
			result.append(pad)
	return result


func get_orb_spawns() -> Array[Node3D]:
	return _available("orb_spawn")


func get_exit_portals() -> Array[Node3D]:
	return _available("exit_portal")


func get_nearest_marker(pos: Vector3, kind: String) -> Node3D:
	var best := INF
	var nearest: Node3D
	for pad in _available(kind):
		if kind == "orb_spawn" and pad.get_meta("orb_taken", false):
			continue
		var dist := pos.distance_squared_to(pad.global_position)
		if dist < best:
			best = dist
			nearest = pad
	return nearest


func toast(text: String) -> void:
	if is_instance_valid(hud):
		hud.toast(text)


static func get_link(unit: Node) -> Link:
	var service := unit.get_node_or_null("/root/AILink") as Link
	if service:
		return service
	var body := unit.get_tree().get_first_node_in_group("player")
	return body.get_node_or_null("AILink") as Link if body else null


static func strike_type(hit: Hit) -> String:
	if is_instance_valid(hit.attacker):
		var combat := hit.attacker.get_node_or_null("CombatComponent") as Combat
		if combat and combat.action == Combat.Action.SPECIAL:
			return "special"
	return "heavy" if hit.heavy else "light"


static func from_player(hit: Hit) -> bool:
	return not is_instance_valid(hit.attacker) or hit.attacker.is_in_group("player")


static func finish_rig(root: Node3D) -> void:
	var shell := Palette._material("141125", false)
	var trim := Palette._material("452770", false)
	var red := Palette._material("ff2a6d", true)
	var violet := Palette._material("9d4edd", true)
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if not part.mesh:
			continue
		if part.material_override is StandardMaterial3D:
			var old := part.material_override as StandardMaterial3D
			part.material_override = red if old.emission_enabled else trim
			continue
		for i in part.mesh.get_surface_count():
			var mat := part.get_active_material(i) as StandardMaterial3D
			var bright := mat != null and mat.emission_enabled
			part.set_surface_override_material(i, (red if i % 2 == 0 else violet) if bright else (shell if i % 2 == 0 else trim))


static func orb(parent: Node3D, at: Vector3) -> MeshInstance3D:
	var sphere := SphereMesh.new()
	sphere.radial_segments = 12
	sphere.rings = 6
	sphere.radius = 0.24
	sphere.height = 0.48
	var core := MeshInstance3D.new()
	core.mesh = sphere
	core.material_override = Parts.material(Color("55eeff"))
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(core)
	core.position = at
	var rim := Parts.ring(core, 0.34, VIOLET)
	rim.position = Vector3.ZERO
	rim.rotation.x = PI / 4
	return core
