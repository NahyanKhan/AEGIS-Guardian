"""Shared wire format. Histories run from oldest to newest tick."""

import ctypes
import json
import logging
from pathlib import Path
import sys
from typing import Annotated, Literal

from pydantic import BaseModel, Field, FiniteFloat

ROOT = Path(__file__).resolve().parents[2]
MODEL_PATH = ROOT / "ai_service/models/enemy_predictor.xml"
BATCH_SIZE = 8
SEQ_LEN = 32
NUM_FEATURES = 16
SHAPE = (BATCH_SIZE, SEQ_LEN, NUM_FEATURES)
ACTIONS = ["rush", "flank", "suppress", "retreat", "feint", "protect_objective"]
INTENTS = [
    "aggressive_melee", "ranged_poke", "defensive_block", "evasive_dodge",
    "healing_retreat", "objective_push",
]
# *_norm values are [0,1], angles [-1,1], flags binary and archetypes one-hot.
FEATURE_NAMES = [
    "dist_to_player_norm", "rel_angle_sin", "rel_angle_cos", "player_hp_norm",
    "player_stamina_norm", "enemy_hp_norm", "enemy_cooldown_norm", "player_attacking",
    "player_dodging", "player_blocking", "enemy_in_cover", "dist_to_objective_norm",
    "ally_nearby_norm", "arch_drone", "arch_vanguard_or_titan", "arch_saboteur",
]

Tick = Annotated[list[FiniteFloat], Field(min_length=NUM_FEATURES, max_length=NUM_FEATURES)]


class Enemy(BaseModel):
    enemy_id: str
    history: list[Tick]


class BatchRequest(BaseModel):
    enemies: list[Enemy]


class SwitchRequest(BaseModel):
    device: Literal["NPU", "CPU", "GPU"]


def predictor_config():
    config = json.loads((ROOT / "contract/config.json").read_text(encoding="utf-8"))
    return config.get("predictor_port", 9001), config.get("predictor_device", "NPU")


def raise_priority():
    if sys.platform == "win32":
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.GetCurrentProcess.restype = ctypes.c_void_p
        kernel.SetPriorityClass.argtypes = [ctypes.c_void_p, ctypes.c_uint32]
        ABOVE_NORMAL_PRIORITY_CLASS = 0x00008000
        if not kernel.SetPriorityClass(kernel.GetCurrentProcess(), ABOVE_NORMAL_PRIORITY_CLASS):
            logging.warning("Could not raise priority: %s", ctypes.WinError(ctypes.get_last_error()))
