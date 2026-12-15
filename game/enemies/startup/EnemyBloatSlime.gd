extends "res://game/enemies/EnemyBase.gd"

const Startup := preload("res://game/enemies/startup/StartupMarkerHelper.gd")
const Parts := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
var startup_factory: Node
var is_mini := false
var can_split := true
var last_hit_kind := ""
var _wind := false
var _body := Node3D.new()
var _clock := 0.0


func apply_enemy_def(def: EnemyDefinition, params: Dictionary = {}) -> void:
	super(def, params)
	is_mini = params.get("is_mini", false)
	can_split = not is_mini
	if is_mini:
		max_hp = def.extra_params.mini_hp
		hp = max_hp
		speed = def.extra_params.mini_speed
		damage = def.extra_params.mini_damage
		size_factor = def.extra_params.mini_scale
		reach = 1.65


func _ready() -> void:
	super()
	animator.get_parent().hide()
	add_child(_body)
	var gel := Startup.finish(Startup.TEAL)
	var amber := Startup.finish(Startup.AMBER, true)
	var lime := Startup.finish(Startup.LIME, true)
	var dark := Startup.finish(Startup.INK)
	_mesh = _bubble(Vector3(0,0.66,0), Vector3(1.95,1.34,1.51), gel)
	for s: int in [-1,1]:
		_bubble(Vector3(s*0.67,0.29,0.08), Vector3(0.95,0.58,1.22), gel)
		_bubble(Vector3(s*0.44,1.16,0), Vector3(0.44,0.4,0.46), gel)
		Parts.plate(_body, Vector3(s*0.3,0.73,-0.76), Vector3(0.21,0.15,0.08), amber, s*17)
	Parts.plate(_body, Vector3(0,0.71,-0.65), Vector3(1.24,0.42,0.16), dark)
	Parts.plate(_body, Vector3(0,0.41,-0.72), Vector3(0.36,0.055,0.06), lime)
	for i in (1 if is_mini else 2):
		_bubble(Vector3(0 if is_mini else i*0.48-0.24,1.27,0), Vector3.ONE*0.28, lime)
	_body.scale = Vector3.ONE * size_factor
	tag.position.y = 1.55 * size_factor + 0.28
	tag.pixel_size = 0.0046
	_update_visuals()


func _bubble(at: Vector3, dims: Vector3, mat: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radial_segments = 10
	ball.rings = 5
	part.mesh = ball
	part.material_override = mat
	part.scale = dims
	part.position = at
	_body.add_child(part)
	return part


func _attack(_power: bool) -> void:
	super(false)


func _advance_attack() -> void:
	super()
	if striking:
		heading = -global_basis.z * 7.0


func _physics_process(delta: float) -> void:
	if state == State.REBOOTING:
		return
	_clock += delta * (11.0 if is_mini else 7.5)
	var squash := 0.18 if state == State.ATTACK and not striking else 0.078 * sin(_clock)
	_body.scale = Vector3(1.0+squash,1.0-squash,1.0+squash) * size_factor
	super(delta)


func _update_visuals() -> void:
	super()
	tag.modulate = Startup.LIME if is_mini else Startup.AMBER
	tag.text = ("• MINI   %d HP" if is_mini else "BLOAT SLIME   %d HP\n[◆ SPLITS ON LIGHT KILL]") % ceili(hp)


func on_air_blast(_origin: Vector3, _dir: Vector3, _force: float) -> void:
	# CombatComponent resolves this contact synchronously after its wind hook.
	_wind = true


func _receive(hit: Hit) -> void:
	if hit.evaded or state == State.REBOOTING:
		_wind = false
		return
	last_hit_kind = "light"
	if _wind:
		last_hit_kind = "air_blast"
	elif hit.heavy or hit.guard_break:
		last_hit_kind = "heavy"
		if is_instance_valid(hit.attacker):
			var combat := hit.attacker.get_node_or_null("CombatComponent")
			if combat and combat.action == combat.Action.SPECIAL:
				last_hit_kind = "surge"
	elif is_instance_valid(hit.attacker) and not hit.attacker.is_in_group("player"):
		last_hit_kind = "other"
	_wind = false
	super(hit)


func _reboot() -> void:
	var split := can_split and last_hit_kind == "light"
	super()
	if split:
		_split.call_deferred()
	elif not is_mini:
		var hud := Startup.find_hud(get_tree())
		if hud:
			hud.toast("CLEAN TERMINATION — NO SPLIT!", 1.15)
	var fx := FX.get_for_scene(get_tree())
	if fx:
		fx.play_wave(global_position, Startup.LIME if split else Startup.TEAL, 1.45, 0.32)
	create_tween().tween_property(_body, "scale", Vector3.ONE*0.01, 0.23)


func _split() -> void:
	Startup.spawn_slimes(self, startup_factory, 2, true)
