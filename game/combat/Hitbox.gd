class_name Hitbox
extends Area3D

const HitData := preload("res://game/combat/HitData.gd")
const Target := preload("res://game/combat/Hurtbox.gd")
signal contact(hit: HitData)

@export var team: String = "enemy"
var _hit_targets: Array[Node] = []
var _active := false
var _heavy := false
var _damage := 0.0
var _force := 0.0


func _ready() -> void:
	collision_layer = 8
	collision_mask = 8
	area_entered.connect(_on_area_entered)


func open(heavy: bool, damage: float, force: float) -> void:
	_hit_targets.clear()
	_heavy = heavy
	_damage = damage
	_force = force
	_set_active(true)


func close() -> void:
	_set_active(false)


func _set_active(active: bool) -> void:
	_active = active
	set_deferred("monitoring", active)


func _on_area_entered(area: Area3D) -> void:
	if not _active or not area is Target or area.team == team or area in _hit_targets:
		return
	_hit_targets.append(area)
	var hit := HitData.new()
	hit.attacker = owner if owner is CharacterBody3D else get_parent()
	hit.direction = area.global_position - global_position
	hit.direction.y = 0.0
	hit.direction = hit.direction.normalized()
	hit.heavy = _heavy
	hit.guard_break = _heavy
	hit.damage = _damage
	hit.knockback = _force
	area.receive(hit)
	contact.emit(hit)
