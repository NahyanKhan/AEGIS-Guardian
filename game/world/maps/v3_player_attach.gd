extends Node3D

# The v2 controller lives in game/player, but its packed scene is at project root.
const PLAYER := "res://Player.tscn"
var body: CharacterBody3D
var camera: Camera3D
var _spawn: Marker3D
var _hub: Camera3D
var _owned: CharacterBody3D
var _overhead: Camera3D
var _previous_mode: ProcessMode
var _previous_visible: bool
var _previous_input: bool
var _pivot_mode: ProcessMode
var _locked := false


func attach(marker: Marker3D, hub_camera: Camera3D = null) -> void:
	_spawn = marker
	_hub = hub_camera
	name = "PlayerAttachment"
	var map := hub_camera.get_parent() if hub_camera else marker.get_parent()
	map.add_child(self)
	var tree := get_tree()
	var existing := tree.get_first_node_in_group("player") as Node3D
	if not existing:
		existing = tree.root.find_child("Player", true, false) as Node3D
	if not existing:
		_owned = (load(PLAYER) as PackedScene).instantiate()
		_owned.position = to_local(marker.global_position)
		if DisplayServer.get_name() == "headless":
			_owned.disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE
			_owned.process_mode = Node.PROCESS_MODE_DISABLED
		add_child(_owned)
		existing = _owned
	_bind(existing)
	tree.node_added.connect(_added)


func _added(node: Node) -> void:
	# An external controller can arrive after the map has already loaded.
	if _owned and node is Node3D and (node.name == "Player" or node.is_in_group("player")):
		_handoff.call_deferred(node)


func _handoff(node: Node3D) -> void:
	if not is_inside_tree() or not _owned or not is_instance_valid(node) or not node.is_inside_tree():
		return
	_owned.free()
	_owned = null
	_bind(node)


func _bind(node: Node3D) -> void:
	node.global_position = _spawn.global_position
	body = node as CharacterBody3D
	var cameras := node.find_children("*", "Camera3D", true, false)
	camera = cameras.front() if not cameras.is_empty() else null
	if body:
		_previous_mode = body.process_mode
		_previous_visible = body.visible
		_previous_input = body.is_processing_unhandled_input()
		var pivot := body.get_node_or_null("CameraPivot")
		if pivot:
			_pivot_mode = pivot.process_mode
			if _hub:
				pivot.process_mode = Node.PROCESS_MODE_DISABLED
		body.set_process_unhandled_input(_previous_input and not _hub)
		body.show()
		body.velocity = Vector3.ZERO
	if _hub:
		_hub.make_current()
	elif camera:
		camera.make_current()
	lock(_locked)


func reset() -> void:
	if is_instance_valid(body):
		body.global_position = _spawn.global_position
		body.velocity = Vector3.ZERO
		body.show()
	lock(false)


func lock(value: bool) -> void:
	_locked = value
	if is_instance_valid(body):
		body.process_mode = Node.PROCESS_MODE_DISABLED if value else _previous_mode
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if value or _hub else Input.MOUSE_MODE_CAPTURED


func tactical(enabled: bool) -> void:
	if enabled:
		if not _overhead:
			_overhead = Camera3D.new()
			_overhead.projection = Camera3D.PROJECTION_ORTHOGONAL
			_overhead.size = 65
			add_child(_overhead)
		_overhead.position = Vector3(0, 76, 47)
		_overhead.look_at(global_position)
		_overhead.make_current()
	elif camera:
		camera.make_current()


func _exit_tree() -> void:
	# Owned Player is a child and leaves with this attachment. Restore borrowed state.
	if is_instance_valid(body) and body != _owned:
		body.process_mode = _previous_mode
		body.visible = _previous_visible
		body.set_process_unhandled_input(_previous_input)
		var pivot := body.get_node_or_null("CameraPivot")
		if pivot:
			pivot.process_mode = _pivot_mode
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
