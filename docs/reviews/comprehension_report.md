# Goldfish Review Report — Stage 6: Comprehension Test

**Target:** `/home/jimbo/Documents/Antigravity/Epic Deady/SPEC.md` (`FeatureRange: Lines 1..107`, `DetailedRange: Lines 108..143`)  
**Standard:** None (Baseline Self-Containment; isolated reader with no `GoldfishContext`)

**What this proposes**
This document specifies "Project Aether," a continuous first-person space simulation game built in Godot 4.7 using 64-bit hierarchical coordinates (`Vector3d`), nested local physics grids (`Player -> Ship Grid -> Station Grid -> System Frame`), and a headless `RefCounted` simulation core separated from scene-tree rendering. It outlines gameplay systems including a 6-DoF Newtonian flight model with three propulsion tiers (Normal Space, Supercruise/SCO, and Hyperspace), modular ships with walkable interiors and physical damage control, 1:1 navigable rotating stations, procedural Milky Way generation ("Stellar Forge"), sandbox careers (EVA boarding, 3-tier mining, trading/smuggling, FSS/DSS/exobiology exploration, engineering), and an offline Background Simulation (BGS) with NPC crew and fleet progression. To build toward this scope, Section 9 defines seven incremental play-testable milestone gates (Stages 1–7) progressing from greybox station gravity transitions and Newtonian docking through planetary landing, a 50-star hyperspace cluster, career loops, and final BGS/multi-ship/PBR polish.

**How the existing system works, per this document**
Strictly per `SPEC.md`, no pre-existing playable system is described; the document is structured as a greenfield master specification apart from noting that standard Godot 4.7 builds use 32-bit `Vector3` transforms on `Node3D` and Jolt/GodotPhysics solvers. The `Technical Architecture Baseline` states in the present tense that astronomical and galactic math uses 64-bit `Vector3d` (`src/core/math/vector3d.gd`) and that pure simulation modules (Stellar Forge, power/thermal loops, flight dynamics, and BGS state machines) reside in `src/core/` as `RefCounted` scripts verified via `godot --headless -s res://tests/run_tests.gd`. However, because both the architectural baseline and unbuilt gameplay features in Sections 1–8 are written in the present tense while Section 9 schedules those same subsystems as future Stage 1–7 deliverables, the document leaves unclear whether any baseline files (`vector3d.gd`, `run_tests.gd`) already exist or remain to be implemented.

## Reviewer Status

| Reviewer | Status |
| --- | --- |
| `egm-comprehension` | completed |

## Prioritized Findings (Blockers -> Major -> Nits)

### [S6-comprehension-1] Station Geometry & Gravity Model Contradiction - Severity: Blocker
* **Reviewer Lens:** `egm-comprehension`
* **Affected Scope:** `Section 3` (`Line 40`), `Section 6` (`Lines 78–81`), `Stage 1` (`Lines 111–112`)
* **Discrepancy Description:** `Section 3` (`Line 40`) and `Section 6` (`Lines 78–80`) define centrifugal gravity as pointing radially outward ($a = \omega^2 r$), placing the `0.0g–0.2g` docking bays at the central spin axis and the `1.0g` Outer Ring Concourse at the far outer end of radial spokes connected by a Mag-Lev tram. However, `Line 81` states that the `Outer Ring Concourse` (`1.0g`) has `"Vista bars overlooking docking bays"` and `"Shipyard viewing catwalks looking down onto parked player ships"`.
* **Rationale & Recommendation:** Under outward centrifugal gravity, "down" is radially outward (away from the central axis); looking from the `1.0g` outer ring toward the `0.0g` central docking hub would look straight *up* across the spoke span, not *down* onto parked ships. Either outer-ring hangars exist (contradicting `Line 78`) or the station architecture contradicts its own gravity model. Resolve the geometric layout and sightline direction.

### [S6-comprehension-2] Coordinate Frames vs. Nested Physics Grids & GPU Planetary Terrain - Severity: Blocker
* **Reviewer Lens:** `egm-comprehension`
* **Affected Scope:** `Section 2` (`Lines 24–30`), `Section 3` (`Lines 35–37`), `Stage 4` (`Lines 125–128`)
* **Discrepancy Description:** Two incompatible structural hierarchies are defined without explaining how they connect: `Section 2` (`Lines 24–27`) defines `Galactic Boxel Frame -> System Frame -> Local Instance Frame (Floating Origin Vector3)`, while `Section 3` (`Line 35`) defines `Player -> Ship Grid -> Station Grid -> System Frame`, omitting both `Local Instance Frame` and any `Planetary Grid`. Additionally, `Stage 4` (`Lines 126–127`) specifies a `"seamless GPU quadtree LOD moon (0.3g)"` on which the player lands a ship and drives an SRV with `"0.3g suspension physics"`, without explaining how GPU terrain generates CPU collision geometry.
* **Rationale & Recommendation:** It is unspecified how `Local Instance Frame` re-centering interacts with `Station Grid` and `Ship Grid`, how independent local physics volumes render continuously across grid windows or handle cross-grid projectiles/collisions, what grid manages a rotating/orbiting moon `1 AU` from origin, and how GPU-side quadtree/clipmap LOD produces Jolt/GodotPhysics colliders. Unify the frame hierarchy and define the terrain collision boundary.

### [S6-comprehension-3] Unspecified Combat, Weapons, Targeting, Shields, and Boarding Mechanics - Severity: Blocker
* **Reviewer Lens:** `egm-comprehension`
* **Affected Scope:** `Section 1` (`Line 15`), `Section 5` (`Lines 60, 65`), `Section 7` (`Line 86`), `Stage 2` (`Lines 116, 118`), `Stage 3` (`Line 121`), `Stage 6` (`Lines 136–138`)
* **Discrepancy Description:** Multiple milestone gates require combat, shield, weapon, and FPS boarding mechanics that are never specified in the document and lack earlier stage dependencies. `Stage 2` (`Lines 116, 118`) mandates disabling `"combat reticles/firing locks"` and passing `"camera-lock unit tests"`, and `Stage 3` (`Line 121`) implements `SYS` (shield recharge/resistance) and `WEP` (weapon capacitor cooling), even though weapons, targeting locks, and shields are absent from `Section 5`'s `Internal module slots` (`Line 60`) and from Stage 1–3 deliverables. Likewise, `Stage 6` (`Lines 136–137`) mandates playable `"Zero-G pirate ship disabling & EVA boarding"` without specifying ship weapons, sub-system targeting, pirate AI, airlock breaching tools, personal firearms, health/injury rules, or zero-G FPS combat.
* **Rationale & Recommendation:** Milestone gates cannot be implemented or verified against dependencies and mechanics that do not exist in the specification. Define weapon/shield/hardpoint systems and boarding/FPS combat mechanics or align Stage 2–6 gates to the actual specified features.

### [S6-comprehension-4] Apparent Interior Gravity During Supercruise & In-Flight Traversal - Severity: Blocker
* **Reviewer Lens:** `egm-comprehension`
* **Affected Scope:** `Section 3` (`Lines 38, 42`), `Section 4` (`Lines 52–54`), `Stage 3` (`Line 122`)
* **Discrepancy Description:** `Line 42` states that `"sustained ship thruster acceleration produce[s] genuine apparent gravity inside uncompensated ship interiors (securing crew or loose cargo against acceleration vectors)"`. Describing interiors as `"uncompensated"` implies gravity-compensated interiors exist, conflicting with `Line 38` (`No Arbitrary "Floor Magnetism"`). Furthermore, the spec never explains how apparent linear-thrust gravity behaves during `Supercruise` (`0.1c` to `>2000c`) or `SCO` (where classical acceleration would create lethal g-forces unless FSD frame compression decouples interior inertial forces), nor what happens to a player walking in Engineering during `Stage 3` (`"leaves the cockpit seat while in flight"`, `Line 122`) while the ship maneuvers or vents atmosphere.
* **Rationale & Recommendation:** Clarify whether interior inertial compensation exists in Supercruise/FSD, remove or define `"uncompensated"`, and specify crew/player physical behavior when unseated during maneuvering flight.

### [S6-comprehension-5] Undefined Project/Domain Jargon & External Lore Terms - Severity: Major
* **Reviewer Lens:** `egm-comprehension`
* **Affected Scope:** `Section 1` (`Line 15`), `Section 2` (`Line 25`), `Section 4` (`Lines 49, 54`), `Section 6` (`Lines 77, 81`), `Section 7` (`Lines 86, 90, 91`), `Section 8` (`Line 101`), `Stage 7` (`Line 141`)
* **Discrepancy Description:** Several domain-specific or game-lore terms appear without inline definitions or documentation links: `Bubble Systems` / `simulated bubble systems` (`Lines 101, 141`), `Thargoid` (`Line 86`), `Coriolis` and `Ocellus` (`Line 77`), `Vista bars` (`Line 81`), `mail-slots` (`Line 91`), `reverski maneuvers` (`Line 49`), `Limpets` (`Prospector` and `Collector Limpets`, `Line 90`, `Lines 136–137`), `Boxel` (`Line 25`), `exclusion margin` (`Line 54`), and `hardpoint` (`Line 15`).
* **Rationale & Recommendation:** A fresh engineer without external game lore background cannot infer geometric shapes, module architectures, or boundary mechanics from slang or franchise proper nouns. Define every domain-specific term inline or remove unexplained proper nouns.

### [S6-comprehension-6] Scope & Traceability Disconnect Between Sections 2–8 and Milestone Stages 1–7 - Severity: Major
* **Reviewer Lens:** `egm-comprehension`
* **Affected Scope:** `Section 2` (`Line 23`), `Section 5` (`Line 59`), `Section 6` (`Line 81`), `Section 7` (`Lines 86, 91, 96`), `Section 8` (`Lines 101–104`), `Section 9` (`Lines 108–143`)
* **Discrepancy Description:** Major specified systems are scaled down without a scaling path or omitted from all seven milestone stages:
   - `Section 2` specifies `~400 Billion Systems` and `Section 8` specifies `~20,000 Bubble Systems`, while `Stage 5` delivers a `50-star cluster` (`Line 131`) and `Stage 7` mentions `"simulated bubble systems"` (`Line 141`) with no scaling path or placement of the Stage 1–4 station inside the Stage 5 cluster.
   - Features in `Sections 5–8` never appear in any Stage 1–7 deliverable or gate: `~40 Hulls`, `Thargoid encounters`, `Engineering`, `Fighter Bay` / `ship-launched fighter pilots`, `Fleet Carriers & System Colonization`, `Mission terminals` / `mission boards`, `Black Market stalls` / `Smuggling` scan rules, and 5 of Section 8's BGS states (`Civil War`, `Election`, `Outbreak`, `Expansion`, `Pirate Attack`).
* **Rationale & Recommendation:** Clarify which features belong to Stages 1–7 versus post-Stage-7 backlog, and document how the Stage 1–4 station and Stage 5 50-star cluster expand into the larger galaxy and Bubble.

### [S6-comprehension-7] Ambiguous Existing vs. Proposed Implementation Status - Severity: Major
* **Reviewer Lens:** `egm-comprehension`
* **Affected Scope:** `Technical Architecture Baseline` (`Lines 5–6`) vs. `Section 9` (`Lines 108–143`)
* **Discrepancy Description:** `Lines 5–6` state in present tense that `Vector3d` (`src/core/math/vector3d.gd`) and pure `RefCounted` simulation systems (`Stellar Forge`, `power/thermal loops`, `flight dynamics`, `BGS`) `"reside in src/core/"` and are `"verified via godot --headless -s res://tests/run_tests.gd"`, whereas `Section 9` treats those exact modules as deliverables across Stages 1–7.
* **Rationale & Recommendation:** A fresh reader cannot determine what already exists versus what must be implemented. Distinguish current baseline files from target architectural placement across Stages 1–7.

### [S6-comprehension-8] Unspecified Gameplay Mechanics, Module Dependencies & Verification Gaps Across Stages 3–7 - Severity: Major
* **Reviewer Lens:** `egm-comprehension`
* **Affected Scope:** `Section 1` (`Line 18`), `Section 4` (`Lines 49–54`), `Section 5` (`Lines 60–72`), `Section 6` (`Line 81`), `Section 7` (`Lines 88–95`), `Section 9` (`Lines 120–143`)
* **Discrepancy Description:** Multiple milestone gates depend on mechanics omitted from `Sections 1–8` or missing verification criteria:
   - **Stage 3 (`Lines 120–123`):** `Fuel Scoop`, `Heat Sink launchers`, `Limpet Controllers`, `FSS/DSS Scanners`, and `Weapons/Utility Mounts` are missing from `Section 5`'s module list (`Line 60`); `"module grades"` (`Lines 62, 137`) are undefined; `Ship Heat (%)` defines no `100%` threshold or damage curve; `WEP` (`"weapon capacitor cooling"`, `Line 65`) conflates capacitor energy with thermal cooling; `Arc Welder Multi-Tool` (`Line 72`) handles both fires and welding without explaining fire suppression; and `helmet seal` / suit O2 / visor breach mechanics (`Lines 18, 71, 122`) are unspecified.
   - **Stage 4 (`Lines 125–128`):** Assumes an `SRV bay` on the player ship (`Line 127`) despite Stages 1–3 using only a shuttle (`Cockpit, Engineering, Cargo, Airlock`, `Line 121`), with no SRV deployment or landing gear spec, and leaves Supercruise-to-Normal-Space drop rules and Normal Space fuel burn (`"zero-fuel coasting"`, `Line 49`) undefined.
   - **Stage 5 (`Lines 130–133`):** Introduces `"stellar corona Fuel Scooping"` with zero specification in `Sections 1–8` (no scoopable star classes, scoop module, or fuel tank capacity).
   - **Stage 6 (`Lines 135–138`):** Requires station `"outfits an upgraded module"` without an Outfitting service in `Section 6`; omits mechanics for `Sub-Surface Displacement`, `Deep-Core Seismic Cracking` (`"optimal yield band"`), `Refinery`, `FSS`, `DSS`, and `Exobiology`; and omits verification tests for `DSS`, `Exobiology`, `physicalized module outfitting`, and `EVA pirate boarding`.
   - **Stage 7 (`Lines 140–143`):** Requires hiring NPC crew, trading, outfitting, and switching owned hulls at the Shipyard without specifying currency/credits, save/persistence format, Crew Lounge, or Shipyard ship-switching interfaces.
* **Rationale & Recommendation:** Complete the cross-reference between milestone gates, required ship/station services, underlying game rules, and stage verification checks.

### [S6-comprehension-9] Zero-G Ship Docking & Station Spin-Matching Mechanics - Severity: Major
* **Reviewer Lens:** `egm-comprehension`
* **Affected Scope:** `Section 3` (`Line 38`), `Section 6` (`Lines 78–79`), `Stage 1` (`Line 112`), `Stage 2` (`Lines 117–118`)
* **Discrepancy Description:** `Section 3` (`Line 38`) prohibits arbitrary floor magnetism, while `Section 6` (`Line 78`) places docking bays inside `"0.0g–0.2g central docking cavities"` and `Stage 1` (`Line 112`) places a parked shuttle in a `0.0g` bay. The document never specifies what secures a docked ship on a `0.0g` pad inside a rotating station, how players `"step out of their ship hatch directly onto the pad"` (`Line 79`) in `0.0g`, or whether `FA ON` performs rotational spin-matching during Stage 2 docking/undocking (`Lines 117–118`).
* **Rationale & Recommendation:** Clarify docking pad attachment mechanics (e.g., mechanical clamps or landing gear magnetic locks), zero-G pad traversal, and station rotational spin-matching behavior.

### [S6-comprehension-10] Persistent Debug HUD vs. Early Stages & Stage 7 Polish - Severity: Nit
* **Reviewer Lens:** `egm-comprehension`
* **Affected Scope:** `Technical Architecture Baseline` (`Line 8`), `Stage 1` (`Line 113`), `Stage 7` (`Line 141`)
* **Discrepancy Description:** `Line 8` requires every playable stage to display `Ship Heat (%)` on the persistent `CanvasLayer` Debug HUD, yet Stage 1 starts on foot in a station and the Thermal Loop arrives in Stage 3. `Stage 7` also replaces debug visuals with final polish without clarifying whether the Debug HUD remains visible or becomes toggleable.
* **Rationale & Recommendation:** Clarify Debug HUD readout behavior before Stage 3 (e.g., `N/A` when unboarded or pre-Stage-3) and toggleability in Stage 7.

### [S6-comprehension-11] Greybox Color-Coding Coverage Gaps - Severity: Nit
* **Reviewer Lens:** `egm-comprehension`
* **Affected Scope:** `Technical Architecture Baseline` (`Line 7`), `Section 3` (`Line 39`), `Stage 4` (`Line 126`)
* **Discrepancy Description:** `Line 7` assigns debug colors only for `Orange = Zero-G`, `Blue = Centrifugal Gravity`, and `Green = Interactive`, leaving planetary gravity surfaces (`0.3g` moon), linear-thrust gravity decks, `"metallic ferrous deck plates"` (`Line 39`), and interactive controls inside gravity zones unspecified.
* **Rationale & Recommendation:** Extend or clarify the debug material convention for planetary/linear gravity and ferrous Mag-Boot surfaces.

### [S6-comprehension-12] 64-Bit Precision Claim at `10^13 m` & Multi-Star Frame Origin - Severity: Nit
* **Reviewer Lens:** `egm-comprehension`
* **Affected Scope:** `Section 2` (`Lines 23, 26`)
* **Discrepancy Description:** `Line 26` claims `System Frame` 64-bit `float` precision is `"accurate to sub-millimeter offsets across outer planetary orbits (10^13 m)"`. IEEE 754 64-bit `double` has a 53-bit significand, giving a ULP of `2^(43 - 52) ≈ 1.95 mm` at `10^13 m` (millimeter-scale, not `< 1 mm` sub-millimeter). `Line 26` also defines `System Frame` as `"Star-centered heliocentric coordinates"` without specifying primary star vs. system barycenter for `binary/trinary orbits` (`Line 23`).
* **Rationale & Recommendation:** Revise the precision claim to millimeter-scale (`~2 mm`) at `10^13 m` and define the `System Frame` origin for multi-star systems.

### [S6-comprehension-13] Normal Space Range & Hyperspace Arrival Phrasing - Severity: Nit
* **Reviewer Lens:** `egm-comprehension`
* **Affected Scope:** `Section 4` (`Lines 51, 54`)
* **Discrepancy Description:** `Line 51` describes Normal Space as `"Sub-kilometer combat"`, leaving unclear whether weapon ranges exceed 1 km or if sub-light combat was intended. `Line 54` states Hyperspace Jump ends `"smoothly in normal/supercruise arrival"`, leaving arrival mode ambiguous and omitting how the `"FSD tunnel"` streams the destination system without blocking or teleporting.
* **Rationale & Recommendation:** Clarify weapon engagement range / sub-light terminology and specify the exact arrival propulsion mode and system-generation handoff.

### [S6-comprehension-14] `8-pip` Capacitor Rules & Tram Coriolis Observation - Severity: Nit
* **Reviewer Lens:** `egm-comprehension`
* **Affected Scope:** `Section 5` (`Line 65`), `Stage 1` (`Line 112`)
* **Discrepancy Description:** `Line 65` specifies `"8-pip dynamic capacitor allocation"` across `SYS / ENG / WEP` without per-pool min/max caps or half-pip vs. whole-pip granularity. `Stage 1` (`Line 112`) expects observing Coriolis effects while riding the radial Mag-Lev tram, without stating whether the player can jump or release an object inside the tram to observe spinward/anti-spinward deflection (`Line 41`).
* **Rationale & Recommendation:** Specify capacitor pool bounds/granularity and how the player observes Coriolis deflection during the Stage 1 tram ride.
