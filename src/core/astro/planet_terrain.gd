class_name PlanetTerrain
extends RefCounted
## Deterministic 1:1 crater / ridge heightfield on an equal-angle cube-sphere lattice.
##
## `sample` intersects the actual finest-level lattice triangles, so wheels, hull guard, collision tiles, and
## the finest mesh all see the same surface. `height_at` and the bulk builders hold no mutable state and are
## safe to call from worker threads; `sample` caches and belongs to the main thread.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const CHUNK_CELLS := 32
const MAX_LEVEL := 14
## Finest lattice cells along one cube-face edge.
const GRID_CELLS := CHUNK_CELLS << MAX_LEVEL
const CACHE_LIMIT := 20000
const DEFAULT_SEED := 4204

# Cube faces as [normal, a, b] with a x b = normal.
const FACE_N := [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]]
const FACE_A := [[0, 1, 0], [0, 0, 1], [0, 0, 1], [1, 0, 0], [1, 0, 0], [0, 1, 0]]
const FACE_B := [[0, 0, 1], [0, 1, 0], [1, 0, 0], [0, 0, 1], [0, 1, 0], [1, 0, 0]]

const BASIN_AMP := 1200.0
const RIDGE_AMP := 800.0
const HILL_AMP := 90.0
const FINE_AMP := 2.5
# Crater tiers: cell wavelength (m), depth (m).
const CRATER_TIERS := [[40000.0, 900.0], [5000.0, 260.0], [600.0, 45.0], [110.0, 3.5]]
const CRATER_RADIUS_CELLS := 0.42
const CRATER_RIM := 0.3


class SurfaceSample extends RefCounted:
	## Distance from the body centre to the terrain along the sampled radial.
	var radius_m: float = 0.0
	## Terrain height above the datum radius.
	var height_m: float = 0.0
	## Sampled point's height above the terrain.
	var altitude_m: float = 0.0
	## Terrain facet normal and radial up, in moon axes.
	var normal: Vector3 = Vector3.UP
	var up: Vector3 = Vector3.UP


## Mesh / collider arrays for a lattice patch; vertices are relative to `center_d`.
class Patch extends RefCounted:
	var center_d: Vector3dScript = null
	var vertices: PackedVector3Array
	var normals: PackedVector3Array
	var heights: PackedFloat32Array


var radius_m: float = 1.0
var relief_scale: float = 1.0

var _basin: FastNoiseLite = null
var _ridge: FastNoiseLite = null
var _hill: FastNoiseLite = null
var _fine: FastNoiseLite = null
var _craters: Array[FastNoiseLite] = []
var _cache: Dictionary = {}


static func create(p_radius_m: float, p_relief_scale: float = 1.0, p_seed: int = DEFAULT_SEED) -> PlanetTerrain:
	var t := new()
	t.radius_m = p_radius_m
	t.relief_scale = p_relief_scale
	t._basin = _make_noise(p_seed, 400000.0, 2, FastNoiseLite.FRACTAL_FBM)
	t._ridge = _make_noise(p_seed + 1, 60000.0, 4, FastNoiseLite.FRACTAL_RIDGED)
	t._hill = _make_noise(p_seed + 2, 6000.0, 4, FastNoiseLite.FRACTAL_FBM)
	t._fine = _make_noise(p_seed + 3, 300.0, 2, FastNoiseLite.FRACTAL_FBM)
	for i in range(CRATER_TIERS.size()):
		var n := _make_noise(p_seed + 10 + i, CRATER_TIERS[i][0], 1, FastNoiseLite.FRACTAL_NONE)
		n.noise_type = FastNoiseLite.TYPE_CELLULAR
		n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
		n.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
		t._craters.append(n)
	return t


static func _make_noise(p_seed: int, wavelength: float, octaves: int, fractal: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = p_seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 1.0 / wavelength
	n.fractal_type = fractal
	n.fractal_octaves = octaves
	return n


## Height above datum for a unit direction.
func height_at(dx: float, dy: float, dz: float) -> float:
	if relief_scale == 0.0:
		return 0.0
	var x := dx * radius_m
	var y := dy * radius_m
	var z := dz * radius_m
	var h := (
		_basin.get_noise_3d(x, y, z) * BASIN_AMP
		+ _ridge.get_noise_3d(x, y, z) * RIDGE_AMP
		+ _hill.get_noise_3d(x, y, z) * HILL_AMP
		+ _fine.get_noise_3d(x, y, z) * FINE_AMP
	)
	for i in range(4):
		# F1 distance is reported as distance - 1. Off-surface cell centres give shallow, flat-floored craters.
		var t := (_craters[i].get_noise_3d(x, y, z) + 1.0) / CRATER_RADIUS_CELLS
		if t < 1.0:
			h += (-1.0 + (1.0 + CRATER_RIM) * t * t) * float(CRATER_TIERS[i][1])
		else:
			h += CRATER_RIM * exp((1.0 - t) * 4.0) * float(CRATER_TIERS[i][1])
	return h * relief_scale


## Unit direction of a face coordinate in [-1, 1], as [x, y, z] doubles.
static func face_direction(face: int, u: float, v: float) -> Vector3dScript:
	var tu := tan(u * PI * 0.25)
	var tv := tan(v * PI * 0.25)
	var inv := 1.0 / sqrt(1.0 + tu * tu + tv * tv)
	var n: Array = FACE_N[face]
	var a: Array = FACE_A[face]
	var b: Array = FACE_B[face]
	return Vector3dScript.new(
		(n[0] + a[0] * tu + b[0] * tv) * inv,
		(n[1] + a[1] * tu + b[1] * tv) * inv,
		(n[2] + a[2] * tu + b[2] * tv) * inv
	)


## Face index and continuous finest-lattice coordinates of a direction: [face, fi, fj].
static func locate(dir: Vector3dScript) -> Array:
	var ax := absf(dir.x)
	var ay := absf(dir.y)
	var az := absf(dir.z)
	var face := 0
	if ax >= ay and ax >= az:
		face = 0 if dir.x >= 0.0 else 1
	elif ay >= az:
		face = 2 if dir.y >= 0.0 else 3
	else:
		face = 4 if dir.z >= 0.0 else 5
	var n: Array = FACE_N[face]
	var a: Array = FACE_A[face]
	var b: Array = FACE_B[face]
	var dn: float = dir.x * n[0] + dir.y * n[1] + dir.z * n[2]
	var tu: float = (dir.x * a[0] + dir.y * a[1] + dir.z * a[2]) / dn
	var tv: float = (dir.x * b[0] + dir.y * b[1] + dir.z * b[2]) / dn
	return [
		face,
		(atan(tu) / (PI * 0.25) + 1.0) * 0.5 * GRID_CELLS,
		(atan(tv) / (PI * 0.25) + 1.0) * 0.5 * GRID_CELLS,
	]


## Moon-relative position of a finest-lattice vertex.
func lattice_point(face: int, i: int, j: int) -> Vector3dScript:
	var d := face_direction(face, 2.0 * i / GRID_CELLS - 1.0, 2.0 * j / GRID_CELLS - 1.0)
	var key := (face << 48) | (i << 24) | j
	var h: float
	if _cache.has(key):
		h = _cache[key]
	else:
		if _cache.size() > CACHE_LIMIT:
			_cache.clear()
		h = height_at(d.x, d.y, d.z)
		_cache[key] = h
	return d.mul_scalar(radius_m + h)


## Exact surface query under a moon-relative point.
func sample(pos: Vector3dScript) -> SurfaceSample:
	var out := SurfaceSample.new()
	var dist := pos.length()
	var dir := pos.normalized()
	out.up = dir.to_vector3()
	if dist <= 0.0:
		return out
	if relief_scale == 0.0:
		out.radius_m = radius_m
		out.altitude_m = dist - radius_m
		out.normal = out.up
		return out
	var loc := locate(dir)
	var face: int = loc[0]
	var i := clampi(int(loc[1]), 0, GRID_CELLS - 1)
	var j := clampi(int(loc[2]), 0, GRID_CELLS - 1)
	var p0 := lattice_point(face, i, j)
	var p11 := lattice_point(face, i + 1, j + 1)
	var e1: Vector3dScript
	var e2: Vector3dScript
	if float(loc[1]) - i >= float(loc[2]) - j:
		e1 = lattice_point(face, i + 1, j).sub(p0)
		e2 = p11.sub(p0)
	else:
		e1 = p11.sub(p0)
		e2 = lattice_point(face, i, j + 1).sub(p0)
	var n := e1.cross(e2).normalized()
	out.radius_m = n.dot(p0) / n.dot(dir)
	out.height_m = out.radius_m - radius_m
	out.altitude_m = dist - out.radius_m
	out.normal = n.to_vector3()
	return out


## Height above terrain of a moon-relative point.
func altitude(pos: Vector3dScript) -> float:
	return sample(pos).altitude_m


## Coarse analytic altitude that skips the lattice (fine for far / fast phases).
func altitude_approx(pos: Vector3dScript) -> float:
	var d := pos.normalized()
	return pos.length() - radius_m - height_at(d.x, d.y, d.z)


## Vertices of a (cells + 1)^2 lattice patch starting at finest-lattice (i0, j0) with the given stride.
## Thread-safe: never touches the cache.
func build_patch(
	face: int, i0: int, j0: int, cells: int, stride: int, with_normals: bool
) -> Patch:
	var patch := Patch.new()
	var border := 1 if with_normals else 0
	var side := cells + 1 + 2 * border
	var tu := PackedFloat64Array()
	var tv := PackedFloat64Array()
	tu.resize(side)
	tv.resize(side)
	for k in range(side):
		tu[k] = tan((2.0 * (i0 + (k - border) * stride) / GRID_CELLS - 1.0) * PI * 0.25)
		tv[k] = tan((2.0 * (j0 + (k - border) * stride) / GRID_CELLS - 1.0) * PI * 0.25)
	var n: Array = FACE_N[face]
	var a: Array = FACE_A[face]
	var b: Array = FACE_B[face]
	var mid := cells * stride * 0.5
	var center_dir := face_direction(
		face, 2.0 * (i0 + mid) / GRID_CELLS - 1.0, 2.0 * (j0 + mid) / GRID_CELLS - 1.0
	)
	var center := center_dir.mul_scalar(
		radius_m + height_at(center_dir.x, center_dir.y, center_dir.z)
	)
	patch.center_d = center

	var points := PackedVector3Array()
	var heights := PackedFloat32Array()
	points.resize(side * side)
	heights.resize(side * side)
	var idx := 0
	for ky in range(side):
		var tvk := tv[ky]
		var bx: float = n[0] + b[0] * tvk
		var by: float = n[1] + b[1] * tvk
		var bz: float = n[2] + b[2] * tvk
		for kx in range(side):
			var tuk := tu[kx]
			var inv := 1.0 / sqrt(1.0 + tuk * tuk + tvk * tvk)
			var dx: float = (bx + a[0] * tuk) * inv
			var dy: float = (by + a[1] * tuk) * inv
			var dz: float = (bz + a[2] * tuk) * inv
			var h := height_at(dx, dy, dz)
			var r := radius_m + h
			points[idx] = Vector3(dx * r - center.x, dy * r - center.y, dz * r - center.z)
			heights[idx] = h
			idx += 1
	if not with_normals:
		patch.vertices = points
		patch.heights = heights
		return patch

	var count := cells + 1
	patch.vertices.resize(count * count)
	patch.normals.resize(count * count)
	patch.heights.resize(count * count)
	idx = 0
	for ky in range(1, count + 1):
		for kx in range(1, count + 1):
			var s := ky * side + kx
			patch.vertices[idx] = points[s]
			patch.normals[idx] = (points[s + 1] - points[s - 1]).cross(
				points[s + side] - points[s - side]
			).normalized()
			patch.heights[idx] = heights[s]
			idx += 1
	return patch


## Clockwise-front (Godot) triangle indices for a (cells + 1)^2 grid, split along the (0,0)-(1,1) diagonal.
static func grid_indices(cells: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var w := cells + 1
	for y in range(cells):
		for x in range(cells):
			var p := y * w + x
			out.append_array([p, p + w + 1, p + 1, p, p + w, p + w + 1])
	return out
