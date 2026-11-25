# Game Specification: Project Aether — Stages 1–6 (Complete) & Stage 7 (Active)

## Problem Statement

Project Aether aims to deliver a single-player space simulation in Godot 4.7 where the player traverses a rotating station concourse, walkable ship interior, zero-G EVA, planetary surface, and orbital space in continuous first-person perspective without fade-to-black teleports or loading screens between simulation scales. Standard 32-bit `Node3D` worlds fail at astronomical distances and inside rotating or accelerating vehicles, requiring a 64-bit coordinate baseline paired with local physics grid isolation.

## Goals & Non-Goals

- **Active Milestone:** Stage 7 (Offline BGS, Multi-Ship Roster, NPC Crew & Polish Pass). Stages 1–6 are complete and serve as the regression baseline.
- **Goals:** Offline BGS, multi-ship roster, NPC crew, save games, and the PBR / LOD / audio polish pass (Stage 7); four sandbox careers (Combat / Piracy / EVA Boarding, Mining, Exploration, Trading / Outfitting) (Stage 6); 3D Galaxy Map, procedural 50-star Stellar Forge cluster, continuous Hyperspace jumps, and stellar corona Fuel Scooping (Stage 5), built on the single-player offline vertical slice across Stages 1–4b; continuous first-person traversal across a rotating ring station (`StationGrid`), greybox shuttle (`ShuttleGrid`), zero-G EVA, `0.3g` moon (`PlanetGrid`), and deployable SRV (`SRVGrid`); 64-bit star-system positioning (`Vector3d`) narrowed to floating-origin `Vector3`; deterministic headless `RefCounted` simulation cores in `src/core/`; greybox-first milestone gates (`AGENTS.md`).
- **Non-Goals:** Networked multiplayer, MMO persistence, or client-server replication (all crew/multicrew concepts are NPC-only); third-person combat aiming; custom C++ or double-precision Godot engine forks prior to measured profiling bottlenecks; atmospheric aerodynamic lift or drag modeling; Post-Stage-7 milestones and endgame systems (tracked in [ROADMAP.md](ROADMAP.md)).

## Proposed Architecture

Follows the workspace invariants in `AGENTS.md` (first-person default perspective, 64-bit `src/core/math/` math, nested local physics grids, Stages 1–6 greybox geometry and materials, Swarm Role Split, and Debug HUD overlay).

- **Implemented Repository Baseline:** Stages 1–6 are implemented on `project.godot` (Godot 4.7 `Forward Plus`, `config_version=5`, `3d/default_gravity=0.0`, `Jolt`) with main scene `scenes/stage6_careers.tscn`, headless simulation in `src/core/`, Godot integration in `src/physics/`, `src/entities/`, and `src/ui/`, and the headless test harness (`tests/run_tests.gd`, `tests/verify_scene.gd`).
- **Target Precision & Physics Backend:** Standard Godot builds MUST operate in 32-bit `Vector3` for `Node3D` transforms using `Jolt` as the single 3D physics backend (configured in `project.godot` starting Stage 1). All star-system and orbital positions MUST use 64-bit `float` precision via `Vector3d` and grid-relative conversions prior to narrowing into local 32-bit `Vector3`.
- **Headless Simulation Separation (`src/core/`):** Pure simulation math, Keplerian orbital rails, 6-DoF flight control laws, scalar power/thermal loops, and localized module repair state machines MUST reside in `src/core/` as `RefCounted` scripts with zero `SceneTree` dependencies, publishing immutable state snapshots to scene controllers.
- **Godot Integration & Greybox Mandate (`src/physics/`, `src/entities/`, `src/ui/`, `scenes/`):** Stages 1 through 6 MUST use primitive `CSGBox3D`, `CSGCylinder3D`, and `MeshInstance3D` geometry with color-coded `StandardMaterial3D` debug materials (`Orange` = Zero-G, `Blue` = Gravity-Active Surfaces (Centrifugal, Planetary, or Linear Thrust), `Green` = Interactive). `CSG` collision shapes are restricted to static greybox geometry; dynamic rigid bodies (shuttle, SRV) MUST use primitive `CollisionShape3D` compounds (`BoxShape3D`, `CylinderShape3D`, `SphereShape3D`, `ConvexPolygonShape3D`).
- **Debug HUD Contract (`CanvasLayer`):** Every playable stage MUST render a persistent `CanvasLayer` telemetry overlay displaying Current Physics Grid ID (`StationGrid`, `ShuttleGrid`, `PlanetGrid`, `SRVGrid`, or `SystemFrame`), Local Gravity Vector (`g`), Local Velocity (`m/s` in Normal Space; `m/s` alongside `km/s` or `c` in Supercruise), and Ship Heat (`%`, displaying `N/A` or `0.0%` when unboarded or prior to Stage 3).
- **Test & Verification Harness (`tests/`):** Unit tests MUST reside under `res://tests/**/test_*.gd`, extend `AetherTestCase` via cold-cache paths (`extends "res://tests/test_case.gd"` and `preload(...)` as in `tests/test_sanity.gd`), execute at least one assertion per `test_*` method without triggering `push_error()`, and pass via `godot --headless --path . -s res://tests/run_tests.gd` (with optional `-- --filter=<substring>` and regression runs including `tests/test_sanity.gd`). Because `tests/run_tests.gd` runs inside `SceneTree._init()` without instantiating `.tscn` files, every stage verification MUST also run a headless scene-instantiation check (`tests/verify_scene.gd`) confirming the target `.tscn` instantiates and steps with zero script errors.

## Perspective, Vanity Camera Suite & Diegetic UI

- **First-Person Default Perspective:** The player operates in continuous first-person perspective by default across cockpit flight, walkable/floatable ship interiors, zero-G EVA, station concourses, and SRV driving (external views are limited to the toggleable Vanity Camera Suite). Transitions between cockpit/SRV seat, interior deck, airlock, and tram use continuous camera/transform handoff interpolation in greybox Stages 1–5 with zero fade-to-black teleports.
- **Vehicle Vanity Camera Suite:** A shared, parameterized external Vehicle Vanity Camera controller mounted to any Ship or SRV anchor provides preset hull-mounted camera angles (wingtip, dorsal spine, landing gear, thruster exhaust, SRV wheel-well) and a bounded free-flying camera drone for inspection and screenshots.
- **Combat Lockout Invariant:** While the Vanity Camera Suite is active, the `CombatLockout` interface state disables combat reticles, targeting locks, and firing triggers, preventing aimed combat and weapon firing while in external view (verified in Stage 2 via a testable lockout stub per `AGENTS.md`).
- **Diegetic Cockpit MFDs & Helmet Visor HUD:**
  - **Cockpit & SRV MFDs:** Core flight and thermal telemetry (`velocity`, `gravity`, `heat`, `pips`) renders onto physical 3D `Label3D` / panel Multi-Function Displays inside the cockpit and SRV.
  - **On-Foot & EVA Helmet Visor:** Mag-boot latch status, EVA thruster state, local gravity readout, and tool telemetry project onto the helmet visor.

## 64-Bit Star System Coordinates & Greybox Planetary Surface

- **Unified Coordinate Hierarchy:**
  - **System Frame (`Vector3d`):** Star-centered heliocentric coordinates in meters (`m`) using pure GDScript `Vector3d` (`RefCounted`, no premature `i64` or native extensions), preserving `~0.03 mm` precision at `1 AU` (`1.496e11 m`) and `~2 mm` precision across outer planetary orbits (`10^13 m`). Callers MUST guard small denominators (`|s| <= 1e-5`) against `Vector3d.div_scalar()`'s `is_zero_approx()` error trap and use `to_local_vector3(origin)` or scale-appropriate tolerances rather than default `1e-9` `is_equal_approx()` at distances `>= 1e7 m`.
  - **Active Local Physics Grid (`StationGrid`, `ShuttleGrid`, `PlanetGrid`, `SRVGrid`):** Stationary 32-bit local simulation frame anchored to the player's currently occupied vehicle, station, or planetary surface, narrowed from `System Frame` via `Vector3d.to_local_vector3(origin)`.
  - **Floating-Origin Render Frame (`Vector3`):** Single active 32-bit Godot rendering `World3D` centered near the player whenever offset exceeds the re-center threshold, mitigating 32-bit vertex jitter and precision-induced collision errors. Re-centering executes atomically prior to the physics step, invoking `reset_physics_interpolation()` on shifted nodes while preserving relative velocities and active contact states.
- **Keplerian Orbital Rails & Greybox Moon Surface:** Analytic Keplerian orbital rails govern the reference star, station, and `0.3g` moon; Stage 4b validates `0.3g` orbital descent, landing, and SRV traversal on a greybox `MeshInstance3D` sphere with deterministic CPU collision meshes.

## Nested Local Physics Grids & Gravity Model

- **Physics Grid Hierarchy (`Player -> ShuttleGrid -> StationGrid -> SystemFrame`):**
  - **Single-`World3D` Active-Grid Isolation:** The simulation maintains one rendering `World3D` and runs the player's currently occupied ship interior, SRV bay, rotating station, or planetary surface as a stationary local 32-bit physics space with local `Basis`/`Quaternion` orientations, transforming exterior and distant bodies into render poses via `Vector3d.to_local_vector3(origin)`.
  - **Cross-Boundary Momentum Handoff:** Entities entering or exiting airlocks, hangars, or landing pads transform position and relative velocity across grid boundaries (grid-to-local and local-to-grid transforms, `v_world = v_local + omega × r`) while preserving linear and angular momentum.
- **Gravity Sources (Physical Acceleration Only):**
  - **Zero-G (`0.0g`):** Free-floating 6-DoF movement powered by EVA suit cold-gas thrusters (6-DoF translational and roll EVA input actions). Toggleable **Mag-Boots** magnetically latch the player onto ferrous deck plates when within surface contact range.
  - **Centrifugal Spin-Gravity (`a = ω² r`):** Rotating station geometry generates radial outward apparent gravity proportional to angular velocity squared and radial distance from the spin axis (`0.0g` at the central docking hub ramping linearly with radius along spokes to `1.0g` in the outer habitation ring; station radius sized `>= 500 m` or equivalent playable `ω` bound so Coriolis distortion remains navigable). Moving bodies inside the rotating station grid experience velocity-dependent Coriolis acceleration (`a_c = -2ω × v_rel`) and spinward/anti-spinward trajectory deflection when jumping or floating off decks.
  - **Planetary Surface & Linear-Thrust Apparent Gravity:** Planetary gravitational acceleration (`g = GM/r²`) generates interior apparent weight when a ship is landed or hovering under sustained thrust (orbital free-fall produces `0.0g` interior weight), while linear thruster acceleration produces inertial apparent gravity inside ship interiors.

## 6-DoF Newtonian Flight Model & 2-Tier Vertical-Slice Propulsion

- **6-DoF Newtonian Flight:** Independent translational thrusters (fore/aft, port/starboard, vertical heave) and rotational RCS (pitch, yaw, roll) governed by shuttle mass, thruster placement, and rotational inertia tensor.
  - **Flight Assist ON (FA ON):** Fly-by-wire counter-thrust stabilizes rotation, damps drift vector toward cockpit heading up to thruster envelope limits, and provides **Rotational Correction** spin-matching when docking inside the rotating station bay.
  - **Flight Assist OFF (FA OFF):** Newtonian inertia; the shuttle maintains velocity and angular momentum indefinitely until counter-thrust is applied, enabling decoupled strafing, retrograde flight maneuvers, and zero-fuel coasting.
- **2-Tier Vertical-Slice Propulsion:**
  - **Normal Space (`m/s`):** Local-instance docking, station departure, EVA staging, canyon skimming, and planetary descent/landing.
  - **Supercruise (`c` multiples):** Frame-Shift Drive (FSD) compression within the reference star system (`0.1c` to `>2000c`), governed by **gravity-well braking** (proximity to the star and moon limits max cruise velocity and deceleration curve). Supercruise executes as 64-bit `Vector3d` analytical kinematics in `src/core/` outside the 32-bit GodotPhysics stepper (rendering distant bodies via scaled projections inside the main camera frustum); approaching an orbiting station or moon transitions through an Orbital Sphere-of-Influence (SOI) co-moving velocity match before safe-drop into Normal Space. FSD spatial compression decouples the ship interior from coordinate-speed acceleration, maintaining `0.0g` inside the hull during Supercruise.

## Greybox Shuttle Architecture, Thermal Loop & Module Repair

### Canonical Shuttle Layout

- **Fixed Vertical-Slice Hull Shell:** A single greybox shuttle hull defines a stable interior footprint from Stage 1 onward so Stages 2–4b populate rooms without rebuilding earlier grid geometry:
  - **Cockpit:** Pilot seat with live `Label3D` MFD flight/thermal readouts and canopy glass.
  - **Engineering Bay:** Walkable reactor core, radiator manifolds, FSD housing, and power routing conduits.
  - **Cargo Hold:** Interior bay space separating Cockpit and Engineering.
  - **Airlock:** EVA staging chamber connecting the shuttle interior to external space and station pads.
  - **SRV Bay:** Reserved lower vehicle bay activated in Stage 4b for deploying and recovering the first-person SRV.

### Power & Thermal Systems

- **Scalar Power Distributor (`SYS` / `ENG` / `WEP`):** 8-pip capacitor allocation governing three scalar power pools (`SYS` systems/avionics reserve, `ENG` thruster boost/top speed, and `WEP` auxiliary/tool recharge and cooling).
- **Thermal Loop & Silent Running:**
  - Every active module outputs thermal power (`W`) into the hull thermal sink; open radiator vents radiate heat into space.
  - **Silent Running** closes radiator vents, attenuating external IR emission while trapping heat inside the ship until vents reopen or thermal warnings trigger.

### Localized Module Damage & Repair

- **Debug & Thermal-Overload Module Faults:** Sustained thermal overload or debug-triggered hull damage degrades Engineering reactor/module integrity and raises hull heat.
- **Arc Welder Multi-Tool:** Players leave the cockpit seat (while the flight computer maintains `FA ON` attitude hold), traverse the interior in zero-G or under linear acceleration, and weld damaged Engineering module casings back to operational health.

## Rotating Station Interior (Vertical Slice)

- **Zero-Teleport Continuous Traversal (`StationGrid`):** A single rotating ring station exists as a continuous metric-scale navigable space:
  - **Central Zero-G Docking Hub:** Ships land on central spin-axis docking pads (`0.0g`), secured by mechanical landing-pad clamps and magnetic landing-gear locks.
  - **Airlock & Zero-G Transfer Bay:** Players step out of their shuttle hatch onto the `0.0g` pad (engaging EVA thrusters or Mag-Boots onto ferrous pad walkways and airlock collars) and float across central zero-G transfer corridors.
  - **Spoke Mag-Lev Tram:** Radial transit cars ride the station spoke as a kinematic `AnimatableBody3D` inside `StationGrid` from the `0.0g` hub outward to the `1.0g` outer ring, ramping centrifugal gravity linearly with radius along the ride.
  - **Outer Ring Concourse:** Walkable `1.0g` concourse featuring radially inward observation galleries oriented toward the central docking volume and transit terminals.

## Alternatives Considered

- **Coordinate Precision (`Vector3d` + `Vector3` Origin Shifting vs. Custom `precision=double` Godot Build):** Selected standard Godot 4.7 builds with GDScript `Vector3d` (`to_local_vector3`) because custom double-precision engine builds require maintaining custom export templates/editor binaries and double GPU/physics bandwidth inside meter-scale interiors.
- **Nested Grid Physics (Single `World3D` Active-Grid Simulation vs. Multi-World Cross-Space Proxy Mirroring):** Selected maintaining a single rendering `World3D` and simulating only the player's currently occupied local physics grid in stationary coordinates (driving exterior and distant visuals via `Vector3d` transforms) because parallel `PhysicsServer3D` worlds with cross-space raycast bridges add high synchronization complexity before Stage 1 exists.
- **Orbital Motion (Analytic Keplerian Rails vs. N-Body Numerical Integration):** Selected Keplerian rails for the star, station, and moon to guarantee deterministic, drift-free orbits without multi-body solver instability.
- **Stage 4b Planetary Surface (Greybox `MeshInstance3D` Moon vs. Stage 4 GPU/Threaded LOD Terrain):** Selected a greybox `MeshInstance3D` moon with deterministic CPU collision to satisfy the `AGENTS.md` Greybox Mandate and avoid building a streaming LOD terrain engine before Stage 4 flight and SRV physics work.

## Risks & Mitigations

- **64-Bit Coordinate Rounding at Outer Orbits:** At `10^13 m`, IEEE-754 `f64` precision is `~1.95 mm` (`1 ULP`). Mitigate by subtracting planet/station/shuttle origins in 64-bit `Vector3d` before projecting local offsets to 32-bit `Vector3`.
- **Floating-Origin & Grid-Transition Desync:** Shifting `Node3D` origins or crossing rotating station boundaries risks physics interpolation spikes and velocity discontinuities. Mitigate with atomic pre-physics-step origin re-centering (`reset_physics_interpolation()`) and explicit `v_world = v_local + omega × r` velocity handoffs.
- **Supercruise Velocity Scale (`0.1c` to `>2000c`):** Frame displacements up to `~10^10 m` per 60 Hz tick tunnel past 32-bit colliders. Mitigate by executing Supercruise as 64-bit analytical kinematics outside 32-bit GodotPhysics with Orbital SOI velocity matching on drop.
- **Shuttle Geometry Churn Across Stages 1–4b:** Adding Cockpit, Engineering, Cargo, Airlock, and SRV Bay incrementally risks breaking earlier scenes. Mitigate via the fixed canonical shuttle footprint established in Stage 1.

## Future Roadmap (Deferred Past Stage 7)

All milestones and mechanics past Stage 7 are intentionally excluded from this specification and tracked in [ROADMAP.md](ROADMAP.md): `SCO` overdrive, coupled interior O2/fire thermodynamics and directional hull-breach vacuum suction, visor breach visual shaders, depressurization audio cues, expanded scanner/holo/comms MFDs, modular fleet expansion, Engineering workshops, hostile alien encounters, station variants, Fleet Carriers, and planetary colonization.

## Minimum Playable Milestone Gates (Stages 1–7)

### Pre-Stage Implementation & Verification Contract

In strict compliance with `AGENTS.md` Gate Discipline (implementing one stage at a time), BEFORE writing code for Stage `N`, author a dedicated Zero-Decision stage plan at `docs/plans/stage_<N>_plan.md` (for the active gate, `docs/plans/stage_7_plan.md`) specifying:

- **Target Scope & File Boundary:** Explicit `Create`, `Modify`, and `Delete` repository-relative file manifests partitioned by `AGENTS.md` Swarm Role Split (`src/core/` + `tests/` vs. `src/physics/` + `scenes/` + `src/ui/` + `project.godot`).
- **`project.godot` Wiring:** `application/run/main_scene`, `Jolt` physics engine binding (starting Stage 1), `[layer_names]` collision bitmasks isolating nested grids, `[input]` action definitions, and explicit gravity/Coriolis body integration leveraging `3d/default_gravity=0.0` (since `Area3D` alone cannot express velocity-dependent Coriolis acceleration).
- **Pre-Determined Mechanics & APIs:** Exact stage dimensions, physics equations, state machines, tuning constants, and typed `class_name` interfaces/signals between `src/core/` and scene nodes.
- **Executable Test & Scene Plan:** Enumerated `tests/test_*.gd` cases extending `AetherTestCase` via cold-cache `preload(...)` patterns plus CLI execution of both `godot --headless --path . -s res://tests/run_tests.gd` and headless `.tscn` instantiation (`tests/verify_scene.gd`).

### Stage 1: Nested Physics Grids & Gravity Transitions

- **Deliverable:** Greybox rotating ring station (`StationGrid`: `1.0g` outer ring, kinematic radial spoke Mag-Lev tram, `0.0g` central docking hub) and a parked greybox shuttle (`ShuttleGrid`) constructed with the canonical vertical-slice interior footprint.
- **Gameplay Gate:** Player starts on foot in the `1.0g` ring concourse, rides the spoke tram into the `0.0g` hub (observing continuous centrifugal gravity drop `a = ω² r` and Coriolis deflection) without fade-to-black teleports, floats out into the zero-G bay with EVA thrusters, toggles mag-boots onto ferrous deck plates, and enters the parked shuttle's independent physics grid.
- **Exit Criteria:** Gate passes when headless `src/core/` centrifugal/grid math tests pass via `godot --headless --path . -s res://tests/run_tests.gd`; the Stage 1 `.tscn` instantiates in headless CLI verification (`tests/verify_scene.gd`) with zero script or load errors; and the Debug HUD reports live Grid ID transitions (`StationGrid -> ShuttleGrid`), `Local Gravity Vector` (`1.0g -> 0.0g`), `Local Velocity (m/s)`, and `Ship Heat` (`N/A` or `0.0%`).

### Stage 2: 6-DoF Newtonian Flight & Docking

- **Deliverable:** Seated cockpit controller inside the shuttle, 6-DoF Newtonian thruster physics with `FA ON` (including `Rotational Correction`) / `FA OFF` toggle, core diegetic `Label3D` MFD flight readouts, and the shared Vehicle Vanity Camera suite paired with a testable `CombatLockout` interface stub.
- **Gameplay Gate:** Player walks into the cockpit, sits via continuous transform interpolation, powers thrusters, undocks from the `0.0g` central bay inside the rotating station, flies manually outside the rotating station frame, toggles `FA OFF` for decoupled flight, inspects the ship via the Vanity Camera (confirming `CombatLockout` engages), and re-docks inside the rotating station bay.
- **Exit Criteria:** Gate passes when headless flight, `FA`, rotational handoff, and `CombatLockout` unit tests pass (`godot --headless --path . -s res://tests/run_tests.gd`); the Stage 2 `.tscn` instantiates with zero script or load errors; docking/undocking grid handoff preserves relative momentum within `<= 1e-3 m/s` tolerance; and all four Debug HUD fields update without errors.

### Stage 3: Ship Systems, Thermal Loop & Localized Module Repair

- **Deliverable:** Scalar Power Distributor (`SYS`/`ENG`/`WEP`), Thermal Loop + radiator vents + Silent Running, physicalized shuttle interior bays (Cockpit, Engineering, Cargo, Airlock), localized module fault triggers (debug or thermal overload), and the Arc Welder repair multi-tool.
- **Gameplay Gate:** Player toggles Silent Running to trap heat until thermal warnings trigger, receives debug-triggered or thermal-overload Engineering module damage, leaves the cockpit seat while in flight (flight computer maintains `FA ON` attitude hold), traverses to Engineering, repairs the damaged reactor/module with the arc welder, and vents/cools the ship.
- **Exit Criteria:** Gate passes when headless power-pip, thermal equilibrium, and module damage/repair state-machine unit tests pass (`godot --headless --path . -s res://tests/run_tests.gd`); the Stage 3 `.tscn` instantiates with zero script or load errors; and all four Debug HUD fields (including live `Ship Heat (%)`) update without errors.

### Stage 4a: 64-Bit Star System & Supercruise

- **Deliverable:** Reference 64-bit `Vector3d` star system (`SystemFrame`: primary star, Stage 1 station, and orbiting `0.3g` moon on Keplerian rails), atomic floating-origin re-centering, and 64-bit Supercruise propulsion with gravity-well braking and Orbital SOI co-moving drop.
- **Gameplay Gate:** Player undocks from the station, enters Supercruise, accelerates along interplanetary distances while observing gravity-well braking, approaches the orbiting `0.3g` moon via Orbital SOI velocity matching, and drops safely into Normal Space near the moon.
- **Exit Criteria:** Gate passes when headless 64-bit coordinate re-centering, Keplerian rail, and Supercruise gravity-well curve tests pass (`godot --headless --path . -s res://tests/run_tests.gd`); local `Vector3` transform deviation remains `<= 1e-3 m` at `1 AU` (`1.496e11 m`) from system origin; the Stage 4a `.tscn` instantiates with zero script or load errors; and all four Debug HUD fields update (showing `m/s` alongside `km/s` or `c` in Supercruise).

### Stage 4b: Greybox Moon Landing & First-Person SRV

- **Deliverable:** Greybox `0.3g` `MeshInstance3D` moon with deterministic CPU collision inside `PlanetGrid`, shuttle landing gear touchdown, activated shuttle SRV bay, and deployable first-person SRV (`SRVGrid`) sharing the Vehicle Vanity Camera.
- **Gameplay Gate:** Player descends from orbital Normal Space onto the `0.3g` greybox moon surface without loading screens, lands, walks from the cockpit to the shuttle's SRV bay, deploys the SRV in first-person, and drives across terrain with `0.3g` suspension physics and the Vehicle Vanity Camera.
- **Exit Criteria:** Gate passes when headless planetary gravity/surface-frame tests and SRV suspension/deployment state tests pass (`godot --headless --path . -s res://tests/run_tests.gd`); local `Vector3` transform deviation on the moon surface `1 AU` from system origin remains `<= 1e-3 m`; the Stage 4b `.tscn` instantiates with zero script or load errors; and all four Debug HUD fields update across `PlanetGrid` and `SRVGrid`.

### Stage 5: Galaxy Map, Hyperspace & Procedural Stellar Forge

- **Plan Requirement:** Author the Zero-Decision plan at `docs/plans/stage_5_plan.md` per the Pre-Stage Implementation & Verification Contract BEFORE writing any Stage 5 code.
- **Deliverable:** 3D Galaxy Map, procedural Stellar Forge generator producing a 50-star cluster with varied spectral classes (covering `O, B, A, F, G, K, M`, white dwarfs, neutron stars, and black holes) and orbital layouts, Galactic Boxel Frame (hierarchical spatial octree addressing real-scale ~400B star systems in `ly` without floating-point precision loss), Hyperspace jump sequence, and stellar corona Fuel Scooping.
- **Gameplay Gate (Play-Test):** Player opens the 3D Galaxy Map, plots a route across the 50-star procedural cluster, charges FSD, executes a continuous Hyperspace jump arriving in Supercruise at the target star's exclusion margin (thermal/gravity safety radius) without loading screens, skims the corona to Fuel Scoop while balancing thermal buildup, and continues multi-hop exploration.
- **Exit Criteria:** Gate passes when the Gameplay Gate is confirmed by play-test; headless Stellar Forge determinism tests (identical seed yields identical 50-star cluster properties), fuel-consumption/jump-range tests, and Fuel Scooping thermal-equilibrium unit tests pass (`godot --headless --path . -s res://tests/run_tests.gd`); the Stage 5 `.tscn` instantiates with zero script or load errors; all four Debug HUD fields update without errors; and every Stage 1–4b headless unit test and `tests/verify_scene.gd` phase still passes as regression.

### Stage 6: Core Sandbox Careers

- **Plan Requirement:** Author the Zero-Decision plan at `docs/plans/stage_6_plan.md`, split into one sub-plan per career vertical, BEFORE writing any Stage 6 code.
- **Deliverable:**
  - **Combat, Piracy & Zero-G EVA Ship Boarding:** AI pirate ships, shields / hull / subsystem damage, bounties, cargo-hatch breaking, and boarding a disabled ship by EVA: cutting its airlock, fighting through its own physics grid (`BoardingGrid`), and physically carrying out cargo and a data core.
  - **3-Tier Asteroid Mining & Refinery:** Surface Laser Mining, Sub-Surface Displacement, and Deep-Core Seismic Cracking, with Prospector and Collector Limpets feeding an onboard Refinery.
  - **Exploration:** FSS signal resolution, DSS probe mapping revealing biological hotspots, and On-Foot Exobiology sampling.
  - **Trading, Smuggling & Physicalized Outfitting:** Credits, commodity markets, contraband security scans evadable by Silent Running, and concourse outfitting reflected physically inside Engineering.
- **Gameplay Gate:** One complete loop of each career: mine → limpet → refine → sell; disable → EVA → cut → board → extract; FSS → DSS → land → sample → sell data; trade and buy / sell modules at the ring concourse.
- **Exit Criteria:** Gate passes when headless economy, refinery, FSS/DSS, exobiology, boarding-state, and mining-yield unit tests pass; `tests/verify_scene.gd` simulates each complete career loop on the Stage 6 scene; the Stage 6 `.tscn` instantiates with zero script or load errors; all four Debug HUD fields update across career grids; and every Stage 1–5 check still passes as regression.

### Stage 7: Offline BGS, Multi-Ship Roster, NPC Crew & Polish Pass (Active)

- **Plan Requirement:** Author the Zero-Decision plan at `docs/plans/stage_7_plan.md` BEFORE writing any Stage 7 code.
- **Deliverable:**
  - **Offline Background Simulation (Lazy Dirty-Delta):** deterministic offline BGS across `>= 10` inhabited core systems (scaling toward ~20,000 through seed-derived baselines evaluated only on query), ticking faction influence, security, and markets across `Boom`, `Bust`, `War`, `Lockdown`, and `Famine`.
  - **Multi-Ship Roster & NPC Crewmates:** Small / Medium / Large hull ownership and Shipyard switching with distinct walkable interiors, plus hirable NPC co-pilots, turret operators, and interior engineers.
  - **Multi-LOD Terrain & Polish Pass:** Polish Backlog `P-01`–`P-03`, surface shaders, PBR materials, lighting, VFX, and `AudioStreamPlayer3D` spatial audio replacing the greybox debug overrides, plus toggleable Debug HUD support and persistent saves.
- **Exit Criteria:** Gate passes when headless BGS transition, faction influence, and multi-ship roster persistence tests pass; `tests/verify_scene.gd` simulates BGS transitions (`Boom` / `War` / `Lockdown`) updating commodity prices, switching among Small / Medium / Large hulls with distinct walkable interiors, and hiring an NPC crewmate; the full regression (including `tests/test_sanity.gd`) exits `0`; and the Stage 7 `.tscn` instantiates with zero script or load errors.
