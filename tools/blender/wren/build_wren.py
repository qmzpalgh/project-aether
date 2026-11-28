"""Procedural build of the Wren (Small hull) exterior: hard-surface model, procedural PBR, bake, glTF export.

Run headless from the repository root:

    blender -b --factory-startup --python tools/blender/wren/build_wren.py -- [--size 4096] [--preview] [--render]

All geometry is authored in Godot ShuttleGrid space (metres, +Y up, -Z forward) through `G()`, so the
exported glTF drops onto `ShuttleHull` with an identity transform and wraps the existing walkable greybox
volumes in `src/physics/shuttle_builder.gd`. The shell never intrudes on those rooms, the canopy panes,
the aft airlock doorway, the SRV bay opening, the landing-gear pads, or the plume anchors.

Outputs (under assets/ships/wren/):
    wren_hull.gltf / .bin           game mesh: baked hull + canopy glass + two thruster-glow meshes
    textures/wren_hull_*.png        4K albedo, ORM (AO / roughness / metallic), tangent normal, emission
and beauty renders under docs/art/wren/ with --render.
"""

import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
OUT_DIR = os.path.join(ROOT, "assets", "ships", "wren")
TEX_DIR = os.path.join(OUT_DIR, "textures")
RENDER_DIR = os.path.join(ROOT, "docs", "art", "wren")

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
BAKE_SIZE = int(argv[argv.index("--size") + 1]) if "--size" in argv else 4096
PREVIEW = "--preview" in argv
RENDER = "--render" in argv or PREVIEW
SAVE_BLEND = "--save-blend" in argv


# ----------------------------------------------------------------------------------------------------
# Coordinate helpers (Godot ShuttleGrid -> Blender)
# ----------------------------------------------------------------------------------------------------

def G(x, y, z):
    """Godot (x, y, z) -> Blender (x, -z, y). glTF +Y-up export maps it straight back."""
    return Vector((x, -z, y))


def GV(v):
    return G(v[0], v[1], v[2])


def mirror_x(fn):
    """Call fn(side) for port (-1) and starboard (+1)."""
    for side in (-1.0, 1.0):
        fn(side)


# ----------------------------------------------------------------------------------------------------
# Scene setup
# ----------------------------------------------------------------------------------------------------

def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.render.engine = "CYCLES"
    prefs = bpy.context.preferences.addons["cycles"].preferences
    for kind in ("OPTIX", "CUDA"):
        try:
            prefs.compute_device_type = kind
            prefs.refresh_devices()
            gpus = [d for d in prefs.devices if d.type != "CPU"]
            if gpus:
                for d in prefs.devices:
                    d.use = d.type != "CPU"
                scene.cycles.device = "GPU"
                break
        except TypeError:
            continue
    print("[wren] cycles device:", scene.cycles.device)
    return scene


COLLECTIONS = {}


def coll(name):
    if name not in COLLECTIONS:
        c = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(c)
        COLLECTIONS[name] = c
    return COLLECTIONS[name]


PARTS = []  # (object, kind) kind in {"hull", "glass", "glow"}


def new_object(name, mesh, mat, kind="hull"):
    obj = bpy.data.objects.new(name, mesh)
    coll("Wren").objects.link(obj)
    if mat is not None:
        obj.data.materials.append(mat)
    PARTS.append((obj, kind))
    return obj


def finish_mesh(bm, name):
    me = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    return me


def add_bevel(obj, width=0.03, segments=2, angle=30.0, harden=True):
    mod = obj.modifiers.new("Bevel", "BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.angle_limit = math.radians(angle)
    mod.harden_normals = harden
    mod.miter_outer = "MITER_ARC"
    mod.use_clamp_overlap = True
    wn = obj.modifiers.new("WeightedNormal", "WEIGHTED_NORMAL")
    wn.keep_sharp = True
    wn.mode = "FACE_AREA"
    return obj


# ----------------------------------------------------------------------------------------------------
# Primitive builders (all inputs in Godot space)
# ----------------------------------------------------------------------------------------------------

def box(name, center, size, mat, bevel=0.025, segments=2, kind="hull"):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    sx, sy, sz = size
    # Godot size (x, y, z) -> Blender scale (x, z, y)
    bmesh.ops.scale(bm, vec=Vector((sx, sz, sy)), verts=bm.verts)
    bmesh.ops.translate(bm, vec=GV(center), verts=bm.verts)
    obj = new_object(name, finish_mesh(bm, name), mat, kind)
    if bevel > 0.0:
        add_bevel(obj, min(bevel, min(size) * 0.45), segments)
    return obj


def bar(name, p0, p1, thickness, mat, up=(0.0, 1.0, 0.0), bevel=0.012, depth=None):
    """Rectangular strut from p0 to p1 (Godot space)."""
    a, b = GV(p0), GV(p1)
    axis = b - a
    length = axis.length
    fwd = axis.normalized()
    upv = GV(up)
    if abs(fwd.dot(upv.normalized())) > 0.95:
        upv = GV((1.0, 0.0, 0.0)) if abs(fwd.dot(GV((1.0, 0.0, 0.0)))) < 0.95 else GV((0.0, 0.0, 1.0))
    side = fwd.cross(upv).normalized()
    upn = side.cross(fwd).normalized()
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    d = depth if depth is not None else thickness
    bmesh.ops.scale(bm, vec=Vector((thickness, length, d)), verts=bm.verts)
    rot = Matrix((side, fwd, upn)).transposed().to_4x4()
    bmesh.ops.transform(bm, matrix=rot, verts=bm.verts)
    bmesh.ops.translate(bm, vec=(a + b) * 0.5, verts=bm.verts)
    obj = new_object(name, finish_mesh(bm, name), mat)
    if bevel > 0.0:
        add_bevel(obj, min(bevel, thickness * 0.4, d * 0.4), 2)
    return obj


def prism(name, profile, z0, z1, mat, bevel=0.03, segments=2, caps=(True, True), kind="hull"):
    """Extrude a closed Godot-space XY profile (CCW seen from +Z) from z0 to z1."""
    return loft(name, [(z0, profile), (z1, profile)], mat, bevel, segments, caps, kind)


def loft(name, sections, mat, bevel=0.03, segments=2, caps=(True, True), kind="hull"):
    """Connect same-count XY profiles placed at successive Godot z values."""
    bm = bmesh.new()
    rings = []
    for z, prof in sections:
        rings.append([bm.verts.new(G(x, y, z)) for (x, y) in prof])
    n = len(sections[0][1])
    for r in range(len(rings) - 1):
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((rings[r][i], rings[r][j], rings[r + 1][j], rings[r + 1][i]))
    if caps[0]:
        bm.faces.new(list(reversed(rings[0])))
    if caps[1]:
        bm.faces.new(rings[-1])
    if caps[0] and caps[1]:
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    else:
        bm.normal_update()
        for (z, prof), f in zip([sections[0]] * len(bm.faces), list(bm.faces)):
            c = f.calc_center_median()
            cx = sum(p[0] for p in prof) / len(prof)
            cy = sum(p[1] for p in prof) / len(prof)
            axis_pt = Vector((cx, c.y, cy))  # Blender: Godot z -> -y, so keep the face's own y
            if f.normal.dot(c - axis_pt) < 0.0:
                f.normal_flip()
    obj = new_object(name, finish_mesh(bm, name), mat, kind)
    if bevel > 0.0:
        add_bevel(obj, bevel, segments)
    return obj


def boolean_cut(obj, center, size):
    """Exact boolean difference with a hidden box cutter (applied with the other modifiers on join)."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector((size[0], size[2], size[1])), verts=bm.verts)
    bmesh.ops.translate(bm, vec=GV(center), verts=bm.verts)
    cutter = bpy.data.objects.new(obj.name + "_Cutter", finish_mesh(bm, obj.name + "_Cutter"))
    coll("Cutters").objects.link(cutter)
    cutter.hide_render = True
    cutter.hide_viewport = True
    mod = obj.modifiers.new("Cut", "BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.solver = "EXACT"
    mod.object = cutter
    # Boolean must evaluate before bevel / weighted normal.
    while obj.modifiers[0] != mod:
        bpy.context.view_layer.objects.active = obj
        with bpy.context.temp_override(object=obj):
            bpy.ops.object.modifier_move_up(modifier=mod.name)
    return obj


def chamfer_rect(hw, top, bottom, ct, cb, cx=0.0):
    """Symmetric chamfered rectangle profile (CCW seen from +Z / behind the ship)."""
    return [
        (cx - hw + cb, bottom), (cx + hw - cb, bottom), (cx + hw, bottom + cb),
        (cx + hw, top - ct), (cx + hw - ct, top), (cx - hw + ct, top),
        (cx - hw, top - ct), (cx - hw, bottom + cb),
    ]


def lathe(name, center, profile, mat, segments=40, kind="hull", smooth=True):
    """Revolve Godot-space (radius, z) profile around the Godot Z axis through center (x, y)."""
    cx, cy = center
    bm = bmesh.new()
    rings = []
    for r, z in profile:
        ring = []
        for s in range(segments):
            t = 2.0 * math.pi * s / segments
            ring.append(bm.verts.new(G(cx + r * math.cos(t), cy + r * math.sin(t), z)))
        rings.append(ring)
    for k in range(len(rings) - 1):
        for s in range(segments):
            t = (s + 1) % segments
            bm.faces.new((rings[k][s], rings[k][t], rings[k + 1][t], rings[k + 1][s]))
    # Winding makes normals face +radial where the profile advances along +z and inward where it returns,
    # so bells / dishes shade correctly on both skins without recalculation.
    for f in bm.faces:
        f.smooth = smooth
    obj = new_object(name, finish_mesh(bm, name), mat, kind)
    return obj


def cylinder(name, p0, p1, radius, mat, verts=16, bevel=0.01, radius1=None):
    a, b = GV(p0), GV(p1)
    axis = b - a
    bm = bmesh.new()
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=verts, radius1=radius,
        radius2=radius if radius1 is None else radius1, depth=axis.length,
    )
    rot = Vector((0.0, 0.0, 1.0)).rotation_difference(axis.normalized()).to_matrix().to_4x4()
    bmesh.ops.transform(bm, matrix=rot, verts=bm.verts)
    bmesh.ops.translate(bm, vec=(a + b) * 0.5, verts=bm.verts)
    for f in bm.faces:
        f.smooth = len(f.verts) == 4
    obj = new_object(name, finish_mesh(bm, name), mat)
    if bevel > 0.0:
        add_bevel(obj, bevel, 1, angle=60.0)
    return obj


def sphere(name, center, radius, mat, scale=(1.0, 1.0, 1.0), kind="hull"):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=12, radius=radius)
    bmesh.ops.scale(bm, vec=Vector((scale[0], scale[2], scale[1])), verts=bm.verts)
    bmesh.ops.translate(bm, vec=GV(center), verts=bm.verts)
    for f in bm.faces:
        f.smooth = True
    return new_object(name, finish_mesh(bm, name), mat, kind)


def text_decal(name, body, origin, right, up, height, mat, extrude=0.0015):
    """Floating text decal in the plane spanned by right/up (Godot space), offset slightly off-surface."""
    curve = bpy.data.curves.new(name + "_curve", "FONT")
    curve.body = body
    curve.size = height
    curve.align_x = "CENTER"
    curve.align_y = "CENTER"
    curve.extrude = extrude
    curve.space_character = 1.08
    tmp = bpy.data.objects.new(name + "_tmp", curve)
    bpy.context.scene.collection.objects.link(tmp)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(tmp.evaluated_get(dg))
    bpy.data.objects.remove(tmp)
    bpy.data.curves.remove(curve)
    r, u = GV(right).normalized(), GV(up).normalized()
    n = r.cross(u).normalized()
    m = Matrix((r, u, n)).transposed().to_4x4()
    m.translation = GV(origin)
    me.transform(m)
    return new_object(name, me, mat)


# ----------------------------------------------------------------------------------------------------
# Procedural PBR materials
# ----------------------------------------------------------------------------------------------------

class MatBuilder:
    """Node-graph helper. Every material exposes base / metal / rough / emit / normal sockets so the
    bake can route each channel through an Emission shader (metallic-safe albedo bake)."""

    def __init__(self, name):
        self.mat = bpy.data.materials.new(name)
        self.mat.use_nodes = True
        self.nt = self.mat.node_tree
        self.nt.nodes.clear()
        self.out = self.node("ShaderNodeOutputMaterial", (1400, 0))
        self.bsdf = self.node("ShaderNodeBsdfPrincipled", (1100, 0))
        self.emit_sh = self.node("ShaderNodeEmission", (1100, -500))
        self.bake_img = self.node("ShaderNodeTexImage", (1100, 500))
        self.channels = {}
        self._coords = None
        self._normal_os = None

    def node(self, kind, loc=(0, 0), **props):
        n = self.nt.nodes.new(kind)
        n.location = loc
        for k, v in props.items():
            setattr(n, k, v)
        return n

    def link(self, a, b):
        self.nt.links.new(a, b)

    def value(self, v):
        n = self.node("ShaderNodeValue")
        n.outputs[0].default_value = v
        return n.outputs[0]

    def rgb(self, c):
        n = self.node("ShaderNodeRGB")
        n.outputs[0].default_value = (c[0], c[1], c[2], 1.0)
        return n.outputs[0]

    def math(self, op, a, b=None, clamp=False):
        n = self.node("ShaderNodeMath", operation=op, use_clamp=clamp)
        self._feed(n.inputs[0], a)
        if b is not None:
            self._feed(n.inputs[1], b)
        return n.outputs[0]

    def vmath(self, op, a, b=None):
        n = self.node("ShaderNodeVectorMath", operation=op)
        self._feed(n.inputs[0], a)
        if b is not None:
            self._feed(n.inputs[1], b)
        return n.outputs["Value"] if op in ("DOT_PRODUCT", "LENGTH", "DISTANCE") else n.outputs["Vector"]

    def _feed(self, socket, v):
        if isinstance(v, bpy.types.NodeSocket):
            self.link(v, socket)
        elif isinstance(v, (tuple, list)):
            socket.default_value = tuple(v) if len(socket.default_value) == len(v) else (*v, 1.0)
        else:
            socket.default_value = v

    def mix(self, fac, a, b, blend="MIX"):
        n = self.node("ShaderNodeMix", data_type="RGBA", blend_type=blend, clamp_factor=True)
        self._feed(n.inputs["Factor"], fac)
        ins = [s for s in n.inputs if s.type == "RGBA"]
        self._feed(ins[0], a)
        self._feed(ins[1], b)
        return [s for s in n.outputs if s.type == "RGBA"][0]

    def mixf(self, fac, a, b):
        n = self.node("ShaderNodeMix", data_type="FLOAT", clamp_factor=True)
        self._feed(n.inputs["Factor"], fac)
        ins = [s for s in n.inputs if s.type == "VALUE" and s.name in ("A", "B")]
        self._feed(ins[0], a)
        self._feed(ins[1], b)
        return [s for s in n.outputs if s.type == "VALUE"][0]

    def ramp(self, fac, stops):
        n = self.node("ShaderNodeValToRGB")
        self._feed(n.inputs["Fac"], fac)
        els = n.color_ramp.elements
        while len(els) > 2:
            els.remove(els[-1])
        for i, (pos, col) in enumerate(stops):
            e = els[i] if i < 2 else els.new(pos)
            e.position = pos
            e.color = col if len(col) == 4 else (*col, 1.0)
        return n.outputs["Color"]

    def maprange(self, v, a, b, c=0.0, d=1.0):
        n = self.node("ShaderNodeMapRange", clamp=True)
        self._feed(n.inputs["Value"], v)
        n.inputs["From Min"].default_value = a
        n.inputs["From Max"].default_value = b
        n.inputs["To Min"].default_value = c
        n.inputs["To Max"].default_value = d
        return n.outputs["Result"]

    def coords(self):
        if self._coords is None:
            tc = self.node("ShaderNodeTexCoord", (-1600, 0))
            self._coords = tc.outputs["Object"]
            self._normal_os = tc.outputs["Normal"]
        return self._coords

    def noise(self, scale, detail=4.0, rough=0.55, vec=None, distortion=0.0, out="Fac", stretch=None):
        n = self.node("ShaderNodeTexNoise", noise_dimensions="3D")
        v = vec if vec is not None else self.coords()
        if stretch is not None:
            v = self.vmath("MULTIPLY", v, stretch)
        self.link(v, n.inputs["Vector"])
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        n.inputs["Roughness"].default_value = rough
        n.inputs["Distortion"].default_value = distortion
        return n.outputs[out]

    def axis_masks(self):
        """Dominant-axis masks of the object-space normal (Blender axes)."""
        self.coords()
        sep = self.node("ShaderNodeSeparateXYZ")
        self.link(self._normal_os, sep.inputs[0])
        ax = [self.math("ABSOLUTE", sep.outputs[i]) for i in range(3)]
        mx = self.math("GREATER_THAN", ax[0], self.math("MAXIMUM", ax[1], ax[2]))
        my = self.math("MULTIPLY", self.math("SUBTRACT", 1.0, mx), self.math("GREATER_THAN", ax[1], ax[2]))
        mz = self.math("SUBTRACT", self.math("SUBTRACT", 1.0, mx), my)
        return mx, my, mz

    def planar_brick(self, widths, mortar=0.012, seed=0.0):
        """Tri-planar panel seams (hard dominant-axis switch so seams stay crisp).
        Returns (seam_mask, panel_random)."""
        co = self.coords()
        sep = self.node("ShaderNodeSeparateXYZ")
        self.link(co, sep.inputs[0])
        x, y, z = sep.outputs
        planes = [(y, z), (x, z), (x, y)]
        masks = self.axis_masks()
        seam_total = None
        rand_total = None
        for (u, v), m, (bw, rh) in zip(planes, masks, widths):
            comb = self.node("ShaderNodeCombineXYZ")
            self.link(u, comb.inputs[0])
            self.link(v, comb.inputs[1])
            comb.inputs[2].default_value = seed
            br = self.node("ShaderNodeTexBrick", offset=0.5, offset_frequency=2, squash=1.0, squash_frequency=1)
            self.link(comb.outputs[0], br.inputs["Vector"])
            br.inputs["Scale"].default_value = 1.0
            br.inputs["Mortar Size"].default_value = mortar
            br.inputs["Mortar Smooth"].default_value = 0.15
            br.inputs["Bias"].default_value = 0.0
            br.inputs["Brick Width"].default_value = bw
            br.inputs["Row Height"].default_value = rh
            br.inputs["Color1"].default_value = (0.0, 0.0, 0.0, 1.0)
            br.inputs["Color2"].default_value = (1.0, 1.0, 1.0, 1.0)
            br.inputs["Mortar"].default_value = (1.0, 1.0, 1.0, 1.0)
            seam = self.math("MULTIPLY", br.outputs["Fac"], m)
            col_bw = self.node("ShaderNodeRGBToBW")
            self.link(br.outputs["Color"], col_bw.inputs[0])
            rnd = self.math("MULTIPLY", col_bw.outputs[0], m)
            seam_total = seam if seam_total is None else self.math("ADD", seam_total, seam)
            rand_total = rnd if rand_total is None else self.math("ADD", rand_total, rnd)
        return seam_total, rand_total

    def edge_mask(self, radius=0.02):
        bev = self.node("ShaderNodeBevel", samples=16)
        bev.inputs["Radius"].default_value = radius
        geo = self.node("ShaderNodeNewGeometry")
        d = self.vmath("DOT_PRODUCT", bev.outputs["Normal"], geo.outputs["Normal"])
        edge = self.math("SUBTRACT", 1.0, d)
        return self.maprange(edge, 0.002, 0.06), bev.outputs["Normal"]

    def cavity(self, distance=0.35):
        ao = self.node("ShaderNodeAmbientOcclusion", samples=16, only_local=False)
        ao.inputs["Distance"].default_value = distance
        return ao.outputs["AO"]

    def finalize(self, base, metal, rough, normal=None, emit=None, emit_strength=1.0, alpha=None):
        self.channels = {"base": base, "metal": metal, "rough": rough, "emit": emit, "normal": normal}
        self._feed(self.bsdf.inputs["Base Color"], base)
        self._feed(self.bsdf.inputs["Metallic"], metal)
        self._feed(self.bsdf.inputs["Roughness"], rough)
        if normal is not None:
            self.link(normal, self.bsdf.inputs["Normal"])
        if emit is not None:
            self._feed(self.bsdf.inputs["Emission Color"], emit)
            self.bsdf.inputs["Emission Strength"].default_value = emit_strength
        if alpha is not None:
            self.bsdf.inputs["Alpha"].default_value = alpha
        self.link(self.bsdf.outputs[0], self.out.inputs["Surface"])
        self.mat["emit_strength"] = emit_strength if emit is not None else 0.0
        return self.mat


def bump_chain(mb, layers, base_normal=None):
    """layers: list of (height_socket, strength, distance). Chained bump nodes."""
    nrm = base_normal
    for h, s, d in layers:
        b = mb.node("ShaderNodeBump")
        mb._feed(b.inputs["Height"], h)
        b.inputs["Strength"].default_value = s
        b.inputs["Distance"].default_value = d
        if nrm is not None:
            mb.link(nrm, b.inputs["Normal"])
        nrm = b.outputs["Normal"]
    return nrm


def make_paint(name, color, accent=None, panel=(2.4, 1.2), wear=1.0, grime=1.0, rough=(0.42, 0.62),
               heat_zone=None):
    """Industrial ceramic-polymer hull paint with panel seams, per-panel tint, edge chipping to bare
    alloy, cavity grime, micro roughness breakup, and optional exhaust heat tint near the thrusters."""
    mb = MatBuilder(name)
    pw, ph = panel
    seam, prand = mb.planar_brick([(pw, ph), (pw * 1.1, ph * 1.25), (pw * 0.8, ph * 1.5)], mortar=0.008)
    seam_c = mb.math("MINIMUM", seam, 1.0)
    edge, bev_n = mb.edge_mask(0.018)
    ao = mb.cavity(0.4)
    large = mb.noise(0.35, 3.0, 0.5)
    mid = mb.noise(3.0, 6.0, 0.6)
    fine = mb.noise(40.0, 4.0, 0.65)
    chip_noise = mb.noise(9.0, 8.0, 0.7, distortion=0.2)

    # Panel-to-panel tint (replacement panels, sun-fade) and large-scale weathering.
    # Lerp between slightly darker / lighter copies of the paint per panel.
    paint = mb.rgb(color)
    base = mb.mix(prand, mb.mix(0.07, paint, (0.0, 0.0, 0.0)), mb.mix(0.05, paint, (1.0, 1.0, 1.0)))
    base = mb.mix(mb.maprange(large, 0.3, 0.75, 0.0, 0.22), base, mb.rgb((color[0] * 0.82, color[1] * 0.8, color[2] * 0.74)))
    # Vertical grime streaks (outgassing residue / handling marks), stretched along Blender Z (Godot up).
    streak = mb.noise(2.2, 5.0, 0.6, stretch=(6.0, 6.0, 0.35))
    streak_m = mb.math("MULTIPLY", mb.maprange(streak, 0.55, 0.75, 0.0, 0.16), grime)
    base = mb.mix(streak_m, base, mb.rgb((color[0] * 0.55, color[1] * 0.53, color[2] * 0.5)))
    if accent is not None:
        base = mb.mix(accent[0], base, mb.rgb(accent[1]))

    # Edge chipping: convex bevels x noise -> exposed alloy.
    chip = mb.math("MULTIPLY", edge, mb.maprange(chip_noise, 0.38, 0.62, 0.0, 1.6))
    chip = mb.maprange(chip, 0.3 / max(wear, 0.01), 0.42 / max(wear, 0.01))
    # Cavity grime + seam grime.
    cav = mb.maprange(ao, 0.25, 0.95, 1.0, 0.0)
    dirt = mb.math("MULTIPLY", mb.math("ADD", cav, mb.math("MULTIPLY", seam_c, 0.35)), mb.maprange(mid, 0.3, 0.7, 0.4, 1.0))
    dirt = mb.math("MULTIPLY", dirt, grime, clamp=True)
    grime_col = mb.rgb((0.10, 0.095, 0.085))
    base = mb.mix(mb.math("MULTIPLY", dirt, 0.55), base, grime_col, "MULTIPLY")
    alloy = mb.mix(mb.maprange(fine, 0.3, 0.7), mb.rgb((0.56, 0.57, 0.58)), mb.rgb((0.72, 0.72, 0.73)))
    metal = mb.math("MULTIPLY", chip, 1.0)

    r0, r1 = rough
    rgh = mb.maprange(mid, 0.25, 0.75, r0, r1)
    rgh = mb.math("ADD", rgh, mb.maprange(prand, 0.0, 1.0, -0.05, 0.05))
    rgh = mb.math("ADD", rgh, mb.math("MULTIPLY", dirt, 0.25))
    rgh = mb.math("ADD", rgh, mb.maprange(fine, 0.3, 0.7, -0.04, 0.04))
    rgh = mb.mixf(chip, rgh, 0.32)
    rgh = mb.math("MINIMUM", mb.math("MAXIMUM", rgh, 0.08), 0.95)

    if heat_zone is not None:
        heat = heat_zone(mb)
        heat_col = mb.ramp(heat, [(0.0, (1, 1, 1)), (0.35, (0.95, 0.85, 0.65)), (0.65, (0.55, 0.42, 0.55)),
                                  (1.0, (0.18, 0.16, 0.2))])
        base = mb.mix(mb.math("MULTIPLY", heat, 0.9), base, heat_col, "MULTIPLY")
        rgh = mb.mixf(mb.math("MULTIPLY", heat, 0.5), rgh, 0.8)

    base = mb.mix(chip, base, alloy)
    nrm = bump_chain(mb, [
        (mb.math("SUBTRACT", 1.0, seam_c), 0.45, 0.005),
        (mb.math("SUBTRACT", 1.0, chip), 0.25, 0.002),
        (fine, 0.04, 0.001),
    ], bev_n)
    return mb.finalize(base, metal, rgh, nrm)


def make_metal(name, color, rough=(0.25, 0.45), heat=False, brushed=True, aniso_axis=(0.0, 0.0, 1.0)):
    """Bare alloy / titanium: brushed streak roughness, cavity grime, optional heat-tint bands."""
    mb = MatBuilder(name)
    edge, bev_n = mb.edge_mask(0.01)
    ao = mb.cavity(0.25)
    streak = mb.noise(6.0, 6.0, 0.6, stretch=(1.0, 30.0, 1.0) if brushed else (1.0, 1.0, 1.0))
    blot = mb.noise(1.5, 4.0, 0.55)
    base = mb.mix(mb.maprange(streak, 0.3, 0.7), mb.rgb([c * 0.9 for c in color]), mb.rgb(color))
    if heat:
        # Thermal oxide bands along the nozzle (straw -> bronze -> blue -> dark), keyed on Blender -Y (Godot +Z).
        co = mb.coords()
        sep = mb.node("ShaderNodeSeparateXYZ")
        mb.link(co, sep.inputs[0])
        zband = mb.math("ADD", mb.math("MULTIPLY", sep.outputs[1], -1.0), mb.math("MULTIPLY", blot, 0.25))
        heat_t = mb.maprange(zband, 7.55, 8.8)
        tint = mb.ramp(heat_t, [(0.0, (0.86, 0.72, 0.5)), (0.25, (0.72, 0.46, 0.28)), (0.5, (0.36, 0.3, 0.6)),
                                (0.75, (0.25, 0.34, 0.55)), (1.0, (0.2, 0.2, 0.22))])
        base = mb.mix(0.85, base, tint, "MULTIPLY")
    cav = mb.maprange(ao, 0.3, 0.95, 1.0, 0.0)
    base = mb.mix(mb.math("MULTIPLY", cav, 0.6), base, mb.rgb((0.08, 0.075, 0.07)), "MULTIPLY")
    base = mb.mix(mb.math("MULTIPLY", edge, 0.5), base, mb.rgb((0.9, 0.9, 0.9)), "SCREEN")
    r0, r1 = rough
    rgh = mb.maprange(streak, 0.3, 0.7, r0, r1)
    rgh = mb.math("ADD", rgh, mb.math("MULTIPLY", cav, 0.2))
    rgh = mb.mixf(edge, rgh, r0 * 0.7)
    nrm = bump_chain(mb, [(streak, 0.05, 0.001)], bev_n)
    return mb.finalize(base, 1.0, rgh, nrm)


def make_dielectric(name, color, rough=(0.55, 0.8), pattern=None, seam_panel=None, wear=0.6):
    """Dark composite / rubberised / anodised surfaces (radiators, keel, intakes, gear doors)."""
    mb = MatBuilder(name)
    edge, bev_n = mb.edge_mask(0.012)
    ao = mb.cavity(0.3)
    mid = mb.noise(4.0, 6.0, 0.6)
    fine = mb.noise(60.0, 3.0, 0.6)
    base = mb.mix(mb.maprange(mid, 0.3, 0.7), mb.rgb([c * 0.82 for c in color]), mb.rgb(color))
    layers = []
    if seam_panel is not None:
        seam, prand = mb.planar_brick([seam_panel] * 3, mortar=0.01, seed=3.0)
        seam_c = mb.math("MINIMUM", seam, 1.0)
        layers.append((mb.math("SUBTRACT", 1.0, seam_c), 0.5, 0.005))
        base = mb.mix(mb.math("MULTIPLY", prand, 0.12), base, mb.rgb([c * 1.25 for c in color]))
    if pattern is not None:
        base, extra_rough = pattern(mb, base)
    cav = mb.maprange(ao, 0.25, 0.95, 1.0, 0.0)
    base = mb.mix(mb.math("MULTIPLY", cav, 0.5), base, mb.rgb((0.05, 0.05, 0.05)), "MULTIPLY")
    scuff = mb.math("MULTIPLY", edge, mb.maprange(mb.noise(12.0, 6.0, 0.7), 0.4, 0.6, 0.0, wear))
    base = mb.mix(scuff, base, mb.rgb((0.42, 0.42, 0.42)))
    r0, r1 = rough
    rgh = mb.maprange(mid, 0.25, 0.75, r0, r1)
    rgh = mb.mixf(scuff, rgh, 0.45)
    layers.append((fine, 0.05, 0.001))
    nrm = bump_chain(mb, layers, bev_n)
    return mb.finalize(base, mb.math("MULTIPLY", scuff, 0.8), rgh, nrm)


def hazard_pattern(mb, base):
    co = mb.coords()
    sep = mb.node("ShaderNodeSeparateXYZ")
    mb.link(co, sep.inputs[0])
    diag = mb.math("ADD", mb.math("ADD", sep.outputs[0], sep.outputs[2]), mb.math("MULTIPLY", sep.outputs[1], 0.0))
    stripes = mb.math("GREATER_THAN", mb.math("FRACT", mb.math("MULTIPLY", diag, 2.6)), 0.5)
    worn = mb.maprange(mb.noise(14.0, 6.0, 0.7), 0.6, 0.72)
    col = mb.mix(stripes, mb.rgb((0.035, 0.035, 0.03)), mb.rgb((0.85, 0.6, 0.06)))
    col = mb.mix(mb.math("MULTIPLY", worn, 0.7), col, mb.rgb((0.35, 0.34, 0.32)))
    return col, None


def make_emitter(name, color, strength):
    mb = MatBuilder(name)
    mb.finalize(mb.rgb([c * 0.3 for c in color]), 0.0, 0.2, None, mb.rgb(color), strength)
    return mb.mat


def make_glass(name):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.03, 0.05, 0.06, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Roughness"].default_value = 0.04
    bsdf.inputs["Alpha"].default_value = 0.22
    bsdf.inputs["Specular IOR Level"].default_value = 0.7
    bsdf.inputs["Coat Weight"].default_value = 0.0
    mat.surface_render_method = "BLENDED"
    mat.use_backface_culling = True
    return mat


def make_glow(name):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.05, 0.05, 0.06, 1.0)
    bsdf.inputs["Emission Color"].default_value = (0.45, 0.68, 1.0, 1.0)
    bsdf.inputs["Emission Strength"].default_value = 6.0
    bsdf.inputs["Roughness"].default_value = 0.5
    return mat


# ----------------------------------------------------------------------------------------------------
# The ship
# ----------------------------------------------------------------------------------------------------

def build_materials():
    def nozzle_heat(mb):
        co = mb.coords()
        sep = mb.node("ShaderNodeSeparateXYZ")
        mb.link(co, sep.inputs[0])
        along = mb.maprange(mb.math("MULTIPLY", sep.outputs[1], -1.0), 6.3, 7.2)
        outboard = mb.maprange(mb.math("ABSOLUTE", sep.outputs[0]), 3.85, 4.2)
        return mb.math("MULTIPLY", along, outboard)

    m = {}
    m["paint"] = make_paint("Paint_HullWhite", (0.62, 0.62, 0.6), panel=(1.6, 0.8), heat_zone=nozzle_heat)
    m["paint_orange"] = make_paint("Paint_SafetyOrange", (0.78, 0.26, 0.05), panel=(1.2, 0.6), wear=1.3, rough=(0.38, 0.58))
    m["paint_grey"] = make_paint("Paint_Gunmetal", (0.16, 0.165, 0.17), panel=(1.4, 0.7), wear=1.2, rough=(0.45, 0.68))
    m["metal"] = make_metal("Metal_Steel", (0.56, 0.56, 0.57), rough=(0.28, 0.5))
    m["metal_dark"] = make_metal("Metal_DarkAnodised", (0.11, 0.11, 0.12), rough=(0.32, 0.55), brushed=False)
    m["nozzle"] = make_metal("Metal_NozzleTitanium", (0.62, 0.6, 0.58), rough=(0.25, 0.45), heat=True)
    m["composite"] = make_dielectric("Composite_Dark", (0.045, 0.047, 0.05), rough=(0.5, 0.75), seam_panel=(0.8, 0.5))
    m["radiator"] = make_metal("Metal_RadiatorFin", (0.32, 0.31, 0.29), rough=(0.35, 0.6), brushed=True)
    m["rubber"] = make_dielectric("Rubber_Black", (0.025, 0.025, 0.025), rough=(0.75, 0.92), wear=0.2)
    m["hazard"] = make_dielectric("Paint_Hazard", (0.5, 0.5, 0.5), rough=(0.5, 0.7), pattern=hazard_pattern, wear=1.0)
    m["decal_dark"] = make_dielectric("Decal_Stencil", (0.03, 0.03, 0.032), rough=(0.5, 0.65), wear=0.0)
    m["decal_orange"] = make_dielectric("Decal_Orange", (0.75, 0.24, 0.04), rough=(0.45, 0.6), wear=0.0)
    m["lens"] = make_dielectric("Lens_Sensor", (0.02, 0.03, 0.045), rough=(0.05, 0.12), wear=0.0)
    m["nav_red"] = make_emitter("Emit_NavRed", (1.0, 0.04, 0.02), 8.0)
    m["nav_green"] = make_emitter("Emit_NavGreen", (0.05, 1.0, 0.2), 8.0)
    m["white_light"] = make_emitter("Emit_White", (1.0, 0.92, 0.8), 10.0)
    m["amber_light"] = make_emitter("Emit_Amber", (1.0, 0.55, 0.1), 6.0)
    m["glass"] = make_glass("WrenCanopyGlass")
    m["glow"] = make_glow("WrenThrusterGlow")
    return m


# Cockpit canopy sections (Godot z, right-half profile points bottom -> roof edge). Every section aft of
# z = -10.15 encloses the greybox cabin (panes at x = +-2.6, y -0.2..1.6, z >= -10.05) with >= 0.1 m margin;
# the faceted windscreen rakes forward of the vertical greybox front pane.
CANOPY_MAIN = [(2.62, -1.9), (2.95, -1.6), (3.0, 0.08), (3.05, 1.15), (2.8, 1.75), (2.15, 2.15)]
CANOPY_SECTIONS = [
    (-11.15, [(1.6, -1.65), (1.75, -1.45), (1.78, -0.62), (1.62, -0.34), (1.4, -0.22), (1.0, -0.14)]),
    (-11.0, [(1.85, -1.72), (2.05, -1.5), (2.12, -0.42), (2.0, 0.2), (1.75, 0.48), (1.25, 0.64)]),
    (-10.6, [(2.35, -1.82), (2.62, -1.57), (2.7, -0.08), (2.7, 0.95), (2.45, 1.4), (1.8, 1.68)]),
    (-10.15, CANOPY_MAIN),
    (-8.25, CANOPY_MAIN),
    (-6.5, CANOPY_MAIN),
    (-4.56, CANOPY_MAIN),
]
GLASS_SIDE_SEGS = (3, 9)           # sill -> shoulder (both sides), glazed full length
GLASS_ROOF_SEGS = (4, 5, 6, 7, 8)  # two tumblehome facets + roof, glazed forward of z = -6.5
ROOF_CENTRE_SEG = 6


def full_profile(half):
    right = list(half)
    left = [(-x, y) for (x, y) in reversed(half)]
    # CCW seen from +Z: bottom-left -> bottom-right -> up the right side -> roof -> down the left side.
    return [left[-1]] + right + left[:-1]


def canopy_point(z_index, k):
    z, half = CANOPY_SECTIONS[z_index]
    x, y = full_profile(half)[k]
    return (x, y, z)


def build_cockpit(m):
    n = len(full_profile(CANOPY_MAIN))
    hull_bm, glass_bm = bmesh.new(), bmesh.new()
    rings = {"hull": [], "glass": []}
    for key, bm_ in (("hull", hull_bm), ("glass", glass_bm)):
        for z, half in CANOPY_SECTIONS:
            rings[key].append([bm_.verts.new(G(x, y, z)) for (x, y) in full_profile(half)])
    for r in range(len(CANOPY_SECTIONS) - 1):
        z_aft = CANOPY_SECTIONS[r + 1][0]
        for i in range(n):
            j = (i + 1) % n
            glazed = i in GLASS_SIDE_SEGS or (i in GLASS_ROOF_SEGS and z_aft <= -6.5)
            key = "glass" if glazed else "hull"
            ring = rings[key]
            target = glass_bm if glazed else hull_bm
            target.faces.new((ring[r][i], ring[r][j], ring[r + 1][j], ring[r + 1][i]))
    hull_bm.faces.new(list(reversed(rings["hull"][0])))   # nose cap
    hull_bm.faces.new(rings["hull"][-1])                   # aft cap (inside the fuselage / greybox bulkhead)
    for bm_ in (hull_bm, glass_bm):
        bmesh.ops.remove_doubles(bm_, verts=bm_.verts, dist=1e-5)
        loose = [v for v in bm_.verts if not v.link_faces]
        bmesh.ops.delete(bm_, geom=loose, context="VERTS")
        bm_.normal_update()
        centre = G(0.0, 0.0, -7.5)
        for f in bm_.faces:
            c = f.calc_center_median()
            ref = Vector((0.0, c.y, centre.z)) if abs(f.normal.y) < 0.9 else centre
            if f.normal.dot(c - ref) < 0.0:
                f.normal_flip()
    shell = new_object("Cockpit_Shell", finish_mesh(hull_bm, "Cockpit_Shell"), m["paint"])
    add_bevel(shell, 0.035, 2, angle=20.0)
    new_object("WrenCanopyGlass", finish_mesh(glass_bm, "WrenCanopyGlass"), m["glass"], kind="glass")

    # Canopy frame: longitudinal rails on the glazing edges, bows at every section.
    for k in range(3, 11):  # profile vertices bounding the glazing (sill, shoulder, facet, roof edge; both sides)
        last = len(CANOPY_SECTIONS) - 1 if k in (3, 4, 9, 10) else 5
        for r in range(last):
            bar("Canopy_Rail_%d_%d" % (k, r), canopy_point(r, k), canopy_point(r + 1, k),
                0.1 if k in (3, 10) else 0.11, m["paint_grey"], up=(0.0, 0.0, 1.0))
    for r in range(len(CANOPY_SECTIONS)):
        segs = range(3, 10) if CANOPY_SECTIONS[r][0] <= -6.5 else GLASS_SIDE_SEGS
        for i in segs:
            if r == 1 and i == ROOF_CENTRE_SEG:
                continue  # no centre post across the windscreen: keeps the boresight line clear
            bar("Canopy_Bow_%d_%d" % (r, i), canopy_point(r, i), canopy_point(r, i + 1), 0.11, m["paint_grey"],
                up=(0.0, 0.0, 1.0) if r > 1 else (0.0, 1.0, 0.0))
    # Roof spine between the roof bows (aft of the windscreen only).
    bar("Canopy_RoofSpine", (0.0, 2.15, -10.15), (0.0, 2.15, -6.5), 0.08, m["paint_grey"], depth=0.1)

    # Accent band along the sill, kick plates.
    for s in (-1.0, 1.0):
        tag = "P" if s < 0 else "S"
        box("Cockpit_SillBand_%s" % tag, (s * 3.0, -0.14, -7.35), (0.04, 0.2, 5.5), m["paint_orange"], bevel=0.01)
        box("Cockpit_Kickplate_%s" % tag, (s * 2.965, -1.45, -8.4), (0.02, 0.22, 1.6), m["hazard"], bevel=0.0)

    # Nose cap: sensor window + twin landing lights, proximity dome below.
    box("Nose_SensorBlister", (0.0, -1.05, -11.17), (1.0, 0.3, 0.06), m["composite"], bevel=0.02)
    box("Nose_SensorLens", (0.0, -1.05, -11.21), (0.76, 0.16, 0.03), m["lens"], bevel=0.008)
    for s in (-1.0, 1.0):
        cylinder("Nose_LandingLightHousing_%d" % s, (s * 1.18, -1.4, -11.05), (s * 1.18, -1.4, -11.22), 0.12,
                 m["metal_dark"], verts=20)
        cylinder("Nose_LandingLightLens_%d" % s, (s * 1.18, -1.4, -11.22), (s * 1.18, -1.4, -11.25), 0.095,
                 m["white_light"], verts=20, bevel=0.0)
    # Chin gun (weapon flash sits at (0, -1.4, -10.6)).
    sphere("ChinTurret_Ball", (0.0, -1.98, -9.85), 0.32, m["paint_grey"], scale=(1.0, 0.75, 1.0))
    box("ChinTurret_Mount", (0.0, -1.86, -9.85), (0.62, 0.12, 0.62), m["metal_dark"], bevel=0.02)
    cylinder("ChinGun_Barrel", (0.0, -2.0, -10.1), (0.0, -2.0, -11.3), 0.055, m["metal_dark"], verts=16)
    cylinder("ChinGun_Shroud", (0.0, -2.0, -10.05), (0.0, -2.0, -10.55), 0.095, m["paint_grey"], verts=16)
    cylinder("ChinGun_Muzzle", (0.0, -2.0, -11.27), (0.0, -2.0, -11.38), 0.075, m["metal"], verts=16)

    # Forward RCS quads on the cabin cheeks.
    for s in (-1.0, 1.0):
        rcs_quad("RCS_Fwd_%d" % s, (s * 3.1, -0.85, -9.4), s, m)
    # Whip antennas on the aft roof.
    for s in (-1.0, 1.0):
        cylinder("Brow_Antenna_%d" % s, (s * 1.4, 2.15, -5.4), (s * 1.4, 2.7, -5.0), 0.012, m["metal"], verts=8, bevel=0.0)
        sphere("Brow_AntennaTip_%d" % s, (s * 1.4, 2.71, -4.99), 0.025, m["metal_dark"])


def rcs_quad(name, pos, side, m):
    x, y, z = pos
    box(name + "_Block", (x, y, z), (0.26, 0.34, 0.34), m["paint_grey"], bevel=0.03)
    # Nozzles: outboard, up, down, forward / aft pair.
    dirs = [((side, 0.0, 0.0), 0.13), ((0.0, 1.0, 0.0), 0.17), ((0.0, -1.0, 0.0), 0.17), ((0.0, 0.0, -1.0), 0.17),
            ((0.0, 0.0, 1.0), 0.17)]
    for k, (d, off) in enumerate(dirs):
        p0 = (x + d[0] * off, y + d[1] * off, z + d[2] * off)
        p1 = (p0[0] + d[0] * 0.07, p0[1] + d[1] * 0.07, p0[2] + d[2] * 0.07)
        cylinder("%s_Nozzle%d" % (name, k), p0, p1, 0.035, m["nozzle"], verts=12, bevel=0.0, radius1=0.05)


def build_fuselage(m):
    # Main body z -4.56..7.0 wrapping the Cargo Hold + Engineering Bay (greybox outer faces x +-3.7, y +-1.7).
    prof = [(-3.75, -1.95), (3.75, -1.95), (3.95, -1.75), (3.95, 1.55), (3.5, 2.0), (-3.5, 2.0), (-3.95, 1.55),
            (-3.95, -1.75)]
    prism("Fuselage_Main", prof, -4.56, 7.0, m["paint"], bevel=0.04)
    # Shoulder fairings blending the 3.0 m cabin into the 3.95 m fuselage.
    for s in (-1.0, 1.0):
        sh = [
            (-5.35, [(s * 2.99, -1.6), (s * 3.01, -1.6), (s * 3.03, 1.1), (s * 3.01, 1.1)]),
            (-4.56, [(s * 2.96, -1.88), (s * 3.93, -1.74), (s * 3.93, 1.5), (s * 3.03, 1.12)]),
        ]
        if s < 0:
            sh = [(z, [p for p in reversed(pr)]) for z, pr in sh]
        loft("Fuselage_Shoulder_%d" % s, sh, m["paint"], bevel=0.02)
    # Orange forward collar.
    collar = [(-3.8, -1.98), (3.8, -1.98), (3.98, -1.78), (3.98, 1.56), (3.52, 2.03), (-3.52, 2.03), (-3.98, 1.56),
              (-3.98, -1.78)]
    prism("Fuselage_ForeCollar", collar, -4.6, -4.2, m["paint_orange"], bevel=0.015)
    prism("Fuselage_AftCollar", collar, 6.62, 7.02, m["paint_grey"], bevel=0.015)

    # Dorsal spine (conduit trunk) and radiator trays.
    spine = chamfer_rect(1.0, 2.28, 1.98, 0.18, 0.0)
    prism("Dorsal_Spine", spine, -4.0, 6.9, m["paint_grey"], bevel=0.025)
    for k, z in enumerate((-3.2, -1.2, 0.8)):
        box("Dorsal_AccessHatch_%d" % k, (0.0, 2.29, z), (1.3, 0.03, 1.1), m["paint_grey"], bevel=0.012)
        for s in (-1.0, 1.0):
            box("Dorsal_HatchLatch_%d_%d" % (k, s), (s * 0.55, 2.31, z + 0.42), (0.12, 0.03, 0.06), m["metal"], bevel=0.006)
    for s in (-1.0, 1.0):
        # Recessed tray frame.
        x0, x1, z0, z1 = 1.18, 3.32, 0.4, 6.5
        cx, w = s * (x0 + x1) * 0.5, x1 - x0
        box("Radiator_TrayBase_%d" % s, (cx, 2.02, (z0 + z1) * 0.5), (w, 0.05, z1 - z0), m["composite"], bevel=0.01)
        for zz in (z0, z1):
            box("Radiator_TrayEnd_%d_%d" % (s, int(zz * 10)), (cx, 2.1, zz), (w + 0.08, 0.14, 0.08), m["paint_grey"], bevel=0.015)
        for xx in (x0, x1):
            box("Radiator_TraySide_%d_%d" % (s, int(xx * 10)), (s * xx, 2.1, (z0 + z1) * 0.5), (0.08, 0.14, z1 - z0 + 0.08),
                m["paint_grey"], bevel=0.015)
        fins = int((z1 - z0 - 0.2) / 0.11)
        bm = bmesh.new()
        for k in range(fins):
            z = z0 + 0.15 + k * 0.11
            vs = bmesh.ops.create_cube(bm, size=1.0)["verts"]
            bmesh.ops.scale(bm, vec=Vector((w - 0.16, 0.012, 0.09)), verts=vs)
            bmesh.ops.translate(bm, vec=G(cx, 2.09, z), verts=vs)
        new_object("Radiator_Fins_%d" % s, finish_mesh(bm, "Radiator_Fins_%d" % s), m["radiator"])
        # Coolant manifold pipes feeding the fins.
        cylinder("Radiator_ManifoldFwd_%d" % s, (s * 1.25, 2.12, z0 + 0.1), (s * 3.25, 2.12, z0 + 0.1), 0.045, m["metal"], verts=12)
        cylinder("Radiator_ManifoldAft_%d" % s, (s * 1.25, 2.12, z1 - 0.1), (s * 3.25, 2.12, z1 - 0.1), 0.045, m["metal"], verts=12)

    # Flank plating, EVA handrails, service panels, registration.
    for s in (-1.0, 1.0):
        tag = "P" if s < 0 else "S"
        for k, (z0, z1) in enumerate(((-4.1, -2.3), (-2.2, -0.2))):
            box("Flank_Plate_%s%d" % (tag, k), (s * 3.965, 1.0, (z0 + z1) * 0.5), (0.04, 0.9, z1 - z0), m["paint"], bevel=0.012)
        box("Flank_ServicePanel_%s" % tag, (s * 3.965, 1.05, 5.6), (0.04, 0.7, 1.4), m["paint_grey"], bevel=0.01)
        for k in range(3):
            box("Flank_ServicePort_%s%d" % (tag, k), (s * 3.985, 1.05, 5.15 + k * 0.45), (0.04, 0.16, 0.16), m["metal"], bevel=0.01)
        # Handrail: posts + rail, on the upper flank above the nacelles.
        zs = [-3.9 + i * 1.3 for i in range(9)]
        for z in zs:
            bar("Handrail_Post_%s_%d" % (tag, int((z + 5) * 10)), (s * 3.95, 1.4, z), (s * 4.08, 1.4, z), 0.035,
                m["hazard"], bevel=0.0)
        bar("Handrail_Rail_%s" % tag, (s * 4.08, 1.4, zs[0]), (s * 4.08, 1.4, zs[-1]), 0.035, m["paint_orange"], bevel=0.0)
        # Docking/marker light on the forward flank.
        box("Flank_MarkerHousing_%s" % tag, (s * 3.97, 1.45, -4.0), (0.05, 0.12, 0.2), m["metal_dark"], bevel=0.01)
        box("Flank_MarkerLens_%s" % tag, (s * 3.995, 1.45, -4.0), (0.02, 0.07, 0.14), m["amber_light"], bevel=0.0)
        # Registration and stencils (port reads fore->aft, starboard aft->fore).
        right = (0.0, 0.0, 1.0) if s < 0 else (0.0, 0.0, -1.0)
        text_decal("Decal_Reg_%s" % tag, "AE-0717", (s * 3.99, 1.02, -1.25), right, (0.0, 1.0, 0.0), 0.4, m["decal_dark"])
        text_decal("Decal_Name_%s" % tag, "WREN", (s * 5.325, -0.25, 0.9), right, (0.0, 1.0, 0.0), 0.34,
                   m["decal_dark"])
        text_decal("Decal_Svc_%s" % tag, "COOLANT - O2 - N2", (s * 3.955, 1.47, 5.6), right, (0.0, 1.0, 0.0), 0.06,
                   m["decal_dark"])
        text_decal("Decal_NoStep_%s" % tag, "NO STEP", (s * 2.25, 2.006, 0.15), (0.0, 0.0, -s),
                   (-s, 0.0, 0.0), 0.12, m["decal_dark"])
        # Aft RCS quads on the upper aft corners.
        rcs_quad("RCS_Aft_%s" % tag, (s * 3.75, 1.65, 6.8), s, m)

    # Ventral keel around the SRV bay (open bottom; greybox doors slide out beneath at y -3.7).
    for s in (-1.0, 1.0):
        box("Keel_Wall_%d" % s, (s * 2.62, -2.75, -1.0), (0.2, 1.6, 7.2), m["paint_grey"], bevel=0.03)
        # Door guide rails along the keel foot + stiffening ribs.
        box("Keel_DoorGuide_%d" % s, (s * 2.74, -3.48, -1.0), (0.1, 0.12, 7.0), m["metal_dark"], bevel=0.015)
        for k in range(6):
            box("Keel_Rib_%d_%d" % (s, k), (s * 2.735, -2.75, -4.0 + k * 1.2), (0.06, 1.3, 0.12), m["paint_grey"], bevel=0.015)
        cylinder("Keel_Conduit_%d" % s, (s * 2.78, -2.15, -4.4), (s * 2.78, -2.15, 2.4), 0.05, m["metal"], verts=12)
        for k in range(7):
            box("Keel_ConduitClamp_%d_%d" % (s, k), (s * 2.76, -2.15, -4.2 + k * 1.05), (0.1, 0.13, 0.06), m["metal_dark"], bevel=0.01)
        box("Keel_FloodHousing_%d" % s, (s * 2.75, -3.2, -4.0), (0.06, 0.18, 0.4), m["metal_dark"], bevel=0.01)
        box("Keel_FloodLens_%d" % s, (s * 2.785, -3.2, -4.0), (0.02, 0.12, 0.32), m["white_light"], bevel=0.0)
    keel_fwd = [
        (-5.5, [(-2.7, -1.95), (2.7, -1.95), (2.7, -1.96), (-2.7, -1.96)]),
        (-4.62, [(-2.7, -3.55), (2.7, -3.55), (2.7, -1.95), (-2.7, -1.95)]),
    ]
    loft("Keel_FwdFairing", keel_fwd, m["paint_grey"], bevel=0.02)
    keel_aft = [
        (2.62, [(-2.7, -3.55), (2.7, -3.55), (2.7, -1.95), (-2.7, -1.95)]),
        (3.6, [(-2.7, -1.95), (2.7, -1.95), (2.7, -1.96), (-2.7, -1.96)]),
    ]
    loft("Keel_AftFairing", keel_aft, m["paint_grey"], bevel=0.02)
    box("Keel_HazardLipFwd", (0.0, -3.57, -4.5), (5.2, 0.05, 0.16), m["hazard"], bevel=0.0)
    box("Keel_HazardLipAft", (0.0, -3.57, 2.5), (5.2, 0.05, 0.16), m["hazard"], bevel=0.0)

    # Landing-gear bay doors (pads retract to y -1.75 at these x / z).
    for (x, z) in ((-2.4, -7.5), (2.4, -7.5), (-3.4, 6.0), (3.4, 6.0)):
        ybot = -1.92 if z < -4.6 else -1.97
        box("GearDoor_%d_%d" % (int(x * 10), int(z * 10)), (x * 0.96, ybot, z), (1.05, 0.03, 1.1), m["composite"], bevel=0.01)
        box("GearDoorHazardF_%d_%d" % (int(x * 10), int(z * 10)), (x * 0.96, ybot - 0.012, z - 0.5), (1.05, 0.01, 0.08),
            m["hazard"], bevel=0.0)


def build_airlock(m):
    # Airlock module z 7.0..10.36 around the greybox airlock (x +-2.2), open aft for the doorway.
    prof = chamfer_rect(2.8, 1.85, -1.92, 0.35, 0.25)
    prism("Airlock_Shell", prof, 7.0, 10.36, m["paint"], bevel=0.035, caps=(False, False))
    # Aft frame around the door (opening x +-1.15, y -1.55..1.25), hazard-striped reveal.
    z0, z1 = 10.36, 10.62
    frame = prism("Airlock_AftFrame", chamfer_rect(2.82, 1.87, -1.94, 0.36, 0.26), z0, z1, m["paint_grey"], bevel=0.0)
    boolean_cut(frame, (0.0, -0.15, (z0 + z1) * 0.5), (2.3, 2.8, 1.0))
    add_bevel(frame, 0.03, 2)
    for s in (-1.0, 1.0):
        box("Airlock_HazardJamb_%d" % s, (s * 1.2, -0.15, z1 + 0.005), (0.1, 2.8, 0.02), m["hazard"], bevel=0.0)
    box("Airlock_HazardHeader", (0.0, 1.3, z1 + 0.005), (2.5, 0.1, 0.02), m["hazard"], bevel=0.0)
    # Ramp hinge barrel at (0, -1.52, 10.6).
    cylinder("Airlock_RampHinge", (-1.05, -1.62, 10.62), (1.05, -1.62, 10.62), 0.08, m["metal"], verts=16)
    for s in (-1.0, 1.0):
        cylinder("Airlock_RampActuator_%d" % s, (s * 1.35, -1.2, 10.5), (s * 1.35, -1.62, 10.7), 0.04, m["metal"], verts=10)
        # Door status lights + EVA grab handles.
        box("Airlock_StatusLight_%d" % s, (s * 1.45, 1.05, z1 + 0.01), (0.12, 0.06, 0.03), m["amber_light"], bevel=0.0)
        bar("Airlock_GrabV_%d" % s, (s * 1.55, -0.9, z1 + 0.09), (s * 1.55, 0.6, z1 + 0.09), 0.035, m["paint_orange"], bevel=0.0)
        for yy in (-0.9, 0.6):
            bar("Airlock_GrabStand_%d_%d" % (s, int(yy * 10)), (s * 1.55, yy, z1), (s * 1.55, yy, z1 + 0.1), 0.03,
                m["metal"], bevel=0.0)
        # Side flanks: umbilical port and plate.
        box("Airlock_UmbilicalPlate_%d" % s, (s * 2.815, 0.2, 8.8), (0.04, 0.9, 1.1), m["paint_grey"], bevel=0.012)
        cylinder("Airlock_UmbilicalPort_%d" % s, (s * 2.83, 0.2, 8.8), (s * 2.92, 0.2, 8.8), 0.16, m["metal"], verts=20)
    text_decal("Decal_Airlock", "AIRLOCK", (0.0, 1.62, z1 + 0.005), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), 0.16, m["decal_dark"])
    text_decal("Decal_AirlockEmerg", "EMERGENCY RELEASE >", (1.95, -1.0, z1 + 0.005), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0),
               0.055, m["decal_dark"])
    # Aft lights: white tail light on the airlock roof.
    box("Airlock_TailLightHousing", (0.0, 1.88, 10.25), (0.3, 0.06, 0.16), m["metal_dark"], bevel=0.01)
    box("Airlock_TailLightLens", (0.0, 1.91, 10.25), (0.22, 0.02, 0.1), m["white_light"], bevel=0.0)
    # Aft bulkhead face of the fuselage outboard of the airlock (z = 7.0) - feed-through panels.
    for s in (-1.0, 1.0):
        box("AftBulkhead_Panel_%d" % s, (s * 3.35, 1.0, 7.03), (0.9, 1.2, 0.04), m["paint_grey"], bevel=0.01)


def build_nacelles(m):
    for s in (-1.0, 1.0):
        tag = "P" if s < 0 else "S"
        cx, cy = s * 4.55, -0.3
        prof = chamfer_rect(0.76, cy + 0.9, cy - 0.9, 0.3, 0.26, cx)
        small = chamfer_rect(0.52, cy + 0.6, cy - 0.66, 0.2, 0.18, cx)
        # Intake lip -> body -> aft collar.
        loft("Nacelle_%s_Body" % tag, [(-2.2, small), (-1.7, prof), (7.15, prof)], m["paint"], bevel=0.035)
        collar = chamfer_rect(0.7, cy + 0.8, cy - 0.8, 0.28, 0.24, cx)
        prism("Nacelle_%s_AftCollar" % tag, collar, 7.15, 7.55, m["paint_grey"], bevel=0.02)
        # Orange intake ring + dark intake grille.
        ring = chamfer_rect(0.55, cy + 0.63, cy - 0.69, 0.21, 0.19, cx)
        prism("Nacelle_%s_IntakeRing" % tag, ring, -2.28, -2.12, m["paint_orange"], bevel=0.015)
        box("Nacelle_%s_IntakeGrille" % tag, (cx, cy - 0.03, -2.27), (0.86, 1.0, 0.04), m["metal_dark"], bevel=0.0)
        for k in range(7):
            box("Nacelle_%s_IntakeVane%d" % (tag, k), (cx, cy - 0.48 + k * 0.15, -2.31), (0.86, 0.025, 0.06), m["metal"],
                bevel=0.0)
        # Orange stripe wrapping the forward nacelle.
        stripe = chamfer_rect(0.775, cy + 0.915, cy - 0.915, 0.305, 0.265, cx)
        prism("Nacelle_%s_Stripe" % tag, stripe, -0.9, -0.55, m["paint_orange"], bevel=0.01, caps=(False, False))
        # Heat-exchanger louvres on the outboard face.
        for k in range(10):
            z = 2.3 + k * 0.32
            box("Nacelle_%s_Louvre%d" % (tag, k), (s * 5.33, cy + 0.05, z), (0.05, 0.75, 0.16), m["metal_dark"], bevel=0.008)
        box("Nacelle_%s_LouvreFrame" % tag, (s * 5.315, cy + 0.05, 3.74), (0.03, 0.9, 3.35), m["composite"], bevel=0.01)
        # Service panels on the top.
        for k, z in enumerate((-0.2, 1.6, 5.6)):
            box("Nacelle_%s_TopPanel%d" % (tag, k), (cx, cy + 0.915, z), (0.85, 0.03, 1.2), m["paint"], bevel=0.01)
        # Nav light at the outboard leading edge, strobe aft.
        nav = m["nav_red"] if s < 0 else m["nav_green"]
        box("Nacelle_%s_NavHousing" % tag, (s * 5.34, cy + 0.62, -1.4), (0.08, 0.2, 0.36), m["metal_dark"], bevel=0.01)
        box("Nacelle_%s_NavLens" % tag, (s * 5.39, cy + 0.62, -1.4), (0.03, 0.14, 0.28), nav, bevel=0.0)
        box("Nacelle_%s_StrobeLens" % tag, (s * 5.27, cy + 0.82, 7.3), (0.06, 0.06, 0.18), m["white_light"], bevel=0.0)
        # Forward RCS quad on the nacelle nose.
        rcs_quad("RCS_Nacelle_%s" % tag, (s * 5.36, cy - 0.55, -1.25), s, m)

        # Main engine bell (plume anchors at (+-4.55, -0.3, 8.1)).
        outer = [(0.5, 7.5), (0.5, 7.62), (0.54, 7.8), (0.6, 8.1), (0.66, 8.42), (0.71, 8.72), (0.72, 8.76)]
        inner = [(0.69, 8.76), (0.68, 8.72), (0.63, 8.42), (0.56, 8.1), (0.47, 7.84), (0.36, 7.7), (0.3, 7.66)]
        lathe("Nacelle_%s_Bell" % tag, (cx, cy), outer + inner, m["nozzle"], segments=40)
        # Regenerative-cooling rings + gimbal actuators.
        for k, z in enumerate((7.72, 8.02, 8.32)):
            r = 0.535 + k * 0.05
            lathe("Nacelle_%s_BellRing%d" % (tag, k), (cx, cy),
                  [(r, z - 0.025), (r + 0.025, z - 0.015), (r + 0.025, z + 0.015), (r, z + 0.025)], m["metal_dark"],
                  segments=40)
        for ang in (0.6, 2.2):
            a = ang if s > 0 else math.pi - ang
            px, py = cx + 0.62 * math.cos(a), cy + 0.62 * math.sin(a)
            cylinder("Nacelle_%s_Gimbal%d" % (tag, int(ang * 10)), (px, py, 7.4), (cx + 0.56 * math.cos(a), cy + 0.56 * math.sin(a), 8.0),
                     0.04, m["metal"], verts=10)
        # Thruster glow (combustion-chamber throat). Separate so Godot can drive it with thrust.
        glow = lathe("WrenThrusterGlow%s" % ("Port" if s < 0 else "Stbd"), (cx, cy),
                     [(0.34, 7.7), (0.3, 7.67), (0.001, 7.68)], m["glow"], segments=32, kind="glow")
        glow["side"] = tag


def build_dorsal_mast(m):
    # Swept sensor mast on the aft spine (hull point (0, 3.3, 8.0)).
    sec = lambda z, y0, y1, hw: (z, [(-hw, y0), (hw, y0), (hw, y1), (-hw, y1)])
    loft("Dorsal_MastBase", [sec(3.6, 2.27, 2.3, 0.12), sec(5.4, 2.27, 2.75, 0.12), sec(6.85, 2.27, 3.05, 0.11)],
         m["paint_grey"], bevel=0.02)
    box("Dorsal_MastHead", (0.0, 3.12, 6.6), (0.2, 0.16, 0.9), m["paint_grey"], bevel=0.03)
    cylinder("Dorsal_CommsWhip", (0.0, 3.2, 6.95), (0.0, 3.3, 7.9), 0.012, m["metal"], verts=8, bevel=0.0)
    box("Dorsal_StrobeLens", (0.0, 3.215, 6.3), (0.08, 0.03, 0.12), m["white_light"], bevel=0.0)
    # Comms dish on a short pylon.
    cylinder("Dorsal_DishPylon", (0.0, 2.27, 2.6), (0.0, 2.7, 2.6), 0.04, m["metal"], verts=10)
    dish = [(0.02, -0.06), (0.18, -0.05), (0.32, -0.015), (0.4, 0.03), (0.39, 0.035), (0.31, -0.005), (0.17, -0.035),
            (0.02, -0.045)]
    d = lathe("Dorsal_Dish", (0.0, 0.0), dish, m["paint"], segments=32)
    # Lathe builds around Godot Z; tilt it to face up/forward and move onto the pylon.
    d.matrix_world = Matrix.Translation(G(0.0, 2.76, 2.6)) @ Matrix.Rotation(math.radians(-120.0), 4, "X")
    cylinder("Dorsal_DishFeed", (0.0, 2.76, 2.6), (0.0, 2.9, 2.52), 0.015, m["metal"], verts=8, bevel=0.0)


def build_details(m):
    """Secondary greebles: functional plumbing, plating, vents and antennas that sell scale."""
    for s in (-1.0, 1.0):
        tag = "P" if s < 0 else "S"
        # Coolant / propellant runs in the nacelle-fuselage junction, clamped every metre.
        for k, (y, r) in enumerate(((0.66, 0.045), (0.75, 0.035))):
            cylinder("Pipe_Junction_%s%d" % (tag, k), (s * (3.99 + 0.02 * k), y, -4.1), (s * (3.99 + 0.02 * k), y, 6.55), r,
                     m["metal"] if k == 0 else m["paint_grey"], verts=12)
        for k in range(11):
            box("Pipe_Clamp_%s%d" % (tag, k), (s * 4.0, 0.7, -3.9 + k * 1.0), (0.09, 0.2, 0.06), m["metal_dark"], bevel=0.01)
        # Conformal propellant tank under the nacelle's inboard edge.
        cylinder("Nacelle_Tank_%s" % tag, (s * 4.15, -1.2, -0.6), (s * 4.15, -1.2, 5.8), 0.26, m["paint_grey"], verts=20, bevel=0.02)
        for z in (-0.6, 5.8):
            sphere("Nacelle_TankCap_%s%d" % (tag, int(z * 10)), (s * 4.15, -1.2, z), 0.26, m["paint_grey"], scale=(1.0, 1.0, 0.55))
        for k in range(4):
            box("Nacelle_TankStrap_%s%d" % (tag, k), (s * 4.15, -1.2, 0.3 + k * 1.6), (0.56, 0.56, 0.07), m["metal_dark"], bevel=0.02)
        # Airlock flank plating.
        for k, (z0, z1) in enumerate(((7.2, 8.15), (9.45, 10.25))):
            box("Airlock_SidePlate_%s%d" % (tag, k), (s * 2.815, -0.2, (z0 + z1) * 0.5), (0.03, 2.3, z1 - z0), m["paint"], bevel=0.01)
        # Cockpit cheek vent + step plate.
        box("Cockpit_VentFrame_%s" % tag, (s * 2.975, -1.05, -6.1), (0.03, 0.42, 1.3), m["composite"], bevel=0.01)
        for k in range(8):
            box("Cockpit_VentSlat_%s%d" % (tag, k), (s * 2.99, -1.05, -6.65 + k * 0.155), (0.03, 0.34, 0.05), m["metal_dark"], bevel=0.0)
        # Belly plating outboard of the keel.
        for k, (z0, z1) in enumerate(((-4.3, -1.6), (-1.4, 1.9), (2.8, 5.2))):
            box("Belly_Plate_%s%d" % (tag, k), (s * 3.25, -1.965, (z0 + z1) * 0.5), (0.85, 0.03, z1 - z0), m["paint"], bevel=0.01)
        # Airlock roof grab rail.
        bar("Airlock_RoofRail_%s" % tag, (s * 1.6, 1.98, 7.4), (s * 1.6, 1.98, 10.0), 0.035, m["paint_orange"], bevel=0.0)
        for z in (7.4, 8.7, 10.0):
            bar("Airlock_RoofRailPost_%s%d" % (tag, int(z * 10)), (s * 1.6, 1.85, z), (s * 1.6, 1.98, z), 0.03, m["metal"], bevel=0.0)
    # Ventral blade antenna + transponder dome aft of the keel.
    loft("Belly_BladeAntenna", [(4.4, [(-0.03, -1.95), (0.03, -1.95), (0.03, -1.96), (-0.03, -1.96)]),
                                (5.1, [(-0.03, -2.45), (0.03, -2.45), (0.03, -1.95), (-0.03, -1.95)]),
                                (5.3, [(-0.02, -2.45), (0.02, -2.45), (0.02, -1.95), (-0.02, -1.95)])], m["metal_dark"], bevel=0.008)
    sphere("Belly_TransponderDome", (0.0, -1.95, 6.2), 0.22, m["composite"], scale=(1.0, 0.45, 1.0))
    sphere("Nose_ProximityDome", (0.0, -1.9, -8.6), 0.14, m["lens"], scale=(1.0, 0.45, 1.0))


def build_ship():
    m = build_materials()
    build_cockpit(m)
    build_fuselage(m)
    build_airlock(m)
    build_nacelles(m)
    build_dorsal_mast(m)
    build_details(m)
    return m


# ----------------------------------------------------------------------------------------------------
# Bake & export
# ----------------------------------------------------------------------------------------------------

def apply_and_join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        if o.matrix_world != Matrix.Identity(4):
            o.data.transform(o.matrix_world)
            o.matrix_world = Matrix.Identity(4)
    bpy.ops.object.convert(target="MESH")
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active
    joined.name = name
    joined.data.name = name
    return joined


def unwrap(obj, margin=0.0015):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60.0), island_margin=margin, area_weight=0.0,
                             correct_aspect=True, scale_to_bounds=False)
    bpy.ops.uv.pack_islands(rotate=True, margin=margin)
    bpy.ops.object.mode_set(mode="OBJECT")


def new_image(name, size, color_space, alpha=False, fill=(0.0, 0.0, 0.0, 1.0)):
    img = bpy.data.images.new(name, size, size, alpha=alpha, float_buffer=True)
    img.colorspace_settings.name = color_space
    img.generated_color = fill
    return img


def route(mat, channel):
    """Route one channel to the material output for an EMIT bake (or restore the BSDF)."""
    nt = mat.node_tree
    out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    if channel == "bsdf":
        nt.links.new(bsdf.outputs[0], out.inputs["Surface"])
        return
    emit = next((n for n in nt.nodes if n.type == "EMISSION"), None)
    if emit is None:
        emit = nt.nodes.new("ShaderNodeEmission")
    for l in list(emit.inputs["Color"].links):
        nt.links.remove(l)
    src = {
        "base": bsdf.inputs["Base Color"],
        "metal": bsdf.inputs["Metallic"],
        "rough": bsdf.inputs["Roughness"],
        "emit": bsdf.inputs["Emission Color"],
    }[channel]
    if src.links:
        nt.links.new(src.links[0].from_socket, emit.inputs["Color"])
    else:
        v = src.default_value
        emit.inputs["Color"].default_value = (v, v, v, 1.0) if isinstance(v, float) else tuple(v)
    if channel == "emit":
        # Principled's Emission Color defaults to white with zero strength: only real emitters contribute.
        strength = float(mat.get("emit_strength", 0.0))
        emit.inputs["Strength"].default_value = strength / 10.0  # stored as 0..1, factor re-applied on export
    else:
        emit.inputs["Strength"].default_value = 1.0
    nt.links.new(emit.outputs[0], out.inputs["Surface"])


def set_bake_target(mats, img):
    for mat in mats:
        nt = mat.node_tree
        tex = next((n for n in nt.nodes if n.type == "TEX_IMAGE" and n.label == "BAKE"), None)
        if tex is None:
            tex = next((n for n in nt.nodes if n.type == "TEX_IMAGE" and n.image is None), None)
            if tex is None:
                tex = nt.nodes.new("ShaderNodeTexImage")
            tex.label = "BAKE"
        tex.image = img
        for n in nt.nodes:
            n.select = False
        tex.select = True
        nt.nodes.active = tex


def bake(obj, mats, size):
    scene = bpy.context.scene
    scene.cycles.samples = 32
    scene.cycles.use_denoising = False
    scene.render.bake.margin = 8
    scene.render.bake.margin_type = "EXTEND"
    scene.render.bake.use_clear = True
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    imgs = {}
    jobs = [("albedo", "base", "sRGB"), ("rough", "rough", "Non-Color"), ("metal", "metal", "Non-Color"),
            ("emit", "emit", "sRGB")]
    for key, channel, cs in jobs:
        img = new_image("wren_" + key, size, cs)
        set_bake_target(mats, img)
        for mat in mats:
            route(mat, channel)
        print("[wren] baking", key)
        bpy.ops.object.bake(type="EMIT")
        imgs[key] = img
    for mat in mats:
        route(mat, "bsdf")
    img = new_image("wren_normal", size, "Non-Color", fill=(0.5, 0.5, 1.0, 1.0))
    set_bake_target(mats, img)
    scene.render.bake.normal_space = "TANGENT"
    print("[wren] baking normal")
    bpy.ops.object.bake(type="NORMAL")
    imgs["normal"] = img
    img = new_image("wren_ao", size, "Non-Color", fill=(1.0, 1.0, 1.0, 1.0))
    set_bake_target(mats, img)
    bpy.context.scene.world.light_settings.distance = 0.6
    scene.cycles.samples = 64
    print("[wren] baking ao")
    bpy.ops.object.bake(type="AO")
    imgs["ao"] = img
    return imgs


def save_png(img, path, color_space):
    """Write a float bake buffer to an 8-bit PNG without any display transform.
    sRGB maps get the exact piecewise sRGB OETF; Non-Color maps are written raw."""
    w, h = img.size
    a = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(a)
    a = a.reshape(h, w, 4)
    rgb = np.clip(a[..., :3], 0.0, 1.0)
    if color_space == "sRGB":
        rgb = np.where(rgb <= 0.0031308, rgb * 12.92, 1.055 * np.power(rgb, 1.0 / 2.4) - 0.055)
    out = np.ones((h, w, 4), dtype=np.float32)
    out[..., :3] = rgb
    byte = bpy.data.images.new(os.path.basename(path), w, h, alpha=False, float_buffer=False)
    byte.colorspace_settings.name = "Non-Color"  # store the already-encoded values verbatim
    byte.pixels.foreach_set(out.ravel())
    byte.filepath_raw = path
    byte.file_format = "PNG"
    byte.save()
    byte.colorspace_settings.name = color_space
    return byte


def pack_textures(imgs, size):
    os.makedirs(TEX_DIR, exist_ok=True)

    def px(img):
        a = np.empty(size * size * 4, dtype=np.float32)
        img.pixels.foreach_get(a)
        return a.reshape(size, size, 4)

    ao, rough, metal = px(imgs["ao"]), px(imgs["rough"]), px(imgs["metal"])
    orm = np.ones((size, size, 4), dtype=np.float32)
    orm[..., 0] = np.clip(0.35 + 0.65 * ao[..., 0], 0.0, 1.0)  # keep AO gentle; Godot SSAO adds the rest
    orm[..., 1] = np.clip(rough[..., 0], 0.04, 1.0)
    orm[..., 2] = np.clip(metal[..., 0], 0.0, 1.0)
    orm_img = new_image("wren_orm", size, "Non-Color")
    orm_img.pixels.foreach_set(orm.ravel())

    # Albedo: PBR-valid range (no pure black / white).
    alb = px(imgs["albedo"])
    alb[..., :3] = np.clip(alb[..., :3], 0.012, 0.9)
    imgs["albedo"].pixels.foreach_set(alb.ravel())

    out = {
        "albedo": save_png(imgs["albedo"], os.path.join(TEX_DIR, "wren_hull_albedo.png"), "sRGB"),
        "orm": save_png(orm_img, os.path.join(TEX_DIR, "wren_hull_orm.png"), "Non-Color"),
        "normal": save_png(imgs["normal"], os.path.join(TEX_DIR, "wren_hull_normal.png"), "Non-Color"),
        "emit": save_png(imgs["emit"], os.path.join(TEX_DIR, "wren_hull_emission.png"), "sRGB"),
    }
    return out


def make_game_material(tex):
    mat = bpy.data.materials.new("WrenHull")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    out = nt.nodes["Material Output"]
    alb = nt.nodes.new("ShaderNodeTexImage")
    alb.image = tex["albedo"]
    nt.links.new(alb.outputs["Color"], bsdf.inputs["Base Color"])
    orm = nt.nodes.new("ShaderNodeTexImage")
    orm.image = tex["orm"]
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(orm.outputs["Color"], sep.inputs[0])
    nt.links.new(sep.outputs[1], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs[2], bsdf.inputs["Metallic"])
    # glTF occlusion via the exporter's custom output group.
    grp = bpy.data.node_groups.get("glTF Material Output")
    if grp is None:
        grp = bpy.data.node_groups.new("glTF Material Output", "ShaderNodeTree")
        grp.interface.new_socket("Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    gnode = nt.nodes.new("ShaderNodeGroup")
    gnode.node_tree = grp
    nt.links.new(sep.outputs[0], gnode.inputs["Occlusion"])
    nrm = nt.nodes.new("ShaderNodeTexImage")
    nrm.image = tex["normal"]
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(nrm.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    em = nt.nodes.new("ShaderNodeTexImage")
    em.image = tex["emit"]
    nt.links.new(em.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 10.0
    mat.use_backface_culling = True
    _ = out
    return mat


def export_gltf(objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    path = os.path.join(OUT_DIR, "wren_hull.gltf")
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLTF_SEPARATE", use_selection=True, export_yup=True,
        export_apply=True, export_texcoords=True, export_normals=True, export_tangents=True,
        export_materials="EXPORT", export_image_format="AUTO", export_texture_dir="textures",
        export_cameras=False, export_lights=False, export_animations=False, export_extras=True,
    )
    print("[wren] exported", path)


# ----------------------------------------------------------------------------------------------------
# Beauty renders
# ----------------------------------------------------------------------------------------------------

def setup_render_world():
    scene = bpy.context.scene
    world = bpy.data.worlds.new("Space")
    scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    bg = nt.nodes["Background"]
    tc = nt.nodes.new("ShaderNodeTexCoord")
    vor = nt.nodes.new("ShaderNodeTexVoronoi")
    vor.inputs["Scale"].default_value = 420.0
    nt.links.new(tc.outputs["Generated"], vor.inputs["Vector"])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.0
    ramp.color_ramp.elements[0].color = (1.0, 1.0, 1.0, 1.0)
    ramp.color_ramp.elements[1].position = 0.03
    ramp.color_ramp.elements[1].color = (0.0, 0.0, 0.0, 1.0)
    nt.links.new(vor.outputs["Distance"], ramp.inputs["Fac"])
    grad = nt.nodes.new("ShaderNodeMix")
    grad.data_type = "RGBA"
    grad.blend_type = "ADD"
    grad.inputs["Factor"].default_value = 1.0
    ins = [s for s in grad.inputs if s.type == "RGBA"]
    ins[0].default_value = (0.004, 0.005, 0.009, 1.0)
    nt.links.new(ramp.outputs["Color"], ins[1])
    nt.links.new([s for s in grad.outputs if s.type == "RGBA"][0], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = 0.6

    sun = bpy.data.lights.new("Key", "SUN")
    sun.energy = 4.5
    sun.color = (1.0, 0.95, 0.88)
    sun.angle = math.radians(0.6)
    so = bpy.data.objects.new("Key", sun)
    so.rotation_euler = (math.radians(52), math.radians(8), math.radians(-38))
    scene.collection.objects.link(so)
    fill = bpy.data.lights.new("Bounce", "AREA")
    fill.energy = 2500.0
    fill.size = 30.0
    fill.color = (0.55, 0.65, 0.95)
    fo = bpy.data.objects.new("Bounce", fill)
    fo.location = G(-10.0, -18.0, 6.0)
    fo.rotation_euler = Vector((0, 0, 0)).to_track_quat("Z", "Y").to_euler()
    look_at(fo, G(0.0, 0.0, 0.0))
    scene.collection.objects.link(fo)
    rim = bpy.data.lights.new("Rim", "AREA")
    rim.energy = 4000.0
    rim.size = 12.0
    rim.color = (0.9, 0.95, 1.0)
    ro = bpy.data.objects.new("Rim", rim)
    ro.location = G(14.0, 8.0, 22.0)
    look_at(ro, G(0.0, 0.0, 0.0))
    scene.collection.objects.link(ro)
    scene.render.resolution_x = 1920
    scene.render.resolution_y = 1080
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.cycles.use_denoising = True


def look_at(obj, target):
    d = target - obj.location
    obj.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


def render_shots(prefix, samples, only=None):
    scene = bpy.context.scene
    scene.cycles.samples = samples
    os.makedirs(RENDER_DIR, exist_ok=True)
    cam_data = bpy.data.cameras.new("Cam")
    cam = bpy.data.objects.new("Cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    shots = {
        "front34": (G(-15.0, 5.5, -22.0), G(0.0, -0.4, -1.0), 50),
        "rear34": (G(13.0, 4.0, 22.0), G(0.0, -0.2, 3.0), 50),
        "profile": (G(-34.0, 0.8, 0.0), G(0.0, 0.0, 0.0), 40),
        "top": (G(9.0, 22.0, 6.0), G(0.0, 0.0, 0.0), 45),
        "belly": (G(-10.0, -13.0, -10.0), G(0.0, -1.5, 0.0), 45),
        "nacelle_detail": (G(9.5, 1.2, 13.5), G(4.55, -0.3, 7.5), 85),
        "cockpit_detail": (G(-8.5, 3.6, -19.0), G(0.0, 0.2, -8.5), 50),
    }
    for name, (loc, target, lens) in shots.items():
        if only and name not in only:
            continue
        cam.location = loc
        look_at(cam, target)
        cam_data.lens = lens
        scene.render.filepath = os.path.join(RENDER_DIR, "%s_%s.png" % (prefix, name))
        print("[wren] rendering", name)
        bpy.ops.render.render(write_still=True)


# ----------------------------------------------------------------------------------------------------

def render_exported():
    reset_scene()
    bpy.ops.import_scene.gltf(filepath=os.path.join(OUT_DIR, "wren_hull.gltf"))
    setup_render_world()
    render_shots("wren", 192, only=tuple(argv[argv.index("--shots") + 1].split(",")) if "--shots" in argv else None)


def main():
    if "--render-only" in argv:
        render_exported()
        return
    reset_scene()
    mats = build_ship()
    bpy.context.view_layer.update()
    hull_objs = [o for o, k in PARTS if k == "hull"]
    tris = 0
    if PREVIEW:
        setup_render_world()
        bpy.context.scene.render.resolution_percentage = 50
        render_shots("preview", 32, only=("front34", "cockpit_detail", "profile"))
        return
    hull = apply_and_join(hull_objs, "WrenHull")
    for poly in hull.data.polygons:
        tris += len(poly.vertices) - 2
    print("[wren] hull triangles:", tris)
    unwrap(hull)
    bake_mats = [s.material for s in hull.material_slots if s.material]
    bpy.context.scene.world = bpy.data.worlds.new("BakeWorld")
    imgs = bake(hull, bake_mats, BAKE_SIZE)
    tex = pack_textures(imgs, BAKE_SIZE)
    game = make_game_material(tex)
    hull.data.materials.clear()
    hull.data.materials.append(game)
    for poly in hull.data.polygons:
        poly.material_index = 0
    others = [o for o, k in PARTS if k in ("glass", "glow")]
    for o in others:
        bpy.ops.object.select_all(action="DESELECT")
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.convert(target="MESH")
    export_gltf([hull] + others)
    if SAVE_BLEND:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, "tools", "blender", "wren", "wren_build.blend"))
    if RENDER:
        setup_render_world()
        render_shots("wren", 256)


main()
