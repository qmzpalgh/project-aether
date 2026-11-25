extends "res://tests/test_case.gd"
## Stage 6D: FSS, DSS, and exobiology.

const FssModelScript := preload("res://src/core/careers/fss_model.gd")
const DssModelScript := preload("res://src/core/careers/dss_model.gd")
const ExobiologyModelScript := preload("res://src/core/careers/exobiology_model.gd")
const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")
const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const DT := 1.0 / 60.0


func _fss() -> FssModelScript:
	var f := FssModelScript.new()
	f.reset(StarSystemModelScript.create_reference_system(), 0)
	f.active = true
	return f


func test_fss_starts_with_star_and_station_known() -> void:
	var f := _fss()
	assert_true(f.is_resolved("star") and f.is_resolved("station"))
	assert_eq(f.get_unresolved().size(), 2)
	assert_eq(f.get_signal_count(), 2)


func test_fss_needs_tuning_aim_and_time() -> void:
	var f := _fss()
	var aimed := {"moon": 0.99}
	f.tuning = f.get_frequency("moon") + 0.1
	for _i in range(300):
		assert_eq(f.step(DT, aimed), "", "off frequency")
	f.tuning = f.get_frequency("moon")
	for _i in range(300):
		assert_eq(f.step(DT, {"moon": 0.5}), "", "not aimed")
	var got := ""
	var t := 0.0
	while got.is_empty() and t < 5.0:
		got = f.step(DT, aimed)
		t += DT
	assert_eq(got, "moon")
	assert_almost_eq(t, FssModelScript.RESOLVE_TIME_S, 0.05)
	assert_almost_eq(f.get_strength("moon"), 1.0, 1e-6)


func test_fss_inactive_does_nothing() -> void:
	var f := _fss()
	f.active = false
	f.tuning = f.get_frequency("moon")
	assert_eq(f.step(10.0, {"moon": 1.0}), "")


func test_dss_impact_geometry() -> void:
	var rel := Vector3dScript.new(0.0, 0.0, 5.0e6)
	var ahead := Vector3dScript.new(0.0, 0.0, -1.0)
	var hit := DssModelScript.compute_impact(rel, ahead, 1.0e6)
	assert_almost_eq(hit.z, 1.0, 1e-6, "dead centre hits the near pole")
	assert_eq(DssModelScript.compute_impact(rel, ahead.negated(), 1.0e6), Vector3.ZERO, "fired away")
	var far_side := DssModelScript.compute_impact(
		rel, Vector3dScript.new(1.5e6, 0.0, -5.0e6).normalized(), 1.0e6
	)
	assert_lt(far_side.z, -0.5, "a limb shot wraps to the far side")
	assert_eq(
		DssModelScript.compute_impact(rel, Vector3dScript.new(3.0e6, 0.0, -5.0e6).normalized(), 1.0e6),
		Vector3.ZERO, "a wide shot misses"
	)


func test_dss_full_map_and_efficiency() -> void:
	var d := DssModelScript.new()
	var caps := [
		Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK,
	]
	for c in caps:
		assert_true(d.launch("m", c))
	assert_false(d.launch("m", Vector3.ZERO))
	assert_almost_eq(d.get_coverage("m"), 0.0, 0.0, "probes are still flying")
	var done: Array = []
	for _i in range(150):
		done.append_array(d.step(DT))
	assert_gt(d.get_coverage("m"), 0.75)
	for x in [-1.0, 1.0]:
		for c in [Vector3(x, 1.0, 1.0), Vector3(x, -1.0, -1.0), Vector3(x, 1.0, -1.0), Vector3(x, -1.0, 1.0)]:
			d.apply_impact("m", c.normalized())
	assert_true(d.is_mapped("m"))
	assert_eq(d.get_value("m"), 4500, "six probes is efficient")
	d.get_survey("m").probes_used = 12
	assert_eq(d.get_value("m"), 3000)
	assert_eq(d.get_value("other"), 0)


func test_hotspots_are_deterministic() -> void:
	var a := ExobiologyModelScript.create(1.5e6, 4204)
	var b := ExobiologyModelScript.create(1.5e6, 4204)
	assert_eq(a.hotspots, b.hotspots)
	assert_eq(a.genus_by_hotspot, b.genus_by_hotspot)
	assert_eq(a.hotspots.size(), 8)
	var dir := Vector3dScript.from_vector3(a.hotspots[3]).normalized()
	assert_eq(a.find_hotspot(dir), 3)
	assert_eq(a.find_hotspot(dir.negated()), -1)


func test_colony_lattice_is_stable_from_any_viewpoint() -> void:
	var m := ExobiologyModelScript.create(1.5e6, 4204)
	var dir := Vector3dScript.from_vector3(m.hotspots[0]).normalized()
	var east := Vector3dScript.new(0.0, 1.0, 0.0).cross(dir).normalized()
	var near := m.get_colonies_near(dir, 400.0)
	assert_gt(near.size(), 4, "colonies within 400 m")
	var moved := dir.mul_scalar(1.5e6).add(east.mul_scalar(90.0)).normalized()
	var again := m.get_colonies_near(moved, 600.0)
	for c in near:
		var found := false
		for o in again:
			if o.id == c.id and o.direction.distance_to(c.direction) * 1.5e6 < 0.01:
				found = true
		assert_true(found, "colony must not move with the viewer")
	assert_eq(m.get_colonies_near(dir.negated(), 400.0).size(), 0, "nothing outside hotspots")


func test_three_diverse_samples_complete_a_genus() -> void:
	var m := ExobiologyModelScript.create(1.5e6, 4204)
	var p := Vector3dScript.new(1.5e6, 0.0, 0.0)
	assert_true(m.sample("Aurcap", p))
	assert_false(m.sample("Aurcap", p.add(Vector3dScript.new(0.0, 50.0, 0.0))), "too close")
	assert_true(m.sample("Aurcap", p.add(Vector3dScript.new(0.0, 150.0, 0.0))))
	assert_true(m.sample("Aurcap", p.add(Vector3dScript.new(0.0, 0.0, 150.0))))
	assert_true(m.completed.has("Aurcap"))
	assert_false(m.sample("Aurcap", p), "already catalogued")
	m.sample("Siltfern", p)
	m.sample("Glasswort", p)
	assert_eq(m.samples.size(), 1, "switching genus restarts the set")
