extends "res://tests/test_case.gd"

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")
const LocalInstanceFrameScript := preload("res://src/core/astro/local_instance_frame.gd")

const AU := StarSystemModelScript.AU_M


func test_one_au_round_trip_within_1mm() -> void:
	var s := StarSystemModelScript.create_reference_system()
	var f := LocalInstanceFrameScript.new()
	s.set_time(1.234567e6)
	f.anchor_to_body("station", Vector3dScript.new(812.3, -44.1, 1530.7))
	for local in [Vector3(0.001, 0.0, 0.0), Vector3(12.345, -678.9, 1500.25), Vector3(-1999.5, 3.25, 0.125)]:
		var sys_pos := f.local_to_system(s, Vector3dScript.from_vector3(local))
		var back := sys_pos.to_local_vector3(f.get_origin_d(s))
		assert_lt(back.distance_to(local), 1e-3, "1 AU narrowing deviation")
	# Contrast: naive 32-bit heliocentric coordinates lose kilometres.
	var naive := Vector3(AU, 0.0, 0.0) + Vector3(1.0, 0.0, 0.0)
	assert_eq(naive.x - Vector3(AU, 0.0, 0.0).x, 0.0)


func test_rebase_preserves_system_position_over_many_steps() -> void:
	var s := StarSystemModelScript.create_reference_system()
	var f := LocalInstanceFrameScript.new()
	var local := Vector3dScript.zero()
	var start := f.local_to_system(s, local)
	var step := Vector3dScript.new(3.7, -1.1, 2.9)
	for _i in range(20000):
		local = local.add(step)
		if f.needs_rebase(local):
			var before := f.local_to_system(s, local)
			f.rebase(local)
			local = Vector3dScript.zero()
			assert_lt(f.local_to_system(s, local).distance_to(before), 1e-3)
		assert_lt(local.length(), LocalInstanceFrameScript.REBASE_THRESHOLD_M + 1e-6)
	assert_gt(f.rebase_count, 40)
	var travelled := f.local_to_system(s, local).sub(start)
	assert_lt(travelled.distance_to(step.mul_scalar(20000.0)), 1e-3, "no accumulated drift")


func test_station_origin_is_exact_under_any_clock() -> void:
	var s := StarSystemModelScript.create_reference_system()
	var f := LocalInstanceFrameScript.new()
	var offset := Vector3dScript.new(0.123456789, 3000.25, -7.5)
	f.anchor_to_body("station", offset)
	for t in [0.0, 0.016, 1.0e7]:
		s.set_time(t)
		assert_true(f.body_to_local(s, "station").is_equal_approx(offset.negated(), 0.0), "bit-exact")


func test_parking_orbit_is_free_fall_and_continuous() -> void:
	var s := StarSystemModelScript.create_reference_system()
	var f := LocalInstanceFrameScript.new()
	var body := s.get_body("moon")
	var rel := Vector3dScript.new(1.0e6, 5.0e5, 1.2e6)
	var before := s.get_position("moon").add(rel)
	f.anchor_to_parking_orbit(s, "moon", rel, Vector3dScript.new(0.0, 0.0, -1.0))
	assert_lt(f.get_origin_d(s).distance_to(before), 1e-3, "drop position continuous")
	var r := rel.length()
	var v_rel := f.get_origin_velocity_d(s).sub(s.get_velocity("moon"))
	assert_almost_eq(v_rel.length(), sqrt(body.gm / r), 1e-3)
	assert_gt(v_rel.dot(Vector3dScript.new(0.0, 0.0, -1.0)), 0.0, "orbits toward heading")
	s.advance(1800.0)
	assert_almost_eq(f.get_anchor_relative_origin(s).length(), r, 1e-3, "stays circular")
	# Straight-down heading falls back to a valid tangent.
	f.anchor_to_parking_orbit(s, "moon", rel, rel.normalized().negated())
	assert_almost_eq(f.rail.axis_p.dot(f.rail.axis_q), 0.0, 1e-12)
	assert_almost_eq(f.rail.axis_q.length(), 1.0, 1e-12)


func test_frame_relative_motion_has_no_tick_jitter() -> void:
	# Distant-body bearing seen from a parked frame must move smoothly tick to tick.
	var s := StarSystemModelScript.create_reference_system()
	var f := LocalInstanceFrameScript.new()
	f.anchor_to_parking_orbit(
		s, "moon", Vector3dScript.new(1.53e6, 0.0, 0.0), Vector3dScript.new(0.0, 0.0, -1.0)
	)
	var prev := f.body_to_local(s, "moon")
	var prev_delta: Vector3dScript = null
	var worst := 0.0
	for _i in range(300):
		s.advance(1.0 / 60.0)
		var cur := f.body_to_local(s, "moon")
		var delta := cur.sub(prev)
		if prev_delta != null:
			worst = maxf(worst, delta.distance_to(prev_delta))
		prev = cur
		prev_delta = delta
	# Physical second difference is g * dt^2 = 2.8 / 3600 = 0.8 mm.
	assert_lt(worst, 1e-3)
