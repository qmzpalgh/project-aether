# Master Game Specification: Project Aether

## Technical Architecture Baseline
- **Engine:** Godot 4.7 (`Forward Plus` renderer, `config_version=5`).
- **Precision Strategy:** Standard Godot builds use 32-bit `Vector3` for `Node3D` transforms and Jolt/GodotPhysics solvers. All astronomical, orbital, and galactic positions use 64-bit `float` precision via `Vector3d` (`src/core/math/vector3d.gd`) and hierarchical frame conversions prior to projecting into grid-local or floating-origin 32-bit `Vector3`.
- **Headless Separation:** Pure simulation math, procedural Stellar Forge generation, power/thermal loops, flight dynamics, and Background Simulation (BGS) state machines reside in `src/core/` as `RefCounted` scripts with zero `SceneTree` dependencies, verified via `godot --headless -s res://tests/run_tests.gd`.
- **Greybox Mandate (Stages 1–6):** Stages 1 through 6 strictly use primitive `CSGBox3D`, `CSGCylinder3D`, and `MeshInstance3D` collision geometry with color-coded `StandardMaterial3D` materials (`Orange` = Zero-G, `Blue` = Centrifugal Gravity, `Green` = Interactive) before Stage 7 PBR/audio polish.
- **Debug HUD Invariant:** Every playable stage renders a persistent `CanvasLayer` telemetry overlay displaying Current Physics Grid ID, Local Gravity Vector (g), Local Velocity (m/s), and Ship Heat (%).

---

## Section 1: Perspective, Vanity Camera Suite & Diegetic UI
- **Strict First-Person Default:** The player never leaves continuous first-person perspective across cockpit flight, walkable/floatable ship interiors, zero-G EVA, station concourses, and Surface Reconnaissance Vehicle (SRV) driving. Transitions between seat, interior deck, airlock, tram, and cockpit use physical animations and continuous camera handoffs with **zero fade-to-black teleports**.
- **Ship & SRV Vanity Camera Suite:** A toggleable external camera suite provides fixed hull-mounted cinematic angles (wingtip, dorsal spine, landing gear, thruster exhaust, SRV wheel-well) and a bounded free-flying camera drone for inspection and screenshots.
  - **Combat Lockout Invariant:** While the Vanity Camera Suite is active, all combat reticles, gimbal/turret targeting locks, and weapon/hardpoint firing triggers are strictly disabled so external cameras provide zero tactical advantage.
- **Diegetic Cockpit MFDs & Helmet Visor HUD:**
  - In cockpit/SRV seats, flight telemetry, radar/scanner globe, power distributor pips, module integrity, thermal gauge, target holo-display, and comms/navigation menus render onto physical 3D Multi-Function Displays (MFDs) and canopy holographic projectors.
  - On foot and during EVA, suit oxygen/power, mag-boot latch status, local gravity readout, visor integrity, and tool telemetry project onto the helmet visor with atmospheric refraction/frost/crack feedback when breached.

---

## Section 2: Stellar Forge, 1:1 Milky Way & 64-Bit Hierarchical Coordinates
- **1:1 Milky Way Scale (~400 Billion Systems):** Deterministic procedural synthesis ("Stellar Forge") seeds galactic sectors, stellar mass distributions, spectral classes (`O, B, A, F, G, K, M`, white dwarfs, neutron stars, black holes), binary/trinary orbits, planetary accretion, rings, and geological composition from a master galaxy seed.
- **64-Bit Hierarchical Coordinate Frames:**
  1. **Galactic Boxel Frame:** Hierarchical spatial octree / boxel grid addressing ~400B star systems in light-years (`ly`) and sector coordinates without floating-point overflow.
  2. **System Frame (`Vector3d`):** Star-centered 64-bit heliocentric coordinates in meters (`m`) accurate to sub-millimeter offsets across outer planetary orbits (`10^13 m`).
  3. **Local Instance Frame (Floating Origin `Vector3`):** Active 32-bit Godot physics/rendering volume centered dynamically near the player/ship/station (`re-centering` whenever distance from local origin exceeds threshold), eliminating vertex jitter and physics tunneling.
- **Procedural Astrophysics & Planetary Terrain LOD:**
  - Analytic Keplerian orbital rails for stars, planets, moons, and stations.
  - Seamless GPU quadtree/clipmap spherical terrain LOD streaming from orbital supercruise altitude down to meter-scale boulders, craters, canyons, and biological outcrops without loading screens or orbital cutscenes.

---

## Section 3: Nested Local Physics Grids & Gravity Model
- **Physics Grid Hierarchy (`Player -> Ship Grid -> Station Grid -> System Frame`):**
  - Every ship interior, SRV bay, and rotating station operates as an independent local physics simulation volume with its own local gravity solver and collision geometry.
  - Entities entering or exiting airlocks, hangars, or landing pads cleanly transform position and relative velocity across grid boundaries (`local_to_grid` / `grid_to_local`) while preserving linear and angular momentum.
- **Gravity Sources (No Arbitrary "Floor Magnetism"):**
  1. **Zero-G (0.0g):** Free-floating 6-DoF movement powered by EVA suit cold-gas thrusters (`W/A/S/D/Space/Ctrl` + `Q/E` roll). Toggleable **Mag-Boots** magnetically snap the player to metallic ferrous deck plates when within surface contact range.
  2. **Centrifugal Spin-Gravity ($a = \omega^2 r$):** Rotating ring/cylinder stations generate radial outward apparent gravity proportional to angular velocity squared and radial distance from the spin axis (`0.0g` at central docking hub transitioning smoothly along radial spokes to `1.0g` in the outer habitation ring).
     - **Coriolis Effects:** Moving bodies inside a rotating station grid experience velocity-dependent Coriolis acceleration ($\mathbf{a}_c = -2\boldsymbol{\omega} \times \mathbf{v}_{\text{rel}}$) and spinward/anti-spinward trajectory deflection when jumping or floating off decks.
  3. **Planetary & Linear-Thrust Gravity:** Surface/orbital gravitational acceleration ($g = GM/r^2$) and sustained ship thruster acceleration produce genuine apparent gravity inside uncompensated ship interiors (securing crew or loose cargo against acceleration vectors).

---

## Section 4: 6-DoF Newtonian Flight Model & 3-Tier Propulsion
- **6-DoF Newtonian Flight:** Independent translational thrusters (fore/aft, lateral port/starboard, vertical heave) and rotational RCS (pitch, yaw, roll) governed by ship mass, thruster placement, and rotational inertia tensor.
  - **Flight Assist ON (FA ON):** Fly-by-wire counter-thrust stabilizes rotation and damps drift vector toward cockpit heading up to thruster envelope limits.
  - **Flight Assist OFF (FA OFF):** Pure Newtonian inertia; ships maintain velocity and angular momentum indefinitely until counter-thrust is applied, enabling decoupled strafing, reverski maneuvers, and zero-fuel coasting.
- **3-Tier Propulsion Architecture:**
  1. **Normal Space (`m/s`):** Sub-kilometer combat, docking, canyon skimming, asteroid maneuvering, and EVA staging with boost capacitors.
  2. **Supercruise (`c` multiples):** Frame-Shift Drive (FSD) compression within a star system (`0.1c` to `>2000c`), dynamically governed by **gravity-well braking** (proximity to stars, gas giants, and moons limits max cruise velocity and deceleration curve).
     - **Supercruise Overcharge (SCO):** Manual overdrive mode surging speed and acceleration out of deep gravity wells at the cost of rapid thermal buildup, high fuel burn, and rotational control buffeting.
  3. **Hyperspace Jump:** High-energy inter-system FSD tunnel locked onto target star system mass coordinates, consuming fuel proportional to jump distance and hull mass, ending smoothly in normal/supercruise arrival at the primary star's exclusion margin.

---

## Section 5: Modular Ship Architecture, Walkable Interiors & Physical Damage Control
- **Modular Fleet (~40 Hulls):** Spanning **Small**, **Medium**, and **Large** landing pads across multi-role, combat, exploration, freight, and mining classes.
- **Physicalized Outfitting & Walkable Interiors:** Internal module slots (Power Plant, Thrusters, FSD, Life Support, Power Distributor, Cargo Racks, Shield Generator, Hull Reinforcement, Refinery, SRV Hangar, Fighter Bay) correspond directly to physical rooms and equipment bays inside the ship:
  - **Cockpit / Bridge:** Pilot & multicrew stations with live MFDs and canopy glass.
  - **Engineering Bay:** Walkable reactor core, radiator manifolds, FSD housing, and power routing conduits reflecting actual outfitted module grades.
  - **Cargo Hold:** Physicalized canister/pallet racks scaling dynamically with manifested cargo tonnage.
  - **Airlock & Suit Armory:** Pressurization chamber, EVA thruster recharge cradle, mag-boot rack, and multi-tool/weapon lockers.
- **Power Distributor Pips (`SYS` / `ENG` / `WEP`):** 8-pip dynamic capacitor allocation governing shield recharge/resistance (`SYS`), thruster boost/top speed (`ENG`), and weapon capacitor cooling (`WEP`).
- **Thermal Loop & Silent Running:**
  - Every active module generates Watts of heat into the hull thermal sink; open radiator vents radiate heat into space (producing detectable IR signature).
  - **Silent Running** closes radiator vents, hiding thermal signature from enemy sensors to evade scans/locks while rapidly trapping heat inside the ship until vents reopen or Heat Sink launchers are deployed.
- **In-Flight Physical Damage Control:** Combat, overheating, or collision damage causes localized interior hazards:
  - **Electrical/Coolant Fires:** Deplete interior O2 and escalate ship heat until extinguished or vented.
  - **Hull Breaches:** Vent interior atmosphere with directional suction forces and audio depressurization, requiring helmet seal and structural patching.
  - **Arc Welder Multi-Tool:** Players leave the seat (or dispatch crew) to physically traverse the interior, extinguish fires, and weld damaged module casings and hull fractures in real time.

---

## Section 6: Seamless 1:1 Station Interiors
- **Zero-Teleport Continuous Traversal:** Stations (Coriolis, Orbis rotating rings, Ocellus, and Asteroid bases) exist as full 1:1 navigable physical spaces:
  - **Docking Bays / Hangars:** Ships land inside rotating zero-to-low-g central docking cavities (`0.0g`–`0.2g` depending on bay offset).
  - **Airlock & Zero-G Hub:** Players step out of their ship hatch directly onto the pad or float across central zero-G transfer corridors.
  - **Spoke Mag-Lev Tram:** Vertical/radial transit cars ride the rotating station spokes from the `0.0g` hub outward to the `1.0g` outer ring, smoothly ramping centrifugal gravity along the ride.
  - **Outer Ring Concourse:** Walkable `1.0g` social and commercial hubs featuring Vista bars overlooking docking bays, Shipyard viewing catwalks looking down onto parked player ships, Mission terminals, Black Market stalls, and animated Cargo Docks.

---

## Section 7: Sandbox Careers
- **Combat, Piracy & Zero-G EVA Ship Boarding:** Bounty hunting, conflict zones, alien Thargoid encounters, cargo-hatch breaking, disabling drives/power plants on derelict or crippled ships, breaching enemy airlocks via EVA, and fighting through enemy ship grids to commandeer cargo or data cores.
- **3-Tier Mining with Limpets:**
  1. **Surface Laser Mining:** Thermal abrasion of asteroid surfaces.
  2. **Sub-Surface Displacement:** Timed drill missiles extracting deep mineral pockets.
  3. **Deep-Core Seismic Cracking:** Scanning fissures, planting timed seismic charges within optimal yield band, detonating asteroids apart, and collecting exposed cores via **Prospector** and **Collector Limpets** feeding the onboard physical Refinery.
- **Trading & Smuggling:** Dynamic commodity supply/demand arbitrage across station economies; smuggling contraband via cold-running / Silent Running approaches through station mail-slots before security scans complete.
- **Exploration (FSS / DSS + SRV + On-Foot Exobiology):**
  - **Full Spectrum System (FSS) Scanner** for non-visual orbital body discovery and signal triangulation.
  - **Detailed Surface Scanner (DSS)** probe launches mapping planetary hotspots.
  - **Deployable SRV** for rugged low-gravity surface prospecting and **On-Foot Exobiology** genetic sampling across diverse planetary biomes.
- **Engineering:** Material gathering and blueprint modifications at specialist workshops altering mass, thermal efficiency, FSD range, and weapon experimental effects.

---

## Section 8: Offline Background Simulation (BGS), Crew & Fleet Progression
- **Offline Background Simulation (~20,000 Bubble Systems):** Pure deterministic/offline simulation ticking system factions, influence percentages, security levels, and economic markets in response to player trade, combat, bounty turn-ins, smuggling, and missions.
  - **Dynamic System States:** `Boom`, `Bust`, `War` / `Civil War`, `Election`, `Lockdown`, `Famine`, `Outbreak`, `Expansion`, and `Pirate Attack`, dynamically altering station traffic, security patrols, market prices, and mission boards.
- **NPC Crewmates:** Hirable cockpit co-pilots, ship-launched fighter pilots, and onboard engineers capable of holding ship attitude, operating turrets, or performing interior fire suppression and damage control while the player pilots or conducts EVA.
- **Fleet Carriers & System Colonization:** Player-owned mobile capital hubs with jump capability, shipyard/outfitting services, and commodity markets, plus long-term orbital/surface colony construction expanding inhabited space.

---

## Section 9: Minimum Play-Testable Milestone Gates (Stages 1–7)

### Stage 1: Nested Physics Grids & Gravity Transitions
- **Deliverable:** Greybox rotating ring station (`1.0g` outer ring, radial spoke Mag-Lev tram, `0.0g` central docking hub) and a parked greybox shuttle ship grid.
- **Gameplay Gate:** Player starts on foot in the `1.0g` ring concourse, rides the spoke tram continuously into the `0.0g` hub (observing smooth centrifugal gravity drop and Coriolis effects), floats out into the zero-G bay with EVA thrusters, toggles mag-boots onto deck plates, and enters the parked shuttle's independent physics grid without teleports.
- **Verification:** Headless `src/core/` centrifugal/grid math tests pass; scene loads with zero errors; Debug HUD reports live Grid ID transitions (`StationRing -> SpokeTram -> ZeroGHub -> ShuttleGrid`) and `1.0g -> 0.0g` readout.

### Stage 2: 6-DoF Newtonian Flight & Docking
- **Deliverable:** Seated cockpit controller inside the shuttle, full 6-DoF Newtonian thruster physics with `FA ON`/`FA OFF` toggle, diegetic MFD flight readouts, and the external Ship Vanity Camera suite (disabling combat reticles/firing locks when active).
- **Gameplay Gate:** Player walks into cockpit, sits seamlessly, powers thrusters, undocks from the `0.0g` bay inside the rotating station, flies manually outside the rotating station frame, toggles `FA OFF` for decoupled flight, inspects ship via Vanity Cam, and cleanly re-docks inside the rotating station bay.
- **Verification:** Headless flight/FA/camera-lock unit tests pass; docking/undocking grid handoff preserves relative momentum with zero jitter.

### Stage 3: Ship Systems, Thermal Loop & Physical Damage Control
- **Deliverable:** Functional Power Distributor (`SYS`/`ENG`/`WEP`), Thermal Loop + radiator vents + Silent Running, physicalized ship interior bays (Cockpit, Engineering, Cargo, Airlock), and interactive damage hazards (interior fires, hull breaches with suction, arc welder repair multi-tool).
- **Gameplay Gate:** Player toggles Silent Running to trap heat until thermal warnings trigger, endures simulated weapon/heat damage causing an interior fire and hull breach, leaves the cockpit seat while in flight, seals helmet, repairs the breach and damaged Engineering reactor with the arc welder, and vents/cools the ship.
- **Verification:** Headless power-pip, thermal equilibrium, and breach/repair state-machine unit tests pass; Debug HUD tracks live Ship Heat (%).

### Stage 4: 64-Bit Star System, Supercruise/SCO & Planetary Landing
- **Deliverable:** Complete 64-bit `Vector3d` star system (`System Frame`) with floating-origin re-centering, Supercruise propulsion with gravity-well braking + SCO overdrive, seamless GPU quadtree LOD moon (`0.3g`), and deployable first-person SRV with SRV Vanity Cam.
- **Gameplay Gate:** Player undocks from station, enters Supercruise, engages SCO to break orbital gravity well, approaches and seamlessly descends onto a `0.3g` moon surface without loading screens, lands, walks to the SRV bay, deploys the SRV in first-person, and drives across terrain with `0.3g` suspension physics and SRV Vanity Cam.
- **Verification:** Headless 64-bit coordinate re-centering, Keplerian rail, and Supercruise gravity-well curve tests pass; zero floating-point jitter on moon surface `1 AU` from origin.

### Stage 5: 3D Galaxy Map, Hyperspace Jumps & Stellar Forge
- **Deliverable:** Interactive 3D Galaxy Map, procedural Stellar Forge generator producing a playable 50-star cluster with varied spectral classes and orbital layouts, Hyperspace jump sequence, and stellar corona Fuel Scooping.
- **Gameplay Gate:** Player opens 3D Galaxy Map, plots route across the 50-star procedural cluster, charges FSD, executes seamless Hyperspace jump arriving at target star, skims corona to Fuel Scoop while balancing thermal buildup, and continues multi-hop exploration.
- **Verification:** Headless Stellar Forge determinism tests (identical seed yields identical 50-star cluster properties) and fuel-consumption/jump-range unit tests pass.

### Stage 6: Core Sandbox Careers
- **Deliverable:** End-to-end greybox loops for (a) Zero-G pirate ship disabling & EVA boarding, (b) 3-tier asteroid mining (Laser, Sub-Surface, Deep-Core) + Prospector/Collector Limpets + Refinery, (c) FSS/DSS planetary scanning + On-Foot Exobiology sampling, and (d) Station concourse commodity trading & physicalized module outfitting.
- **Gameplay Gate:** Player mines a Deep-Core asteroid with limpets, sells yield at the station concourse market, outfits an upgraded module reflected physically in Engineering, scans a system via FSS/DSS to sample Exobiology on a moon, and disables/boards a pirate ship via zero-G EVA.
- **Verification:** Headless economy, refinery, FSS signal, and mining yield unit tests pass; all four career loops playable end-to-end in greybox scenes.

### Stage 7: Offline BGS, Multi-Ship Roster, NPC Crew & Polish Pass
- **Deliverable:** Offline BGS state machine across simulated bubble systems (`Boom`, `Bust`, `War`, `Lockdown`, `Famine`), multi-ship ownership/docking roster, functional NPC crewmates (pilot/turret/damage control), and full PBR materials, lighting, VFX, and spatial audio pass replacing greybox debug visuals.
- **Gameplay Gate:** Player trades/fights to shift a system's BGS state (e.g., triggering `Boom` or `War`), hires an NPC crewmate who maintains flight vector or suppresses interior fires during combat, switches owned hulls at the Shipyard, and experiences polished PBR/audio presentation across all grids.
- **Verification:** Headless BGS transition, faction influence, and multi-ship roster persistence tests pass; full regression run of all Stages 1–7 headless test suites exits `0`.
