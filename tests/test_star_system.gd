extends "res://tests/test_case.gd"

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const KeplerOrbitScript := preload("res://src/core/astro/kepler_orbit.gd")
const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")
const DebugHudSnapshotScript := preload("res://src/core/telemetry/debug_hud_snapshot.gd")

const AU := StarSystemModelScript.AU_M


func test_kepler_radius_energy_and_period() -> void:
	var mu := 1.32712440018e20
	var o := KeplerOrbitScript.from_elements(2.5 * AU, 0.4, 0.3, 0.7, 1.1, 0.2, mu)
	var period := o.get_period_s()
	var h0 := o.get_position(0.0).cross(o.get_velocity(0.0))
	for i in range(16):
		var t := period * i / 16.0
		var r := o.get_position(t)
		var v := o.get_velocity(t)
		assert_gt(r.length(), 2.5 * AU * 0.6 * (1.0 - 1e-9))
		assert_lt(r.length(), 2.5 * AU * 1.4 * (1.0 + 1e-9))
		var energy := 0.5 * v.length_squared() - mu / r.length()
		assert_almost_eq(energy / (-mu / (5.0 * AU)), 1.0, 1e-10, "vis-viva energy conserved")
		assert_almost_eq(r.cross(v).sub(h0).length() / h0.length(), 0.0, 1e-10, "angular momentum conserved")
	assert_lt(o.get_position(period).distance_to(o.get_position(0.0)), 10.0, "closed orbit")
	# Central difference agrees with the analytic velocity.
	var fd := o.get_position(1010.0).sub(o.get_position(990.0)).mul_scalar(1.0 / 20.0)
	assert_lt(fd.distance_to(o.get_velocity(1000.0)), 1e-2)


func test_kepler_orientation_and_direction() -> void:
	var o := KeplerOrbitScript.from_elements(AU, 0.0, 0.0, 0.0, 0.0, 0.0, 1.32712440018e20)
	assert_lt(o.get_position(0.0).distance_to(Vector3dScript.new(AU, 0.0, 0.0)), 1e-3)
	var h := o.get_position(0.0).cross(o.get_velocity(0.0))
	assert_gt(h.y, 0.0, "prograde about +Y")
	assert_almost_eq(o.get_velocity(0.0).length(), 29784.7, 1.0, "1 AU circular speed")


func test_reference_system_hierarchy() -> void:
	var s := StarSystemModelScript.create_reference_system()
	assert_eq(s.body_order, ["star", "station", "gas_giant", "moon"] as Array[String])
	for t in [0.0, 1.0e5, 3.0e7]:
		s.set_time(t)
		assert_eq(s.get_position("star").length(), 0.0)
		assert_almost_eq(s.get_position("station").length(), AU, 1e-3, "station stays at 1 AU")
		var d_giant := s.get_position("gas_giant").length()
		assert_true(d_giant > 2.39 * AU and d_giant < 2.61 * AU)
		var d_moon := s.get_distance_to("moon", s.get_position("gas_giant"))
		assert_true(d_moon > 7.91e8 and d_moon < 8.09e8, "moon orbits the giant")
		var rel_v := s.get_velocity("moon").sub(s.get_velocity("gas_giant")).length()
		assert_almost_eq(rel_v, sqrt(9.0e16 / 8.0e8), 250.0)
	assert_almost_eq(s.get_body("moon").get_surface_gravity_mps2() / 9.81, 0.3, 1e-9)
	assert_gt(s.get_body("gas_giant").ring_outer_radii, s.get_body("gas_giant").ring_inner_radii)


func test_soi_resolution_and_hysteresis() -> void:
	var s := StarSystemModelScript.create_reference_system()
	assert_eq(s.find_soi_body(Vector3dScript.new(0.0, 5.0 * AU, 0.0)), "star")
	for id in ["station", "gas_giant", "moon"]:
		var soi: float = s.get_body(id).soi_radius_m
		var pos := s.get_position(id)
		assert_eq(s.find_soi_body(pos.add(Vector3dScript.new(0.0, soi * 0.9, 0.0))), id)
		var edge := pos.add(Vector3dScript.new(0.0, soi * 1.03, 0.0))
		assert_ne(s.find_soi_body(edge), id)
		assert_eq(s.find_soi_body(edge, id), id, "retained within the exit margin")
		assert_ne(s.find_soi_body(pos.add(Vector3dScript.new(0.0, soi * 1.06, 0.0)), id), id)
	assert_eq(s.find_soi_body(s.get_position("moon"), "gas_giant"), "moon", "inner SOI beats hysteresis")


func test_formatting_and_nav_cycle() -> void:
	assert_eq(StarSystemModelScript.format_distance(500.0), "500 m")
	assert_eq(StarSystemModelScript.format_distance(5.0e4), "50.0 km")
	assert_eq(StarSystemModelScript.format_distance(5.0e6), "5.00 Mm")
	assert_eq(StarSystemModelScript.format_distance(299792458.0 * 10.0), "10.00 Ls")
	assert_eq(StarSystemModelScript.format_distance(AU), "1.000 AU")
	var seen := {}
	var id := "moon"
	for _i in range(4):
		id = StarSystemModelScript.get_next_nav_target(id)
		seen[id] = true
	assert_eq(seen.size(), 4)
	assert_eq(id, "moon")


func test_hud_snapshot_compat_and_cruise_velocity() -> void:
	var snap := DebugHudSnapshotScript.new()
	var before := snap.format_full_overlay()
	assert_false(before.contains("km/s"))
	snap.system_frame_text = "SYS"
	snap.nav_text = "NAV"
	snap.supercruise_text = "SC"
	assert_eq(snap.format_full_overlay(), before + "\nSYS\nNAV\nSC")
	snap.cruise_speed_mps = 299792458.0
	assert_eq(snap.format_velocity(), "Local Velocity: 299792458.00 m/s | 299792.46 km/s | 1.00000 c")
