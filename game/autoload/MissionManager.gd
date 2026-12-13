extends Node


func start(mission_id: int) -> void:
	print("Mission started: ", mission_id)
	GameEvents.mission_started.emit(mission_id)
