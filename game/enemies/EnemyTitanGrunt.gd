extends "res://game/enemies/EnemyBase.gd"

var _ring := MeshInstance3D.new()


func _ready() -> void:
	super()
	var zone := CylinderShape3D.new()
	zone.radius = reach
	zone.height = 1.4
	$Hitbox/Shape.shape = zone
	$Hitbox/Shape.position = Vector3(0, 0.7, 0)
	var torus := TorusMesh.new()
	torus.outer_radius = reach
	torus.inner_radius = reach - 0.11
	torus.rings = 40
	torus.ring_segments = 6
	var neon := StandardMaterial3D.new()
	neon.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	neon.albedo_color = Color("b6ff27")
	neon.emission_enabled = true
	neon.emission = neon.albedo_color
	neon.emission_energy_multiplier = 2.5
	torus.material = neon
	_ring.mesh = torus
	_ring.position.y = 0.06
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)


func _attack(_power: bool) -> void:
	super(true)


func _update_visuals() -> void:
	super()
	_ring.visible = state == State.ATTACK
	if _ring.visible:
		_ring.scale = Vector3.ONE * clampf(elapsed / strike_delay, 0.15, 1.0)


func _damage_scale(rear: bool) -> float:
	return 1.5 if rear else 1.0


func _on_hit(hit: Hit, rear: bool) -> void:
	if rear or hit.guard_broken:
		_enter(State.STAGGER, 0.85)
	elif hit.heavy:
		_enter(State.STAGGER, 0.24)
	else:
		impulse *= 0.15


func _reboot() -> void:
	_ring.visible = false
	super()
