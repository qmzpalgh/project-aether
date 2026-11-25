# Stage 4b Implementation Plan: Greybox Moon Landing & First-Person SRV

**Scope Lock (Gate Discipline):** Implement **ONLY Stage 4b**: the landable 1:1 greybox moon with procedural crater/ridge heightfield LOD, the Orbital Cruise → Glide → Surface Normal Space descent, landing gear and touchdown, `PlanetGrid`, interior surface gravity, and the deployable first-person SRV (`SRVGrid`) with roof turret, gunner monitor, and the shared Vehicle Vanity Camera.

Do **NOT** implement: atmospheres, other landable bodies, auto-landing, SRV fuel / damage / cargo, enemies, scanners, hyperspace, high-poly models, custom shaders, or any Stage 5+ system.

> **CLI Hard Rule:** only `godot --headless --path . -s res://tests/run_tests.gd` and `godot --headless --path . -s res://tests/verify_scene.gd` gate this stage.

---

## 1. File Manifest

**Core (`src/core/` + `tests/`, `RefCounted`, zero `SceneTree`)**
- `Create`: `src/core/astro/planet_terrain.gd` (`PlanetTerrain`), `src/core/flight/surface_transition_model.gd` (`SurfaceTransitionModel`), `src/core/flight/landing_model.gd` (`LandingModel`), `src/core/srv/srv_model.gd` (`SrvModel`), `src/core/srv/srv_deployment_model.gd` (`SrvDeploymentModel`), `src/core/srv/srv_turret_model.gd` (`SrvTurretModel`)
- `Modify` (additive): `celestial_body.gd` (`mass_lock_altitude_m`, `has_terrain`), `local_instance_frame.gd` (surface velocity match), `supercruise_model.gd` (`SURFACE_GLIDE`), `shuttle_flight_model.gd` (`external_accel_sys`), `physics_grid_frame.gd` (planetary gravity), `debug_hud_snapshot.gd` (`surface_text`, `srv_text`), `vanity_camera_model.gd` (`create_srv_presets`)
- `Create`: `tests/test_planet_terrain.gd`, `tests/test_surface_transition.gd`, `tests/test_landing_and_gravity.gd`, `tests/test_srv.gd`

**Godot (`src/entities/`, `src/physics/`, `src/ui/`, `scenes/`, `project.godot`)**
- `Create`: `src/physics/planet_terrain_view.gd` (`PlanetTerrainView`, quadtree mesh LOD), `src/physics/planet_collision.gd` (`PlanetCollision`, CPU trimesh tiles), `src/physics/shuttle_surface_builder.gd` (gear, ramp, bay doors, consoles, MFD), `src/physics/srv_builder.gd`, `src/entities/shuttle_surface_controller.gd` (extends `ShuttleController`), `src/entities/surface_player_controller.gd` (extends `PlayerController`), `src/entities/srv_controller.gd`, `src/physics/stage4b_surface.gd`, `scenes/stage4b_surface.tscn`
- `Modify`: `shuttle_controller.gd` and `player_controller.gd` (override hooks only), `grid_manager.gd` (`unregister_grid_node`), `celestial_view.gd` (larger shells), `debug_hud.gd` (two rows), `project.godot`, `tests/verify_scene.gd`
- `Delete`: none. Stage 1–4a scenes MUST keep loading and behaving identically; all new behavior is in 4b subclasses or defaults-off fields.

## 2. `project.godot`

`run/main_scene="res://scenes/stage4b_surface.tscn"`. Layers: 9 `PlanetSurface` (256), 10 `SRVHull` (512). Three new actions (39 total):

| Action | Key | `physical_keycode` |
|---|---|---|
| `toggle_landing_gear` | `L` | 76 |
| `srv_deploy_recover` | `O` | 79 |
| `toggle_gunner_monitor` | `Y` | 89 |

SRV reuse: `W/S` throttle, `A/D` steer, `Space` jump thrusters, `Ctrl` handbrake, arrows turret (gunner) / air pitch, `Q/E` air roll, `J` fire, `V`/`Tab`/`[` vanity, `F` exit.

## 3. Frames

1. Skadi does not spin: moon axes ≡ SystemFrame axes. "Moon-relative" = SystemFrame minus moon centre, `Vector3d`.
2. **Surface frame:** `LocalInstanceFrame` anchored to the moon with no rail. Real gravity `g = GM/r²` acts on the ship as `external_accel_sys`; FA ON adds thrust feed-forward (hover), FA OFF falls.
3. **Parking orbit → surface:** falling below 30 km in normal space converts rail → anchored frame. Residual orbital velocity decays by smoothstep over 15 s (`surface_match`); gravity is weighted by the match fraction, so felt gravity blends 0 g → 0.3 g and position is continuous.
4. **PlanetGrid:** site frame, 64-bit moon-relative origin on the terrain below the ship, `+Y` = local up. Re-sited when the ship is > 5 km away (never while landed). Registered (priority 5, half-extent 60 km) only in the surface frame; `ShuttleGrid` is parented to it while landed.
5. World3D stays pinned to the ship (identity). While landed the whole surface is static in World3D. The existing 2000 m World3D re-center also moves `PlanetGrid` and `SRVGrid`.

## 4. Terrain (`PlanetTerrain`)

- Equal-angle cube-sphere; 6 faces, quadtree levels 0–14, chunks of 32×32 cells (finest cell ≈ 4.5 m). Seed 4204.
- Height = basins (400 km, 1200 m) + ridges (60 km ridged ×4, 800 m) + hills (6 km fbm ×4, 90 m) + fine (300 m fbm ×2, 2.5 m) + craters (cellular F1 at 40 km / 5 km / 600 m / 110 m; depth 900 / 260 / 45 / 3.5 m, raised rim).
- `sample(pos_d)` intersects the radial with the actual finest-lattice triangle ⇒ SRV wheels, ship guard, collision tiles and finest mesh agree to ≤ 1e-2 m. Main-thread height cache; bulk builders are cache-free and thread-safe.
- **View:** chunk splits when `distance < 1.8 × chunk size`, horizon-culled, built on `WorkerThreadPool` (≤ 6 in flight), 4 children swap in together, skirts hide cracks, 64-bit chunk centres re-anchored every 2 km. Above ≈ 500 m altitude the visual root is uniformly scaled about the camera to stay inside 105 km. Active below 600 km; the sphere proxy hides once the 6 root chunks exist. Shaded blue (gravity-active) vertex colours.
- `CelestialView` shells grow (200 km farthest, stars 250 km, camera near 0.1 m / far 400 km — larger ratios degenerate the float32 frustum) so terrain always draws in front of other bodies.
- **Collision:** 16×16-cell `ConcavePolygonShape3D` tiles (layer 9), 3×3 around the player, one per tick (centre first), enabled only while landed. Player is lifted if ever > 0.3 m below terrain.

## 5. Descent State Machine (`SurfaceTransitionModel`)

`DEEP_SPACE → ORBITAL_CRUISE → GLIDE → SURFACE_FLIGHT → LANDED` (and back).
- ORBITAL_CRUISE: cruising, altitude < 200 km.
- GLIDE: cruise sweep reaches the 30 km exclusion sphere (always ≤ 2500 m/s because of the well cap). Path follows the nose with flight-path angle clamped to [−60°, −10°]; `v = sqrt(v1² + (v0² − v1²)·f)`, `f = clamp((alt_terrain − 3000)/(30000 − 3000))`, `v0 = 2500`, `v1 = 150`. Nose > +10° above the horizon aborts back to Supercruise. `[B]` ends it early (≤ 200 m/s).
- Interior gravity = `smoothstep(1 − f)·g` during glide; 0 in cruise; `−thrust` in surface flight; full `g` landed.
- SURFACE_FLIGHT at 3 km above terrain: velocity carried over, anchored to the moon.
- Launch: moon mass-lock altitude is 5 km; engage with the nose above the horizon and cruise climbs out at 2500 m/s. Drops below 30 km always use the surface frame.

## 6. Landing (`LandingModel`)

- Gear: 2 s travel; pads at `(±2.4, −6.5, −7.5)`, `(±3.4, −6.5, 6.0)`; belly contact plane `y = −4.0`.
- Touchdown: gear fully down, ≥ 1 pad touching, sink ≤ 4 m/s, lateral ≤ 3 m/s, tilt to terrain plane ≤ 15° ⇒ `SETTLING` (1 s smoothstep to the 4-pad plane) ⇒ `LANDED`. Otherwise push-out and impulse (restitution 0.2); impacts > 6 m/s damage `reactor_core` by `(v − 6)·0.03`.
- Landed: attitude/position frozen in 64-bit, `last_linear_accel = 0`, boarding ramp extends from the aft hatch, hatch console enabled (locked during surface flight). Retract refused while landed. Lift-off: seated pilot, heave > 0.2 ⇒ 1 m/s up, 1.5 s contact grace. Blocked while the SRV lift moves. Docking auto-retracts gear.

## 7. SRV

- Chassis 2.2 × 0.5 × 3.4 m, 1800 kg, origin at CoM, 4 wheels `(±1.05, −0.15, ±1.25)`, wheel radius 0.4 m, suspension 0.5 m. `k = 11000 N/m`, `c = 2200 N·s/m`, bump stop 80000 N/m, μ = 0.95, drive 1800 N/wheel, top 30 m/s, steer 30° → 8°. 240 Hz substeps in moon-relative 64-bit.
- Jump thrusters 9900 N along body up, 3 s capacity, 0.5 s/s recharge grounded; airborne rate control + auto-level; parked SRV sleeps. Chassis corner contacts for rollovers.
- Deployment: `STOWED → LOWERING (4 s) → DEPLOYED → RAISING (4 s)`. Deploy requires LANDED; recover requires ≤ 2.5 m from the bay centre, ≤ 0.5 m/s, within 30° of the ship axis (either way). Continuous pose blend, bay doors slide.
- Boarding: cargo console `[F] Board SRV` (stowed) or side consoles (deployed), `SeatTransitionModel` interpolation. Exit stowed → cargo deck; deployed (≤ 1 m/s) → ground beside the SRV. Cargo console also deploys / recovers unmanned.
- Hull sweep (`cast_motion`, layer 2) keeps the SRV out of the shuttle.
- Turret yaw 360°, pitch −10°..+60°, 0.2 s cooldown. Gunner monitor = dashboard `SubViewport` from the turret camera; firing requires it. Vanity view: turret still slews, reticle/locks/firing disabled through a dedicated `CombatLockout`.
- SRV left behind persists at its 64-bit surface position.

## 8. HUD

Debug HUD: four mandatory rows unchanged (`PlanetGrid`, `SRVGrid` IDs; Ship Heat `N/A` on foot outside, ship datalink in the SRV). New rows: `Surface:` (phase, altitude AGL, vertical speed, gear, lat/lon, message) and `SRV:` (speed, deployment, jump charge, wheels, turret). Cockpit `CockpitSurfaceMfdLabel`, SRV `SrvDashLabel`.

## 9. Tests

**Unit:** terrain determinism / lattice agreement / relief bounds / lattice continuity across faces; phase transitions by altitude, glide speed profile, no terrain tunnelling, gravity blend 0 → 0.3 g, orbit → surface match continuity; gear timing, touchdown gates, settle pose, 0.3 g on ShuttleGrid (landed, hover, free fall) and Player (walk mode, grid handoff); SRV static sag, acceleration / top speed / braking / steering, traction limit, 0.3 g jump, airborne levelling, rollover recovery, deploy / recover / board gates, turret + lockout.

**Scene (`verify_scene.gd` on `stage4b_surface.tscn`):** every Stage 4a phase as regression; after the lunar-orbit walk: cruise → glide → surface flight (assert continuity, gravity blend, terrain visible), gear, touchdown, 0.3 g interior, walk out airlock and ramp onto PlanetGrid, board and drive the deployed SRV, gunner fire, vanity lockout, return, recover into the bay, exit to the cargo deck, re-seat, lift off, climb, Supercruise, then the Stage 4a return to station.

**Gate:** both commands exit 0 with zero errors.
