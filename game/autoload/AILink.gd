extends Node

signal message(msg: Dictionary)
signal ai_status_changed(online: bool)
signal intent_dispatched(eid: int, intent: String, probs: Array)

const Enemy := preload("res://game/enemies/EnemyBase.gd")
const Combat := preload("res://game/combat/CombatComponent.gd")
const ACTIONS := ["idle", "light", "heavy", "dodge", "block", "special"]
const RESPONSES := [
	["rush"], ["block", "dodge_back"], ["dodge_back", "heavy_punish"],
	["keep_distance", "heavy_punish"], ["guard_break"], ["keep_distance", "block"]
]
const PREDICT_MS := 100
const PING_MS := 2000
const TIMEOUT_MS := 1500
const FALLBACK_MS := 600

@export var host: String = "127.0.0.1"
@export_range(1, 65535) var port: int = 5005
var session_id: String
var is_service_ready: bool = false
var active_predictor_device: String = "LOCAL"
var is_service_online: bool = false
var last_rtt_ms: float = 0.0
var packets_sent: int = 0
var packets_received: int = 0
var last_predicted_probs: Array = []
var forced_fallback := false
var _predictions: Dictionary[int, Dictionary] = {}
const NO_PREDICTION := {}


func get_enemy_predicted_intent(eid: int) -> Dictionary:
	return _predictions.get(eid, NO_PREDICTION)


func get_top_predicted_intent() -> String:
	# The six probabilities describe player actions, not enemy intents.
	if last_predicted_probs.size() != ACTIONS.size() or last_predicted_probs.max() <= 0:
		return ""
	return RESPONSES[last_predicted_probs.find(last_predicted_probs.max())][0]

var _udp := PacketPeerUDP.new()
var _seq := 0
var _actions: Array[int] = []
var _timestamps: Array[int] = []
var _sent_at: Dictionary = {}
var _last_result := -1
var _last_reply := 0
var _next_ping := 0
var _next_predict := 0
var _next_local := 0
var _next_bind := 0
var _awaiting_since := -1


func _ready() -> void:
	session_id = Crypto.new().generate_random_bytes(16).hex_encode()


func _exit_tree() -> void:
	_udp.close()


func record_player_action(action_id: int) -> void:
	if action_id < 0 or action_id >= ACTIONS.size():
		return
	if _actions.size() == 16:
		_actions.pop_front()
		_timestamps.pop_front()
	_actions.append(action_id)
	_timestamps.append(Time.get_ticks_msec())


func recent_actions(count := 16) -> Array[int]:
	return _actions.slice(maxi(0, _actions.size() - maxi(0, count)))


func reset_session(mission_id: String = "") -> void:
	_actions.clear()
	_timestamps.clear()
	_last_result = _seq
	_predictions.clear()
	last_predicted_probs = []
	_next_local = 0
	_awaiting_since = -1
	if is_inside_tree() and is_service_online:
		send({"type": "reset", "mission_id": mission_id})
	# Discard queued unsequenced replies from the previous mission as well.
	_udp.close()
	_sent_at.clear()
	_next_ping = 0
	_next_bind = 0


func set_forced_fallback(enabled: bool) -> void:
	forced_fallback = enabled
	_udp.close()
	_sent_at.clear()
	_awaiting_since = -1
	_next_ping = 0
	_next_local = 0
	_set_online(false)


func _set_online(online: bool) -> void:
	if online == is_service_online:
		return
	is_service_online = online
	is_service_ready = online
	active_predictor_device = "UDP" if online else "LOCAL"
	_predictions.clear()
	last_predicted_probs = []
	ai_status_changed.emit(online)


func send(msg: Dictionary) -> void:
	if not msg.has("v"):
		msg["v"] = 1
	if not msg.has("sid"):
		msg["sid"] = session_id
	if not msg.has("seq"):
		_seq += 1
		msg["seq"] = _seq
	if forced_fallback or not host.is_valid_ip_address() or port < 1 or port > 65535:
		return
	var now := Time.get_ticks_msec()
	if not _udp.is_bound():
		if now < _next_bind:
			return
		var address := host if host.begins_with("127.") or host == "::1" else "*"
		if _udp.bind(0, address) != OK:
			_next_bind = now + PING_MS
			return
	if _udp.set_dest_address(host, port) != OK:
		return
	if _udp.put_packet(JSON.stringify(msg).to_utf8_buffer()) != OK:
		return
	packets_sent += 1
	_sent_at[int(msg.seq)] = now
	if _sent_at.size() > 32:
		_sent_at.erase(_sent_at.keys()[0])
	if _awaiting_since < 0:
		# Measure continuous traffic from the last reply, quiet periods from the new probe.
		_awaiting_since = _last_reply if is_service_online and now - _last_reply <= 2 * PREDICT_MS else now


func emit_mock_message(msg: Dictionary) -> void:
	message.emit(msg)


func _live(node: Variant) -> bool:
	return is_instance_valid(node) and node is Enemy and node.is_inside_tree() \
		and not node.is_queued_for_deletion() and node.is_in_group("enemies") \
		and node.hp > 0 and node.state != Enemy.State.REBOOTING


func _active_enemies() -> Dictionary:
	var active := {}
	if not is_inside_tree():
		return active
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if _live(enemy):
			active[enemy.eid] = enemy
	return active


func _process(_delta: float) -> void:
	# Network time stays independent of hit-stop and the simulation frame rate.
	var now := Time.get_ticks_msec()
	if not forced_fallback:
		_poll(now)
		if now >= _next_ping:
			_next_ping = now + PING_MS
			send({"type": "ping", "ts_ms": now})
		# During quiet periods a ping is spaced farther apart than the timeout.
		# Only time out if a request actually went unanswered.
		if is_service_online and _awaiting_since >= 0 and now - _awaiting_since >= TIMEOUT_MS:
			_set_online(false)
	if now < _next_predict:
		return
	_next_predict = now + PREDICT_MS
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if not player or player.is_queued_for_deletion():
		return
	var active := _active_enemies()
	for eid: int in _predictions.keys():
		if not active.has(eid):
			_predictions.erase(eid)
	if active.is_empty():
		return
	if not forced_fallback:
		_predict(player, active, now)
	if not is_service_online and now >= _next_local:
		_next_local = now + FALLBACK_MS
		_local_predict(active)


func _predict(player: Node3D, active: Dictionary, now: int) -> void:
	var combat := player.get_node_or_null("CombatComponent") as Combat
	if not combat or combat.hp <= 0.0:
		return
	var snapshots := []
	for enemy: Enemy in active.values():
		snapshots.append(enemy.get_ai_state_snapshot(player.global_position))
	send({
		"type": "predict", "ts_ms": now, "actions": _actions,
		"player": {"hp": roundi(combat.hp), "energy": roundi(player.get("stats").energy),
			"blocking": combat.hurtbox.is_blocking, "dodging": combat.action == Combat.Action.DODGE},
		"enemies": snapshots
	})


func _poll(now: int) -> void:
	if not _udp.is_bound():
		return
	var budget := 16
	while budget > 0 and _udp.get_available_packet_count() > 0:
		budget -= 1
		var packet := _udp.get_packet()
		if _udp.get_packet_error() != OK or packet.is_empty() or packet.size() > 16384:
			continue
		if _udp.get_packet_ip() != host or _udp.get_packet_port() != port:
			continue
		var json := JSON.new()
		if json.parse(packet.get_string_from_utf8()) != OK or not json.data is Dictionary:
			continue
		_receive(json.data, now)


func _receive(msg: Dictionary, now: int) -> void:
	if not msg.get("sid", session_id) is String or msg.get("sid", session_id) != session_id:
		return
	var kind = msg.get("type")
	if not kind is String or kind not in ["health", "pong", "intents", "predict_result"]:
		return
	var seq := _integer(msg.get("seq"))
	if msg.has("seq") and seq < 0:
		return
	var result: bool = kind in ["intents", "predict_result"]
	if result and seq >= 0 and seq <= _last_result:
		return
	if result and not (msg.get("intents") is Dictionary or msg.get("intents") is Array):
		return
	var sent := int(_sent_at.get(seq, _integer(msg.get("ts_ms"))))
	if sent < 0 and _awaiting_since >= 0:
		sent = _awaiting_since
	if sent >= 0 and sent <= now:
		last_rtt_ms = float(now - sent)
	_sent_at.erase(seq)
	_last_reply = now
	_awaiting_since = -1
	packets_received += 1
	_set_online(true)
	if msg.get("device") is String:
		active_predictor_device = msg.device
	if result:
		if seq >= 0:
			_last_result = seq
		var probs := _probabilities(msg.get("probs"))
		if not probs.is_empty():
			last_predicted_probs = probs
		var active := _active_enemies()
		if msg.intents is Dictionary:
			for key in msg.intents:
				_dispatch(active, _integer(key), msg.intents[key], probs)
		else:
			for entry in msg.intents:
				if entry is Dictionary:
					_dispatch(active, _integer(entry.get("eid")), entry.get("intent"), probs, entry.get("confidence"))
	message.emit(msg)


func _integer(value: Variant) -> int:
	if value is String and value.is_valid_int():
		return value.to_int()
	if value is int or (value is float and is_finite(value) and value == floorf(value)):
		return int(value)
	return -1


func _probabilities(value: Variant) -> Array:
	if not value is Array or value.size() != 6:
		return []
	var probs := []
	for item in value:
		if not (item is float or item is int) or not is_finite(item) or item < 0 or item > 1:
			return []
		probs.append(float(item))
	return probs


func _dispatch(active: Dictionary, eid: int, intent: Variant, probs: Array, score: Variant = null) -> void:
	if not intent is String or intent not in Enemy.INTENTS:
		return
	if not _live(active.get(eid)):
		return
	var enemy := active[eid] as Enemy
	# When the service omits confidence, use the strongest compatible
	# player prediction. Preserve the exact dispatched response in all cases.
	var confidence := 0.0
	if (score is float or score is int) and is_finite(score):
		confidence = clampf(score, 0.0, 1.0)
	elif probs.size() == RESPONSES.size():
		for i in RESPONSES.size():
			if intent in RESPONSES[i]:
				confidence = maxf(confidence, probs[i])
	var prediction := {"intent": intent, "confidence": confidence,
		"source": "live" if is_service_online else "local", "ts_ms": Time.get_ticks_msec()}
	prediction.make_read_only()
	_predictions[eid] = prediction
	enemy.apply_ai_intent(intent, probs)
	intent_dispatched.emit(eid, intent, probs)


func _local_predict(active: Dictionary) -> void:
	var recent := recent_actions(8)
	if recent.is_empty():
		return
	var probs := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	for action in recent:
		probs[action] += 1.0 / recent.size()
	last_predicted_probs = probs
	for enemy in active.values():
		if not _live(enemy) or randf() >= enemy.adaptivity:
			continue
		var action: int = recent.pick_random()
		_dispatch(active, enemy.eid, RESPONSES[action].pick_random(), probs)
