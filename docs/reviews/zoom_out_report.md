# Goldfish Review Report — Stage 5: Initial Zoom Out Review

**Target:** `/home/jimbo/Documents/Antigravity/Epic Deady/SPEC.md` (`Lines 1..143`, full file)  
**Standard:** `zoom-out-standard.md` + `egm-inventive-catalyst` TRIZ Pattern Catalog  
**GoldfishContext:** `/home/jimbo/Documents/Antigravity/Epic Deady/AGENTS.md`, `/home/jimbo/Documents/Antigravity/Epic Deady/project.godot`

## Reviewer Status

| Reviewer | Status |
| --- | --- |
| `egm-zoom-out` | completed |
| `egm-inventive-catalyst` | completed |

## Prioritized Findings (Blockers -> Major -> Nits)

### [S5-zoom-out-1] Missing Executive Objective and Contradictory Single-Player vs. Multiplayer Scope - Severity: Blocker
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** Document Root & Technical Architecture Baseline (`Lines 1–9`), Section 5 (`Line 61`), Section 8 (`Lines 100–104`)
* **Discrepancy Description:** `SPEC.md` omits an executive objective, problem statement, and scope boundary defining what minimum playable game is being built or why (`project.godot` Line 14 only offers a one-line genre summary). Furthermore, Section 5 (`Line 61`) specifies `Pilot & multicrew stations`, while Section 8 (`Line 101`) specifies an `Offline Background Simulation`. The document never establishes whether Project Aether is strictly single-player (with NPC/AI crew) or networked multiplayer.
* **Rationale & Recommendation:** Floating-origin re-centering, nested physics grid ownership, and BGS state authority differ fundamentally between single-player and networked architectures. Add a brief Objective & Scope header explicitly declaring player count / networking topology (e.g., single-player offline with NPC multicrew, or client-server multiplayer) before detailing subsystems.

### [S5-zoom-out-2] Premature GPU Terrain LOD Violates Greybox Mandate - Severity: Blocker
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** Technical Architecture Baseline (`Line 7`), Section 2 (`Line 30`), Section 9 / Stage 4 (`Lines 125–128`), `AGENTS.md` (`Line 7`)
* **Discrepancy Description:** `SPEC.md` mandates a custom `GPU quadtree/clipmap spherical terrain LOD` streaming down to meter-scale boulders, craters, canyons, and biological outcrops in Stage 4 (`Line 30`, `Line 126`). This requires complex terrain shaders, heightmap streaming, and runtime physics collider synchronization, contradicting the Greybox Mandate (`AGENTS.md` Line 7; `SPEC.md` Line 7) that restricts Stages 1–6 to primitive `CSGBox3D`, `CSGCylinder3D`, and `MeshInstance3D` geometry and defers complex shaders until Stage 7.
* **Rationale & Recommendation:** Building a GPU terrain engine prematurely blocks Stage 4 physics and landing validation. Replace Stage 4 GPU terrain requirements with a static subdivided greybox sphere (`MeshInstance3D` + primitive collision) for `0.3g` landing/SRV validation, and defer GPU terrain LOD and scatter shaders to Stage 7.

### [S5-zoom-out-3] Unresolved Godot 4 Nested Physics Grid Realization and Loose Interior Physics - Severity: Blocker
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** Section 2 (`Line 27`), Section 3 (`Lines 34–42`), Section 6 (`Lines 76–81`), Section 9 / Stages 1–2 (`Lines 110–118`)
* **Discrepancy Description:** `SPEC.md` requires `independent local physics simulation volumes` (`Player -> Ship Grid -> Station Grid -> System Frame`), a single `floating-origin re-centering` volume (`Line 27`), continuous interior/exterior sightlines (`Line 81`), and ships flying smoothly into and out of rotating stations (`Line 117`), without specifying how Godot 4 realizes grid boundaries. Godot uses a single 32-bit `World3D`/`PhysicsServer3D` per viewport; parenting physics bodies under rotating `Node3D`s causes instability and jitter, while separate `SubViewport`/`World3D` spaces require explicit cross-world visual proxies, lighting, and collision handoffs. Separately, claiming linear thrust secures crew or loose cargo against acceleration vectors (`Line 42`) leaves interior clamping vs. rigid-body collision unspecified during high-G combat maneuvers.
* **Rationale & Recommendation:** Leaving the `World3D` isolation strategy undecided creates a core architectural dead-end across Stages 1–3. Explicitly define the Godot physics-space architecture (e.g., isolated `PhysicsServer3D` spaces / `SubViewport`s with proxy transforms) and scope interior cargo/crew behavior under linear acceleration to prevent solver tunneling.

### [S5-zoom-out-4] Severe YAGNI and Premature AAA Scale Across Galaxy, BGS, and Fleet - Severity: Major
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** Section 2 (`Lines 22–26`), Section 5 (`Lines 58–65`), Section 8 (`Lines 100–104`), Section 9 / Stage 7 (`Lines 140–143`)
* **Discrepancy Description:** The current repository contains only `src/core/math/vector3d.gd` and the headless test runner (`tests/run_tests.gd`, `tests/test_case.gd`, `tests/test_sanity.gd`), while `scenes/`, `src/entities/`, `src/physics/`, and `src/ui/` are empty. `SPEC.md` specifies upfront infrastructure for a `~400B` star `Hierarchical spatial octree` (`Line 25`), an offline BGS simulating `~20,000 Bubble Systems` (`Line 101`), and `~40 Hulls` whose physical interior rooms dynamically reshape to match outfitted module grades and manifested cargo tonnage (`Lines 59–64`).
* **Rationale & Recommendation:** Designing upfront for 40 dynamically scaled ship interiors, a 400B-star octree, and 20,000 active BGS systems creates excessive data, serialization, and asset-coupling overhead before Stage 1 exists. Use deterministic coordinate hashing instead of an octree for unvisited stars, validate BGS over 10–50 local systems, and target 1–2 fixed greybox hulls until core interior loops are verified.

### [S5-zoom-out-5] Overstuffed Milestone Gates, Speculative Endgame Systems, and Gate Sequence Risk - Severity: Major
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** Section 7 (`Lines 85–96`), Section 9 / Stages 6–7 (`Lines 135–143`), `AGENTS.md` (`Line 10`)
* **Discrepancy Description:** Stage 6 bundles four independent career verticals simultaneously (zero-G pirate boarding combat, 3-tier mining + limpets + refinery, FSS/DSS + exobiology, and station concourse trading + physicalized outfitting). Stage 7 combines 20,000-system BGS, multi-ship rosters, full NPC crew AI, and the entire PBR/VFX/audio polish pass, while Sections 6–8 add speculative end-game systems (`Fleet Carriers & System Colonization`, `Thargoid encounters`, `Engineering workshops`, and 4 station hull architectures). Furthermore, Stages 1–4 have zero implementation in `src/` or `scenes/`, so any jump to later stages would violate `AGENTS.md` Gate Discipline (`Line 10`).
* **Rationale & Recommendation:** Split Stage 6 into one vertical-slice career gate per milestone, separate Stage 7 BGS/NPC systems from the visual/audio polish pass, and mark end-game expansions (Fleet Carriers, colonization, Thargoids, Engineering) as out-of-scope / post-Stage-7 backlog.

### [S5-zoom-out-6] Stage 7 Polish Leakage into Core Gameplay and UI Requirements - Severity: Major
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** Technical Architecture Baseline (`Line 7`), Section 1 (`Line 18`), Section 5 (`Line 71`), Section 6 (`Line 81`)
* **Discrepancy Description:** Although the Baseline (`Line 7`) defers PBR/audio/shader polish to Stage 7, Section 1 (`Line 18`) embeds `atmospheric refraction/frost/crack feedback` shaders into the helmet HUD, Section 5 (`Line 71`) embeds `audio depressurization` into core hull breaches, and Section 6 (`Line 81`) specifies Vista bars and animated cargo docks.
* **Rationale & Recommendation:** Mixing Stage 7 presentation details into core system sections blurs Stage 1–6 deliverable acceptance criteria. Move refraction shaders, spatial audio cues, and decorative station set-dressing explicitly to Stage 7.

### [S5-zoom-out-7] Incomplete Reuse Alignment with Existing `Vector3d` and Godot Built-in Gravity Overrides - Severity: Major
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** Technical Architecture Baseline (`Line 5`), Section 2 (`Lines 24–27`), Section 3 (`Lines 37–42`), `src/core/math/vector3d.gd` (`Lines 138–139`)
* **Discrepancy Description:** `src/core/math/vector3d.gd` already implements `to_local_vector3(origin: Vector3d)` (`Lines 138–139`) for 64-bit translation origin-shifting, yet contains no 64-bit orientation/transform type (Godot's `Basis`, `Quaternion`, and `Transform3D` are 32-bit). `SPEC.md` (`Line 37`) specifies `local_to_grid` / `grid_to_local` across rotating and orbiting frames without referencing `Vector3d.to_local_vector3` or clarifying whether 64-bit orientation primitives are required. Section 3 (`Lines 38–42`) also omits whether Godot's built-in `Area3D` gravity overrides will be reused for uniform/radial gravity fields.
* **Rationale & Recommendation:** Explicitly designate `Vector3d.to_local_vector3` as the narrowing boundary, decide whether 32-bit `Basis` suffices for local grid orientation, and clarify reuse of `Area3D` gravity overrides alongside custom `src/core/` centrifugal/Coriolis math.

### [S5-inventive-catalyst-1] Tight Coupling Between Independent Local Physics Spaces and Unified 32-Bit Rendering - Severity: Major
* **Reviewer Lens:** `egm-inventive-catalyst`
* **Affected Scope:** Technical Architecture Baseline (`Line 5`), Section 2 (`Line 27`), Section 3 (`Lines 35–37`), Section 6 (`Line 81`), Section 7 (`Line 86`), Stage 3 (`Line 122`), `project.godot` (`Lines 20–21`)
* **False Compromise:** `SPEC.md` (`Line 27`) defines a single *"Active 32-bit Godot physics/rendering volume"* while `Line 36` mandates independent local physics simulation volumes with continuous visual transparency across grids (cockpit canopies, concourse catwalks, EVA boarding). Sharing a single 32-bit `World3D` physics space forces tumbling/fast hulls and interiors into shared solver coordinates, inducing jitter, tunneling, and cross-grid collision interference.
* **Rationale & Recommendation (Extraction / Taking Out + Intermediary):** Extract each active physics grid (ship interior, SRV bay, rotating station, local space) into its own isolated `PhysicsServer3D` space (or `SubViewport` with `own_world_3d`) anchored at local `(0,0,0)`. Introduce an **Intermediary** transform-projection layer mapping 64-bit `Vector3d` inter-grid relative poses into synchronized visual mesh proxies in the camera's rendering tree.
  * *Secondary Liabilities:* Strict tick ordering is needed to avoid 1-frame visual lag through canopies/viewports during fast ship rotation; proxy mesh lifecycle management adds complexity; open airlocks or hull breaches spanning two physics spaces require explicit cross-space raycast/projectile/suction bridging.

### [S5-inventive-catalyst-2] Single Floating-Origin Frustum Across 24 Orders of Magnitude and Supercruise Tunneling - Severity: Major
* **Reviewer Lens:** `egm-inventive-catalyst`
* **Affected Scope:** Technical Architecture Baseline (`Line 5`), Section 2 (`Lines 27, 30`), Section 4 (`Lines 52–53`), Stage 4 (`Lines 126–128`)
* **False Compromise:** Relying on one threshold-recentered 32-bit `Vector3` physics/rendering volume (`Line 27`) to render `0.05 m` cockpit MFDs alongside `10^7`–`10^13 m` astronomical bodies while simulating Supercruise speeds (`0.1c` to `>2000c`, advancing up to `~10^10 m` per 60 Hz frame) forces an unworkable trade-off between near-plane Z-fighting, far-plane clipping, per-frame origin re-centering, and physics collider tunneling.
* **Rationale & Recommendation (Segmentation + Extraction + Dynamics):** Segment rendering into a dual-frustum camera stack (a local floating-origin camera from `~0.02 m` to `~10^5 m` composited over an astronomical camera with dynamically scaled `Vector3d` distant body projections). Extract Supercruise kinematics (`> ~10 km/s`) out of 32-bit GodotPhysics into `src/core/` 64-bit swept analytical integration while pinning the ship's local frame at `(0,0,0)` until sub-orbital handoff.
  * *Secondary Liabilities:* Multi-camera compositing and lighting/scattering calibration are needed to avoid visual pop during orbital descent; analytical intersection/interdiction checks in `src/core/` duplicate spatial query logic outside Godot's collision callbacks.

### [S5-inventive-catalyst-3] CPU Collision and Greybox Mandate Compromised by GPU-Resident Terrain LOD - Severity: Major
* **Reviewer Lens:** `egm-inventive-catalyst`
* **Affected Scope:** Technical Architecture Baseline (`Lines 6–7`), Section 2 (`Line 30`), Stage 4 (`Lines 126–127`), `AGENTS.md` (`Line 7`)
* **False Compromise:** Placing planetary terrain generation on a *"GPU quadtree/clipmap spherical terrain LOD"* (`Line 30`, `Line 126`) forces either expensive GPU-to-CPU readbacks to generate `0.3g` SRV/landing collision shapes or divergence between GPU visual terrain and CPU physics, while also breaching `AGENTS.md` Line 7 (no complex shaders before Stage 7) and `SPEC.md` Line 6 (headless `src/core/` determinism).
* **Rationale & Recommendation (Inversion + Extraction):** Extract a deterministic CPU height/SDF evaluation kernel in `src/core/` as the single source of truth for Stage 4 altitude checks, time-sliced CPU `MeshInstance3D` greybox patches, and local SRV collision shapes. Invert GPU shaders to purely cosmetic surface detail deferred to Stage 7.
  * *Secondary Liabilities:* CPU patch meshing and collider generation require worker-thread pooling / time slicing to prevent frame hitches during rapid descent; Stage 4–6 surface detail is capped by CPU tessellation budgets.

### [S5-inventive-catalyst-4] Eager Offline Simulation Scaling Across 20,000 Bubble Systems - Severity: Major
* **Reviewer Lens:** `egm-inventive-catalyst`
* **Affected Scope:** Technical Architecture Baseline (`Line 6`), Section 8 (`Lines 101–104`), Stage 7 (`Line 141`)
* **False Compromise:** While Stellar Forge uses seed synthesis for 400B stars (`Line 23`), Section 8 (`Lines 101–104`) and Stage 7 (`Line 141`) assume an offline `RefCounted` BGS state machine eagerly ticking factions, influence, states, and markets across `~20,000 Bubble Systems` and colonized outposts—creating unbounded client tick latency, memory footprint, and save-file size.
* **Rationale & Recommendation (Preliminary Action + Segmentation + Inversion):** Derive baseline faction/economy state deterministically from each system's Stellar Forge seed (zero stored state for untouched systems), segment mutable state into a sparse dirty-delta store (tracking only player-impacted, Fleet Carrier, and frontier systems), and invert global ticking into lazy on-query analytical catch-up driven by elapsed simulation time and a compact causal spillover log.
  * *Secondary Liabilities:* Cascading regional states (`Expansion`, `War`, `Pirate Attack`) need a compact neighbor topology index and bounded macro-propagation rules; analytical catch-up requires deterministic state-migration compatibility across save versions.

### [S5-zoom-out-8] Altitude Drops into Implementation Weeds and Test Command Drift - Severity: Nit
* **Reviewer Lens:** `egm-zoom-out`
* **Affected Scope:** Technical Architecture Baseline (`Line 6`), Section 1 (`Line 14`), Section 3 (`Lines 37, 39`), Section 8 (`Line 102`), `tests/run_tests.gd` (`Line 5`)
* **Discrepancy Description:** High-level spec sections drop into low-level implementation details: hardcoding keyboard bindings (`W/A/S/D/Space/Ctrl + Q/E roll`, `Line 39`) instead of abstract input actions (which omits controller/HOTAS ergonomics), prescribing exact helper names (`local_to_grid` / `grid_to_local`, `Line 37`), enumerating specific camera mounts (`Line 14`) and all 9 BGS state enum strings (`Line 102`). Additionally, `SPEC.md` `Line 6` gives `godot --headless -s res://tests/run_tests.gd`, omitting `--path .` documented in `tests/run_tests.gd` `Line 5` (`godot --headless --path . -s res://tests/run_tests.gd`).
* **Rationale & Recommendation:** Replace keybindings with abstract input actions, generalize internal helper names and enum lists in Sections 1–8 to architectural contracts, and align the headless test CLI command on `Line 6` with `tests/run_tests.gd`.
