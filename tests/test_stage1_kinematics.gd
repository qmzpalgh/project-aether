extends "res://tests/test_case.gd"

const RotatingFrameScript := preload("res://src/core/physics/rotating_frame.gd")
const TramKinematicsScript := preload("res://src/core/physics/tram_kinematics.gd")
const PlayerLocomotionModelScript := preload("res://src/core/physics/player_locomotion_model.gd")
const DebugHudSnapshotScript := preload("res://src/core/telemetry/debug_hud_snapshot.gd")


func test_tram_full_ring_to_hub_and_back() -> void:
	var tram := TramKinematicsScript.new()
	assert_eq(tram.state, TramKinematicsScript.TramState.AT_RING)
	assert_eq(tram.get_state_name(), "AT_RING")
	assert_true(tram.are_doors_open())
	assert_almost_eq(tram.current_y, -500.0, 1e-6)
	assert_almost_eq(tram.get_progress_01(), 0.0, 1e-6)
	assert_almost_eq(tram.step(0.0), 0.0, 1e-9, "Zero dt produces zero displacement")
	assert_almost_eq(tram.step(-0.1), 0.0, 1e-9, "Negative dt produces zero displacement")
	assert_false(tram.call_to_ring(), "Cannot call to ring when already at ring")

	assert_true(tram.call_to_hub(), "Dispatching to hub succeeds from AT_RING")
	assert_eq(tram.state, TramKinematicsScript.TramState.MOVING_TO_HUB)
	assert_eq(tram.get_state_name(), "MOVING_TO_HUB")
	assert_false(tram.are_doors_open(), "Doors close while moving")
	assert_false(tram.dispatch_toggle(), "Cannot toggle mid-transit")

	var dt := 1.0 / 60.0
	var peak_speed := 0.0
	var elapsed := 0.0
	for _i in range(2400):
		var dy := tram.step(dt)
		elapsed += dt
		assert_true(dy >= 0.0, "Moving to hub monotonically increases Y")
		peak_speed = maxf(peak_speed, tram.current_speed_mps)
		assert_true(tram.current_speed_mps <= 25.0 + 1e-5, "Speed never exceeds 25 m/s")
		if not tram.is_moving():
			break

	assert_eq(tram.state, TramKinematicsScript.TramState.AT_HUB)
	assert_eq(tram.get_state_name(), "AT_HUB")
	assert_true(tram.are_doors_open(), "Doors reopen on arrival at hub")
	assert_almost_eq(tram.current_y, -2.0, 1e-4, "Arrived exactly at hub Y")
	assert_almost_eq(tram.current_speed_mps, 0.0, 1e-6)
	assert_almost_eq(tram.get_progress_01(), 1.0, 1e-6)
	assert_almost_eq(peak_speed, 25.0, 1e-2, "Reaches cruise speed 25 m/s")
	assert_gt(elapsed, 20.0, "Trip takes trapezoidal ~24.9s")
	assert_lt(elapsed, 30.0)

	# Return trip to Ring
	assert_true(tram.dispatch_toggle(), "Toggle from AT_HUB returns to ring")
	assert_eq(tram.state, TramKinematicsScript.TramState.MOVING_TO_RING)
	assert_false(tram.are_doors_open())
	for _i in range(2400):
		var dy := tram.step(dt)
		assert_true(dy <= 0.0, "Moving to ring monotonically decreases Y")
		if not tram.is_moving():
			break

	assert_eq(tram.state, TramKinematicsScript.TramState.AT_RING)
	assert_almost_eq(tram.current_y, -500.0, 1e-4, "Returned cleanly to ring Y")
	assert_almost_eq(tram.get_progress_01(), 0.0, 1e-6)
	assert_true(tram.are_doors_open())


func test_player_mode_hysteresis_and_mag_boots() -> void:
	var model := PlayerLocomotionModelScript.new()
	assert_eq(model.get_mode_name(), "WALK")

	# Hysteresis WALK -> EVA_FLOAT below 0.05g
	assert_eq(model.update_mode(0.06, false), PlayerLocomotionModelScript.LocomotionMode.WALK)
	assert_eq(model.update_mode(0.04, false), PlayerLocomotionModelScript.LocomotionMode.EVA_FLOAT)
	assert_eq(model.get_mode_name(), "EVA_FLOAT")

	# Hysteresis EVA_FLOAT -> WALK only at >= 0.08g
	assert_eq(model.update_mode(0.06, false), PlayerLocomotionModelScript.LocomotionMode.EVA_FLOAT)
	assert_eq(model.update_mode(0.09, false), PlayerLocomotionModelScript.LocomotionMode.WALK)

	# Drop back to zero-G and engage Mag-Boots on ferrous plate
	model.update_mode(0.0, false)
	assert_false(model.toggle_mag_boots(false), "Cannot latch without ferrous surface")
	assert_true(model.mag_boots_requested)
	assert_eq(model.update_mode(0.0, true, Vector3(2.0, 0.0, 0.0)), PlayerLocomotionModelScript.LocomotionMode.MAG_BOOT)
	assert_true(model.mag_boots_latched)
	assert_eq(model.get_mode_name(), "MAG_BOOT")
	assert_almost_eq(model.latched_surface_normal.distance_to(Vector3(1.0, 0.0, 0.0)), 0.0, 1e-6)

	# Leaving ferrous surface detaches to EVA_FLOAT; returning re-latches
	assert_eq(model.update_mode(0.0, false), PlayerLocomotionModelScript.LocomotionMode.EVA_FLOAT)
	assert_false(model.mag_boots_latched)
	assert_eq(model.update_mode(0.0, true, Vector3.UP), PlayerLocomotionModelScript.LocomotionMode.MAG_BOOT)
	assert_true(model.mag_boots_latched)

	# Toggle off releases latch
	assert_false(model.toggle_mag_boots(true))
	assert_false(model.mag_boots_requested)
	assert_false(model.mag_boots_latched)
	assert_eq(model.update_mode(0.0, true), PlayerLocomotionModelScript.LocomotionMode.EVA_FLOAT)


func test_eva_thrust_clamp_and_damping() -> void:
	var model := PlayerLocomotionModelScript.new()
	var dt := 0.1
	var vel := Vector3.ZERO
	assert_almost_eq(model.compute_eva_velocity_step(Vector3(1.0, 0.0, 0.0), Vector3.FORWARD, Vector3.ZERO, 0.0).x, 1.0, 1e-6)

	for _i in range(30):
		vel = model.compute_eva_velocity_step(vel, Vector3(1.0, 1.0, 0.0), Vector3.ZERO, dt)

	assert_almost_eq(vel.length(), PlayerLocomotionModelScript.EVA_MAX_SPEED_MPS, 1e-5, "EVA speed clamps at 8.0 m/s")
	assert_gt(vel.x, 0.0)
	assert_gt(vel.y, 0.0)

	var speed_before_damp := vel.length()
	for _i in range(20):
		vel = model.compute_eva_velocity_step(vel, Vector3.ZERO, Vector3.ZERO, dt)
	assert_lt(vel.length(), speed_before_damp * 0.2, "Idle EVA velocity damps smoothly")


func test_walk_coriolis_jump_deflection() -> void:
	var frame := RotatingFrameScript.from_target_gravity(9.81, 500.0)
	var model := PlayerLocomotionModelScript.new()
	var pos := Vector3(0.0, -500.0, 0.0)
	var up := frame.compute_local_up(pos)
	var gravity := frame.compute_centrifugal_acceleration(pos)
	var dt := 1.0 / 60.0

	var vel := model.compute_walk_velocity_step(
		Vector3.ZERO,
		Vector3.ZERO,
		up,
		gravity,
		Vector3.ZERO,
		true,
		true,
		false,
		dt
	)
	assert_almost_eq(vel.y, PlayerLocomotionModelScript.JUMP_SPEED_MPS, 1e-5)

	for _i in range(30):
		var coriolis := frame.compute_coriolis_acceleration(vel)
		vel = model.compute_walk_velocity_step(
			vel,
			Vector3.ZERO,
			up,
			gravity,
			coriolis,
			false,
			false,
			false,
			dt
		)
	assert_gt(vel.x, 0.05, "Jumping inward at bottom ring deflects spinward (+X) via Coriolis")

	var mag_vel := model.compute_mag_boot_velocity_step(
		Vector3(0.0, 0.0, -1.0),
		Vector3(1.0, 0.0, 0.0),
		true,
		dt
	)
	assert_almost_eq(mag_vel.z, -PlayerLocomotionModelScript.MAG_BOOT_SPEED_MPS, 1e-5)
	assert_lt(mag_vel.x, 0.0, "Mag-boots pull toward -normal")


func test_debug_hud_snapshot_formatting() -> void:
	var snap := DebugHudSnapshotScript.new()
	snap.grid_id = "StationGrid"
	snap.local_gravity_g = Vector3(0.0, -1.0, 0.0)
	snap.local_velocity_mps = Vector3(3.0, 0.0, 4.0)
	snap.ship_heat_percent = -1.0
	snap.locomotion_mode = "WALK"
	snap.mag_boots_latched = false

	assert_eq(snap.format_grid_id(), "Grid ID: StationGrid")
	assert_eq(snap.format_gravity(), "Local Gravity: 1.00g (0.00, -1.00, 0.00)")
	assert_eq(snap.format_velocity(), "Local Velocity: 5.00 m/s (3.00, 0.00, 4.00)")
	assert_eq(snap.format_ship_heat(), "Ship Heat: N/A")

	var overlay := snap.format_full_overlay()
	assert_true(overlay.contains("Grid ID: StationGrid"))
	assert_true(overlay.contains("Ship Heat: N/A"))
	assert_true(overlay.contains("Mode: WALK | Mag-Boots: OFF"))

	snap.grid_id = "ShuttleGrid"
	snap.local_gravity_g = Vector3.ZERO
	snap.ship_heat_percent = 0.0
	snap.locomotion_mode = "MAG_BOOT"
	snap.mag_boots_latched = true
	assert_eq(snap.format_ship_heat(), "Ship Heat: 0.0%")
	assert_true(snap.format_full_overlay().contains("Mode: MAG_BOOT | Mag-Boots: LATCHED"))
