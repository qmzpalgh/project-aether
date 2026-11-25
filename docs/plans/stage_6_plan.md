# Stage 6 Implementation Plan: Core Sandbox Careers

**Scope Lock (Gate Discipline):** Implement **ONLY Stage 6**: the four career verticals below. Do **NOT** implement BGS, factions, multiple hulls, NPC crew, save games, PBR, audio or terrain polish (Stage 7). Greybox materials only. All names, modules and commodities are original to Project Aether.

> **CLI Hard Rule:** only `godot --headless --path . -s res://tests/run_tests.gd` and `godot --headless --path . -s res://tests/verify_scene.gd` gate this stage.

---

## 1. File Manifest

**Core (`src/core/careers/`, `RefCounted`) + tests**
- `Create`: `player_ledger.gd`, `cargo_hold.gd`, `commodity_market.gd`, `outfitting_model.gd`, `security_scan_model.gd`, `asteroid_model.gd`, `refinery_model.gd`, `limpet_model.gd`, `ship_combat_model.gd`, `pirate_ai_model.gd`, `boarding_model.gd`, `fss_model.gd`, `dss_model.gd`, `exobiology_model.gd`
- `Create`: `tests/test_economy.gd`, `tests/test_mining.gd`, `tests/test_combat_boarding.gd`, `tests/test_exploration.gd`

**Godot**
- `Create`: `src/entities/shuttle_career_controller.gd` (extends `ShuttleGalaxyController`), `src/entities/career_player_controller.gd` (extends `GalaxyPlayerController`), `src/entities/site_space.gd`, `src/entities/asteroid_field.gd`, `src/entities/pirate_ship.gd`, `src/entities/exobiology_field.gd`, `src/physics/pirate_builder.gd`, `src/physics/career_builder.gd`, `src/ui/station_services.gd`, `src/physics/stage6_careers.gd`, `scenes/stage6_careers.tscn`, `tests/scene_checks/stage6_check.gd`
- `Modify`: `project.godot`, `tests/verify_scene.gd`, `SPEC.md`, `ROADMAP.md`; `shuttle_controller.gd` only if a hook is missing.
- `Delete`: none.

## 2. `project.godot`

`run/main_scene="res://scenes/stage6_careers.tscn"`. Layer 11 `SiteObject` (1024). Nine new actions (51 total):

| Action | Key | `physical_keycode` |
|---|---|---|
| `fire_group_next` | `;` | 59 |
| `limpet_prospector` | `5` | 53 |
| `limpet_collector` | `6` | 54 |
| `limpet_hatch_breaker` | `7` | 55 |
| `detonate_charge` | `0` | 48 |
| `toggle_fss` | `,` | 44 |
| `launch_probe` | `.` | 46 |
| `cycle_subsystem` | `/` | 47 |
| `services_confirm` | `Enter` | 4194309 |

`J` fires the ship's active fire group when seated and the personal sidearm on foot. `G`/`R` equip / fire the Arc Welder, which also cuts sealed airlocks.

## 3. Sites & Frames

- Each `SystemFrame` gains massless bodies of kind `site`: `site_belt` (at 1.75 R of the first ringed planet, else 3 R of the first planet) and `site_signal` (star orbit of the station, or 0.5 AU, +0.005 rad). `soi 1e6`, `exclusion 1e3`, `drop_assist 1e6` m. Arrival uses the Stage 4a assisted glide (ends 1 km out on +Z, co-moving).
- `SiteSpace`: every site object stores a body-relative `Vector3d`. World pose = `world_offset + R⁻¹·(rel − ship_rel)`; `ship_rel = anchor-relative origin + local`. Objects exist only while the instance frame is anchored to the site outside FSD motion; invariant under rebases.
- Asteroids push the ship out by sphere test (hull radius 9 m) with impulse restitution 0.2.

## 4. Sub-plan 6A — Trading, Smuggling & Outfitting

- `PlayerLedger`: credits (start 25 000), vouchers (`bounty`, `exploration`, `exobiology`), fines. No negative balances.
- `CargoHold`: capacity 8 t stock; stacks keyed `(commodity, stolen)`; 1 unit = 1 t and adds to `FuelModel.cargo_mass_t`. Physical canisters (0.5 m boxes, max 32 shown) in the Cargo Hold.
- `CommodityMarket`: 14 commodities; per-station base price `× (0.75..1.3)` from `hash(system index, id)`; buy +6 % spread; each unit traded moves stock and price by `0.4 %`; recovers toward baseline with a 1 h constant. Black-market flag on ≈ half the stations; contraband and stolen goods sell only there (at 75 %).
- `SecurityScanModel`: in a station's 6 km zone, scan fills at `0.1/s · signature`, `signature = clamp(heat/40 %, 0.4, 2)`, × 0.04 in Silent Running. Full scan with illegal cargo ⇒ confiscation + fine `1.5 × value`. Docking ends the scan.
- `OutfittingModel`: slots `fsd, scoop, shield, cargo, laser, mining_laser, refinery, limpets`, grades 1–3 with prices; resale 90 %. Effects: FSD efficiency 1.0/1.2/1.4; scoop 1.0/1.5/2.2; shield 80/120/180; cargo 8/16/32; laser ×1/1.35/1.8; mining ×1/1.5/2.2; refinery 4/6/10 s per t; limpets 2/3/5. A smaller cargo rack is refused while it would not hold the cargo. Physical slot boxes in Engineering rescale and relabel with grade.
- Concourse consoles at ring `(−7, −3.5, +4, +8; z = 7.6)`: Market, Outfitting, Contacts (sell vouchers / pay fines), Refuel. Market, Outfitting and Contacts open `StationServices` (arrows select, `Enter` confirm, `F` close). Docked refuel now costs 50 cr/t at the Refuel console; the free Stage 5 docked refuel keeps only up to 4 t.

## 5. Sub-plan 6B — Mining

- Field: 24 asteroids, radius 12–60 m, seeded, within 2 km of the site, deterministic composition (3 minerals summing to 1). Every 4th has sub-surface deposits; every 6th is deep-core. The nearest three to arrival cover all tiers.
- **Laser:** range 500 m, hold fire; a 1 t-equivalent fragment per 2.0 s/grade, commodity by composition; surface pool 12 fragments, then depleted.
- **Displacement:** drill round at `15 m/s` to deposit depth 8–20 m; detonating with the head within ±2.5 m yields 4 fragments, else 1; each deposit once.
- **Seismic:** core needs total strength in `[0.9, 1.1]` from charges placed on fissures (strength 0.2/0.3/0.4 by hold level; fissures multiply 0.8–1.2). In band ⇒ crack, 8 core fragments; under ⇒ nothing; over ⇒ crack with 3.
- **Limpets:** cost 1 unit of `Limpet Drones` stock (start 24, capacity 24). Prospector 100 m/s, reveals composition and +50 % laser yield; Collector 60 m/s, repeats fetch → hopper for 300 s; Hatch Breaker for 6A/6C piracy. Active count ≤ limpet grade.
- **Refinery:** hopper 12 fragments; refines 1 fragment → 1 t per grade time; full hold pauses.

## 6. Sub-plan 6C — Combat, Piracy & EVA Boarding

- `ShipCombatModel`: shield (regen 1.5/s after 5 s), hull, subsystems `drives`, `power`, `hatch`. Shields absorb first; with a targeted subsystem 70 % of hull damage also hits it. `drives ≤ 0` or `power ≤ 0` ⇒ disabled.
- Pulse laser: range 1500 m, 4 shots/s, 9 dmg × grade, 2° cone, WEP capacitor 40 (1.0/shot, recharge `1 + 1.5·pips`/s), 6 kJ heat/shot. Gated by `CombatLockout` (vanity / docked / unseated).
- Pirate (shield 45, hull 120, drives 35, power 45): `PirateAiModel` LURK (> 1200 m) → ATTACK (seek 300 m standoff, fire 4 dmg/0.5 s inside 5° and 900 m) → FLEE (hull < 35 %) → DISABLED (coasts to rest over 4 s, fires no more). Uses `ShuttleFlightModel`.
- Disabling pays a 12 000 cr bounty voucher. Player hull damage degrades modules; the hull floors at 5 %, after which the pirate breaks off.
- Hatch breaker: shield-down or disabled target, 5 s ⇒ ejects 2 floating canisters (stolen) for collector limpets.
- `BoardingGrid`: interior 4 × 3 × 16 m: airlock (z 5..8), hold (z −3..5), bridge (z −8..−3). Outer door: hold the Arc Welder on it 6 s (`SEALED → CUTTING → OPEN`, progress kept). Zero-G, ferrous deck, orange.
- One guard (30 HP) fires every 1.5 s (12 suit damage) with line of sight; sidearm 10 dmg / 0.35 s, 40 m. Suit 100, regen 2/s after 6 s; at 0 the player is incapacitated 3 s and drops what they carry.
- Two cargo canisters (stolen) and one data core are physical objects: `F` grabs, they follow the hands, `F` on the Cargo Hold stow console stores them. Data core ⇒ 8 000 cr bounty voucher. All guards down + core taken ⇒ ship `COMMANDEERED`.

## 7. Sub-plan 6D — Exploration

- **FSS** (Supercruise, throttle ≤ 10 %): every unresolved body has frequency `f(kind) + jitter`; resolve = tuned within 0.03 and nose within 25° held 1.5 s. Sites and the station count as signals. Bodies known at the start: star, station.
- **DSS:** within 12 radii of a resolved planet or moon; probe flight 2 s; impact = nose-ray hit, or wraps around the limb for impact parameters 1.0–1.6 R; cap radius 45°; coverage on 400 Fibonacci points; mapped ≥ 90 %. Efficiency bonus if ≤ 8 probes.
- **Exobiology:** a mapped moon reveals 8 hotspots (40 km radius), genus per hotspot. Colonies lie on a deterministic 120 m lattice (30 % filled). Samples need 3 colonies of one genus ≥ 100 m apart. Completed genus ⇒ exobiology voucher 15 000 cr. FSS body 500 cr; map 3 000 cr (+50 % efficient).
- `ExobiologyField` spawns green specimens on `PlanetGrid` within 250 m of a landed player.

## 8. HUD

`extra_rows` adds `Career:` (credits, cargo, limpets), `Weapons:` (fire group, capacitor, shield, hull, target), `Mining:`, `Scan:`, and on foot `Suit:` (integrity, carrying, boarding progress). Mandatory rows report `BoardingGrid`.

## 9. Tests

**Unit:** price determinism / spread / elasticity, contraband rules, ledger bounds, outfitting effects and refusals, security scan; laser pool, displacement window, seismic band, limpet state machines, refinery timing; shields / subsystem routing, pirate AI disable and flee, capacitor, cutting, guard, suit; FSS gates, DSS coverage and efficiency, hotspots, colony lattice determinism, sample spacing.

**Scene:** the four complete loops of SPEC Stage 6 on `stage6_careers.tscn`, after every earlier phase.

**Gate:** both commands exit 0 with zero errors.
