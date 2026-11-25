# Stage 7 Implementation Plan: Offline BGS, Multi-Ship Roster, NPC Crew & Polish Pass

**Scope Lock (Gate Discipline):** Implement **ONLY Stage 7**. Do **NOT** implement the Post-Stage-7 backlog (40-hull fleet, station variants, fighters, aliens, extra BGS states, carriers, colonization). Earlier scenes keep their greybox look and behavior; every polish feature is enabled by `stage7_polish.gd` only.

> **CLI Hard Rule:** only `godot --headless --path . -s res://tests/run_tests.gd` and `godot --headless --path . -s res://tests/verify_scene.gd` gate this stage.

---

## 1. File Manifest

**Core + tests**
- `Create`: `src/core/bgs/bgs_model.gd`, `src/core/ships/hull_catalog.gd`, `src/core/ships/ship_roster.gd`, `src/core/ships/crew_model.gd`, `src/core/save/save_game.gd`
- `Modify` (additive, defaults unchanged): `planet_terrain.gd` (`variation_enabled`), `fuel_model.gd` (`reference_mass_t`), `security_scan_model.gd` (`rate_multiplier`), `physics_grid_frame.gd` (`extra_bounds`), `jump_drive_model.gd` (`spool_time_s`)
- `Create`: `tests/test_bgs.gd`, `tests/test_roster_and_crew.gd`, `tests/test_save_game.gd`, `tests/test_terrain_polish.gd`

**Godot**
- `Create`: `src/entities/shuttle_fleet_controller.gd`, `src/entities/fleet_player_controller.gd`, `src/entities/polish_effects.gd`, `src/entities/ship_audio.gd`, `src/physics/hull_variant_builder.gd`, `src/shaders/terrain_polish.gdshader`, `src/physics/stage7_polish.gd`, `scenes/stage7_polish.tscn`, `tests/scene_checks/stage7_check.gd`
- `Modify`: `debug_materials.gd` (PBR style), `planet_terrain_view.gd` (geomorph, relief maps, grain hash), `shuttle_controller.gd` (`hull_thrust_factor`), `debug_hud.gd` (toggle), `career_builder.gd` (two services), `project.godot`, `tests/scene_checks/scene_check.gd`, `tests/scene_checks/stage6_check.gd`, `tests/verify_scene.gd`, `SPEC.md`, `ROADMAP.md`

## 2. `project.godot`

`run/main_scene="res://scenes/stage7_polish.tscn"`. Three actions (54 total): `toggle_debug_hud` F3 (4194334), `quick_save` F5 (4194336), `quick_load` F9 (4194340).

## 3. BGS (`BgsModel`)

- Tick = 600 s. 20 000 core systems; cluster index `i < 50` maps to system id `i`. Systems with a station are inhabited (`>= 10`).
- **Baselines** are pure functions of `(seed, system, tick)`: 4 factions' influence (normalized), `economy`, `security`, `supply` in [-1, 1] as two-octave value noise over ticks. Nothing is stored until touched.
- **Dirty deltas:** player actions add sparse per-system deltas `(amount, tick)` decaying `0.97^ticks`; entries under 1e-4 are dropped on query. Querying any system is O(1) in elapsed ticks.
- **States** (priority): `WAR` conflict — top two influences within 0.03; `LOCKDOWN` security < −0.65; `FAMINE` supply < −0.65; `BUST` economy < −0.6; `BOOM` economy > 0.6; else `NONE`. A condition must hold at the current and previous tick, or at the current tick when a delta alone caused it.
- Market category multipliers: BOOM industrial 1.35 mineral 1.25 consumer 1.1; BUST 0.75 / 0.75 / 0.9; WAR military 1.9 industrial 1.3 consumer 1.2; LOCKDOWN consumer 1.5 military 0.7 contraband 1.8 mineral 0.85; FAMINE consumer 2.2. Security levels HIGH / MEDIUM / LOW scale scan rate 1.4 / 1.0 / 0.6; LOCKDOWN doubles it.
- Actions: trade +0.0008 economy and supply per 100 cr-of-value unit (consumer sales ×3 supply), bounty +0.15 security and +0.03 controlling influence per 10 000 cr, smuggling −0.12 security, support (exploration / exobiology data) +0.02 influence to the runner-up per 10 000 cr.

## 4. Hulls & Roster

| Hull | Size | Price | Dry / ref mass | Tank | Max jump fuel | Thrust | Crew | Cargo × | Shield × | Half width |
|---|---|---|---|---|---|---|---|---|---|---|
| Wren | Small | 0 | 42 / 58 t | 16 t | 4.0 t | 1.0 | 1 | 1 | 1.0 | 3.4 m |
| Heron | Medium | 48 000 | 90 / 122 t | 32 t | 5.0 t | 0.85 | 2 | 2 | 1.5 | 6.9 m |
| Albatross | Large | 165 000 | 180 / 244 t | 64 t | 6.5 t | 0.7 | 3 | 4 | 2.2 | 8.4 m |

- All hulls share the canonical command core (cockpit, cargo, engineering, airlock, SRV bay). Heron adds two flank bays off the Cargo Hold (crew quarters, cargo annex). Albatross adds four: longer flanks to z = 7 divided by a bulkhead (crew quarters, workshop, cargo annex, med bay). Doorways at z −2.2..−0.8, floors ferrous. `ShuttleGrid.extra_bounds` covers the flanks so apparent gravity and grid ID are correct there.
- Switching needs the ship docked and nobody aboard. Each owned ship keeps its own outfit grades and fuel; cargo transfers if it fits. Resale 80 %. Widths fit the 18 m docking slot.

## 5. Crew (`CrewModel`)

Four candidates per station, seeded. Roles: co-pilot (jump spool × 0.6), gunner (turret 5 dmg / 0.8 s at an attacking pirate within 800 m, never while docked), engineer (repairs faulted modules 0.03/s). Hire fee 2 000–6 000; wage 2 % of the fee per BGS tick; unpaid crew leave. Crew appear as NPC bodies at stations aboard.

## 6. Polish

- **P-01:** children fade in by geomorphing from the parent surface over 0.6 s (`CUSTOM0` parent offset, `CUSTOM1` parent normal, per-instance `morph`); merges morph out before hiding.
- **P-02:** view activates below 6 000 km; chunks of level ≤ 8 carry baked object-space relief normal maps (128² for level ≤ 2, else 64²) so craters read from orbit.
- **P-03:** `variation_enabled`: 320 km regional masks vary each crater tier's amplitude 0.15–1.4, 70 km warp breaks the lattice, fresh / degraded profiles alternate by region, every crater cell has its own size and a third are empty, plus 22 km hummocks.
- **PBR:** shared debug materials restyled in place (triplanar noise albedo + normal, metallic / roughness), ACES tonemap, glow, SSAO, shadowed sun. Thruster plumes scale with thrust; hatch mesh eases.
- **Audio:** `AudioStreamPlayer3D`s with synthesized loops: reactor, thrusters, FSD, concourse, alarm, weapons.
- **Debug HUD** toggles with F3 (telemetry keeps updating).

## 7. Saves

JSON at `user://aether_save.json`: ledger, cargo, roster, crew, BGS deltas, galaxy position, visited set, clock. Autosave on docking (never headless), F5 saves and F9 loads while docked.

## 8. Tests

**Unit:** baseline determinism and normalization, O(1) lazy query equals stepped query, delta decay, every state reachable, price multipliers, security; roster buy / switch / refuse / resale / persistence; crew hire / slot / wage / effects; JSON round trip and corrupt-file refusal; terrain variation determinism, relief bound, regional contrast, default unchanged, morph data.

**Scene:** drive home through BOOM, WAR and LOCKDOWN with recorded actions and assert terminal prices; buy and switch Small → Medium → Large at the Shipyard, walking each hull's distinct rooms; hire crew and see the NPC and effect; HUD toggle; audio and PBR present; save / load round trip.
