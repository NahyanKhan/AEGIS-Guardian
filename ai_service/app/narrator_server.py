"""Loopback HTTP service for tactical radio callouts."""

import asyncio
from contextlib import asynccontextmanager
import logging
from typing import Literal

from fastapi import FastAPI, HTTPException, Request
from pydantic import BaseModel, Field
import uvicorn

if __package__:
    from .story import STORIES, filtered
    from .narrator_runtime import NarratorRuntime, narrator_config
    from .telemetry import get_system_telemetry, read_health
else:
    from story import STORIES, filtered
    from narrator_runtime import NarratorRuntime, narrator_config
    from telemetry import get_system_telemetry, read_health


class NarrationRequest(BaseModel):
    story_key: str = Field(default="", max_length=48)
    event_type: str = Field(min_length=1, max_length=48)
    mission_id: int = Field(ge=0)
    player_hp_pct: float = Field(ge=0, le=100)
    active_enemies: int = Field(ge=0)
    predicted_threat: str = Field(max_length=64)
    context: str = Field(default="", max_length=240)
    force: bool = False


class SwitchRequest(BaseModel):
    device: Literal["GPU", "NPU"]


@asynccontextmanager
async def lifespan(app: FastAPI):
    get_system_telemetry()  # Prime the CPU interval and start the background WMI query.
    runtime = await asyncio.to_thread(NarratorRuntime)
    app.state.runtime = runtime
    try:
        yield
    finally:
        await asyncio.to_thread(runtime.close)


app = FastAPI(lifespan=lifespan)


@app.get("/health")
async def health(request: Request):
    return request.app.state.runtime.health()


@app.get("/telemetry")
async def telemetry(request: Request):
    predictor = await asyncio.to_thread(read_health, "predictor")
    return {
        "system": get_system_telemetry(),
        "predictor": predictor,
        "narrator": request.app.state.runtime.health(),
    }


STORY_TIMEOUT = 2.0


@app.post("/narrate")
async def narrate(request: Request, body: NarrationRequest):
    payload = body.model_dump()
    key = payload.pop("story_key")
    if not key:
        matches = [k for k, item in STORIES.items()
                   if item["event"] == body.event_type and item["mission_id"] == body.mission_id]
        key = matches[0] if len(matches) == 1 else ""
    if key:
        entry = STORIES.get(key)
        if not entry or (entry["event"], entry["mission_id"]) != (body.event_type, body.mission_id):
            raise HTTPException(422, "Unknown or mismatched story event")
        # Never queue a forced generation behind a busy device.
        payload.update(context=entry["fact"], predicted_threat="story", force=False)
    try:
        job = asyncio.to_thread(request.app.state.runtime.narrate, **payload)
        result = await asyncio.wait_for(job, timeout=STORY_TIMEOUT if key else None)
    except Exception as exc:
        if key:
            return {"text": entry["line"], "fallback": True}
        logging.exception("Narration failed")
        raise HTTPException(503, "Narration unavailable") from exc
    if key or not result.get("skipped_cooldown"):
        safe = filtered(result.get("text"), key or "radio")
        result.update(fallback=safe != result.get("text"), text=safe)
    return result


@app.post("/switch_device")
async def switch_device(request: Request, body: SwitchRequest):
    try:
        return await asyncio.to_thread(request.app.state.runtime.switch_device, body.device)
    except (RuntimeError, OSError) as exc:
        logging.exception("Narrator device switch failed")
        raise HTTPException(503, "Narrator device unavailable") from exc


if __name__ == "__main__":
    uvicorn.run(app, host="127.0.0.1", port=narrator_config()["narrator_port"], log_level="warning")
