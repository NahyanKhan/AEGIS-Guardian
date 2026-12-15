"""Standalone checks for the exported predictor. Run after train_predictor.py."""

from pathlib import Path
import sys
from time import perf_counter

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from ai_service.app import predictor_schema as spec
from ai_service.app.predictor_runtime import PredictorRuntime, make_batch


def enemies(count, ticks=32):
    rng = np.random.default_rng(42)
    entries = []
    for index in range(count):
        history = rng.random((ticks, spec.NUM_FEATURES), dtype=np.float32)
        angles = rng.uniform(-np.pi, np.pi, ticks)
        history[:, 1] = np.sin(angles)
        history[:, 2] = np.cos(angles)
        history[:, 7:11] = history[:, 7:11] > .6
        history[:, 13:] = np.eye(3)[index % 3]
        entries.append({"enemy_id": str(index), "history": history.tolist()})
    return entries


def check_batch(runtime, entries):
    before = runtime.health()["calls"]
    response = runtime.predict_batch(entries)
    repeated = runtime.predict_batch(entries)
    assert response["device"] == runtime.device
    assert response["predictions"] == repeated["predictions"]
    assert response.get("truncated", False) == (len(entries) > spec.BATCH_SIZE)
    active = entries[:spec.BATCH_SIZE]
    assert len(response["predictions"]) == response["batch_active"] == len(active)
    assert runtime.health()["calls"] == before + (2 if active else 0)
    if not active:
        assert response["latency_ms"] == 0
    for entry, result in zip(active, response["predictions"]):
        assert result["enemy_id"] == entry["enemy_id"]
        for head, label, classes in [
            ("action", "action", spec.ACTIONS), ("intent", "player_intent", spec.INTENTS)
        ]:
            probs = result[head + "_probs"]
            assert len(probs) == len(classes) == 6
            assert all(0 <= p <= 1 for p in probs)
            assert abs(sum(probs) - 1) < 1e-4
            assert result[label] == classes[np.argmax(probs)]
            assert result[head + "_confidence"] == max(probs)


def main():
    spec.raise_priority()
    short = enemies(1, 5)
    batch = make_batch(short)
    assert batch.shape == (8, 32, 16) and batch.dtype == np.float32
    assert not batch[1:].any() and not batch[0, :-5].any()
    np.testing.assert_allclose(batch[0, -5:], short[0]["history"])
    long = enemies(1, 40)
    np.testing.assert_allclose(make_batch(long)[0], long[0]["history"][-32:])

    runtime = PredictorRuntime()
    configured = runtime.requested_device
    for device in dict.fromkeys([configured, "CPU"]):
        if runtime.requested_device != device:
            runtime.switch_device(device)
        assert runtime.health()["calls"] == 0
        for entries in [[], enemies(1), enemies(4), enemies(8), short, long, enemies(9)]:
            check_batch(runtime, entries)
        full = enemies(8)
        samples = []
        for _ in range(200):
            start = perf_counter()
            runtime.predict_batch(full)
            samples.append((perf_counter() - start) * 1000)
        print(f"requested={device} device={runtime.device} mean_ms={np.mean(samples):.4f} "
              f"p50_ms={np.percentile(samples, 50):.4f} p95_ms={np.percentile(samples, 95):.4f}")


if __name__ == "__main__":
    main()
