# Goldfish Review Report — Stage 8: Intermediate Zoom Out Review

**Target:** `/home/jimbo/Documents/Antigravity/Epic Deady/SPEC.md` (`Lines 1..143`, full file)  
**Standard:** `zoom-out-standard.md`  
**GoldfishContext:** `/home/jimbo/Documents/Antigravity/Epic Deady/AGENTS.md`, `/home/jimbo/Documents/Antigravity/Epic Deady/project.godot`  
**Prior Stage Context:** `zoom_out_report.md`, `comprehension_report.md`, `critic_report.md`

## Reviewer Status

| Reviewer | Status |
| --- | --- |
| `egm-zoom-out` | completed |

## Prioritized Findings (Blockers -> Major -> Nits)

### [S8-zoom-out-1] Blindly Specifying All Stage 2–7+ Mechanics Upfront Instead of Pruning/Fencing Scope - Severity: Blocker
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** `SPEC.md` Sections 1, 5, 7, 8, 9 (`Lines 15, 58–72, 85–104, 115–143`); Prior Findings `S6-comprehension-3`, `S6-comprehension-6`, `S6-comprehension-8`, `S7-design-11`, `S7-design-13`
* **Discrepancy Description:** Comprehension and Critic reviews identify numerous unimplemented/unspecified systems referenced in `SPEC.md` (weapons, targeting locks, shields, pirate boarding combat, 3-tier mining, limpets, refinery bins, FSS/DSS, exobiology, outfitting, credits, module grades, ~40 modular hulls, and asymmetric CoM damage control). Writing full specifications for all of those Stage 5–7+ mechanics upfront—such as FPS injury/health rules, pirate AI, breaching tools, fissure yield bands, credit economies, 40-hull modular room socket kits, compartment airflow graphs, and zero-G NPC navmeshes—before Stage 1 has a single scene would expand `SPEC.md` into a speculative bible.
* **Rationale & Recommendation:** Prune and fence scope rather than expanding it. Lock Stages 1–4 as the buildable vertical-slice baseline, push late-game wishlist systems (~40 hulls, modular room kits, boarding combat, 3-tier mining, FSS/DSS/exobiology, credits, BGS, NPC crew) into a post-vertical-slice backlog, and strip orphaned dependencies from early gates (remove combat reticles/firing locks and `"camera-lock"` tests from Stage 2 since no weapons exist yet; keep Stage 3's `SYS/ENG/WEP` as a simple 3-channel scalar power allocator without shields or weapons).

### [S8-zoom-out-2] Premature Native Toolchains, SoA Batch Math, `i64` Fixed-Point, and SQLite/Binary Save Formats - Severity: Blocker
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** `Technical Architecture Baseline` (`Lines 4–6`), Section 2 (`Lines 24–27`), Section 8 (`Lines 101–102`); Prior Findings `S7-design-2`, `S7-design-4`, `S7-design-7`, `S6-comprehension-8`
* **Discrepancy Description:** `S7-design-7` proposes replacing or wrapping `Vector3d` (`src/core/math/vector3d.gd`) with `PackedFloat64Array` Structure-of-Arrays or a C++/Rust GDExtension facade plus a custom binary/SQLite save format with serialization budgets; `S7-design-4` proposes `i64` fixed-point millimeters and a 4th coordinate layer (Body-Local Frame); `S7-design-2` requests evaluating GDExtension (C++/Rust), C#/.NET, and a custom `precision=double` Godot build. Currently, the codebase contains only pure GDScript (`Vector3d` `RefCounted`, `AetherTestCase`, `tests/run_tests.gd`, `tests/test_sanity.gd`) with zero scenes and zero measured performance bottlenecks.
* **Rationale & Recommendation:** Keep pure GDScript `Vector3d` (`RefCounted`) as the sole 64-bit coordinate type; reuse `Vector3d.to_local_vector3(origin)` (`src/core/math/vector3d.gd` `Lines 138–139`) directly relative to any star, planet, or station origin without introducing `i64` fixed-point math; defer SoA or GDExtension optimizations until profiling demonstrates an actual bottleneck; and use Godot's built-in `JSON` / `ConfigFile` / `ResourceSaver` when persistence is introduced.

### [S8-zoom-out-3] Heavyweight Multi-World Visual-Proxy Mirroring & Dual-Frustum Rendering Architecture Upfront - Severity: Blocker
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** Section 2 (`Lines 24–30`), Section 3 (`Lines 34–42`), Section 6 (`Lines 77–81`), Stages 1–4 (`Lines 110–128`); Prior Findings `S5-inventive-catalyst-1`, `S5-inventive-catalyst-2`, `S7-design-5`, `S7-design-6`, `S7-design-12`
* **Discrepancy Description:** `S5-inventive-catalyst-1` and `S7-design-5` propose isolating every ship, SRV, and station in separate `PhysicsServer3D` spaces or `SubViewport(own_world_3d=true)` worlds backed by a visual-proxy mesh mirroring layer, portal straddle hysteresis, and cross-space raycast/projectile/suction bridges; `S7-design-12` adds `Forward Plus` portal/cell occlusion culling; `S5-inventive-catalyst-2` adds a dual-frustum composited camera stack with scattering calibration.
* **Rationale & Recommendation:** Building a cross-world replication engine and multi-camera compositor before Stage 1 exists creates heavy lifecycle, sync, and lighting complexity for a single-player game. Keep a single rendering `World3D` (`Forward Plus` reversed-Z). For Stages 1–3, simulate only the player's currently occupied grid as the stationary local physics volume (updating external hull/star visuals via simple `Vector3d -> Vector3` transforms rather than mirroring arbitrary concurrent physics worlds). For Stage 4 distant bodies beyond the local far plane, render scaled proxy meshes inside the single camera frustum and defer portal occlusion until Stage 7 profiling demands it.

### [S8-zoom-out-4] Async Worker-Thread CPU Terrain Chunk Engine vs. Static Greybox Moon in Stage 4 - Severity: Major
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** Section 2 (`Line 30`), Stage 4 (`Lines 125–128`); Prior Findings `S5-inventive-catalyst-3`, `S7-design-10` vs. `S5-zoom-out-2`
* **Discrepancy Description:** While `S5-zoom-out-2` recommends replacing Stage 4's GPU terrain LOD with a static greybox sphere, `S5-inventive-catalyst-3` and `S7-design-10` propose building an async worker-thread CPU height/SDF kernel with time-sliced `MeshInstance3D` patches, async `HeightMapShape3D` collision caching, and LOD seam stitching in Stage 4.
* **Rationale & Recommendation:** Building a threaded streaming LOD terrain engine to greybox-test `0.3g` landing and SRV suspension violates YAGNI and premature optimization. Adopt `S5-zoom-out-2`: use a static greybox `MeshInstance3D` sphere/patch with static simple collision in Stage 4, deferring terrain LOD streaming beyond the greybox stages.

### [S8-zoom-out-5] Unflagged Overstuffing of Stage 3 (Fires, Suction, O2) and Stage 4 (5 Subsystems + SCO) - Severity: Major
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** Section 4 (`Line 53`), Section 5 (`Lines 69–72`), Stage 3 (`Lines 120–123`), Stage 4 (`Lines 125–128`) *(missed in Stage 5)*
* **Discrepancy Description:** Stage 5 (`S5-zoom-out-5`) flagged Stages 6–7 as overstuffed, missing that Stages 3 and 4 are also overloaded: Stage 3 bundles the `8-pip` Power Distributor, Thermal Loop + Silent Running, 4 interior bays, hull breaches with directional suction forces, electrical/coolant fires coupled to interior O2 and ship heat, helmet seal/O2 simulation, and a dual-mode repair/suppression tool; Stage 4 bundles 64-bit `System Frame` + floating-origin + Keplerian rails, Supercruise + gravity-well braking + `Supercruise Overcharge (SCO)` (`Line 53`), planetary landing on a `0.3g` moon, terrain collision, and deployable first-person `SRV` + `SRV Vanity Cam`.
* **Rationale & Recommendation:** Simplify Stage 3 to Power Distributor + Thermal Loop/Silent Running + a localized module damage/weld-repair loop (deferring coupled O2/fire thermodynamics and directional vacuum suction physics). Prune `SCO` (`Line 53`) from Stage 4 and split Stage 4 into (a) 64-bit System Frame + Supercruise + Orbital Approach and (b) Greybox Moon Landing + SRV Driving.

### [S8-zoom-out-6] Redundant `SpokeTram` Physics Grid & `0.0g–0.2g` Bay Offset Complexity in Stage 1 - Severity: Major
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** Section 3 (`Line 40`), Section 6 (`Lines 78, 80`), Stage 1 (`Lines 111–113`) *(missed in Stage 5)*
* **Discrepancy Description:** Stage 1 (`Line 113`) lists four Grid ID transitions (`StationRing -> SpokeTram -> ZeroGHub -> ShuttleGrid`), treating the outer ring, radial tram, and zero-G hub as distinct physics grids inside one rigid rotating station. Additionally, `Section 6` (`Line 78`) places docking cavities at `0.0g–0.2g`, introducing off-axis pad slippage edge cases (`S6-comprehension-9`) unused in Stage 1 (`Line 111`).
* **Rationale & Recommendation:** Because centrifugal gravity (`a = ω² r`) and Coriolis deflection vary continuously with radius `r` inside one rotating station frame, merge `StationRing`, `SpokeTram`, and `ZeroGHub` into a single `StationGrid` (`Player -> ShipGrid -> StationGrid -> SystemFrame`) with a kinematic `AnimatableBody3D` tram platform moving radially along the spoke. Anchor greybox docking bays on the central spin axis (`0.0g`).

### [S8-zoom-out-7] Heavyweight Spec Template Expansion, Speculative Hardware/MFD Budgets, & Re-Centering Weeds - Severity: Major
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** `SPEC.md` (`Lines 1–107`), `AGENTS.md` (`Lines 4–13`); Prior Findings `S7-design-1`, `S7-design-3`, `S7-design-9`, `S7-design-13`, `S7-structural-1`..`S7-structural-6`
* **Discrepancy Description:** Critic findings call for adding 5 formal H2 sections, `###` subsections across all 8 sections, arbitrary numeric ceilings (`target FPS`, `VRAM/RAM ceilings`, `max active physics bodies`, `BGS tick duration budget`, `max simultaneous SubViewport MFDs`), `SubViewport` pooling/throttles, and low-level `Forward Plus` TAA/FSR motion-vector and particle-trail buffer-offsetting rules (`S7-design-9`). Meanwhile, `SPEC.md` `Lines 4–8` duplicate `AGENTS.md` `Lines 4–13` nearly verbatim.
* **Rationale & Recommendation:** Add a concise **Objective, Scope & Non-Goals** header (locking single-player offline scope) plus a brief **Key Architectural Trade-offs & Risks** summary without strawman engine-rewrite tables or fabricated hardware ceilings. Keep floating-origin shifting at the architectural level (atomic pre-step re-centering), use lightweight `Label3D` or single-surface readouts for greybox MFDs instead of `SubViewport` pooling, and reference `AGENTS.md` invariants rather than duplicating them.

### [S8-zoom-out-8] Missed Codebase Reuse (`AetherTestCase`, `project.godot` Gravity, Unified Camera) & Bloated Core Ship/Cockpit Specs - Severity: Major
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** `Technical Architecture Baseline` (`Lines 5–8`), Section 1 (`Lines 13–18`), Section 3 (`Lines 35–42`), Section 5 (`Line 60`), Stage 2 (`Line 116`), Stage 4 (`Line 126`), `project.godot` (`Lines 19–21`), `tests/run_tests.gd`, `tests/test_case.gd`, `tests/test_sanity.gd` *(missed in Stage 5)*
* **Discrepancy Description:** Four codebase-reuse and pruning gaps remained unflagged after Stage 5:
  1. `tests/test_case.gd` (`AetherTestCase`), `tests/run_tests.gd` (auto-discovery + `_ErrorCaptureLogger`), and `project.godot` (`3d/default_gravity=0.0`) already exist, yet `SPEC.md` neither anchors unit tests to `AetherTestCase` nor leverages `0.0` global gravity as the default zero-G baseline.
  2. `Lines 14, 116, 126` split Ship and SRV vanity cameras instead of specifying one reusable parameterized external camera controller.
  3. `Lines 13, 17` over-specify cockpit UI (`radar/scanner globe`, `target holo-display`, `canopy holographic projectors`, `comms/navigation menus`) and `"physical animations"` for seat/cockpit/tram transitions before Stage 1 exists; smooth transform interpolation and core flight/heat MFD readouts suffice for Stages 1–6.
  4. `Line 60` includes `Shield Generator`, `Hull Reinforcement`, `Refinery`, and `Fighter Bay` inside core ship module categories despite their absence from Stages 1–5.
* **Rationale & Recommendation:** Reuse `AetherTestCase` and `project.godot`'s `0.0` gravity default, unify Ship/SRV vanity cameras into one reusable camera component, simplify greybox transitions/MFDs, and restrict core module slots to Stages 1–4 systems.

### [S8-zoom-out-9] CSG/Asteroid Fracturing Prescriptions, 3-Color Palette Drift, & `project.godot` Duplication - Severity: Nit
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** `Technical Architecture Baseline` (`Lines 4–7`), `AGENTS.md` (`Line 7`), `project.godot` (`Lines 15–22`); Prior Findings `S7-design-8`, `S7-design-16`, `S6-comprehension-11`
* **Discrepancy Description:** `S7-design-8` prescribes pre-fractured convex chunk swapping for Stage 6 Deep-Core mining; `S6-comprehension-11` suggests expanding the 3-color debug material palette beyond `AGENTS.md` `Line 7`; `S7-design-16` asks to mirror `project.godot` settings into `SPEC.md`.
* **Rationale & Recommendation:** Lock Jolt in `project.godot` and state once in `SPEC.md` that static greybox structures use `CSGBox3D`/`CSGCylinder3D` while dynamic rigid hulls use primitive `CollisionShape3D` shapes; preserve `AGENTS.md`'s 3-color convention (`Blue` = gravity-active surfaces, `Orange` = zero-G, `Green` = interactive); keep Stage 6 fracturing algorithms and duplicate `project.godot` flags out of `SPEC.md`.

### [S8-zoom-out-10] Tuning Parameter Weeds & Lore Glossary Inflation - Severity: Nit
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** `SPEC.md` Sections 1–8; Prior Findings `S6-comprehension-5`, `S6-comprehension-14`, `S7-design-14`, `S7-design-15`, `S7-style-7`, `S7-style-10`
* **Discrepancy Description:** Prior findings request locking low-level tuning constants early (half vs. whole pip steps and pool caps, Stage 1 tram actions for observing Coriolis, numeric origin re-center distance thresholds, drone bounding radii, respawn/hull-swap fade exceptions) or building an inline glossary explaining franchise lore (`Thargoid`, `Coriolis`, `Ocellus`, `Vista bars`, `mail-slots`, `reverski`, `Bubble Systems`).
* **Rationale & Recommendation:** Defer tuning constants to their implementation gates and replace franchise/slang jargon with plain generic terms (`hostile alien encounters`, `observation lounges`, `core inhabited systems`, `retrograde flight`, `docking slot`) instead of inflating the spec with a lore glossary.
