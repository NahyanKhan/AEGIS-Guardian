extends "res://game/enemies/BossBase.gd"

const Battery := preload("res://game/enemies/battery/BatteryMarkerHelper.gd")
const Parts := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
var markers := Battery.new()
var battery_pct: float:
	get: return markers.battery_pct
	set(value): markers.battery_pct = clampf(value,0.0,100.0)
var exposed_left := 0.0
var shield := false
var tethers: Dictionary[int, MeshInstance3D] = {}
var _core := Battery.finish(Battery.GOLD,true)


func _ready() -> void:
	super()
	add_child(markers)
	Battery.Cover.guard_contacts(self)
	boss_phase_changed.connect(_phase)
	markers.activated.connect(sync_pads)
	_build_wings()
	if not has_meta("lineup"):
		markers.display()
	_update_visuals()


func _build_wings() -> void:
	var suit := Parts.Plating.new(self)
	var chest := suit.socket("Chest")
	var red := Battery.finish(Color("961131"))
	var dark := Battery.finish(Color("270e26"))
	var gold := Battery.finish(Battery.GOLD,true)
	Battery.paint(_mesh, enemy_def.primary_color if enemy_def else Color("5d091d"))
	for s: int in [-1,1]:
		var wing := Node3D.new()
		chest.add_child(wing)
		wing.position = Vector3(s*0.58,0.2,0.46)
		wing.rotation.z = deg_to_rad(-s*31.0)
		suit.fit(wing,Vector3(s*0.63,0.23,0),Vector3(1.9,0.49,0.56),dark,s*53)
		for i in 4:
			var x := s*(0.14+0.39*i)
			var y := 0.15+i*0.38
			suit.fit(wing,Vector3(x,y,0),Vector3(0.42,1.65,0.42),red,0,"blade")
			suit.fit(wing,Vector3(x,y,-0.23),Vector3(0.12,1.13,0.07),gold,0,"blade")
			suit.fit(wing,Vector3(x,y-0.63,0),Vector3(0.37,0.46,0.4),dark,0,"hex")
		suit.fit(suit.socket("Head"),Vector3(s*0.34,0.38,0),Vector3(0.22,0.93,0.28),gold,-s*26,"blade")
	suit.fit(chest,Vector3(0,0,-0.7),Vector3(0.95,0.95,0.34),red,45)
	suit.fit(chest,Vector3(0,0,-0.91),Vector3(0.72,0.72,0.16),dark,45)
	for i in 3:
		suit.fit(chest,Vector3(0,0.23-i*0.23,-1.01),Vector3(0.41 if i != 1 else 0.75,0.14,0.08),_core)
	tag.position.y += 1.18
	tag.pixel_size = 0.006


func _phase(_id: String, next: int) -> void:
	exposed_left = 0.0
	shield = next == 2
	if shield:
		for pad in markers.get_charge_nodes():
			Battery.set_charged(pad,false)
		sync_pads()
	else:
		_unlink()
		_summon.call_deferred()
	_update_visuals()


func _summon() -> void:
	var root := get_parent() as Node3D
	if not root or not is_instance_valid(factory) or is_queued_for_deletion() or state == State.REBOOTING:
		return
	for side: int in [-1,1]:
		if factory.active_count() >= factory.MAX_ACTIVE_ENEMIES:
			break
		var at := global_position + global_basis.x * side * 2.1
		var add: CharacterBody3D = factory.spawn("drain_wraith", root.to_local(at))
		if add:
			root.add_child(add)


func sync_pads() -> void:
	if not shield or state == State.REBOOTING:
		return
	var drained := markers.get_drained_nodes()
	# A chamber can disappear between physics frames. Never key a typed
	# dictionary by a pad object that may already have been freed.
	for id in tethers.keys():
		if not is_instance_id_valid(id) or not drained.has(instance_from_id(id)):
			Battery.sever(tethers[id])
			tethers.erase(id)
	for pad in drained:
		var id := pad.get_instance_id()
		if not tethers.has(id):
			tethers[id] = Battery.beam(self)
	if drained.is_empty():
		shield = false
		exposed_left = 8.0
		var hud := Battery.find_hud(get_tree())
		if hud:
			hud.toast("SIPHON BROKEN — POWER VAMPIRE EXPOSED!",1.8)


func _physics_process(delta: float) -> void:
	if state == State.REBOOTING:
		return
	exposed_left = maxf(0.0, exposed_left-delta)
	sync_pads()
	markers.drain(delta, 4.0 if phase == 3 else (2.5 if shield else 0.0))
	super(delta)
	for id in tethers:
		var pad := instance_from_id(id) as Node3D
		if pad:
			Battery.link(tethers[id],global_position+Vector3.UP*1.95,pad.global_position+Vector3.UP*0.13,0.075)


func _receive(hit: Hit) -> void:
	if state == State.REBOOTING or transition > 0.0 or hit.evaded:
		return
	sync_pads()
	if shield:
		hit.damage *= 0.35
	elif exposed_left > 0.0:
		hit.damage *= 1.6
	elif phase == 3 and battery_pct >= 45.0:
		hit.damage *= 1.85
	super(hit)


func _attack(_power: bool) -> void:
	var distance := global_position.distance_to(player.global_position)
	_sweep.set_deferred("size", Vector3(2.6,1.8,2.4))
	_windup("Siphon Lunge",damage,windup,true,0.0,clampf(distance-1.0,0.4,4.0))


func _signature(_dist: float) -> void:
	if not Battery.Cover.sees(self,player.global_position):
		special_wait = 0.4
		return
	var start := global_position + Vector3.UP
	var query := PhysicsRayQueryParameters3D.create(start,start-global_basis.z*11.0,1)
	var wall := get_world_3d().direct_space_state.intersect_ray(query)
	var length := start.distance_to(wall.position) if wall else 11.0
	_windup("Energy Beam",damage,0.81,true)
	_lane(length,1.25)
	_sweep.set_deferred("size",Vector3(1.25,1.8,length))
	$Hitbox/Shape.set_deferred("position",Vector3(0,0.9,-length*0.5))


func _advance_attack() -> void:
	var was_striking := striking
	super()
	if not was_striking and striking:
		battery_pct -= 6.0 if move_name == "Energy Beam" else 3.0
		markers.display()


func _update_visuals() -> void:
	super()
	Battery.size_badge(tag)
	if move_name == "Energy Beam":
		_beam.visible = true
		_beam.position.y = 0.95 if striking else 0.045
		_beam.scale.y = 0.43 if striking else 0.035
	var open := exposed_left > 0.0 or (phase == 3 and battery_pct >= 45.0)
	tag.modulate = Battery.CYAN if open else Battery.GOLD
	_core.albedo_color = tag.modulate
	_core.emission = tag.modulate
	if shield:
		tag.text = "[⚡ SIPHONING — RECLAIM CHARGE NODES]\nDRAIN SHIELD   /   %d LEFT" % tethers.size()
	elif exposed_left > 0.0:
		tag.text = "◇ EXPOSED   ×1.6   %.1fs" % exposed_left
	elif phase == 3:
		tag.text = "◇ OVERLOADED   ×1.85" if open else "▲ OVERDRAW   /   CHARGE TO 45%"
	else:
		tag.text = "POWER VAMPIRE   /   " + (move_name.to_upper() if move_name else "HUNTING")


func _unlink() -> void:
	for link in tethers.values():
		Battery.sever(link)
	tethers.clear()


func _reboot() -> void:
	_unlink()
	markers.hide_meter()
	super()


func _exit_tree() -> void:
	if is_instance_valid(_mesh):
		_mesh.material_overlay = null
	_unlink()
