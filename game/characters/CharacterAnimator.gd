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
var _playback: AnimationNodeStateMachinePlayback
var _clips: Dictionary
var _target := "idle"
const LOCOMOTION := ["idle", "run", "sprint"]
var _locomotion := "idle"
var _blocking := false


func _ready() -> void:
	var model: Node3D = $"../Robot"
	var skeleton: Skeleton3D = model.get_node("RobotArmature/GeneralSkeleton")
	_bind_feet(skeleton)
	var player: AnimationPlayer = model.get_node("AnimationPlayer")
	for prefix: String in ["UAL1", "UAL2"]:
		var source: AnimationLibrary = load("res://game/characters/assets/animations/%s/%s_Standard.glb" % [prefix.to_lower(), prefix])
		var library := AnimationLibrary.new()
		for state: String in HUMANOID:
			var path: String = HUMANOID[state]
			if path.get_slice("/", 0) != prefix:
				continue
			var clip := path.get_slice("/", 1)
			var anim := _copy_clip(source.get_animation(clip), state)
			# UAL targets a larger skeleton. Only bind bones present on Robot.
			for i in range(anim.get_track_count() - 1, -1, -1):
				var track := anim.track_get_path(i)
				var bone := track.get_concatenated_subnames()
				if bone.is_empty() or skeleton.find_bone(bone) < 0:
					anim.remove_track(i)
				else:
					anim.track_set_path(i, NodePath("RobotArmature/GeneralSkeleton:" + bone))
			library.add_animation(clip, anim)
		player.add_animation_library(prefix, library)
	_setup(model, player, $"../AnimationTree", HUMANOID)


# The FBX feet are rigid attachments on independent IK targets. Follow the
# animated ankle endpoints instead, preserving the original mesh bind offset.
func _bind_feet(skeleton: Skeleton3D) -> void:
	for side: String in ["L", "R"]:
		var foot: BoneAttachment3D = skeleton.get_node("Foot_" + side)
		var ankle := "LowerLeg." + side + "_end"
		var rest := skeleton.get_bone_global_rest(skeleton.find_bone(ankle))
		var offset := rest.affine_inverse() * skeleton.get_bone_global_rest(foot.bone_idx)
		var mesh: MeshInstance3D = foot.get_child(0)
		var bind := offset * mesh.transform
		mesh.transform = bind
		foot.bone_name = ankle
		skeleton.skeleton_updated.connect(func() -> void: _plant_foot(foot, mesh, rest, bind))


# Robot has no mapped ankle rotation. Level each sole during idle while
# keeping the stance width and yaw from the retargeted lower leg.
func _plant_foot(foot: BoneAttachment3D, mesh: MeshInstance3D, rest: Transform3D, bind: Transform3D) -> void:
	if _target != "idle":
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
	_clips = clips
	var machine := AnimationNodeStateMachine.new()
	for state: String in clips:
		var node := AnimationNodeAnimation.new()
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
	tree.anim_player = tree.get_path_to(player)
	tree.root_node = tree.get_path_to(player.get_node(player.root_node))
	tree.tree_root = machine
	tree.animation_finished.connect(_finished)
	tree.active = true
	_playback = tree.get("parameters/playback")
	_playback.start("idle")


func _finished(clip: StringName) -> void:
	if clip != StringName(_clips[_target]):
		return
	if _target == "reboot":
		reboot_finished.emit()
		return
	if _target in LOCOMOTION or _target in ["block", "jump"]:
		return
	_resume()


func _resume() -> void:
	if _blocking:
		_action("block")
	else:
		_target = _locomotion
		_playback.travel(_target)


func _action(state: String) -> void:
	if _target != "reboot":
		_target = state
		_playback.start(state, true)


func set_locomotion(speed_ratio: float) -> void:
	var state := "idle" if speed_ratio <= 0.05 else "run"
	if speed_ratio > 1.01:
		state = "sprint"
	if state != _locomotion:
		_locomotion = state
		if _target in LOCOMOTION:
			_resume()


func play_combo(step: int) -> void:
	_action("combo_%d" % clampi(step, 1, 3))


func play_heavy() -> void:
	_action("heavy")


func play_dodge() -> void:
	_action("dodge")


func set_blocking(active: bool) -> void:
	_blocking = active
	if active and _target in LOCOMOTION:
		_action("block")
	elif not active and _target == "block":
		_resume()


func play_hit() -> void:
	_action("hit")


func play_reboot() -> void:
	_action("reboot")


func play_jump() -> void:
	_action("jump")


func land() -> void:
	if _target == "jump":
		_resume()


func get_current_state() -> String:
	return String(_playback.get_current_node())
