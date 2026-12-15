"""System snapshots and loopback health checks shared by the HUD and launcher."""

from datetime import datetime, timezone
from http.client import HTTPException
import json
from pathlib import Path
import subprocess
import sys
from threading import Lock, Thread
from time import monotonic
from urllib.request import ProxyHandler, build_opener

try:
    import psutil
except ImportError:
    psutil = None


ROOT = Path(__file__).resolve().parents[2]
CONFIG = json.loads((ROOT / "contract/config.json").read_text(encoding="utf-8"))
PORTS = {"predictor": CONFIG.get("predictor_port", 9001),
         "narrator": CONFIG.get("narrator_port", 9002)}
URLS = {name: f"http://127.0.0.1:{port}" for name, port in PORTS.items()}
_battery_lock = Lock()
_battery = (None, None)
_refresh_at = 0.0
_refreshing = False


def read_health(service: str, timeout: float = 0.5) -> dict:
    # Loopback traffic should never use a system proxy.
    try:
        with build_opener(ProxyHandler({})).open(URLS[service] + "/health", timeout=timeout) as response:
            data = json.load(response)
            if isinstance(data, dict) and "status" in data:
                return data
    except (HTTPException, OSError, ValueError):
        pass
    return {"status": "offline"}


def _refresh_battery():
    global _battery, _refresh_at, _refreshing
    sample = (None, None)
    command = (
        r"Get-CimInstance -Namespace root\wmi -ClassName BatteryStatus "
        "| Select-Object -First 1 PowerOnline,DischargeRate | ConvertTo-Json -Compress"
    )
    try:
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", command],
            capture_output=True, timeout=1, check=True, creationflags=subprocess.CREATE_NO_WINDOW,
        )
        data = json.loads(result.stdout)
        if isinstance(data, dict):
            online, rate = data.get("PowerOnline"), data.get("DischargeRate")
            sample = (online if isinstance(online, bool) else None,
                      rate if type(rate) is int and 0 <= rate < 0xFFFFFFFF else None)
    except (OSError, ValueError, subprocess.SubprocessError):
        pass
    finally:
        with _battery_lock:
            _battery = sample
            _refresh_at = monotonic() + 2
            _refreshing = False


def _battery_snapshot():
    global _refreshing
    with _battery_lock:
        if sys.platform == "win32" and not _refreshing and monotonic() >= _refresh_at:
            _refreshing = True
            Thread(target=_refresh_battery, daemon=True).start()
        return _battery


def get_system_telemetry() -> dict:
    online, discharge = _battery_snapshot()
    memory = psutil.virtual_memory() if psutil else None
    return {
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "cpu_percent": psutil.cpu_percent(interval=None) if psutil else None,
        "ram_used_gb": memory.used / 2**30 if memory else None,
        "ram_total_gb": memory.total / 2**30 if memory else None,
        "ram_percent": memory.percent if memory else None,
        "battery_power_online": online,
        "battery_discharge_mw": discharge,
        "predictor_port": PORTS["predictor"],
        "narrator_port": PORTS["narrator"],
    }
