extends "res://tests/test_case.gd"

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const RotatingFrameScript := preload("res://src/core/physics/rotating_frame.gd")
const DockingControllerScript := preload("res://src/core/flight/docking_controller.gd")
const SeatTransitionModelScript := preload("res://src/core/flight/seat_transition_model.gd")


func test_undock_momentum_handoff_precision() -> void:
	var frame := RotatingFrameScript.from_target_gravity(9.81, 500.0)
	var station_origin := Vector3dScript.new(1.0e8, -2.0e7, 5.0e6)

	for angle in [0.0, 0.85, 2.35]:
		# On-axis pad (0, 0, 24) and off-axis offset (0, -25, 24)
		for pos_station in [DockingControllerScript.PAD_LOCAL_POSITION, Vector3(0.0, -25.0, 24.0)]:
			var rel_vel := Vector3(0.0, DockingControllerScript.UNDOCK_CLEARANCE_SPEED_MPS, 0.0)
			var err := DockingControllerScript.verify_momentum_handoff_error(
				pos_station,
				rel_vel,
				frame,
				angle
			)
			assert_lt(err, 1e-5, "GridHandoff cross-check error <= 1e-5 m/s")

			var pose := DockingControllerScript.compute_undock_handoff(
				station_origin,
				frame,
				angle,
				pos_station,
				Basis(Vector3.UP, DockingControllerScript.PAD_LOCAL_YAW_RAD),
				rel_vel
			)
			var st_basis := DockingControllerScript.compute_station_basis(frame.spin_axis, angle)
			var expected_vel := st_basis * (rel_vel + frame.compute_tangential_velocity(pos_station))
			assert_almost_eq(
				pose.linear_velocity_sys.distance_to(expected_vel),
				0.0,
				1e-3,
				"Off-axis/on-axis undock velocity matches within <= 1e-3 m/s"
			)
			var recovered_omega := pose.orientation * pose.angular_velocity_body
			assert_almost_eq(
				recovered_omega.distance_to(st_basis * frame.get_omega_vector()),
				0.0,
				1e-5
			)

	# State transition DOCKED -> UNDOCKING -> FREE_FLIGHT
	var docking := DockingControllerScript.new()
	assert_true(docking.is_docked())
	assert_eq(docking.get_state_name(), "DOCKED")
	var undock_pose := docking.begin_undock(station_origin, frame, 0.5)
	assert_true(undock_pose != null)
	assert_eq(docking.state, DockingControllerScript.DockingState.UNDOCKING)
	assert_true(docking.is_free_flying())
	assert_eq(docking.step_undocking(0.2), DockingControllerScript.DockingState.UNDOCKING)
	assert_eq(docking.step_undocking(0.2), DockingControllerScript.DockingState.FREE_FLIGHT)
	assert_eq(docking.get_state_name(), "FREE_FLIGHT")


func test_docking_alignment_tolerances_and_gates() -> void:
	var frame := RotatingFrameScript.from_target_gravity(9.81, 500.0)
	var station_origin := Vector3dScript.zero()
	var angle := 0.75
	var st_basis := DockingControllerScript.compute_station_basis(frame.spin_axis, angle)
	var docking := DockingControllerScript.new()
	docking.state = DockingControllerScript.DockingState.FREE_FLIGHT

	var pad_pos := DockingControllerScript.PAD_LOCAL_POSITION
	var pad_basis := Basis(Vector3.UP, DockingControllerScript.PAD_LOCAL_YAW_RAD)
	var pad_omega_body := (st_basis * pad_basis).inverse() * (st_basis * frame.get_omega_vector())

	# 1. Passing alignment near pad within all tolerances
	var good_pos_st := pad_pos + Vector3(1.0, 1.0, -0.5)  # dist = 1.5 <= 2.5
	var good_basis := st_basis * (pad_basis * Basis(Vector3.UP, deg_to_rad(10.0)))
	var good_vel_sys := st_basis * (frame.compute_tangential_velocity(good_pos_st) + Vector3(0.0, -1.2, 0.0))
	var ok_status := docking.evaluate_alignment(
		Vector3dScript.from_vector3(st_basis * good_pos_st),
		good_basis,
		good_vel_sys,
		pad_omega_body,
		station_origin,
		frame,
		angle
	)
	assert_true(ok_status.in_bay_rc_zone)
	assert_true(ok_status.pos_ok)
	assert_true(ok_status.attitude_ok)
	assert_true(ok_status.speed_ok)
	assert_true(ok_status.angular_ok)
	assert_true(ok_status.can_dock)

	# 2. Outside bay RC zone (z = 62 > 54)
	var outside_pos_st := Vector3(0.0, 0.0, 62.0)
	var outside_status := docking.evaluate_alignment(
		Vector3dScript.from_vector3(st_basis * outside_pos_st),
		st_basis * pad_basis,
		st_basis * frame.compute_tangential_velocity(outside_pos_st),
		pad_omega_body,
		station_origin,
		frame,
		angle
	)
	assert_false(outside_status.in_bay_rc_zone)
	assert_false(outside_status.can_dock)

	# 3. Position error > 2.5m
	var bad_pos_st := pad_pos + Vector3(3.0, 0.0, 0.0)
	var bad_pos_status := docking.evaluate_alignment(
		Vector3dScript.from_vector3(st_basis * bad_pos_st),
		st_basis * pad_basis,
		st_basis * frame.compute_tangential_velocity(bad_pos_st),
		pad_omega_body,
		station_origin,
		frame,
		angle
	)
	assert_false(bad_pos_status.pos_ok)
	assert_false(bad_pos_status.can_dock)

	# 4. Attitude error > 15 deg
	var bad_basis := st_basis * (pad_basis * Basis(Vector3.UP, deg_to_rad(20.0)))
	var bad_att_status := docking.evaluate_alignment(
		Vector3dScript.from_vector3(st_basis * pad_pos),
		bad_basis,
		st_basis * frame.compute_tangential_velocity(pad_pos),
		pad_omega_body,
		station_origin,
		frame,
		angle
	)
	assert_false(bad_att_status.attitude_ok)
	assert_false(bad_att_status.can_dock)

	# 5. Relative linear speed > 2.0 m/s
	var fast_vel_sys := st_basis * (frame.compute_tangential_velocity(pad_pos) + Vector3(0.0, 0.0, -2.6))
	var bad_spd_status := docking.evaluate_alignment(
		Vector3dScript.from_vector3(st_basis * pad_pos),
		st_basis * pad_basis,
		fast_vel_sys,
		pad_omega_body,
		station_origin,
		frame,
		angle
	)
	assert_false(bad_spd_status.speed_ok)
	assert_false(bad_spd_status.can_dock)

	# 6. Relative angular speed > 0.25 rad/s
	var bad_ang_status := docking.evaluate_alignment(
		Vector3dScript.from_vector3(st_basis * pad_pos),
		st_basis * pad_basis,
		st_basis * frame.compute_tangential_velocity(pad_pos),
		pad_omega_body + Vector3(0.0, 0.4, 0.0),
		station_origin,
		frame,
		angle
	)
	assert_false(bad_ang_status.angular_ok)
	assert_false(bad_ang_status.can_dock)
	assert_false(docking.begin_dock_capture(bad_ang_status, pad_pos, pad_basis))


func test_dock_capture_interpolation_and_lock() -> void:
	var frame := RotatingFrameScript.from_target_gravity(9.81, 500.0)
	var station_origin := Vector3dScript.new(-5000.0, 1200.0, 300.0)
	var docking := DockingControllerScript.new()
	docking.state = DockingControllerScript.DockingState.FREE_FLIGHT

	var start_pos_st := DockingControllerScript.PAD_LOCAL_POSITION + Vector3(1.2, 1.0, -0.8)
	var pad_basis := Basis(Vector3.UP, DockingControllerScript.PAD_LOCAL_YAW_RAD)
	var start_basis_st := (pad_basis * Basis(Vector3.UP, deg_to_rad(8.0))).orthonormalized()

	var start_angle := 0.4
	var st_basis_0 := DockingControllerScript.compute_station_basis(frame.spin_axis, start_angle)
	var align := docking.evaluate_alignment(
		station_origin.add(Vector3dScript.from_vector3(st_basis_0 * start_pos_st)),
		st_basis_0 * start_basis_st,
		st_basis_0 * frame.compute_tangential_velocity(start_pos_st),
		(st_basis_0 * start_basis_st).inverse() * (st_basis_0 * frame.get_omega_vector()),
		station_origin,
		frame,
		start_angle
	)
	assert_true(align.can_dock)
	assert_true(docking.begin_dock_capture(align, start_pos_st, start_basis_st))
	assert_eq(docking.get_state_name(), "DOCKING_CAPTURE")

	# Step halfway through capture
	var dt := 0.05
	var cur_angle := start_angle + frame.angular_speed_rad_s * 0.225
	var mid_pose := docking.step_dock_capture(0.225, station_origin, frame, cur_angle)
	assert_eq(docking.state, DockingControllerScript.DockingState.DOCKING_CAPTURE)
	var st_basis_mid := DockingControllerScript.compute_station_basis(frame.spin_axis, cur_angle)
	var mid_pos_st := st_basis_mid.inverse() * mid_pose.position_d.to_local_vector3(station_origin)
	var expected_mid := start_pos_st.lerp(DockingControllerScript.PAD_LOCAL_POSITION, 0.5)
	assert_almost_eq(mid_pos_st.distance_to(expected_mid), 0.0, 1e-4)

	# Step to completion
	var final_angle := start_angle + frame.angular_speed_rad_s * DockingControllerScript.DOCK_CAPTURE_DURATION_S
	var final_pose: DockingControllerScript.HandoffPose = null
	for _i in range(6):
		final_pose = docking.step_dock_capture(dt, station_origin, frame, final_angle)
	assert_eq(docking.state, DockingControllerScript.DockingState.DOCKED)
	assert_true(docking.is_docked())

	var st_basis_end := DockingControllerScript.compute_station_basis(frame.spin_axis, final_angle)
	var expected_end_pos := station_origin.add(
		Vector3dScript.from_vector3(st_basis_end * DockingControllerScript.PAD_LOCAL_POSITION)
	)
	assert_true(final_pose.position_d.is_equal_approx(expected_end_pos, 1e-4))
	assert_true(final_pose.orientation.is_equal_approx((st_basis_end * pad_basis).orthonormalized()))
	var expected_end_vel := st_basis_end * frame.compute_tangential_velocity(
		DockingControllerScript.PAD_LOCAL_POSITION
	)
	assert_almost_eq(final_pose.linear_velocity_sys.distance_to(expected_end_vel), 0.0, 1e-5)


func test_seat_transition_continuous_interpolation() -> void:
	var seat := SeatTransitionModelScript.new(0.4)
	assert_true(seat.is_standing())
	assert_eq(seat.get_state_name(), "STANDING")

	var stand_xf := Transform3D(Basis(Vector3.UP, 0.25), Vector3(0.5, -0.6, -6.1))
	var seat_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, -0.35, -7.5))

	assert_false(seat.begin_exit_seat(seat_xf, stand_xf), "Cannot exit seat while standing")
	assert_true(seat.begin_enter_seat(stand_xf, seat_xf))
	assert_true(seat.is_transitioning())
	assert_eq(seat.get_state_name(), "ENTERING_SEAT")
	assert_false(seat.begin_enter_seat(stand_xf, seat_xf), "Cannot re-enter while transitioning")

	# Zero dt holds progress at 0.0
	var xf0 := seat.step(0.0)
	assert_almost_eq(xf0.origin.distance_to(stand_xf.origin), 0.0, 1e-5)

	# Midpoint smoothstep(0.5) == 0.5
	var xf_mid := seat.step(0.2)
	assert_almost_eq(seat.progress_01, 0.5, 1e-6)
	assert_almost_eq(xf_mid.origin.distance_to(stand_xf.origin.lerp(seat_xf.origin, 0.5)), 0.0, 1e-5)
	assert_true(seat.is_transitioning())

	# Complete entry -> SEATED
	var xf_end := seat.step(0.25)
	assert_true(seat.is_seated())
	assert_eq(seat.get_state_name(), "SEATED")
	assert_almost_eq(xf_end.origin.distance_to(seat_xf.origin), 0.0, 1e-5)
	assert_true(xf_end.basis.is_equal_approx(seat_xf.basis))

	# Exit seat -> EXITING_SEAT -> STANDING
	assert_true(seat.begin_exit_seat(seat_xf, stand_xf))
	assert_eq(seat.get_state_name(), "EXITING_SEAT")
	var xf_quarter := seat.step(0.1)  # t=0.25 -> smoothstep(0.25)=0.15625
	assert_almost_eq(
		xf_quarter.origin.distance_to(seat_xf.origin.lerp(stand_xf.origin, 0.15625)),
		0.0,
		1e-5
	)
	var xf_exit := seat.step(0.35)
	assert_true(seat.is_standing())
	assert_almost_eq(xf_exit.origin.distance_to(stand_xf.origin), 0.0, 1e-5)
	assert_true(xf_exit.basis.is_equal_approx(stand_xf.basis))
