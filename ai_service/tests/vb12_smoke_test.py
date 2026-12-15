"""Exercise the real route with deterministic generation and fault injection."""
import asyncio
from pathlib import Path
import sys
import time
from types import SimpleNamespace
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from ai_service.app import narrator_server as server
from ai_service.app.story import STORIES, allowed, filtered


async def main():
    expected = {
        "hub", "level_1_cpu", "level_2_gpu", "level_3_npu", "level_4_final",
        "unlock_cpu", "unlock_gpu", "unlock_npu", "unlock_final", "side_dust",
        "side_thermal", "side_startup", "side_battery", "secret_reveal",
        "fake_ending", "true_resolution", "board_flip_ending", "radio",
    }
    assert expected <= STORIES.keys()
    for key, entry in STORIES.items():
        assert allowed(entry["line"]) and allowed(entry["fact"]), key
        assert entry["event"] and isinstance(entry["mission_id"], int)
    print(f"PASS VB12 catalog: {len(STORIES)} facts and fallback lines")

    bad = ["NVIDIA wins", "A.M.D.", "Ryzen beats us", "GeForce online",
           "Apple silicon", "Qualcomm Snapdragon", "９９ FPS", "Gains of 25%",
           "double the throughput", "four gigahertz", "60 frames", "10 TOPS", ""]
    for sample in bad:
        assert not allowed(sample), sample
        assert filtered(sample, "hub") == STORIES["hub"]["line"]
    print(f"PASS VB12 guardrail: {len(bad)} unsafe or empty samples rejected")

    runtime = Mock()
    request = SimpleNamespace(app=SimpleNamespace(state=SimpleNamespace(runtime=runtime)))
    for key, entry in STORIES.items():
        body = server.NarrationRequest(story_key=key, event_type=entry["event"],
            mission_id=entry["mission_id"], player_hp_pct=100, active_enemies=0,
            predicted_threat="story")
        runtime.narrate.return_value = {"text": "RTX at 100 FPS"}
        result = await server.narrate(request, body)
        assert result["fallback"] and result["text"] == entry["line"]
        assert runtime.narrate.call_args.kwargs["context"] == entry["fact"]
    body = body.model_copy(update=dict(story_key="secret_reveal", event_type="secret_reveal", mission_id=3))
    runtime.narrate.return_value = {"text": "The vault is calling."}
    assert (await server.narrate(request, body))["fallback"] is False
    with patch.object(server, "STORY_TIMEOUT", 0.01):
        for fault in (RuntimeError("offline"), lambda **kw: time.sleep(0.06),
                      lambda **kw: {"text": "", "skipped_cooldown": True}):
            runtime.narrate.side_effect = fault
            result = await server.narrate(request, body)
            assert result["fallback"] and result["text"] == STORIES["secret_reveal"]["line"]
    print("PASS VB12 /narrate: safe, rejected, offline, timeout and cooldown")


if __name__ == "__main__":
    asyncio.run(main())
