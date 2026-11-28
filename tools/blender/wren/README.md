# Wren exterior — Blender build

`build_wren.py` builds the Wren (Small hull) exterior procedurally, bakes its procedural PBR materials to
a 4K texture set, and exports `assets/ships/wren/wren_hull.gltf`. The script is the source of truth: edit
it and re-run rather than hand-editing the exported files.

```sh
# Full build: model, 4K bake, glTF export, beauty renders into docs/art/wren/ (~30–40 min on a GTX 1070)
blender -b --factory-startup --python tools/blender/wren/build_wren.py -- --size 4096 --render

# Fast look-dev: procedural materials rendered directly, no bake / export
blender -b --factory-startup --python tools/blender/wren/build_wren.py -- --preview

# Then re-import in Godot so the glTF / textures are picked up
godot --headless --path . --import
```

## Fit to the game

- Geometry is authored in Godot `ShuttleGrid` space through `G()` (metres, +Y up, −Z forward), so the
  glTF sits on `ShuttleHull` with an identity transform.
- The shell wraps the walkable greybox rooms in `src/physics/shuttle_builder.gd` and never intrudes on
  them. Kept clear: the cockpit panes (the faceted canopy encloses them by ≥ 0.1 m), the aft airlock
  doorway (x ±1.15, y −1.55…1.25), the open-bottomed SRV bay keel and the sliding bay doors, the four
  landing-gear pads (which retract to y −1.75 inside the belly), the boarding-ramp hinge, and the plume
  anchors at (±4.55, −0.3, 8.1). The boresight line through the windscreen has no centre post.
- It is visual only. Collision, docking and landing still use the greybox colliders and
  `LandingModel.HULL_POINTS`; the nose reaches z −11.4 (gun muzzle), well inside the docking bay.

## Layout of the export

| Node                     | Material             | Notes                                                    |
| ------------------------ | -------------------- | -------------------------------------------------------- |
| `WrenHull`               | `WrenHull` (baked)   | ~60k tris; albedo, ORM (AO/rough/metal), normal, emission |
| `WrenCanopyGlass`        | `WrenCanopyGlass`    | alpha-blended, back-face culled, casts no shadow          |
| `WrenThrusterGlowPort/Stbd` | `WrenThrusterGlow` | combustion-chamber glow, driven by thrust at runtime      |

Godot generates mesh LODs on import. `src/physics/hull_skin_builder.gd` mounts the asset in Stage 7 and
hides the greybox exterior pods; `src/entities/hull_skin.gd` adds nav lights, strobes, nose floods, and
the thrust-driven engine glow.

## Materials

All surfaces are procedural Cycles node graphs baked into one atlas:

- **Hull paint** (off-white ceramic polymer, safety orange, gunmetal): tri-planar panel seams with
  per-panel tint and roughness variation, bevel-driven edge chipping to bare alloy, AO-driven cavity
  grime, vertical outgassing streaks, micro-roughness breakup, and heat discoloration on the aft nacelles.
- **Bare metals** (steel, dark anodised, radiator fins): brushed roughness streaks, cavity grime, edge
  highlights. The engine bells carry thermal oxide bands (straw → bronze → blue → dark) along the nozzle.
- **Dark composite / rubber / hazard paint / stencils**: scuffed edges and worn diagonal hazard stripes.
- **Emitters**: nav red/green, white strobes and floods, amber status lights.

Registration (`AE-0717`, `WREN`) and stencils are floating text decals, baked into the atlas.
