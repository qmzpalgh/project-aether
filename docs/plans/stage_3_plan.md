# Stage 3 Implementation Plan: Ship Systems, Thermal Loop & Localized Module Repair

**Scope Lock (Gate Discipline):** Implement **ONLY Stage 3**: Scalar Power Distributor (`SYS` / `ENG` / `WEP`, 8 pips), hull thermal loop with radiator vents and **Silent Running**, localized Engineering module damage/repair state machines (debug + thermal-overload faults), physicalized Engineering Bay modules with sparking hazards, diegetic cockpit power/thermal MFDs, toggleable flight autopilot (Drift Hold / Attitude Hold) so the pilot can leave the seat mid-flight, the handheld **Arc Welder** repair tool, Stage 3 `DebugHUD` (live `Ship Heat %`), and Stage 3 `tests/verify_scene.gd`.

Do **NOT** implement Stage 4+ mechanics: no Supercruise/FSD spool, no Keplerian rails, no star system, no moon, no SRV, no O2/fire/hull-breach simulation, no weapons/shields, no high-poly models or custom shaders.

> **CLI Operational Hard Rule:** NEVER invoke `godot` without `-s <script.gd>` (never `--eval`, never bare `godot --headless --path .`, never the editor). ONLY execute:
> - `godot --headless --path . -s res://tests/run_tests.gd` (or with `-- --filter=<substring>`)
> - `godot --headless --path . -s res://tests/verify_scene.gd`

---

## 1. Target Scope & File Boundary Manifest (Swarm Role Split)

### Coordinator (Pre-Swarm)
- `Create`: `docs/plans/stage_3_plan.md`

### Worker 1 (`core-sim`) — Pure Headless `RefCounted` Simulation & Unit Tests
- `Create`: `src/core/systems/power_distributor.gd` (`class_name PowerDistributor`)
- `Create`: `src/core/systems/ship_module.gd` (`class_name ShipModule`)
- `Create`: `src/core/systems/thermal_model.gd` (`class_name ThermalModel`)
- `Create`: `src/core/systems/ship_systems_model.gd` (`class_name ShipSystemsModel`)
- `Create`: `src/core/systems/arc_welder_model.gd` (`class_name ArcWelderModel`)
- `Create`: `src/core/flight/flight_autopilot.gd` (`class_name FlightAutopilot`)
- `Modify`: `src/core/flight/shuttle_flight_model.gd` (additive `thrust_multiplier`, §4.7 — default `1.0` MUST keep every Stage 2 test byte-for-byte passing)
- `Modify`: `src/core/telemetry/debug_hud_snapshot.gd` (additive optional `systems_status`, `tool_status`, `thermal_warning_text`, §4.8)
- `Create`: `tests/test_power_distributor.gd`, `tests/test_thermal_loop.gd`, `tests/test_module_repair.gd`, `tests/test_autopilot_and_welder.gd`
- **Must NOT Touch:** `src/core/math/`, `src/core/physics/`, `src/core/camera/`, `src/core/flight/docking_controller.gd`, `src/core/flight/seat_transition_model.gd`, all pre-existing `tests/*.gd`, `project.godot`, `src/physics/`, `src/entities/`, `src/ui/`, `scenes/`.
- **Headless Constraint:** Zero `SceneTree`/`Node` dependencies under `src/core/`; every script extends `RefCounted`.

### Worker 2 (`godot-scene`) — Godot Scene, Interior Modules, MFDs, Autopilot Wiring, Arc Welder & Scene Verifier
- `Modify`: `project.godot` (§3)
- `Modify`: `src/physics/shuttle_builder.gd` (backwards-compatible `enable_stage3_systems: bool = false`, §5.1)
- `Create`: `src/entities/ship_module_node.gd` (`class_name ShipModuleNode`, §5.2)
- `Create`: `src/entities/arc_welder_tool.gd` (`class_name ArcWelderTool`, §5.4)
- `Modify`: `src/entities/shuttle_controller.gd` (owns `ShipSystemsModel` + `FlightAutopilot`, §5.3)
- `Modify`: `src/entities/player_controller.gd` (tool input, pip/silent/autopilot routing, apparent-accel while unseated, §5.5)
- `Modify`: `src/ui/debug_hud.gd` (optional `SystemsStatusLabel`, `ToolStatusLabel`, `ThermalWarningLabel`, §5.6)
- `Create`: `src/physics/stage3_systems.gd` (`class_name Stage3Systems`), `scenes/stage3_systems.tscn` (§5.7)
- `Modify`: `tests/verify_scene.gd` (verify `res://scenes/stage3_systems.tscn`, §6.2)
- **Must NOT Touch:** `src/core/`, `tests/test_*.gd`, `tests/run_tests.gd`, `tests/test_case.gd`, `scenes/stage1_station.tscn`, `scenes/stage2_flight.tscn`, `src/physics/stage1_station.gd`, `src/physics/stage2_flight.gd`. Stage 1 and Stage 2 scenes MUST still load (all new parameters default to Stage 2 behavior).

### Worker 3 (`verifier`) — Read-Only Audit & CLI Gate Verification
- Edits **NO** files. Runs both CLI commands, audits the diff against this plan and `AGENTS.md`, reports defects by name to the owning worker.

### Delete
- None.

---

## 2. Cold-Cache GDScript Rule & Acyclic `preload()` DAG

`.godot/` is gitignored and `-s` runs do not rebuild the global class cache, so:
1. Every new script declares `class_name <Name>`.
2. Every cross-file project reference (types, `extends`, `.new()`, enums, constants, statics) uses `preload("res://...")` / `extends "res://..."` — never a bare `class_name` identifier from another file.
3. Acyclic DAG:
   - `power_distributor.gd`, `ship_module.gd`, `arc_welder_model.gd` → (no intra-project preloads)
   - `thermal_model.gd` → (no intra-project preloads)
   - `ship_systems_model.gd` → `power_distributor.gd`, `ship_module.gd`, `thermal_model.gd`
   - `flight_autopilot.gd` → `shuttle_flight_model.gd`
   - `ship_module_node.gd` → `ship_module.gd`, `debug_materials.gd`
   - `arc_welder_tool.gd` → `arc_welder_model.gd`, `ship_module_node.gd`
   - `shuttle_controller.gd` → Stage 2 preloads + `ship_systems_model.gd`, `flight_autopilot.gd`, `ship_module_node.gd`
   - `player_controller.gd` → Stage 2 preloads + `arc_welder_tool.gd`
   - `stage3_systems.gd` → Stage 2 scene preloads + `arc_welder_tool.gd`, `ship_module_node.gd`
4. Never call `Vector3d.div_scalar(s)` with `|s| <= 1e-5`.
5. No `push_error()`/`push_warning()` on any expected path (tests treat them as failures).

---

## 3. `project.godot` Wiring

Preserve everything from Stage 2 (`config_version=5`, Jolt, `3d/default_gravity=0.0`, layers 1–7, all 24 `[input]` actions).
- `[application]`: `run/main_scene="res://scenes/stage3_systems.tscn"`
- `[layer_names]`: add `3d_physics/layer_8="ShipModule"` (bit value `128`).
- `[input]` — add 10 Stage 3 actions, same serialization as existing actions (`"deadzone": 0.2`, `"device":-1`, `InputEventKey` with `physical_keycode`, `keycode:0`):

| Action | Key | `physical_keycode` |
|---|---|---|
| `pip_sys` | `1` | `49` |
| `pip_eng` | `2` | `50` |
| `pip_wep` | `3` | `51` |
| `pip_reset` | `4` | `52` |
| `toggle_silent_running` | `X` | `88` |
| `toggle_autopilot` | `H` | `72` |
| `cycle_autopilot_mode` | `U` | `85` |
| `toggle_arc_welder` | `G` | `71` |
| `fire_tool` | `R` | `82` |
| `debug_damage_module` | `P` | `80` |

Total: 34 actions.

---

## 4. Exact `src/core/` APIs, Equations & Contracts

### 4.1 `src/core/systems/power_distributor.gd` (`class_name PowerDistributor extends RefCounted`)
- `enum Pool { SYS = 0, ENG = 1, WEP = 2 }`
- Constants: `TOTAL_PIPS := 8`, `MAX_PIPS_PER_POOL := 4`, `DEFAULT_PIPS := [3, 3, 2]` (SYS, ENG, WEP), `POOL_NAMES := ["SYS", "ENG", "WEP"]`.
- Properties: `var pips: Array[int] = [3, 3, 2]`, `var capacity_factor: float = 1.0` (clamped `[0, 1]`, set by `ShipSystemsModel` from module health).
- Methods:
  - `func reset_balanced() -> void` → `pips = [3, 3, 2]`.
  - `func add_pip(pool: int) -> bool`: returns `false` if `pool` invalid or `pips[pool] >= MAX_PIPS_PER_POOL`. Donor = the other pool with the most pips; tie → the donor is `(pool + 1) % 3` first, then `(pool + 2) % 3`. Returns `false` if donor has `0`. Moves one pip; returns `true`. Invariant: `sum(pips) == TOTAL_PIPS` always.
  - `func get_pips(pool: int) -> int`
  - `func get_pool_fraction(pool: int) -> float` → `pips[pool] / float(MAX_PIPS_PER_POOL) * capacity_factor`.
  - `func get_thrust_multiplier() -> float` → `(0.7 + 0.1 * pips[ENG]) * maxf(capacity_factor, 0.25)` (default 3 pips + full capacity = exactly `1.0`; 4 pips = `1.1`; 0 pips = `0.7`).
  - `func get_overheat_damage_multiplier() -> float` → `1.0 - 0.15 * pips[SYS]` (SYS 3 → `0.55`).
  - `func get_radiator_boost() -> float` → `1.0 + 0.1 * pips[WEP]` (WEP coolant pumps; WEP 2 → `1.2`).
  - `func get_tool_recharge_rate() -> float` → `0.5 + 2.0 * pips[WEP] * capacity_factor` (battery %/s).
  - `func get_pip_heat_w() -> float` → `TOTAL_PIPS * 30000.0 * capacity_factor` (each powered pip dissipates 30 kW).
  - `func format_pips() -> String` → e.g. `"SYS ███░ ENG ███░ WEP ██░░"` using `█` for filled, `░` for empty, 4 cells per pool.

### 4.2 `src/core/systems/ship_module.gd` (`class_name ShipModule extends RefCounted`)
- `enum ModuleState { OPERATIONAL, DAMAGED, OFFLINE, REPAIRING }`
- Constants: `DAMAGED_THRESHOLD := 0.70`, `OFFLINE_THRESHOLD := 0.20`, `REPAIR_COMPLETE := 1.0`, `DAMAGED_OUTPUT := 0.6`, `OFFLINE_OUTPUT := 0.0`.
- Properties: `var module_id: String`, `var display_name: String`, `var integrity: float = 1.0` (clamped `[0, 1]`), `var state: int = OPERATIONAL`, `var damaged_heat_w: float` (extra leak heat while faulted), `var overheat_weight: float` (share of thermal-overload damage), `var _being_welded: bool = false`.
- `func _init(p_id: String, p_name: String, p_damaged_heat_w: float, p_overheat_weight: float) -> void`
- **State machine (hysteresis):**
  - `func apply_damage(amount: float) -> void`: ignores `amount <= 0`; `integrity -= amount`; then `_reevaluate()`.
  - `func apply_repair(amount: float) -> void`: ignores `amount <= 0` and `OPERATIONAL` modules; `integrity += amount`; if `integrity >= REPAIR_COMPLETE` → `integrity = 1.0`, `state = OPERATIONAL`, `_being_welded = false`; else `state = REPAIRING`.
  - `func set_being_welded(active: bool) -> void`: if `active` and state ∈ {`DAMAGED`, `OFFLINE`} → `REPAIRING`; if `!active` and state == `REPAIRING` → `_reevaluate()`.
  - `_reevaluate()`: if `state == OPERATIONAL` and `integrity >= DAMAGED_THRESHOLD` → stays `OPERATIONAL` (no auto-recovery path exists from faulted states other than welding to `1.0`). Otherwise: `integrity <= OFFLINE_THRESHOLD` → `OFFLINE`; else → `DAMAGED` (unless `_being_welded`, then `REPAIRING`).
- Queries: `is_faulted() -> bool` (state != `OPERATIONAL`), `is_sparking() -> bool` (state ∈ {`DAMAGED`, `OFFLINE`}; welding suppresses sparks), `get_output_factor() -> float` (`OPERATIONAL` → `1.0`; `OFFLINE` or (`REPAIRING` with `integrity <= OFFLINE_THRESHOLD`) → `0.0`; otherwise `DAMAGED_OUTPUT`), `get_heat_w() -> float` (`damaged_heat_w` if `is_faulted()` else `0.0`), `get_state_name() -> String` (`"OPERATIONAL"`, `"DAMAGED"`, `"OFFLINE"`, `"REPAIRING"`), `format_status() -> String` → `"%s: %s %d%%" % [display_name, state_name, round(integrity*100)]`.

### 4.3 `src/core/systems/thermal_model.gd` (`class_name ThermalModel extends RefCounted`)
Lumped single-node hull thermal sink with linear radiator conductance (analytic equilibrium):
- Constants: `T_SINK_K := 250.0`, `T_NOMINAL_MAX_K := 500.0` (100% heat), `HEAT_CAPACITY_J_PER_K := 1.0e5`, `RADIATOR_CONDUCTANCE_W_PER_K := 4000.0` (both manifolds healthy, vents open, before WEP boost), `SILENT_LEAK_CONDUCTANCE_W_PER_K := 200.0`, `WARNING_PERCENT := 100.0`, `CRITICAL_PERCENT := 150.0`, `MAX_TEMPERATURE_K := 750.0` (clamp = 200%).
- Properties: `var temperature_k: float = T_SINK_K`, `var vents_open: bool = true`, `var last_heat_in_w: float = 0.0`, `var last_heat_out_w: float = 0.0`.
- Equations:
  - `heat_percent = (temperature_k - T_SINK_K) / (T_NOMINAL_MAX_K - T_SINK_K) * 100.0`
  - `effective_conductance(radiator_factor, radiator_boost)` = vents open: `RADIATOR_CONDUCTANCE_W_PER_K * radiator_factor * radiator_boost`; vents closed: `SILENT_LEAK_CONDUCTANCE_W_PER_K`.
  - `step(dt, heat_in_w, radiator_factor = 1.0, radiator_boost = 1.0)`: if `dt <= 0` return. Exact exponential integration (unconditionally stable): `G = effective_conductance(...)`; `T_eq = T_SINK_K + heat_in_w / G`; `temperature_k = T_eq + (temperature_k - T_eq) * exp(-G * dt / HEAT_CAPACITY_J_PER_K)`; clamp `[T_SINK_K, MAX_TEMPERATURE_K]`; record `last_heat_in_w`, `last_heat_out_w = G * (temperature_k - T_SINK_K)`. (Guard: `G` floor `1.0`.)
  - `static func equilibrium_percent(heat_in_w, conductance) -> float` → `heat_in_w / conductance / (T_NOMINAL_MAX_K - T_SINK_K) * 100.0`.
- Methods: `get_heat_percent() -> float`, `set_heat_percent(p: float) -> void` (test/debug helper), `is_warning() -> bool` (`>= WARNING_PERCENT`), `is_critical() -> bool` (`>= CRITICAL_PERCENT`).

### 4.4 `src/core/systems/ship_systems_model.gd` (`class_name ShipSystemsModel extends RefCounted`)
- Module IDs (constants): `MODULE_REACTOR := "reactor_core"`, `MODULE_RADIATOR_PORT := "radiator_port"`, `MODULE_RADIATOR_STBD := "radiator_stbd"`, `MODULE_POWER_CONDUIT := "power_conduit"`.
- Module table (`id`, `display_name`, `damaged_heat_w`, `overheat_weight`):
  - `reactor_core`, `"Reactor Core"`, `120000.0`, `1.0`
  - `radiator_port`, `"Radiator Port"`, `40000.0`, `0.5`
  - `radiator_stbd`, `"Radiator Stbd"`, `40000.0`, `0.5`
  - `power_conduit`, `"Power Conduit"`, `40000.0`, `0.5`
- Constants: `REACTOR_BASE_HEAT_W := 160000.0`, `THRUSTER_HEAT_W_AT_FULL := 240000.0`, `OVERHEAT_DAMAGE_PER_PERCENT_S := 0.0005`, `SILENT_AUTO_VENT := true`.
- Properties: `power: PowerDistributor`, `thermal: ThermalModel`, `modules: Dictionary` (id → `ShipModule`), `silent_running: bool = false`, `external_heat_w: float = 0.0` (one-frame injection, e.g. welder arc; cleared each `step`), `last_snapshot: SystemsSnapshot`, `auto_vented_last_step: bool = false`.
- Inner class `SystemsSnapshot extends RefCounted`: `heat_percent: float`, `temperature_k: float`, `vents_open: bool`, `silent_running: bool`, `thermal_warning: bool`, `thermal_critical: bool`, `pips: Array[int]`, `capacity_factor: float`, `thrust_multiplier: float`, `heat_in_w: float`, `heat_out_w: float`, `module_states: Dictionary` (id → state name), `module_integrity: Dictionary` (id → float), `sparking_module_ids: Array[String]`, `warning_text: String`.
- Derived factors:
  - `capacity_factor = reactor.get_output_factor() * (0.5 + 0.5 * conduit.get_output_factor())` → pushed into `power.capacity_factor` at the start of each `step`.
  - `radiator_factor = 0.5 * port.get_output_factor() + 0.5 * stbd.get_output_factor()`
- Methods:
  - `func set_silent_running(enabled: bool) -> void` (`thermal.vents_open = !enabled`), `func toggle_silent_running() -> bool`.
  - `func add_pip(pool: int) -> bool`, `func reset_pips() -> void` (delegates).
  - `func damage_module(id: String, amount: float) -> bool` (false if unknown id), `func repair_module(id: String, amount: float) -> bool`, `func set_module_welding(id: String, active: bool) -> void`, `func get_module(id: String) -> ShipModule`.
  - `func compute_heat_in_w(thrust_utilization: float) -> float` = `REACTOR_BASE_HEAT_W + power.get_pip_heat_w() + THRUSTER_HEAT_W_AT_FULL * clampf(thrust_utilization, 0, 1) + Σ module.get_heat_w() + external_heat_w`.
  - `func step(dt: float, thrust_utilization: float = 0.0) -> SystemsSnapshot`:
    1. If `dt <= 0`: return `build_snapshot()` with state untouched.
    2. Update `power.capacity_factor`.
    3. `thermal.step(dt, compute_heat_in_w(...), radiator_factor, power.get_radiator_boost())`; clear `external_heat_w`.
    4. Thermal overload: if `heat_percent > WARNING_PERCENT`, every module takes `OVERHEAT_DAMAGE_PER_PERCENT_S * (heat_percent - 100) * power.get_overheat_damage_multiplier() * module.overheat_weight * dt` damage.
    5. Auto-vent: if `silent_running and SILENT_AUTO_VENT and thermal.is_critical()` → `set_silent_running(false)`, `auto_vented_last_step = true` (else false).
    6. Return `build_snapshot()`.
  - Default equilibrium check (vents open, healthy, 0 thrust, default pips): heat in = 160 kW + 240 kW = 400 kW; G = 4000 × 1.2 = 4800 W/K → ΔT = 83.33 K → **33.3%**. Silent running from that equilibrium: `T_eq` = 2000 K above sink (clamped at 750 K), τ = 500 s → reaches 100% at ≈ 45.5 s and 150% (auto-vent) at ≈ 83 s of game time (slightly sooner once overload damage adds leak heat). Re-opened vents from 150% cool below 50% in ≈ 40 s (τ ≈ 20.8 s).
  - `warning_text`: `""` normally; `"THERMAL WARNING"` at ≥100%; `"THERMAL CRITICAL - MODULE DAMAGE"` at ≥150%; append `" | SILENT RUNNING"` when silent; `"AUTO-VENT: SILENT RUNNING DISENGAGED"` on the step it auto-vents.
  - `func format_mfd_thermal() -> String` (multi-line: heat %, temperature K, vents `OPEN`/`CLOSED (SILENT)`, heat in/out kW, warning) and `func format_mfd_modules() -> String` (one `format_status()` line per module in table order).

### 4.5 `src/core/systems/arc_welder_model.gd` (`class_name ArcWelderModel extends RefCounted`)
- Constants: `MAX_RANGE_M := 2.5`, `REPAIR_RATE_PER_S := 0.25`, `BATTERY_DRAIN_PER_S := 10.0`, `ARC_HEAT_W := 15000.0`, `MIN_BATTERY_TO_FIRE := 1.0`.
- Properties: `equipped: bool = false`, `firing: bool = false`, `battery_percent: float = 100.0`, `last_repair_amount: float = 0.0`, `last_target_id: String = ""`.
- Methods:
  - `func toggle_equipped() -> bool` (holstering forces `firing = false`).
  - `func step(dt: float, trigger_held: bool, target_in_range: bool, recharge_rate_per_s: float) -> float`: returns repair amount to apply this step. If `dt <= 0` → `0`. `firing = equipped and trigger_held and battery_percent >= MIN_BATTERY_TO_FIRE`. If firing: `battery_percent -= BATTERY_DRAIN_PER_S * dt` (floor 0); repair = `REPAIR_RATE_PER_S * dt` if `target_in_range` else `0`. If not firing: `battery_percent += recharge_rate_per_s * dt` (cap 100); repair `0`. Store `last_repair_amount`.
  - `func get_arc_heat_w() -> float` → `ARC_HEAT_W if firing else 0.0`.
  - `func format_status(target_text: String = "") -> String` → `"ARC WELDER: %s | Battery %d%%%s"` with `HOLSTERED` / `READY` / `WELDING` and optional `" | Target: <target_text>"`.

### 4.6 `src/core/flight/flight_autopilot.gd` (`class_name FlightAutopilot extends RefCounted`)
- Preload `ShuttleFlightModelScript`.
- `enum Mode { OFF, DRIFT_HOLD, ATTITUDE_HOLD }`; `DEFAULT_ENGAGE_MODE := Mode.DRIFT_HOLD`.
- Constants: `ATTITUDE_GAIN := 2.0` (rad/s per rad of error), `ATTITUDE_DEADBAND_RAD := 0.002`.
- Properties: `mode: int = OFF`, `selected_mode: int = DRIFT_HOLD`, `hold_basis: Basis`, `hold_velocity_sys: Vector3`.
- Methods:
  - `func engage(model: ShuttleFlightModelScript, p_mode: int = -1) -> void`: `p_mode < 0` → use `selected_mode`; captures `hold_basis = model.orientation.orthonormalized()`, `hold_velocity_sys = model.linear_velocity_sys`; forces `model.set_flight_assist(true)`.
  - `func disengage() -> void`, `func toggle(model) -> bool` (returns engaged), `func cycle_mode() -> int` (`DRIFT_HOLD` ↔ `ATTITUDE_HOLD`; if engaged switches live and keeps captured hold values), `func is_engaged() -> bool`, `func get_mode_name() -> String` (`"OFF"`, `"DRIFT HOLD"`, `"ATTITUDE HOLD"`).
  - `func compute_control(model: ShuttleFlightModelScript) -> ShuttleFlightModelScript.FlightControlInput`: returns zero input when `OFF`. Otherwise:
    - **Attitude:** `q_err = (hold_basis * model.orientation.orthonormalized().inverse()).get_rotation_quaternion()` (shortest path: negate if `w < 0`); axis-angle → `err_sys`; `err_body = model.orientation.inverse() * err_sys`; if `err_body.length() < ATTITUDE_DEADBAND_RAD` → `0`; `target_rate_body = err_body * ATTITUDE_GAIN`; `angular_cmd = target_rate_body / Vector3(FA_MAX_PITCH_RATE, FA_MAX_YAW_RATE, FA_MAX_ROLL_RATE)` clamped `[-1, 1]`.
    - **Linear:** `DRIFT_HOLD`: `v_body = model.orientation.inverse() * hold_velocity_sys`; `linear_cmd = Vector3(v.x / FA_MAX_STRAFE, v.y / FA_MAX_HEAVE, v.z / (FA_MAX_FORWARD if v.z < 0 else FA_MAX_REVERSE)) / model.thrust_multiplier` clamped `[-1, 1]`. `ATTITUDE_HOLD`: `linear_cmd = Vector3.ZERO` (FA ON brakes relative drift to rest).
  - `func format_status() -> String` → `"AUTOPILOT: <mode name>"` (+ `" (SEL: <selected>)"` when OFF).

### 4.7 `src/core/flight/shuttle_flight_model.gd` (Additive Stage 3 Field)
- Add `var thrust_multiplier: float = 1.0` (clamped `[0.0, 2.0]` via `set_thrust_multiplier(m: float) -> void`).
- Multiply every thrust/torque bound (`THRUST_*_N`, `TORQUE_*_NM`, both FA ON clamps and FA OFF direct thrust) **and** FA ON speed targets (`FA_MAX_*_SPEED_MPS`) by `thrust_multiplier`. Angular rate targets and `HARD_*` limits unchanged. With `1.0` the math must be identical to Stage 2.
- Add `func get_thrust_utilization() -> float` → `clampf(max(|last_thrust_utilization_body.x|, |.y|, |.z|), 0, 1)`.

### 4.8 `src/core/telemetry/debug_hud_snapshot.gd` (Additive Stage 3 Fields)
- Add `var systems_status: String = ""`, `var tool_status: String = ""`, `var thermal_warning_text: String = ""`.
- `format_ship_heat()` unchanged. `format_full_overlay()` appends (only if non-empty, in this order, after Stage 2 lines) `systems_status`, `thermal_warning_text`, `tool_status`. Empty fields → output identical to Stage 2.

---

## 5. Godot Scene Integration (`godot-scene`)

### 5.1 `src/physics/shuttle_builder.gd`
- Signature: `static func build(shuttle_root: Node3D, enable_stage2_cockpit: bool = false, enable_stage3_systems: bool = false) -> Dictionary`. `enable_stage3_systems` implies the Stage 2 cockpit.
- When `enable_stage3_systems == false`: exact Stage 2 output.
- When `true`:
  - **Replace** the orange static `ReactorCore`, `RadiatorManifoldPort`, `RadiatorManifoldStbd` with `ShipModuleNode` bodies at the identical positions/sizes (`ReactorCore` `(0,-0.1,4.2)` `1.8×2.8×1.8`; `RadiatorManifoldPort` `(-3.2,-0.2,4.2)` `0.4×2.0×3.0`; `RadiatorManifoldStbd` `(3.2,-0.2,4.2)` `0.4×2.0×3.0`) and add `PowerConduit` at `(2.4,-0.4,6.0)` size `1.0×1.8×1.2` (mirrors `FSDHousing`). Module ids per §4.4. Update `ReactorLabel` text to `"REACTOR CORE"`.
  - Add `EngineeringStatusPanel` `Label3D` on the Engineering/Cargo bulkhead facing aft at `(0.0, 0.6, 1.62)`.
  - Cockpit: add `CockpitPowerMfdLabel` (pips) and `CockpitThermalMfdLabel` (heat/vents/modules/autopilot) `Label3D`s on the console beside the existing three MFDs, plus a Green `InteractableConsole` `SilentRunningConsole` (`console_id = "silent_running"`) and `AutopilotConsole` (`console_id = "autopilot"`) reachable while standing in the cockpit (so a standing player can also toggle).
  - ZERO `CSGShape3D` nodes in `ShuttleGrid`.
  - Return dictionary adds: `"ship_modules"` (Dictionary id → `ShipModuleNode`), `"power_mfd_label"`, `"thermal_mfd_label"`, `"engineering_status_panel"`, `"silent_running_console"`, `"autopilot_console"`.

### 5.2 `src/entities/ship_module_node.gd` (`class_name ShipModuleNode extends StaticBody3D`)
- `setup(p_module_id: String, size: Vector3, material: Material) -> void`; collision layer `2 | 16 | 128` (`ShuttleStatic | Interactive | ShipModule`), `BoxShape3D` collider + `MeshInstance3D` (`BoxMesh`).
- Materials: Green debug material while `OPERATIONAL` (interactive casing); swap to a red `StandardMaterial3D` (`Color(0.85, 0.12, 0.08)`, emission) while `DAMAGED`/`OFFLINE`; yellow (`Color(0.95, 0.8, 0.1)`) while `REPAIRING`.
- `SparkEmitter` child: `GPUParticles3D` is forbidden headless-risk → use `CPUParticles3D` (small orange-white boxes, `emitting` only while sparking) plus a flickering `OmniLight3D` (`SparkLight`).
- `HazardZone` `Area3D` child (box = module size + `0.9 m` margin per axis, mask = layer 3 `Player`): while the module `is_sparking()` and the player body is inside, every `0.6 s` emit `signal hazard_shock(actor: Node, module_id: String)` and apply an impulse to the actor pushing it away from the module center (`2.5 m/s` added to `velocity`). Expose `get_shock_count() -> int`.
- `apply_state(module: ShipModule) -> void` (called by `ShuttleController` each step), `is_sparking() -> bool`, `get_module_id() -> String`, `StatusLabel` `Label3D` above the casing showing `module.format_status()`.

### 5.3 `src/entities/shuttle_controller.gd`
- Owns `var ship_systems: ShipSystemsModel` and `var autopilot: FlightAutopilot` (created in `_init`), and `var ship_module_nodes: Dictionary`.
- `setup(...)` gains backward-compatible optional arg / or new `setup_stage3(build_result: Dictionary) -> void` binding module nodes, MFD labels, consoles. When never called, Stage 2 behavior is unchanged except the always-on systems sim (heat is computed; HUD shows it).
- `step_simulation(delta)` additions (each frame, docked or not):
  1. `flight_model.set_thrust_multiplier(ship_systems.power.get_thrust_multiplier())`.
  2. Free flight: if `autopilot.is_engaged()` and no test override and (pilot unseated **or** player input is zero) → `ctrl = autopilot.compute_control(flight_model)`; any non-zero seated player input disengages the autopilot (manual override).
  3. `ship_systems.step(delta, flight_model.get_thrust_utilization() if undocked else 0.0)` (add welder heat via `ship_systems.external_heat_w` set by the tool before the step).
  4. Push module states into nodes, refresh `CockpitPowerMfdLabel` (`power.format_pips()` + thrust multiplier + capacity), `CockpitThermalMfdLabel` (`format_mfd_thermal()` + autopilot status), `EngineeringStatusPanel` (`format_mfd_modules()`).
- `set_pilot_seated(false)` while `docking_controller.is_free_flying()` and autopilot OFF → `autopilot.engage(flight_model)` (default `DRIFT_HOLD`, FA forced ON). Docking (`DOCKED`) disengages autopilot.
- Hooks: `toggle_silent_running() -> bool`, `is_silent_running() -> bool`, `add_pip(pool: int) -> bool`, `reset_pips() -> void`, `get_pips() -> Array`, `toggle_autopilot() -> bool`, `cycle_autopilot_mode() -> int`, `is_autopilot_engaged() -> bool`, `get_autopilot_mode_name() -> String`, `debug_damage_module(id: String = "reactor_core", amount: float = 0.55) -> bool`, `get_ship_heat_percent() -> float`, `get_systems_snapshot()`, `get_ship_systems()`, `get_module_node(id) -> ShipModuleNode`, `get_interior_apparent_accel_local() -> Vector3` (`-last_linear_accel_body` while free flying, else `Vector3.ZERO`; ShuttleGrid axes == body axes when undocked), `get_systems_status_text() -> String` (`"PWR " + format_pips() + " | " + autopilot.format_status()`), `get_thermal_warning_text() -> String`.

### 5.4 `src/entities/arc_welder_tool.gd` (`class_name ArcWelderTool extends Node3D`)
- Child of the player `Camera3D` at local `(0.28, -0.22, -0.45)`: greybox Green handle box `0.08×0.10×0.30` + nozzle cylinder; `ArcFlash` `OmniLight3D` + `CPUParticles3D` visible only while firing. Hidden when holstered.
- Owns `ArcWelderModel`. `RayCast3D` `WeldRay` from camera, `target_position = Vector3(0, 0, -ArcWelderModel.MAX_RANGE_M)`, `collision_mask = 128` (`ShipModule`).
- `step_tool(delta: float, trigger_held: bool, recharge_rate: float, ship_systems: ShipSystemsModel) -> void`: resolves target `ShipModuleNode` (via `WeldRay` or `set_test_target(node)` override), calls `model.step(...)`, marks `ship_systems.set_module_welding(id, firing and in_range)`, applies `ship_systems.repair_module(id, amount)`, adds `model.get_arc_heat_w()` to `ship_systems.external_heat_w`.
- Hooks: `toggle_equipped() -> bool`, `is_equipped()`, `is_firing()`, `get_battery_percent()`, `get_target_module_id() -> String`, `set_test_target(node: ShipModuleNode) -> void`, `get_status_text() -> String`.

### 5.5 `src/entities/player_controller.gd`
- Creates an `ArcWelderTool` under its camera when `setup_stage3(tool_enabled := true)` is called (Stage 1/2 never call it → unchanged).
- Input routing (standing **or** seated unless noted): `pip_sys`/`pip_eng`/`pip_wep`/`pip_reset` → `shuttle_controller.add_pip/reset_pips`; `toggle_silent_running`; `toggle_autopilot`; `cycle_autopilot_mode`; `debug_damage_module` (reactor `0.55`). Standing only: `toggle_arc_welder`, `fire_tool` (held). Tool is auto-holstered on seat entry.
- While standing inside `ShuttleGrid` and the shuttle is free flying, add `shuttle_controller.get_interior_apparent_accel_local()` to the locomotion gravity acceleration (zero under Drift Hold; linear-thrust apparent gravity otherwise); HUD gravity reflects it.
- Stage 3 HUD fields: `snap.ship_heat_percent = shuttle_controller.get_ship_heat_percent()` whenever the player is inside `ShuttleGrid` or seated (otherwise `-1` → `N/A`), `systems_status`, `thermal_warning_text`, `tool_status` (helmet visor tool telemetry).
- Hooks for verification: `get_arc_welder_tool() -> ArcWelderTool`, `set_test_tool_trigger(held: bool) -> void`.

### 5.6 `src/ui/debug_hud.gd`
- Keep all Stage 1/2 labels. Add `SystemsStatusLabel`, `ThermalWarningLabel` (orange-red font color, hidden when empty), `ToolStatusLabel` (hidden when empty). Getters: `get_systems_status_text()`, `get_thermal_warning_text()`, `get_tool_status_text()`.

### 5.7 `scenes/stage3_systems.tscn` & `src/physics/stage3_systems.gd`
- Same node layout as `stage2_flight.tscn` (copy it; root `Stage3Systems` with script `stage3_systems.gd`). `Stage3Systems.build_stage3()` mirrors `Stage2Flight.build_stage2()` but calls `ShuttleBuilder.build(shuttle_grid, true, true)`, `shuttle_controller.setup_stage3(result)`, `player.setup_stage3(true)`, wires `SilentRunningConsole`/`AutopilotConsole` `interacted` signals, and adds an Engineering Bay `OmniLight3D`.
- Player spawn: standing in the cockpit at the `PilotStandAnchor` (shuttle-local `(0.0, -0.60, -6.1)` + eye offset consistent with Stage 2) facing the seat, Mag-Boots requested, shuttle `DOCKED`.

---

## 6. Executable Verification Plan

### 6.1 Headless Unit Tests (`godot --headless --path . -s res://tests/run_tests.gd`)
All pre-existing Stage 1 + Stage 2 tests MUST pass unmodified, plus ≥16 new tests:
1. **`tests/test_power_distributor.gd` (4):**
   - `test_default_pips_and_total_invariant`: defaults `[3,3,2]`, sum 8, thrust multiplier exactly `1.0`.
   - `test_add_pip_donor_rules_and_cap`: donor = largest other pool, tie-break order, cap at 4 returns `false`, sum stays 8 across 50 random-but-seeded adds.
   - `test_pool_effects_scale_with_capacity`: ENG 4 → `1.1`, ENG 0 → `0.7`; `capacity_factor` 0 → thrust floor `0.25`-scaled; WEP radiator boost; SYS damage multiplier.
   - `test_format_pips_string`.
2. **`tests/test_thermal_loop.gd` (4):**
   - `test_equilibrium_matches_analytic`: step 600 s (dt 0.1) default load → `33.3% ± 0.2`; matches `equilibrium_percent`.
   - `test_silent_running_traps_heat_and_warns`: silent → monotonic rise, crosses 100% (warning) between 40 s and 60 s.
   - `test_auto_vent_on_critical_and_cooldown`: silent until ≥150% auto-vents (`silent_running == false`, warning text), then reopened vents cool back below 50% within 200 s.
   - `test_exponential_step_stability_and_dt_guard`: `dt = 1000` jumps to equilibrium without overshoot; `dt <= 0` no change.
3. **`tests/test_module_repair.gd` (5):**
   - `test_damage_state_transitions`: 1.0 → 0.45 `DAMAGED` (sparking, output 0.6) → 0.1 `OFFLINE` (output 0).
   - `test_hysteresis_requires_full_repair`: weld to 0.9 stays `REPAIRING`/`DAMAGED`, only `1.0` returns `OPERATIONAL`; small damage on healthy module (0.9) stays `OPERATIONAL`.
   - `test_welding_flag_and_sparks_suppressed`.
   - `test_thermal_overload_damages_modules`: pinning heat at 140% (`thermal.set_heat_percent(140.0)` before each of 100 steps of `dt = 0.1`, measuring damage in the overload stage) for 10 s reduces reactor integrity by `0.0005*40*0.55*1.0*10 = 0.11` (±1e-3); radiator by half that.
   - `test_reactor_and_radiator_damage_feed_back_into_power_and_cooling`: damaged reactor → capacity 0.6 → lower thrust multiplier & pip heat, extra 120 kW leak heat; damaged radiator lowers equilibrium conductance.
4. **`tests/test_autopilot_and_welder.gd` (5):**
   - `test_drift_hold_preserves_velocity_and_attitude`: model moving `(0,0,-40)` with spin disturbance; after 10 s, |v − hold| < 0.5 m/s, attitude error < 1°.
   - `test_attitude_hold_brakes_drift_and_holds_heading`: velocity → < 0.5 m/s, attitude error < 1°.
   - `test_autopilot_toggle_cycle_and_fa_forced_on`.
   - `test_arc_welder_repair_battery_and_heat`: 4 s firing on target repairs 1.0 integrity, battery 100 → 60, arc heat 15 kW while firing, recharge when idle, cannot fire at 0 battery, out-of-range yields 0 repair.
   - `test_thrust_multiplier_and_hud_snapshot_compat`: `thrust_multiplier = 1.0` FA OFF accel equals Stage 2 `20 m/s²`, `1.1` → `22 m/s²`; empty Stage 3 snapshot strings → overlay identical to Stage 2; non-empty strings appear in order.

### 6.2 Headless Scene Verification (`godot --headless --path . -s res://tests/verify_scene.gd`)
Extends `SceneTree`, captures engine/script errors via the existing logger, loads `res://scenes/stage3_systems.tscn`, steps physics (use `shuttle_controller.step_simulation()` / large deterministic `dt` loops for long thermal timelines — never wall-clock waits > a few seconds), and asserts:
1. Jolt, `main_scene == "res://scenes/stage3_systems.tscn"`, all 34 `[input]` actions, layer 8 `ShipModule`, 0 `CSGShape3D` nodes in `ShuttleGrid`, 4 `ShipModuleNode`s present in the Engineering Bay with layer bit `128`.
2. Player standing in cockpit; HUD `Ship Heat` reads a live numeric `%` (not `N/A`); `CockpitPowerMfdLabel` / `CockpitThermalMfdLabel` text non-empty.
3. Pip routing: `add_pip(ENG)` ×2 → `[2,4,2]` or per donor rules, thrust multiplier `1.1`, MFD text reflects it; `reset_pips()`.
4. Sit (continuous transition), undock, thrust out of the bay (Stage 2 path), confirm `FREE_FLIGHT`.
5. Silent Running ON → step until `thermal_warning` (HUD `ThermalWarningLabel` visible, heat ≥ 100%) → continue until auto-vent at ≥150% or manual vent; verify heat-induced module integrity loss occurred.
6. `debug_damage_module("reactor_core")` → reactor `DAMAGED`, module node sparking, red material, thrust multiplier reduced.
7. With velocity non-zero, exit pilot seat (continuous `EXITING_SEAT → STANDING`) → autopilot auto-engages `DRIFT HOLD`; over 120 frames velocity vector and attitude held (|Δv| < 0.5 m/s, attitude drift < 1°), `FA ON`.
8. Move the player to Engineering (teleport-free: drive `global_position` along the corridor in steps or use locomotion test input), confirm `HazardZone` shock fires at least once near the sparking reactor, equip welder, `set_test_target(reactor)` + `set_test_tool_trigger(true)` until reactor `OPERATIONAL` (≤ ~5 s sim), sparks stop, green material restored, battery decreased.
9. Vents open → heat decreases over sim time; all four HUD fields (`Grid ID`, `Local Gravity`, `Local Velocity`, live `Ship Heat %`) non-empty and updating → 0 errors → print `[PASS] Stage 3 scene verification passed with 0 errors.` → `quit(0)`.

### 6.3 Gate
Stage 3 is complete only when `@verifier` reports both commands exit `0` with zero `SCRIPT ERROR`/`ERROR:` lines, and `scenes/stage1_station.tscn` / `scenes/stage2_flight.tscn` remain loadable (no signature breaks).
