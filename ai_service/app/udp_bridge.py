"""Local datagram transport for the predictor's shared, lock-protected runtime."""

import json
import logging
import select
import socket
from collections import OrderedDict
from concurrent.futures import Future
from threading import Event, Thread

if __package__:
    from . import predictor_schema as spec
else:
    import predictor_schema as spec


MAX_HP = {"drone": 30, "vanguard": 60, "titan_grunt": 120, "saboteur": 40,
          "boss_titan": 350, "boss_orchard": 300, "boss_overmind": 450}
# Map the model's tactical decisions to EnemyBase.INTENTS.
ORDERS = {"rush": "rush", "flank": "dodge_back", "suppress": "keep_distance",
          "retreat": "dodge_back", "feint": "guard_break", "protect_objective": "block"}


def snapshot_tick(enemy, player, actions):
    kind = enemy["type"]
    distance = (0.15, 0.45, 0.85)[enemy["dist"]]
    hp = min(1.0, max(0.0, enemy["hp"] / MAX_HP[kind]))
    # Snapshots omit angle, stamina, cooldown, cover, objective range and nearby
    # allies. Use neutral inputs for those channels, not energy as stamina.
    return [
        distance, 0, 1, min(1.0, max(0.0, player["hp"] / 200)), 0.5, hp, 0.5,
        int(bool(actions) and actions[-1] in (1, 2, 5)),
        int(player["dodging"]), int(player["blocking"]), 0, 0.5, 0.5,
        int(kind == "drone"), int(kind not in ("drone", "saboteur")), int(kind == "saboteur"),
    ]


def normalize(packet):
    if not isinstance(packet, dict):
        raise ValueError("Expected a JSON object")
    entries = next((packet[k] for k in ("enemies", "units", "agents") if k in packet), None)
    if entries is None:
        features = packet.get("features")
        if (isinstance(features, list) and features and isinstance(features[0], list)
                and features[0] and isinstance(features[0][0], list)):
            entries = [{"history": history} for history in features]
        else:
            entries = [packet]
    if not isinstance(entries, list):
        raise ValueError("Expected an enemy array")
    enemies = []
    for index, entry in enumerate(entries[:spec.BATCH_SIZE]):
        if not isinstance(entry, dict):
            raise ValueError("Expected an enemy object")
        history = entry.get("history", entry.get("features"))
        if not isinstance(history, list):
            raise ValueError("Missing history or features")
        if history and not isinstance(history[0], list):
            width = spec.NUM_FEATURES
            history = [history[i:i + width] for i in range(0, len(history), width)]
        enemy_id = entry.get("enemy_id", entry.get("id", index))
        if type(enemy_id) not in (str, int, float):
            raise ValueError("Expected a numeric or string enemy ID")
        enemies.append({"enemy_id": enemy_id, "history": history})
    return enemies


class UDPBridge:
    def __init__(self, runtime):
        self.runtime = runtime
        self.stop = Event()
        self.started = Future()
        self.worker = Thread(target=self._serve, name="predictor-udp")
        self.histories = OrderedDict()

    def _snapshots(self, packet):
        sid = packet["sid"]
        previous = self.histories.get(sid, {})
        current = {}
        for enemy in packet["enemies"][:spec.BATCH_SIZE]:
            eid = enemy["eid"]
            tick = snapshot_tick(enemy, packet["player"], packet["actions"])
            current[eid] = (previous.get(eid, []) + [tick])[-spec.SEQ_LEN:]
        self.histories[sid] = current
        self.histories.move_to_end(sid)
        if len(self.histories) > 16:
            self.histories.popitem(last=False)
        return [{"enemy_id": eid, "history": history} for eid, history in current.items()]

    def _reply(self, packet):
        kind = packet.get("type")
        reply = {key: packet[key] for key in ("v", "sid", "seq", "ts_ms", "request_id") if key in packet}
        reply.update(status="ok", mission_id=packet.get("mission_id"), tick=packet.get("tick"))
        if kind == "reset":
            # AILink closes its source socket immediately after this one-way message.
            self.histories.pop(packet.get("sid"), None)
            return None
        if kind == "ping":
            reply.update(type="pong", device=self.runtime.device)
            return reply

        snapshots = kind == "predict" and "player" in packet and "actions" in packet
        batch = self._snapshots(packet) if snapshots else normalize(packet)
        result = self.runtime.predict_batch(batch)
        reply.update(type="predict_result", device=result["device"], latency_ms=result["latency_ms"])
        if snapshots:
            reply["intents"] = [
                {"eid": row["enemy_id"], "intent": ORDERS[row["action"]]}
                for row in result["predictions"]
            ]
            # AILink's six slots are player actions, not the model's six tactical classes.
            # Use the same recent-action distribution as AILink._local_predict.
            recent = packet["actions"][-8:] or [0]
            reply["probs"] = [recent.count(i) / len(recent) for i in range(6)]
        else:
            reply["predictions"] = result["predictions"]
        return reply

    def __enter__(self):
        config = json.loads((spec.ROOT / "contract/config.json").read_text(encoding="utf-8"))
        host = config["udp_predict_host"]
        if host != "127.0.0.1":
            raise ValueError("The predictor must use IPv4 loopback")
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            self.sock.bind((host, config["udp_predict_port"]))
            self.sock.setblocking(False)
            self.worker.start()
            self.started.result()
        except Exception:
            self.sock.close()
            raise
        return self

    def __exit__(self, *_):
        self.stop.set()
        self.worker.join()
        self.sock.close()

    def _serve(self):
        try:
            self.runtime.warm_worker()
        except Exception as exc:
            self.started.set_exception(exc)
            return
        self.started.set_result(None)
        while not self.stop.is_set():
            try:
                if not select.select([self.sock], [], [], 0.1)[0]:
                    continue
                data, sender = self.sock.recvfrom(65535)
                packet = json.loads(data.decode("utf-8"))
                reply = self._reply(packet)
                if reply is None:
                    continue
                self.sock.sendto(json.dumps(reply, separators=(",", ":"), ensure_ascii=False,
                                            allow_nan=False).encode("utf-8"), sender)
            except ConnectionResetError:
                # Windows reports a closed peer on the following UDP receive.
                continue
            except Exception as exc:
                logging.warning("UDP predictor dropped a packet: %s", exc)
