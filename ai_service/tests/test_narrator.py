"""Run three real GPU generations and verify immediate requests are skipped."""

from pathlib import Path
import re
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from ai_service.app.narrator_runtime import METRICS, NarratorRuntime


def main():
    runtime = NarratorRuntime("GPU")
    try:
        assert runtime.health()["calls"] == 0
        events = [
            ("wave_start", 100, 8, "incoming drones", "Evacuate civilians from the plaza."),
            ("flank_warning", 67, 4, "flank", "Two enemies approaching from the left."),
            ("low_hp", 12, 2, "rush", "A healing station is behind the barrier."),
        ]
        for count, (event, hp, enemies, threat, context) in enumerate(events, 1):
            payload = dict(event_type=event, mission_id=1, player_hp_pct=hp,
                           active_enemies=enemies, predicted_threat=threat, context=context)
            result = runtime.narrate(**payload, force=count > 1)
            text = result["text"]
            print(f"{event}: {text}\n  ttft_ms={result['ttft_ms']:.2f} "
                  f"tokens_per_s={result['tokens_per_s']:.2f} "
                  f"generate_ms={result['generate_ms']:.2f}", flush=True)
            assert result["device"] == "GPU" and not result["skipped_cooldown"]
            assert 0 < len(text) <= 220 and len(text.split()) <= 24
            if event == "flank_warning":
                assert "left" in text.lower()
            if event == "low_hp":
                assert "behind the barrier" in text.lower()
            assert not re.search(r"""[*_~#>\x60"“”'‘’\[\]<\r\n]""", text)
            assert all(result[key] > 0 for key in METRICS)
            skipped = runtime.narrate(**payload, force=False)
            assert skipped["skipped_cooldown"] and not skipped["text"]
            assert all(skipped[key] is None for key in METRICS)
            assert runtime.health()["calls"] == count
    finally:
        runtime.close()


if __name__ == "__main__":
    main()
