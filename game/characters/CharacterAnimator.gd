class_name CharacterAnimator
extends Node

# Exact imported clips. Native names verified on George, Mike, Stan and Leela.
# State      Humanoid library/clip       Native mech
# idle       UAL1/Idle                    Idle
# run        UAL1/Jog_Fwd                 Run
# sprint     UAL1/Sprint                  Run
# combo_1    UAL1/Punch_Jab               Punch
# combo_2    UAL1/Punch_Cross             Kick
# combo_3    UAL2/Melee_Hook              SwordSlash
# heavy      UAL2/Sword_Heavy_Combo       SwordSlash
# dodge      UAL1/Roll                    Jump
# block      UAL2/Sword_Block             No
# hit        UAL1/Hit_Chest               HitRecieve_1
# reboot     UAL1/Death01                 Death
# jump       UAL1/Jump                   Jump

signal reboot_finished

const Materials := preload("res://game/characters/FactionMaterials.gd")
const HUMANOID := {
	"idle": "UAL1/Idle", "run": "UAL1/Jog_Fwd", "sprint": "UAL1/Sprint",
	"combo_1": "UAL1/Punch_Jab", "combo_2": "UAL1/Punch_Cross",
	"combo_3": "UAL2/Melee_Hook", "heavy": "UAL2/Sword_Heavy_Combo",
	"dodge": "UAL1/Roll", "block": "UAL2/Sword_Block",
	"hit": "UAL1/Hit_Chest", "reboot": "UAL1/Death01",
	"jump": "UAL1/Jump",
}
const NATIVE := {
	"idle": "Idle", "run": "Run", "sprint": "Run", "combo_1": "Punch", "combo_2": "Kick",
	"combo_3": "SwordSlash", "heavy": "SwordSlash", "dodge": "Jump",
	"block": "No", "hit": "HitRecieve_1", "reboot": "Death",
	"jump": "Jump",
}

@export var faction_id: String = "aegis"
var _tree: AnimationTree
var _player: AnimationPlayer
var _machine: AnimationNodeStateMachine
var _playback: AnimationNodeStateMachinePlayback
var _clips: Dictionary
var _logical_state: String = "idle"
const LOCOMOTION := ["idle", "run", "sprint"]
var _locomotion := "idle"
var _blocking := false


func _ready() -> void:
	var model := get_node_or_null("../Robot") as Node3D
	if not model:
		return
	var skeleton: Skeleton3D
	var rigs := model.find_children("*", "Skeleton3D", true, false)
	if not rigs.is_empty():
		skeleton = rigs[0] as Skeleton3D
	var player := _find_player(model)
	if skeleton and player:
		_bind_feet(skeleton)
		for prefix: String in ["UAL1", "UAL2"]:
			var path := "res://game/characters/assets/animations/%s/%s_Standard.glb" % [prefix.to_lower(), prefix]
			if ResourceLoader.exists(path) and not player.has_animation_library(prefix):
				# Retarget only this instance's resources, never the shared import.
				var resource := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
				var library := _as_library(resource)
				if library:
					_bind_library(player, skeleton, prefix, library)
	_setup(model, player, get_node_or_null("../AnimationTree") as AnimationTree, HUMANOID)


func _find_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root
	var players := root.find_children("*", "AnimationPlayer", true, false)
	return players[0] as AnimationPlayer if not players.is_empty() else null


func _as_library(resource: Resource) -> AnimationLibrary:
	if resource is AnimationLibrary:
		return resource
	if not resource is PackedScene or not resource.can_instantiate():
		return null
	var scene: Node = resource.instantiate()
	if not scene:
		return null
	var source := _find_player(scene)
	var library: AnimationLibrary
	if source:
		library = AnimationLibrary.new()
		# A scene can put RESET in the default library and clips in named ones.
		for key in source.get_animation_library_list():
			var candidate := source.get_animation_library(key)
			for clip in candidate.get_animation_list():
				if not library.has_animation(clip):
					library.add_animation(clip, candidate.get_animation(clip).duplicate() as Animation)
	scene.free()
	return library


func _bind_library(player: AnimationPlayer, skeleton: Skeleton3D, prefix: String, library: AnimationLibrary) -> void:
	var root := player.get_node_or_null(player.root_node)
	if not root:
		return
	var rig_path := str(root.get_path_to(skeleton))
	var states := {}
	for state: String in HUMANOID:
		var path: String = HUMANOID[state]
		if path.get_slice("/", 0) == prefix:
			states[StringName(path.get_slice("/", 1))] = state
	for clip in library.get_animation_list():
		if not states.has(clip):
			library.remove_animation(clip)
			continue
		var anim := library.get_animation(clip)
		anim.loop_mode = Animation.LOOP_LINEAR if states[clip] in LOCOMOTION else Animation.LOOP_NONE
		for i in range(anim.get_track_count() - 1, -1, -1):
			var bone := anim.track_get_path(i).get_concatenated_subnames()
			if bone.is_empty() or skeleton.find_bone(bone) < 0:
				anim.remove_track(i)
			else:
				anim.track_set_path(i, NodePath(rig_path + ":" + bone))
	player.add_animation_library(prefix, library)


# The FBX feet are rigid attachments on independent IK targets. Follow the
# animated ankle endpoints instead, preserving the original mesh bind offset.
func _bind_feet(skeleton: Skeleton3D) -> void:
	for side: String in ["L", "R"]:
		var foot := skeleton.get_node_or_null("Foot_" + side) as BoneAttachment3D
		var ankle := "LowerLeg." + side + "_end"
		if not foot or foot.bone_idx < 0 or skeleton.find_bone(ankle) < 0 or foot.get_child_count() == 0:
			continue
		var rest := skeleton.get_bone_global_rest(skeleton.find_bone(ankle))
		var offset := rest.affine_inverse() * skeleton.get_bone_global_rest(foot.bone_idx)
		var mesh := foot.get_child(0) as MeshInstance3D
		if not mesh:
			continue
		var bind := offset * mesh.transform
		mesh.transform = bind
		foot.bone_name = ankle
		skeleton.skeleton_updated.connect(func() -> void: _plant_foot(foot, mesh, rest, bind))


# Robot has no mapped ankle rotation. Level each sole during idle while
# keeping the stance width and yaw from the retargeted lower leg.
func _plant_foot(foot: BoneAttachment3D, mesh: MeshInstance3D, rest: Transform3D, bind: Transform3D) -> void:
	if _logical_state != "idle":
		mesh.transform = bind
		return
	var pose := foot.transform
	var delta_basis := pose.basis * rest.basis.inverse()
	var flat := Transform3D(Basis(Vector3.UP, delta_basis.get_euler().y) * rest.basis, pose.origin)
	flat.origin.y = rest.origin.y
	mesh.transform = pose.affine_inverse() * flat * bind


func _copy_clip(source: Animation, state: String) -> Animation:
	var anim := source.duplicate() as Animation
	anim.loop_mode = Animation.LOOP_LINEAR if state in LOCOMOTION else Animation.LOOP_NONE
	return anim


func _setup(model: Node3D, player: AnimationPlayer, tree: AnimationTree, clips: Dictionary) -> void:
	Materials.apply_faction(model, faction_id)
	_tree = tree
	_player = player
	_clips = clips
	if player:
		player.animation_finished.connect(_finished)
	var machine := AnimationNodeStateMachine.new()
	_machine = machine
	for state: String in clips:
		var node := AnimationNodeAnimation.new()
		if player and player.has_animation(clips[state]):
			node.animation = clips[state]
		machine.add_node(state, node)
	# Locomotion blends in both directions. Actions can interrupt one another.
	for state: String in clips:
		for destination: String in LOCOMOTION:
			if state == destination or state == "reboot":
				continue
			var transition := AnimationNodeStateMachineTransition.new()
			transition.xfade_time = 0.12
			machine.add_transition(state, destination, transition)
	if tree:
		tree.tree_root = machine
		tree.animation_finished.connect(_finished)
	_play(_logical_state)


func _get_playback(restore_state := true) -> AnimationNodeStateMachinePlayback:
	if not is_inside_tree() or not is_instance_valid(_tree) or not is_instance_valid(_player):
		return null
	if not _tree.is_inside_tree() or not _player.is_inside_tree() or not _machine:
		return null
	if _tree.tree_root != _machine:
		_tree.tree_root = _machine
		_playback = null
	if _tree.anim_player.is_empty() or _tree.anim_player.is_absolute() or _tree.get_node_or_null(_tree.anim_player) != _player:
		_tree.anim_player = _tree.get_path_to(_player)
		_playback = null
	if _tree.active and is_instance_valid(_playback):
		return _playback
	var root := _player.get_node_or_null(_player.root_node)
	if not root:
		return null
	_tree.root_node = _tree.get_path_to(root)
	_tree.active = true
	_playback = _tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	if _playback:
		if _player.is_playing():
			_player.stop(true)
		if restore_state:
			_playback.start(_logical_state, true)
	return _playback


# All public actions funnel through this single guarded playback boundary.
func _play(state: String, blend := false) -> void:
	_logical_state = state
	var playback := _get_playback(false)
	if playback:
		if blend and playback.is_playing():
			playback.travel(state)
		else:
			playback.start(state, true)
		return
	if not is_inside_tree() or not is_instance_valid(_player) or not _player.is_inside_tree():
		return
	var clip := StringName(_clips.get(state, ""))
	if not clip.is_empty() and _player.has_animation(clip):
		if is_instance_valid(_tree):
			_tree.active = false
		_player.stop(true)
		_player.play(clip)


func _finished(clip: StringName) -> void:
	if clip != StringName(_clips.get(_logical_state, "")):
		return
	if _logical_state == "reboot":
		reboot_finished.emit()
		return
	if _logical_state in LOCOMOTION or _logical_state in ["block", "jump"]:
		return
	_resume()


func _resume() -> void:
	if _blocking:
		_action("block")
	else:
		_play(_locomotion, true)


func _action(state: String) -> void:
	if _logical_state != "reboot":
		_play(state)


func set_locomotion(speed_ratio: float) -> void:
	var state := "idle" if speed_ratio <= 0.05 else "run"
	if speed_ratio > 1.01:
		state = "sprint"
	if state != _locomotion:
		_locomotion = state
		if _logical_state in LOCOMOTION:
			_resume()


func play_combo(step: int) -> void:
	_action("combo_%d" % clampi(step, 1, 3))


func play_heavy() -> void:
	_action("heavy")


func play_dodge() -> void:
	_action("dodge")


func set_blocking(active: bool) -> void:
	_blocking = active
	if active and _logical_state in LOCOMOTION:
		_action("block")
	elif not active and _logical_state == "block":
		_resume()


func play_hit() -> void:
	_action("hit")


func play_reboot() -> void:
	_action("reboot")


func play_jump() -> void:
	_action("jump")


func land() -> void:
	if _logical_state == "jump":
		_resume()


func get_current_state() -> String:
	var playback := _get_playback()
	if playback:
		var current := String(playback.get_current_node())
		if _clips.has(current):
			return current
	return _logical_state
