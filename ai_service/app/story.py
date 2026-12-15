"""Shared local story catalog and fail-closed radio text policy."""

import json
from pathlib import Path
import re
import unicodedata

CATALOG = Path(__file__).resolve().parents[2] / "game/audio/story_facts.json"
BRANDS = (
    "amd", "ryzen", "radeon", "epyc", "threadripper", "nvidia", "geforce",
    "quadro", "rtx", "gtx", "cuda", "apple", "macbook", "qualcomm", "snapdragon",
    "mediatek", "exynos", "samsung", "adreno", "mali", "huawei", "kirin", "tensor",
    "advancedmicrodevices", "arm", "cortex", "bionic", "xilinx",
    "dimensity", "blackwell", "tegra", "athlon",
)
CLAIM = re.compile(
    r"\b(?:zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|"
    r"\w+teen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundreds?|thousands?|millions?|billions?|trillions?|"
    r"half|double|triple|twice|percent|per cent|times|faster|fastest|benchmark\w*|"
    r"fps|tops|[kmgt]?flops|[kmgt]?hz|[kmgt]i?b|[km]?watts?|ms|milliseconds?|"
    r"(?:kilo|mega|giga|tera)?(?:hertz|bytes?|bits?)|core|cores|threads|"
    r"frames per second|tokens per second|operations per second)\b"
)


def allowed(text):
    if not isinstance(text, str) or not text.strip() or len(text) > 220:
        return False
    value = unicodedata.normalize("NFKC", text).lower()
    if not re.fullmatch(r"[a-z .,!?'\-:]+", value) or not re.search("[a-z]", value):
        return False
    compact = re.sub("[^a-z]", "", value)
    # Keep the fictional Core Complex and Cloud Core distinct from hardware specs.
    prose = value.replace("core complex", "").replace("cloud core", "")
    return not CLAIM.search(prose) and not any(name in compact for name in BRANDS)


STORIES = json.loads(CATALOG.read_text(encoding="utf-8"))
for key, entry in STORIES.items():
    if not allowed(entry["line"]) or not allowed(entry["fact"]):
        raise ValueError(f"Unsafe story entry: {key}")


def filtered(text, key):
    return text if allowed(text) else STORIES[key]["line"]
