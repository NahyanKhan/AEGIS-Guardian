"""Exercise both HTTP services together, reusing an existing healthy pair."""

from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
import json
from pathlib import Path
import subprocess
import sys
from time import monotonic, sleep
from urllib.request import ProxyHandler, Request, build_opener

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from ai_service.start_ai import PORTS, URLS, read_health, ready


def request_json(service, path, payload=None):
    data = json.dumps(payload).encode() if payload is not None else None
    request = Request(URLS[service] + path, data=data, headers={"Content-Type": "application/json"})
    with build_opener(ProxyHandler({})).open(request, timeout=15) as response:
        return json.load(response)


@contextmanager
def services():
    states = {name: read_health(name) for name in PORTS}
    if all(ready(state) for state in states.values()):
        print("Using existing services.")
        yield states
        return

    launcher = subprocess.Popen(
        [sys.executable, str(ROOT / "ai_service/start_ai.py"), "--stop-on-eof"],
        cwd=ROOT, stdin=subprocess.PIPE,
    )
    try:
        deadline = monotonic() + 48
        while monotonic() < deadline:
            if launcher.poll() is not None:
                raise RuntimeError(f"Launcher exited with code {launcher.returncode}")
            states = {name: read_health(name) for name in PORTS}
            if all(ready(state) for state in states.values()):
                yield states
                return
            sleep(0.25)
        raise TimeoutError("Dual-service startup timed out")
    finally:
        launcher.stdin.close()
        code = launcher.wait(timeout=18)
        if code and sys.exc_info()[0] is None:
            raise RuntimeError(f"Launcher shutdown failed with exit code {code}")


def exercise_predictor():
    enemies = []
    for index in range(8):
        archetype = [int(index % 3 == i) for i in range(3)]
        history = [
            [0.65 - tick / 100, 0, 1, .8, .6, .85, .2, int(tick % 4 == 0),
             0, 0, 0, .7, .3, *archetype]
            for tick in range(32)
        ]
        enemies.append({"enemy_id": str(index), "history": history})
    for _ in range(10):
        reply = request_json("predictor", "/predict_batch", {"enemies": enemies})
        assert reply["device"] == "NPU", reply["device"]
        assert reply["batch_active"] == len(reply["predictions"]) == 8


def exercise_narrator():
    for event, hp, threat, context in [
        ("wave_start", 100, "incoming drones", "Evacuate civilians from the plaza."),
        ("low_hp", 12, "rush", "A healing station is behind the barrier."),
    ]:
        reply = request_json("narrator", "/narrate", {
            "event_type": event, "mission_id": 1, "player_hp_pct": hp,
            "active_enemies": 8, "predicted_threat": threat, "context": context, "force": True,
        })
        assert reply["device"] == "GPU" and not reply["skipped_cooldown"]
        assert reply["text"] and reply["ttft_ms"] > 0 and reply["tokens_per_s"] > 0


def main():
    with services() as baseline:
        with ThreadPoolExecutor(max_workers=2) as pool:
            narrator = pool.submit(exercise_narrator)
            predictor = pool.submit(exercise_predictor)
            predictor.result()
            narrator.result()
        report = request_json("narrator", "/telemetry")
        pred, narr, system = report["predictor"], report["narrator"], report["system"]
        assert ready(pred) and pred["device"] == "NPU", pred
        assert ready(narr) and narr["device"] == "GPU", narr
        assert pred["calls"] >= baseline["predictor"]["calls"] + 10
        assert narr["calls"] >= baseline["narrator"]["calls"] + 2
        assert system["ram_used_gb"] is not None, "RAM telemetry unavailable"
        assert 0 < system["ram_used_gb"] <= system["ram_total_gb"]
        print("Workload       | Live telemetry")
        print(f"NPU predictor  | avg {pred['avg_ms']:.3f} ms   p95 {pred['p95_ms']:.3f} ms")
        print(f"GPU narrator   | last TTFT {narr['last_ttft_ms']:.2f} ms   "
              f"{narr['last_tokens_per_s']:.2f} tok/s")
        print(f"System RAM     | {system['ram_used_gb']:.2f} / {system['ram_total_gb']:.2f} GiB")


if __name__ == "__main__":
    main()
