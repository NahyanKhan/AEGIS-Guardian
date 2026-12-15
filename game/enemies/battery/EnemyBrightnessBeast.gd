extends "res://game/enemies/EnemyBase.gd"

const Battery := preload("res://game/enemies/battery/BatteryMarkerHelper.gd")
const Parts := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
var exposed_left := 0.0
var glare_wait := 7.5
var charging := false
var overlay: CanvasLayer
var _interval := 7.5
var _charge := 1.1
var _sun := Battery.finish(Battery.GOLD, true)


func _ready() -> void:
	super()
	if enemy_def:
		_interval = enemy_def.extra_params.flash_interval
		_charge = enemy_def.extra_params.charge_time
	glare_wait = _interval
	Battery.Cover.guard_contacts(self)
	var suit := Parts.Plating.new(self)
	var ivory := Battery.finish(Color("fff4d8"))
	var ink := Battery.finish(Color("151327"))
	Battery.paint(_mesh, enemy_def.primary_color if enemy_def else Color("111218"))
	var back := suit.socket("Chest")
	for i in range(-3,4):
		var spoke := Node3D.new()
		back.add_child(spoke)
		spoke.position = Vector3(0,0,0.38)
		spoke.rotation.z = deg_to_rad(i*22.0)
		suit.fit(spoke, Vector3(0,0.71,0), Vector3(0.32,1.24,0.24), ivory,0,"blade")
		suit.fit(spoke, Vector3(0,0.83,-0.14), Vector3(0.16,0.79,0.09), _sun,0,"blade")
	for s: int in [-1,1]:
		var arm := suit.socket("UpperArm",s)
		suit.fit(arm,Vector3(s*0.25,0.11,0),Vector3(0.89,0.7,0.96),ivory,-s*20,"hex")
		suit.fit(arm,Vector3(s*0.25,0.11,-0.5),Vector3(0.38,0.38,0.08),ink,45)
		suit.fit(arm,Vector3(s*0.25,0.11,-0.55),Vector3(0.24,0.24,0.08),_sun,45)
	suit.fit(back,Vector3(0,0,-0.4),Vector3(0.67,0.67,0.2),ivory,45)
	suit.fit(back,Vector3(0,0,-0.52),Vector3(0.45,0.45,0.09),_sun,45)
	tag.position.y += 0.72
	tag.pixel_size = 0.006
	_update_visuals()


func _physics_process(delta: float) -> void:
	if state == State.REBOOTING:
		return
	exposed_left = maxf(0.0, exposed_left-delta)
	glare_wait -= delta
	if glare_wait <= 0.00001 and state in [State.CHASE,State.IDLE]:
		glare_wait = _interval
		_enter(State.ATTACK)
		strike_delay = _charge
		charging = true
	super(delta)


func _enter(next: State, duration := 0.0) -> void:
	charging = false
	_sun.emission_energy_multiplier = 1.0
	super(next,duration)


func _attack(_power: bool) -> void:
	super(true)


func _advance_attack() -> void:
	if not charging:
		super()
	elif elapsed + 0.000001 >= strike_delay:
		_glare()
		_finish_attack()


func _glare() -> void:
	if not is_instance_valid(player) or global_position.distance_to(player.global_position) > 11.0 or not Battery.Cover.sees(self,player.global_position):
		return
	var view := get_viewport().get_camera_3d()
	var forward := -player.global_basis.z
	var toward := global_position - player.global_position
	if view and DisplayServer.get_name() != "headless":
		forward = -view.global_basis.z
		toward = global_position + Vector3.UP*1.65 - view.global_position
	elif player.has_method("get_facing_direction"):
		forward = player.get_facing_direction()
	var hud := Battery.find_hud(get_tree())
	if forward.normalized().dot(toward.normalized()) <= 0.35:
		exposed_left = 4.5
		if hud:
			hud.toast("GLARE DODGED — BRIGHTNESS BEAST EXPOSED!",1.8)
		return
	if "stats" in player and player.stats:
		player.stats.add_energy(-12.0)
	if "combat" in player and player.combat:
		player.combat.stun = maxf(player.combat.stun,0.6)
	if hud:
		hud.toast("BLINDED BY GLARE — LOOK AWAY NEXT TIME!",1.8)
	_clear_flash()
	overlay = CanvasLayer.new()
	add_child(overlay)
	var veil := ColorRect.new()
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.color = Color(1.0,0.93,0.68,0.56)
	overlay.add_child(veil)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var fade := overlay.create_tween()
	fade.tween_property(veil,"color:a",0.0,1.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	fade.tween_callback(overlay.queue_free)


func _receive(hit: Hit) -> void:
	if exposed_left > 0.0:
		hit.damage *= 1.5
	super(hit)


func _update_visuals() -> void:
	super()
	Battery.size_badge(tag)
	tag.modulate = Battery.GOLD
	tag.text = "BRIGHTNESS BEAST   %d HP" % ceili(hp)
	if charging:
		_sun.emission_energy_multiplier = 1.0 + 5.0 * elapsed / _charge
		_glow(Color("fff3a0"), 0.25+0.5*elapsed/_charge)
		tag.text = "[☀ FLASH — LOOK AWAY!]   %.1fs" % maxf(0.0,_charge-elapsed)
	elif exposed_left > 0.0:
		tag.modulate = Battery.CYAN
		tag.text = "[◇ EXPOSED — STRIKE!]   %.1fs" % exposed_left


func _clear_flash() -> void:
	if is_instance_valid(overlay):
		overlay.hide()
		overlay.queue_free()
		overlay = null


func _reboot() -> void:
	_clear_flash()
	super()


func _exit_tree() -> void:
	if is_instance_valid(_mesh):
		_mesh.material_overlay = null
	_clear_flash()
