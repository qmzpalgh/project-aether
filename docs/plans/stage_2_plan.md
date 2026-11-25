# Stage 2 Implementation Plan: 6-DoF Newtonian Flight & Docking

**Scope Lock (Gate Discipline):** Implement **ONLY Stage 2** (physical pilot seat interaction inside the Stage 1 shuttle with continuous transform interpolation, 6-DoF Newtonian thruster physics, toggleable Flight Assist `FA ON` with `Rotational Correction` / `FA OFF`, docking clamp & alignment math, undocking/re-docking with the rotating station, diegetic cockpit `Label3D` MFDs + canopy velocity-vector HUD, shared Vehicle Vanity Camera Suite with 4 hull presets + bounded free orbit drone, testable `CombatLockout` interface stub, and Stage 2 `DebugHUD` + `tests/verify_scene.gd`).

Do **NOT** implement Stage 3+ mechanics: no `SYS`/`ENG`/`WEP` power distributor, no live thermal/heat loop or Silent Running, no Arc Welder or localized module damage, and no Stage 4 Supercruise, Keplerian orbital rails, greybox moon, or SRV.

> **CLI Operational Hard Rule:** NEVER invoke `godot` without `-s <script.gd>` (never `--eval`, never bare `godot --headless --path .`). ONLY execute:
> - `godot --headless --path . -s res://tests/run_tests.gd` (or with `-- --filter=<substring>`)
> - `godot --headless --path . -s res://tests/verify_scene.gd`

---

## 1. Target Scope & File Boundary Manifest (Swarm Role Split)

### Coordinator (Pre-Swarm)
- `Create`: `docs/plans/stage_2_plan.md`

### Worker 1 (`core-sim`) — Pure Headless `RefCounted` Simulation & Unit Tests
- `Create`: `src/core/flight/shuttle_flight_model.gd` (`class_name ShuttleFlightModel`)
- `Create`: `src/core/flight/docking_controller.gd` (`class_name DockingController`)
- `Create`: `src/core/flight/seat_transition_model.gd` (`class_name SeatTransitionModel`)
- `Create`: `src/core/camera/combat_lockout.gd` (`class_name CombatLockout`)
- `Create`: `src/core/camera/vanity_camera_model.gd` (`class_name VanityCameraModel`)
- `Modify`: `src/core/telemetry/debug_hud_snapshot.gd` (additive optional `flight_status: String = ""` and `combat_lockout_text: String = ""`; MUST keep all Stage 1 methods/outputs byte-for-byte compatible when empty)
- `Create`: `tests/test_flight_physics.gd`
- `Create`: `tests/test_docking_math.gd`
- `Create`: `tests/test_vanity_camera_and_lockout.gd`
- **Must NOT Touch:** `src/core/math/vector3d.gd`, `src/core/physics/*`, `tests/run_tests.gd`, `tests/test_case.gd`, `tests/test_sanity.gd`, `tests/test_rotating_frame.gd`, `tests/test_physics_grid.gd`, `tests/test_stage1_kinematics.gd`, `tests/verify_scene.gd`, `project.godot`, `src/physics/`, `src/entities/`, `src/ui/`, `scenes/`.
- **Headless Constraint:** Zero `SceneTree` or `Node` dependencies anywhere under `src/core/`. Every script under `src/core/` extends `RefCounted`.

### Worker 2 (`godot-scene`) — Godot Scene, Camera, Cockpit HUD, Docking Integration & Verifier
- `Modify`: `project.godot`
- `Modify`: `src/physics/station_builder.gd` (backwards-compatible `open_docking_slot: bool = false` parameter)
- `Modify`: `src/physics/shuttle_builder.gd` (backwards-compatible cockpit seat console, anchors, diegetic MFDs, canopy vector HUD, exterior visual pods — ZERO `CSGShape3D` nodes)
- `Create`: `src/entities/vehicle_vanity_camera.gd` (`class_name VehicleVanityCamera`)
- `Create`: `src/entities/shuttle_controller.gd` (`class_name ShuttleController`)
- `Modify`: `src/entities/player_controller.gd` (backwards-compatible seated transition + flight/vanity input routing)
- `Modify`: `src/ui/debug_hud.gd` (optional `FlightStatusLabel`, `CombatLockoutLabel`, `set_combat_reticle_visible(bool)`)
- `Create`: `src/physics/stage2_flight.gd` (`class_name Stage2Flight`)
- `Create`: `scenes/stage2_flight.tscn`
- `Modify`: `tests/verify_scene.gd` (updated to verify `res://scenes/stage2_flight.tscn` end-to-end)
- **Must NOT Touch:** `src/core/`, `tests/test_*.gd`, `tests/run_tests.gd`, `tests/test_case.gd`, `scenes/stage1_station.tscn`, `src/physics/stage1_station.gd`.

### Worker 3 (`verifier`) — Read-Only Audit & CLI Gate Verification
- Edits **NO** files (`Read`-only + CLI test/verification runs).

### Delete
- None.

---

## 2. Cold-Cache GDScript Rule & Acyclic `preload()` DAG

Because `.godot/` is gitignored and `godot --headless --path . -s ...` does NOT rebuild `.godot/global_script_class_cache.cfg`:
1. Every new script MUST declare `class_name <Name>` near the top for editor discovery.
2. Every cross-file reference to ANY project script (including type annotations, `extends`, `.new()`, constants/enums, and static calls) MUST use cold-cache `preload("res://...")` / `extends "res://..."`.
3. Keep the `preload()` graph strictly acyclic (DAG):
   - `vector3d.gd` -> `rotating_frame.gd` -> `physics_grid_frame.gd` -> `grid_handoff.gd`
   - `shuttle_flight_model.gd` -> `vector3d.gd`, `rotating_frame.gd`
   - `docking_controller.gd` -> `vector3d.gd`, `rotating_frame.gd`, `physics_grid_frame.gd`, `grid_handoff.gd`
   - `combat_lockout.gd`, `seat_transition_model.gd`, `debug_hud_snapshot.gd` (zero intra-project preloads)
   - `vanity_camera_model.gd` -> `combat_lockout.gd`
   - `vehicle_vanity_camera.gd` -> `vanity_camera_model.gd`, `combat_lockout.gd`
   - `shuttle_controller.gd` -> `vector3d.gd`, `rotating_frame.gd`, `physics_grid_frame.gd`, `grid_handoff.gd`, `shuttle_flight_model.gd`, `docking_controller.gd`, `combat_lockout.gd`, `vanity_camera_model.gd`, `physics_grid_node.gd`, `grid_manager.gd`, `vehicle_vanity_camera.gd`
   - `player_controller.gd` -> Stage 1 preloads + `seat_transition_model.gd`, `shuttle_controller.gd`
   - `stage2_flight.gd` -> `grid_manager.gd`, `physics_grid_node.gd`, `spoke_tram.gd`, `station_builder.gd`, `shuttle_builder.gd`, `shuttle_controller.gd`, `player_controller.gd`, `debug_hud.gd`
4. **Precision Trap:** Never call `Vector3d.div_scalar(s)` with `|s| <= 1e-5`.

---

## 3. `project.godot` Wiring

Update `project.godot` preserving `config_version=5`, `[application]` name/description/features, `common/enable_object_picking=true`, `physics/3d/physics_engine="Jolt Physics"`, `3d/default_gravity=0.0`, `3d/default_gravity_vector=Vector3(0, 0, 0)`, `[rendering]` Forward Plus, and all 12 Stage 1 `[input]` actions:

- **`[application]`:**
  - `run/main_scene="res://scenes/stage2_flight.tscn"`
- **`[layer_names]`:**
  - Preserve layers 1–6 (`StationStatic`, `ShuttleStatic`, `Player`, `FerrousSurface`, `Interactive`, `GridVolume`).
  - Add `3d_physics/layer_7="ShuttleHull"` (bit 7 = `64`).
- **`[input]`** (preserve all 12 Stage 1 actions and add 12 Stage 2 actions with `"deadzone": 0.2`, `"device":-1`, exact Godot 4.7.2 `InputEventKey` serialization using `physical_keycode`):
  - `flight_pitch_up` = `4194320` (Up Arrow)
  - `flight_pitch_down` = `4194322` (Down Arrow)
  - `flight_yaw_left` = `4194319` (Left Arrow)
  - `flight_yaw_right` = `4194321` (Right Arrow)
  - `toggle_flight_assist` = `90` (`Z`)
  - `toggle_rotational_correction` = `67` (`C`)
  - `dock_undock` = `75` (`K`)
  - `toggle_vanity_camera` = `86` (`V`)
  - `vanity_camera_next` = `4194306` (`Tab`)
  - `vanity_camera_prev` = `91` (`[`)
  - `fire_primary` = `74` (`J`)
  - `target_lock` = `84` (`T`)

---

## 4. Exact `src/core/` APIs, Equations & Contracts

### 4.1 `src/core/flight/shuttle_flight_model.gd` (`class_name ShuttleFlightModel extends RefCounted`)
- Preloads:
  - `const Vector3dScript := preload("res://src/core/math/vector3d.gd")`
  - `const RotatingFrameScript := preload("res://src/core/physics/rotating_frame.gd")`
- Constants:
  - `const STANDARD_GRAVITY := 9.81`
  - `const MASS_KG := 42000.0`
  - `const INERTIA_TENSOR_DIAG := Vector3(520000.0, 680000.0, 290000.0)`
  - `const THRUST_FORWARD_N := 840000.0` (`-Z`, `20.0 m/s²`)
  - `const THRUST_REVERSE_N := 420000.0` (`+Z`, `10.0 m/s²`)
  - `const THRUST_LATERAL_N := 336000.0` (`±X`, `8.0 m/s²`)
  - `const THRUST_VERTICAL_N := 420000.0` (`±Y`, `10.0 m/s²`)
  - `const TORQUE_PITCH_NM := 780000.0`
  - `const TORQUE_YAW_NM := 680000.0`
  - `const TORQUE_ROLL_NM := 696000.0`
  - `const FA_MAX_FORWARD_SPEED_MPS := 120.0`
  - `const FA_MAX_REVERSE_SPEED_MPS := 45.0`
  - `const FA_MAX_STRAFE_SPEED_MPS := 35.0`
  - `const FA_MAX_HEAVE_SPEED_MPS := 35.0`
  - `const FA_MAX_PITCH_RATE_RAD_S := 1.1`
  - `const FA_MAX_YAW_RATE_RAD_S := 0.85`
  - `const FA_MAX_ROLL_RATE_RAD_S := 1.6`
  - `const FA_LINEAR_GAIN := 3.5`
  - `const FA_ANGULAR_GAIN := 5.0`
  - `const HARD_SPEED_LIMIT_MPS := 250.0`
  - `const HARD_ANGULAR_SPEED_LIMIT_RAD_S := 4.0`
- Inner classes:
  - `class FlightControlInput extends RefCounted`:
    - `var linear_cmd_body: Vector3 = Vector3.ZERO` (`x` right/left, `y` up/down, `z` reverse/forward where `-Z` is forward; each clamped `[-1, 1]`)
    - `var angular_cmd_body: Vector3 = Vector3.ZERO` (`x` pitch, `y` yaw, `z` roll; each clamped `[-1, 1]`)
  - `class RotationalCorrectionContext extends RefCounted`:
    - `var active: bool = false`
    - `var frame_origin_d: Vector3dScript = null`
    - `var frame_omega_sys: Vector3 = Vector3.ZERO`
    - `var frame_linear_vel_sys: Vector3 = Vector3.ZERO`
  - `class FlightTelemetrySnapshot extends RefCounted`:
    - `var position_d: Vector3dScript = null`
    - `var orientation: Basis = Basis.IDENTITY`
    - `var linear_velocity_sys: Vector3 = Vector3.ZERO`
    - `var linear_velocity_body: Vector3 = Vector3.ZERO`
    - `var angular_velocity_body: Vector3 = Vector3.ZERO`
    - `var linear_accel_body: Vector3 = Vector3.ZERO`
    - `var apparent_gravity_g_body: Vector3 = Vector3.ZERO` (`-linear_accel_body / STANDARD_GRAVITY`)
    - `var thrust_utilization_body: Vector3 = Vector3.ZERO`
    - `var flight_assist_enabled: bool = true`
    - `var rotational_correction_enabled: bool = true`
    - `var rotational_correction_active: bool = false`
    - `var speed_mps: float = 0.0`
    - `var prograde_dir_body: Vector3 = Vector3.FORWARD`
- Properties:
  - `var position_d: Vector3dScript`
  - `var orientation: Basis = Basis.IDENTITY`
  - `var linear_velocity_sys: Vector3 = Vector3.ZERO`
  - `var angular_velocity_body: Vector3 = Vector3.ZERO`
  - `var flight_assist_enabled: bool = true`
  - `var rotational_correction_enabled: bool = true`
  - `var rotational_correction_active: bool = false`
  - `var last_linear_accel_body: Vector3 = Vector3.ZERO`
  - `var last_thrust_utilization_body: Vector3 = Vector3.ZERO`
- Methods & Equations:
  - `func _init() -> void`
  - `func reset_state(p_pos_d: Vector3dScript, p_orientation: Basis, p_vel_sys: Vector3 = Vector3.ZERO, p_ang_vel_body: Vector3 = Vector3.ZERO) -> void`
  - `func toggle_flight_assist() -> bool` / `func set_flight_assist(enabled: bool) -> void`
  - `func toggle_rotational_correction() -> bool` / `func set_rotational_correction(enabled: bool) -> void`
  - `func get_max_linear_accel_body(dir_sign: Vector3) -> Vector3` (returns per-axis max accel using `THRUST_FORWARD_N` when `dir_sign.z <= 0`, `THRUST_REVERSE_N` when `dir_sign.z > 0`, `THRUST_LATERAL_N` on X, `THRUST_VERTICAL_N` on Y divided by `MASS_KG`)
  - `func get_max_angular_accel_body() -> Vector3` (`Vector3(TORQUE_PITCH_NM, TORQUE_YAW_NM, TORQUE_ROLL_NM) / INERTIA_TENSOR_DIAG`)
  - `func get_linear_velocity_body() -> Vector3` (`orientation.orthonormalized().inverse() * linear_velocity_sys`)
  - `func get_apparent_gravity_g_body() -> Vector3` (`-last_linear_accel_body / STANDARD_GRAVITY`)
  - `func build_snapshot() -> FlightTelemetrySnapshot`
  - `func step(control: FlightControlInput, dt: float, rc_context: RotationalCorrectionContext = null) -> FlightTelemetrySnapshot`:
    - If `dt <= 0.0`: update `rotational_correction_active` safely, keep state untouched, return `build_snapshot()`.
    - Clamp `linear_cmd_body` and `angular_cmd_body` components to `[-1.0, 1.0]`.
    - `rotational_correction_active = flight_assist_enabled and rotational_correction_enabled and rc_context != null and rc_context.active`.
    - Compute body-frame reference velocity `v_ref_body`, centripetal feed-forward `a_cent_ff_body`, and angular velocity `omega_ref_body`:
      - When `rotational_correction_active`:
        - `rel_r_sys = position_d.to_local_vector3(rc_context.frame_origin_d)` (or `position_d.to_vector3()` if `frame_origin_d == null`).
        - `v_ref_sys = rc_context.frame_linear_vel_sys + rc_context.frame_omega_sys.cross(rel_r_sys)`
        - `a_cent_sys = rc_context.frame_omega_sys.cross(rc_context.frame_omega_sys.cross(rel_r_sys))`
        - `v_ref_body = inv_b * v_ref_sys`, `a_cent_ff_body = inv_b * a_cent_sys`, `omega_ref_body = inv_b * rc_context.frame_omega_sys`.
      - Otherwise: all reference terms are `Vector3.ZERO`.
    - **Translation control law (body frame):**
      - If `flight_assist_enabled`:
        - `target_rel_vel_body = Vector3(cmd_lin.x * FA_MAX_STRAFE_SPEED_MPS, cmd_lin.y * FA_MAX_HEAVE_SPEED_MPS, cmd_lin.z * (FA_MAX_FORWARD_SPEED_MPS if cmd_lin.z < 0.0 else FA_MAX_REVERSE_SPEED_MPS))`
        - `vel_error_body = (v_ref_body + target_rel_vel_body) - vel_body`
        - `desired_accel_body = vel_error_body * FA_LINEAR_GAIN + a_cent_ff_body`
        - Clamp each axis of `desired_accel_body` to its asymmetrical thruster bounds `[-neg_max, +pos_max]` where `+X/-X = THRUST_LATERAL_N / MASS_KG`, `+Y/-Y = THRUST_VERTICAL_N / MASS_KG`, `-Z = THRUST_FORWARD_N / MASS_KG`, `+Z = THRUST_REVERSE_N / MASS_KG`.
      - Else (`FA OFF`):
        - Direct Newtonian thrust: `accel_body.x = cmd_lin.x * THRUST_LATERAL_N / MASS_KG`, `accel_body.y = cmd_lin.y * THRUST_VERTICAL_N / MASS_KG`, `accel_body.z = cmd_lin.z * (THRUST_FORWARD_N if cmd_lin.z < 0.0 else THRUST_REVERSE_N) / MASS_KG`.
    - **Rotation control law (body frame):**
      - If `flight_assist_enabled`:
        - `target_omega_body = omega_ref_body + Vector3(cmd_ang.x * FA_MAX_PITCH_RATE_RAD_S, cmd_ang.y * FA_MAX_YAW_RATE_RAD_S, cmd_ang.z * FA_MAX_ROLL_RATE_RAD_S)`
        - `desired_alpha = (target_omega_body - angular_velocity_body) * FA_ANGULAR_GAIN`
        - Clamp per-axis `desired_alpha` to `[-max_alpha, +max_alpha]` (`TORQUE_*_NM / INERTIA_TENSOR_DIAG`).
      - Else (`FA OFF`):
        - `torque_body = Vector3(cmd_ang.x * TORQUE_PITCH_NM, cmd_ang.y * TORQUE_YAW_NM, cmd_ang.z * TORQUE_ROLL_NM)`
        - Euler rigid-body gyroscopic equation: `I_omega = INERTIA_TENSOR_DIAG * angular_velocity_body`, `gyro = angular_velocity_body.cross(I_omega)`, `alpha_body = (torque_body - gyro) / INERTIA_TENSOR_DIAG`.
    - Integrate:
      - `accel_sys = orientation * accel_body`
      - `linear_velocity_sys += accel_sys * dt` (clamp length `<= HARD_SPEED_LIMIT_MPS`)
      - `position_d = position_d.add(Vector3dScript.from_vector3(linear_velocity_sys * dt))`
      - `angular_velocity_body += alpha_body * dt` (clamp length `<= HARD_ANGULAR_SPEED_LIMIT_RAD_S`)
      - Integrate orientation via `omega_sys = orientation * angular_velocity_body`; if `omega_sys.length() > 1e-8`, `orientation = (Basis(omega_sys.normalized(), omega_sys.length() * dt) * orientation).orthonormalized()`.
  - `func apply_collision_impulse(normal_sys: Vector3, surface_vel_sys: Vector3 = Vector3.ZERO, restitution: float = 0.2) -> void`:
    - Normalizes `normal_sys` (return if degenerate); computes `rel_v = linear_velocity_sys - surface_vel_sys`; if `rel_v.dot(n) < 0.0`, applies impulse `-(1.0 + clampf(restitution, 0.0, 1.0)) * rel_v.dot(n) * n` to `linear_velocity_sys` and damps `angular_velocity_body *= 0.65`.

### 4.2 `src/core/flight/docking_controller.gd` (`class_name DockingController extends RefCounted`)
- Preloads: `Vector3dScript`, `RotatingFrameScript`, `PhysicsGridFrameScript`, `GridHandoffScript`
- `enum DockingState { DOCKED, UNDOCKING, FREE_FLIGHT, DOCKING_CAPTURE }`
- Constants:
  - `const PAD_LOCAL_POSITION := Vector3(0.0, 0.0, 24.0)`
  - `const PAD_LOCAL_YAW_RAD := PI`
  - `const RC_ZONE_MAX_RADIUS_M := 26.0`
  - `const RC_ZONE_MIN_Z := -4.0`
  - `const RC_ZONE_MAX_Z := 54.0`
  - `const MAX_POSITION_ERROR_M := 2.5`
  - `const MAX_ATTITUDE_ERROR_DEG := 15.0`
  - `const MAX_REL_LINEAR_SPEED_MPS := 2.0`
  - `const MAX_REL_ANGULAR_SPEED_RAD_S := 0.25`
  - `const UNDOCK_RELEASE_DURATION_S := 0.35`
  - `const DOCK_CAPTURE_DURATION_S := 0.45`
  - `const UNDOCK_CLEARANCE_SPEED_MPS := 1.2`
- Inner classes:
  - `class AlignmentStatus extends RefCounted`:
    - `var in_bay_rc_zone: bool = false`
    - `var position_error_local: Vector3 = Vector3.ZERO`
    - `var position_error_m: float = 0.0`
    - `var attitude_error_deg: float = 0.0`
    - `var relative_velocity_station: Vector3 = Vector3.ZERO`
    - `var relative_speed_mps: float = 0.0`
    - `var relative_angular_speed_rad_s: float = 0.0`
    - `var pos_ok: bool = false`
    - `var attitude_ok: bool = false`
    - `var speed_ok: bool = false`
    - `var angular_ok: bool = false`
    - `var can_dock: bool = false`
    - `var status_text: String = ""`
  - `class HandoffPose extends RefCounted`:
    - `var position_d: Vector3dScript = null`
    - `var orientation: Basis = Basis.IDENTITY`
    - `var linear_velocity_sys: Vector3 = Vector3.ZERO`
    - `var angular_velocity_body: Vector3 = Vector3.ZERO`
- Properties:
  - `var state: int = DockingState.DOCKED`
  - `var pad_local_position: Vector3 = PAD_LOCAL_POSITION`
  - `var pad_local_basis: Basis = Basis(Vector3.UP, PAD_LOCAL_YAW_RAD)`
  - `var _undock_timer_s: float = 0.0`
  - `var _capture_timer_s: float = 0.0`
  - `var _capture_start_pos_station: Vector3 = Vector3.ZERO`
  - `var _capture_start_basis_station: Basis = Basis.IDENTITY`
- Methods:
  - `func get_state_name() -> String` (`"DOCKED"`, `"UNDOCKING"`, `"FREE_FLIGHT"`, `"DOCKING_CAPTURE"`)
  - `func is_docked() -> bool` / `func is_free_flying() -> bool` (`state == UNDOCKING or state == FREE_FLIGHT`)
  - `static func compute_station_basis(spin_axis: Vector3, station_angle_rad: float) -> Basis` (`Basis(axis.normalized(), station_angle_rad).orthonormalized()`)
  - `static func compute_undock_handoff(station_origin_d: Vector3dScript, station_frame: RotatingFrameScript, station_angle_rad: float, p_pad_pos_station: Vector3, p_pad_basis_station: Basis, release_vel_station: Vector3 = Vector3.ZERO) -> HandoffPose`:
    - `station_basis = compute_station_basis(station_frame.spin_axis, station_angle_rad)`
    - `pos_d = station_origin_d.add(Vector3dScript.from_vector3(station_basis * p_pad_pos_station))`
    - `orientation = (station_basis * p_pad_basis_station).orthonormalized()`
    - `v_station = release_vel_station + station_frame.compute_tangential_velocity(p_pad_pos_station)` (exact `v_sys = R_st * (v_rel + omega × r_pad)`)
    - `linear_velocity_sys = station_basis * v_station`
    - `omega_sys = station_basis * station_frame.get_omega_vector()`
    - `angular_velocity_body = orientation.inverse() * omega_sys`
  - `func evaluate_alignment(shuttle_pos_d: Vector3dScript, shuttle_basis: Basis, shuttle_vel_sys: Vector3, shuttle_ang_vel_body: Vector3, station_origin_d: Vector3dScript, station_frame: RotatingFrameScript, station_angle_rad: float) -> AlignmentStatus`:
    - Converts shuttle pose, velocity, and angular velocity into station-local coordinates via `inv_station = compute_station_basis(...).inverse()`.
    - `in_bay_rc_zone`: `sqrt(x^2 + y^2) <= RC_ZONE_MAX_RADIUS_M` and `z in [RC_ZONE_MIN_Z, RC_ZONE_MAX_Z]`.
    - `position_error_local = pos_station - pad_local_position`, `position_error_m = position_error_local.length()`.
    - `attitude_error_deg = rad_to_deg(shuttle_basis_station.get_rotation_quaternion().angle_to(pad_local_basis.get_rotation_quaternion()))`.
    - `relative_velocity_station = vel_station - station_frame.compute_tangential_velocity(pos_station)`.
    - `relative_angular_speed_rad_s = (shuttle_ang_vel_station - station_frame.get_omega_vector()).length()`.
    - `pos_ok = position_error_m <= MAX_POSITION_ERROR_M`, `attitude_ok = attitude_error_deg <= MAX_ATTITUDE_ERROR_DEG`, `speed_ok = relative_speed_mps <= MAX_REL_LINEAR_SPEED_MPS`, `angular_ok = relative_angular_speed_rad_s <= MAX_REL_ANGULAR_SPEED_RAD_S`.
    - `can_dock = in_bay_rc_zone and pos_ok and attitude_ok and speed_ok and angular_ok`.
  - `func begin_undock(station_origin_d: Vector3dScript, station_frame: RotatingFrameScript, station_angle_rad: float, clearance_speed_mps: float = UNDOCK_CLEARANCE_SPEED_MPS) -> HandoffPose`:
    - Transitions `DOCKED -> UNDOCKING`, sets `_undock_timer_s = 0.0`, applies upward `+Y` clearance release velocity `Vector3(0.0, clearance_speed_mps, 0.0)` in station pad frame.
  - `func step_undocking(dt: float) -> int`: advances `_undock_timer_s += maxf(dt, 0.0)`; transitions `UNDOCKING -> FREE_FLIGHT` when `_undock_timer_s >= UNDOCK_RELEASE_DURATION_S`.
  - `func begin_dock_capture(alignment: AlignmentStatus, shuttle_pos_station: Vector3, shuttle_basis_station: Basis) -> bool`:
    - Only succeeds if `state == FREE_FLIGHT and alignment != null and alignment.can_dock`. Records start pose, transitions to `DOCKING_CAPTURE`.
  - `func step_dock_capture(dt: float, station_origin_d: Vector3dScript, station_frame: RotatingFrameScript, station_angle_rad: float) -> HandoffPose`:
    - Smoothstep interpolates from `_capture_start_*` to `pad_local_*` over `DOCK_CAPTURE_DURATION_S`; transitions to `DOCKED` at `t >= 1.0`.
  - `static func verify_momentum_handoff_error(pos_station: Vector3, vel_station: Vector3, station_frame: RotatingFrameScript, station_angle_rad: float) -> float`:
    - Cross-checks `GridHandoff.transform_state` (`StationGrid -> SystemFrame`) against `compute_station_basis * (vel_station + omega × pos_station)` and returns error norm (`<= 1e-5`).

### 4.3 `src/core/flight/seat_transition_model.gd` (`class_name SeatTransitionModel extends RefCounted`)
- `enum SeatState { STANDING, ENTERING_SEAT, SEATED, EXITING_SEAT }`
- `const DEFAULT_TRANSITION_DURATION_S := 0.45`
- Properties: `state`, `duration_s`, `progress_01`, `from_transform`, `to_transform`
- Methods:
  - `func _init(p_duration_s: float = DEFAULT_TRANSITION_DURATION_S) -> void`
  - `func begin_enter_seat(from_local: Transform3D, seat_local: Transform3D) -> bool` (valid from `STANDING`)
  - `func begin_exit_seat(seat_local: Transform3D, stand_local: Transform3D) -> bool` (valid from `SEATED`)
  - `func step(dt: float) -> Transform3D` (smoothstep `s = t * t * (3.0 - 2.0 * t)` on origin `lerp` + quaternion `slerp`; transitions `ENTERING_SEAT -> SEATED` and `EXITING_SEAT -> STANDING` at `progress_01 >= 1.0`)
  - `func is_seated() -> bool` / `func is_transitioning() -> bool` / `func is_standing() -> bool` / `func get_state_name() -> String`

### 4.4 `src/core/camera/combat_lockout.gd` (`class_name CombatLockout extends RefCounted`)
- `enum LockoutReason { NONE = 0, VANITY_CAMERA_ACTIVE = 1, DOCKED_SAFE_ZONE = 2, NOT_SEATED = 4 }`
- Properties:
  - `var active_reasons: int = LockoutReason.NONE`
  - `var target_lock_id: String = ""`
  - `var last_blocked_action: String = ""`
- Methods:
  - `func set_reason_active(reason: int, active: bool) -> void` (sets/clears bitflag; clears `target_lock_id = ""` whenever `is_locked_out()`)
  - `func set_vanity_camera_active(active: bool) -> void`
  - `func set_docked_safe_zone(docked: bool) -> void`
  - `func set_pilot_seated(seated: bool) -> void`
  - `func is_locked_out() -> bool` (`active_reasons != LockoutReason.NONE`)
  - `func is_vanity_lockout_active() -> bool` (`(active_reasons & LockoutReason.VANITY_CAMERA_ACTIVE) != 0`)
  - `func is_combat_reticle_visible() -> bool` (`not is_locked_out()`)
  - `func can_lock_targets() -> bool` (`not is_locked_out()`)
  - `func can_fire_weapons() -> bool` (`not is_locked_out()`)
  - `func try_acquire_target_lock(target_id: String) -> bool` (if locked out: sets `last_blocked_action = "TARGET_LOCK"`, clears `target_lock_id`, returns `false`; else stores `target_id` and returns `true`)
  - `func try_fire_weapon() -> bool` (if locked out: sets `last_blocked_action = "FIRE_PRIMARY"`, returns `false`; else clears `last_blocked_action` and returns `true`)
  - `func get_lockout_status_text() -> String` (`"COMBAT: ARMED"` when clear, or `"COMBAT LOCKOUT (%s)"` listing active flags e.g. `VANITY_CAM`, `DOCKED_SAFE`, `UNSEATED`)

### 4.5 `src/core/camera/vanity_camera_model.gd` (`class_name VanityCameraModel extends RefCounted`)
- Preload: `const CombatLockoutScript := preload("res://src/core/camera/combat_lockout.gd")`
- `enum CameraMode { FIRST_PERSON, HULL_PRESET, FREE_ORBIT_DRONE }`
- Constants:
  - `const DEFAULT_DRONE_MIN_RADIUS_M := 6.0`
  - `const DEFAULT_DRONE_MAX_RADIUS_M := 60.0`
  - `const DEFAULT_DRONE_START_DISTANCE_M := 22.0`
  - `const DEFAULT_DRONE_ORBIT_SPEED_RAD_S := 1.8`
  - `const DEFAULT_DRONE_MOVE_SPEED_MPS := 18.0`
  - `const DRONE_MAX_PITCH_RAD := 1.48`
- Inner class `HullCameraPreset extends RefCounted`:
  - `var preset_id: String = ""`, `var display_name: String = ""`, `var local_position: Vector3 = Vector3.ZERO`, `var look_at_local: Vector3 = Vector3.ZERO`, `var up_hint: Vector3 = Vector3.UP`, `var fov_deg: float = 75.0`
- Properties: `mode`, `presets: Array`, `active_preset_index: int = 0`, `combat_lockout: CombatLockoutScript`, `drone_min_radius_m`, `drone_max_radius_m`, `drone_yaw_rad`, `drone_pitch_rad`, `drone_distance_m`, `drone_pan_offset`
- Methods:
  - `static func create_shuttle_presets() -> Array`:
    1. `wingtip` (`"Wingtip Starboard"`, `Vector3(10.5, 2.2, 2.5)` -> `Vector3(0.0, 0.0, -3.0)`, `fov = 72.0`)
    2. `dorsal_spine` (`"Dorsal Spine"`, `Vector3(0.0, 5.2, 9.5)` -> `Vector3(0.0, 0.0, -6.0)`, `fov = 75.0`)
    3. `landing_gear` (`"Landing Skids"`, `Vector3(-6.0, -5.2, 7.0)` -> `Vector3(0.0, -3.5, 0.0)`, `fov = 72.0`)
    4. `thruster_exhaust` (`"Thruster Exhaust"`, `Vector3(4.2, 2.5, 16.5)` -> `Vector3(0.0, 0.0, 0.0)`, `fov = 75.0`)
  - `func _init(p_presets: Array = [], p_lockout: CombatLockoutScript = null) -> void`
  - `func is_vanity_active() -> bool` (`mode != CameraMode.FIRST_PERSON`)
  - `func toggle_vanity_camera() -> bool` (toggles `FIRST_PERSON` <-> `HULL_PRESET` and syncs `combat_lockout`)
  - `func set_first_person() -> void`
  - `func cycle_next_view() -> void` / `func cycle_prev_view() -> void` (cycles presets 0..N-1 -> `FREE_ORBIT_DRONE` -> wraps back to preset 0; engages vanity mode if in `FIRST_PERSON`)
  - `func select_drone_mode() -> void`
  - `func update_free_drone(orbit_delta: Vector2, move_input_local: Vector3, zoom_delta: float, dt: float) -> void` (updates yaw, clamped pitch `[-DRONE_MAX_PITCH_RAD, +DRONE_MAX_PITCH_RAD]`, zoom/move clamped strictly so total local distance stays within `[drone_min_radius_m, drone_max_radius_m]`)
  - `func compute_local_transform() -> Transform3D` (strictly orthonormal transform looking at target using `Transform3D.looking_at` with parallel-up guard)
  - `func get_active_view_name() -> String`
  - `func get_active_fov() -> float`

### 4.6 `src/core/telemetry/debug_hud_snapshot.gd` (Additive Stage 2 Fields)
- Add optional fields:
  - `var flight_status: String = ""`
  - `var combat_lockout_text: String = ""`
- Keep `format_grid_id()`, `format_gravity()`, `format_velocity()`, and `format_ship_heat()` completely unchanged.
- In `format_full_overlay()`, append `flight_status` (if non-empty) and `combat_lockout_text` (if non-empty) after the Stage 1 `"Mode: ..."` line so all Stage 1 unit assertions remain 100% intact.

---

## 5. Godot Scene Integration & Pitfall Mitigations (`godot-scene`)

### 5.1 `src/physics/station_builder.gd`
- Signature: `static func build(station_root: Node3D, tram: Node = null, open_docking_slot: bool = false) -> Dictionary`
- When `open_docking_slot == false`: exact Stage 1 behavior.
- When `open_docking_slot == true`:
  - **Cradle Clearance Fix:** Lower `DockingCradleBeamW/E` to `y = -4.22` (top at `-4.045`, cleanly below shuttle skids bottom `-4.00`) and cap `DockingPylon` top at `-4.05` so undocking has zero initial penetration in Jolt. Add visual-only Green `DockingClampJaws` returned in the dictionary so `ShuttleController` opens them when undocked.
  - Omit `DockingSlotContainment` collider at `z = +46.35` so the `18 m × 10 m` aperture (`x ∈ [-9, +9], y ∈ [-5, +5]`) is physically open for flight.
  - Add exterior greybox `StationExteriorShell` (ring spoke arm, hub hull cylinder/box shell, docking approach beacon frame posts at `z = +58, +78, +100`) so flying outside and viewing the rotating station in external/cockpit cams reads cleanly in 3D space.

### 5.2 `src/physics/shuttle_builder.gd`
- Signature: `static func build(shuttle_root: Node3D, enable_stage2_cockpit: bool = false) -> Dictionary`
- **Zero-CSG Mandate:** ZERO `CSGShape3D` nodes anywhere inside `ShuttleGrid`.
- Add Stage 2 cockpit & exterior flight additions (when `enable_stage2_cockpit == true`):
  - `PilotSeatConsole`: Green `InteractableConsole` (`console_id = "pilot_seat"`, `prompt_text = "[F] Enter Pilot Seat"`, placed at `(0.0, -0.55, -7.5)` so `Player` raycast hits it easily from behind/beside the pedestal).
  - `PilotSeatAnchor` (`Node3D` at `(0.0, -0.35, -7.5)`, eye camera at `seat + (0, 0.65, 0) = (0.0, 0.30, -7.5)` looking out `-Z` canopy).
  - `PilotStandAnchor` (`Node3D` at `(0.0, -0.60, -6.1)` safely behind pedestal).
  - Diegetic `Label3D` MFDs: `CockpitMfdLabel` (center flight velocity/FA/RC/dock), `CockpitDockMfdLabel` (left docking distance/angle/speed/capture gate), `CockpitSysMfdLabel` (right apparent gravity `g`/camera view/`CombatLockout` status).
  - `CockpitCanopyHud` (`Node3D` at `(0.0, 0.30, -9.55)`): 3D `BoreSightReticle` (hidden whenever `CombatLockout` is active!), `ProgradeVectorMarker` (green), and `RetrogradeVectorMarker` (orange) driven dynamically from `prograde_dir_body`.
  - Exterior visual-only `NacellePort`, `NacelleStbd`, `DorsalFin`, `MainThrusterBellPort/Stbd` so Vanity Camera exterior views show a clear 3D shuttle silhouette.

### 5.3 Single-`World3D` Floating Active Grid (`src/entities/shuttle_controller.gd`)
- While `DOCKED`:
  - `StationGrid` sits at `Transform3D.IDENTITY`; `ShuttleGrid` is parented to `StationGrid` at `(0, 0, 24)` / `yaw = PI`; `ExteriorStarRing` rotates at `-station_angle_rad` around `Z`.
- While `UNDOCKED` (`UNDOCKING`, `FREE_FLIGHT`, `DOCKING_CAPTURE`):
  - `ShuttleGrid` is reparented to scene root at `Transform3D.IDENTITY` (stationary local physics grid so seated/unseated player transforms stay jitter-free).
  - `StationGrid.transform = Transform3D(inv_shuttle_basis * station_basis_sys, inv_shuttle_basis * (-shuttle_pos_sys))`
  - `ExteriorStarRing.transform = Transform3D(inv_shuttle_basis, Vector3.ZERO)`
  - `DirectionalLight3D.global_basis = inv_shuttle_basis * _base_sun_basis`
- On `DOCKING_CAPTURE -> DOCKED` lock:
  - Atomically re-anchor `StationGrid` to `Transform3D.IDENTITY`, reparent `ShuttleGrid` under `StationGrid` at `(0, 0, 24)` / `yaw = PI`, restore `ExteriorStarRing` rotation to `-station_angle_rad`, call `reset_physics_interpolation()`, rebind `GridManager`, and compute `last_handoff_velocity_error_mps` (`<= 1e-3 m/s`).
- **Hull Collision Check (`cast_motion`):**
  - Uses a `PhysicsShapeQueryParameters3D` with `BoxShape3D(Vector3(6.8, 5.5, 20.2))` offset by `Vector3(0.0, -1.05, 0.2)` (`y ∈ [-3.80, +1.70]` cleanly clear of `DockingCradleBeam` below `-4.045`), `collision_mask = 1` (`StationStatic`).
  - Call `station_grid.force_update_transform()` after moving `StationGrid`.
  - Only call `cast_motion` when `motion.length_squared() > 1e-10`; guard empty `get_rest_info()` dictionary; apply `flight_model.apply_collision_impulse(...)` on hit.
- **Deterministic Test/Verification Hooks on `ShuttleController`:**
  - `request_undock() -> bool`, `request_dock() -> bool`, `toggle_flight_assist() -> bool`, `toggle_rotational_correction() -> bool`, `toggle_vanity_camera() -> bool`, `cycle_vanity_next() -> void`, `select_vanity_drone() -> void`, `try_acquire_target_lock(id: String) -> bool`, `try_fire_weapon() -> bool`, `get_docking_state_name() -> String`, `get_last_handoff_velocity_error_mps() -> float`, `get_shuttle_pos_in_station() -> Vector3`, `set_test_flight_input(linear_cmd: Vector3, angular_cmd: Vector3) -> void`, `step_simulation(delta: float) -> void`.

### 5.4 `src/entities/vehicle_vanity_camera.gd`, `src/entities/player_controller.gd`, `src/ui/debug_hud.gd`
- **`VehicleVanityCamera` (`Node3D`):** Parameterized via `setup(vehicle_anchor, first_person_cam, lockout, presets, canopy_reticle_node)`; swaps `Camera3D.current`, updates `CombatLockout`, toggles `canopy_reticle_node.visible`, and drives hull presets + bounded orbit drone.
- **`PlayerController`:** Supports `SeatTransitionModel` (`STANDING <-> ENTERING_SEAT <-> SEATED <-> EXITING_SEAT`). While seated: skips character gravity/capsule movement, syncs `global_transform` to `ShuttleGrid` seat anchor, routes flight/vanity/weapon-test inputs to `ShuttleController`, updates `DebugHUD` reticle visibility (`debug_hud.set_combat_reticle_visible(lockout.is_combat_reticle_visible())`) and Stage 2 HUD fields.
- **`DebugHUD`:** Keeps all Stage 1 labels intact; adds `FlightStatusLabel` and `CombatLockoutLabel` (hidden when empty) and `set_combat_reticle_visible(visible: bool)`.

### 5.5 `scenes/stage2_flight.tscn` & `src/physics/stage2_flight.gd`
- Wires `GridManager`, `StationGrid` (`StationBuilder.build(station_grid, spoke_tram, true)`), `SpokeTram` (starting at `AT_HUB` `y = -2.0` so Ring `1.0g` remains traversable), `ShuttleGrid` (`ShuttleBuilder.build(shuttle_grid, true)`), `ShuttleController`, `Player` (spawned on Hub walkway `station_local (0.0, -1.1, 6.0)` facing `+Z` toward open shuttle airlock with Mag-Boots pre-requested so player can walk straight into the cockpit), and `DebugHUD`.
- Only `ShuttleController.step_simulation(delta)` updates `star_ring` orientation (never double-rotate in `Stage2Flight`).

---

## 6. Executable Verification Plan

### 6.1 Headless Unit Tests (`godot --headless --path . -s res://tests/run_tests.gd`)
All 18 Stage 1 tests MUST continue passing with zero modifications, plus 14 new Stage 2 unit tests:
1. **`tests/test_flight_physics.gd` (6 tests):**
   - `test_fa_off_newtonian_translation_and_coasting`: Forward/lateral/vertical thrust accelerates at exact `F / m` (`20`, `8`, `10 m/s²`), apparent gravity equals `-accel_body / 9.81`, zero-input coasting preserves velocity indefinitely.
   - `test_fa_off_angular_momentum_conservation`: RCS pitch/yaw/roll accelerates per `INERTIA_TENSOR_DIAG` and holds constant angular speed when torque stops.
   - `test_fa_on_damping_and_velocity_envelope`: Counter-thrust zeroes linear drift and angular rate within thruster limits and respects `FA_MAX_*` speed caps.
   - `test_fa_on_rotational_correction_station_tracking`: Off-axis shuttle with `RC` active tracks rotating station tangential velocity + omega + centripetal acceleration; disabling `RC` drops tracking.
   - `test_asymmetric_thrust_and_collision_impulse`: Verifies forward (`20 m/s²`) vs reverse (`10 m/s²`) thrust asymmetry and `apply_collision_impulse` bounce response.
   - `test_zero_or_negative_dt_guard`: `dt <= 0.0` leaves state invariant with zero errors.
2. **`tests/test_docking_math.gd` (4 tests):**
   - `test_undock_momentum_handoff_precision`: Verifies on-axis and off-axis (`r = (0, -25, 24)`) undocking momentum error `<= 1e-3 m/s`.
   - `test_docking_alignment_tolerances_and_gates`: Verifies position (`<= 2.5 m`), attitude (`<= 15°`), relative linear (`<= 2.0 m/s`), and angular (`<= 0.25 rad/s`) gates.
   - `test_dock_capture_interpolation_and_lock`: Smooth capture interpolates `DOCKING_CAPTURE -> DOCKED` matching rotating pad pose.
   - `test_seat_transition_continuous_interpolation`: Verifies `STANDING -> ENTERING_SEAT -> SEATED -> EXITING_SEAT -> STANDING` smoothstep interpolation with zero teleports.
3. **`tests/test_vanity_camera_and_lockout.gd` (4 tests):**
   - `test_combat_lockout_disables_reticle_locks_and_firing`: Engaging vanity or docked/unseated flags clears `target_lock_id`, hides reticle, and rejects `try_acquire_target_lock` / `try_fire_weapon`; releasing restores armed state.
   - `test_vanity_hull_preset_cycling_and_wrap`: Cycles all 4 presets + drone + wrap back to preset 0 while holding `is_vanity_lockout_active() == true`, and returns cleanly to `FIRST_PERSON`.
   - `test_vanity_free_orbit_drone_radius_and_pitch_bounds`: Clamps orbit distance to `[6.0, 60.0] m` and pitch within `±1.48 rad`, producing orthonormal transforms.
   - `test_debug_hud_snapshot_stage2_and_stage1_compat`: Empty Stage 2 strings preserve exact Stage 1 `format_full_overlay()`, non-empty Stage 2 fields appear cleanly.

### 6.2 Headless Scene Verification (`godot --headless --path . -s res://tests/verify_scene.gd`)
Extends `SceneTree`, captures engine/script errors, loads `res://scenes/stage2_flight.tscn`, steps Jolt physics, and asserts:
1. `Jolt Physics`, `main_scene == "res://scenes/stage2_flight.tscn"`, all 24 `[input]` actions present, 0 `CSGShape3D` nodes in `ShuttleGrid`, mouse uncaptured in headless.
2. Player walks into cockpit, interacts with `PilotSeatConsole` -> continuous `ENTERING_SEAT -> SEATED` transition -> diegetic MFDs & `DebugHUD` live.
3. Undock -> `UNDOCKING -> FREE_FLIGHT`, aft airlock hatch auto-closes, docking clamps open, `last_handoff_velocity_error_mps <= 1e-3`.
4. Thrust forward out open docking slot past `station_local.z > 60.0 m`: apparent gravity `> 0.5g` during burn, `rotational_correction_active` engages inside bay and auto-disengages outside bay.
5. Toggle `FA OFF`: apply forward + roll thrust, release controls, verify Newtonian linear + angular coasting over 20 frames.
6. Vanity Camera Suite: cycle all 4 hull presets + `FREE_ORBIT_DRONE` -> assert `CombatLockout` active, `DebugHUD` reticle hidden, existing target lock cleared, `try_acquire_target_lock` & `try_fire_weapon` return `false`; return to `FIRST_PERSON` -> assert lockout clears and firing succeeds.
7. Toggle `FA ON + RC ON`, align inside station bay, call `request_dock()` -> smooth `DOCKING_CAPTURE -> DOCKED`, `ShuttleGrid` re-parented cleanly under `StationGrid`, `last_handoff_velocity_error_mps <= 1e-3`.
8. Stand up via continuous `EXITING_SEAT -> STANDING` -> verify Ring Concourse `~1.0g` physics intact -> 0 errors -> `quit(0)`.
