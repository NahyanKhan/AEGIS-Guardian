class_name MechVisual
extends "res://game/characters/CharacterAnimator.gd"

# Add as a child of the instantiated GLTF root. Set faction_id before add_child.
# The helper itself is the animator, so enemies can use the same API as Player.
func _ready() -> void:
	var model := get_parent() as Node3D
	var player := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var tree := AnimationTree.new()
	tree.name = "AnimationTree"
	add_child(tree)
	# Local copies keep loop flags independent of other instances and imports.
	var library := player.get_animation_library("").duplicate() as AnimationLibrary
	var copied: Dictionary = {}
	for state: String in NATIVE:
		var clip: String = NATIVE[state]
		if not copied.has(clip):
			library.remove_animation(clip)
			library.add_animation(clip, _copy_clip(player.get_animation(clip), state))
			copied[clip] = true
	player.remove_animation_library("")
	player.add_animation_library("", library)
	_setup(model, player, tree, NATIVE)
