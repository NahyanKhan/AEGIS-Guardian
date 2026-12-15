# Unlock Protocol · Contract v3

Wire protocol version 2 extends the existing contract. Keep all v1 and v2 messages and fields. See [contract_v3.json](contract_v3.json) for the machine-readable definitions.

## Game requests and service replies

Match each reply to its request by `id`.

| Request | Reply | Timeout and fallback |
| --- | --- | --- |
| `profile` with `id`, `top_n` (default `top_n` is 5) | `profile_r` with `id`, `sequences`, `habits` | After 200 ms use the local profile. |
| `proof` with `id`, `kind` | `proof_r` with `id`, `kind`, `samples` | After 5 s use the latest telemetry. |

Allowed proof kinds are `cpu_burst`, `gpu_info`, `npu_switch`. Each entry in `samples` carries `cpu_per_core`, `power_w`, `pred_dev`, `pred_ms`, `duration_s`.

Additional `narrate.event` values are `level_intro`, `level_unlock`, `side_complete`, `fake_ending`, `secret_reveal`, `final_intro`.

## Enemy type IDs

- `thread_mite`, `load_crusher`, `interrupt_imp`, `boss_bottleneck`
- `pixel_swarm`, `polygon_brute`, `shader_wisp`, `boss_frame_dropper`
- `echo_drone`, `pattern_warden`, `cloud_leech`, `boss_mirror`
- `villain_blaze`, `villain_venom`, `villain_ghost`, `boss_cloud_core`
- `heat_imp`, `vent_blocker`, `boss_thermal`, `dust_bunny`
- `lint_golem`, `boss_clog`, `bloat_slime`, `tray_hoarder`
- `boss_hydra`, `drain_wraith`, `brightness_beast`, `boss_vampire`

## Map markers and groups

Replace `<n>` with the instance number.

- `spawn_player`
- `boss_spawn`
- `proof_camera`
- `lane_p_<n>`
- `lane_e_<n>`
- `lane_switch_<n>`
- `arc_pillar_<n>`
- `district_<n>`
- `orb_spawn_<n>`
- `exit_portal_<n>`
- `cable_anchor_<n>`
- `fan_tower_<n>`
- `lava_zone_<n>`
- `dust_pile_<n>`
- `autostart_node_<n>`
- `charge_node_<n>`

## GameEvents signals required from Person A for VA1

- `lane_switched(lane)`
- `pillar_held(id, held)`
- `district_rendered(id)`
- `orb_stolen`
- `orb_saved`
- `fan_restarted(id)`
- `dust_cleared(pct)`
- `memory_freed(pct)`
- `node_charged(id)`
- `cable_cut(id)`
- `stamp_lit(component)`

## Person A HUD API

- `show_meter(name, value, max)`
- `hide_meter(name)`
- `toast(text, seconds)`
- `typed_prompt(question)`

## Story and final card

Describe opponents as cloud-chained. Never claim rivals lack an NPU. The uncle waited 10 years for the right student.

> Intel Core Ultra 5 · 7 · 9, AI PC
>
> Played on: Core Ultra 5 125H

## Person B loading and persistence

Map filenames follow the map ID under `res://game/world/maps/`. The intro uses `res://game/cinematics/intro.tscn`. Call `LevelLoader.go_to(map_id, host_parent)` with a persistent host or omit the host to use the root LevelContainer. Missing maps leave the current map intact. Wait for `map_loaded` before starting gameplay. Register material or preview scene paths with `register_warmup_resources` or return them from the map's `get_warmup_resources()`. Preview scenes should be visual only because their ready callbacks run during warm-up.

`Progress` loads `user://aegis_v3_progress.json` at startup. Missing, invalid or incompatible saves reset progression in memory. Component unlocks and side completions autosave. Call `save_progress()` after changing other fields directly. Version 3 stores `stamps_lit` as component flags and `reward_chips` as a nonnegative integer. Unlocking a component emits `stamp_lit` when GameEvents provides the signal.
