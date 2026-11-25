# Future Roadmap: Project Aether (Post-Vertical-Slice Milestones)

This document holds milestones and endgame systems deferred beyond the Stages 1–4b vertical slice in [SPEC.md](SPEC.md). None of the features below are active deliverables until Stages 1–4b pass all headless unit and scene checks per `AGENTS.md` Gate Discipline.

## Deferred Vertical-Slice Mechanics (Post-Stage-4)

- **Supercruise Overcharge (SCO):** Manual overdrive mode surging Supercruise speed and acceleration out of deep gravity wells at the cost of thermal buildup, high fuel burn, and rotational control buffeting.
- **Auto-Docking Autopilot:** A docking computer that flies the shuttle into the rotating station bay and onto its pad. It must be a distinct mode that owns the controls while engaged, rather than a second stabilization layer competing with Flight Assist. (Stage 3's Drift Hold / Attitude Hold autopilot was prototyped and removed for that reason; Flight Assist alone governs an unattended ship.)
- **Coupled Atmosphere, Fire & Suction Hazards:** Multi-compartment ship O2 tracking, electrical/coolant fires depleting cabin O2 and escalating hull heat, directional hull-breach vacuum suction forces on unlatched crew, and helmet O2 depletion timers.
- **Expanded Cockpit & Visor Presentation:** Full cockpit scanner globes, target holo-displays, canopy projectors, comms/navigation MFD menus, visor breach distortion/frost/crack shaders, depressurization audio cues, and decorative station observation lounges / animated cargo docks.

## Stage 5: 3D Galaxy Map, Hyperspace Jumps & Stellar Forge

- **Deliverable:** 3D Galaxy Map, procedural Stellar Forge generator producing a 50-star cluster with varied spectral classes (covering `O, B, A, F, G, K, M`, white dwarfs, neutron stars, and black holes) and orbital layouts, Galactic Boxel Frame (hierarchical spatial octree addressing real-scale ~400B star systems in `ly` without floating-point precision loss), Hyperspace jump sequence, and stellar corona Fuel Scooping.
- **Gameplay Gate:** Player opens the 3D Galaxy Map, plots a route across the 50-star procedural cluster, charges FSD, executes a continuous Hyperspace jump arriving in Supercruise at the target star's exclusion margin (thermal/gravity safety radius) without loading screens, skims the corona to Fuel Scoop while balancing thermal buildup, and continues multi-hop exploration.
- **Exit Criteria:** Gate passes when headless Stellar Forge determinism tests (identical seed yields identical 50-star cluster properties), fuel-consumption/jump-range tests, and Fuel Scooping thermal-equilibrium unit tests pass (`godot --headless --path . -s res://tests/run_tests.gd`); the Stage 5 `.tscn` instantiates with zero script or load errors; and all four Debug HUD fields update without errors.

## Stage 6: Core Sandbox Careers

*(Before implementation, split Stage 6 into dedicated sub-plans per career vertical.)*

- **Combat, Piracy & Zero-G EVA Ship Boarding:** Bounty hunting, conflict zones, cargo-hatch breaking, disabling drives/power plants on crippled ships, breaching enemy airlocks via EVA, and fighting through enemy ship grids to commandeer cargo or data cores.
- **3-Tier Asteroid Mining & Refinery:** Surface Laser Mining (thermal abrasion), Sub-Surface Displacement (timed drill missiles), and Deep-Core Seismic Cracking (scanning fissures, planting timed charges within optimal yield band, fracturing asteroids, and collecting cores via Prospector and Collector Limpets—expendable autonomous utility drones—feeding an onboard physical Refinery).
- **Exploration (FSS / DSS + On-Foot Exobiology):** Full Spectrum System (FSS) scanner signal triangulation, Detailed Surface Scanner (DSS) probe mapping of planetary hotspots, and On-Foot Exobiology genetic sampling across planetary biomes.
- **Trading, Smuggling & Physicalized Outfitting:** Dynamic commodity markets and player credits, smuggling contraband via low-signature / Silent Running approaches through station docking slots before security scans complete, and station concourse outfitting reflected physically inside Engineering.
- **Exit Criteria:** Gate passes when headless economy, refinery, FSS/DSS, exobiology, boarding-state, and mining yield unit tests pass; Stage 6 greybox `.tscn` scenes instantiate with zero script or load errors; and all four Debug HUD fields update across career grids.

## Stage 7: Offline BGS, Multi-Ship Roster, NPC Crew & Polish Pass

- **Offline Background Simulation (Lazy Dirty-Delta):** Deterministic offline BGS across `>= 10` interconnected inhabited core systems (scaling toward ~20,000 core systems via seed-derived baselines and lazy on-query dirty-delta evaluation), ticking faction influence, security levels, and markets across `Boom`, `Bust`, `War`, `Lockdown`, and `Famine`.
- **Multi-Ship Roster & NPC Crewmates:** Multi-ship ownership and Shipyard hull switching, plus hirable NPC crewmates (cockpit co-pilots, turret operators, and onboard interior engineers).
- **Multi-LOD Planetary Terrain & Polish Pass:** Multi-LOD spherical terrain streaming and surface shaders replacing Stage 4b greybox moons, alongside PBR materials, lighting, rigged seat/airlock animations, VFX, and `AudioStreamPlayer3D` spatial audio replacing Stages 1–6 greybox debug overrides across all implemented grids and hulls, plus toggleable Debug HUD support.
- **Exit Criteria:** Gate passes when headless BGS transition, faction influence, and multi-ship roster persistence tests (`JSON` / `ConfigFile` / `ResourceSaver`) pass; full regression run including `tests/test_sanity.gd` exits `0`; and Stage 7 `.tscn` scenes instantiate with zero script or load errors.

## Polish Backlog

Play-test findings on completed stages, tracked separately from feature milestones. Nothing here blocks a gate; each item is fixed only when explicitly scheduled (default: the Stage 7 polish pass). Causes are suspected, not yet confirmed.

| ID | Area | Found | Observation | Suspected cause / where to look | Status |
|---|---|---|---|---|---|
| P-01 | Moon terrain LOD | Stage 4b | LOD changes pop visibly. | Four children swap in at once with no geomorph or cross-fade (`PlanetTerrainView._visit`). | Open |
| P-02 | Moon from orbit | Stage 4b | The planet looks completely smooth from orbit, then terrain pops in up close. | Untextured sphere proxy above 600 km, then coarse chunks whose vertex normals and colors cannot carry sub-cell relief (`CelestialView`, `PlanetTerrainView`). | Open |
| P-03 | Moon terrain variety | Stage 4b | Close-up terrain looks really good, but medium ranges show noticeable repetition. | Four fixed crater scales sharing one profile, with no regional variation in density or type (`PlanetTerrain.height_at`). | Open |

## Post-Stage-7 Backlog

- **Modular Fleet Scale (~40 Hulls):** Spanning Small, Medium, and Large landing pads across multi-role, combat, exploration, freight, and mining classes with configurable Cargo Hold racks and outfitted Engineering module grades.
- **Station Architectural Variants:** Rotating polyhedral, spherical, and Asteroid station interiors alongside recessed outer-ring shipyard hangars.
- **Ship-Launched Fighter Bays & Engineering Workshops:** Internal Fighter Bay deployment with NPC fighter pilots, plus material gathering, blueprint modifications, and specialized weapon modifiers.
- **Hostile Alien Encounters & Additional BGS States:** Alien combat encounters and expanded faction states (`Civil War`, `Election`, `Outbreak`, `Expansion`, `Pirate Attack`).
- **Fleet Carriers & System Colonization:** Player-owned mobile capital hubs with jump capability, shipyard/outfitting services, and commodity markets, plus orbital and surface colony construction expanding inhabited space.
