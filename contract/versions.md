# Version lock

| Component | Version |
| --- | --- |
| Godot (Standard, GDScript) | `4.7.2-stable` |
| Rendering driver (Windows) | `d3d12` |
| Python | `3.13.9` (local interpreter) |
| `openvino` | `2026.5.1` |
| `openvino-genai` | `2026.5.1.0` |
| `openvino-tokenizers` | `2026.5.1.0` |
| `huggingface-hub` | `1.33.0` (`< 2.0`) |
| Intel NPU driver | `32.0.100.5600` (Intel AI Boost) |

Python package pins are from [requirements.lock](../requirements.lock).

## A1 rendering driver test on Intel Arc

| Driver | Observed FPS | Errors |
| --- | --- | --- |
| D3D12 (selected) | Locked at 60 FPS | 0 |
| Vulkan | Dips to 57 FPS | 2 Steam layer errors |

Do not upgrade any version after Day 1. OpenVINO/driver changes invalidate CACHE_DIR.
