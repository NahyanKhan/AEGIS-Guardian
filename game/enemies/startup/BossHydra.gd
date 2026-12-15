extends "res://game/enemies/BossBase.gd"

const Startup := preload("res://game/enemies/startup/StartupMarkerHelper.gd")
const Parts := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
var markers := Startup.new()
var active_nodes := 0
var exposed_left := 0.0
var _heads: Array[StandardMaterial3D] = []
var _core: StandardMaterial3D
var _followup := false
var _scan := 0.0
var _pressure := 0.0


func _ready() -> void:
	super()
	add_child(markers)
	if not has_meta("lineup"):
		add_to_group("startup_hydras")
	boss_phase_changed.connect(_phase)
	_build_heads()
	active_nodes = markers.get_active_count()
	if not has_meta("lineup"):
		markers.display()
	_update_visuals()


func _build_heads() -> void:
	var suit := Parts.Plating.new(self)
	var back := suit.socket("Chest")
	var dark := Startup.finish(Startup.INK)
	var teal := Startup.finish(Startup.TEAL)
	_core = Startup.finish(Startup.AMBER, true)
	for i in 3:
		var s := i - 1
		var head := Node3D.new()
		back.add_child(head)
		head.position = Vector3(s*1.36,1.75-abs(s)*0.49,0.24)
		head.rotation.z = -s*0.18
		var light := Startup.finish(Startup.LIME, true)
		_heads.append(light)
		suit.fit(back, head.position*0.5, Vector3(0.42,head.position.length()+0.28,0.48), teal, -s*48)
		suit.fit(head, Vector3.ZERO, Vector3(1.20,0.98,0.92), dark, 0, "hex")
		suit.fit(head, Vector3(0,-0.24,-0.3), Vector3(0.77,0.25,0.62), teal)
		suit.fit(head, Vector3(0,0,-0.49), Vector3(0.83,0.15,0.08), light)
		for side: int in [-1,1]:
			suit.fit(head, Vector3(side*0.25,-0.35,-0.57), Vector3(0.1,0.23,0.12), light, 180, "blade")
			suit.fit(head,Vector3(side*0.31,0.42,0),Vector3(0.17,0.38,0.24),light,-side*24,"blade")
	for s: int in [-1,1]:
		var shoulder := suit.socket("UpperArm", s)
		for i in 3:
			var plate := Vector3(s*(0.12+0.08*i),0.36-i*0.22,0)
			suit.fit(shoulder, plate, Vector3(0.98,0.32,0.95), dark, -s*17)
			suit.fit(shoulder, plate + Vector3.FORWARD*0.48, Vector3(0.72,0.075,0.05), _core, -s*17)
		var arm := suit.socket("LowerArm",s)
		suit.fit(arm,Vector3(0,-0.22,-0.18),Vector3(0.85,1.12,0.81),teal,0,"hex")
		suit.fit(arm,Vector3(0,-0.22,-0.6),Vector3(0.18,0.71,0.04),_core)
	suit.fit(back,Vector3(0,0,-0.65),Vector3(1.24,1.24,0.34),dark,45)
	suit.fit(back,Vector3(0,0,-0.85),Vector3(0.81,0.81,0.12),_core,45)
	suit.fit(back,Vector3(0,0,-0.93),Vector3(0.42,0.42,0.08),dark,45)
	tag.position.y += 1.42
	tag.pixel_size = 0.0068


func _phase(_id: String, next: int) -> void:
	_followup = false
	exposed_left = 0.0
	_heads[3-next].emission_enabled = false
	_heads[3-next].albedo_color = Startup.INK
	markers.activate_nodes()
	active_nodes = markers.get_active_count()
	markers.memory_pct = maxf(markers.memory_pct, 65.0 if next == 2 else 90.0)
	if active_nodes == 0:
		_expose()
	markers.display()
	_update_visuals()
	if next == 3:
		_summon.call_deferred()


func _summon() -> void:
	if state != State.REBOOTING:
		Startup.spawn_slimes(self, factory, 2, false)


func _expose() -> void:
	if phase == 2:
		exposed_left = 8.0
	else:
		markers.memory_pct = minf(45.0, markers.memory_pct)
	var hud := Startup.find_hud(get_tree())
	if hud:
		hud.toast("AUTOSTART DISABLED — HYDRA EXPOSED!", 1.8)


func sync_autostart() -> void:
	if state == State.REBOOTING or is_queued_for_deletion():
		return
	var count := markers.get_active_count()
	if count == active_nodes:
		return
	if count < active_nodes:
		markers.memory_pct = maxf(0.0, markers.memory_pct - 20.0*(active_nodes-count))
	active_nodes = count
	if count == 0 and phase >= 2:
		_expose()
	elif count > 0:
		exposed_left = 0.0
	markers.display()
	_update_visuals()


func _physics_process(delta: float) -> void:
	if state == State.REBOOTING:
		return
	_scan -= delta
	if _scan <= 0.0:
		_pressure = markers.get_memory_pressure()
		_scan = 0.1
	exposed_left = maxf(0.0, exposed_left - delta)
	sync_autostart()
	# PackedFloat32Array stores 0.66 slightly high. Keep the ceiling at 297 HP.
	var ceiling := max_hp * snappedf(thresholds[0], 0.000001)
	if phase == 2 and active_nodes > 0 and hp < ceiling:
		hp = minf(ceiling, hp + 6.0 * delta)
		boss_hp_changed.emit(enemy_type, hp, max_hp)
	var rate := 10.0 if phase == 3 else 2.0 + active_nodes
	var limit := 54.0 if phase == 3 and active_nodes == 0 else 100.0
	markers.memory_pct = minf(limit, markers.memory_pct + (rate + _pressure)*delta)
	markers.display()
	super(delta)


func _receive(hit: Hit) -> void:
	if state == State.REBOOTING or transition > 0.0 or hit.evaded:
		return
	sync_autostart()
	if phase == 2:
		if active_nodes > 0:
			hit.damage *= 0.40
		elif exposed_left > 0.0:
			hit.damage *= 1.6
	elif phase == 3 and active_nodes == 0:
		hit.damage *= 1.85
	super(hit)


func _attack(_power: bool) -> void:
	_followup = true
	_windup("Process Sweep", damage, windup, true, 3.5)


func _signature(_dist: float) -> void:
	_followup = false
	_windup("Memory Spike", damage, 0.83, true, 6.3)


func _advance_attack() -> void:
	var spike := move_name == "Memory Spike" and not striking
	super()
	if spike and striking:
		var fx := FX.get_for_scene(get_tree())
		if fx:
			fx.play_wave(global_position, Startup.LIME, 6.3, 0.45)
		markers.memory_pct = minf(54.0 if phase == 3 and active_nodes == 0 else 100.0, markers.memory_pct + 12.0)
		markers.display()


func _finish_attack() -> void:
	if _followup:
		_followup = false
		_windup("Process Slam", damage, 0.46, true, 3.9)
	else:
		super()


func _update_visuals() -> void:
	super()
	var vulnerable := exposed_left > 0.0 or (phase == 3 and active_nodes == 0)
	tag.modulate = Startup.LIME if vulnerable else Startup.AMBER
	_core.albedo_color = tag.modulate
	_core.emission = tag.modulate
	if vulnerable:
		tag.text = "[◇ HYDRA EXPOSED]   " + ("×1.85" if phase == 3 else "×1.6   %.1fs" % exposed_left)
	elif phase == 2 and active_nodes > 0:
		tag.text = "[▲ REGEN ACTIVE — DISABLE AUTOSTART]   %d" % active_nodes
	elif phase == 3:
		tag.text = "[▲ MEMORY SURGE]   %d ONLINE" % active_nodes
	else:
		tag.text = "STARTUP HYDRA   /   " + (move_name.to_upper() if move_name else "PROCESSING")


func _reboot() -> void:
	markers.hide_meter()
	remove_from_group("startup_hydras")
	for lamp in _heads:
		lamp.emission_enabled = false
		lamp.albedo_color = Startup.INK
	super()
