# AEGIS: Guardian Protocol

## Quick Start (Unlock Protocol v3)

From the repository root, start the local AI services using the prepared Python environment and models.

```powershell
python ai_service/start_ai.py
```

Wait for `AEGIS AI READY` and keep the terminal open. The predictor targets the NPU on HTTP port `9001`, the narrator targets the GPU on HTTP port `9002`, and the game sends predictions over UDP port `5005`. Check the ready banner for the active devices.

Open `project.godot` in Godot 4.7.2-stable (Standard) on Windows. Press **F5** to run `res://game/Main.tscn` with D3D12 and the Mobile renderer (Forward Mobile). Select **PLAY: UNLOCK PROTOCOL (v3)**.

### Live hardware checks

Send GET requests to these local URLs while the services are running.

| Check | URL |
| --- | --- |
| Hardware profile | `http://127.0.0.1:9001/profile` |
| CPU burst | `http://127.0.0.1:9001/proof?kind=cpu_burst` |
| GPU information | `http://127.0.0.1:9001/proof?kind=gpu_info` |
| NPU switch | `http://127.0.0.1:9001/proof?kind=npu_switch` |
| System and service telemetry | `http://127.0.0.1:9002/telemetry` |

Use only live readings for demonstrations. Offline snapshots and unavailable sensors do not establish measured performance. Press **Ctrl+C** in the launcher terminal to stop the services.
