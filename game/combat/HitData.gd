class_name HitData
extends RefCounted

# One instance per contact. The receiver resolves damage before the attacker
# grants energy, so blocked and dodged contacts can be reported independently.
var attacker: Node
var direction: Vector3
var damage: float
var knockback: float
var guard_break: bool
var blocked := false
var guard_broken := false
var evaded := false
var heavy := false
