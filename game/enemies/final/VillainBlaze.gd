extends "res://game/enemies/EnemyBase.gd"

const Link := preload("res://game/enemies/final/FinalMarkerHelper.gd")
var cable: Link
var weakness := "cpu"
var overheat := 0.0
var _chain := 0
var _pace: float


func _ready() -> void:
	super()
	if enemy_def:
		weakness = enemy_def.weak_to_mode
	cable = Link.new()
	cable.attach(self, 1, Color("4a4e54"), Color("ff6b1a"))
	_pace = speed
	_update_visuals()


func _physics_process(delta: float) -> void:
	overheat = maxf(0.0, overheat - delta)
	speed = _pace * 0.28 if overheat > 0.0 else _pace
	super(delta)


func _attack(_power: bool) -> void:
	super(false)


func _advance_attack() -> void:
	if not striking and elapsed >= strike_delay:
		striking = true
		animator.play_combo(_chain + 1)
		hitbox.open(false, damage, 2.0)
	if elapsed < strike_delay + 0.14:
		return
	_finish_attack()
	_chain += 1
	if _chain < 3:
		if is_instance_valid(player):
			_face(player.global_position - global_position)
		_attack(false)
	else:
		_chain = 0
		overheat = 2.8
		cooldown = overheat
		recovery = overheat


func _update_visuals() -> void:
	super()
	tag.text = "BLAZE CORE  %d HP\n%s [⚡ CABLED]" % [ceili(hp), Link.BADGES[weakness]]
	if overheat > 0.0:
		tag.text += "\n[OVERHEATED]"
		_glow(Color("ff6b1a"), 0.56 + 0.2 * sin(overheat * 12.0))


func _receive(hit: Hit) -> void:
	if not hit.evaded and state != State.REBOOTING:
		hit.damage *= cable.damage_factor(weakness) * (1.35 if overheat > 0.0 else 1.0)
		super(hit)


func _on_hit(hit: Hit, rear: bool) -> void:
	if hp < max_hp * 0.3 or (hp < max_hp * 0.5 and rear and (hit.heavy or hit.guard_break)):
		_reboot()
		return
	_chain = 0
	super(hit, rear)


func _reboot() -> void:
	hp = 0.0
	cable.sever_cable("BLAZE CORE")
	super()
	tag.text = "[✓ CABLE CUT] REBOOTING FREE"
