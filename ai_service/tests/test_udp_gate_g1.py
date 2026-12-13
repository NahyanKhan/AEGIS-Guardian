"""Measure every loopback round trip at the game tick rate, including packet one."""

import json
from pathlib import Path
import socket
import statistics
import sys
from time import perf_counter, sleep

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from ai_service.app.telemetry import CONFIG, read_health
from ai_service.tests.test_dual_services import services


def main():
    destination = (CONFIG["udp_predict_host"], CONFIG["udp_predict_port"])
    row = [.4, 0, 1, .7, .5, .8, .2, 1, 0, 0, 0, .4, .3, 1, 0, 0]
    enemies = [{"enemy_id": str(i), "history": [row] * 32} for i in range(8)]
    samples = []
    with services() as baseline, socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.settimeout(1)
        sock.connect(destination)
        start = perf_counter()
        for tick in range(20):
            key = ("enemies", "units", "agents")[tick % 3]
            packet = {key: enemies, "mission_id": 3, "seq": tick + 100,
                      "tick": tick, "request_id": f"g1-{tick}"}
            encoded = json.dumps(packet, separators=(",", ":")).encode()
            sleep(max(0, start + tick * .1 - perf_counter()))
            sent = perf_counter()
            sock.send(encoded)
            data = sock.recv(65535)
            samples.append((perf_counter() - sent) * 1000)
            reply = json.loads(data)
            assert reply["status"] == "ok" and reply["device"] == "NPU"
            assert all(reply[k] == packet[k] for k in ("mission_id", "seq", "tick", "request_id"))
            assert len(reply["predictions"]) == 8
            for enemy, prediction in zip(enemies, reply["predictions"]):
                assert prediction["enemy_id"] == enemy["enemy_id"]
                for head in ("action_probs", "intent_probs"):
                    assert len(prediction[head]) == 6 and abs(sum(prediction[head]) - 1) < 1e-4
        assert read_health("predictor")["calls"] >= baseline["predictor"]["calls"] + 20
    print(f"G1 NPU: {len(samples)} replies, mean {statistics.mean(samples):.3f} ms, "
          f"max {max(samples):.3f} ms, under 20 ms: {sum(t < 20 for t in samples)}/20")
    assert max(samples) < 20, samples


if __name__ == "__main__":
    main()
