# Future Roadmap: Project Aether (Post-Vertical-Slice Milestones)

This document holds milestones and endgame systems deferred beyond the completed Stages 1–6 and the active Stage 7 milestone in [SPEC.md](SPEC.md). None of the features below are active deliverables until they are promoted into `SPEC.md`; Post-Stage-7 work MUST NOT start until Stage 7 passes its headless unit and scene checks per `AGENTS.md` Gate Discipline.

## Deferred Vertical-Slice Mechanics (Post-Stage-4)

- **Supercruise Overcharge (SCO):** Manual overdrive mode surging Supercruise speed and acceleration out of deep gravity wells at the cost of thermal buildup, high fuel burn, and rotational control buffeting.
- **Auto-Docking Autopilot:** A docking computer that flies the shuttle into the rotating station bay and onto its pad. It must be a distinct mode that owns the controls while engaged, rather than a second stabilization layer competing with Flight Assist. (Stage 3's Drift Hold / Attitude Hold autopilot was prototyped and removed for that reason; Flight Assist alone governs an unattended ship.)
- **Coupled Atmosphere, Fire & Suction Hazards:** Multi-compartment ship O2 tracking, electrical/coolant fires depleting cabin O2 and escalating hull heat, directional hull-breach vacuum suction forces on unlatched crew, and helmet O2 depletion timers.
- **Expanded Cockpit & Visor Presentation:** Full cockpit scanner globes, target holo-displays, canopy projectors, comms/navigation MFD menus, visor breach distortion/frost/crack shaders, depressurization audio cues, and decorative station observation lounges / animated cargo docks.

## Polish Backlog

Play-test findings on completed stages, tracked separately from feature milestones. Nothing here blocks a gate; each item is fixed only when explicitly scheduled (default: the Stage 7 polish pass). Causes are suspected, not yet confirmed.

| ID | Area | Found | Observation | Suspected cause / where to look | Status |
|---|---|---|---|---|---|
| P-01 | Moon terrain LOD | Stage 4b | LOD changes pop visibly. | Four children swap in at once with no geomorph or cross-fade (`PlanetTerrainView._visit`). | Done (Stage 7) |
| P-02 | Moon from orbit | Stage 4b | The planet looks completely smooth from orbit, then terrain pops in up close. | Untextured sphere proxy above 600 km, then coarse chunks whose vertex normals and colors cannot carry sub-cell relief (`CelestialView`, `PlanetTerrainView`). | Done (Stage 7) |
| P-03 | Moon terrain variety | Stage 4b | Close-up terrain looks really good, but medium ranges show noticeable repetition. | Four fixed crater scales sharing one profile, with no regional variation in density or type (`PlanetTerrain.height_at`). | Done (Stage 7) |

## Post-Stage-7 Backlog

- **Modular Fleet Scale (~40 Hulls):** Spanning Small, Medium, and Large landing pads across multi-role, combat, exploration, freight, and mining classes with configurable Cargo Hold racks and outfitted Engineering module grades.
- **Station Architectural Variants:** Rotating polyhedral, spherical, and Asteroid station interiors alongside recessed outer-ring shipyard hangars.
- **Ship-Launched Fighter Bays & Engineering Workshops:** Internal Fighter Bay deployment with NPC fighter pilots, plus material gathering, blueprint modifications, and specialized weapon modifiers.
- **Hostile Alien Encounters & Additional BGS States:** Alien combat encounters and expanded faction states (`Civil War`, `Election`, `Outbreak`, `Expansion`, `Pirate Attack`).
- **Fleet Carriers & System Colonization:** Player-owned mobile capital hubs with jump capability, shipyard/outfitting services, and commodity markets, plus orbital and surface colony construction expanding inhabited space.
