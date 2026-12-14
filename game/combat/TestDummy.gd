extends CharacterBody3D

const Combat := preload("res://game/combat/CombatComponent.gd")
@export var guard := false
@onready var combat: Combat = $CombatComponent
@onready var _spawn := global_transform
var _band := StandardMaterial3D.new()
var _restart := 0.0


func _ready() -> void:
	_band.emission_enabled = true
	_band.emission_energy_multiplier = 2.0
	$Shell/Visor.material_override = _band
	$Shell/Ram.material_override = _band
	combat.light_windup = 0.55
	combat.light_duration = 0.95
	combat.defeated.connect(_shutdown)
	combat.hold_block(guard)


func challenge(target: Vector3) -> void:
	if not guard or combat.locked():
		return
	look_at(Vector3(target.x, global_position.y, target.z))
	combat.hold_block(false)
	combat.attack(false, -global_basis.z)


func _shutdown() -> void:
	_restart = 3.0
	$Shell.scale.y = 0.2
	velocity = Vector3.ZERO


func _physics_process(delta: float) -> void:
	if _restart > 0.0:
		_restart = maxf(0.0, _restart - delta)
		$Status.text = "REBOOT  %.1f" % _restart
		if _restart <= 0.0:
			global_transform = _spawn
			$Shell.scale.y = 1.0
			combat.reset()
		return
	combat.hold_block(guard)
	combat.tick(delta, false)
	velocity = combat.motion + Vector3.DOWN * 2.0
	move_and_slide()
	var swinging := combat.action == Combat.Action.LIGHT
	var warning := swinging and combat.elapsed < combat.light_windup
	var blocking := combat.hurtbox.is_blocking
	var label := "Sparring Guard" if guard else "Sandbag"
	var state := "BLOCK" if blocking else "OPEN"
	if swinging:
		state = "WINDUP" if warning else "STRIKE"
	elif combat.stun > 0.0:
		state = "STUN"
	_band.emission = Color.ORANGE_RED if swinging else (Color.DEEP_SKY_BLUE if blocking else Color.GOLD)
	$Shell/Ram.position.z = -0.85 if swinging and not warning else 0.0
	$Shell.rotation.x = 0.18 if warning else 0.0
	$Status.text = "%s   %d HP\n%s" % [label, roundi(combat.hp), state]
