"""Loopback HTTP service for tactical radio callouts."""

import asyncio
from contextlib import asynccontextmanager
import logging
from typing import Literal

from fastapi import FastAPI, HTTPException, Request
from pydantic import BaseModel, Field
import uvicorn

if __package__:
    from .narrator_runtime import NarratorRuntime, narrator_config
    from .telemetry import get_system_telemetry, read_health
else:
    from narrator_runtime import NarratorRuntime, narrator_config
    from telemetry import get_system_telemetry, read_health


class NarrationRequest(BaseModel):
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


@app.post("/narrate")
async def narrate(request: Request, body: NarrationRequest):
    try:
        return await asyncio.to_thread(request.app.state.runtime.narrate, **body.model_dump())
    except RuntimeError as exc:
        logging.exception("Narration failed")
        raise HTTPException(503, "Narration unavailable") from exc


@app.post("/switch_device")
async def switch_device(request: Request, body: SwitchRequest):
    try:
        return await asyncio.to_thread(request.app.state.runtime.switch_device, body.device)
    except (RuntimeError, OSError) as exc:
        logging.exception("Narrator device switch failed")
        raise HTTPException(503, "Narrator device unavailable") from exc


if __name__ == "__main__":
    uvicorn.run(app, host="127.0.0.1", port=narrator_config()["narrator_port"], log_level="warning")
