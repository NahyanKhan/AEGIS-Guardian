extends "res://game/enemies/EnemyBase.gd"

const Vault := preload("res://game/enemies/npu/NpuMarkerHelper.gd")
@onready var markers := Vault.new()
var carrying := false
var _source: Node3D
var _orb: MeshInstance3D
var _escaped := false
var _carry_speed := 5.0


func _ready() -> void:
	super()
	add_child(markers)
	if enemy_def:
		_carry_speed = enemy_def.extra_params.carry_speed
	var rig := animator.get_parent() as Node3D
	Vault.finish_rig(rig)
	var suit := Vault.Parts.Plating.new(self)
	var red := Vault.Parts.material(Vault.RED)
	var violet := Vault.Parts.material(Vault.VIOLET)
	var spine := suit.socket("Chest")
	suit.fit(spine, Vector3(0,0.04,0.23), Vector3(0.6,0.56,0.38), suit.navy, 0, "hex")
	for side: int in [-1, 1]:
		suit.fit(spine, Vector3(side * 0.24,0.08,0.42), Vector3(0.08,0.48,0.15), violet, -side * 12)
		var claw := suit.socket("LowerArm", side)
		suit.fit(claw, Vector3(0,-0.25,-0.08), Vector3(0.14,0.48,0.16), red, 165, "blade")
	_orb = Vault.orb(spine, Vector3(0,0.28,0.51))
	_orb.hide()
	rig.rotation.x = -0.18


func _pickup(pad: Node3D) -> void:
	_source = pad
	pad.set_meta("orb_taken", true)
	if pad.has_method("set_orb_visible"):
		pad.call("set_orb_visible", false)
	carrying = true
	speed = _carry_speed
	_orb.show()
	var link := Vault.get_link(self)
	if link:
		link.announce_intent(eid, neural_intent())


func _release() -> void:
	carrying = false
	if is_instance_valid(_source):
		_source.set_meta("orb_taken", false)
		if _source.has_method("set_orb_visible"):
			_source.call("set_orb_visible", true)
	_source = null


func _resolve(saved: bool) -> void:
	_orb.hide()
	if saved:
		_release()
	else:
		_escaped = true
		carrying = false
		remove_from_group("enemies")
		set_physics_process(false)
		queue_free()
	var event := &"orb_saved" if saved else &"orb_stolen"
	var bus := get_node_or_null("/root/GameEvents")
	if bus and bus.has_signal(event):
		bus.emit_signal(event)
	markers.toast("DATA ORB SAVED — KEPT LOCAL!" if saved else "CLOUD LEECH EXFILTRATED DATA — PRIVACY -1!")


func _pursue(dist: float, toward: Vector3) -> void:
	var goal := markers.get_nearest_marker(global_position, "exit_portal" if carrying else "orb_spawn")
	if goal:
		var gap := goal.global_position - global_position
		gap.y = 0
		if gap.length() <= 1.1:
			if carrying:
				_resolve(false)
			else:
				_pickup(goal)
			return
		heading = _path(goal.global_position) * speed
	else:
		var tangent := Vector3(toward.z, 0, -toward.x)
		heading = (tangent + toward * clampf((dist - 12.0) * 0.35, -1, 1)).normalized() * speed
		if is_on_wall():
			heading = heading.slide(get_wall_normal())
	_face(heading)


func neural_intent() -> String:
	return "keep_distance" if carrying else "rush"


func _update_visuals() -> void:
	super()
	tag.text = ("◆ DATA ORB  /  ESCAPING" if carrying else "◇ SEEKING ORB") + "   %d HP" % ceili(hp)


func _receive(hit: Hit) -> void:
	if not _escaped:
		super(hit)


func _reboot() -> void:
	if carrying:
		_resolve(true)
	super()


func _exit_tree() -> void:
	if carrying:
		_release()
