extends "res://tests/test_case.gd"

const CombatLockoutScript := preload("res://src/core/camera/combat_lockout.gd")
const VanityCameraModelScript := preload("res://src/core/camera/vanity_camera_model.gd")
const DebugHudSnapshotScript := preload("res://src/core/telemetry/debug_hud_snapshot.gd")


func test_combat_lockout_disables_reticle_locks_and_firing() -> void:
	var lockout := CombatLockoutScript.new()
	assert_false(lockout.is_locked_out())
	assert_true(lockout.is_combat_reticle_visible())
	assert_true(lockout.can_lock_targets())
	assert_true(lockout.can_fire_weapons())
	assert_eq(lockout.get_lockout_status_text(), "COMBAT: ARMED")

	# Armed state allows target lock and weapon fire
	assert_true(lockout.try_acquire_target_lock("DRONE_ALPHA"))
	assert_eq(lockout.target_lock_id, "DRONE_ALPHA")
	assert_true(lockout.try_fire_weapon())

	# Engaging vanity camera clears existing target lock, hides reticle, and blocks actions
	lockout.set_vanity_camera_active(true)
	assert_true(lockout.is_locked_out())
	assert_true(lockout.is_vanity_lockout_active())
	assert_false(lockout.is_combat_reticle_visible())
	assert_eq(lockout.target_lock_id, "", "Existing target lock cleared when locked out")
	assert_false(lockout.try_acquire_target_lock("DRONE_BETA"))
	assert_eq(lockout.last_blocked_action, "TARGET_LOCK")
	assert_false(lockout.try_fire_weapon())
	assert_eq(lockout.last_blocked_action, "FIRE_PRIMARY")
	assert_true(lockout.get_lockout_status_text().contains("VANITY_CAM"))

	# Docked safe-zone and unseated flags also enforce lockout independently
	lockout.set_docked_safe_zone(true)
	lockout.set_pilot_seated(false)
	var status_all := lockout.get_lockout_status_text()
	assert_true(status_all.contains("VANITY_CAM"))
	assert_true(status_all.contains("DOCKED_SAFE"))
	assert_true(status_all.contains("UNSEATED"))

	lockout.set_vanity_camera_active(false)
	assert_false(lockout.is_vanity_lockout_active())
	assert_true(lockout.is_locked_out(), "Still locked out while docked & unseated")
	assert_false(lockout.try_fire_weapon())

	# Releasing all lockout flags restores armed state
	lockout.set_docked_safe_zone(false)
	lockout.set_pilot_seated(true)
	assert_false(lockout.is_locked_out())
	assert_true(lockout.is_combat_reticle_visible())
	assert_eq(lockout.get_lockout_status_text(), "COMBAT: ARMED")
	assert_true(lockout.try_acquire_target_lock("DRONE_GAMMA"))
	assert_true(lockout.try_fire_weapon())
	assert_eq(lockout.last_blocked_action, "")


func test_vanity_hull_preset_cycling_and_wrap() -> void:
	var lockout := CombatLockoutScript.new()
	var vanity := VanityCameraModelScript.new([], lockout)
	assert_eq(vanity.mode, VanityCameraModelScript.CameraMode.FIRST_PERSON)
	assert_false(vanity.is_vanity_active())
	assert_false(lockout.is_vanity_lockout_active())
	assert_eq(vanity.presets.size(), 4)

	# Engage vanity camera -> preset 0 (Wingtip Starboard)
	assert_true(vanity.toggle_vanity_camera())
	assert_true(vanity.is_vanity_active())
	assert_true(lockout.is_vanity_lockout_active())
	assert_eq(vanity.mode, VanityCameraModelScript.CameraMode.HULL_PRESET)
	assert_eq(vanity.active_preset_index, 0)
	assert_eq(vanity.get_active_view_name(), "Wingtip Starboard")
	assert_almost_eq(vanity.get_active_fov(), 72.0, 1e-5)

	var expected_names := [
		"Dorsal Spine",
		"Landing Skids",
		"Thruster Exhaust",
	]
	for i in range(expected_names.size()):
		vanity.cycle_next_view()
		assert_eq(vanity.mode, VanityCameraModelScript.CameraMode.HULL_PRESET)
		assert_eq(vanity.active_preset_index, i + 1)
		assert_eq(vanity.get_active_view_name(), expected_names[i])
		assert_true(lockout.is_vanity_lockout_active())

	# Next after final preset enters FREE_ORBIT_DRONE, then wraps back to preset 0
	vanity.cycle_next_view()
	assert_eq(vanity.mode, VanityCameraModelScript.CameraMode.FREE_ORBIT_DRONE)
	assert_eq(vanity.get_active_view_name(), "Free Orbit Drone")
	assert_true(lockout.is_vanity_lockout_active())

	vanity.cycle_next_view()
	assert_eq(vanity.mode, VanityCameraModelScript.CameraMode.HULL_PRESET)
	assert_eq(vanity.active_preset_index, 0)
	assert_eq(vanity.get_active_view_name(), "Wingtip Starboard")

	# Reverse wrap: preset 0 -> FREE_ORBIT_DRONE -> preset 3
	vanity.cycle_prev_view()
	assert_eq(vanity.mode, VanityCameraModelScript.CameraMode.FREE_ORBIT_DRONE)
	vanity.cycle_prev_view()
	assert_eq(vanity.mode, VanityCameraModelScript.CameraMode.HULL_PRESET)
	assert_eq(vanity.active_preset_index, 3)

	# Return cleanly to FIRST_PERSON
	vanity.set_first_person()
	assert_false(vanity.is_vanity_active())
	assert_false(lockout.is_vanity_lockout_active())
	assert_eq(vanity.get_active_view_name(), "First-Person Cockpit")


func test_vanity_free_orbit_drone_radius_and_pitch_bounds() -> void:
	var vanity := VanityCameraModelScript.new()
	vanity.select_drone_mode()
	assert_eq(vanity.mode, VanityCameraModelScript.CameraMode.FREE_ORBIT_DRONE)

	# Pitch clamping at +1.48 and -1.48 rad
	vanity.update_free_drone(Vector2(2.0, 20.0), Vector3.ZERO, 0.0, 1.0)
	assert_almost_eq(vanity.drone_pitch_rad, VanityCameraModelScript.DRONE_MAX_PITCH_RAD, 1e-6)
	var xf_up := vanity.compute_local_transform()
	assert_true(xf_up.basis.is_conformal(), "Max positive pitch transform stays orthonormal")
	assert_almost_eq(xf_up.basis.determinant(), 1.0, 1e-5)

	vanity.update_free_drone(Vector2(0.0, -40.0), Vector3.ZERO, 0.0, 1.0)
	assert_almost_eq(vanity.drone_pitch_rad, -VanityCameraModelScript.DRONE_MAX_PITCH_RAD, 1e-6)

	# Zoom out clamping at drone_max_radius_m (60.0 m)
	vanity.update_free_drone(Vector2.ZERO, Vector3.ZERO, 50.0, 1.0)
	var xf_far := vanity.compute_local_transform()
	assert_almost_eq(vanity.drone_distance_m, VanityCameraModelScript.DEFAULT_DRONE_MAX_RADIUS_M, 1e-5)
	assert_almost_eq(xf_far.origin.length(), VanityCameraModelScript.DEFAULT_DRONE_MAX_RADIUS_M, 1e-4)

	# Zoom in clamping at drone_min_radius_m (6.0 m)
	vanity.update_free_drone(Vector2.ZERO, Vector3.ZERO, -50.0, 1.0)
	var xf_near := vanity.compute_local_transform()
	assert_almost_eq(vanity.drone_distance_m, VanityCameraModelScript.DEFAULT_DRONE_MIN_RADIUS_M, 1e-5)
	assert_almost_eq(xf_near.origin.length(), VanityCameraModelScript.DEFAULT_DRONE_MIN_RADIUS_M, 1e-4)

	# Pan movement also respects [min_radius, max_radius] total local distance
	for _i in range(20):
		vanity.update_free_drone(Vector2.ZERO, Vector3(0.0, 0.0, 1.0), 0.0, 0.5)
	var xf_pan_far := vanity.compute_local_transform()
	assert_true(
		xf_pan_far.origin.length() <= VanityCameraModelScript.DEFAULT_DRONE_MAX_RADIUS_M + 1e-4
		and xf_pan_far.origin.length() >= VanityCameraModelScript.DEFAULT_DRONE_MIN_RADIUS_M - 1e-4
	)
	assert_almost_eq(xf_pan_far.basis.determinant(), 1.0, 1e-5)


func test_debug_hud_snapshot_stage2_and_stage1_compat() -> void:
	var snap := DebugHudSnapshotScript.new()
	snap.grid_id = "ShuttleGrid"
	snap.local_gravity_g = Vector3(0.0, 0.0, 2.04)
	snap.local_velocity_mps = Vector3(0.0, 0.0, -40.0)
	snap.ship_heat_percent = 0.0
	snap.locomotion_mode = "SEATED"
	snap.mag_boots_latched = false

	# Empty Stage 2 strings preserve exact byte-for-byte Stage 1 overlay format
	var expected_stage1 := "\n".join([
		"Grid ID: ShuttleGrid",
		"Local Gravity: 2.04g (0.00, 0.00, 2.04)",
		"Local Velocity: 40.00 m/s (0.00, 0.00, -40.00)",
		"Ship Heat: 0.0%",
		"Mode: SEATED | Mag-Boots: OFF",
	])
	assert_eq(snap.format_full_overlay(), expected_stage1)

	# Non-empty Stage 2 fields append cleanly after Mode line
	snap.flight_status = "Flight: FREE_FLIGHT | FA ON | RC OFF"
	snap.combat_lockout_text = "COMBAT LOCKOUT (VANITY_CAM)"
	var full_stage2 := snap.format_full_overlay()
	assert_true(full_stage2.begins_with(expected_stage1))
	assert_true(full_stage2.contains("Flight: FREE_FLIGHT | FA ON | RC OFF"))
	assert_true(full_stage2.contains("COMBAT LOCKOUT (VANITY_CAM)"))
	assert_eq(snap.format_grid_id(), "Grid ID: ShuttleGrid")
	assert_eq(snap.format_ship_heat(), "Ship Heat: 0.0%")
