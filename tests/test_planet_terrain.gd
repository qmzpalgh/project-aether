extends "res://tests/test_case.gd"
## Stage 4b: deterministic landable heightfield.

const PlanetTerrainScript := preload("res://src/core/astro/planet_terrain.gd")
const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const R := 1.5e6

var _t: PlanetTerrainScript = null


func before_each() -> void:
	_t = PlanetTerrainScript.create(R)


func _dirs(count: int, seed_value: int = 7) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var out: Array = []
	for _i in range(count):
		out.append(Vector3dScript.new(rng.randfn(), rng.randfn(), rng.randfn()).normalized())
	return out


func test_deterministic_for_seed() -> void:
	var other := PlanetTerrainScript.create(R)
	var reseeded := PlanetTerrainScript.create(R, 1.0, 99)
	var differs := false
	for d in _dirs(50):
		assert_eq(_t.height_at(d.x, d.y, d.z), other.height_at(d.x, d.y, d.z))
		differs = differs or absf(_t.height_at(d.x, d.y, d.z) - reseeded.height_at(d.x, d.y, d.z)) > 1.0
	assert_true(differs, "seed changes terrain")


func test_relief_has_craters_and_stays_bounded() -> void:
	var lo := INF
	var hi := -INF
	for d in _dirs(2000):
		var h := _t.height_at(d.x, d.y, d.z)
		lo = minf(lo, h)
		hi = maxf(hi, h)
	assert_lt(lo, -600.0, "basins / craters")
	assert_gt(hi, 600.0, "ridges")
	assert_gt(lo, -3500.0)
	assert_lt(hi, 3500.0)


func test_sample_matches_analytic_height_and_facets() -> void:
	for d in _dirs(60):
		var s := _t.sample(d.mul_scalar(R + 500.0))
		assert_almost_eq(s.height_m, _t.height_at(d.x, d.y, d.z), 3.0, "4.5 m facets follow the heightfield")
		assert_almost_eq(s.altitude_m, R + 500.0 - s.radius_m, 1e-6)
		assert_gt(s.normal.dot(s.up), 0.5)


func test_lattice_agrees_with_mesh_patch() -> void:
	var patch := _t.build_patch(2, 70000, 90000, 16, 1, true)
	assert_eq(patch.vertices.size(), 17 * 17)
	for k in [0, 20, 144, 288]:
		var p := patch.center_d.add(Vector3dScript.from_vector3(patch.vertices[k]))
		assert_lt(absf(_t.altitude(p)), 1e-2, "collider / mesh vertex lies on the sampled surface")
	# Facet interior: centroid of one triangle.
	var c := (patch.vertices[0] + patch.vertices[1] + patch.vertices[18]) / 3.0
	assert_lt(absf(_t.altitude(patch.center_d.add(Vector3dScript.from_vector3(c)))), 1e-2)


func test_locate_round_trip_and_face_seams() -> void:
	for face in range(6):
		for uv in [[0.1, -0.4], [-0.9, 0.95], [0.0, 0.0]]:
			var loc := PlanetTerrainScript.locate(PlanetTerrainScript.face_direction(face, uv[0], uv[1]))
			assert_eq(loc[0], face)
			assert_almost_eq(loc[1], (uv[0] + 1.0) * 0.5 * PlanetTerrainScript.GRID_CELLS, 1e-3)
			assert_almost_eq(loc[2], (uv[1] + 1.0) * 0.5 * PlanetTerrainScript.GRID_CELLS, 1e-3)
	# Crossing the +X / +Y seam is continuous.
	var a := _t.sample(Vector3dScript.new(1.0, 1.0 - 1e-8, 0.3).normalized().mul_scalar(R))
	var b := _t.sample(Vector3dScript.new(1.0, 1.0 + 1e-8, 0.3).normalized().mul_scalar(R))
	assert_almost_eq(a.height_m, b.height_m, 0.05)


func test_grid_indices_face_outward() -> void:
	var patch := _t.build_patch(4, 1000, 1000, 4, 1, false)
	var idx := PlanetTerrainScript.grid_indices(4)
	assert_eq(idx.size(), 4 * 4 * 6)
	var up := patch.center_d.normalized().to_vector3()
	for t in range(0, idx.size(), 3):
		var p0 := patch.vertices[idx[t]]
		var n := (patch.vertices[idx[t + 2]] - p0).cross(patch.vertices[idx[t + 1]] - p0)
		assert_gt(n.dot(up), 0.0, "clockwise winding seen from outside")


func test_flat_terrain() -> void:
	var flat := PlanetTerrainScript.create(R, 0.0)
	var s := flat.sample(Vector3dScript.new(0.0, R + 12.0, 0.0))
	assert_almost_eq(s.altitude_m, 12.0, 1e-9)
	assert_eq(s.normal, Vector3.UP)
