# Project Aether — Antigravity Workspace Rules (Godot 4)

## Core Architecture Invariants
- **Perspective:** Strictly first-person by default (cockpit, walkable/floatable interiors, EVA, SRV) with a toggleable external Ship/SRV Vanity Camera suite that disables combat reticles and weapon firing locks when active. Zero fade-to-black teleports.
- **Coordinate Hygiene:** All astronomical/world coordinates MUST use 64-bit precision (`f64` / custom `Vector3d` structs in `src/core/math/`). Godot scene nodes (`Node3D`) and physics solvers MUST operate in grid-local or floating-origin 32-bit space (`Vector3`) to prevent rendering/physics jitter.
- **Nested Physics Grids:** Ships and rotating stations are independent local physics volumes (`Player -> Ship Grid -> Station Grid -> System Frame`). Gravity only comes from planetary mass, linear thrust, or centrifugal rotation (a = ω² r).
- **Greybox Mandate (Stages 1–6):** Use primitive `CSGBox3D`/`CSGCylinder3D`/`MeshInstance3D` collision meshes and color-coded `StandardMaterial3D` debug materials (Orange = Zero-G, Blue = Centrifugal Gravity, Green = Interactive). Do NOT build high-poly models or complex shaders until Stage 7.

## Godot 4 & Swarm Execution Rules
- **Gate Discipline:** Only implement the single Stage requested in the prompt. Never jump ahead to later stages.
- **Headless Separation:** Pure simulation logic (64-bit math, BGS, power/heat loops) must live in `src/core/` as `RefCounted` classes with zero scene-tree dependencies so they can be unit-tested cleanly.
- **Swarm Role Split:** When running in `/swarm`, assign separate workers to (1) `src/core/` headless math/simulation + unit tests, (2) `src/physics/` + `scenes/` Godot integration + debug HUD, and (3) require `@verifier` to execute the headless Godot test suite via CLI and confirm the playable scene loads with zero script errors before marking the gate complete.
- **Debug HUD:** Every stage must render an on-screen debug overlay (`CanvasLayer`) showing: Current Physics Grid ID, Local Gravity Vector (g), Local Velocity (m/s), and Ship Heat (%).
