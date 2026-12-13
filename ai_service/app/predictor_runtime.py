"""One static OpenVINO request shared safely across HTTP worker threads."""

from collections import deque
import logging
from threading import RLock
from time import perf_counter

import numpy as np
import openvino as ov

if __package__:
    from . import predictor_schema as spec
else:
    import predictor_schema as spec


def softmax(logits):
    weights = np.exp(logits - logits.max(axis=1, keepdims=True))
    return weights / weights.sum(axis=1, keepdims=True)


def make_batch(enemies):
    batch = np.zeros(spec.SHAPE, dtype=np.float32)
    for slot, enemy in enumerate(enemies[:spec.BATCH_SIZE]):
        history = enemy["history"][-spec.SEQ_LEN:]
        if len(history):
            ticks = np.asarray(history, dtype=np.float32)
            if ticks.shape != (len(history), spec.NUM_FEATURES) or not np.isfinite(ticks).all():
                raise ValueError("Each tick must contain 16 finite float32 values")
            batch[slot, -len(history):] = ticks
    return batch


class PredictorRuntime:
    def __init__(self, device: str | None = None):
        self._lock = RLock()
        self._latencies = deque(maxlen=500)
        self._core = ov.Core()
        self._model = self._core.read_model(str(spec.MODEL_PATH))
        tensor = self._model.input()
        if tuple(tensor.shape) != spec.SHAPE or tensor.element_type != ov.Type.f32:
            raise ValueError("Expected static float32 [8, 32, 16] predictor input")
        self.switch_device(device or spec.predictor_config()[1])

    def _compile(self, device):
        cache = spec.ROOT / "ai_service/cache" / f"predictor_{device.lower()}"
        cache.mkdir(parents=True, exist_ok=True)
        compiled = self._core.compile_model(self._model, device, config={"CACHE_DIR": str(cache)})
        request = compiled.create_infer_request()
        warmup = np.zeros(spec.SHAPE, dtype=np.float32)
        for _ in range(5):
            request.infer(warmup)
        return request

    def switch_device(self, new_device: str):
        if new_device not in ("CPU", "GPU", "NPU"):
            raise ValueError("Expected CPU, GPU or NPU")
        with self._lock:
            device = new_device
            try:
                request = self._compile(device)
            except Exception:
                if device == "CPU":
                    raise
                logging.warning("%s unavailable, falling back to CPU", device, exc_info=True)
                device = "CPU"
                request = self._compile(device)
            # Commit only after all warm-ups succeed. Keep latency windows device-specific.
            self._request = request
            self.device = device
            self.requested_device = new_device
            self.calls = 0
            self._latencies.clear()
            return self.health()

    def health(self):
        with self._lock:
            times = self._latencies
            return {
                "status": "ok", "model_loaded": True, "device": self.device,
                "requested_device": self.requested_device, "calls": self.calls,
                "last_ms": times[-1] if times else 0.0,
                "avg_ms": sum(times) / len(times) if times else 0.0,
                "p95_ms": float(np.percentile(times, 95)) if times else 0.0,
            }

    def warm_worker(self):
        """Prime a new inference thread without counting synthetic traffic as game calls."""
        with self._lock:
            outputs = self._request.infer(np.zeros(spec.SHAPE, dtype=np.float32))
            for index in (0, 1):
                softmax(outputs[index]).tolist()

    def predict_batch(self, enemies: list[dict]) -> dict:
        with self._lock:
            active = enemies[:spec.BATCH_SIZE]
            response = {
                "device": self.device, "latency_ms": 0.0,
                "batch_active": len(active), "predictions": [],
            }
            if not active:
                return response
            if len(enemies) > spec.BATCH_SIZE:
                response["truncated"] = True
            start = perf_counter()
            outputs = self._request.infer(make_batch(active))
            actions = softmax(outputs[0][:len(active)])
            intents = softmax(outputs[1][:len(active)])
            for enemy, action, intent in zip(active, actions, intents):
                a, i = action.argmax(), intent.argmax()
                response["predictions"].append({
                    "enemy_id": enemy["enemy_id"],
                    "action": spec.ACTIONS[a], "action_confidence": float(action[a]),
                    "player_intent": spec.INTENTS[i], "intent_confidence": float(intent[i]),
                    "action_probs": action.tolist(), "intent_probs": intent.tolist(),
                })
            response["latency_ms"] = (perf_counter() - start) * 1000
            self._latencies.append(response["latency_ms"])
            self.calls += 1
            return response
