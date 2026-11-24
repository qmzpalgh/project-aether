# Stage 1 Implementation Plan: Nested Physics Grids & Gravity Transitions

**Scope Lock (Gate Discipline):** Implement **ONLY Stage 1** (`StationGrid`, radial spoke Mag-Lev tram, `0.0g` central docking hub, parked canonical greybox `ShuttleGrid`, first-person player traversal with `WALK` / `EVA_FLOAT` / `MAG_BOOT`, and persistent `DebugHUD`). Do NOT implement Stage 2+ mechanics (no cockpit seating, no 6-DoF ship flight, no Vanity Camera, no thermal/power simulation, no arc welder, no Supercruise/moon/SRV).

> **CLI Operational Hard Rule:** NEVER invoke `godot` without `-s <script.gd>` (never `--eval`, never bare `godot --headless --path .`). ONLY execute:
> - `godot --headless --path . -s res://tests/run_tests.gd` (or with `-- --filter=<substring>`)
> - `godot --headless --path . -s res://tests/verify_scene.gd`

---

## 1. Target Scope & File Boundary Manifest (Swarm Role Split)

### Coordinator (Pre-Swarm)
- `Create`: `docs/plans/stage_1_plan.md`

### Worker 1 (`core-sim`) — Pure Headless `RefCounted` Simulation & Unit Tests
- `Create`: `src/core/physics/rotating_frame.gd` (`class_name RotatingFrame`)
- `Create`: `src/core/physics/physics_grid_frame.gd` (`class_name PhysicsGridFrame`)
- `Create`: `src/core/physics/grid_handoff.gd` (`class_name GridHandoff`)
- `Create`: `src/core/physics/tram_kinematics.gd` (`class_name TramKinematics`)
- `Create`: `src/core/physics/player_locomotion_model.gd` (`class_name PlayerLocomotionModel`)
- `Create`: `src/core/telemetry/debug_hud_snapshot.gd` (`class_name DebugHudSnapshot`)
- `Create`: `tests/test_rotating_frame.gd`
- `Create`: `tests/test_physics_grid.gd`
- `Create`: `tests/test_stage1_kinematics.gd`
- **Must NOT Touch:** `src/core/math/vector3d.gd`, `tests/run_tests.gd`, `tests/test_case.gd`, `tests/test_sanity.gd`, `tests/verify_scene.gd`, `project.godot`, `src/physics/`, `src/entities/`, `src/ui/`, `scenes/`
- **Headless Constraint:** Zero `SceneTree` or `Node` dependencies anywhere under `src/core/`. Every script under `src/core/` extends `RefCounted`.

### Worker 2 (`godot-scene`) — Godot Greybox Integration, HUD, Scene & Scene Verifier
- `Modify`: `project.godot`
- `Create`: `src/physics/debug_materials.gd` (`class_name DebugMaterials`)
- `Create`: `src/physics/physics_grid_node.gd` (`class_name PhysicsGridNode`)
- `Create`: `src/physics/grid_manager.gd` (`class_name GridManager`)
- `Create`: `src/physics/interactable_console.gd` (`class_name InteractableConsole`)
- `Create`: `src/physics/spoke_tram.gd` (`class_name SpokeTram`)
- `Create`: `src/physics/station_builder.gd` (`class_name StationBuilder`)
- `Create`: `src/physics/shuttle_builder.gd` (`class_name ShuttleBuilder`)
- `Create`: `src/entities/player_controller.gd` (`class_name PlayerController`)
- `Create`: `src/ui/debug_hud.gd` (`class_name DebugHUD`)
- `Create`: `src/physics/stage1_station.gd` (`class_name Stage1Station`)
- `Create`: `scenes/stage1_station.tscn`
- `Create`: `tests/verify_scene.gd`
- **Must NOT Touch:** `src/core/`, `tests/test_*.gd`, `tests/run_tests.gd`, `tests/test_case.gd`

### Worker 3 (`verifier`) — Read-Only Audit & CLI Gate Verification
- Edits **NO** files (`Read`-only + CLI test/verification runs).

### Delete
- None.

---

## 2. Cold-Cache GDScript Rule & Acyclic Dependency Graph

Because `.godot/` is gitignored and `godot --headless --path . -s ...` does NOT rebuild `.godot/global_script_class_cache.cfg` (which currently registers only `AetherTestCase` and `Vector3d`):
1. Every new script MUST still declare `class_name <Name>` near the top for editor discovery.
2. Every cross-file reference to ANY project script (including type annotations, `extends`, `.new()`, constants/enums, and static calls) MUST use cold-cache `preload("res://...")` / `extends "res://..."`:
   ```gdscript
   const RotatingFrameScript := preload("res://src/core/physics/rotating_frame.gd")
   var rotating_frame: RotatingFrameScript
   ```
   (Inside a script's own file, its own `class_name` and inner classes are natively resolved.)
3. Keep the `preload()` graph strictly acyclic (DAG):
   - `vector3d.gd` -> `rotating_frame.gd` -> `physics_grid_frame.gd` -> `grid_handoff.gd`
   - `tram_kinematics.gd`, `player_locomotion_model.gd`, `debug_hud_snapshot.gd` (zero intra-project preloads)
   - `debug_materials.gd`, `interactable_console.gd` (leaf Godot scripts)
   - `physics_grid_node.gd` -> `physics_grid_frame.gd`, `rotating_frame.gd`
   - `spoke_tram.gd` -> `tram_kinematics.gd`, `debug_materials.gd`, `interactable_console.gd`
   - `station_builder.gd` -> `debug_materials.gd`, `interactable_console.gd`
   - `shuttle_builder.gd` -> `debug_materials.gd`, `interactable_console.gd`
   - `grid_manager.gd` -> `physics_grid_node.gd`, `physics_grid_frame.gd`, `grid_handoff.gd`, `rotating_frame.gd`
   - `debug_hud.gd` -> `debug_hud_snapshot.gd`
   - `player_controller.gd` -> `player_locomotion_model.gd`, `debug_hud_snapshot.gd`, `physics_grid_node.gd`, `grid_manager.gd`, `debug_hud.gd`, `interactable_console.gd`
   - `stage1_station.gd` -> `grid_manager.gd`, `physics_grid_node.gd`, `spoke_tram.gd`, `station_builder.gd`, `shuttle_builder.gd`, `player_controller.gd`, `debug_hud.gd`
4. **Precision Trap:** Never call `Vector3d.div_scalar(s)` with `|s| <= 1e-5` (it emits `push_error` and fails `run_tests.gd`).

---

## 3. `project.godot` Wiring

Update `project.godot` preserving existing `config_version=5`, `[application]` name/description/features, `common/enable_object_picking=true`, `3d/default_gravity=0.0`, `3d/default_gravity_vector=Vector3(0, 0, 0)`, and `[rendering]`:

- **`[application]`:**
  - `run/main_scene="res://scenes/stage1_station.tscn"`
- **`[physics]`:**
  - `3d/physics_engine="Jolt Physics"` (verified exact Godot 4.7.2 enum string)
  - Note: Because `3d/default_gravity=0.0`, `Area3D` gravity overrides alone cannot express radial $a = \omega^2 r$ or velocity-dependent Coriolis $-2\vec{\omega} \times \vec{v}_{\text{rel}}$. `PlayerController` integrates explicit centrifugal and Coriolis accelerations in `_physics_process(delta)`.
- **`[layer_names]`:**
  - `3d_physics/layer_1="StationStatic"` (bit 1 = `1`)
  - `3d_physics/layer_2="ShuttleStatic"` (bit 2 = `2`)
  - `3d_physics/layer_3="Player"` (bit 3 = `4`)
  - `3d_physics/layer_4="FerrousSurface"` (bit 4 = `8`)
  - `3d_physics/layer_5="Interactive"` (bit 5 = `16`)
  - `3d_physics/layer_6="GridVolume"` (bit 6 = `32`)
- **`[input]`** (12 actions, `deadzone: 0.2`, `"device":-1`, exact Godot 4.7.2 `InputEventKey` serialization using `physical_keycode`):
  - `move_forward` = `87` (`W`)
  - `move_backward` = `83` (`S`)
  - `move_left` = `65` (`A`)
  - `move_right` = `68` (`D`)
  - `eva_up` = `32` (`Space` — Jump in `WALK`, Thrust +Up in `EVA_FLOAT`)
  - `eva_down` = `4194326` (`Ctrl` — Thrust -Up in `EVA_FLOAT`)
  - `eva_roll_left` = `81` (`Q` — Roll CCW in `EVA_FLOAT`)
  - `eva_roll_right` = `69` (`E` — Roll CW in `EVA_FLOAT`)
  - `sprint` = `4194325` (`Shift`)
  - `toggle_mag_boots` = `77` (`M`)
  - `interact` = `70` (`F`)
  - `toggle_mouse_capture` = `4194305` (`Escape`)

---

## 4. Physics Equations, Station/Shuttle Dimensions, Materials & Integration Contracts

### 4.1 Rotating Frame & Nested Grid Equations
- **Single-`World3D` Stationary Local Physics:** `StationGrid` geometry is stationary in local 32-bit `Vector3` coordinates. `ShuttleGrid` is anchored as a child node/grid at the central spin axis (`omega = 0`).
- `STANDARD_GRAVITY = 9.81` m/s²
- `RING_RADIUS_M = 500.0` m
- `SPIN_AXIS = Vector3(0.0, 0.0, 1.0)` (`+Z`)
- $\omega = \sqrt{9.81 / 500.0} \approx 0.14007141035914502$ rad/s (`~1.338 RPM`, period `~44.857 s`)
- Centrifugal acceleration: $\vec{a}_{\text{cent}}(\vec{r}) = -\vec{\omega} \times (\vec{\omega} \times \vec{r}) = \omega^2 \vec{r}_{\perp}$
  - Bottom ring `(0, -500, 0)`: `(0, -9.81, 0)` (`1.000g` downward), `local_up = (0, +1, 0)`
  - Mid spoke `(0, -250, 0)`: `(0, -4.905, 0)` (`0.500g`)
  - Spin axis `(0, 0, z)`: `(0, 0, 0)` (`0.000g`, zero singularity)
- Coriolis acceleration: $\vec{a}_{\text{cor}}(\vec{v}_{\text{rel}}) = -2\vec{\omega} \times \vec{v}_{\text{rel}}$
- Rotating-to-inertial handoff velocity: $\vec{v}_{\text{world}} = \vec{v}_{\text{local}} + \vec{\omega} \times \vec{r}$

### 4.2 Greybox Material Palette (`src/physics/debug_materials.gd`)
Strictly adhere to the 3-color debug convention (`Orange`, `Blue`, `Green`) plus subtle translucent canopy tint:
- `blue_gravity()` (`StandardMaterial3D`): `Color(0.18, 0.46, 0.88)` — Centrifugal gravity-active surfaces (Ring concourse, spoke shaft, tram body/floor)
- `orange_zero_g()` (`StandardMaterial3D`): `Color(0.92, 0.48, 0.12)` — Zero-G hub walkways/surfaces, EVA ferrous test plates, shuttle interior/hull
- `green_interactive()` (`StandardMaterial3D`): `Color(0.18, 0.84, 0.34)` — Interactive tram consoles & shuttle airlock hatch toggle
- `canopy_glass()` (`StandardMaterial3D`): `TRANSPARENCY_ALPHA`, `Color(0.55, 0.82, 0.96, 0.25)` — Cockpit canopy panes

### 4.3 `StationGrid` Greybox Geometry (`src/physics/station_builder.gd` & `spoke_tram.gd`)
All coordinates are in `StationGrid` local space:
1. **Outer Ring (`r = 500.0 m`, Blue):**
   - Full 36-segment visual ring (`10°` per segment around `Z` at `r = 500 m`) so looking inward/upward reveals the full `1000 m` diameter ring overhead.
   - 9-segment high-resolution navigable curved concourse arc around bottom `-Y` (`-12°` to `+12°`, `3°` steps, `26.18 m` per chord, floor inner surface at `r = 500.0 m`, width `z ∈ [-1.5, +8.5]`, ceiling at `r = 494.0 m` with wide inward-facing observation gallery openings overlooking the spoke and central hub). Floor colliders are `StaticBody3D` + `BoxShape3D` on layer `1` (`StationStatic`).
   - **Player Spawn:** `(0.0, -499.0, 5.5)` facing `-Z` toward the Spoke Tram gate (`z = -1.5`) and Ring Tram Call Console (`(2.8, -499.0, -1.2)`).
2. **Radial Spoke Shaft & Mag-Lev Tram (`AnimatableBody3D`, `sync_to_physics = true`):**
   - Shaft centered at `(0.0, y, -5.0)`, `y ∈ [-500.0, -2.0]`, interior clearance `x ∈ [-3.2, +3.2]`, `z ∈ [-8.5, -1.5]`, doorway openings on `+Z` at Ring (`y = -500.0`) and Hub (`y = -2.0`). Blue structural ribs every `25 m` with `Label3D` altitude/gravity markers (`1.00g`, `0.75g`, `0.50g`, `0.25g`, `0.05g EVA`, `0.00g HUB`).
   - Tram origin = top surface of tram floor: `TRAM_RING_Y = -500.0`, `TRAM_HUB_Y = -2.0` (`498.0 m` travel).
   - Tram cabin footprint: `x ∈ [-2.5, +2.5]`, `z ∈ [-8.0, -2.0]`, height `3.8 m`. Floor is Blue + ferrous (`collision_layer = 1 | 8 = 9`, group `"ferrous_surface"`). Side walls/rails enclose `±X` and `-Z`; automatic safety door on `+Z` closes while moving and opens at stops (`are_doors_open()`).
   - Green `InteractableConsole` inside cabin (`dispatch_toggle()`) + Call Consoles at Ring (`(2.8, -499.0, -1.2)`, `call_to_ring()`) and Hub (`(2.8, -1.0, -1.2)`, `call_to_hub()`).
   - Motion profile: `MAX_SPEED_MPS = 25.0`, `ACCEL_MPS2 = 5.0` (~`24.92 s` full trip).
3. **Central Zero-G Docking Hub (`Orange`):**
   - Open bay volume: `x ∈ [-18.0, +18.0]`, `y ∈ [-12.0, +16.0]`, `z ∈ [-1.5, +46.0]`.
   - Ferrous Transfer Walkway: `x ∈ [-4.0, +4.0]`, `z ∈ [-1.5, +13.5]`, top surface at `y = -2.0` (`collision_layer = 9`, group `"ferrous_surface"`), leading directly to the parked shuttle's aft airlock.
   - Port/Starboard EVA Ferrous Test Plates: centered at `(±10.0, 0.0, +16.0)` (`collision_layer = 9`, group `"ferrous_surface"`) for testing multi-orientation mag-boots.
   - Mechanical docking clamp pylons around `(0.0, -3.5, +24.0)` securing the shuttle's ventral skids on the spin axis.
   - Marked forward docking slot frame at `z = +46.0` (Stage 2 departure aperture).
   - Lightweight pure-visual exterior star-marker ring rotating at `-omega` around `Z` (zero collision) to make station spin visually obvious from observation galleries and hub viewport.

### 4.4 Canonical Greybox Shuttle (`ShuttleGrid` — `src/physics/shuttle_builder.gd`)
- **Transform in `StationGrid`:** `position = Vector3(0.0, 0.0, 24.0)`, `rotation = Vector3(0.0, PI, 0.0)` (`ShuttleGrid` `-Z` = Forward/Nose facing station docking slot `+Z`; `ShuttleGrid` `+Z` = Aft/Airlock facing incoming hub walkway at `station_local z = +13.5`).
- **`ShuttleGrid` Frame:** `RotatingFrame(Vector3(0, 0, 1), 0.0)` (`0.00g`), `bounds_center = Vector3(0.0, 0.0, 0.2)`, `bounds_extents = Vector3(3.7, 1.7, 10.5)`, `priority = 20`, hysteresis margin `0.35 m`.
- **Zero-CSG Mandate (`SPEC.md` Line 19):** ZERO `CSGShape3D` nodes anywhere inside `ShuttleGrid`. All hull walls, floors, ceilings, bulkheads, landing skids, and interior sockets MUST use `MeshInstance3D` (`BoxMesh`) + `StaticBody3D` + primitive `CollisionShape3D` (`BoxShape3D`) compounds (`collision_layer = 2` for walls/ceilings, `collision_layer = 2 | 8 = 10` + group `"ferrous_surface"` for deck floors).
- **Fixed Canonical 5-Room Footprint** (deck floor top `y = -1.5`, ceiling bottom `y = +1.5`, Orange Zero-G interior decks):
  1. **Airlock** (`z ∈ [+7.0, +10.5]`, `x ∈ [-2.0, +2.0]`): Aft exterior boarding hatch at `z = +10.5` starts **OPEN** so the player can traverse straight in; Green `InteractableConsole` toggles hatch open/closed via `[F]`. Forward doorway at `z = +7.0`.
  2. **Engineering Bay** (`z ∈ [+1.5, +7.0]`, `x ∈ [-3.5, +3.5]`): Non-functional greybox placeholder sockets (`Reactor Core` at `(0, 0, +4.2)` leaving `2.0 m` side aisles, `Radiator Manifolds` at `x = ±3.2`, `FSD Housing`, `Label3D` markers).
  3. **Cargo Hold** (`z ∈ [-4.5, +1.5]`, `x ∈ [-3.5, +3.5]`): Open cargo bay between Engineering and Cockpit, floor hatch outline marked `"LOWER SRV BAY (STAGE 4b)"`.
  4. **Cockpit** (`z ∈ [-10.0, -4.5]`, `x ∈ [-2.5, +2.5]`): Greybox pilot seat pedestal at `(0, -1.0, -7.5)`, translucent canopy panes (`canopy_glass()`), placeholder `Label3D` (`"COCKPIT MFD (STAGE 2)"`).
  5. **Reserved Lower SRV Bay** (`z ∈ [-4.5, +2.5]`, `x ∈ [-2.5, +2.5]`, `y ∈ [-3.8, -1.6]`): Sealed lower compartment + ventral landing skids resting in station docking clamps.

### 4.5 Scene Integration Contracts (`src/physics/`, `src/entities/`, `src/ui/`, `scenes/`)
- **`PhysicsGridNode` (`Node3D`):** Wraps a `PhysicsGridFrame` instance (`grid_id`, `priority`, `hysteresis_margin_m`, `bounds_center`, `bounds_extents`, optional `Area3D` bounds helper, `get_frame() -> PhysicsGridFrame`, `world_to_local_pos(global_pos: Vector3) -> Vector3`, `local_to_world_pos(local_pos: Vector3) -> Vector3`).
- **`GridManager` (`Node`):** Registers `PhysicsGridNode` hierarchy (`SystemFrame` -> `StationGrid` -> `ShuttleGrid`), resolves active grid via `GridHandoff.resolve_active_grid()`, executes grid handoffs via `GridHandoff.transform_state()` (`grid_changed(old_id: String, new_id: String)` signal), and ensures `StationGrid` and `ShuttleGrid` have matching `PhysicsGridFrame` transforms.
- **`InteractableConsole` (`StaticBody3D` or `Area3D` on layer 5 `Interactive`, bit `16`):** Exposes `prompt_text: String` and `trigger(actor: Node) -> void` (emitting `interacted(actor: Node)`). Green `StandardMaterial3D` mesh.
- **`PlayerController` (`CharacterBody3D`):**
  - Capsule collision (`radius = 0.35`, `height = 1.75`, centered at `(0, 0, 0)` so feet at `-0.875 m`), `collision_layer = 4` (`Player`), `collision_mask = 1 | 2 | 8 = 11` (`StationStatic | ShuttleStatic | FerrousSurface`).
  - Child `CameraPivot` (`Node3D` at `(0, 0.65, 0)`) -> `Camera3D`.
  - Child downward/surface `RayCast3D` (max distance `1.5 m`, `collision_mask = 8` `FerrousSurface`) detecting ferrous surfaces & normals for Mag-Boots.
  - Child forward interaction `RayCast3D` (max distance `3.0 m`, `collision_mask = 16` `Interactive`) detecting `InteractableConsole`.
  - **Mouse Capture Rule:** Capture mouse (`Input.MOUSE_MODE_CAPTURED`) only when `DisplayServer.get_name() != "headless"` and an interactive click/start occurs (never assert/force mouse capture in headless CLI mode).
  - Drives `PlayerLocomotionModel` + `PhysicsGridFrame` gravity & Coriolis every `_physics_process(delta)`, smoothly slerps `basis` toward `local_up` (`UP_ALIGN_RATE_RAD_S`) in `WALK` or `latched_surface_normal` in `MAG_BOOT`, switches `motion_mode` (`MOTION_MODE_GROUNDED` for `WALK`/`MAG_BOOT`, `MOTION_MODE_FLOATING` for `EVA_FLOAT`), updates `GridManager` active grid, and pushes a `DebugHudSnapshot` to `DebugHUD`.
  - Note on `ShuttleGrid` velocity continuity: When stepping across `StationGrid <-> ShuttleGrid`, `GridManager` uses `GridHandoff.transform_state()` so position, orientation, and velocity remain continuous (`<= 1e-3 m/s` on zero-omega shuttle).
  - Exposes deterministic test hooks (`get_active_grid_id()`, `get_locomotion_mode_name()`, `get_gravity_g()`, `is_mag_boots_latched()`, `teleport_for_test_in_grid(grid_id, local_pos, local_vel)` for `tests/verify_scene.gd`).
- **`DebugHUD` (`CanvasLayer`):**
  - Exposes `update_snapshot(snapshot: DebugHudSnapshotScript) -> void` and `get_overlay_text() -> String` (plus individual label getters or structured text containing all 4 required fields: `Grid ID: ...`, `Local Gravity: ...`, `Local Velocity: ...`, `Ship Heat: ...`, plus locomotion/mag-boot line & `[F]` interaction prompt).
- **`Stage1Station` (`Node3D` root of `scenes/stage1_station.tscn`):**
  - Instantiates/wires `GridManager`, `StationGrid` (`PhysicsGridNode` + `StationBuilder` + `SpokeTram`), `ShuttleGrid` (`PhysicsGridNode` + `ShuttleBuilder`), `Player` (`PlayerController` spawned at `(0.0, -499.0, 5.5)`), `DebugHUD`, and directional/environment lighting suitable for Forward Plus greybox visibility.

---

## 5. Exact `src/core/` APIs & Signatures

### 5.1 `src/core/physics/rotating_frame.gd` (`class_name RotatingFrame extends RefCounted`)
- Preload: `const Vector3dScript := preload("res://src/core/math/vector3d.gd")`
- Constants:
  - `const STANDARD_GRAVITY := 9.81`
  - `const DEFAULT_STATION_RADIUS_M := 500.0`
  - `const DEFAULT_SPIN_AXIS := Vector3(0.0, 0.0, 1.0)`
  - `const MIN_RADIUS_EPSILON := 1e-6`
- Properties:
  - `var spin_axis: Vector3 = DEFAULT_SPIN_AXIS`
  - `var angular_speed_rad_s: float = 0.0`
- Methods:
  - `func _init(p_spin_axis: Vector3 = DEFAULT_SPIN_AXIS, p_angular_speed_rad_s: float = 0.0) -> void` (normalizes `p_spin_axis` if non-zero, else falls back to `DEFAULT_SPIN_AXIS`)
  - `static func from_target_gravity(target_gravity_mps2: float, radius_m: float, p_spin_axis: Vector3 = DEFAULT_SPIN_AXIS) -> RotatingFrame` (`omega = sqrt(max(target_gravity_mps2, 0.0) / radius_m)`, returns zero-spin frame if `radius_m <= MIN_RADIUS_EPSILON` or `target_gravity_mps2 <= 0.0`)
  - `func get_omega_vector() -> Vector3` (`spin_axis * angular_speed_rad_s`)
  - `func get_omega_vector3d() -> Vector3dScript`
  - `func compute_radial_vector(local_pos: Vector3) -> Vector3` (`local_pos - spin_axis * local_pos.dot(spin_axis)`)
  - `func compute_radius(local_pos: Vector3) -> float`
  - `func compute_centrifugal_acceleration(local_pos: Vector3) -> Vector3` (`var omega := get_omega_vector(); return -omega.cross(omega.cross(local_pos))`)
  - `func compute_centrifugal_acceleration_d(local_pos: Vector3dScript) -> Vector3dScript`
  - `func compute_gravity_in_g(local_pos: Vector3) -> Vector3` (`compute_centrifugal_acceleration(local_pos) / STANDARD_GRAVITY`)
  - `func compute_gravity_magnitude_g(local_pos: Vector3) -> float`
  - `func compute_local_up(local_pos: Vector3, fallback_up: Vector3 = Vector3.UP) -> Vector3` (radially inward `-radial.normalized()` when `radial.length() > MIN_RADIUS_EPSILON`, else `fallback_up.normalized()`)
  - `func compute_coriolis_acceleration(local_velocity: Vector3) -> Vector3` (`-2.0 * get_omega_vector().cross(local_velocity)`)
  - `func compute_coriolis_acceleration_d(local_velocity: Vector3dScript) -> Vector3dScript`
  - `func compute_total_fictitious_acceleration(local_pos: Vector3, local_velocity: Vector3) -> Vector3`
  - `func compute_tangential_velocity(local_pos: Vector3) -> Vector3` (`get_omega_vector().cross(local_pos)`)
  - `func local_velocity_to_inertial(local_pos: Vector3, local_velocity: Vector3) -> Vector3` (`local_velocity + compute_tangential_velocity(local_pos)`)
  - `func inertial_velocity_to_local(local_pos: Vector3, inertial_velocity: Vector3) -> Vector3` (`inertial_velocity - compute_tangential_velocity(local_pos)`)

### 5.2 `src/core/physics/physics_grid_frame.gd` (`class_name PhysicsGridFrame extends RefCounted`)
- Preloads: `Vector3dScript`, `RotatingFrameScript`
- Constants:
  - `const GRID_SYSTEM_FRAME := "SystemFrame"`
  - `const GRID_STATION := "StationGrid"`
  - `const GRID_SHUTTLE := "ShuttleGrid"`
- Properties:
  - `var grid_id: String = ""`
  - `var parent_grid: PhysicsGridFrame = null`
  - `var local_transform_in_parent: Transform3D = Transform3D.IDENTITY`
  - `var parent_offset_d: Vector3dScript`
  - `var use_parent_offset_d: bool = false`
  - `var linear_velocity_in_parent: Vector3 = Vector3.ZERO`
  - `var rotating_frame: RotatingFrameScript`
  - `var is_locked_to_parent: bool = false`
  - `var bounds_center: Vector3 = Vector3.ZERO`
  - `var bounds_extents: Vector3 = Vector3.ZERO`
  - `var priority: int = 0`
- Methods:
  - `func _init(p_grid_id: String = "", p_parent: PhysicsGridFrame = null) -> void` (initializes `parent_offset_d = Vector3dScript.zero()` and `rotating_frame = RotatingFrameScript.new()`)
  - `func set_parent_offset_d(offset_d: Vector3dScript) -> void` (stores `offset_d.duplicate()`, sets `use_parent_offset_d = true`)
  - `func get_depth() -> int`
  - `func is_point_inside_bounds(local_pos: Vector3, margin: float = 0.0) -> bool` (if `bounds_extents == Vector3.ZERO` return `false`; checks `abs(local_pos - bounds_center) <= bounds_extents + Vector3(margin, margin, margin)` component-wise)
  - `func compute_gravity_acceleration(local_pos: Vector3) -> Vector3`
  - `func compute_coriolis_acceleration(local_vel: Vector3) -> Vector3`
  - `func local_to_parent_position(local_pos: Vector3) -> Vector3` (`local_transform_in_parent * local_pos`)
  - `func parent_to_local_position(parent_pos: Vector3) -> Vector3` (`local_transform_in_parent.affine_inverse() * parent_pos`)
  - `func local_to_parent_basis(local_basis: Basis) -> Basis` (`local_transform_in_parent.basis.orthonormalized() * local_basis`)
  - `func parent_to_local_basis(parent_basis: Basis) -> Basis` (`local_transform_in_parent.basis.orthonormalized().inverse() * parent_basis`)
  - `func local_to_parent_velocity(local_pos: Vector3, local_vel: Vector3) -> Vector3` (velocity in parent grid: `var p_basis := local_transform_in_parent.basis.orthonormalized(); var rel_p_vel := p_basis * local_vel; var pos_in_parent := local_to_parent_position(local_pos); var parent_vel := linear_velocity_in_parent + rel_p_vel; if parent_grid != null and parent_grid.rotating_frame != null: ...` Wait: let's define `local_to_parent_velocity` cleanly: transforming a velocity expressed in `self`'s rotating frame into `parent_grid`'s rotating frame! Specifically: if `self` has its own spin relative to `parent` (`rotating_frame.get_omega_vector()`), then a point moving at `local_vel` in `self` moves at `v_self_inertial_in_parent_axes = p_basis * (local_vel + rotating_frame.compute_tangential_velocity(local_pos)) + linear_velocity_in_parent`. And relative to `parent_grid`'s rotating frame at `pos_in_parent`: wait — when a child grid is docked/anchored stationary inside `StationGrid` at the spin axis (or rotating WITH `StationGrid` when `is_locked_to_parent`), its own `omega` relative to `parent` is `0`! Wait: if `StationGrid` has `omega = 0.14` relative to `SystemFrame`, and `ShuttleGrid` is a child of `StationGrid` with `ShuttleGrid.rotating_frame.angular_speed = 0.0`, when transferring from `StationGrid` (`r = (0, 0, 22)`) to `ShuttleGrid` (`pos = (0, 0, 2)`), `StationGrid` rotating-frame velocity at `(0, 0, 22)` has `omega x r = (0,0,0.14) x (0,0,22) = 0`. What if a grid has `self.rotating_frame` = net frame spin or relative spin? Let's make it mathematically unambiguous: `self.rotating_frame` is the frame's local angular velocity `omega_self` relative to `parent` if `parent` is `SystemFrame`, or relative to inertial; wait — if `parent_grid` rotates with `omega_parent` and `self` is a child frame, `local_to_parent_velocity(local_pos, local_vel)` simply converts velocity from `self` frame to `parent` frame: `p_basis * rotating_frame.local_velocity_to_inertial(local_pos, local_vel) + linear_velocity_in_parent` (and if `parent_grid != null and parent_grid.rotating_frame != null and not is_locked_to_parent`: subtract `parent_grid.rotating_frame.compute_tangential_velocity(local_to_parent_position(local_pos))`! Wait — if `ShuttleGrid` is locked/anchored on `StationGrid`'s Z axis and `ShuttleGrid` has `rotating_frame.omega = 0`, at `r = (0,0,z)` `omega_parent x r == 0`, AND for any off-axis child whose own `rotating_frame` expresses its net spin, `v_inertial_via_self = p_basis * (local_vel + omega_self x local_pos) + linear_velocity_in_parent` and `v_in_parent_frame = parent_grid.rotating_frame.inertial_velocity_to_local(pos_in_parent, v_inertial_via_self)` — wait: if `ShuttleGrid` were off-axis at `(0, -500, 0)` and locked to `StationGrid` rotating WITH the station, then `ShuttleGrid`'s own `rotating_frame` would ALSO have `omega` in `ShuttleGrid` basis (`omega_self = p_basis.inverse() * omega_parent`), OR `is_locked_to_parent = true` meaning `self` shares `parent`'s frame and only applies `p_basis * local_vel + linear_velocity_in_parent`! Look how `is_locked_to_parent: bool` is ALREADY in the field list from the plan! Let's define `is_locked_to_parent`:
    - When `is_locked_to_parent == true`, `self` rotates rigidly with `parent_grid` (no relative spin between `self` and `parent_grid`), so `local_to_parent_velocity` is `p_basis * local_vel + linear_velocity_in_parent`, and `parent_to_local_velocity` is `p_basis.inverse() * (parent_vel - linear_velocity_in_parent)`.
    - When `is_locked_to_parent == false`, `self`'s `rotating_frame` is relative to an inertial frame (`SystemFrame`) or independent of `parent_grid`: `v_world = linear_velocity_in_parent + p_basis * rotating_frame.local_velocity_to_inertial(local_pos, local_vel)`, and if `parent_grid != null`, `parent_grid.rotating_frame.inertial_velocity_to_local(local_to_parent_position(local_pos), v_world)`. And symmetrically for `parent_to_local_velocity`!
    Let's verify both cases:
    - Case A: `StationGrid` (child of `SystemFrame`, `omega = 0.14`, `is_locked_to_parent = false`, `SystemFrame.omega = 0`). `StationGrid.local_to_parent_velocity(r, v_local)` -> `p_basis * (v_local + omega x r) + v_station_in_sys`. Exact!
    - Case B: `ShuttleGrid` docked on `StationGrid`'s spin axis (`is_locked_to_parent = true` or `false` with `omega_shuttle = 0`). Along `Z` axis `omega_station x (0,0,z) == 0`, so BOTH `is_locked_to_parent = true` and `false` give identical `p_basis * local_vel` at the spin axis! Setting `ShuttleGrid.is_locked_to_parent = true` when docked on the central pad in Stage 1 (and `omega = 0` on spin axis) makes docked handoffs exact! And when `is_locked_to_parent = false` (e.g., an inertial/non-rotating ship hovering inside the rotating bay in Stage 2!), `StationGrid.local_to_parent_velocity` vs `ShuttleGrid.parent_to_local_velocity` accounts for `omega_station x r` automatically!)
  - `func local_to_parent_position_d(local_pos_d: Vector3dScript) -> Vector3dScript` (rotates by `local_transform_in_parent.basis.orthonormalized()` in 64-bit, then adds `parent_offset_d` if `use_parent_offset_d` else `Vector3dScript.from_vector3(local_transform_in_parent.origin)`)
  - `func local_to_system_position_d(local_pos: Vector3) -> Vector3dScript` (walks up `parent_grid` chain calling `local_to_parent_position_d` so 64-bit `parent_offset_d` astronomical precision is preserved)

### 5.3 `src/core/physics/grid_handoff.gd` (`class_name GridHandoff extends RefCounted`)
- Preload: `const PhysicsGridFrameScript := preload("res://src/core/physics/physics_grid_frame.gd")`
- Inner class:
  ```gdscript
  class HandoffState extends RefCounted:
  	var grid_id: String = ""
  	var position: Vector3 = Vector3.ZERO
  	var velocity: Vector3 = Vector3.ZERO
  	var basis: Basis = Basis.IDENTITY
  ```
- Static methods:
  - `static func find_common_ancestor(a: PhysicsGridFrameScript, b: PhysicsGridFrameScript) -> PhysicsGridFrameScript`
  - `static func transform_state(from_grid: PhysicsGridFrameScript, to_grid: PhysicsGridFrameScript, pos: Vector3, vel: Vector3, basis: Basis) -> HandoffState`:
    Walks up from `from_grid` to `common_ancestor` via `local_to_parent_*`, then down to `to_grid` via `parent_to_local_*`.
  - `static func resolve_active_grid(current_grid: PhysicsGridFrameScript, pos_in_current: Vector3, candidate_grids: Array, hysteresis_margin_m: float = 0.35) -> PhysicsGridFrameScript`:
    1. Converts `pos_in_current` into each candidate grid's local frame (using `transform_state` or position chain via common ancestor).
    2. Checks candidates whose `is_point_inside_bounds(pos_in_cand, 0.0)` is true (with strict `0.0` entry margin). Picks highest-`priority` matching candidate (`cand.priority > current_grid.priority` or if leaving `current_grid`).
    3. If `current_grid` has bounded volume (`bounds_extents != Vector3.ZERO`) and no higher-priority candidate contains the point, keeps `current_grid` as long as `current_grid.is_point_inside_bounds(pos_in_current, hysteresis_margin_m)` is true; otherwise falls back to highest-priority containing ancestor/sibling (e.g., `StationGrid` fallback).

### 5.4 `src/core/physics/tram_kinematics.gd` (`class_name TramKinematics extends RefCounted`)
- `enum TramState { AT_RING, MOVING_TO_HUB, AT_HUB, MOVING_TO_RING }`
- Constants:
  - `const DEFAULT_RING_Y := -500.0`
  - `const DEFAULT_HUB_Y := -2.0`
  - `const DEFAULT_MAX_SPEED_MPS := 25.0`
  - `const DEFAULT_ACCEL_MPS2 := 5.0`
  - `const ARRIVAL_EPSILON_M := 1e-4`
- Properties:
  - `var ring_y: float = DEFAULT_RING_Y`
  - `var hub_y: float = DEFAULT_HUB_Y`
  - `var max_speed_mps: float = DEFAULT_MAX_SPEED_MPS`
  - `var accel_mps2: float = DEFAULT_ACCEL_MPS2`
  - `var state: int = TramState.AT_RING`
  - `var current_y: float = DEFAULT_RING_Y`
  - `var current_speed_mps: float = 0.0`
- Methods:
  - `func _init(p_ring_y: float = DEFAULT_RING_Y, p_hub_y: float = DEFAULT_HUB_Y, p_max_speed_mps: float = DEFAULT_MAX_SPEED_MPS, p_accel_mps2: float = DEFAULT_ACCEL_MPS2) -> void`
  - `func dispatch_toggle() -> bool` (`AT_RING` -> `MOVING_TO_HUB`, `AT_HUB` -> `MOVING_TO_RING`; returns `false` if already moving)
  - `func call_to_ring() -> bool` (`AT_HUB` -> `MOVING_TO_RING`, returns `true` if started, `false` otherwise)
  - `func call_to_hub() -> bool` (`AT_RING` -> `MOVING_TO_HUB`, returns `true` if started, `false` otherwise)
  - `func is_moving() -> bool`
  - `func are_doors_open() -> bool` (`not is_moving()`)
  - `func get_progress_01() -> float` (clamped `[0.0, 1.0]` from `ring_y` to `hub_y`)
  - `func get_state_name() -> String` (`"AT_RING"`, `"MOVING_TO_HUB"`, `"AT_HUB"`, `"MOVING_TO_RING"`)
  - `func step(dt: float) -> float`: Returns signed vertical displacement `delta_y` (or `0.0` if `dt <= 0.0` or stopped). Uses clean trapezoidal braking curve: `stopping_dist = (v^2) / (2 * accel_mps2)`; accelerate up to `max_speed_mps` when `remaining_dist > stopping_dist + speed_step`, decelerate smoothly when `remaining_dist <= stopping_dist + speed_step`, clamp exactly to target `hub_y`/`ring_y` with `current_speed_mps = 0.0` when `remaining_dist <= ARRIVAL_EPSILON_M` or reached within one step.

### 5.5 `src/core/physics/player_locomotion_model.gd` (`class_name PlayerLocomotionModel extends RefCounted`)
- `enum LocomotionMode { WALK, EVA_FLOAT, MAG_BOOT }`
- Constants:
  - `const STANDARD_GRAVITY := 9.81`
  - `const WALK_GRAVITY_ENTER_G := 0.08`
  - `const WALK_GRAVITY_EXIT_G := 0.05`
  - `const WALK_SPEED_MPS := 5.0`
  - `const SPRINT_SPEED_MPS := 8.0`
  - `const JUMP_SPEED_MPS := 4.5`
  - `const EVA_THRUST_ACCEL_MPS2 := 4.5`
  - `const EVA_MAX_SPEED_MPS := 8.0`
  - `const EVA_DAMPING_RATE := 1.2`
  - `const EVA_ROLL_SPEED_RAD_S := 1.8`
  - `const MAG_BOOT_SPEED_MPS := 3.2`
  - `const MAG_BOOT_ATTACH_RANGE_M := 1.5`
  - `const MAG_BOOT_HOLD_ACCEL_MPS2 := 12.0`
  - `const UP_ALIGN_RATE_RAD_S := 6.0`
- Properties:
  - `var mode: int = LocomotionMode.WALK`
  - `var mag_boots_requested: bool = false`
  - `var mag_boots_latched: bool = false`
  - `var latched_surface_normal: Vector3 = Vector3.UP`
- Methods:
  - `func toggle_mag_boots(has_ferrous_surface: bool, surface_normal: Vector3 = Vector3.UP) -> bool` (toggles `mag_boots_requested`; latches immediately if requested & `has_ferrous_surface`, sets `mode = MAG_BOOT` when latched; clears latch if toggled off; returns new `mag_boots_latched`)
  - `func update_mode(gravity_magnitude_g: float, has_ferrous_surface: bool, surface_normal: Vector3 = Vector3.UP) -> int`:
    - If `mag_boots_requested`: if `has_ferrous_surface`, `mag_boots_latched = true`, update `latched_surface_normal`, `mode = MAG_BOOT`, return `mode`. If not `has_ferrous_surface`, `mag_boots_latched = false` and fall through to gravity check (`WALK` if gravity above threshold else `EVA_FLOAT`) while keeping `mag_boots_requested` or clearing if detached? Wait: if player walks off edge with mag-boots on, `mag_boots_latched` becomes `false` and they enter `EVA_FLOAT` (or `WALK`), and if they toggle `M` or re-contact ferrous surface while requested they can re-latch! Let's specify: `mag_boots_latched = mag_boots_requested and has_ferrous_surface`; if `mag_boots_latched`: `latched_surface_normal = surface_normal.normalized()`, `mode = LocomotionMode.MAG_BOOT`. Else: if `mode == LocomotionMode.WALK` (or `MAG_BOOT` falling back): use `WALK` if `gravity_magnitude_g >= WALK_GRAVITY_EXIT_G`, else `EVA_FLOAT`; if currently `EVA_FLOAT`: enter `WALK` only when `gravity_magnitude_g >= WALK_GRAVITY_ENTER_G`.
  - `func get_mode_name() -> String` (`"WALK"`, `"EVA_FLOAT"`, `"MAG_BOOT"`)
  - `func compute_eva_velocity_step(current_vel: Vector3, thrust_dir_local: Vector3, external_accel: Vector3, dt: float) -> Vector3`:
    - If `dt <= 0.0`, return `current_vel`.
    - Adds `thrust_dir_local.normalized() * EVA_THRUST_ACCEL_MPS2 * dt` (when length > 0) + `external_accel * dt`.
    - Applies linear damping `v *= max(0.0, 1.0 - EVA_DAMPING_RATE * dt)` only along zero-input or overall? Standard gentle EVA inertial dampener: when `thrust_dir_local.length_squared() < 1e-6`, damp `v *= exp(-EVA_DAMPING_RATE * dt)` (or `max(0.0, 1.0 - EVA_DAMPING_RATE * dt)`); and clamp final speed `<= EVA_MAX_SPEED_MPS`.
  - `func compute_walk_velocity_step(current_vel: Vector3, move_dir_tangent: Vector3, up_dir: Vector3, gravity_accel: Vector3, coriolis_accel: Vector3, is_on_floor: bool, jump_pressed: bool, sprinting: bool, dt: float) -> Vector3`:
    - If `dt <= 0.0`, return `current_vel`.
    - Projects `move_dir_tangent` onto plane orthogonal to `up_dir`, scales to `SPRINT_SPEED_MPS` or `WALK_SPEED_MPS`.
    - When `is_on_floor`: sets tangential velocity directly to desired walk velocity; vertical component is `JUMP_SPEED_MPS` if `jump_pressed`, else keeps slight floor contact or `0.0` plus `gravity_accel.dot(up_dir) * dt`.
    - When airborne (`not is_on_floor`): preserves airborne horizontal inertia AND applies `(gravity_accel + coriolis_accel) * dt` (producing real Coriolis spinward/anti-spinward deflection when jumping or walking off ledges!).
  - `func compute_mag_boot_velocity_step(move_dir_tangent: Vector3, surface_normal: Vector3, is_on_floor: bool, dt: float) -> Vector3`:
    - Projects `move_dir_tangent` onto plane orthogonal to `surface_normal`, scales to `MAG_BOOT_SPEED_MPS`, adds magnetic pull `-surface_normal.normalized() * MAG_BOOT_HOLD_ACCEL_MPS2 * dt` (clamped so it doesn't accumulate unboundedly when `is_on_floor`).

### 5.6 `src/core/telemetry/debug_hud_snapshot.gd` (`class_name DebugHudSnapshot extends RefCounted`)
- Properties:
  - `var grid_id: String = "StationGrid"`
  - `var local_gravity_g: Vector3 = Vector3.ZERO`
  - `var local_velocity_mps: Vector3 = Vector3.ZERO`
  - `var ship_heat_percent: float = -1.0` (`-1.0` = unboarded/N/A; `>= 0.0` = percentage e.g. `0.0%`)
  - `var locomotion_mode: String = "WALK"`
  - `var mag_boots_latched: bool = false`
- Methods:
  - `func format_grid_id() -> String` -> `"Grid ID: %s" % grid_id`
  - `func format_gravity() -> String` -> `"Local Gravity: %.2fg (%.2f, %.2f, %.2f)" % [local_gravity_g.length(), local_gravity_g.x, local_gravity_g.y, local_gravity_g.z]`
  - `func format_velocity() -> String` -> `"Local Velocity: %.2f m/s (%.2f, %.2f, %.2f)" % [local_velocity_mps.length(), local_velocity_mps.x, local_velocity_mps.y, local_velocity_mps.z]`
  - `func format_ship_heat() -> String` -> `"Ship Heat: N/A"` if `ship_heat_percent < 0.0` else `"Ship Heat: %.1f%%" % ship_heat_percent`
  - `func format_full_overlay() -> String` -> joins all 4 required lines plus Mode & Mag-Boots status line.

---

## 6. Executable Test Plan & Verification Commands

### 6.1 Headless Unit Tests (`godot --headless --path . -s res://tests/run_tests.gd`)
All test files extend `"res://tests/test_case.gd"`, preload `src/core/...` scripts directly, contain >= 1 assertion per `test_*` method, trigger zero `push_error()`, and run alongside existing `tests/test_sanity.gd`.

1. **`tests/test_rotating_frame.gd`:**
   - `test_factory_500m_1g`: `RotatingFrame.from_target_gravity(9.81, 500.0)` gives `omega ≈ sqrt(9.81/500.0)` (`<= 1e-9`) and `1.000g` at `r = 500 m`.
   - `test_spoke_linear_gradient_and_axial_invariance`: Gravity scales linearly with `r` (`500m -> 1.0g`, `250m -> 0.5g`, `25m -> 0.05g`, `0m -> 0.0g`), invariant along spin axis `z`.
   - `test_hub_zero_radius_singularity`: At `(0, 0, z)`, centrifugal acceleration is `(0, 0, 0)` and `compute_local_up` returns fallback without NaN or `push_error()`.
   - `test_all_four_ring_quadrants`: Checks outward centrifugal direction and inward `local_up` at `-Y`, `+Y`, `+X`, `-X`.
   - `test_coriolis_directions_and_zero_cases`: Checks `-2 * omega x v` for radial inward/outward motion, spinward/anti-spinward motion, zero for axial motion (`v || +Z`), zero for `v = 0`.
   - `test_rotating_inertial_velocity_roundtrip`: Verifies `local_velocity_to_inertial` and `inertial_velocity_to_local` inverse consistency and `v_world = v_local + omega x r`.
   - `test_64bit_vector3d_frame_methods`: Verifies `compute_centrifugal_acceleration_d` and `compute_coriolis_acceleration_d` match analytical double-precision values.

2. **`tests/test_physics_grid.gd`:**
   - `test_station_shuttle_handoff_position_basis_velocity`: Verifies `GridHandoff.transform_state` between `StationGrid` and rotated (`PI` yaw) `ShuttleGrid` preserves world pose and velocity across boundaries (`<= 1e-5`).
   - `test_resolve_active_grid_priority_and_hysteresis`: Inside shuttle bounds transitions `StationGrid -> ShuttleGrid`; within `0.35 m` hysteresis exit margin stays in `ShuttleGrid`; beyond margin drops back to `StationGrid`.
   - `test_1au_nested_shuttle_local_precision`: Sets `StationGrid` `parent_offset_d` at `1 AU` (`1.496e11 m`) inside `SystemFrame`, verifies `local_to_system_position_d` and `to_local_vector3` maintain `<= 1e-4 m` precision without 32-bit jitter.

3. **`tests/test_stage1_kinematics.gd`:**
   - `test_tram_full_ring_to_hub_and_back`: Steps `TramKinematics` at `dt = 1.0/60.0` from `AT_RING` (`-500.0`) to `AT_HUB` (`-2.0`) and back; verifies doors lock while moving, speed caps at `25.0 m/s`, exact endpoint arrival, and `dt <= 0.0` guard.
   - `test_player_mode_hysteresis_and_mag_boots`: Verifies `WALK -> EVA_FLOAT` below `0.05g`, `EVA_FLOAT -> WALK` only above `0.08g`, and `MAG_BOOT` latch/detach against ferrous surface flags.
   - `test_eva_thrust_clamp_and_damping`: Verifies `compute_eva_velocity_step` accelerates along thrust, respects `8.0 m/s` cap, and damps when idle.
   - `test_walk_coriolis_jump_deflection`: Verifies jumping upward along `+Y` inside rotating `StationGrid` experiences spinward/anti-spinward Coriolis deflection (`x != 0`).
   - `test_debug_hud_snapshot_formatting`: Verifies `ship_heat_percent = -1.0` renders `"Ship Heat: N/A"` and `0.0` renders `"Ship Heat: 0.0%"` plus Grid ID, Gravity, and Velocity strings.

### 6.2 Headless Scene Verification (`godot --headless --path . -s res://tests/verify_scene.gd`)
`tests/verify_scene.gd` extends `SceneTree`, installs `_ErrorCaptureLogger`, loads `res://scenes/stage1_station.tscn`, steps Jolt physics via `_physics_process(delta) -> bool`, and asserts:
1. `physics/3d/physics_engine == "Jolt Physics"` and `application/run/main_scene == "res://scenes/stage1_station.tscn"`.
2. All 12 Stage 1 `[input]` actions exist in `InputMap`.
3. Scene instantiates cleanly with `StationGrid`, `SpokeTram`, `ShuttleGrid`, `Player`, `DebugHUD`, and `GridManager`.
4. `ShuttleGrid` contains **0** `CSGShape3D` nodes (only primitive `CollisionShape3D` compounds).
5. Player settles on `StationGrid` at `~1.00g` (`0.95..1.05g`), `WALK` mode, HUD shows `Grid ID: StationGrid`, `Local Gravity:`, `Local Velocity:`, and `Ship Heat: N/A`.
6. Dispatching `SpokeTram` moves it toward hub (`MOVING_TO_HUB`, `current_y` increases); testing player in Hub (`(0, -1.0, 2.0)`) yields `< 0.05g` and `EVA_FLOAT`; toggling Mag-Boots over hub ferrous walkway latches `MAG_BOOT`.
7. Entering parked shuttle airlock (`station_local (0, 0, 22)`) triggers `StationGrid -> ShuttleGrid` handoff, `Local Gravity == 0.00g`, and HUD updates to `Grid ID: ShuttleGrid` + `Ship Heat: 0.0%`.
8. Zero engine/script errors captured -> `quit(0)`.
