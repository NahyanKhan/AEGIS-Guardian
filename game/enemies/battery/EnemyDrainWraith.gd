extends "res://game/enemies/EnemyBase.gd"

const Battery := preload("res://game/enemies/battery/BatteryMarkerHelper.gd")
const Parts := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
var markers := Battery.new()
var tether: MeshInstance3D
var target: Node3D
var _lockout := 0.0
var _hover := 0.0
var _floor_y := 0.0
var _rate := 6.0
var _pressure := 5.0


func _ready() -> void:
	super()
	add_child(markers)
	if enemy_def:
		_rate = enemy_def.extra_params.energy_drain
		_pressure = enemy_def.extra_params.pressure
	Battery.Cover.guard_contacts(self)
	_floor_y = animator.get_parent().position.y
	var suit := Parts.Plating.new(self)
	var ink := Battery.finish(Color("251e58"))
	var lamp := Battery.finish(Battery.GOLD, true)
	Battery.paint(_mesh, enemy_def.primary_color if enemy_def else Color("1a143c"))
	var back := suit.socket("Chest")
	for s: int in [-1,1]:
		suit.fit(back,Vector3(s*0.32,0.03,0.11),Vector3(0.33,0.88,0.36),ink,-s*24,"blade")
		suit.fit(back,Vector3(s*0.42,0.25,-0.09),Vector3(0.06,0.39,0.06),lamp,-s*24)
		suit.fit(back,Vector3(s*0.22,-0.43,0.17),Vector3(0.23,0.87,0.25),ink,s*18,"blade")
		suit.fit(suit.socket("LowerArm",s),Vector3(0,-0.22,-0.08),Vector3(0.08,0.54,0.13),lamp,0,"blade")
	suit.fit(back,Vector3(0,0,-0.23),Vector3(0.22,0.22,0.1),lamp,45)
	tag.position.y += 0.28
	tag.pixel_size = 0.006
	_update_visuals()


func _physics_process(delta: float) -> void:
	if state == State.REBOOTING:
		return
	super(delta)
	_hover += delta * 5.0
	animator.get_parent().position.y = _floor_y + 0.18 + 0.06*sin(_hover)
	_lockout = maxf(0.0, _lockout - delta)
	if _lockout > 0.0 or state == State.STAGGER or impulse.length_squared() > 0.1:
		_cut()
		return
	if tether and (not is_instance_valid(target) or not target.is_inside_tree() or target.is_queued_for_deletion() \
			or global_position.distance_to(target.global_position) > 9.5 or (target != player and not Battery.charged(target))):
		_cut()
		return
	if not tether:
		var best := 7.5
		if is_instance_valid(player) and global_position.distance_to(player.global_position) <= best and Battery.Cover.sees(self, player.global_position):
			target = player
		else:
			for pad in markers.get_charged_nodes():
				var dist := global_position.distance_to(pad.global_position)
				if dist <= best and Battery.Cover.clear_path(self, global_position + Vector3.UP, pad.global_position + Vector3.UP*0.12):
					best = dist
					target = pad
		if not target:
			return
		tether = Battery.beam(self)
	var end := target.global_position + Vector3.UP*(1.0 if target == player else 0.12)
	if not Battery.link(tether, global_position + Vector3.UP, end, 0.052):
		_cut()
	elif is_instance_valid(player) and "stats" in player and player.stats:
		player.stats.add_energy(-_rate*delta)


func get_battery_pressure() -> float:
	return _pressure if tether and hp > 0.0 else 0.0


func _cut() -> void:
	Battery.sever(tether)
	tether = null
	target = null


func _on_hit(hit: Hit, rear: bool) -> void:
	super(hit, rear)
	if hit.knockback > 0.0 or state == State.STAGGER:
		_lockout = 0.6
		_cut()


func _update_visuals() -> void:
	super()
	Battery.size_badge(tag)
	tag.modulate = Battery.GOLD if tether else Color("b8aaff")
	tag.text = "DRAIN WRAITH   %d HP" % ceili(hp) + ("\n[⚡ SIPHONING]" if tether else "")


func _reboot() -> void:
	_cut()
	super()


func _exit_tree() -> void:
	if is_instance_valid(_mesh):
		_mesh.material_overlay = null
	_cut()
