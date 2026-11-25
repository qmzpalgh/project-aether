# Stage 4a Implementation Plan: 64-Bit Star System & Supercruise

**Scope Lock (Gate Discipline):** Implement **ONLY Stage 4a**: the 64-bit reference star system on Keplerian rails, the rebasing `LocalInstanceFrame`, World3D floating-origin re-centering, Supercruise with gravity-well braking and Orbital SOI co-moving drop, scaled-projection celestial rendering, nav/cruise MFD + Debug HUD, `scenes/stage4a_system.tscn`, and Stage 4a verification.

Do **NOT** implement: planetary surface collision, landing, `PlanetGrid`, surface gravity on the player or ship, SRV, SCO overdrive, hyperspace, fuel, procedural generation, autopilots, scanners, high-poly models or custom shaders. The moon is a non-landable placeholder.

> **CLI Hard Rule:** only `godot --headless --path . -s res://tests/run_tests.gd` and `godot --headless --path . -s res://tests/verify_scene.gd` gate this stage.

---

## 1. File Manifest

**Core (`src/core/` + `tests/`, `RefCounted`, zero `SceneTree`)**
- `Create`: `src/core/astro/kepler_orbit.gd` (`KeplerOrbit`), `src/core/astro/celestial_body.gd` (`CelestialBody`), `src/core/astro/star_system_model.gd` (`StarSystemModel`), `src/core/astro/local_instance_frame.gd` (`LocalInstanceFrame`), `src/core/flight/supercruise_model.gd` (`SupercruiseModel`)
- `Modify`: `src/core/flight/shuttle_flight_model.gd` (additive `step_attitude`), `src/core/telemetry/debug_hud_snapshot.gd` (additive nav fields)
- `Create`: `tests/test_star_system.gd`, `tests/test_local_instance_frame.gd`, `tests/test_supercruise.gd`

**Godot (`src/entities/`, `src/physics/`, `src/ui/`, `scenes/`, `project.godot`)**
- `Create`: `src/entities/celestial_view.gd` (`CelestialView`), `src/physics/stage4a_system.gd` (`Stage4aSystem`), `scenes/stage4a_system.tscn`
- `Modify`: `src/entities/shuttle_controller.gd`, `src/entities/player_controller.gd`, `src/physics/shuttle_builder.gd` (`add_nav_mfd`), `src/ui/debug_hud.gd`, `project.godot`, `tests/verify_scene.gd`
- `Delete`: none. Stage 1–3 scenes MUST still load and behave identically (`setup_stage4a()` never called ⇒ no change).

**Preload DAG (cold-cache, acyclic):** `vector3d` ← `kepler_orbit` ← `celestial_body` ← `star_system_model` ← {`local_instance_frame`, `supercruise_model`} ← `shuttle_controller`; `star_system_model` ← `celestial_view`; `stage4a_system` extends `stage3_systems` by path.

## 2. `project.godot`

`run/main_scene="res://scenes/stage4a_system.tscn"`. Four new actions (36 total); layers unchanged (no new collision layer is needed: celestial bodies have no colliders).

| Action | Key | `physical_keycode` |
|---|---|---|
| `toggle_supercruise` | `B` | 66 |
| `cycle_nav_target` | `N` | 78 |
| `cruise_throttle_up` | `=` | 61 |
| `cruise_throttle_down` | `-` | 45 |

While in Supercruise the fore/aft stick axis (`W`/`S`) also drives the throttle.

## 3. Coordinate Frames

1. **SystemFrame** — star-centred, inertial, metres, `Vector3d`; `+Y` is the ecliptic normal. Single simulation clock `StarSystemModel.time_s` (1:1 real time).
2. **LocalInstanceFrame** — non-rotating, co-moving, 64-bit origin. Ship flight state (`ShuttleFlightModel.position_d`, velocity) and `station_origin_d` live here. Origin = `anchor body(t) + [rail(t)] + offset_d`.
   - Station anchor (docked / near station): rail none, `body_to_local_d("station")` = exactly `-offset_d`, so docking math never touches 1 AU magnitudes.
   - Parking-orbit anchor (normal space near star/planet/moon): rail = circular Kepler orbit through the drop point ⇒ interior is true free-fall `0.0g`.
   - Cruise anchor: offset is overwritten with the ship's SOI-relative position each tick (local position ≡ 0).
   - **Rebase:** before each flight step, if `|position_d| > 2000 m`: `offset_d += position_d`, `station_origin_d` recomputed, `position_d = 0`. Velocity/attitude untouched; system position preserved to ≤ `1e-3 m` at 1 AU.
3. **World3D render frame** — undocked: `ShuttleGrid` pinned at `world_offset` with identity basis (interior never moves ⇒ no jitter). Docked: `StationGrid` pinned at `world_offset`. `world_offset = 0` unless an EVA player is > `2000 m` from the World3D origin, in which case all grids and the player shift atomically, before the physics step, so the player returns to the origin; it snaps back to zero when the player is within `1500 m` of the pinned grid. Shifted nodes get `reset_physics_interpolation()`. Player velocity is untouched.
4. **StationGrid parking:** when the ship is > `15000 m` from the station, `StationGrid` is hidden and frozen at `(0, -200000, 0)` (hull cast skipped) and a projected proxy is drawn; it returns when within range.

## 4. Reference System (`StarSystemModel.create_reference_system()`)

| id | Name | parent | GM (m³/s²) | R (m) | Orbit | Exclusion altitude | SOI |
|---|---|---|---|---|---|---|---|
| `star` | Aether Prime (G2V) | — | 1.32712440018e20 | 6.957e8 | origin | 5.0e7 | ∞ |
| `station` | Ring Station | star | 0 | 0 | a = 1 AU, e = 0, M0 = 0 | 3.0e3 | 1.0e6 |
| `gas_giant` | Boreas (ringed 1.3–2.2 R) | star | 9.0e16 | 5.8e7 | a = 2.5 AU, e = 0.04, i = 1.5°, M0 = 40° | 2.0e6 | `a (m/M)^0.4` |
| `moon` | Skadi (0.3 g) | gas_giant | `0.3·9.81·R²` | 1.5e6 | a = 8.0e8, e = 0.01, i = 3°, M0 = 200° | 3.0e4 | `a (m/M)^0.4` |

`AU = 1.495978707e11`, `C = 299792458`. Nav target cycle: station → gas_giant → moon → star; default `moon`.
- `exclusion_radius = R + exclusion_alt`; `mass_lock_radius = R + 0.6·exclusion_alt`; `floor_radius = R + exclusion_alt/3` (bodies with R > 0: ship is clamped and inward velocity removed; placeholder until Stage 4b terrain).
- Kepler: Newton on `M = E - e sin E` (≤ 12 iterations, tol 1e-14); perifocal `P`,`Q` in `Vector3d`; standard elements mapped `(x,y,z) → (x, z, -y)`.
- Dominant body = containing SOI with the smallest radius; 5 % exit hysteresis.
- Distance text: `m` < 10 km, `km` < 0.1 Mm, `Mm` < 1 Ls, `Ls` < 0.1 AU, else `AU`.

## 5. Supercruise

States `NORMAL → CHARGING (5 s) → SUPERCRUISE → COOLDOWN (4 s) → NORMAL`.

- **Engage gates:** pilot seated, `FREE_FLIGHT`, state `NORMAL`, not inside any mass-lock radius, not (inside `1.1 × exclusion_radius` with heading inward). Re-checked at charge completion (except the seat); failure aborts to NORMAL with a reason. Engaging shuts the airlock hatch and disables its console until COOLDOWN.
- **Gravity-well cap:** per body `alt = max(dist - exclusion_radius, 0)`; `D = 10·sqrt(GM)`; `factor = min(1 + alt/D, 6)` (`6` if GM = 0);
  `cap = V_MIN + alt/3.0 s · factor`; system cap = `min` over bodies, clamped to `2001 c`. `V_MIN = 2500 m/s`. For GM = 0 the well is the FSD nav-beacon envelope.
- **Throttle** `[0,1]` (0.5 at engage, rate 0.5/s); target = `clamp(throttle·cap, V_MIN, cap)`. Accelerate `v·exp(1.0·dt)`, brake `v·exp(-1.5·dt)`, then **hard clamp `v ≤ cap`** (involuntary braking).
- **Kinematics:** SOI-relative `rel_d += (heading·v + residual·s)·dt`, `ship = body(t) + rel_d`; substeps ≤ 1/60 s (max 64). On SOI change `rel_d` is re-expressed (position-continuous) and `residual = v_frame_old − v_frame_new` decays `s = 1 → 0` by smoothstep over `2 s` (co-moving match).
- **Swept exclusion test** (64-bit segment vs sphere) each substep ⇒ clamp to the boundary and drop: `ARRIVAL` if `v ≤ 1e6 m/s` and matched, else `EMERGENCY` (cooldown ×2). Cannot tunnel.
- **Manual drop:** allowed when `v ≤ 1e6 m/s` and matched; otherwise refused with a reason.
- **Exit:** station SOI → station anchor; otherwise parking orbit about the SOI body. Local velocity is zero in the co-moving frame; system position continuous ≤ `1e-3 m`; attitude unchanged.
- **Interior:** `0.0g` throughout (`last_linear_accel_body = 0`); attitude uses FA-ON rate control (`step_attitude`). Leaving the seat mid-cruise holds throttle and heading.
- **Heat:** +200 kW charging, +100 kW cruising via `external_heat_w`.

## 6. Presentation

- `CelestialView`: scaled projection about the active camera — farthest body at 36000 m, each nearer body ×0.75; uniform scale `r/d` preserves angular size and occlusion. Sphere meshes 256×128; minimum drawn angular radius 0.0012. Nav-marker `Label3D` per body visible only while seated. 600-star `MultiMesh` sky at 90000 m replaces the Stage 1 star boxes. Both cameras `far = 120000`. Sun light direction follows the 64-bit star bearing.
- `CockpitNavMfdLabel` at `(0.8, 0.74, -8.9)`: state, target + distance, speed `c`, cap `c` + limiting body, throttle, SystemFrame AU, block reason.
- Debug HUD: `system_frame_text`, `nav_text`, `supercruise_text` rows, appended after Stage 3 rows when non-empty; `format_velocity()` in cruise adds ` | km/s | c`. Four mandatory rows keep their prefixes.

## 7. Tests

**Unit:** `test_star_system` (Kepler radius/velocity/period/energy, parent hierarchy, 0.3 g, SOI resolution + hysteresis, distance text, HUD snapshot compatibility); `test_local_instance_frame` (1 AU round trip ≤ 1e-3 m, rebase continuity over many rebases, exact station origin, parking orbit radius/speed, f32 contrast); `test_supercruise` (cap monotonic, mass ordering, > 2000 c reachable, V_MIN at exclusion, charge/mass-lock/heading gates, SOI match continuity, swept no-tunnel with large dt, drop gates, full station→moon flight).

**Scene (`verify_scene.gd`, on `stage4a_system.tscn`):** every Stage 3 phase as regression, plus — after the vanity phase — engage from the station, fly to the gas giant, then to the moon (asserting cap braking, HUD/MFD text, position continuity, `StationGrid` parked), drop near the moon, stand and walk the interior 240 frames with ≤ 1e-3 m deviation and rebase continuity, cruise back, arrival-drop at the station, re-dock ≤ 1e-3 m/s; finally EVA floating-origin rebase.

**Gate:** both commands exit 0 with zero errors.

## 8. Amendment (post play-test)

- **Nav ETA** on the Debug HUD, Nav MFD, and target marker, recomputed at 1 Hz (and on target change), counted down between. Cruise: replays the acceleration + gravity-well curve along the straight line at the current throttle (`--` if the nose is > 60° off). Normal space: distance / closing speed.
- **Station drop assist:** within `10 Mm` of the station `[B]` is always accepted (no speed or match limit), and arrival at the 3 km boundary uses it too. State `DROP_GLIDE` ("STATION APPROACH", 4 s): radius eases logarithmically while the bearing arcs around the station, ending at rest at station `(0, 0, 1000)` facing the slot. Continuous — no teleport, interior `0.0g`, hatch locked; the path cannot pass inside 1 km. Replaces §5's station exit and §7's 3 km arrival check.
