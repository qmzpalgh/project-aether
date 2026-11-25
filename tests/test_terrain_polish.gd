extends "res://tests/test_case.gd"
## Stage 7: terrain variety (P-03) and geomorph data (P-01).

const PlanetTerrainScript := preload("res://src/core/astro/planet_terrain.gd")
const PlanetTerrainViewScript := preload("res://src/physics/planet_terrain_view.gd")
const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const R := 1.5e6


func _varied() -> PlanetTerrainScript:
	var t := PlanetTerrainScript.create(R)
	t.variation_enabled = true
	return t


func test_variation_is_deterministic_bounded_and_opt_in() -> void:
	var a := _varied()
	var b := _varied()
	var plain := PlanetTerrainScript.create(R)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var differs := 0
	for _k in range(2000):
		var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		var h := a.height_at(d.x, d.y, d.z)
		assert_eq(h, b.height_at(d.x, d.y, d.z))
		assert_lt(absf(h), PlanetTerrainViewScript.RELIEF_BOUND_M * 2.0, "relief")
		differs += 1 if absf(h - plain.height_at(d.x, d.y, d.z)) > 1.0 else 0
	assert_gt(differs, 1500)


func test_regions_have_different_roughness() -> void:
	var t := _varied()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var low := INF
	var high := 0.0
	for _k in range(60):
		var n := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		var side := n.cross(Vector3.UP).normalized()
		var sum := 0.0
		var last := 0.0
		for i in range(40):
			var d := (n + side * (i * 1200.0 / R)).normalized()
			var h := t.height_at(d.x, d.y, d.z)
			sum += absf(h - last) if i > 0 else 0.0
			last = h
		low = minf(low, sum)
		high = maxf(high, sum)
	assert_gt(high / low, 2.0, "regions must differ: %.0f vs %.0f" % [low, high])


func test_sample_matches_lattice_when_varied() -> void:
	var t := _varied()
	var s := t.sample(Vector3dScript.new(0.3, 0.8, 0.5).normalized().mul_scalar(R))
	assert_true(is_finite(s.radius_m) and absf(s.height_m) < 5000.0)
	var again := t.sample(Vector3dScript.new(0.3, 0.8, 0.5).normalized().mul_scalar(s.radius_m))
	assert_almost_eq(again.altitude_m, 0.0, 1e-3)


func test_morph_targets_interpolate_the_parent_surface() -> void:
	var t := _varied()
	var cells := PlanetTerrainScript.CHUNK_CELLS
	var stride := 1 << 8
	var patch := t.build_patch(0, 0, 0, cells, stride, true)
	var offsets := PlanetTerrainViewScript.compute_morph_offsets(patch.vertices, cells)
	var w := cells + 1
	for y in range(0, w, 2):
		for x in range(0, w, 2):
			assert_eq(offsets[y * w + x], Vector3.ZERO, "shared vertices do not move")
	var p := 3 * w + 5
	var expect := (patch.vertices[p - w - 1] + patch.vertices[p + w + 1]) * 0.5
	assert_almost_eq((patch.vertices[p] + offsets[p]).distance_to(expect), 0.0, 0.1, "diagonal midpoint")
	var q := 4 * w + 5
	expect = (patch.vertices[q - 1] + patch.vertices[q + 1]) * 0.5
	assert_almost_eq((patch.vertices[q] + offsets[q]).distance_to(expect), 0.0, 0.1, "edge midpoint")


## Crater cells hide their own borders: no height step may exceed what the slopes allow at 1 m spacing.
func test_varied_surface_is_continuous() -> void:
	var t := _varied()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var worst := 0.0
	for _k in range(20):
		var n := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		var base := Vector3dScript.from_vector3(n).normalized()
		var side := Vector3dScript.from_vector3(n.cross(Vector3.UP)).normalized()
		var last := NAN
		for i in range(1500):
			var d := base.add(side.mul_scalar(i * 4.0 / R)).normalized()
			var h := t.height_at(d.x, d.y, d.z)
			if not is_nan(last):
				worst = maxf(worst, absf(h - last))
			last = h
	assert_lt(worst, 12.0, "largest 4 m step %.2f" % worst)


func test_vertex_grain_has_no_periodic_ramp() -> void:
	var n := 256
	var vals := PackedFloat64Array()
	vals.resize(n)
	var sum := 0.0
	for i in range(n):
		var g := PlanetTerrainViewScript.vertex_grain(1, i * 128, 7 * 128)
		assert_eq(g, PlanetTerrainViewScript.vertex_grain(1, i * 128, 7 * 128))
		assert_true(g >= 0.0 and g <= 1.0)
		vals[i] = g
		sum += g
	var mean := sum / n
	assert_gt(mean, 0.35)
	assert_lt(mean, 0.65)
	var num := 0.0
	var den := 0.0
	for i in range(n - 1):
		var a := vals[i] - mean
		var b := vals[i + 1] - mean
		num += a * b
		den += a * a
	assert_gt(den, 1.0)
	assert_lt(absf(num / den), 0.35, "grain must not have periodic ramps")
