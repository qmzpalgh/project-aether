# Goldfish Review Report — Stage 7: Critic Review

**Target:** `/home/jimbo/Documents/Antigravity/Epic Deady/SPEC.md` (`FeatureRange: Lines 1..107`)  
**Standards:** `feature-spec-standard.md` (for `egm-design`, `egm-structural`); Persona Copy-Editing Rubric (for `egm-style`)  
**GoldfishContext:** `/home/jimbo/Documents/Antigravity/Epic Deady/AGENTS.md`, `/home/jimbo/Documents/Antigravity/Epic Deady/project.godot`

## Reviewer Status

| Reviewer | Status |
| --- | --- |
| `egm-design` | completed |
| `egm-structural` | completed |
| `egm-style` | completed |

## Prioritized Findings (Blockers -> Major -> Nits)

### [S7-design-1] Missing Problem Statement, Goals & Non-Goals (`feature-spec-standard.md` Compliance) - Severity: Blocker
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `SPEC.md` (`Lines 1–107`)
* **Discrepancy Description:** The specification opens at `## Technical Architecture Baseline` and enumerates 8 feature sections without stating the user/business problem being solved, target hardware/performance envelopes (frame-time budget, target FPS, VRAM/RAM ceilings), or explicit Non-Goals. Ambiguity around multiplayer vs. single-player (`Section 5` `Line 61` "Pilot & multicrew stations" and `Section 6` `Line 81` "social and commercial hubs" vs. `Section 8` `Line 101` "Offline Background Simulation") leaves networking scope unresolved.
* **Rationale & Recommendation:** Add dedicated **Problem Statement** and **Goals & Non-Goals** sections before the Technical Architecture Baseline, locking single-player/offline boundaries (or multiplayer rules), target hardware/FPS budgets, and excluded mechanics (e.g., atmospheric lift/drag aerodynamics or network state replication).

### [S7-structural-3] Missing Mandatory Problem Statement Section - Severity: Blocker
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** `SPEC.md` (`Lines 1–3`, between H1 title and `## Technical Architecture Baseline`)
* **Discrepancy Description:** `feature-spec-standard.md` (`Core Principle`, `Lines 8–11`; `Requirements`, `Line 33`) mandates a Problem Statement establishing business/user motivation. `SPEC.md` omits it entirely.
* **Rationale & Recommendation:** Insert a top-level `## Problem Statement` section directly under `# Master Game Specification: Project Aether`.

### [S7-design-2] Violation of "The Alternatives Rule" (`feature-spec-standard.md`) - Severity: Blocker
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `SPEC.md` (`Lines 1–107`)
* **Discrepancy Description:** `SPEC.md` presents a single architectural path with zero evaluation of alternatives or rejection trade-offs across its highest-risk commitments:
  - Standard 32-bit Godot build + GDScript `Vector3d` + floating origin vs. double-precision Godot engine build (`precision=double`).
  - Pure GDScript `RefCounted` in `src/core/` for 400B Stellar Forge, orbital math, and 20k-system BGS vs. GDExtension (C++/Rust) or C#/.NET.
  - Nested local physics grids (`Player -> Ship Grid -> Station Grid -> System Frame`) vs. isolated `PhysicsServer3D` spaces with visual proxies or world-space kinematic parenting.
  - Analytic Keplerian orbital rails vs. patched-conic / N-body integration.
  - Eager full-bubble offline BGS ticks (`~20,000` systems) vs. lazy on-demand simulation with spatial delta propagation.
* **Rationale & Recommendation:** Add an **Alternatives Considered** section evaluating at least 2–3 viable options per core subsystem with concrete trade-off rationales (CPU/memory cost, engine ABI constraints, determinism, and complexity).

### [S7-structural-1] Missing Mandatory Alternatives Considered H2 Section - Severity: Blocker
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** `SPEC.md` (`Lines 1–107`)
* **Discrepancy Description:** `feature-spec-standard.md` (`The Alternatives Rule`, `Lines 13–21`, `37`) states that a spec fails outright if it lacks documented rejected options and technical trade-offs. No `## Alternatives Considered` section exists in `SPEC.md`.
* **Rationale & Recommendation:** Add `## Alternatives Considered` covering coordinate precision, physics isolation, renderer choice, and BGS simulation strategy.

### [S7-design-3] Missing Risks, Scalability Limits & Mitigations (`feature-spec-standard.md`) - Severity: Blocker
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `SPEC.md` (`Lines 1–107`)
* **Discrepancy Description:** `Lines 1–107` contain no Risks & Mitigations section, failure-mode analysis, or quantitative scalability ceilings (max active physics bodies per grid, max AI ships per combat zone, save-file size cap, BGS tick duration budget, max simultaneous `SubViewport` MFDs).
* **Rationale & Recommendation:** Add a **Risks & Mitigations** section quantifying hard operational ceilings and fallback/mitigation strategies for precision loss, grid desync, streaming hitches, and save-state bloat.

### [S7-structural-2] Missing Mandatory Risks & Mitigations H2 Section - Severity: Blocker
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** `SPEC.md` (`Lines 1–107`)
* **Discrepancy Description:** `feature-spec-standard.md` (`Risks & Limits`, `Lines 23–27`, `38–39`) requires explicit identification of failure modes, scalability limits, integrity risks, and mitigations. No `## Risks & Mitigations` section exists in `SPEC.md`.
* **Rationale & Recommendation:** Add `## Risks & Mitigations` documenting precision bounds, rotating-grid momentum desync, thermal/O2 deadlocks, and scale limits.

### [S7-design-4] Mathematical Precision Error (`10^13 m` Sub-Millimeter Claim) & Missing Body-Local Frame - Severity: Blocker
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `Section 2` (`Lines 24–27`)
* **Discrepancy Description:** `Line 26` claims 64-bit `System Frame (Vector3d)` coordinates are `"accurate to sub-millimeter offsets across outer planetary orbits (10^13 m)"`. IEEE 754 `f64` provides a 53-bit significand; at `10^13 m`, 1 ULP is `2^(43 - 52) ≈ 1.95 mm` (already coarser than `1 mm` for a single scalar, and degrading to centimeters by `10^14–10^15 m` or after rotation/subtraction). Additionally, `Lines 24–27` omit a planet/station-centered 64-bit frame between `System Frame` and 32-bit `Local Instance Frame`, so computing surface terrain vertices or ship-interior offsets in `System Frame` prior to projection bakes `10^13 m` ULP truncation error into local geometry.
* **Rationale & Recommendation:** Correct the precision bound claim and insert an explicit **Body-Local / Orbital Frame (`Vector3d`)** (and Ship/Station-local frames) between `System Frame` and `Local Instance Frame` so near-body and surface calculations subtract body origins in 64-bit (or `i64` fixed-point millimeters) before narrowing to `Vector3`.

### [S7-design-5] Unresolved Physics-Space Isolation vs. Unified Rendering for Nested Grids - Severity: Blocker
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `Technical Architecture Baseline` (`Line 5`), `Section 3` (`Lines 34–43`), `Section 6` (`Lines 77–81`), `project.godot` (`Lines 17–22`)
* **Discrepancy Description:** `Line 36` mandates each ship interior, SRV bay, and rotating station operate as *"an independent local physics simulation volume with its own local gravity solver and collision geometry"*, while `Lines 13, 61, 77, 81` require continuous traversal and direct visual sightlines across boundaries (Vista bars overlooking docking bays, Shipyard catwalks looking onto parked ships, cockpit glass looking outside). In Godot 4, `Node3D` colliders share one global 32-bit `PhysicsServer3D` `World3D` space by default: keeping rotating/moving grids in one `World3D` breaks local stability (`CharacterBody3D` `floor_snap` drift, resting-contact jitter on accelerating decks), whereas isolating grids in separate `PhysicsServer3D` spaces or `SubViewport(own_world_3d=true)` breaks unified lighting/shadows, sightlines, and cross-boundary projectiles unless a visual-proxy transform bridge exists. `Line 37` also omits straddle/hysteresis rules across portals and fictitious-force clamping (`alpha x r`, `omega x (omega x r)`) during collisions.
* **Rationale & Recommendation:** Define the Godot physics-world isolation strategy (e.g., stationary grid-local `PhysicsServer3D` spaces paired with `Node3D` visual mirrors in the main render `World3D`), specify portal hysteresis for entities straddling airlocks, and define impulse clamping / seat restraints during high-G impacts.

### [S7-design-6] Supercruise (`0.1c` to `>2000c`) Physics Scale Breakdown & Missing Orbital SOI Velocity Handoff - Severity: Blocker
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `Section 2` (`Lines 27, 29`), `Section 4` (`Lines 50–54`)
* **Discrepancy Description:** At `2000c` (`6 × 10^11 m/s`), a ship moves `10^10 m` (`~0.067 AU`) per 60 Hz frame, invalidating 32-bit `Local Instance Frame` solvers, origin thresholds, and standard collision detection. Furthermore, `Section 2` places planets, moons, and stations on analytic Keplerian rails (`Line 29`) while `Section 4` uses Newtonian integration (`Lines 47–49`) with no **Orbital Sphere-of-Influence (SOI) / Co-Moving Reference Frame** or Normal-Space/Supercruise drop protocol. Approaching bodies orbiting at `20–50 km/s` without frame velocity matching causes severe relative-velocity mismatches.
* **Rationale & Recommendation:** Define Supercruise as a purely 64-bit kinematic/analytic integration mode decoupled from the 32-bit rigid-body solver (rendering distant bodies via scaled projection or impostors), specify the SOI orbital frame-matching algorithm, and document Supercruise-to-Normal-Space drop rules (velocity clamping, drop-margin distances, SCO buffeting).

### [S7-style-1] Uncalibrated Current-Tense Implementation Claims (`CALIBRATE`) - Severity: Blocker
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** `Technical Architecture Baseline` (`Lines 5–8`)
* **Style Rationale:** **Uncalibrated Claims (`CALIBRATE`)**. `Lines 5–8` assert in present tense that astronomical math uses `Vector3d`, pure simulation loops (Stellar Forge, power/thermal loops, flight dynamics, BGS) "reside in `src/core/` ... verified via `godot --headless -s res://tests/run_tests.gd`", and "Every playable stage renders a persistent `CanvasLayer` telemetry overlay". In the actual workspace, only `src/core/math/vector3d.gd` and `tests/test_sanity.gd` (3 sanity/`Vector3d` tests) exist, `scenes/`, `src/physics/`, `src/entities/`, and `src/ui/` are empty, `project.godot` does not configure `physics/3d/physics_engine` (making "Jolt/GodotPhysics" ambiguous), and `tests/run_tests.gd` documents `--path .` (`godot --headless --path . -s res://tests/run_tests.gd`), which `Line 6` omits.
* **Rationale & Recommendation (`CALIBRATE`):** Frame `Lines 5–8` explicitly as target architectural requirements (`MUST` invariants), separate currently implemented baseline files (`Vector3d`, `tests/run_tests.gd`, `tests/test_sanity.gd`) from unbuilt subsystems, and include `--path .` in the CLI command.

### [S7-style-2] Uncalibrated Absolute Claim on First-Person Perspective (`CALIBRATE`) - Severity: Blocker
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** `Section 1` (`Lines 13–14`)
* **Style Rationale:** **Uncalibrated Claim (`CALIBRATE`)**. `Line 13` states *"The player never leaves continuous first-person perspective across cockpit flight, walkable/floatable ship interiors, zero-G EVA, station concourses, and Surface Reconnaissance Vehicle (SRV) driving"*, while `Line 14` defines an external Ship & SRV Vanity Camera Suite with hull-mounted cameras and a free-flying drone (`AGENTS.md` `Line 4` says "Strictly first-person by default").
* **Rationale & Recommendation (`CALIBRATE`):** Qualify `Line 13` as the default gameplay perspective (all traversal transitions remain first-person with zero fade-to-black teleports; external perspective is limited to the toggleable Vanity Camera Suite).

### [S7-style-3] Uncalibrated Precision & Physics Claims in Coordinate Hierarchy (`CALIBRATE`) - Severity: Blocker
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** `Section 2` (`Lines 25–27`)
* **Style Rationale:** **Hyperbole & Uncalibrated Claims (`CALIBRATE`)**. `Line 26` overstates `f64` precision at `10^13 m` as `"sub-millimeter"` (actual 1 ULP is `~1.95 mm`; sub-millimeter holds up to `~8.8 × 10^12 m`, and `tests/test_sanity.gd` currently tests `1.496e11 m` / 1 AU). `Line 27` claims Local Instance Frame re-centering works by `"eliminating vertex jitter and physics tunneling"`, whereas origin re-centering only mitigates 32-bit coordinate precision jitter (tunneling requires continuous/swept collision detection, and no physics or origin-recentering implementation exists yet). `Line 25` also states boxel indexing avoids `"floating-point overflow"`, conflating exponent overflow (`~10^308` for `f64`) with floating-point *precision loss*.
* **Rationale & Recommendation (`CALIBRATE`):** Report actual precision bounds (`~0.03 mm` at 1 AU; `~2 mm` at `10^13 m`), revise `"eliminating vertex jitter and physics tunneling"` to `"mitigating 32-bit vertex jitter and precision-induced collision errors"`, and replace `"floating-point overflow"` with `"floating-point precision loss"`.

### [S7-design-7] GDScript `RefCounted` `Vector3d` Heap Churn & 20k-System BGS / Save-State Bottleneck - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `Technical Architecture Baseline` (`Lines 5–6`), `Section 2` (`Line 23`), `Section 8` (`Lines 101–102`), `AGENTS.md` (`Lines 5, 11`)
* **Discrepancy Description:** Mandating `Vector3d` (`src/core/math/vector3d.gd`) as GDScript `RefCounted` objects (`Lines 5–6`) incurs heap allocation and refcount overhead on every vector operation across Stellar Forge generation, orbital updates, terrain LOD steps, and coordinate transforms. Concurrently, ticking and persisting an offline BGS across `~20,000` systems (`Lines 101–102`) in GDScript risks multi-second tick spikes and oversized save files.
* **Rationale & Recommendation:** Specify zero-allocation batch data structures in `src/core/` (e.g., `PackedFloat64Array` Structure-of-Arrays or GDExtension C++/Rust behind a `RefCounted` facade), define lazy on-entry BGS simulation with bounded delta propagation, and specify a compact binary/SQLite save format with serialization budgets.

### [S7-design-8] Unspecified Physics Backend & `CSG` Trimesh Collision Trap - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `Technical Architecture Baseline` (`Lines 5, 7`), `Section 7` (`Line 90`), `AGENTS.md` (`Line 7`), `project.godot` (`Lines 17–22`)
* **Discrepancy Description:** `Line 5` cites `"Jolt/GodotPhysics solvers"` ambiguously while `project.godot` leaves `physics/3d/physics_engine` unset; Jolt and GodotPhysics differ on CCD, `ConcavePolygonShape3D` handling, and rotational inertia stability. Furthermore, `Line 7` (`AGENTS.md` `Line 7`) mandates `CSGBox3D`/`CSGCylinder3D` collision geometry for Stages 1–6: `CSG` shapes compile to `ConcavePolygonShape3D` trimeshes that perform poorly on dynamic `RigidBody3D` hulls, raise tunneling risks, and block Deep-Core Seismic Cracking (`Line 90`), which requires dynamic fracturing into convex chunks.
* **Rationale & Recommendation:** Lock one supported physics engine in `project.godot` and `SPEC.md` (preferring Jolt), restrict `CSG` collision to static greybox structures (using `BoxShape3D`/`CylinderShape3D`/`ConvexPolygonShape3D` compounds on dynamic ships/vehicles/asteroids), and specify pre-fractured convex chunk swapping for Deep-Core mining.

### [S7-design-9] Floating-Origin Re-Centering Artifacts in `Forward Plus` & Physics Solvers - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `Section 2` (`Line 27`)
* **Discrepancy Description:** `Line 27` specifies `Local Instance Frame` re-centering when exceeding a threshold without defining rendering or solver safeguards. Instantaneous `Node3D` shifts corrupt `Forward Plus` motion vectors (single-frame TAA/FSR ghosting), break physics interpolation (`reset_physics_interpolation()`), stretch particle/ribbon trail histories, and destabilize active `VehicleBody3D` suspension raycasts or joints.
* **Rationale & Recommendation:** Specify an atomic pre-step re-centering protocol that resets physics interpolation flags, offsets particle/trail buffers, preserves joint/wheel contacts, and handles camera previous-transform continuity.

### [S7-design-10] GPU Quadtree/Clipmap Terrain Omits CPU Physics Collision & LOD Seam Stitching - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `Section 2` (`Line 30`), `Section 7` (`Lines 94–95`)
* **Discrepancy Description:** `Line 30` specifies GPU quadtree/clipmap terrain LODs from orbit to meter scale while `Line 95` requires SRV driving and On-Foot Exobiology on that terrain. GPU vertex displacement does not populate `PhysicsServer3D` colliders; without async worker-thread CPU heightfield collision caching and crack-free LOD seam stitching, SRVs will fall through seams or stall the main thread.
* **Rationale & Recommendation:** Document the shared deterministic CPU/GPU terrain height pipeline, async local `HeightMapShape3D`/triangle chunk collision caching around the player/SRV, and LOD seam stitching rules.

### [S7-design-11] Combinatorial Interior Scope (~40 Hulls), Dynamic Boarding State, & Uncoupled CoM Flight Control - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `Section 4` (`Lines 47–49`), `Section 5` (`Lines 59–64, 69–72`), `Section 7` (`Line 86`)
* **Discrepancy Description:** Three coupled complexities lack architectural controls: (1) `~40 Hulls` with bespoke walkable rooms reshaping per outfitted module grade and cargo tonnage (`Lines 59–64`) multiply level/airlock/collider maintenance 40x without a modular room-kit specification; (2) EVA boarding of enemy ships (`Line 86`) requires either simulating interiors/navmeshes for all combat ships (prohibitive memory/CPU) or lazy-instantiating interiors on breach (hitch and external-to-internal damage sync risks); (3) governing flight by thruster placement and mass (`Lines 47–49`) causes parasitic torque under asymmetric damage/cargo unless paired with a control-allocation solver and pilot-absent attitude hold when leaving the cockpit mid-flight (`Line 72`).
* **Rationale & Recommendation:** Define standardized modular room sockets across hulls, lazy interior instantiation seeded from external damage state, and the `FA ON` control-allocation solver plus pilot-absent flight hold rules.

### [S7-design-12] Rotating Station Scale/Coriolis Envelope, Rotational Docking Assist, & `Forward Plus` Occlusion - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `Section 3` (`Lines 40–41`), `Section 6` (`Lines 77–81`)
* **Discrepancy Description:** Achieving `1.0g` at small radii (e.g., `r = 100 m`) requires `ω ≈ 0.313 rad/s` (~3 RPM), causing extreme `0.32g` Coriolis distortion when moving; comfortable Coriolis envelopes require multi-hundred-meter to kilometer-scale radii. Moreover, docking cavities (`0.0g–0.2g`, `Line 78`) still rotate with the station, requiring explicit **Rotational Correction** assist and magnetic landing-gear locks so ships do not scrape sideways across pads. Finally, static baked `OccluderInstance3D` culling in `Forward Plus` does not natively track rotating station geometry without local-space or portal/cell visibility culling.
* **Rationale & Recommendation:** Specify station radius/`ω` bounds, add Rotational Correction + gear mag-locks to Sections 4/6, and define a portal/cell occlusion strategy for rotating interiors.

### [S7-design-13] Insufficient Component Layout, Data Flows, & MFD Rendering Budgets - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `Technical Architecture Baseline` & `Sections 1–8` (`Lines 3–107`)
* **Discrepancy Description:** Beyond citing `vector3d.gd` and `CanvasLayer` Debug HUD, `Lines 1–107` omit subsystem data-flow contracts: how `RefCounted` cores publish telemetry to 3D diegetic MFDs/helmet visors (`Lines 16–18`), how many concurrent `SubViewport` render targets run per cockpit/station (each `SubViewport` adds `Forward Plus` render-pass cost), how compartment airflow/depressurization graphs (`Lines 70–71`) and 3D zero-G/gravity NPC navmeshes (`Line 103`) update within frame budgets, and how save data is versioned.
* **Rationale & Recommendation:** Include a **Proposed Architecture** component diagram and data-flow contract defining core-to-scene snapshots, MFD `SubViewport` pooling/update throttles, compartment graph bounds, and NPC navigation modes.

### [S7-structural-4] Missing Goals & Non-Goals H2 Section - Severity: Major
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** `SPEC.md` (`Lines 1–107`)
* **Discrepancy Description:** `feature-spec-standard.md` (`Line 34`) requires explicit Goals & Non-Goals. Feature goals are scattered across `Sections 1–8`, while explicit Non-Goals (e.g., multiplayer exclusion, third-person combat exclusion) are absent (`Line 7` only defers Stage 7 polish).
* **Rationale & Recommendation:** Add `## Goals & Non-Goals` immediately after `## Problem Statement`.

### [S7-structural-5] Fragmented / Missing Unified Proposed Architecture Section - Severity: Major
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** `## Technical Architecture Baseline` (`Lines 3–8`), `Section 1`–`Section 8` (`Lines 12–106`)
* **Discrepancy Description:** `feature-spec-standard.md` (`Lines 35–36`) expects a Proposed Architecture section defining component layout, data flows, and ecosystem integration. `SPEC.md` fragments this across a 5-bullet baseline and feature bullets, omits `src/physics/` and `scenes/` module layout from `AGENTS.md`, omits end-to-end transform/telemetry data flows, and leaves `Jolt/GodotPhysics` integration with `project.godot` (`3d/default_gravity=0.0`) ambiguous.
* **Rationale & Recommendation:** Consolidate component boundaries, directory layout, physics-engine binding, and cross-grid/UI data flows into a unified `## Proposed Architecture` section.

### [S7-structural-6] Asymmetric H2 Numbering and Absent H3 Subsection Hierarchy - Severity: Major
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** `Lines 3, 12, 22, 34, 46, 58, 76, 85, 100`
* **Discrepancy Description:** `Line 3` uses an unnumbered H2 (`## Technical Architecture Baseline`), whereas `Lines 12–100` use numbered prefixes (`## Section 1:`–`## Section 8:`). Additionally, `Lines 1–107` use zero `###` (H3) subheadings, compressing multi-domain subsystems (`Section 5`, `Section 7`, `Section 8`) into deeply nested bullet lists instead of structured subsections.
* **Rationale & Recommendation:** Standardize H2 heading numbering/naming and promote distinct subsystems inside `Sections 1–8` into `###` (H3) subsections.

### [S7-style-4] Hyperbole, Filler Words & Uncalibrated Vanity Camera Lockout Claim (`CALIBRATE`) - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** `Section 1` (`Lines 14–15`, also `Line 7`)
* **Style Rationale:** **Hyperbole, Filler Words & Uncalibrated Claim (`CALIBRATE`)**. `Line 15` states that disabling reticles, targeting locks, and firing triggers ensures `"external cameras provide zero tactical advantage"`, which overstates the lockout because an external hull cam and free-flying drone still expand situational awareness and peek behind cover. `Line 14` uses promotional phrasing (`"cinematic angles"`), and `Lines 7, 15` use `"strictly"` as filler.
* **Rationale & Recommendation (`CALIBRATE`):** Change `"so external cameras provide zero tactical advantage"` to `"preventing aimed combat and weapon firing while in external view"`, replace `"cinematic angles"` with `"preset hull-mounted camera angles"`, and remove `"strictly"`.

### [S7-style-5] Semantic Contradiction & Uncalibrated Orbital Apparent Gravity Claim (`CALIBRATE`) - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** `Section 3` (`Line 42`)
* **Style Rationale:** **Hyperbole, Semantic Friction & Uncalibrated Claim (`CALIBRATE`)**. `Line 42` states `"Surface/orbital gravitational acceleration (g = GM/r^2) and sustained ship thruster acceleration produce genuine apparent gravity inside uncompensated ship interiors"`. First, `"genuine apparent gravity"` mixes contradictory adjectives. Second, in orbital free-fall, ship and occupants accelerate identically under `GM/r^2`, producing `0.0g` apparent gravity inside the ship; `GM/r^2` produces interior weight only when supported by a surface or hovering under thrust.
* **Rationale & Recommendation (`CALIBRATE`):** Replace `"genuine apparent gravity"` with `"apparent gravity"` (or `"inertial acceleration"`), and limit planetary interior apparent gravity to landed surface contact or thrust-supported flight rather than orbital free-fall.

### [S7-style-6] Uncalibrated Scale, Range, Stealth & Milestone Scope Claims (`CALIBRATE`) - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** `Section 4` (`Lines 51, 54`), `Section 5` (`Lines 59, 68`), `Section 8` (`Lines 101, 104`)
* **Style Rationale:** **Uncalibrated Claims (`CALIBRATE`)**.
  - `Line 51` limits Normal Space (`m/s`) to `"Sub-kilometer combat"`, excluding standard multi-kilometer station approaches and engagements.
  - `Line 68` claims Silent Running works by `"hiding thermal signature from enemy sensors to evade scans/locks"`, overstating thermal attenuation as total sensor invisibility.
  - `Line 54` cites undefined `"target star system mass coordinates"`.
  - `Line 59` (`~40 Hulls`) and `Line 104` (`Fleet Carriers & System Colonization`) commit to large content scopes absent from Section 9's Stage 1–7 deliverables.
* **Rationale & Recommendation (`CALIBRATE`):** Calibrate Normal Space range to multi-kilometer local instances, describe Silent Running as reducing external IR signature/detection range while internal heat accumulates, rename `"mass coordinates"` to `"primary star coordinates"` or `"barycenter coordinates"`, and separate post-Stage-7 content from the Stage 1–7 baseline.

### [S7-style-7] Unintroduced Domain Jargon & External Franchise Terms - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** `Section 4` (`Line 49`), `Section 6` (`Line 81`), `Section 7` (`Lines 86, 91, 96`), `Section 8` (`Lines 101–102`)
* **Style Rationale:** **Jargon & Buzzwords**. Unexplained external IP terms and slang obscure specification requirements: `"reverski maneuvers"` (`Line 49`), `"Vista bars"` (`Line 81`), `"alien Thargoid encounters"` (`Line 86`), `"station mail-slots"` (`Line 91`), `"weapon experimental effects"` (`Line 96`), `"Bubble Systems"` (`Line 101`), and the unstated distinction between `"War / Civil War"` (`Line 102`).
* **Rationale & Recommendation:** Replace slang and external IP nouns with neutral, self-contained technical terms (`retrograde flight maneuvers`, `observation lounges`, `hostile alien encounters`, `station docking slots`, `inhabited core systems`) and define modifier rules and faction state distinctions.

### [S7-style-8] Promotional Fluff, Ambiguous Scale Terms & Filler Adverbs - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** `Section 2` (`Lines 22, 23, 30`), `Section 3` (`Lines 37, 40`), `Section 4` (`Lines 52, 54`), `Section 5` (`Lines 63, 65`), `Section 6` (`Lines 76, 77, 80`), `Section 7` (`Lines 91, 95`), `Section 8` (`Line 102`)
* **Style Rationale:** **Hyperbole, Marketing Fluff & Filler Words**. Promotional qualifiers (`"seamless"` on `Lines 30, 76`, duplicating `"without loading screens or orbital cutscenes"` on `Line 30`; `"rugged"` and `"diverse"` on `Line 95`), ambiguous `"1:1"` notation used for both star counts and station sizes (`Lines 22, 23, 76, 77`), subjective adverbs (`"smoothly"` on `Lines 40, 54, 80`; `"cleanly"` on `Line 37`), and 7 uses of `"dynamically"`/`"Dynamic"` (`Lines 27, 52, 63, 65, 91, 102`) obscure concrete engineering criteria.
* **Rationale & Recommendation:** Replace `"seamless"` with `"continuous"`, replace `"1:1"` with `"real-scale"`/`"metric-scale"`, replace `"smoothly"`/`"cleanly"` with exact quantitative behavior (linear centrifugal ramp, zero position discontinuity, momentum conservation), drop filler `"dynamically"`, and remove or quantify `"rugged"`/`"diverse"`.

### [S7-design-14] Ambiguities in Vanity Cam Lockout & Multicrew Scope - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `Section 1` (`Lines 14–15`), `Section 5` (`Line 61`), `Section 8` (`Line 103`)
* **Discrepancy Description:** `Line 14` mentions a `"bounded free-flying camera drone"` without defining collision/radius bounds to prevent clipping inside hulls/stations for scouting, and `Line 15` does not clarify whether `Combat Lockout Invariant` halts automated NPC crew turrets (`Line 103`) or only manual player triggers. `"multicrew stations"` (`Line 61`) also needs clarification as NPC-only if multiplayer is excluded.
* **Rationale & Recommendation:** Define camera-drone collision bounds, specify NPC turret behavior under `Combat Lockout Invariant`, and clarify NPC-only multicrew.

### [S7-design-15] "Zero Fade-to-Black Teleports" Boundary Cases - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `Section 1` (`Line 13`), `Section 4` (`Line 54`)
* **Discrepancy Description:** `Line 13` forbids fade-to-black teleports across traversal transitions, while ship/SRV destruction (re-buy/rescue) and Shipyard hull switching (`Section 6`) have unspecified transition boundaries.
* **Rationale & Recommendation:** Define how failure/respawn and Shipyard hull-swap states conform to or bound the zero-teleport rule.

### [S7-design-16] Godot 4.7 Toolchain Verification Note - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** `Technical Architecture Baseline` (`Line 4`), `project.godot` (`Line 15`)
* **Discrepancy Description:** Both `SPEC.md` (`Line 4`) and `project.godot` (`Line 15`) target Godot `4.7` (`Forward Plus`) without pinning required engine modules/physics configuration in the baseline.
* **Rationale & Recommendation:** Document required Godot 4.7 build/physics configuration flags explicitly in the baseline and `project.godot`.

### [S7-structural-7] Inconsistent List Types and Bullet-Prefix Formatting - Severity: Nit
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** `Lines 14–18, 24–30, 35–42, 50–54, 87–95`
* **Discrepancy Description:** Non-sequential lists mix numbered (`1./2./3.`) and unordered (`-`) syntax (`Lines 39–42`, `88–90` vs. `29–30`, `93–95`), and bullet lead-ins alternate between `- **Label:** text`, label-only parent bullets (`Line 16`), unbolded bullets (`Lines 17–18, 29–30`), and bold prefixes lacking colons (`Lines 93–95`).
* **Rationale & Recommendation:** Use unordered lists for non-sequential taxonomies and standardize bold lead-in formatting (`- **Label:** text`).

### [S7-structural-8] Missing Blank Lines After H2 Headings - Severity: Nit
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** `Lines 3–4, 12–13, 22–23, 34–35, 46–47, 58–59, 76–77, 85–86, 100–101`
* **Discrepancy Description:** Every H2 heading in `Lines 1–107` lacks a trailing blank line before its first bullet, diverging from `blanks-around-headings` Markdown conventions and `feature-spec-standard.md`.
* **Rationale & Recommendation:** Insert one blank line after every H2 heading.

### [S7-structural-9] Inconsistent Mathematical Formatting (`$...$` vs. ASCII vs. Unicode) - Severity: Nit
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** `Section 2` (`Line 26`) vs. `Section 3` (`Lines 40–42`), `AGENTS.md` (`Line 6`)
* **Discrepancy Description:** `Section 3` uses inline LaTeX delimiters (`$a = \omega^2 r$`, `$\mathbf{a}_c = -2\boldsymbol{\omega} \times \mathbf{v}_{\text{rel}}$`, `$g = GM/r^2$`), `Section 2` uses backticked ASCII (`10^13 m`), and `AGENTS.md` uses Unicode (`a = ω² r`). CommonMark renderers without math support output raw TeX markers.
* **Rationale & Recommendation:** Standardize mathematical expressions across `SPEC.md` to one consistent format.

### [S7-style-9] Synonym Redundancy & Wordiness - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** `Section 1` (`Line 13`), `Section 3` (`Line 39`), `Section 4` (`Lines 47, 49`), `Section 5` (`Lines 62, 63, 72`), `Section 6` (`Line 77`), `Section 7` (`Lines 86, 90`), `Section 8` (`Line 101`)
* **Style Rationale:** **Synonym Redundancy & Wordiness**. Redundant/bloated phrases include `"metallic ferrous deck plates"` (`Line 39`), `"lateral port/starboard"` (`Line 47`), `"full 1:1 navigable physical spaces"` (`Line 77`), `"detonating asteroids apart"` (`Line 90`), `"actual outfitted module grades"` (`Line 62`), `"manifested cargo tonnage"` (`Line 63`), `"physically traverse"` (`Line 72`), `"Pure Newtonian inertia"` / `"Pure deterministic/offline simulation"` (`Lines 49, 101`), `"derelict or crippled ships"` under disabling (`Line 86`), and `"seat ... and cockpit"` overlap (`Line 13`).
* **Rationale & Recommendation:** Trim overlapping qualifiers (`"ferrous deck plates"`, `"port/starboard"`, `"loaded cargo tonnage"`, `"traverse"`, `"cockpit/SRV seat"`).

### [S7-style-10] Formatting, Unit Precision & Ambiguous Slashes - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** `Section 1` (`Line 18`), `Section 2` (`Lines 27, 30`), `Section 3` (`Lines 38, 39`), `Section 4` (`Line 54`), `Section 5` (`Lines 65, 67, 71`), `Section 7` (`Line 91`), `Section 8` (`Line 101`)
* **Style Rationale:** **Formatting & Precision**. `Line 67` writes `"generates Watts of heat"` (watts measure thermal power, not heat energy, and `"watts"` is lowercase mid-sentence); `Line 18` mentions `"atmospheric refraction"` during a vacuum EVA breach; `Line 39` writes `"magnetically snap"` vs. `"latch"` (`Line 18`); `Line 38` uses conversational aside `(No Arbitrary "Floor Magnetism")`; `Line 65` conflates capacitor energy and thermal cooling under `"weapon capacitor cooling (WEP)"` and omits per-pool pip caps; `Line 71` uses inverted modifier `"audio depressurization"`; `Line 27` puts plain English `` `re-centering` `` in code backticks with an unquantified `"threshold"`; and slashes (`quadtree/clipmap`, `normal/supercruise`, `cold-running / Silent Running`, `deterministic/offline`) leave alternatives ambiguous.
* **Rationale & Recommendation:** Fix unit/physics terms (`"outputs thermal power (W)"`, `"visor distortion, frost, and crack effects"`, `"magnetically latch"`), specify numeric origin re-center thresholds and pip pool bounds, and resolve slash ambiguities.
