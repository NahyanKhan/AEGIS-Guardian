extends "res://game/enemies/BossBase.gd"

const Thermal := preload("res://game/enemies/thermal/ThermalMarkerHelper.gd")
const METER := "THERMAL HEAT (°C)"
const CHILL := 7.0
const WAVE_RADIUS := 6.5
var heat := 98.0
var chilled_left := 0.0
var _veins: StandardMaterial3D
var _hud: Node
var _wave_next := true
var _last_meter := -1
var _seek_hud := 0.0


func apply_enemy_def(def: EnemyDefinition, params: Dictionary = {}) -> void:
	super(def, params)
	set_heat(float(params.get("heat", 98.0)))


func _ready() -> void:
	super()
	_veins = Thermal.forge(self)
	add_to_group("thermal_bosses")
	var events := Thermal.bus(get_tree())
	if events and events.has_signal("fan_restarted"):
		events.connect("fan_restarted", apply_fan_cooling.unbind(Thermal.fan_args(events).size()))
	set_heat(heat)
	if not has_meta("lineup"):
		_update_meter()
	_update_visuals()


func set_heat(value: float) -> void:
	heat = clampf(value, 0.0, 100.0) if is_finite(value) else 98.0
	speed = 5.6 if heat >= 70 else 2.1 if heat < 35 else 4.0
	if not _veins:
		return
	var fraction := heat / 100.0
	var tint := Thermal.COOL.lerp(Thermal.HOT, minf(1.0, fraction * 1.55))
	tint = tint.lerp(Color("fff2c4"), maxf(0.0, (fraction - 0.7) / 0.3) * 0.72)
	_veins.albedo_color = tint
	_veins.emission = tint
	_veins.emission_energy_multiplier = 0.42 + fraction * 2.0
	accent = Thermal.COOL if heat < 35 else Thermal.HOT
	_ring.material_override.albedo_color = accent
	_ring.material_override.emission = accent
	if is_instance_valid(_hud):
		_update_meter()


func apply_fan_cooling(delta_c: float = 30.0) -> void:
	if state != State.REBOOTING:
		chilled_left = CHILL
		set_heat(heat - maxf(0.0, delta_c))


func _update_meter() -> void:
	if state == State.REBOOTING or is_queued_for_deletion():
		return
	if not is_instance_valid(_hud):
		var scene := get_tree().current_scene
		if not scene:
			return
		_hud = scene.find_child("CombatHUD", true, false)
		if not _hud or not _hud.has_method("show_meter"):
			_hud = null
			return
		_hud.set_meta("thermal_owner", get_instance_id())
		_last_meter = -1
	var reading := roundi(heat * 10.0)
	if reading != _last_meter and _hud.get_meta("thermal_owner", 0) == get_instance_id():
		_hud.call("show_meter", METER, reading / 10.0, 100.0)
		_last_meter = reading


func _clear_meter() -> void:
	if is_instance_valid(_hud) and _hud.get_meta("thermal_owner", 0) == get_instance_id():
		_hud.remove_meta("thermal_owner")
		_hud.call("hide_meter", METER)
	_hud = null


func _physics_process(delta: float) -> void:
	if state == State.REBOOTING:
		return
	if not is_instance_valid(_hud):
		_seek_hud -= delta
		if _seek_hud <= 0:
			_seek_hud = 0.5
			_update_meter()
	var warming := maxf(0.0, delta - chilled_left)
	chilled_left = maxf(0.0, chilled_left - delta)
	if warming > 0.0 and heat < 98.0:
		set_heat(minf(98.0, heat + warming * (19.0 if phase == 3 else 4.5)))
	super(delta)


func _receive(hit: Hit) -> void:
	if transition > 0 or state == State.REBOOTING or hit.evaded:
		return
	hit.damage *= 1.35 if heat >= 70 else 1.45 if heat < 35 else 1.0
	super(hit)
	if hp > 0:
		# BossBase normally increases speed at phase change. Heat owns speed here.
		set_heat(heat)


func _on_hit(hit: Hit, rear: bool) -> void:
	if heat < 35 and (hit.heavy or hit.guard_broken):
		super(hit, rear)
	else:
		impulse *= 0.14


func _pursue(dist: float, toward: Vector3) -> void:
	_face(toward)
	var wave := phase >= 2 and _wave_next
	if dist <= (WAVE_RADIUS if wave else reach) and cooldown <= 0 and Thermal.Cover.sees(self, player.global_position):
		_attack(wave)
	elif dist > reach * 0.75:
		heading = _path(player.global_position) * speed


func _attack(wave: bool) -> void:
	var delay := windup if heat >= 70 else 0.83 if heat >= 35 else 1.32
	if wave and phase >= 2:
		_windup("Lava Wave", damage, delay + 0.25, true, WAVE_RADIUS)
	else:
		_windup("Magma Slam", damage, delay, true, 3.5)


func _advance_attack() -> void:
	if move_name != "Lava Wave":
		super()
		return
	if elapsed < strike_delay:
		return
	if not striking:
		striking = true
		animator.play_heavy()
		hitbox.open(true, strike_damage, 8.0)
	_circle.radius = WAVE_RADIUS * clampf((elapsed - strike_delay) / 0.7, 0.05, 1.0)
	if elapsed >= strike_delay + 0.8:
		_finish_attack()


func _finish_attack() -> void:
	_wave_next = move_name != "Lava Wave"
	super()
	cooldown = 0.65 if heat >= 70 else 1.15 if heat >= 35 else 2.25


func _update_visuals() -> void:
	super()
	if striking and move_name == "Lava Wave":
		_ring.show()
		_ring.scale = Vector3.ONE * _circle.radius
	var status := "[◆ WARM: BALANCED]"
	if heat >= 70:
		status = "[🔥 HOT: FAST / BRITTLE]"
	elif heat < 35:
		status = "[❄ COOLED: SLUGGISH — STRIKE!]"
	tag.text = "%s   %.1f °C" % [status, heat]
	if chilled_left > 0:
		tag.text += "\n[▼ CHILLED %.1fs]" % chilled_left
	elif phase == 3:
		tag.text += "\n[▲ THERMAL SURGE]"
	if state == State.ATTACK:
		tag.text += "\n" + move_name.to_upper()


func _reboot() -> void:
	_clear_meter()
	super()
	_ring.queue_free()
	_beam.queue_free()


func _exit_tree() -> void:
	_clear_meter()
