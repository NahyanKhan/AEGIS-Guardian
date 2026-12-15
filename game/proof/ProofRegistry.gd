class_name ProofRegistry
extends RefCounted

const PROOF_IDS := ["cpu_burst", "gpu_info", "npu_switch"]
const LEVELS := {"level_1_cpu":"cpu_burst", "level_2_gpu":"gpu_info", "level_3_npu":"npu_switch"}


static func is_valid_proof(proof_id: String) -> bool:
	return proof_id in PROOF_IDS


static func create_proof_overlay() -> Node:
	return load("res://game/proof/ProofMoment.tscn").instantiate()


static func get_proof_for_level(level_id: String) -> String:
	return LEVELS.get(level_id,"")


static func present(level_id: String, arena: Node, result: Control, back: Button) -> void:
	result.hide()
	var overlay := create_proof_overlay()
	arena.add_child(overlay)
	overlay.proof_finished.connect(func(_id: String, _data: Dictionary):
		overlay.queue_free()
		result.show()
		back.grab_focus()
	, CONNECT_ONE_SHOT)
	overlay.play_proof(get_proof_for_level(level_id), arena)
