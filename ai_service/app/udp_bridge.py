"""Local datagram transport for the predictor's shared, lock-protected runtime."""

import json
import logging
import select
import socket
from concurrent.futures import Future
from threading import Event, Thread

if __package__:
    from . import predictor_schema as spec
else:
    import predictor_schema as spec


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
                result = self.runtime.predict_batch(normalize(packet))
                reply = {
                    "status": "ok", "device": result["device"], "latency_ms": result["latency_ms"],
                    "mission_id": packet.get("mission_id"), "tick": packet.get("tick"),
                    "predictions": result["predictions"],
                }
                for field in ("seq", "request_id"):
                    if field in packet:
                        reply[field] = packet[field]
                self.sock.sendto(json.dumps(reply, separators=(",", ":"), ensure_ascii=False,
                                            allow_nan=False).encode("utf-8"), sender)
            except Exception as exc:
                logging.warning("UDP predictor dropped a packet: %s", exc)
