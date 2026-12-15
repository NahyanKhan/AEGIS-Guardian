"""Single-pipeline AEGIS radio narrator with per-device generation telemetry."""

from collections import deque
import gc
import json
import math
from pathlib import Path
import re
from threading import Lock
from time import monotonic

import openvino_genai as genai

try:
    import psutil
except ImportError:
    psutil = None

if __package__:
    from .predictor_schema import raise_priority
else:
    from predictor_schema import raise_priority


ROOT = Path(__file__).resolve().parents[2]
METRICS = ("ttft_ms", "tpot_ms", "tokens_per_s", "generate_ms")


def narrator_config():
    return json.loads((ROOT / "contract/config.json").read_text(encoding="utf-8"))


def clean_callout(raw: str, context: str = "") -> str:
    text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", raw)
    text = re.sub(r"""[*_~#>\x60"“”'‘’\[\]<>]""", "", text)
    text = re.sub(r"\s+", " ", text).strip()
    text = re.sub(r"^(?:[-•]|\d+[.)])\s*", "", text)
    text = re.sub(
        r"^(?:(?:AEGIS(?:[- ](?:OPS|Command))?|Command|Assistant|Radio|Callout|Operator)"
        r"\s*[:\-–—,]\s*)+", "", text, flags=re.I,
    )
    # Preserve the game's location if the model omits or changes a direction.
    directions = r"\b(?:left|right|behind|ahead|north|south|east|west)\b"
    supplied = set(re.findall(directions, context.lower()))
    if supplied and supplied != set(re.findall(directions, text.lower())):
        report = clean_callout(context)
        first = re.split(r"(?<=[.!?])\s+", text, maxsplit=1)[0]
        if (len(first.split()) <= 5 and first.endswith((".", "!", "?"))
                and not re.search(directions, first.lower())):
            combined = f"{first} {report}"
            if len(combined.split()) <= 24 and len(combined) <= 220:
                return combined
        return report
    # Prefer complete sentences over a fragment at the token limit.
    sentences = re.findall(r"[^.!?]+[.!?]+", text)
    chosen = []
    for sentence in sentences[:2]:
        candidate = " ".join(chosen + [sentence.strip()])
        if len(candidate.split()) > 24 or len(candidate) > 220:
            break
        chosen.append(sentence.strip())
    if chosen:
        return " ".join(chosen)
    words = text.split()[:24]
    while words and len(" ".join(words)) > 219:
        words.pop()
    fragment = " ".join(words).rstrip(" ,:;–—-")
    if not fragment:
        raise RuntimeError("Narrator produced no usable text")
    return fragment + "."


class NarratorRuntime:
    def __init__(self, device: str | None = None):
        raise_priority()
        self.config = narrator_config()
        self._lock = Lock()
        self._pipe = None
        self._samples = deque(maxlen=500)
        self._stats = {}
        self.switch_device(device or self.config["narrator_device"])

    def _release(self):
        del self._pipe
        self._pipe = None
        gc.collect()

    def close(self):
        with self._lock:
            self._release()
            self._stats.update(status="closed", model_loaded=False)

    def switch_device(self, new_device: str):
        if new_device not in ("GPU", "NPU"):
            raise ValueError("Expected GPU or NPU")
        with self._lock:
            if self._pipe is not None and self._stats["device"] == new_device:
                return self.health()
            model_dir = ROOT / self.config[f"narrator_model_{new_device.lower()}"]
            if not (model_dir / "openvino_model.xml").is_file():
                raise FileNotFoundError(f"Missing {new_device} narrator model")
            cache = ROOT / "ai_service/cache" / f"llm_{new_device.lower()}"
            cache.mkdir(parents=True, exist_ok=True)
            self._stats = dict(
                status="loading", device=new_device, requested_device=new_device,
                model_loaded=False, calls=0, last_ttft_ms=None, last_tokens_per_s=None,
                last_generate_ms=None, avg_ttft_ms=None, avg_tokens_per_s=None,
            )
            self._release()
            self._samples.clear()
            self._ready_at = 0.0
            options = {"CACHE_DIR": str(cache)}
            if new_device == "NPU":
                options.update(MAX_PROMPT_LEN=512, MIN_RESPONSE_LEN=64)
            try:
                self._pipe = genai.LLMPipeline(str(model_dir), new_device, **options)
                self._pipe.generate(["Status check."], max_new_tokens=1, do_sample=False)
            except Exception:
                self._release()
                self._stats["status"] = "unavailable"
                raise
            self._stats.update(status="ok", model_loaded=True)
            return self.health()

    def health(self):
        rss = psutil.Process().memory_info().rss / 2**20 if psutil else None
        return dict(self._stats, rss_mb=rss)

    def narrate(self, event_type: str, mission_id: int, player_hp_pct: float,
                active_enemies: int, predicted_threat: str, context: str = "",
                force: bool = False) -> dict:
        skipped = dict(text="", device=self._stats["device"], skipped_cooldown=True,
                       **dict.fromkeys(METRICS))
        if not self._lock.acquire(blocking=force):
            return skipped
        try:
            if self._pipe is None:
                raise RuntimeError("Narrator pipeline unavailable")
            if not force and monotonic() < self._ready_at:
                return skipped
            prompt = (
                "You are AEGIS-OPS. Rewrite the report below as a concise radio callout "
                "in English. Preserve locations and directions. No labels or formatting. "
                "Maximum two sentences and 24 words.\n"
                "Example report: Three drones approaching from the east.\n"
                "Callout: Three drones inbound from the east! Take cover.\n"
                f"Mission {mission_id}, HP {player_hp_pct:g}%, enemies {active_enemies}, "
                f"threat {predicted_threat}.\n"
                f"Report: {event_type.replace('_', ' ')}. {context}\nCallout:"
            )
            if predicted_threat == "story":
                prompt = (
                    "As Guardian radio, retell only this fact in a punchy English line. "
                    "Keep the location and meaning. No numbers, specs, brands or labels. "
                    f"Report: {context}\nCallout:"
                )
            result = self._pipe.generate(
                [prompt], max_new_tokens=self.config["narrator_max_new_tokens"], do_sample=False
            )
            self._ready_at = monotonic() + self.config["narrator_cooldown_s"]
            metrics = result.perf_metrics
            values = {
                "ttft_ms": float(metrics.get_ttft().mean),
                "tpot_ms": float(metrics.get_tpot().mean),
                "tokens_per_s": float(metrics.get_throughput().mean),
                "generate_ms": float(metrics.get_generate_duration().mean),
            }
            if not all(math.isfinite(value) for value in values.values()):
                raise RuntimeError("Non-finite narrator metrics")
            text = clean_callout(result.texts[0].strip(), context)
            self._samples.append(values)
            self._stats.update(
                calls=self._stats["calls"] + 1,
                last_ttft_ms=values["ttft_ms"], last_tokens_per_s=values["tokens_per_s"],
                last_generate_ms=values["generate_ms"],
                avg_ttft_ms=sum(s["ttft_ms"] for s in self._samples) / len(self._samples),
                avg_tokens_per_s=sum(s["tokens_per_s"] for s in self._samples) / len(self._samples),
            )
            return dict(text=text, device=self._stats["device"], skipped_cooldown=False, **values)
        finally:
            self._lock.release()
