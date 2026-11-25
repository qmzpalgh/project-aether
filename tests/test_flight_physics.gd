extends "res://tests/test_case.gd"

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const RotatingFrameScript := preload("res://src/core/physics/rotating_frame.gd")
const ShuttleFlightModelScript := preload("res://src/core/flight/shuttle_flight_model.gd")


func test_fa_off_newtonian_translation_and_coasting() -> void:
	var model := ShuttleFlightModelScript.new()
	model.set_flight_assist(false)
	var ctrl := ShuttleFlightModelScript.FlightControlInput.new()
	var dt := 0.1

	# Forward (-Z): THRUST_FORWARD_N / MASS_KG = 840000 / 42000 = 20.0 m/s^2
	ctrl.linear_cmd_body = Vector3(0.0, 0.0, -1.0)
	var snap := model.step(ctrl, dt)
	assert_almost_eq(snap.linear_accel_body.z, -20.0, 1e-5, "Forward accel is -20 m/s^2")
	assert_almost_eq(snap.linear_velocity_body.z, -2.0, 1e-5, "Forward delta-v after 0.1s is -2 m/s")
	assert_almost_eq(
		snap.apparent_gravity_g_body.z,
		20.0 / ShuttleFlightModelScript.STANDARD_GRAVITY,
		1e-5,
		"Apparent gravity pushes aft (+Z) during forward burn"
	)
	assert_almost_eq(snap.thrust_utilization_body.z, -1.0, 1e-5)
	assert_almost_eq(snap.prograde_dir_body.distance_to(Vector3.FORWARD), 0.0, 1e-5)

	# Lateral (+X: 8 m/s^2) and vertical (+Y: 10 m/s^2)
	model.reset_state(Vector3dScript.zero(), Basis.IDENTITY)
	ctrl.linear_cmd_body = Vector3(1.0, 1.0, 0.0)
	snap = model.step(ctrl, dt)
	assert_almost_eq(snap.linear_accel_body.x, 8.0, 1e-5, "Lateral accel is 8 m/s^2")
	assert_almost_eq(snap.linear_accel_body.y, 10.0, 1e-5, "Vertical accel is 10 m/s^2")
	assert_almost_eq(snap.linear_velocity_body.x, 0.8, 1e-5)
	assert_almost_eq(snap.linear_velocity_body.y, 1.0, 1e-5)

	# Zero-input coasting preserves velocity indefinitely in FA OFF
	var coast_vel := snap.linear_velocity_sys
	var prev_pos_d := snap.position_d.duplicate()
	ctrl.linear_cmd_body = Vector3.ZERO
	for _i in range(25):
		snap = model.step(ctrl, dt)
		assert_almost_eq(snap.linear_accel_body.length(), 0.0, 1e-6)
		assert_almost_eq(snap.linear_velocity_sys.distance_to(coast_vel), 0.0, 1e-5)
		assert_almost_eq(snap.apparent_gravity_g_body.length(), 0.0, 1e-6)

	var expected_pos_d := prev_pos_d.add(Vector3dScript.from_vector3(coast_vel * 2.5))
	assert_true(snap.position_d.is_equal_approx(expected_pos_d, 1e-4))


func test_fa_off_angular_momentum_conservation() -> void:
	var model := ShuttleFlightModelScript.new()
	model.set_flight_assist(false)
	var ctrl := ShuttleFlightModelScript.FlightControlInput.new()
	var dt := 0.05

	var expected_alpha := model.get_max_angular_accel_body()
	assert_almost_eq(expected_alpha.x, 780000.0 / 520000.0, 1e-5)
	assert_almost_eq(expected_alpha.y, 680000.0 / 680000.0, 1e-5)
	assert_almost_eq(expected_alpha.z, 696000.0 / 290000.0, 1e-5)

	# Pure principal-axis roll (+Z): zero gyro coupling, exact constant rate on release.
	ctrl.angular_cmd_body = Vector3(0.0, 0.0, 1.0)
	for _i in range(4):
		model.step(ctrl, dt)
	var coast_rate_z := expected_alpha.z * 0.2
	assert_almost_eq(model.angular_velocity_body.z, coast_rate_z, 1e-5)

	ctrl.angular_cmd_body = Vector3.ZERO
	var start_basis := model.orientation
	for _i in range(10):
		var snap := model.step(ctrl, dt)
		assert_almost_eq(snap.angular_velocity_body.z, coast_rate_z, 1e-5)
	assert_false(model.orientation.is_equal_approx(start_basis), "Orientation continues rotating")

	# Verify pitch & yaw principal-axis responses too
	model.reset_state(Vector3dScript.zero(), Basis.IDENTITY)
	ctrl.angular_cmd_body = Vector3(1.0, 0.0, 0.0)
	model.step(ctrl, 0.1)
	assert_almost_eq(model.angular_velocity_body.x, expected_alpha.x * 0.1, 1e-5)

	model.reset_state(Vector3dScript.zero(), Basis.IDENTITY)
	ctrl.angular_cmd_body = Vector3(0.0, -1.0, 0.0)
	model.step(ctrl, 0.1)
	assert_almost_eq(model.angular_velocity_body.y, -expected_alpha.y * 0.1, 1e-5)


func test_fa_on_damping_and_velocity_envelope() -> void:
	var model := ShuttleFlightModelScript.new()
	model.set_flight_assist(true)
	model.reset_state(
		Vector3dScript.zero(),
		Basis.IDENTITY,
		Vector3(25.0, -15.0, -40.0),
		Vector3(0.9, -0.6, 1.2)
	)
	var ctrl := ShuttleFlightModelScript.FlightControlInput.new()
	var dt := 1.0 / 60.0

	# Zero input damps both linear drift and angular rate smoothly to zero
	for _i in range(300):
		var snap := model.step(ctrl, dt)
		assert_true(absf(snap.linear_accel_body.x) <= 8.0 + 1e-4)
		assert_true(absf(snap.linear_accel_body.y) <= 10.0 + 1e-4)
		assert_true(snap.linear_accel_body.z >= -20.0 - 1e-4 and snap.linear_accel_body.z <= 10.0 + 1e-4)

	assert_lt(model.linear_velocity_sys.length(), 0.05, "FA ON zeroes linear drift")
	assert_lt(model.angular_velocity_body.length(), 0.02, "FA ON zeroes angular rate")

	# Full forward thrust converges to FA_MAX_FORWARD_SPEED_MPS (120 m/s)
	ctrl.linear_cmd_body = Vector3(0.0, 0.0, -1.0)
	for _i in range(600):
		model.step(ctrl, dt)
	assert_almost_eq(
		model.get_linear_velocity_body().z,
		-ShuttleFlightModelScript.FA_MAX_FORWARD_SPEED_MPS,
		0.1
	)

	# Full lateral + vertical + reverse clamps to respective FA linear envelopes
	model.reset_state(Vector3dScript.zero(), Basis.IDENTITY)
	ctrl.linear_cmd_body = Vector3(1.0, -1.0, 1.0)
	ctrl.angular_cmd_body = Vector3.ZERO
	for _i in range(600):
		model.step(ctrl, dt)
	var vb := model.get_linear_velocity_body()
	assert_almost_eq(vb.x, ShuttleFlightModelScript.FA_MAX_STRAFE_SPEED_MPS, 0.1)
	assert_almost_eq(vb.y, -ShuttleFlightModelScript.FA_MAX_HEAVE_SPEED_MPS, 0.1)
	assert_almost_eq(vb.z, ShuttleFlightModelScript.FA_MAX_REVERSE_SPEED_MPS, 0.1)

	# Full pitch + yaw + roll clamps to respective FA angular rate envelopes
	model.reset_state(Vector3dScript.zero(), Basis.IDENTITY)
	ctrl.linear_cmd_body = Vector3.ZERO
	ctrl.angular_cmd_body = Vector3(1.0, 1.0, 1.0)
	for _i in range(600):
		model.step(ctrl, dt)
	assert_almost_eq(model.angular_velocity_body.x, ShuttleFlightModelScript.FA_MAX_PITCH_RATE_RAD_S, 0.05)
	assert_almost_eq(model.angular_velocity_body.y, ShuttleFlightModelScript.FA_MAX_YAW_RATE_RAD_S, 0.05)
	assert_almost_eq(model.angular_velocity_body.z, ShuttleFlightModelScript.FA_MAX_ROLL_RATE_RAD_S, 0.05)


func test_fa_on_rotational_correction_station_tracking() -> void:
	var frame := RotatingFrameScript.from_target_gravity(9.81, 500.0)
	var omega_vec := frame.get_omega_vector()
	var off_axis_r := Vector3(0.0, -25.0, 24.0)
	var init_vel_sys := frame.compute_tangential_velocity(off_axis_r)

	var model := ShuttleFlightModelScript.new()
	model.set_flight_assist(true)
	model.set_rotational_correction(true)
	model.reset_state(
		Vector3dScript.from_vector3(off_axis_r),
		Basis(Vector3.UP, PI),
		init_vel_sys,
		Basis(Vector3.UP, PI).inverse() * omega_vec
	)

	var ctrl := ShuttleFlightModelScript.FlightControlInput.new()
	var rc_ctx := ShuttleFlightModelScript.RotationalCorrectionContext.new()
	rc_ctx.active = true
	rc_ctx.frame_origin_d = Vector3dScript.zero()
	rc_ctx.frame_omega_sys = omega_vec
	rc_ctx.frame_linear_vel_sys = Vector3.ZERO

	var dt := 1.0 / 60.0
	var snap: ShuttleFlightModelScript.FlightTelemetrySnapshot = null
	for _i in range(180):
		snap = model.step(ctrl, dt, rc_ctx)
		assert_true(snap.rotational_correction_active)

	var cur_r := model.position_d.to_vector3()
	var expected_v := omega_vec.cross(cur_r)
	assert_almost_eq(
		model.linear_velocity_sys.distance_to(expected_v),
		0.0,
		0.02,
		"RC tracks station tangential velocity with centripetal feed-forward"
	)
	var omega_body_expected := model.orientation.inverse() * omega_vec
	assert_almost_eq(
		model.angular_velocity_body.distance_to(omega_body_expected),
		0.0,
		1e-3,
		"RC matches station spin angular velocity"
	)

	# Disabling RC drops tracking and brings shuttle to inertial halt under FA ON
	model.set_rotational_correction(false)
	for _i in range(180):
		snap = model.step(ctrl, dt, rc_ctx)
	assert_false(snap.rotational_correction_active)
	assert_lt(model.linear_velocity_sys.length(), 0.05, "Disabling RC stops tracking station")
	assert_lt(model.angular_velocity_body.length(), 0.01)


func test_asymmetric_thrust_and_collision_impulse() -> void:
	var model := ShuttleFlightModelScript.new()
	model.set_flight_assist(false)
	var ctrl := ShuttleFlightModelScript.FlightControlInput.new()

	# Out-of-range inputs clamp to [-1, 1] and forward/reverse thrust is asymmetric (20 vs 10 m/s^2)
	ctrl.linear_cmd_body = Vector3(0.0, 0.0, -3.5)
	var fwd_snap := model.step(ctrl, 0.1)
	assert_almost_eq(fwd_snap.linear_accel_body.z, -20.0, 1e-5)

	model.reset_state(Vector3dScript.zero(), Basis.IDENTITY)
	ctrl.linear_cmd_body = Vector3(0.0, 0.0, 3.5)
	var rev_snap := model.step(ctrl, 0.1)
	assert_almost_eq(rev_snap.linear_accel_body.z, 10.0, 1e-5)

	# Collision impulse with restitution=0.2 against stationary +Z wall (normal -Z)
	model.reset_state(Vector3dScript.zero(), Basis.IDENTITY, Vector3(2.0, 0.0, 10.0), Vector3(0.0, 0.0, 1.0))
	model.apply_collision_impulse(Vector3(0.0, 0.0, -1.0), Vector3.ZERO, 0.2)
	assert_almost_eq(model.linear_velocity_sys.x, 2.0, 1e-5, "Tangential velocity preserved")
	assert_almost_eq(model.linear_velocity_sys.z, -2.0, 1e-5, "Normal rebounds by -(1+0.2)*10")
	assert_almost_eq(model.angular_velocity_body.z, 0.65, 1e-5, "Collision damps angular velocity")

	# Degenerate zero normal or receding contact leaves velocity untouched
	var vel_before := model.linear_velocity_sys
	model.apply_collision_impulse(Vector3.ZERO, Vector3.ZERO, 0.5)
	model.apply_collision_impulse(Vector3(0.0, 0.0, -1.0), Vector3.ZERO, 0.5)
	assert_almost_eq(model.linear_velocity_sys.distance_to(vel_before), 0.0, 1e-6)


func test_zero_or_negative_dt_guard() -> void:
	var model := ShuttleFlightModelScript.new()
	var init_pos := Vector3dScript.new(10.0, -25.0, 24.0)
	var init_basis := Basis(Vector3.UP, 0.75).orthonormalized()
	var init_vel := Vector3(1.5, -2.5, 3.5)
	var init_ang := Vector3(0.1, -0.2, 0.3)
	model.reset_state(init_pos, init_basis, init_vel, init_ang)

	var ctrl := ShuttleFlightModelScript.FlightControlInput.new()
	ctrl.linear_cmd_body = Vector3(1.0, 1.0, -1.0)
	ctrl.angular_cmd_body = Vector3(1.0, 1.0, 1.0)

	var rc_ctx := ShuttleFlightModelScript.RotationalCorrectionContext.new()
	rc_ctx.active = true

	for bad_dt in [0.0, -0.016]:
		var snap := model.step(ctrl, bad_dt, rc_ctx)
		assert_true(snap.rotational_correction_active)
		assert_true(model.position_d.is_equal_approx(init_pos, 1e-9))
		assert_true(model.orientation.is_equal_approx(init_basis))
		assert_almost_eq(model.linear_velocity_sys.distance_to(init_vel), 0.0, 1e-6)
		assert_almost_eq(model.angular_velocity_body.distance_to(init_ang), 0.0, 1e-6)
