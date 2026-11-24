extends "res://tests/test_case.gd"

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const RotatingFrameScript := preload("res://src/core/physics/rotating_frame.gd")


func test_factory_500m_1g() -> void:
	var frame := RotatingFrameScript.from_target_gravity(9.81, 500.0)
	var expected_omega := sqrt(9.81 / 500.0)
	assert_almost_eq(frame.angular_speed_rad_s, expected_omega, 1e-9, "Omega matches sqrt(g/r)")

	var gravity_g := frame.compute_gravity_magnitude_g(Vector3(0.0, -500.0, 0.0))
	assert_almost_eq(gravity_g, 1.0, 1e-6, "500m outer ring has 1.000g")

	var invalid_frame := RotatingFrameScript.from_target_gravity(9.81, 0.0)
	assert_almost_eq(invalid_frame.angular_speed_rad_s, 0.0, 1e-9, "Zero radius returns zero-spin frame")


func test_spoke_linear_gradient_and_axial_invariance() -> void:
	var frame := RotatingFrameScript.from_target_gravity(9.81, 500.0)
	assert_almost_eq(frame.compute_gravity_magnitude_g(Vector3(0.0, -500.0, 0.0)), 1.0, 1e-6)
	assert_almost_eq(frame.compute_gravity_magnitude_g(Vector3(0.0, -250.0, 0.0)), 0.5, 1e-6)
	assert_almost_eq(frame.compute_gravity_magnitude_g(Vector3(0.0, -25.0, 0.0)), 0.05, 1e-6)
	assert_almost_eq(frame.compute_gravity_magnitude_g(Vector3(0.0, 0.0, 0.0)), 0.0, 1e-6)

	var g_z0 := frame.compute_gravity_in_g(Vector3(0.0, -250.0, 0.0))
	var g_z_neg5 := frame.compute_gravity_in_g(Vector3(0.0, -250.0, -5.0))
	var g_z_pos42 := frame.compute_gravity_in_g(Vector3(0.0, -250.0, 42.0))
	assert_almost_eq(g_z0.distance_to(g_z_neg5), 0.0, 1e-6, "Gravity invariant along -Z")
	assert_almost_eq(g_z0.distance_to(g_z_pos42), 0.0, 1e-6, "Gravity invariant along +Z")


func test_hub_zero_radius_singularity() -> void:
	var frame := RotatingFrameScript.from_target_gravity(9.81, 500.0)
	for z_val in [-10.0, 0.0, 24.0]:
		var hub_pos := Vector3(0.0, 0.0, z_val)
		var accel := frame.compute_centrifugal_acceleration(hub_pos)
		assert_almost_eq(accel.length(), 0.0, 1e-9, "Zero centrifugal acceleration on spin axis")
		assert_almost_eq(frame.compute_gravity_magnitude_g(hub_pos), 0.0, 1e-9)

		var up := frame.compute_local_up(hub_pos, Vector3(0.0, 2.0, 0.0))
		assert_false(is_nan(up.x) or is_nan(up.y) or is_nan(up.z), "Fallback up has no NaNs")
		assert_almost_eq(up.distance_to(Vector3.UP), 0.0, 1e-6, "Normalized fallback up returned")


func test_all_four_ring_quadrants() -> void:
	var frame := RotatingFrameScript.from_target_gravity(9.81, 500.0)
	var cases := [
		[Vector3(0.0, -500.0, 0.0), Vector3(0.0, -9.81, 0.0), Vector3(0.0, 1.0, 0.0)],
		[Vector3(0.0, 500.0, 0.0), Vector3(0.0, 9.81, 0.0), Vector3(0.0, -1.0, 0.0)],
		[Vector3(500.0, 0.0, 0.0), Vector3(9.81, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0)],
		[Vector3(-500.0, 0.0, 0.0), Vector3(-9.81, 0.0, 0.0), Vector3(1.0, 0.0, 0.0)],
	]
	for entry in cases:
		var pos: Vector3 = entry[0]
		var expected_a: Vector3 = entry[1]
		var expected_up: Vector3 = entry[2]
		assert_almost_eq(frame.compute_centrifugal_acceleration(pos).distance_to(expected_a), 0.0, 1e-5)
		assert_almost_eq(frame.compute_local_up(pos).distance_to(expected_up), 0.0, 1e-6)


func test_coriolis_directions_and_zero_cases() -> void:
	var frame := RotatingFrameScript.from_target_gravity(9.81, 500.0)
	var omega := frame.angular_speed_rad_s

	# Radial inward at bottom ring (+Y): -2 * (0,0,w) x (0,v,0) = (+2*w*v, 0, 0)
	var inward := frame.compute_coriolis_acceleration(Vector3(0.0, 5.0, 0.0))
	assert_almost_eq(inward.x, 2.0 * omega * 5.0, 1e-5)
	assert_almost_eq(inward.y, 0.0, 1e-6)
	assert_almost_eq(inward.z, 0.0, 1e-6)

	# Radial outward (-Y): (-2*w*v, 0, 0)
	var outward := frame.compute_coriolis_acceleration(Vector3(0.0, -5.0, 0.0))
	assert_almost_eq(outward.x, -2.0 * omega * 5.0, 1e-5)

	# Spinward (+X) at bottom ring: -2 * (0,0,w) x (v,0,0) = (0, -2*w*v, 0) (heavier)
	var spinward := frame.compute_coriolis_acceleration(Vector3(5.0, 0.0, 0.0))
	assert_almost_eq(spinward.y, -2.0 * omega * 5.0, 1e-5)

	# Anti-spinward (-X) at bottom ring: (0, +2*w*v, 0) (lighter)
	var anti_spinward := frame.compute_coriolis_acceleration(Vector3(-5.0, 0.0, 0.0))
	assert_almost_eq(anti_spinward.y, 2.0 * omega * 5.0, 1e-5)

	# Axial (+Z) and zero velocity yield zero Coriolis
	assert_almost_eq(frame.compute_coriolis_acceleration(Vector3(0.0, 0.0, 12.0)).length(), 0.0, 1e-9)
	assert_almost_eq(frame.compute_coriolis_acceleration(Vector3.ZERO).length(), 0.0, 1e-9)


func test_rotating_inertial_velocity_roundtrip() -> void:
	var frame := RotatingFrameScript.from_target_gravity(9.81, 500.0)
	var pos := Vector3(120.0, -340.0, 15.0)
	var local_vel := Vector3(3.5, -1.25, 4.0)

	var expected_inertial := local_vel + frame.get_omega_vector().cross(pos)
	var inertial := frame.local_velocity_to_inertial(pos, local_vel)
	assert_almost_eq(inertial.distance_to(expected_inertial), 0.0, 1e-5)

	var roundtrip := frame.inertial_velocity_to_local(pos, inertial)
	assert_almost_eq(roundtrip.distance_to(local_vel), 0.0, 1e-5)

	var total_fictitious := frame.compute_total_fictitious_acceleration(pos, local_vel)
	var expected_total := (
		frame.compute_centrifugal_acceleration(pos)
		+ frame.compute_coriolis_acceleration(local_vel)
	)
	assert_almost_eq(total_fictitious.distance_to(expected_total), 0.0, 1e-5)


func test_64bit_vector3d_frame_methods() -> void:
	var frame := RotatingFrameScript.from_target_gravity(9.81, 500.0)
	var omega := sqrt(9.81 / 500.0)
	var pos_d := Vector3dScript.new(300.0, -400.0, 10.0)
	var vel_d := Vector3dScript.new(2.5, 4.0, -1.5)

	var cent_d := frame.compute_centrifugal_acceleration_d(pos_d)
	var expected_cent_d := Vector3dScript.new(
		omega * omega * 300.0,
		omega * omega * -400.0,
		0.0
	)
	assert_true(cent_d.is_equal_approx(expected_cent_d, 1e-12), "64-bit centrifugal matches analytical")

	var cor_d := frame.compute_coriolis_acceleration_d(vel_d)
	var expected_cor_d := Vector3dScript.new(
		2.0 * omega * 4.0,
		-2.0 * omega * 2.5,
		0.0
	)
	assert_true(cor_d.is_equal_approx(expected_cor_d, 1e-12), "64-bit Coriolis matches analytical")
