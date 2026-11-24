# Goldfish Review Report — Stage 9: Implementation Readiness Test

**Target:** `/home/jimbo/Documents/Antigravity/Epic Deady/SPEC.md` (`DetailedRange: Lines 108..143`)  
**Standards:** `implementation-readiness-standard.md` (for `egm-implementation-readiness`, `egm-codebase-details`); Persona Copy-Editing Rubric (for `egm-style`)  
**GoldfishContext:** `/home/jimbo/Documents/Antigravity/Epic Deady/AGENTS.md`, `/home/jimbo/Documents/Antigravity/Epic Deady/project.godot`

## Reviewer Status

| Reviewer | Status |
| --- | --- |
| `egm-implementation-readiness` | completed |
| `egm-codebase-details` | completed |
| `egm-style` | completed |

## Prioritized Findings (Blockers -> Major -> Nits)

### [S9-impl-readiness-1] Missing Target Scope and File Boundary Manifest Across Stages 1–7 - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` (`Lines 108–143`, All Stages 1–7)
* **Discrepancy Description:** None of the seven stages in Section 9 list repository-relative file paths to create, modify, or delete. Under `implementation-readiness-standard.md`, a Phase 5 write allowlist cannot be derived from `Lines 108–143`, and `project.godot` defines no `application/run/main_scene`.
* **Rationale & Recommendation:** Add an explicit `Files to Create / Modify / Delete` manifest per stage covering paths under `src/core/`, `src/physics/`, `src/entities/`, `src/ui/`, `scenes/`, `tests/`, and `project.godot`.

### [S9-codebase-details-1] Unclassified and Omitted Repository-Relative File Boundaries Against Empty Scaffold - Severity: Blocker
* **Reviewer Lens:** `egm-codebase-details`
* **Affected Scope:** `SPEC.md` (`Lines 108–143`) vs. `project.godot`, `src/`, `scenes/`, `tests/`
* **Discrepancy Description:** Direct repository inspection confirms only `project.godot`, `src/core/math/vector3d.gd`, `tests/run_tests.gd`, `tests/test_case.gd`, and `tests/test_sanity.gd` exist, while `scenes/`, `src/entities/`, `src/physics/`, and `src/ui/` hold only `.gitkeep` (`.godot/global_script_class_cache.cfg` registers only `AetherTestCase` and `Vector3d`). Section 9 specifies no `Create`/`Modify`/`Delete` file boundaries per stage, preventing enforcement of `implementation-readiness-standard.md` (`Lines 29–33`) and `AGENTS.md` Gate Discipline and Swarm Role Split (`Lines 10–12`).
* **Rationale & Recommendation:** Enumerate every file per stage labeled `Create`, `Modify`, or `Delete`, separated into `src/core/` (worker 1) and `src/physics/` + `scenes/` + `src/ui/` (worker 2).

### [S9-impl-readiness-2] Missing Godot InputMap Actions, Collision Layers, and Runtime Config - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` (`Lines 108–143`), `project.godot` (`Lines 1–25`)
* **Discrepancy Description:** `project.godot` defines no `[input]` actions, `[layer_names]` collision bit assignments, `[autoload]` singletons, or `run/main_scene`. Stages 1–7 reference EVA 6-DoF movement, mag-boots, tram control, seating, 6-DoF flight, `FA ON`/`FA OFF`, Vanity Cam toggle/drone, power pips, Silent Running, arc welder, Supercruise/SCO, SRV deploy/drive, Galaxy Map, FSS/DSS, and mining tools without specifying action names, bindings, mouse capture states, or 3D physics collision layer/mask bits to isolate nested grids.
* **Rationale & Recommendation:** Define canonical `[input]` action names/bindings, mouse-capture rules, and a 32-bit physics layer/mask allocation table for `project.godot` per stage.

### [S9-codebase-details-2] Undocumented `project.godot` Integration Gaps (`default_gravity=0.0`, Main Scene, InputMap, Physics Backend) - Severity: Blocker
* **Reviewer Lens:** `egm-codebase-details`
* **Affected Scope:** `SPEC.md` (`Lines 5, 110–128`) vs. `project.godot` (`Lines 11–25`)
* **Discrepancy Description:** Four `project.godot` configuration facts lack wiring instructions in Section 9:
  1. `project.godot` sets `3d/default_gravity=0.0` and `3d/default_gravity_vector=Vector3(0, 0, 0)` (`Lines 20–21`), so Stage 1 (`1.0g` ring, spoke gradient, Coriolis) and Stage 4 (`0.3g` moon) cannot rely on engine default gravity; Section 9 omits whether custom body integration, `PhysicsDirectBodyState3D`, or `Area3D` overrides drive gravity (noting `Area3D` alone cannot express velocity-dependent Coriolis `-2 * omega x v_rel` or continuous radial `a = omega^2 * r` inside one volume).
  2. `application/run/main_scene` is absent (`Lines 11–15`), and `project.godot` is never marked `Modify` per stage.
  3. `[input]` defines zero actions for any gameplay loop.
  4. `physics/3d/physics_engine` is unset in `project.godot` while `SPEC.md` `Line 5` leaves `Jolt/GodotPhysics` open, and no `[layer_names]` isolate nested grids.
* **Rationale & Recommendation:** Explicitly specify `project.godot` updates (`run/main_scene`, physics backend, `[layer_names]`, `[input]`) and the exact Godot force/gravity integration hooks.

### [S9-impl-readiness-3] Missing `class_name` Types, Data Schemas, and Headless/Scene APIs - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` (`Lines 108–143`), `AGENTS.md` (`Lines 11–12`)
* **Discrepancy Description:** `AGENTS.md` splits swarm work between `src/core/` (`RefCounted`) and `src/physics/` + `scenes/` (`Node3D`), yet Section 9 defines zero `class_name` names, struct fields, SI units, method signatures, or signals connecting `src/core/` modules to scene nodes.
* **Rationale & Recommendation:** Pre-determine typed `class_name` schemas, property units, method signatures, and signals between headless `src/core/` classes and scene-tree controllers for each stage.

### [S9-codebase-details-3] Missing Frame-Conversion/Rotation APIs and `Vector3d` Precision Traps - Severity: Blocker
* **Reviewer Lens:** `egm-codebase-details`
* **Affected Scope:** `SPEC.md` (`Lines 5, 37, 113, 118, 128`) vs. `src/core/math/vector3d.gd` (`Lines 1–143`)
* **Discrepancy Description:**
  1. `vector3d.gd` implements only 3D vector arithmetic and `to_local_vector3(origin: Vector3d)` (`Lines 138–139`), with no `local_to_grid`/`grid_to_local` functions and no 64-bit orientation/transform primitives (`Quaterniond`/`Basis3d`/`Transform3d`), leaving Stage 1/2/4 rotating and orbital frame math undefined relative to 32-bit `Basis`/`Transform3D`.
  2. `vector3d.gd` `div_scalar(s)` (`Lines 51–55`) uses `is_zero_approx(s)` (`CMP_EPSILON = 1e-5`) and emits `push_error("Vector3d.div_scalar: division by zero")` returning `Vector3d.zero()`. Because `tests/run_tests.gd`'s `_ErrorCaptureLogger` fails any test triggering `push_error()`, dividing by legitimate small physics rates (`|s| <= 1e-5`) silently returns zero and fails headless tests.
  3. `vector3d.gd` `is_equal_approx` (`Lines 124–129`) defaults to absolute `epsilon = 1e-9`, which is finer than IEEE-754 64-bit ULP at astronomical distances (`1 AU = 1.496e11 m` has ULP `~1.5e-5 m`).
* **Rationale & Recommendation:** Define the frame-conversion API (`local_to_grid`/`grid_to_local`) and orientation strategy, account for `div_scalar` small-scalar limits, and require `to_local_vector3` or scale-appropriate tolerances in `src/core/` and tests.

### [S9-impl-readiness-4] Non-Actionable Test Plans and Missing Scene-Load Verification Script - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` (`Lines 113, 118, 123, 128, 133, 138, 143`), `tests/run_tests.gd` (`Lines 86–91`)
* **Discrepancy Description:** Verification lines summarize test areas without naming `tests/test_*.gd` paths, `test_*` methods, input vectors, expected results, numerical tolerances, or edge cases. Additionally, `tests/run_tests.gd` enforces `test_*` methods extending `AetherTestCase` and fails tests with 0 assertions (`Lines 86–91`), while no CLI script or command is defined to verify `"scene loads with zero errors"`.
* **Rationale & Recommendation:** List exact `tests/test_*.gd` files, happy-path and edge-case `test_*` assertions with tolerances, and the exact CLI invocation and scene path for automated scene-load verification.

### [S9-codebase-details-4] Unimplemented Scene-Load Verification, CLI Flag Drift, and `tests/run_tests.gd` Constraints - Severity: Blocker
* **Reviewer Lens:** `egm-codebase-details`
* **Affected Scope:** `SPEC.md` (`Lines 6, 113, 143`), `AGENTS.md` (`Line 12`) vs. `tests/run_tests.gd` (`Lines 1–165`), `tests/test_case.gd` (`Lines 1–113`), `tests/test_sanity.gd` (`Lines 1–59`)
* **Discrepancy Description:**
  1. `tests/run_tests.gd` (`Lines 31–111`) runs inside `SceneTree._init()`, loads only `res://tests/**/test_*.gd` extending `AetherTestCase`, and exits via `quit(exit_code)` without loading `.tscn` scenes or running `_ready()`/`_physics_process()`. Because `project.godot` also omits `run/main_scene`, Stage 1's `"scene loads with zero errors"` (`Line 113`) and `AGENTS.md` `@verifier` scene checks have no executable mechanism.
  2. `SPEC.md` `Line 6` omits `--path .` documented in `tests/run_tests.gd` `Line 5` (`godot --headless --path . -s res://tests/run_tests.gd`), and Stage 7 omits the `-- --filter=<substring>` flag (`Lines 6, 35, 114–121`).
  3. Section 9 omits mandatory constraints enforced by `run_tests.gd`/`test_case.gd`: `test_*.gd` naming under `res://tests/`, zero-assertion failure (`Lines 86–91`), `total == 0` failure (`Lines 105–108`), `_ErrorCaptureLogger` failing on `push_error` (`Lines 12–28`) with no expected-error helper in `test_case.gd` (so negative tests like `Vector3d.div_scalar(0.0)` fail), `reset_failures()` running after `before_each()` (`Lines 73–75`), and missing `assert_vector3d_almost_eq` / `assert_gte` / `assert_lte` / `assert_null` helpers in `AetherTestCase`.
* **Rationale & Recommendation:** Specify the exact scene-load verification command/script, correct the CLI flags, and account for `run_tests.gd` / `AetherTestCase` constraints in stage test plans.

### [S9-impl-readiness-6] Stage 1 Nested Physics Grid Isolation, Sub-Zones, and Boundary Rules - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 1 (`Lines 111–113`)
* **Discrepancy Description:** Stage 1 requires four Grid IDs (`StationRing -> SpokeTram -> ZeroGHub -> ShuttleGrid`), leaving undecided whether rotating interiors physically rotate in Godot's 3D world or run as static `SubViewport`/physics islands with visual proxies, whether `StationRing`/`SpokeTram`/`ZeroGHub` are separate physics volumes or sub-zones in one station grid, and what `Area3D` bounds, overlap priorities, and handoff equations trigger transitions.
* **Rationale & Recommendation:** Specify the Godot physics-space architecture, grid registry schema, boundary volumes, overlap priority/hysteresis rules, and exact momentum-handoff equations.

### [S9-impl-readiness-7] Stage 1 Station Dimensions, Spin Constants, and Greybox Material Mapping - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 1 (`Line 111`), `AGENTS.md` (`Line 7`)
* **Discrepancy Description:** Station radius `R`, angular velocity `omega` (satisfying `a = omega^2 * R = 9.81 m/s^2`), spoke length, ring cross-section, central bay dimensions, and shuttle dimensions are absent. Mapping of the spoke's `1.0g -> 0.0g` gradient, airlocks, tram switches, and ferrous deck plates onto `AGENTS.md`'s 3 debug colors (`Orange`, `Blue`, `Green`) is also unspecified.
* **Rationale & Recommendation:** Lock geometric dimensions, spin rate `omega`, and a surface-to-debug-material mapping table for Stage 1.

### [S9-impl-readiness-8] Stage 1 Player Controller State Machine, Orientation Alignment, Tram, and Mag-Boots - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 1 (`Line 112`)
* **Discrepancy Description:** Undecided: player body node type (`CharacterBody3D` vs `RigidBody3D`), capsule size/mass, walk/jump speeds (needed for Coriolis deflection), EVA thrust/damping, walk-to-float gravity threshold, camera/body `up` alignment rate around the curved ring and into zero-G, automatic vs `Green`-button Mag-Lev tram schedule/velocity, and mag-boot surface tagging, snap distance, and detach rules.
* **Rationale & Recommendation:** Define the player movement state machine (`WALK`, `EVA_FLOAT`, `MAG_BOOT`, `TRAM_RIDE`), tuning constants, camera reorientation rules, tram motion profile, and mag-boot surface tag/cast parameters.

### [S9-impl-readiness-10] Stage 2 Shuttle Mass/Inertia/Thrust Specs and `FA ON`/`FA OFF` Control Law - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 2 (`Lines 116–117`)
* **Discrepancy Description:** Shuttle mass, inertia tensor, per-axis linear/angular thrust, boost rules, `FA ON` counter-thrust damping equation, speed cap rules, and whether linear thrust creates interior apparent gravity inside `ShuttleGrid` during Stage 2 are unspecified.
* **Rationale & Recommendation:** Specify shuttle physical parameters, discrete-time `FA ON`/`FA OFF` control equations in `src/core/`, and Stage 2 interior gravity scope.

### [S9-impl-readiness-11] Stage 2 Docking Mechanics and Rotating-Frame Momentum Handoff - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 2 (`Lines 117–118`)
* **Discrepancy Description:** Station docking aperture dimensions/axis orientation, pad position/velocity/angle capture tolerances, manual vs touchdown clamp trigger, optional rotational-correction assist vs unassisted capture, and rotating-frame velocity transformation (`v_inertial = v_rel + omega x r`) are unspecified.
* **Rationale & Recommendation:** Specify docking slot geometry, alignment tolerances, clamp state machine, and exact frame-handoff velocity equations.

### [S9-impl-readiness-12] Stage 2 Cockpit Seating, MFD Rendering, and Vanity Cam Lockout Stub - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 2 (`Lines 116, 118`)
* **Discrepancy Description:** Seat enter/exit interaction and camera transition curve, MFD implementation (`SubViewport` + `ViewportTexture` vs `Label3D`/3D meshes) and field list, Vanity Cam fixed offsets and drone bounding radius, and the combat/firing-lock interface tested in Stage 2 (when no weapons exist) are unspecified.
* **Rationale & Recommendation:** Define seat transition logic, MFD rendering approach and fields, Vanity Cam preset transforms/bounds, and an explicit `ShipCombatLock` / weapon-lock stub tested under Vanity Cam state.

### [S9-impl-readiness-13] Stage 3 Power Distributor and Thermodynamic Equations - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 3 (`Lines 121–123`)
* **Discrepancy Description:** Pip allocation rules (8 total, per-channel cap, step size), capacitor capacity/recharge and `SYS`/`ENG`/`WEP` modifier curves, hull thermal capacity, active module Wattage, radiator dissipation vs `Silent Running` heat retention, `0%–100%+` temperature mapping, overheat damage thresholds, and Heat Sink availability/ammo are unspecified.
* **Rationale & Recommendation:** Document exact Power Distributor and thermal equilibrium formulas, constants, and warning/damage thresholds in `src/core/`.

### [S9-impl-readiness-14] Stage 3 Interior Bays, Hazards, Multi-Tool Mechanics, and Damage Trigger - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 3 (`Lines 121–122`)
* **Discrepancy Description:** Left undecided: how `"simulated weapon/heat damage"` is triggered by testers in Stage 3 without weapons/combat AI, cabin vs per-bay bulkhead atmosphere partitioning, pressure/O2 depletion, breach suction force equation on unlatched crew, helmet seal/O2 timer, fire extinguishment mechanic vs welding mode on the Arc Welder, and welder range/repair rate/reactor threshold.
* **Rationale & Recommendation:** Define the compartment atmosphere/breach/fire equations, multi-tool modes and parameters, and the explicit Stage 3 debug/overheat damage trigger.

### [S9-impl-readiness-16] Stage 4 Star System Topology, Keplerian Contract, Floating-Origin Threshold, and `PlanetGrid` - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 4 (`Lines 126, 128`)
* **Discrepancy Description:** Missing star/planet/moon orbital radii, `GM` values, `0.3g` moon radius, static vs time-stepped Keplerian orbit evaluation, numeric floating-origin re-center threshold (`m`), node/body/particle update protocol during re-center, and how the moon establishes a rotating or fixed `PlanetGrid` at `1 AU`.
* **Rationale & Recommendation:** Provide the Stage 4 star system parameter table, `src/core/` Keplerian solver contract, floating-origin trigger radius and re-center protocol, and `PlanetGrid` nesting rules.

### [S9-impl-readiness-17] Stage 4 Supercruise and SCO Physics and State Transitions - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 4 (`Lines 126–127`)
* **Discrepancy Description:** Missing mass-lock radius, FSD charge time, engage/safe-drop distance and velocity bounds, Supercruise velocity curve (`km/s` to `c`), gravity-well braking law as a function of mass and distance, and SCO boost, heat, fuel-burn, and rotational buffeting formulas.
* **Rationale & Recommendation:** Document `NORMAL_SPACE <-> FSD_CHARGING <-> SUPERCRUISE <-> SCO_ACTIVE` state rules and exact analytical equations in `src/core/`.

### [S9-impl-readiness-18] Stage 4 Quadtree Moon LOD/Collider Architecture, Greybox Shader Conflict, and SRV Physics - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 4 (`Lines 7, 126–127`), `AGENTS.md` (`Line 7`)
* **Discrepancy Description:** Cube-sphere quadtree split/merge rules, procedural height function, CPU physics collider sync with GPU vertex positions at `1 AU`, active collider chunk policy, and SRV physics model (`VehicleBody3D` vs custom raycast `RigidBody3D`), `0.3g` suspension parameters, bay deployment sequence, and SRV Vanity Cam offsets are unspecified. Moreover, `"GPU quadtree LOD moon"` conflicts with `SPEC.md` `Line 7` and `AGENTS.md` `Line 7` barring complex shaders before Stage 7.
* **Rationale & Recommendation:** Resolve the Greybox Mandate conflict (either CPU-generated `MeshInstance3D`/primitive moon or explicit shader exception), specify terrain height/collider math, and specify SRV vehicle physics and bay deployment.

### [S9-impl-readiness-19] Stage 5 Stellar Forge PRNG, 50-Star Schema, Jump/Fuel Math, and Fuel Scooping - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 5 (`Lines 131, 133`)
* **Discrepancy Description:** Undecided: deterministic PRNG algorithm (Godot `RandomNumberGenerator` vs custom 64-bit SplitMix64/PCG), master seed and 50-star cluster bounds, spectral class weights and orbital rules, jump-range and fuel-burn formulas, route-planner pathfinding algorithm, and corona fuel-scooping distance band, intake rate, and heat curve.
* **Rationale & Recommendation:** Specify exact PRNG implementation, `StarSystemData`/`CelestialBodyData` schemas, cluster seed, route/jump/fuel equations, and corona Fuel Scooping thermal model.

### [S9-impl-readiness-20] Stage 5 3D Galaxy Map UI/Camera Contract and Hyperspace Transition - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 5 (`Lines 131–132`)
* **Discrepancy Description:** How the 3D Galaxy Map renders within first-person perspective, camera/picking controls, FSD hyperspace alignment/charge checks, non-teleporting greybox hyperspace tunnel sequence, and arrival exclusion-zone placement are unspecified.
* **Rationale & Recommendation:** Define Galaxy Map interaction/UI state, hyperspace sequence stages, and target-star arrival offset calculations.

### [S9-impl-readiness-21] Stage 6 Four Unspecified Career Subsystems - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 6 (`Lines 136–138`)
* **Discrepancy Description:** Four complex gameplay loops are summarized in one sentence each with no schemas, equations, or sub-gates: (a) pirate AI, sub-module damage, airlock breach, and EVA boarding combat; (b) asteroid/fissure schema, 3-tier mining mechanics/yield bands, Prospector/Collector Limpet AI, and Refinery-to-Cargo conversion; (c) FSS frequency triangulation, DSS probe ballistics/coverage `%`, and Exobiology 3-sample clonal distance/payout rules; (d) commodity economy schema, credit wallet (absent in Stages 1–5), station market UI, swappable module catalog, and physical Engineering mesh swapping.
* **Rationale & Recommendation:** Split Stage 6 into four standalone sub-gates, each with `src/core/` schemas/formulas, greybox scenes, UI definitions, and unit tests.

### [S9-impl-readiness-22] Stage 7 BGS, Persistence, Multi-Ship Roster, NPC Crew, and Polish Checklist - Severity: Blocker
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` Stage 7 (`Lines 141–143`)
* **Discrepancy Description:** Undecided: BGS tick cadence, influence normalization, and state transition thresholds; save/load serialization schema and file paths (`user://`); second/third ship hull specs and interior layouts for Shipyard hull switching; NPC crew hiring, nested `ShipGrid` navmeshes, and AI behavior trees for flight hold/turrets/damage control; and explicit PBR/lighting/VFX/spatial-audio asset requirements (none currently exist in the repo).
* **Rationale & Recommendation:** Specify BGS equations, save-state schema, multi-ship hull definitions, NPC crew AI/navigation contracts, and a concrete Stage 7 PBR/VFX/audio replacement checklist.

### [S9-style-1] Uncalibrated Present-Indicative Verification Assertions (`CALIBRATE`) - Severity: Blocker
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** `SPEC.md` (`Lines 113, 118, 123, 128, 133, 138, 143`)
* **Style Rationale:** **Uncalibrated Claims (`CALIBRATE`)**. Every `Verification:` bullet uses present-indicative assertions (`tests pass`, `scene loads with zero errors`, `Debug HUD reports...`, `exits 0`) that read as verified existing state despite `src/core/` containing only `Vector3d`, `scenes/`/`src/physics/`/`src/entities/`/`src/ui/` being empty, `project.godot` lacking `run/main_scene`, and `tests/test_sanity.gd` running only 3 sanity/`Vector3d` checks.
* **Rationale & Recommendation (`CALIBRATE`):** Reframe all seven `Verification:` bullets as pending exit criteria (`Exit Criteria: Gate passes when...`) citing exact CLI commands (`godot --headless --path . -s res://tests/run_tests.gd`) and scene paths.

### [S9-style-2] Unachievable `"zero ... jitter"` Claims (`CALIBRATE`) - Severity: Blocker
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Stage 2 Verification (`Line 118`) and Stage 4 Verification (`Line 128`)
* **Style Rationale:** **Uncalibrated Claims (`CALIBRATE`)**. Both `"with zero jitter"` (`Line 118`) and `"zero floating-point jitter on moon surface 1 AU from origin"` (`Line 128`) assert absolute zero error in 32-bit `Vector3` `Node3D` / physics solvers, where IEEE-754 rounding error is always nonzero (even `tests/test_sanity.gd` uses a `1e-5 m` tolerance on static `to_local_vector3()` subtraction at `1.496e11 m`).
* **Rationale & Recommendation (`CALIBRATE`):** Replace both `"zero ... jitter"` claims with explicit numeric tolerances (e.g., momentum discontinuity `<= epsilon` across grid handoffs and local `Vector3` transform error `<= 1e-3 m` at `1.496e11 m`).

### [S9-impl-readiness-5] Coarse Phasing Not Partitioned into Swarm Worker Sub-Steps - Severity: Major
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` (`Lines 108–143`), `AGENTS.md` (`Line 12`)
* **Discrepancy Description:** Multi-system stages (notably Stages 4, 6, and 7) bundle 3–5 major features into single coarse milestones without partitioning work into `(1) src/core/ + unit tests` vs. `(2) src/physics/ + scenes/ + Debug HUD` sub-phases required by `AGENTS.md` Swarm Role Split.
* **Rationale & Recommendation:** Partition each stage into incremental `src/core/` and Godot-integration sub-checkpoints, each leaving the codebase buildable and test-passing.

### [S9-codebase-details-5] Cross-Stage Zero-Decision & Actionable Steps Gaps - Severity: Major
* **Reviewer Lens:** `egm-codebase-details`
* **Affected Scope:** `SPEC.md` (`Lines 108–143`) vs. `implementation-readiness-standard.md` (`Lines 12–35`)
* **Discrepancy Description:** Section 9 lacks pre-determined equations, schemas, tuning constants, and API signatures across Stages 1–7 (station geometry/spin rates, shuttle mass/inertia, thermal equilibrium curves, floating-origin thresholds, PRNG selection, mining/FSS/market schemas, BGS cadence/save schema, and Stage 7 PBR asset replacement bounds).
* **Rationale & Recommendation:** Expand each stage into concrete data models, equations, and step-by-step file edits before delegating execution.

### [S9-codebase-details-6] Missing Concrete Test Plan Filenames and Edge-Case Assertions - Severity: Major
* **Reviewer Lens:** `egm-codebase-details`
* **Affected Scope:** `SPEC.md` (`Lines 113, 118, 123, 128, 133, 138, 143`) vs. `implementation-readiness-standard.md` (`Lines 36–37`)
* **Discrepancy Description:** Verification bullets cite high-level categories rather than concrete test files, happy-path vectors, and boundary edge cases (`r = 0` hub singularity in `a = omega^2 * r`, `v = 0` Coriolis edge case, zero/negative `dt`, 8-pip clamping, thermal clamping, `r -> 0` in `g = GM/r^2`, `1 AU` re-centering tolerance, invalid jump targets, refinery bin overflow, and `[0%, 100%]` BGS influence clamping).
* **Rationale & Recommendation:** Specify test file paths and enumerated happy-path + edge-case assertions per stage.

### [S9-codebase-details-7] Stage 4 GPU Quadtree Moon Conflicts with `AGENTS.md` Greybox Mandate and CPU Collision - Severity: Major
* **Reviewer Lens:** `egm-codebase-details`
* **Affected Scope:** `SPEC.md` (`Lines 7, 126`) vs. `AGENTS.md` (`Lines 7, 11`)
* **Discrepancy Description:** Stage 4 (`Line 126`) mandates a `"seamless GPU quadtree LOD moon (0.3g)"` while `AGENTS.md` `Line 7` and `SPEC.md` `Line 7` prohibit complex shaders before Stage 7 and restrict Stages 1–6 to primitive `CSGBox3D`/`CSGCylinder3D`/`MeshInstance3D` meshes with `StandardMaterial3D` debug materials. GPU displacement also provides no CPU collision or headless `src/core/` parity.
* **Rationale & Recommendation:** Specify CPU-generated `src/core/` geometry/primitive greybox collision in Stage 4 or explicitly document a Greybox Mandate exception.

### [S9-impl-readiness-9] Stage 1 Debug HUD Contract and Pre-Stage-3 `Ship Heat (%)` Fallback - Severity: Major
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` (`Lines 8, 113`), `AGENTS.md` (`Line 13`)
* **Discrepancy Description:** `SPEC.md` `Line 8` requires `Ship Heat (%)` on every stage's Debug HUD, yet Stage 1 starts on foot and the Thermal Loop arrives in Stage 3. Neither the `DebugHUD` scene/API contract nor the fallback readout when unboarded/pre-Stage-3 is defined.
* **Rationale & Recommendation:** Define the `DebugHUD` `CanvasLayer` scene/provider interface, formatting precision, and `Ship Heat (%)` idle/unboarded fallback (`N/A` or `0.0%`).

### [S9-impl-readiness-15] Shuttle Structural Coupling and Bay Rewrites Across Stages 1–4 - Severity: Major
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` (`Lines 111, 116, 121, 126`), `AGENTS.md` (`Line 10`)
* **Discrepancy Description:** Stage 1 builds a greybox shuttle, Stage 2 adds the cockpit controller, Stage 3 introduces four physical bays (`Cockpit, Engineering, Cargo, Airlock`), and Stage 4 adds an `SRV bay`. Because Stage 1 specifies no shuttle dimensions or bay footprints, obeying Gate Discipline forces rewriting the shuttle scene geometry in Stages 3 and 4.
* **Rationale & Recommendation:** Pre-define canonical shuttle dimensions and bay sockets so Stage 1 constructs a shell compatible with Stage 2–4 bay additions.

### [S9-impl-readiness-23] Scope Drift Between Section 8 and Stage 7 - Severity: Major
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` (`Lines 101–104` vs. `Line 141`)
* **Discrepancy Description:** Section 8 specifies `~20,000 Bubble Systems`, `9` dynamic states (`Boom`, `Bust`, `War` / `Civil War`, `Election`, `Lockdown`, `Famine`, `Outbreak`, `Expansion`, `Pirate Attack`), and `Fleet Carriers & System Colonization`. Stage 7 (`Line 141`) lists only `5` states (`Boom, Bust, War, Lockdown, Famine`), omits system counts, and omits Fleet Carriers and Colonization.
* **Rationale & Recommendation:** Explicitly declare whether the omitted states, 20,000-system scale, Fleet Carriers, and Colonization are part of Stage 7 or deferred post-Stage-7.

### [S9-style-3] Uncalibrated `"zero errors"` Scene Check and Incomplete Debug HUD Criteria (`CALIBRATE`) - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Stage 1 Verification (`Line 113`) and Stages 2, 4–7 (`Lines 118, 123, 128, 133, 138, 143`)
* **Style Rationale:** **Uncalibrated Claim (`CALIBRATE`)**. `"scene loads with zero errors"` (`Line 113`) mismatches `AGENTS.md` (`"zero script errors"`) and `_ErrorCaptureLogger` (which ignores `Logger.ERROR_TYPE_WARNING` and does not load `.tscn` files). Furthermore, `Line 113` checks only Grid ID and gravity, `Line 123` checks only `Ship Heat (%)`, and Stages 2 and 4–7 omit Debug HUD checks despite `AGENTS.md` requiring all 4 telemetry fields on every stage.
* **Rationale & Recommendation (`CALIBRATE`):** Narrow to `"scene instantiates with zero script/load errors"` via a stated CLI check, and require verification of all four Debug HUD fields on every stage.

### [S9-style-4] Unbounded `"Complete 64-bit Vector3d star system"` and Ambiguous GPU LOD Moon (`CALIBRATE`) - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Stage 4 Deliverable (`Line 126`)
* **Style Rationale:** **Hyperbole & Uncalibrated Claim (`CALIBRATE`)**. `"Complete 64-bit Vector3d star system"` exaggerates Stage 4's actual scope (one station and one `0.3g` moon; total planets/orbits/bodies are unspecified), while `"seamless GPU quadtree LOD moon"` uses promotional fluff (`"seamless"`) and conflicts with `AGENTS.md` Greybox Mandate.
* **Rationale & Recommendation (`CALIBRATE`):** Replace `"Complete"` with the concrete Stage 4 system roster (primary star, station, `0.3g` moon) and clarify greybox `MeshInstance3D` + `StandardMaterial3D` scope.

### [S9-style-5] Vague `"end-to-end"` Buzzword and Stage 6 Gate Coverage Gap (`CALIBRATE`) - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Stage 6 Deliverable, Gameplay Gate, and Verification (`Lines 136–138`)
* **Style Rationale:** **Buzzword & Uncalibrated Claim (`CALIBRATE`)**. `"End-to-end"` (`Lines 136, 138`) lacks explicit start/stop boundaries, and `"all four career loops playable end-to-end in greybox scenes"` (`Line 138`) outruns `Line 137`, which exercises only Deep-Core mining (omitting Laser mining, Sub-Surface displacement, piracy/boarding win/fail states, and Exobiology payout/submission).
* **Rationale & Recommendation (`CALIBRATE`):** Replace `"end-to-end"` with explicit start and completion conditions covering every sub-loop listed in `Line 136`.

### [S9-style-6] Subjective Quality Judgments, Promotional Fluff, and Unbounded Polish Scope (`CALIBRATE`) - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Stage 1 (`Line 112`), Stage 2 (`Lines 116–117`), Stage 4 (`Lines 126–127`), Stage 5 (`Line 132`), Stage 7 (`Lines 141–142`)
* **Style Rationale:** **Hyperbole, Subjective Judgments & Filler**. Subjective/promotional terms (`"smooth centrifugal gravity drop"`, `"full 6-DoF"`, `"sits seamlessly"`, `"cleanly re-docks"`, `"seamless"`, `"full PBR materials, lighting, VFX, and spatial audio pass"`, `"polished PBR/audio presentation"`) obscure measurable acceptance criteria (`CALIBRATE` `"full"`/`"polished"` against implemented Stage 1–6 assets vs. `~40 Hulls`).
* **Rationale & Recommendation:** Replace promotional adverbs with measurable behavior (continuous `a = omega^2 * r` acceleration per tick, physical seat interpolation, docking capture bounds, no loading cutscenes) and scope Stage 7 polish explicitly to implemented Stage 1–6 grids and hulls.

### [S9-style-7] Misclassified Repair Tool and Ambiguous `"simulated weapon/heat damage"` (`CALIBRATE`) - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Stage 3 Deliverable and Gameplay Gate (`Lines 121–122`)
* **Style Rationale:** **Clarity & Uncalibrated Claim (`CALIBRATE`)**. `Line 121` places `"arc welder repair multi-tool"` inside `"interactive damage hazards (...)"`, misclassifying a tool as a hazard. `Line 122` uses narrative/ambiguous phrasing `"endures simulated weapon/heat damage"` when Stage 3 implements neither weapons nor combat AI.
* **Rationale & Recommendation (`CALIBRATE`):** Separate the repair tool from the hazards list and change `"endures simulated weapon/heat damage"` to `"receives debug-triggered hull damage or sustained thermal-overload damage"`.

### [S9-impl-readiness-24] Debug HUD Velocity Units (`m/s` vs `c`) and Nested Grid Naming Convention - Severity: Nit
* **Reviewer Lens:** `egm-implementation-readiness`
* **Affected Scope:** `SPEC.md` (`Lines 8, 113, 123, 126`), `AGENTS.md` (`Line 13`)
* **Discrepancy Description:** `Line 8` fixes Debug HUD velocity units as `Local Velocity (m/s)`, whereas Stage 4 introduces Supercruise speeds in `c` multiples (`0.1c` to `>2000c`), and grid IDs after Stage 1 (`PlanetGrid`, `SRVGrid`, `PirateShip`) have no naming convention.
* **Rationale & Recommendation:** Specify unit display formatting in Supercruise (`m/s` alongside `km/s` or `c`) and canonical Grid ID naming across Stages 4–7.

### [S9-codebase-details-8] Pre-Stage-3 Debug HUD Stub and Cold-Cache `extends`/`preload` Test Pattern - Severity: Nit
* **Reviewer Lens:** `egm-codebase-details`
* **Affected Scope:** `SPEC.md` (`Lines 8, 113, 143`), `tests/test_sanity.gd` (`Lines 1–3`), `.gitignore` (`Line 2`)
* **Discrepancy Description:** Beyond the Debug HUD `Ship Heat (%)` fallback in Stages 1–2 (`0.0%` or `N/A`), `tests/test_sanity.gd` establishes `extends "res://tests/test_case.gd"` + `preload("res://src/core/math/vector3d.gd")` so headless CI runs succeed even when `.godot/` (gitignored in `.gitignore:2`) lacks a populated `global_script_class_cache.cfg`. Stage 7 (`Line 143`) omits explicit inclusion of `test_sanity.gd` and this cold-cache convention.
* **Rationale & Recommendation:** Document the `extends`/`preload` path convention for headless CI and explicitly include `test_sanity.gd` in Stage 7 regression verification.

### [S9-style-8] Filler Words, Compound Jargon, and Synonym Redundancy - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** `SPEC.md` (`Lines 108, 112, 121, 127, 131, 141, 143`)
* **Style Rationale:** **Filler Words & Redundancy**. Includes `"Minimum Play-Testable"` (`Line 108` -> `"Minimum Playable"`), `"continuously ... without teleports"` (`Line 112`), `"Functional"`/`"functional"` (`Lines 121, 141`), `"seamlessly descends ... without loading screens"` (`Line 127`), `"Interactive"`/`"playable"` (`Line 131`) plus unquantified `"varied spectral classes"`, and `"full regression run of all Stages 1–7"` (`Line 143`).
* **Rationale & Recommendation:** Trim redundant modifiers and specify minimum spectral class counts for the Stage 5 cluster.

### [S9-style-9] Omitted Fuel Scooping Thermal Gate and Unquantified Stage 7 Systems (`CALIBRATE`) - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Stage 5 Verification (`Line 133`) and Stage 7 Deliverable (`Line 141`)
* **Style Rationale:** **Uncalibrated Claims (`CALIBRATE`)**. Stage 5 Verification (`Line 133`) omits Fuel Scooping thermal buildup/equilibrium verification required by `Lines 131–132`, and Stage 7 (`Line 141`) leaves `"simulated bubble systems"` unquantified relative to Section 8's `~20,000 Bubble Systems`.
* **Rationale & Recommendation (`CALIBRATE`):** Add a Fuel Scooping thermal verification criterion to Stage 5 and specify the minimum Stage 7 simulated system count.
