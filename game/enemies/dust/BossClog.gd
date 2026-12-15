extends "res://game/enemies/BossBase.gd"

const Dust := preload("res://game/enemies/dust/DustMarkerHelper.gd")
const Parts := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
const METER := "AIRFLOW CLOG (%)"
var dust_shield := false
var shield_hits := 0
var exposed_left := 0.0
var clog_ratio := 0.0
var _reseeding := 0.0
var _dust := Dust.new()
var _hud: Node
var _poll := 0.0
var _last_pct := -1
var _rotor: Node3D
var _shield: Node3D
var _core: StandardMaterial3D


func _ready() -> void:
	super()
	add_child(_dust)
	_filter()
	boss_phase_changed.connect(_phase)
	if not has_meta("lineup"):
		_meter()
	_update_visuals()


func _filter() -> void:
	var suit := Parts.Plating.new(self)
	var chest := suit.socket("Chest")
	var lint := Dust.finish(Dust.SAND)
	var iron := Dust.finish(Color("413a35"))
	var straw := Dust.finish(Color("937353"))
	var glow := Dust.finish(Dust.GOLD, true)
	_core = Dust.finish(Dust.CYAN, true)
	for s: int in [-1, 1]:
		var arm := suit.socket("UpperArm", s)
		for i in 6:
			Dust.tuft(arm, Vector3(s*(0.16+i*0.08),0.28,0), Vector3(0.42,1.27-i*0.11,1.14), lint if i%2 else straw, s*0.42)
		suit.fit(chest, Vector3(s*0.81,0.52,0.24), Vector3(0.52,1.76,0.63), iron, -s*14)
		for i in 4:
			suit.fit(chest, Vector3(s*(0.88+i*0.046),0.72+i*0.18,-0.11), Vector3(0.42,0.07,0.1), glow, -s*14)
	suit.fit(chest, Vector3(0,0,-0.54), Vector3(1.68,1.66,0.5), iron, 0, "hex")
	suit.fit(chest, Vector3(0,0,-0.81), Vector3(1.43,1.43,0.09), glow, 0, "hex")
	_rotor = Node3D.new()
	chest.add_child(_rotor)
	_rotor.position.z = -0.9
	_shield = Node3D.new()
	_rotor.add_child(_shield)
	for i in 10:
		var a := TAU*i/10.0
		var offset := Vector3(cos(a), sin(a), 0)
		Parts.plate(_rotor, offset * 0.48, Vector3(0.5,0.19,0.085), iron, rad_to_deg(a)+27)
		Dust.tuft(_shield, offset*0.43 + Vector3.FORWARD*0.15, Vector3(0.73,0.49,0.37), lint if i%2 else straw, a)
	suit.fit(chest, Vector3(0,0,-0.99), Vector3(0.55,0.55,0.12), _core, 45)
	tag.position.y += 0.54
	tag.pixel_size = 0.006


func _phase(_id: String, next: int) -> void:
	dust_shield = next == 2
	shield_hits = 0
	exposed_left = 0.0
	_reseeding = 2.8
	_meter()
	_update_visuals()
	if next == 2:
		_summon.call_deferred()


func _summon() -> void:
	if not is_instance_valid(factory) or not is_inside_tree() or state == State.REBOOTING or phase != 2:
		return
	for s: int in [-1, 1]:
		if factory.active_count() >= factory.MAX_ACTIVE_ENEMIES:
			break
		var point := global_position + global_basis.x * (s * 2.1)
		var bunny: CharacterBody3D = factory.spawn("dust_bunny", get_parent().to_local(point))
		if bunny:
			get_parent().add_child(bunny)


func on_air_blast(_origin: Vector3, _dir: Vector3, _force: float) -> void:
	_meter()
	if not dust_shield or transition > 0:
		return
	shield_hits += 1
	var cleared_nearby := false
	for pile in _dust.get_dust_piles():
		if not Dust.active(pile) and global_position.distance_to(pile.global_position) <= 5.0:
			cleared_nearby = true
			break
	if shield_hits >= 2 or cleared_nearby:
		dust_shield = false
		exposed_left = 7.0
		var fx := FX.get_for_scene(get_tree())
		if fx:
			fx.play_guard_break(global_position + Vector3.UP * 1.7)
		if is_instance_valid(_hud):
			_hud.toast("DUST SHIELD SHATTERED — CORE EXPOSED!", 1.7)
	elif _hud:
		_hud.toast("DUST SHIELD  1/2  —  AIR BLAST AGAIN", 1.1)
	_update_visuals()


func _receive(hit: Hit) -> void:
	if state == State.REBOOTING or hit.evaded or transition > 0:
		return
	if phase == 2:
		hit.damage *= 0.25 if dust_shield else 1.6
	elif phase == 3 and _dust.get_clog_ratio() < 0.35:
		hit.damage *= 1.85
	super(hit)


func _attack(_power: bool) -> void:
	_windup("Dust Slam", damage, windup, true, 3.45)


func _signature(_dist: float) -> void:
	_windup("Dust Wave", damage * 0.65, 0.86, true, 6.0)


func _advance_attack() -> void:
	var gust := move_name == "Dust Wave" and not striking
	super()
	if gust and striking:
		if phase == 1:
			_dust.regrow_one()
			_meter()
		var fx := FX.get_for_scene(get_tree())
		if fx:
			fx.play_wave(global_position, Dust.SAND, 6.0, 0.48)


func _physics_process(delta: float) -> void:
	if state == State.REBOOTING:
		return
	_rotor.rotate_z(delta * (0.62 if dust_shield else 1.25 * phase))
	if phase == 2 and not dust_shield:
		exposed_left -= delta
		if exposed_left <= 0.00001:
			dust_shield = true
			shield_hits = 0
	if phase == 3:
		_reseeding -= delta
		if _reseeding <= 0:
			_dust.regrow_one()
			_reseeding = 2.8
			_poll = 0
	_poll -= delta
	if _poll <= 0:
		_meter()
		_poll = 0.12
	super(delta)


func _meter() -> void:
	clog_ratio = _dust.get_clog_ratio()
	if not is_instance_valid(_hud):
		_hud = Dust.hud(get_tree())
		_last_pct = -1
	var pct := roundi(clog_ratio * 100)
	if _hud and pct != _last_pct:
		_hud.set_meta("clog_owner", get_instance_id())
		_hud.show_meter(METER, pct, 100.0)
		_last_pct = pct


func _update_visuals() -> void:
	super()
	var open := (phase == 2 and not dust_shield) or (phase == 3 and clog_ratio < 0.35)
	_shield.visible = dust_shield
	_core.emission = Dust.CYAN if open else Dust.GOLD
	_core.albedo_color = _core.emission
	tag.modulate = Dust.CYAN if open else Dust.GOLD
	if dust_shield:
		tag.text = "[◆ DUST SHIELD — AIR BLAST]  %d/2" % shield_hits
	elif open:
		tag.text = "[◇ EXPOSED]   ×1.6" if phase == 2 else "[◇ EXPOSED]   ×1.85"
	elif phase == 3:
		tag.text = "[■ DUST ARMOUR — AIR BLAST!]\nCLEAR PILES BELOW 35%"
	else:
		tag.text = "THE CLOG   •   %s" % (move_name.to_upper() if move_name else "INTAKE")


func _clear_meter() -> void:
	if is_instance_valid(_hud) and _hud.get_meta("clog_owner", 0) == get_instance_id():
		_hud.remove_meta("clog_owner")
		_hud.hide_meter(METER)
	_hud = null


func _reboot() -> void:
	_clear_meter()
	_shield.hide()
	super()


func _exit_tree() -> void:
	_clear_meter()
