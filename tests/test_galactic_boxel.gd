extends "res://tests/test_case.gd"
## Stage 5: Galactic Boxel Frame addressing, hierarchy, precision, and galaxy-scale population.

const GalacticPositionScript := preload("res://src/core/galaxy/galactic_position.gd")
const GalacticBoxelScript := preload("res://src/core/galaxy/galactic_boxel.gd")
const Vector3dScript := preload("res://src/core/math/vector3d.gd")


func test_id64_round_trip_at_every_level() -> void:
	var pos := GalacticPositionScript.from_ly(25870.5, 64.2, -1200.8)
	for level in range(GalacticBoxelScript.MAX_LEVEL + 1):
		var b := GalacticBoxelScript.containing(pos, level)
		var id := b.to_id64(4321)
		assert_true(id >= 0, "id64 must stay positive")
		var back := GalacticBoxelScript.from_id64(id)
		assert_eq(back.level, level)
		assert_eq(back.coords, b.coords)
		assert_eq(id & 65535, 4321)


func test_parent_child_hierarchy() -> void:
	var leaf := GalacticBoxelScript.containing(GalacticPositionScript.from_ly(-8000.0, 12.0, 30000.0))
	assert_almost_eq(leaf.get_size_ly(), 10.0, 1e-12)
	var node := leaf
	for level in range(GalacticBoxelScript.MAX_LEVEL - 1, -1, -1):
		var parent := node.get_parent()
		assert_eq(parent.level, level)
		var found := false
		for o in range(8):
			found = found or parent.get_child(o).coords == node.coords
		assert_true(found, "child must be one of its parent's octants")
		node = parent
	assert_true(node.get_parent() == null, "root has no parent")
	assert_almost_eq(node.get_size_ly(), 163840.0, 1e-9)


func test_precision_across_the_galaxy() -> void:
	# 1 km at 70 000 ly from the centre must survive, which raw f64 light years cannot represent exactly.
	var km_in_ly := 1000.0 / 9.4607304725808e15
	var origin := GalacticPositionScript.from_ly(70000.0, 500.0, -30000.0)
	var moved := origin.translated(Vector3dScript.new(km_in_ly, 0.0, 0.0))
	var error_m := absf(moved.delta_ly(origin).x - km_in_ly) * 9.4607304725808e15
	assert_lt(error_m, 100.0, "boxel-relative error %.2f m" % error_m)
	assert_true(origin.is_inside_galaxy())


func test_distance_crosses_cells_exactly() -> void:
	var a := GalacticPositionScript.from_ly(9.9, 0.0, 0.0)
	var b := a.translated(Vector3dScript.new(0.2, 0.0, 0.0))
	assert_ne(a.cell, b.cell, "must cross into the next leaf")
	assert_almost_eq(a.distance_ly(b), 0.2, 1e-12)
	assert_almost_eq(a.distance_ly(GalacticPositionScript.from_ly(-40000.1, 0.0, 0.0)), 40010.0, 1e-9)


func test_density_integrates_to_four_hundred_billion() -> void:
	# Cylindrical-shell integration of the disc out to the root cube's half edge.
	var total := 0.0
	var dr := 50.0
	var dy := 20.0
	for k in range(1600):
		var r := (k + 0.5) * dr
		var column := 0.0
		for j in range(400):
			column += GalacticBoxelScript.density(Vector3dScript.new(r, (j + 0.5) * dy, 0.0)) * dy * 2.0
		total += column * TAU * r * dr
	assert_almost_eq(total / 4.0e11, 1.0, 0.02, "total systems")


func test_population_is_deterministic_and_plausible() -> void:
	var home := GalacticBoxelScript.containing(GalacticPositionScript.from_ly(25870.5, 64.2, -1200.8))
	assert_eq(home.get_system_count(7), home.get_system_count(7))
	var sum := 0
	for k in range(200):
		var b := GalacticBoxelScript.new(home.level, home.coords + Vector3i(k, 0, 0))
		sum += b.get_system_count(7)
	var mean := home.get_expected_systems()
	assert_almost_eq(sum / 200.0, mean, mean * 0.15 + 1.0, "sampled mean")
