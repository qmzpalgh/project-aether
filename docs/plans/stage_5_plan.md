# Stage 5 Implementation Plan: Galaxy Map, Hyperspace & Procedural Stellar Forge

**Scope Lock (Gate Discipline):** Implement **ONLY Stage 5**: the galactic boxel frame, the deterministic 50-star Stellar Forge cluster, per-star `SystemFrame` construction, the 3D Galaxy Map with multi-hop routing, the fuel tank, the continuous Hyperspace jump, and corona Fuel Scooping.

Do **NOT** implement: careers, credits, markets, NPC ships, scanners, outfitting, BGS, PBR or audio (Stages 6–7). Greybox materials only.

> **CLI Hard Rule:** only `godot --headless --path . -s res://tests/run_tests.gd` and `godot --headless --path . -s res://tests/verify_scene.gd` gate this stage.

---

## 1. File Manifest

**Core (`RefCounted`, zero `SceneTree`) + tests**
- `Create`: `src/core/galaxy/galactic_position.gd`, `galactic_boxel.gd`, `star_record.gd`, `stellar_forge.gd`, `system_builder.gd`, `route_planner.gd`, `galaxy_model.gd`; `src/core/flight/jump_drive_model.gd`; `src/core/systems/fuel_model.gd`, `src/core/systems/corona_model.gd`
- `Modify` (additive): `celestial_body.gd` (`kind`, `color`), `star_system_model.gd` (`has_body`, per-system `nav_targets`, `get_next_target`), `debug_hud_snapshot.gd` (`extra_rows`)
- `Create`: `tests/test_stellar_forge.gd`, `tests/test_galactic_boxel.gd`, `tests/test_jump_and_fuel.gd`, `tests/test_fuel_scoop.gd`

**Godot**
- `Create`: `src/entities/shuttle_galaxy_controller.gd` (extends `ShuttleSurfaceController`), `src/entities/galaxy_player_controller.gd` (extends `SurfacePlayerController`), `src/entities/hyperspace_view.gd`, `src/ui/galaxy_map.gd`, `src/physics/stage5_galaxy.gd`, `scenes/stage5_galaxy.tscn`, `tests/scene_checks/scene_check.gd`, `tests/scene_checks/stage5_check.gd`
- `Modify`: `shuttle_controller.gd`, `shuttle_surface_controller.gd` (tolerate systems without a station / moon), `celestial_view.gd` (rebuild, per-body colors), `planet_terrain_view.gd` / `planet_collision.gd` / `srv_controller.gd` (terrain swap), `debug_hud.gd` (extra rows), `project.godot`, `tests/verify_scene.gd`
- `Delete`: none.

## 2. `project.godot`

`run/main_scene="res://scenes/stage5_galaxy.tscn"`. No new layers. Three new actions (42 total): `toggle_galaxy_map` = `U` (85), `galaxy_map_plot` = `Enter` (4194309), `hyperspace_jump` = `H` (72). In the map: arrows orbit, `W/S` zoom, `N` / `[` next / previous star, left click selects, `Enter` plots.

## 3. Galactic Boxel Frame

- Root cube 163 840 ly centred on the galactic centre; octree levels 0–14; level 14 leaf = 10 ly. Address = integer `(level, x, y, z)`. `id64 = level << 58 | x << 44 | y << 30 | z << 16 | index`.
- `GalacticPosition` = leaf cell integers + `f64` offset in `[0, 10)` ly. Differences subtract integers before offsets, so precision is ~`2e-15 ly` (tens of metres) everywhere; no absolute `ly` float is ever used for a difference.
- Density: exponential disc `n0·exp(−R/11000)·exp(−|z|/1000)`, normalized analytically to `4.0e11` systems. Leaf population is a deterministic Poisson draw from the boxel hash.

## 4. Stellar Forge

- Seed 5005, 50 records. Record 0 is the reference system "Aether Prime" (G) at a fixed galactic position; `create_reference_system()` is reused unchanged.
- Records 1–9 force one each of the other classes; the rest are weighted `M .44 K .22 G .14 F .09 A .05 B .03 O .03`. Classes `O B A F G K M` are scoopable; `WD`, `NS`, `BH` are not.
- Placement: each star 5–10 ly from a random earlier star and `>= 3 ly` from all others (cluster always connected at 11 ly).
- Mass / radius / temperature interpolate per-class ranges; luminosity `= r²·(T/5772)⁴`.
- Layout: 0–6 planets on geometric spacing, types `rocky` / `ice` / `gas_giant` (optional ring). A system with a planet has a landable `moon` (0.05–0.4 g, its own terrain seed). Stations: record 0 plus ≈ 40 % of systems with planets.
- Every value derives from `hash(seed, index, salt)` through a local `RandomNumberGenerator`; identical seed ⇒ identical cluster fingerprint.

## 5. SystemFrame Construction (`SystemBuilder`)

Body ids: `star`, `station`, `planet_1..6`, `moon`. Star exclusion altitude `max(0.072·R, floor)`; floors: WD 3e7, NS 5e7, BH 1e8 m. Arrival radius `= exclusion + 1.2·band`, `band = max(R, 1e8)`. One galactic clock: a new system is set to the same `time_s`. Systems without a station park `StationGrid`; systems without a moon disable glide and terrain.

## 6. Fuel & Jump (`FuelModel`, `JumpDriveModel`)

- Tank 16 t. Dry mass 42 t. `fuel(d) = 0.2 + 0.0145·d²·(mass/58)`; at most 4.0 t per jump. `range = sqrt((min(fuel, 4) − 0.2)/(0.0145·mass/58))`.
- Supercruise burns 4e-4 t/s. Empty tank ⇒ FSD engage and jump refused, cruise forces an emergency drop. Normal space regenerates 0.02 t/s up to a 2.25 t reserve (no soft-lock). Docked refuel 1 t/s.
- States: `IDLE → SPOOLING (5 s) → COUNTDOWN (3 s) → TUNNEL (8 s) → IDLE`. Spool needs: seated, free flight or Supercruise, not landed / gliding / mass-locked, SRV aboard, target in range, fuel, FSD not cooling down. Alignment ≤ 10° is needed from COUNTDOWN on, else it holds (countdown resets). Heat 200 kW while spooling.
- At TUNNEL entry the ship is in cruise compression (0.0 g interior), fuel is deducted, `HyperspaceView` streaks replace the sky. At 4 s the `SystemFrame` is swapped. At exit cruise resumes at the arrival radius, facing the star, throttle 0, `V_MIN`. `ShuttleGrid` stays pinned; no fade, no scene load.

## 7. Corona (`CoronaModel`)

`x = altitude above exclusion / band`, active for `0 <= x < 1` in Supercruise. Star heat `1.3 MW · k_T · (1−x)²`, `k_T = clamp(T/5772, 0.5, 1.6)^0.5` (BH 0). Scoop rate `0.30 t/s · (1−x)^1.5`, plus 60 kW·(1−x) when scooping; requires a scoopable class and a non-full tank. Scooping happens automatically.

## 8. HUD

`extra_rows` adds `Fuel:` (t, %, range, scoop rate) and `Jump:` (system, route hop, state). Four mandatory rows unchanged; Grid ID stays `ShuttleGrid` through a jump.

## 9. Tests

**Unit:** forge determinism, class coverage, spacing / connectivity, seed sensitivity; boxel round trip, parent / child, sub-kilometre precision at 80 000 ly, density total 4e11 ± 2 %; fuel curve, range inverse, refusal, reserve; jump state machine; routes (all 50 reachable, hop limits); corona heat / rate monotonicity, thermal equilibrium (< 100 % at x = 0.6, > 100 % at x = 0); every generated system builds and is finite.

**Scene:** after every Stage 1–4b phase: board, undock, clear mass lock, open map, plot a ≥ 2-hop route, jump, assert 0 g / pinned grid / fuel burn / fresh `SystemFrame`, scoop (fuel up, heat up), second hop, plus a jump into a compact-object system without scooping.

**Gate:** both commands exit 0 with zero errors.
