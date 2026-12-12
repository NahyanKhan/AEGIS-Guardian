extends Node

signal message(msg: Dictionary)

var session_id: String
var is_service_ready: bool = false
var active_predictor_device: String = "LOCAL"
var _seq: int = 0


func _ready() -> void:
	session_id = Crypto.new().generate_random_bytes(16).hex_encode()


func send(msg: Dictionary) -> void:
	if not msg.has("v"):
		msg["v"] = 1
	if not msg.has("sid"):
		msg["sid"] = session_id
	if not msg.has("seq"):
		_seq += 1
		msg["seq"] = _seq
	# Transport is intentionally offline until A8.


func emit_mock_message(msg: Dictionary) -> void:
	message.emit(msg)
