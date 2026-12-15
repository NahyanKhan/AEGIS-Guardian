extends Node3D

const KIT := preload("res://game/world/kit/TileKit.gd")


func _ready() -> void:
	# Fit all variants in VB2's 64px square viewport, camera at z = 3.
	var box := BoxMesh.new()
	box.size = Vector3(0.55, 0.55, 0.1)
	var materials := KIT.get_warmup_materials()
	for i in materials.size():
		var sample := MeshInstance3D.new()
		sample.mesh = box
		sample.material_override = materials[i]
		sample.position = Vector3(i % 6 - 2.5, floorf(i / 6.0) - 1.5, 0) * 0.65
		add_child(sample)
