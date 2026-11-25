extends "res://tests/test_case.gd"
## Stage 5: Stellar Forge determinism, class coverage, layout validity, routing, and SystemFrame construction.

const StellarForgeScript := preload("res://src/core/galaxy/stellar_forge.gd")
const StarRecordScript := preload("res://src/core/galaxy/star_record.gd")
const SystemBuilderScript := preload("res://src/core/galaxy/system_builder.gd")
const RoutePlannerScript := preload("res://src/core/galaxy/route_planner.gd")
const GalaxyModelScript := preload("res://src/core/galaxy/galaxy_model.gd")
const FuelModelScript := preload("res://src/core/systems/fuel_model.gd")


func test_identical_seed_yields_identical_cluster() -> void:
	var a := StellarForgeScript.generate_cluster(5005)
	var b := StellarForgeScript.generate_cluster(5005)
	assert_eq(a.size(), 50, "cluster size")
	for i in range(a.size()):
		assert_eq(a[i].get_fingerprint(), b[i].get_fingerprint(), "record %d" % i)
	assert_eq(
		StellarForgeScript.get_cluster_fingerprint(a), StellarForgeScript.get_cluster_fingerprint(b)
	)


func test_different_seed_yields_different_cluster() -> void:
	assert_ne(
		StellarForgeScript.get_cluster_fingerprint(StellarForgeScript.generate_cluster(1)),
		StellarForgeScript.get_cluster_fingerprint(StellarForgeScript.generate_cluster(2))
	)


func test_every_spectral_class_is_present_and_in_range() -> void:
	var seen := {}
	var names := {}
	var ids := {}
	for r in StellarForgeScript.generate_cluster():
		seen[r.spectral_class] = true
		names[r.display_name] = true
		ids[r.id64] = true
		var c: Array = StarRecordScript.CLASSES[r.spectral_class]
		assert_true(r.mass_solar >= c[0] and r.mass_solar <= c[1], "mass %s" % r.display_name)
		assert_true(r.radius_solar >= c[2] and r.radius_solar <= c[3], "radius %s" % r.display_name)
		assert_eq(r.is_scoopable(), "OBAFGKM".contains(r.spectral_class), "scoopable %s" % r.spectral_class)
	for id in StarRecordScript.CLASSES:
		assert_true(seen.has(id), "class %s missing" % id)
	assert_eq(names.size(), 50, "unique names")
	assert_eq(ids.size(), 50, "unique id64")


func test_spacing_and_layouts_are_varied() -> void:
	var cluster := StellarForgeScript.generate_cluster()
	var with_planets := 0
	var moons := 0
	var stations := 0
	var rings := 0
	for i in range(cluster.size()):
		for j in range(i):
			assert_true(cluster[i].position.distance_ly(cluster[j].position) >= 3.0 - 1e-9, "spacing %d-%d" % [i, j])
		var last := 0.0
		for b in cluster[i].bodies:
			if b.type == "moon":
				moons += 1
				continue
			assert_gt(b.orbit_m, last, "orbits must be ordered")
			last = b.orbit_m
			rings += 1 if b.ringed else 0
		with_planets += 1 if not cluster[i].bodies.is_empty() else 0
		stations += 1 if cluster[i].has_station else 0
	assert_gt(with_planets, 25)
	assert_gt(moons, 20)
	assert_gt(stations, 8)
	assert_gt(rings, 5)


func test_every_system_is_reachable_with_the_stock_drive() -> void:
	var cluster := StellarForgeScript.generate_cluster()
	var range_ly := FuelModelScript.new().get_max_range()
	assert_gt(range_ly, 11.0, "stock range must bridge every link")
	for i in range(1, cluster.size()):
		var route := RoutePlannerScript.plan(cluster, 0, i, range_ly)
		assert_true(route.size() >= 2 and route[0] == 0 and route[-1] == i, "unreachable %d" % i)
		for k in range(route.size() - 1):
			assert_true(
				cluster[route[k]].position.distance_ly(cluster[route[k + 1]].position) <= range_ly, "hop %d" % k
			)


func test_route_uses_fewest_jumps() -> void:
	var cluster := StellarForgeScript.generate_cluster()
	assert_eq(RoutePlannerScript.plan(cluster, 0, 7, 1.0e6).size(), 2, "unlimited range is one jump")
	assert_eq(RoutePlannerScript.plan(cluster, 0, 7, 0.5).size(), 0, "no range means no route")
	assert_eq(RoutePlannerScript.plan(cluster, 0, 99, 15.0).size(), 0, "invalid index")


func test_every_record_builds_a_finite_system() -> void:
	for r in StellarForgeScript.generate_cluster():
		var sys := SystemBuilderScript.build(r)
		sys.set_time(1.0e6)
		var star := sys.get_body("star")
		assert_true(star.gm > 0.0 and star.get_exclusion_radius() > star.radius_m, "star %s" % r.display_name)
		var arrival := SystemBuilderScript.get_arrival_radius_m(star)
		assert_gt(arrival, star.get_exclusion_radius() + SystemBuilderScript.get_corona_band_m(star))
		for id in sys.body_order:
			var pos := sys.get_position(id)
			assert_true(is_finite(pos.length()) and is_finite(sys.get_velocity(id).length()), "%s/%s" % [r.display_name, id])
			if id == "star" or id == "moon":
				continue
			assert_gt(pos.length(), arrival, "%s/%s must orbit clear of the arrival zone" % [r.display_name, id])
		for id in sys.nav_targets:
			assert_true(sys.has_body(id), "nav target %s" % id)
		assert_eq(sys.has_body("station"), r.has_station, "station %s" % r.display_name)
		if sys.has_body("moon"):
			var moon := sys.get_body("moon")
			assert_almost_eq(
				moon.get_surface_gravity_mps2(), r.get_moon().surface_g * 9.81, 1e-6, "moon gravity"
			)
			assert_lt(moon.orbit.semi_major_axis_m, sys.get_body(moon.parent_id).soi_radius_m, "moon inside parent SOI")


func test_galaxy_arrival_advances_route_and_keeps_clock() -> void:
	var g := GalaxyModelScript.create()
	var far := 0
	for i in range(g.cluster.size()):
		if g.get_distance_ly(i) > g.get_distance_ly(far):
			far = i
	assert_true(g.plot_route(far, FuelModelScript.new().get_max_range()))
	var hops := g.route.size() - 1
	assert_gt(hops, 1, "the farthest star needs several jumps")
	var next := g.get_next_hop().index
	var sys := g.arrive(next, 1234.5)
	assert_eq(sys.time_s, 1234.5, "shared clock")
	assert_eq(g.current_index, next)
	assert_eq(g.route.size() - 1, hops - 1, "route shortened")
	assert_false(g.plot_route(next, 20.0), "cannot route to the current system")
