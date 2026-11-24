# Consolidated EGM Goldfish Review Report — Project Aether (`SPEC.md`)

**Target:** [SPEC.md](../../SPEC.md) (`Lines 1..143`; `FeatureRange: Lines 1..107`, `DetailedRange: Lines 108..143`)  
**Preset:** Uninterrupted Full Flow (Stages 5, 6, 7, 8, and 9)  
**GoldfishContext:** [AGENTS.md](../../AGENTS.md), [project.godot](../../project.godot) *(omitted from Stage 6 for naive isolation)*  
**Consolidated Summary:** **9 Blocker** (`A-01`–`A-09`), **5 Major** (`A-10`–`A-14`), and **3 Nit** (`A-15`–`A-17`) action items synthesized from **112 raw findings** across 10 completed reviewer passes.

---

## Stage & Reviewer Execution Status

| Stage | Subagent / Reviewer | Target Scope | Status | Stage Report |
| --- | --- | --- | --- | --- |
| Stage 5: Initial Zoom Out | `egm-zoom-out` | `Lines 1..143` | completed | [zoom_out_report.md](./zoom_out_report.md) |
| Stage 5: Initial Zoom Out | `egm-inventive-catalyst` | `Lines 1..143` | completed | [zoom_out_report.md](./zoom_out_report.md) |
| Stage 6: Comprehension Test | `egm-comprehension` | `Lines 1..143` (isolated) | completed | [comprehension_report.md](./comprehension_report.md) |
| Stage 7: Critic Review | `egm-design` | `Lines 1..107` | completed | [critic_report.md](./critic_report.md) |
| Stage 7: Critic Review | `egm-structural` | `Lines 1..107` | completed | [critic_report.md](./critic_report.md) |
| Stage 7: Critic Review | `egm-style` | `Lines 1..107` | completed | [critic_report.md](./critic_report.md) |
| Stage 8: Intermediate Zoom Out | `egm-zoom-out` | `Lines 1..143` + Stages 5–7 | completed | [intermediate_zoom_out_report.md](./intermediate_zoom_out_report.md) |
| Stage 9: Implementation Readiness | `egm-implementation-readiness` | `Lines 108..143` | completed | [implementation_readiness_report.md](./implementation_readiness_report.md) |
| Stage 9: Implementation Readiness | `egm-codebase-details` | `Lines 108..143` + Repo | completed | [implementation_readiness_report.md](./implementation_readiness_report.md) |
| Stage 9: Implementation Readiness | `egm-style` | `Lines 108..143` | completed | [implementation_readiness_report.md](./implementation_readiness_report.md) |

---

## Stage 6 Naive Reader Comprehension Paraphrase

*(Captured verbatim from [comprehension_report.md](./comprehension_report.md) for author verification against intent.)*

**What this proposes**  
This document specifies "Project Aether," a continuous first-person space simulation game built in Godot 4.7 using 64-bit hierarchical coordinates (`Vector3d`), nested local physics grids (`Player -> Ship Grid -> Station Grid -> System Frame`), and a headless `RefCounted` simulation core separated from scene-tree rendering. It outlines gameplay systems including a 6-DoF Newtonian flight model with three propulsion tiers (Normal Space, Supercruise/SCO, and Hyperspace), modular ships with walkable interiors and physical damage control, 1:1 navigable rotating stations, procedural Milky Way generation ("Stellar Forge"), sandbox careers (EVA boarding, 3-tier mining, trading/smuggling, FSS/DSS/exobiology exploration, engineering), and an offline Background Simulation (BGS) with NPC crew and fleet progression. To build toward this scope, Section 9 defines seven incremental play-testable milestone gates (Stages 1–7) progressing from greybox station gravity transitions and Newtonian docking through planetary landing, a 50-star hyperspace cluster, career loops, and final BGS/multi-ship/PBR polish.

**How the existing system works, per this document**  
Strictly per `SPEC.md`, no pre-existing playable system is described; the document is structured as a greenfield master specification apart from noting that standard Godot 4.7 builds use 32-bit `Vector3` transforms on `Node3D` and Jolt/GodotPhysics solvers. The `Technical Architecture Baseline` states in the present tense that astronomical and galactic math uses 64-bit `Vector3d` (`src/core/math/vector3d.gd`) and that pure simulation modules (Stellar Forge, power/thermal loops, flight dynamics, and BGS state machines) reside in `src/core/` as `RefCounted` scripts verified via `godot --headless -s res://tests/run_tests.gd`. However, because both the architectural baseline and unbuilt gameplay features in Sections 1–8 are written in the present tense while Section 9 schedules those same subsystems as future Stage 1–7 deliverables, the document leaves unclear whether any baseline files (`vector3d.gd`, `run_tests.gd`) already exist or remain to be implemented.

---

## 🔴 Blocker Action Items

### `A-01` — Add Objective, Networking Topology, Non-Goals, and Core Feature Spec Sections
* **Sources:** `S5-zoom-out-1`, `S7-design-1`, `S7-design-2`, `S7-design-3`, `S7-design-13`, `S7-structural-1`, `S7-structural-2`, `S7-structural-3`, `S7-structural-4`, `S7-structural-5`, `S8-zoom-out-7`
* **Problem:** `SPEC.md` (`Lines 1–107`) omits mandatory `feature-spec-standard.md` sections (`Problem Statement`, `Goals & Non-Goals`, unified `Proposed Architecture`, `Alternatives Considered`, `Risks & Mitigations`) and leaves single-player offline vs. networked multiplayer unresolved (`Pilot & multicrew stations` on `Line 61` vs. `Offline Background Simulation` on `Line 101`).
* **Action Required:**
  1. Add `## Problem Statement` and `## Goals & Non-Goals` immediately under the title, explicitly locking single-player offline scope (NPC-only crew/multicrew) or multiplayer ownership boundaries.
  2. Add a concise `## Proposed Architecture` summarizing component boundaries (`src/core/`, `src/physics/`, `src/entities/`, `src/ui/`, `scenes/`), core-to-scene telemetry flow, and referencing `AGENTS.md` invariants instead of duplicating `AGENTS.md` lines verbatim.
  3. Add concise `## Alternatives Considered` and `## Risks & Mitigations` sections covering the genuine architectural commitments (coordinate frame strategy, single vs. multi-world physics isolation, Keplerian rails vs. N-body, lazy vs. eager BGS), while following `S8-zoom-out-7` to omit strawman engine-rewrite comparisons and fabricated hardware/VRAM/SubViewport ceilings.

### `A-02` — Calibrate Present-Tense Implementation Claims, Precision Limits, and Verification Language
* **Sources:** `S5-zoom-out-8` (CLI), `S6-comprehension-7`, `S6-comprehension-12`, `S7-design-4` (precision), `S7-style-1`, `S7-style-2`, `S7-style-3`, `S9-style-1`, `S9-style-2`, `S9-style-3` (scene check)
* **Problem:** `SPEC.md` (`Lines 5–8`, `13`, `25–27`, `113–143`) states unbuilt systems in present tense as if already implemented and tested, overstates IEEE-754 64-bit precision at `10^13 m` (`"sub-millimeter"`, when `1 ULP` is `~1.95 mm`), claims floating-origin re-centering `"eliminating ... physics tunneling"`, cites `"zero jitter"` absolutes in 32-bit `Vector3`, contradicts `Line 14` with `"never leaves continuous first-person perspective"`, and omits `--path .` from `godot --headless --path . -s res://tests/run_tests.gd`.
* **Action Required:**
  1. Separate currently implemented files (`src/core/math/vector3d.gd`, `tests/run_tests.gd`, `tests/test_case.gd`, `tests/test_sanity.gd` running 3 unit tests; `scenes/`, `src/physics/`, `src/entities/`, `src/ui/` currently empty) from target architectural requirements (`MUST` invariants).
  2. Reframe all seven `Verification:` lines in Section 9 as pending `Exit Criteria`, update the test command to `godot --headless --path . -s res://tests/run_tests.gd`, and narrow scene verification to `"instantiates with zero script/load errors"`.
  3. Correct precision and physics phrasing: `~0.03 mm` at `1 AU`, `~2 mm` at `10^13 m` (replace `"floating-point overflow"` with `"floating-point precision loss"`), replace `"eliminating vertex jitter and physics tunneling"` with `"mitigating 32-bit vertex jitter"`, replace `"zero ... jitter"` with explicit numeric tolerances, and qualify `Line 13` as first-person *by default* (`AGENTS.md` `Line 4`).

### `A-03` — Define Godot 4 Nested Physics Grid Architecture & Unify Coordinate Frames
* **Sources:** `S5-zoom-out-3`, `S5-zoom-out-7` (`Vector3d`), `S5-inventive-catalyst-1`, `S6-comprehension-2` (hierarchy), `S7-design-4` (frame hierarchy), `S7-design-5`, `S8-zoom-out-2`, `S8-zoom-out-3`, `S8-zoom-out-6` (grid merge), `S9-codebase-details-3`, `S9-impl-readiness-6`
* **Problem:** `Section 2` (`Galactic Boxel -> System -> Local Instance`) and `Section 3` (`Player -> Ship -> Station -> System`) define disconnected coordinate hierarchies and omit how Godot 4 realizes independent rotating/moving physics grids without `Node3D` solver jitter or cross-world complexity. Existing `Vector3d` (`src/core/math/vector3d.gd`) implements `to_local_vector3(origin)` but lacks `local_to_grid`/`grid_to_local`, lacks 64-bit orientation primitives, throws `push_error` in `div_scalar()` when `|s| <= 1e-5` (failing `run_tests.gd`), and uses `1e-9` `is_equal_approx` tolerance too tight for `1 AU` (`ULP ~1.5e-5 m`). Stage 1 (`Line 113`) also splits one rotating station unnecessarily into `StationRing`, `SpokeTram`, and `ZeroGHub` grids.
* **Action Required:**
  1. Keep pure GDScript `Vector3d` (`RefCounted`) and reuse `Vector3d.to_local_vector3(origin)` directly relative to any star, planet, or station origin (`S8-zoom-out-2` — do not introduce `i64` fixed-point math, SoA wrappers, or native GDExtension toolchains prematurely).
  2. Unify `Section 2` and `Section 3` into a consistent hierarchy that explicitly defines the Godot physics strategy per `S8-zoom-out-3`: maintain one rendering `World3D`, simulate only the player's active local grid in stationary local physics space (driving exterior/distant visuals via `Vector3d -> Vector3` transforms rather than building full cross-world `PhysicsServer3D` proxy replication and cross-space projectile bridges before Stage 1), and merge `StationRing`, `SpokeTram`, and `ZeroGHub` into one `StationGrid` with a kinematic `AnimatableBody3D` radial tram (`S8-zoom-out-6`).
  3. Specify `local_to_grid` / `grid_to_local` and rotating-frame momentum transformation contracts (`v_world = v_local + omega x r`), define `Basis`/`Quaternion` precision boundaries, and explicitly handle `Vector3d.div_scalar()` small-scalar guards and scale-appropriate tolerances.

### `A-04` — Resolve Station Geometry Contradiction & Zero-G Docking / Spin Mechanics
* **Sources:** `S6-comprehension-1`, `S6-comprehension-9`, `S7-design-12`, `S8-zoom-out-6` (docking bay)
* **Problem:** `Section 3` (`Line 40`) and `Section 6` (`Lines 78–80`) place `0.0g–0.2g` docking bays at the central spin axis and `1.0g` concourses at the outer rim under outward centrifugal gravity ($a = \omega^2 r$), yet `Line 81` describes outer-ring Vista bars and Shipyard catwalks *"looking down onto parked player ships"* (which looks *up* toward the hub under outward gravity). Furthermore, `Section 3` (`Line 38`) rejects floor magnetism without explaining what secures docked ships or EVA pilots on `0.0g` pads inside rotating stations or how ships match station rotation on docking (`Lines 117–118`).
* **Action Required:**
  1. Resolve the geometric layout (`Section 6`): either reposition hangar observation sightlines relative to the central axis (looking inward/across rather than "down" from the `1.0g` rim) or define where outer-ring hangars sit.
  2. Standardize greybox Stage 1–2 docking bays on the central spin axis (`0.0g`, `S8-zoom-out-6`) to eliminate off-axis pad slippage, specify mechanical pad clamps / landing-gear latches and zero-G pad traversal, define station radius/`omega` bounds (`Coriolis` envelope), and define `Rotational Correction` flight assist for Stage 2 docking.

### `A-05` — Fix Orbital Apparent Gravity Physics & Define Unseated In-Flight Crew Behavior
* **Sources:** `S6-comprehension-4`, `S7-style-5`
* **Problem:** `Line 42` states that *"orbital gravitational acceleration ($g = GM/r^2$)"* produces *"genuine apparent gravity inside uncompensated ship interiors"*. In orbital free-fall, ship and occupants accelerate identically (`0.0g` apparent gravity), `"genuine apparent"` is contradictory, `"uncompensated"` implies forbidden floor gravity (`Line 38`), and `SPEC.md` never specifies how `Supercruise`/`SCO` inertial forces or Stage 3 unseated flight traversal behave when maneuvering.
* **Action Required:** Restrict planetary interior apparent gravity to landed surface contact or thrust-supported hovering (never orbital free-fall), remove `"genuine"` and clarify `"uncompensated"`, state whether FSD Supercruise decouples interior acceleration, and define Stage 3 unseated ship attitude/crew behavior while repairing Engineering.

### `A-06` — Replace Stage 4 GPU Terrain LOD with Greybox Moon & Decouple Supercruise From 32-Bit Physics
* **Sources:** `S5-zoom-out-2`, `S5-inventive-catalyst-2`, `S5-inventive-catalyst-3`, `S6-comprehension-2` (terrain), `S7-design-6`, `S7-design-10`, `S8-zoom-out-4`, `S9-codebase-details-7`, `S9-impl-readiness-18` (terrain/shader), `S9-style-4`
* **Problem:** `Line 30` and `Stage 4` (`Line 126`) require a `"seamless GPU quadtree/clipmap spherical terrain LOD"` streaming down to boulders/outcrops, violating the `Greybox Mandate` (`Line 7` / `AGENTS.md` `Line 7`, banning complex shaders before Stage 7) and omitting how GPU vertex displacement generates CPU SRV/landing colliders. Meanwhile, `Supercruise` (`0.1c` to `>2000c`) moves up to `~10^10 m` per 60 Hz frame, breaking 32-bit `Local Instance Frame` physics and Keplerian orbital rendezvous (`Line 29` vs `Lines 47–54`).
* **Action Required:**
  1. Replace Stage 4's `"GPU quadtree/clipmap"` moon with a static greybox `MeshInstance3D` sphere/patch using primitive/simple collision (`S5-zoom-out-2`, `S8-zoom-out-4`) instead of building either GPU terrain shaders or an async CPU chunk LOD engine (`S5-inventive-catalyst-3`, `S7-design-10`); defer multi-LOD planetary terrain streaming past the greybox stages.
  2. Define `Supercruise` as 64-bit `Vector3d` analytic/kinematic integration outside 32-bit GodotPhysics, render distant bodies via scaled projections inside the single camera (`S8-zoom-out-3`), and specify Orbital SOI co-moving frame matching and Supercruise-to-Normal-Space drop rules (`S7-design-6`).

### `A-07` — Prune and Fence Speculative Scope, Overstuffed Gates & Orphaned Stage Dependencies
* **Sources:** `S5-zoom-out-4`, `S5-zoom-out-5`, `S5-inventive-catalyst-4`, `S6-comprehension-3`, `S6-comprehension-6`, `S6-comprehension-8`, `S7-design-7`, `S7-design-11`, `S7-style-6`, `S8-zoom-out-1`, `S8-zoom-out-5`, `S9-impl-readiness-5`, `S9-impl-readiness-15`, `S9-impl-readiness-23`, `S9-style-5`
* **Problem:** `SPEC.md` packs AAA endgame scale (`~400B` star octree, `~20,000` eager BGS systems, `~40` dynamically reshaped hulls, `Thargoid` encounters, `Engineering`, `Fighter Bays`, `Fleet Carriers & System Colonization`) alongside overloaded milestone gates (`Stage 3` fires + directional suction + O2; `Stage 4` 5 subsystems + `SCO`; `Stage 6` 4 full career verticals; `Stage 7` BGS + multi-ship + crew + PBR/audio), while early gates depend on unspecified/unbuilt systems (`Stage 2` combat reticles/firing locks; `Stage 3` `SYS`/`WEP` shields/weapons; `Stage 4` SRV bay on a shuttle with no bay footprint; `Stage 5` undocumented Fuel Scooping; `Stage 6` undefined weapons, pirate AI, FPS boarding, and credits; `Stage 7` missing 4 of `Section 8`'s 9 BGS states).
* **Action Required:**
  1. Fence `Stages 1–4` as the vertical-slice baseline and relegate `~40` hulls, dynamic modular room kits, boarding combat, 3-tier mining, FSS/DSS/exobiology, BGS, NPC crew, Fleet Carriers, Colonization, Thargoids, and Engineering to a cleanly separated post-vertical-slice roadmap (`S8-zoom-out-1`), or partition Stages 6–7 into standalone career gates with matching Section 8 parity (`S9-impl-readiness-23`).
  2. Prune early stage bloat (`S8-zoom-out-1`, `S8-zoom-out-5`): strip combat reticles/firing locks out of Stage 2; treat Stage 3 `SYS`/`ENG`/`WEP` as scalar power allocation and defer coupled O2/fire thermodynamics and directional vacuum suction; prune `SCO` out of Stage 4 and split Stage 4 into *(a) System Frame + Supercruise + Orbital Approach* and *(b) Greybox Moon + SRV*; define canonical shuttle bay footprints across Stages 1–4 (`S9-impl-readiness-15`).
  3. Note Gate Discipline (`AGENTS.md` `Line 10`): Stages 1–4 have zero implementation in `src/` or `scenes/`, so implementation must start at Stage 1 in order. When BGS is eventually built, use seed-derived baselines and lazy dirty-delta catch-up (`S5-inventive-catalyst-4`) rather than eager 20,000-system ticks.

### `A-08` — Specify Per-Stage File Boundaries, `project.godot` Wiring, and Executable Verification Harness Contracts
* **Sources:** `S5-zoom-out-7` (`Area3D`), `S7-design-8`, `S8-zoom-out-8` (test/gravity), `S9-impl-readiness-1`, `S9-impl-readiness-2`, `S9-impl-readiness-3`, `S9-impl-readiness-4`, `S9-codebase-details-1`, `S9-codebase-details-2`, `S9-codebase-details-4`, `S9-codebase-details-6`, `S9-codebase-details-8` (cold-cache)
* **Problem:** Section 9 fails `implementation-readiness-standard.md` on all codebase integration fronts: zero `Create`/`Modify`/`Delete` file manifests per stage; `project.godot` lacks `application/run/main_scene`, `[input]`, `[layer_names]`, and a locked `physics/3d/physics_engine` (while disabling `3d/default_gravity=0.0`, which makes Zero-G free but requires explicit gravity integration for `1.0g`/`0.3g`); `CSG` collision shapes compile to `ConcavePolygonShape3D` trimeshes unsuitable for dynamic rigid bodies; and `tests/run_tests.gd` runs only `AetherTestCase` `test_*.gd` scripts inside `_init()` without loading `.tscn` scenes, fails any test with 0 assertions or `push_error`, and lacks negative-error helpers.
* **Action Required:** Before implementing each stage, pair `SPEC.md` with an explicit per-stage implementation plan specifying:
  1. Exact repository-relative `Create`/`Modify`/`Delete` file lists split into `(1) src/core/ + tests/` and `(2) src/physics/ + scenes/ + src/ui/` (`AGENTS.md` Swarm Role Split).
  2. `project.godot` configuration (`run/main_scene`, lock `Jolt` and restrict `CSG` to static geometry while using primitive `CollisionShape3D` compounds for dynamic ships/vehicles, `[layer_names]` bitmasks, `[input]` action names/bindings, and `Area3D`/integrator strategy leveraging `default_gravity=0.0`).
  3. Typed `class_name` interfaces/signals between `src/core/` and scene controllers.
  4. Enumerated `tests/test_*.gd` files and edge-case assertions following `tests/test_sanity.gd`'s cold-cache `extends "res://tests/test_case.gd"` + `preload(...)` convention, plus an explicit CLI scene-instantiation check script/command.

### `A-09` — Pre-Determine Concrete Schemas, Equations, and State Machines Per Active Milestone Stage
* **Sources:** `S6-comprehension-8`, `S6-comprehension-12` (barycenter), `S8-zoom-out-2` (persistence), `S9-impl-readiness-7`, `S9-impl-readiness-8`, `S9-impl-readiness-10`, `S9-impl-readiness-11`, `S9-impl-readiness-12`, `S9-impl-readiness-13`, `S9-impl-readiness-14`, `S9-impl-readiness-16`, `S9-impl-readiness-17`, `S9-impl-readiness-18` (SRV), `S9-impl-readiness-19`, `S9-impl-readiness-20`, `S9-impl-readiness-21`, `S9-impl-readiness-22`, `S9-codebase-details-5`
* **Problem:** Across Stages 1–7, Section 9 leaves all equations, physical constants, state machines, schemas, and triggers to the implementer (violating `implementation-readiness-standard.md`'s Zero-Decision Rule).
* **Action Required:** For every stage remaining active after `A-07` scope pruning, pre-determine exact implementation contracts in its stage implementation plan:
  * **Stage 1:** Station radius/`omega`, ring/spoke/hub/shuttle dimensions, player physics body type/state machine (`WALK`/`EVA_FLOAT`/`MAG_BOOT`/`TRAM_RIDE`), camera up-alignment rule, tram schedule, and mag-boot surface tagging.
  * **Stage 2:** Shuttle mass/inertia/thrust tables, `FA ON`/`FA OFF` control law, docking slot/pad tolerances & clamp state machine, seat transition, MFD telemetry schema, and Vanity Cam preset transforms.
  * **Stage 3:** Power Distributor equations, thermal capacity/Wattage/cooling curves, overheat thresholds, localized module damage & repair mechanics, and explicit debug/overheat damage trigger.
  * **Stage 4:** Reference star/station/moon table (`System Frame` origin rule for multi-star systems), Keplerian contract, floating-origin trigger radius, Supercruise engage/braking/drop curves, and SRV physics model (`VehicleBody3D` vs raycast `RigidBody3D`) + bay deploy sequence.
  * **Stages 5–7 (or deferred plans):** PRNG algorithm, cluster/economy/BGS/crew formulas, Fuel Scooping thermal model, `JSON`/`ConfigFile`/`ResourceSaver` persistence (`S8-zoom-out-2`), and PBR/audio asset replacement checklist.

---

## 🟡 Major Action Items

### `A-10` — Strip Stage 7 Polish Leakage and Over-Specified Cockpit/Transition Requirements from Core Spec
* **Sources:** `S5-zoom-out-6`, `S8-zoom-out-8` (UI/camera/animation), `S9-style-6` (Stage 7 calibration)
* **Problem:** `SPEC.md` embeds Stage 7 polish (`atmospheric refraction/frost/crack` visor shaders on `Line 18`, `audio depressurization` on `Line 71`, scenic `Vista bars` and `animated Cargo Docks` on `Line 81`) into core gameplay sections, duplicates Ship vs. SRV Vanity Cameras (`Lines 14, 116, 126`), and mandates premature cockpit suites (`radar/scanner globe`, `target holo-display`, `comms/navigation menus`) and `"physical animations"` before Stage 1 exists.
* **Action Required:** Move visor shaders, audio cues, and decorative station rooms to Stage 7 (calibrating Stage 7 polish explicitly to implemented Stage 1–6 grids and hulls), merge Ship/SRV external cameras into one reusable parameterized camera controller, and scope greybox transitions/MFDs to smooth transform interpolation and core flight/heat `Label3D` readouts.

### `A-11` — Replace Domain Jargon, Franchise Lore, Promotional Fluff, and Misclassified Stage Clauses
* **Sources:** `S6-comprehension-5`, `S7-style-4`, `S7-style-6` (clarity), `S7-style-7`, `S7-style-8`, `S8-zoom-out-10` (jargon), `S9-style-5`, `S9-style-6` (adjectives), `S9-style-7`
* **Problem:** Unexplained franchise/slang terms (`Thargoid`, `Coriolis`, `Ocellus`, `Vista bars`, `mail-slots`, `reverski`, `Bubble Systems`, `weapon experimental effects`, `War / Civil War`, `Boxel`, `exclusion margin`, `Limpets`, `hardpoint`), promotional qualifiers (`"seamless"`, `"1:1"`, `"smoothly"`, `"cleanly"`, `"dynamically"`, `"rugged"`, `"diverse"`, `"full"`, `"end-to-end"`, `"external cameras provide zero tactical advantage"`, `"hiding thermal signature"`), and Stage 3/6 clarity errors (`"arc welder repair multi-tool"` listed inside hazards; `"endures simulated weapon/heat damage"`; Stage 6 Deliverable vs. Gate coverage mismatch) undermine clarity and measurability.
* **Action Required:** Following `S8-zoom-out-10`, replace slang and franchise terms with neutral, self-contained technical terms (`hostile alien encounters`, `observation lounges`, `docking slots`, `core inhabited systems`, `retrograde flight`) rather than adding a lore glossary; replace promotional adjectives with measurable criteria; calibrate Vanity Cam and Silent Running descriptions (`"preventing aimed combat"` and `"attenuating external IR signature"`); separate the repair tool from Stage 3 hazards; and align Stage 6 Deliverable vs. Gate start/finish conditions.

### `A-12` — Define Persistent Debug HUD Contract, Pre-Stage-3 Fallback, and Supercruise Unit Formatting
* **Sources:** `S6-comprehension-10`, `S9-impl-readiness-9`, `S9-impl-readiness-24`, `S9-codebase-details-8` (HUD), `S9-style-3` (HUD)
* **Problem:** `AGENTS.md` `Line 13` and `SPEC.md` `Line 8` mandate all four telemetry fields (`Current Physics Grid ID`, `Local Gravity Vector (g)`, `Local Velocity (m/s)`, `Ship Heat (%)`) on every playable stage, yet `Ship Heat (%)` does not exist in Stages 1–2, Stages 2 and 4–7 omit Debug HUD checks from Verification, Supercruise uses `c` multiples while HUD specifies `m/s`, Stage 7 does not state HUD toggleability, and Grid ID naming past Stage 1 is unspecified.
* **Action Required:** Define the `DebugHUD` `CanvasLayer` interface with explicit `Ship Heat (%)` idle/unboarded fallback (`0.0%` or `N/A`), Supercruise velocity display formatting (`m/s` + `km/s` or `c`), canonical Grid ID names, Stage 7 toggleability, and require verifying all four Debug HUD fields in every stage gate.

### `A-13` — Standardize Document Heading Hierarchy (`H2` Numbering & `H3` Subsections)
* **Sources:** `S7-structural-6`
* **Problem:** `Line 3` uses an unnumbered `H2` (`## Technical Architecture Baseline`) while `Lines 12–108` use numbered prefixes (`## Section 1:`–`## Section 9:`), and `Lines 1–107` contain zero `###` (`H3`) subheadings, compressing multi-domain systems (`Sections 5, 7, 8`) into deep nested bullet lists.
* **Action Required:** Standardize `H2` heading naming/numbering and promote distinct subsystems in `Sections 1–8` into `###` subsections.

### `A-14` — Define Floating-Origin Re-Centering Protocol at Architectural Level
* **Sources:** `S7-design-9`, `S8-zoom-out-7` (re-centering)
* **Problem:** `Line 27` specifies threshold-based `Local Instance Frame` re-centering without specifying pre-step synchronization safeguards (`reset_physics_interpolation()`, joint/wheel contact preservation).
* **Action Required:** Specify an atomic pre-physics-step origin shift protocol (and `reset_physics_interpolation()` requirement) at the architectural level, while deferring low-level `Forward Plus` TAA/particle-buffer tuning to Stage 4 implementation (`S8-zoom-out-7`).

---

## 🟢 Nit Action Items

### `A-15` — Keep 3-Color Greybox Palette Consistent & Abstract Input/Internal Details
* **Sources:** `S5-zoom-out-8` (weeds), `S6-comprehension-11`, `S8-zoom-out-9` (palette)
* **Problem:** High-level spec sections hardcode keyboard bindings (`W/A/S/D/Space/Ctrl + Q/E` on `Line 39`), internal method names (`local_to_grid`/`grid_to_local` on `Line 37`), camera-mount lists (`Line 14`), and 9 BGS enum strings (`Line 102`), while `Line 7` omits how planetary/linear-thrust decks and ferrous plates map onto the 3-color debug material convention.
* **Action Required:** Replace keybindings in Sections 1–8 with abstract input actions, generalize helper/enum weeds to architectural contracts, and preserve `AGENTS.md`'s 3-color convention (`Blue` = gravity-active surfaces, `Orange` = zero-G, `Green` = interactive) without inflating the palette (`S8-zoom-out-9`).

### `A-16` — Clarify Multicrew NPC Scope, Vanity Lockout Boundaries & Deferred Tuning Parameters
* **Sources:** `S7-design-14`, `S7-design-15`, `S7-design-16`, `S8-zoom-out-9` (`project.godot`), `S8-zoom-out-10` (tuning)
* **Problem:** `SPEC.md` leaves unclear whether NPC turrets continue firing under Vanity Cam `Combat Lockout Invariant`, how respawn/shipyard transfers align with the zero-teleport rule, and whether Godot 4.7 settings in `project.godot` should be mirrored into `SPEC.md`.
* **Action Required:** Clarify NPC-only multicrew and NPC turret lockout behavior in `Section 1`/`5`, state that live traversal obeys zero fade-to-black teleports while explicitly scoping failure/respawn bounds, lock Jolt in `project.godot` without duplicating `project.godot` tables into `SPEC.md` (`S8-zoom-out-9`), and defer numerical tuning constants (drone radius, pip step size, re-center threshold, tram Coriolis prompt) to their stage implementation plans (`S8-zoom-out-10`).

### `A-17` — Fix Markdown Formatting, Unit Precision, Math Notation, and Redundant Wording
* **Sources:** `S6-comprehension-13`, `S6-comprehension-14`, `S7-structural-7`, `S7-structural-8`, `S7-structural-9`, `S7-style-9`, `S7-style-10`, `S9-style-8`, `S9-style-9`
* **Problem:** Minor editorial and Markdown defects appear throughout `SPEC.md`: missing blank lines after `H2` headings; mixed ordered/unordered lists for non-sequential taxonomies and inconsistent bullet prefixes; mixed math notation (`$...$` vs. ASCII vs. Unicode); physics/unit inaccuracies (`"generates Watts of heat"` -> `"outputs thermal power (W)"`, `"atmospheric refraction"` during vacuum breach -> `"visor distortion"`, `"magnetically snap"` -> `"magnetically latch"`, `"Sub-kilometer combat"`, `"weapon capacitor cooling (WEP)"` conflation, ambiguous slashes `quadtree/clipmap`, `normal/supercruise`, `cold-running / Silent Running`, `deterministic/offline`); redundant phrases (`"metallic ferrous"`, `"lateral port/starboard"`, `"full 1:1 navigable physical spaces"`, `"Minimum Play-Testable"`, `"Functional Power Distributor"`, `"full regression run of all..."`); and omitted Fuel Scooping thermal gate on `Line 133` / unquantified Stage 7 bubble systems on `Line 141`.
* **Action Required:** Apply Markdown formatting fixes (`blanks-around-headings`, consistent list types/prefixes, uniform math notation), correct unit/physics wording, trim redundant qualifiers, clarify `WEP`/pip bounds and Normal Space / Hyperspace arrival phrasing, and align Stage 5/7 exit criteria counts.

---

## Traceability Matrix (All 112 Raw Findings)

| Raw Finding ID | Stage | Reviewer Lens | Raw Severity | Affected Scope (`SPEC.md` Lines) | Consolidated Action Item |
| --- | --- | --- | --- | --- | --- |
| `S5-zoom-out-1` | Stage 5 | `egm-zoom-out` | Blocker | `Lines 1–9, 61, 100–104` | `A-01` |
| `S5-zoom-out-2` | Stage 5 | `egm-zoom-out` | Blocker | `Lines 7, 30, 125–128` | `A-06` |
| `S5-zoom-out-3` | Stage 5 | `egm-zoom-out` | Blocker | `Lines 27, 34–42, 76–81, 110–118` | `A-03` |
| `S5-zoom-out-4` | Stage 5 | `egm-zoom-out` | Major | `Lines 22–26, 58–65, 100–104, 140–143` | `A-07` |
| `S5-zoom-out-5` | Stage 5 | `egm-zoom-out` | Major | `Lines 85–96, 135–143` | `A-07` |
| `S5-zoom-out-6` | Stage 5 | `egm-zoom-out` | Major | `Lines 7, 18, 71, 81` | `A-10` |
| `S5-zoom-out-7` | Stage 5 | `egm-zoom-out` | Major | `Lines 5, 24–27, 37–42` | `A-03`, `A-08` |
| `S5-zoom-out-8` | Stage 5 | `egm-zoom-out` | Nit | `Lines 6, 14, 37, 39, 102` | `A-15`, `A-02` |
| `S5-inventive-catalyst-1` | Stage 5 | `egm-inventive-catalyst` | Major | `Lines 5, 27, 35–37, 81, 86, 122` | `A-03` *(reconciled via `S8-zoom-out-3`)* |
| `S5-inventive-catalyst-2` | Stage 5 | `egm-inventive-catalyst` | Major | `Lines 5, 27, 30, 52–53, 126–128` | `A-06` *(reconciled via `S8-zoom-out-3`)* |
| `S5-inventive-catalyst-3` | Stage 5 | `egm-inventive-catalyst` | Major | `Lines 6–7, 30, 126–127` | `A-06` *(reconciled via `S8-zoom-out-4`)* |
| `S5-inventive-catalyst-4` | Stage 5 | `egm-inventive-catalyst` | Major | `Lines 6, 101–104, 141` | `A-07` *(lazy delta design for BGS)* |
| `S6-comprehension-1` | Stage 6 | `egm-comprehension` | Blocker | `Lines 40, 78–81, 111–112` | `A-04` |
| `S6-comprehension-2` | Stage 6 | `egm-comprehension` | Blocker | `Lines 24–30, 35–37, 125–128` | `A-03`, `A-06` |
| `S6-comprehension-3` | Stage 6 | `egm-comprehension` | Blocker | `Lines 15, 60, 65, 86, 116, 118, 121, 136–138` | `A-07` |
| `S6-comprehension-4` | Stage 6 | `egm-comprehension` | Blocker | `Lines 38, 42, 52–54, 122` | `A-05` |
| `S6-comprehension-5` | Stage 6 | `egm-comprehension` | Major | `Lines 15, 25, 49, 54, 77, 81, 86, 90–91, 101, 141` | `A-11` |
| `S6-comprehension-6` | Stage 6 | `egm-comprehension` | Major | `Lines 23, 59, 81, 86, 91, 96, 101–104, 108–143` | `A-07` |
| `S6-comprehension-7` | Stage 6 | `egm-comprehension` | Major | `Lines 5–6 vs 108–143` | `A-02` |
| `S6-comprehension-8` | Stage 6 | `egm-comprehension` | Major | `Lines 18, 49–54, 60–72, 81, 88–95, 120–143` | `A-07`, `A-09` |
| `S6-comprehension-9` | Stage 6 | `egm-comprehension` | Major | `Lines 38, 78–79, 112, 117–118` | `A-04` |
| `S6-comprehension-10` | Stage 6 | `egm-comprehension` | Nit | `Lines 8, 113, 141` | `A-12` |
| `S6-comprehension-11` | Stage 6 | `egm-comprehension` | Nit | `Lines 7, 39, 126` | `A-15` |
| `S6-comprehension-12` | Stage 6 | `egm-comprehension` | Nit | `Lines 23, 26` | `A-02`, `A-09` |
| `S6-comprehension-13` | Stage 6 | `egm-comprehension` | Nit | `Lines 51, 54` | `A-17` |
| `S6-comprehension-14` | Stage 6 | `egm-comprehension` | Nit | `Lines 65, 112` | `A-17`, `A-16` |
| `S7-design-1` | Stage 7 | `egm-design` | Blocker | `Lines 1–107` | `A-01` |
| `S7-design-2` | Stage 7 | `egm-design` | Blocker | `Lines 1–107` | `A-01` |
| `S7-design-3` | Stage 7 | `egm-design` | Blocker | `Lines 1–107` | `A-01` |
| `S7-design-4` | Stage 7 | `egm-design` | Blocker | `Lines 24–27` | `A-02`, `A-03` |
| `S7-design-5` | Stage 7 | `egm-design` | Blocker | `Lines 5, 34–43, 77–81` | `A-03` |
| `S7-design-6` | Stage 7 | `egm-design` | Blocker | `Lines 27, 29, 50–54` | `A-06` |
| `S7-design-7` | Stage 7 | `egm-design` | Major | `Lines 5–6, 23, 101–102` | `A-07` *(reconciled via `S8-zoom-out-2`)* |
| `S7-design-8` | Stage 7 | `egm-design` | Major | `Lines 5, 7, 90` | `A-08` |
| `S7-design-9` | Stage 7 | `egm-design` | Major | `Line 27` | `A-14` |
| `S7-design-10` | Stage 7 | `egm-design` | Major | `Lines 30, 94–95` | `A-06` *(reconciled via `S8-zoom-out-4`)* |
| `S7-design-11` | Stage 7 | `egm-design` | Major | `Lines 47–49, 59–64, 69–72, 86` | `A-07` |
| `S7-design-12` | Stage 7 | `egm-design` | Major | `Lines 40–41, 77–81` | `A-04` |
| `S7-design-13` | Stage 7 | `egm-design` | Major | `Lines 3–107` | `A-01` |
| `S7-design-14` | Stage 7 | `egm-design` | Nit | `Lines 14–15, 61, 103` | `A-16` |
| `S7-design-15` | Stage 7 | `egm-design` | Nit | `Lines 13, 54` | `A-16` |
| `S7-design-16` | Stage 7 | `egm-design` | Nit | `Line 4` | `A-16` |
| `S7-structural-1` | Stage 7 | `egm-structural` | Blocker | `Lines 1–107` | `A-01` |
| `S7-structural-2` | Stage 7 | `egm-structural` | Blocker | `Lines 1–107` | `A-01` |
| `S7-structural-3` | Stage 7 | `egm-structural` | Blocker | `Lines 1–3` | `A-01` |
| `S7-structural-4` | Stage 7 | `egm-structural` | Major | `Lines 1–107` | `A-01` |
| `S7-structural-5` | Stage 7 | `egm-structural` | Major | `Lines 3–8, 12–106` | `A-01` |
| `S7-structural-6` | Stage 7 | `egm-structural` | Major | `Lines 3, 12, 22, 34, 46, 58, 76, 85, 100` | `A-13` |
| `S7-structural-7` | Stage 7 | `egm-structural` | Nit | `Lines 14–18, 24–30, 35–42, 50–54, 87–95` | `A-17` |
| `S7-structural-8` | Stage 7 | `egm-structural` | Nit | `Lines 3–4, 12–13, ..., 100–101` | `A-17` |
| `S7-structural-9` | Stage 7 | `egm-structural` | Nit | `Line 26 vs 40–42` | `A-17` |
| `S7-style-1` | Stage 7 | `egm-style` | Blocker | `Lines 5–8` | `A-02` |
| `S7-style-2` | Stage 7 | `egm-style` | Blocker | `Lines 13–14` | `A-02` |
| `S7-style-3` | Stage 7 | `egm-style` | Blocker | `Lines 25–27` | `A-02` |
| `S7-style-4` | Stage 7 | `egm-style` | Major | `Lines 7, 14–15` | `A-11` |
| `S7-style-5` | Stage 7 | `egm-style` | Major | `Line 42` | `A-05` |
| `S7-style-6` | Stage 7 | `egm-style` | Major | `Lines 51, 54, 59, 68, 101, 104` | `A-07`, `A-11` |
| `S7-style-7` | Stage 7 | `egm-style` | Major | `Lines 49, 81, 86, 91, 96, 101–102` | `A-11` |
| `S7-style-8` | Stage 7 | `egm-style` | Major | `Lines 22–23, 27, 30, 37, 40, ..., 102` | `A-11` |
| `S7-style-9` | Stage 7 | `egm-style` | Nit | `Lines 13, 39, 47, 49, 62–63, 72, 77, 86, 90, 101` | `A-17` |
| `S7-style-10` | Stage 7 | `egm-style` | Nit | `Lines 18, 27, 30, 38–39, 54, 65, 67, 71, 91, 101` | `A-17` |
| `S8-zoom-out-1` | Stage 8 | `egm-zoom-out` | Blocker | `Lines 15, 58–72, 85–104, 115–143` | `A-07` |
| `S8-zoom-out-2` | Stage 8 | `egm-zoom-out` | Blocker | `Lines 4–6, 24–27, 101–102` | `A-03`, `A-09` |
| `S8-zoom-out-3` | Stage 8 | `egm-zoom-out` | Blocker | `Lines 24–30, 34–42, 77–81, 110–128` | `A-03` |
| `S8-zoom-out-4` | Stage 8 | `egm-zoom-out` | Major | `Lines 30, 125–128` | `A-06` |
| `S8-zoom-out-5` | Stage 8 | `egm-zoom-out` | Major | `Lines 53, 69–72, 120–128` | `A-07` |
| `S8-zoom-out-6` | Stage 8 | `egm-zoom-out` | Major | `Lines 40, 78, 80, 111–113` | `A-03`, `A-04` |
| `S8-zoom-out-7` | Stage 8 | `egm-zoom-out` | Major | `Lines 1–107` | `A-01`, `A-14` |
| `S8-zoom-out-8` | Stage 8 | `egm-zoom-out` | Major | `Lines 5–8, 13–18, 35–42, 60, 116, 126` | `A-08`, `A-10` |
| `S8-zoom-out-9` | Stage 8 | `egm-zoom-out` | Nit | `Lines 4–7` | `A-15`, `A-16` |
| `S8-zoom-out-10` | Stage 8 | `egm-zoom-out` | Nit | `Sections 1–8` | `A-11`, `A-16` |
| `S9-impl-readiness-1` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 108–143` | `A-08` |
| `S9-impl-readiness-2` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 108–143` | `A-08` |
| `S9-impl-readiness-3` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 108–143` | `A-08` |
| `S9-impl-readiness-4` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 113, 118, 123, 128, 133, 138, 143` | `A-08` |
| `S9-impl-readiness-5` | Stage 9 | `egm-implementation-readiness` | Major | `Lines 108–143` | `A-07`, `A-08` |
| `S9-impl-readiness-6` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 111–113` | `A-03` |
| `S9-impl-readiness-7` | Stage 9 | `egm-implementation-readiness` | Blocker | `Line 111` | `A-09` |
| `S9-impl-readiness-8` | Stage 9 | `egm-implementation-readiness` | Blocker | `Line 112` | `A-09` |
| `S9-impl-readiness-9` | Stage 9 | `egm-implementation-readiness` | Major | `Lines 8, 113` | `A-12` |
| `S9-impl-readiness-10` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 116–117` | `A-09` |
| `S9-impl-readiness-11` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 117–118` | `A-09` |
| `S9-impl-readiness-12` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 116, 118` | `A-09` |
| `S9-impl-readiness-13` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 121–123` | `A-09` |
| `S9-impl-readiness-14` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 121–122` | `A-09` |
| `S9-impl-readiness-15` | Stage 9 | `egm-implementation-readiness` | Major | `Lines 111, 116, 121, 126` | `A-07`, `A-09` |
| `S9-impl-readiness-16` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 126, 128` | `A-09` |
| `S9-impl-readiness-17` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 126–127` | `A-09` |
| `S9-impl-readiness-18` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 7, 126–127` | `A-06`, `A-09` |
| `S9-impl-readiness-19` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 131, 133` | `A-09` |
| `S9-impl-readiness-20` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 131–132` | `A-09` |
| `S9-impl-readiness-21` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 136–138` | `A-09`, `A-07` |
| `S9-impl-readiness-22` | Stage 9 | `egm-implementation-readiness` | Blocker | `Lines 141–143` | `A-09` |
| `S9-impl-readiness-23` | Stage 9 | `egm-implementation-readiness` | Major | `Lines 101–104 vs 141` | `A-07` |
| `S9-impl-readiness-24` | Stage 9 | `egm-implementation-readiness` | Nit | `Lines 8, 113, 123, 126` | `A-12` |
| `S9-codebase-details-1` | Stage 9 | `egm-codebase-details` | Blocker | `Lines 108–143` | `A-08` |
| `S9-codebase-details-2` | Stage 9 | `egm-codebase-details` | Blocker | `Lines 5, 110–128` | `A-08` |
| `S9-codebase-details-3` | Stage 9 | `egm-codebase-details` | Blocker | `Lines 5, 37, 113, 118, 128` | `A-03` |
| `S9-codebase-details-4` | Stage 9 | `egm-codebase-details` | Blocker | `Lines 6, 113, 143` | `A-08` |
| `S9-codebase-details-5` | Stage 9 | `egm-codebase-details` | Major | `Lines 108–143` | `A-09` |
| `S9-codebase-details-6` | Stage 9 | `egm-codebase-details` | Major | `Lines 113, 118, 123, 128, 133, 138, 143` | `A-08` |
| `S9-codebase-details-7` | Stage 9 | `egm-codebase-details` | Major | `Lines 7, 126` | `A-06` |
| `S9-codebase-details-8` | Stage 9 | `egm-codebase-details` | Nit | `Lines 8, 113, 143` | `A-08`, `A-12` |
| `S9-style-1` | Stage 9 | `egm-style` | Blocker | `Lines 113, 118, 123, 128, 133, 138, 143` | `A-02` |
| `S9-style-2` | Stage 9 | `egm-style` | Blocker | `Lines 118, 128` | `A-02` |
| `S9-style-3` | Stage 9 | `egm-style` | Major | `Lines 113, 118, 123, 128, 133, 138, 143` | `A-12`, `A-02` |
| `S9-style-4` | Stage 9 | `egm-style` | Major | `Line 126` | `A-06` |
| `S9-style-5` | Stage 9 | `egm-style` | Major | `Lines 136–138` | `A-11`, `A-07` |
| `S9-style-6` | Stage 9 | `egm-style` | Major | `Lines 112, 116–117, 126–127, 132, 141–142` | `A-11`, `A-10` |
| `S9-style-7` | Stage 9 | `egm-style` | Major | `Lines 121–122` | `A-11` |
| `S9-style-8` | Stage 9 | `egm-style` | Nit | `Lines 108, 112, 121, 127, 131, 141, 143` | `A-17` |
| `S9-style-9` | Stage 9 | `egm-style` | Nit | `Lines 133, 141` | `A-17` |
