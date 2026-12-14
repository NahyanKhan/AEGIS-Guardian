class_name Hurtbox
extends Area3D

const Hit := preload("res://game/combat/HitData.gd")
signal hit_received(hit_data: Hit)

@export var team: String = "enemy"
var is_invincible := false
var is_blocking := false


func _ready() -> void:
	collision_layer = 8
	collision_mask = 8
	monitoring = false


func receive(hit: Hit) -> void:
	hit.evaded = is_invincible
	if hit.evaded:
		hit.damage = 0.0
	hit_received.emit(hit)
