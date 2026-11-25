extends SceneTree
## Headless Stage 2 scene instantiation, Jolt physics stepping, 6-DoF flight,
## docking momentum handoff, Vanity Camera + CombatLockout, and HUD verification script.
##
## Usage:
##   godot --headless --path . -s res://tests/verify_scene.gd

const STAGE2_SCENE_PATH := "res://scenes/stage2_flight.tscn"
const TramKinematicsScript := preload("res://src/core/physics/tram_kinematics.gd")
const REQUIRED_INPUT_ACTIONS := [
	# Stage 1 actions
	"move_forward",
	"move_backward",
	"move_left",
	"move_right",
	"eva_up",
	"eva_down",
	"eva_roll_left",
	"eva_roll_right",
	"sprint",
	"toggle_mag_boots",
	"interact",
	"toggle_mouse_capture",
	# Stage 2 actions
	"flight_pitch_up",
	"flight_pitch_down",
	"flight_yaw_left",
	"flight_yaw_right",
	"toggle_flight_assist",
	"toggle_rotational_correction",
	"dock_undock",
	"toggle_vanity_camera",
	"vanity_camera_next",
	"vanity_camera_prev",
	"fire_primary",
	"target_lock",
]


class _ErrorCaptureLogger extends Logger:
	var errors: PackedStringArray = PackedStringArray()

	func _log_error(
		function: String,
		file: String,
		line: int,
		code: String,
		rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type == Logger.ERROR_TYPE_WARNING:
			return
		var msg := rationale if not rationale.is_empty() else code
		errors.append("%s (%s:%d in %s)" % [msg, file, line, function])


var _error_logger: _ErrorCaptureLogger = null
var _scene: Node = null
var _grid_manager: Node = null
var _station_grid: Node = null
var _spoke_tram: Node = null
var _shuttle_grid: Node = null
var _vanity_cam: Node = null
var _shuttle_ctrl: Node = null
var _player: CharacterBody3D = null
var _debug_hud: CanvasLayer = null

var _phase: int = 0
var _phase_ticks: int = 0
var _total_ticks: int = 0
var _failures: PackedStringArray = PackedStringArray()

var _saw_entering_seat: bool = false
var _saw_exiting_seat: bool = false
var _standup_teleported_to_ring: bool = false
var _saw_undocking: bool = false
var _saw_docking_capture: bool = false
var _max_burn_grav_g: float = 0.0
var _saw_rc_active_in_bay: bool = false
var _fa_off_burn_done: bool = false
var _coast_ref_speed: float = 0.0
var _coast_ref_ang_speed: float = 0.0
var _vanity_step_index: int = 0
var _dock_return_subphase: int = 0
var _post_ready_checked: bool = false
var _quitting: bool = false
var _tram_prev_rel_y: float = 0.0
var _tram_ceil_ticks: int = 0
var _tram_max_ceil_jitter: float = 0.0
var _last_delta: float = 1.0 / 60.0


func _initialize() -> void:
	_error_logger = _ErrorCaptureLogger.new()
	OS.add_logger(_error_logger)

	_verify_project_settings()
	_verify_input_actions()
	if not _failures.is_empty():
		_finish_and_quit(1)
		return

	var packed := ResourceLoader.load(STAGE2_SCENE_PATH) as PackedScene
	if packed == null:
		_fail("Failed to load PackedScene: %s" % STAGE2_SCENE_PATH)
		_finish_and_quit(1)
		return

	_scene = packed.instantiate()
	if _scene == null:
		_fail("Failed to instantiate %s" % STAGE2_SCENE_PATH)
		_finish_and_quit(1)
		return

	root.add_child(_scene)

	_grid_manager = _scene.get_node_or_null("GridManager")
	_station_grid = _scene.get_node_or_null("StationGrid")
	_spoke_tram = _scene.get_node_or_null("StationGrid/SpokeTram")
	_shuttle_grid = _scene.get_node_or_null("StationGrid/ShuttleGrid")
	_vanity_cam = _scene.get_node_or_null("StationGrid/ShuttleGrid/VehicleVanityCamera")
	_shuttle_ctrl = _scene.get_node_or_null("ShuttleController")
	_player = _scene.get_node_or_null("Player") as CharacterBody3D
	_debug_hud = _scene.get_node_or_null("DebugHUD") as CanvasLayer

	_assert_true(_grid_manager != null, "GridManager node missing")
	_assert_true(_station_grid != null, "StationGrid node missing")
	_assert_true(_spoke_tram != null, "StationGrid/SpokeTram node missing")
	_assert_true(_shuttle_grid != null, "StationGrid/ShuttleGrid node missing")
	_assert_true(_vanity_cam != null, "VehicleVanityCamera node missing")
	_assert_true(_shuttle_ctrl != null, "ShuttleController node missing")
	_assert_true(_player != null, "Player node missing")
	_assert_true(_debug_hud != null, "DebugHUD node missing")

	if DisplayServer.get_name() == "headless":
		_assert_true(
			Input.mouse_mode != Input.MOUSE_MODE_CAPTURED,
			"Mouse must not be captured in headless mode"
		)

	if not _failures.is_empty():
		_finish_and_quit(1)


func _physics_process(delta: float) -> bool:
	if _quitting:
		return true

	_last_delta = delta
	_total_ticks += 1
	_phase_ticks += 1

	if (_error_logger != null and not _error_logger.errors.is_empty()) or not _failures.is_empty():
		_finish_and_quit(1)
		return true

	if not _post_ready_checked:
		_post_ready_checked = true
		_verify_post_ready_geometry()
		if not _failures.is_empty():
			_finish_and_quit(1)
			return true

	if _total_ticks > 2600:
		_fail("Timed out waiting for Stage 2 verification phases (phase=%d)" % _phase)
		_finish_and_quit(1)
		return true

	match _phase:
		0:
			# Phase 1: Hub spawn settled with Mag-Boots latched -> move to cockpit & enter seat.
			if _phase_ticks >= 10:
				_check_hub_walkway_spawn_and_enter_cockpit()
		1:
			# Phase 2: Observe continuous ENTERING_SEAT -> SEATED transition, MFDs, and HUD.
			_step_check_seat_entry()
		2:
			# Phase 3: Undock -> UNDOCKING -> FREE_FLIGHT, verify hatch close, clamp open, handoff error.
			_step_check_undocking()
		3:
			# Phase 4: Thrust forward out open docking slot past z > 60 m; verify apparent g & RC zone disengage.
			_step_check_departure_flight()
		4:
			# Phase 5: Toggle FA OFF, apply thrust + roll, release controls, verify Newtonian coasting.
			_step_check_fa_off_coasting()
		5:
			# Phase 6: Cycle all 4 Vanity presets + FREE_ORBIT_DRONE, verify CombatLockout, return to FIRST_PERSON.
			_step_check_vanity_camera_and_lockout()
		6:
			# Phase 7: Toggle FA ON + RC ON, fly back inside bay, align, request_dock() -> DOCKED.
			_step_check_return_and_dock()
		7:
			# Phase 8: Stand up via continuous EXITING_SEAT -> STANDING, check Ring Concourse ~1.0g.
			_step_check_stand_up_and_ring_regression()
		8:
			# Phase 9: Post-re-dock unlatched SpokeTram downward transit (MOVING_TO_RING, EVA_FLOAT).
			_step_check_unlatched_tram_down()
		9:
			# Phase 10: Post-re-dock unlatched SpokeTram upward transit (MOVING_TO_HUB from Ring).
			_step_check_unlatched_tram_up()
		10:
			# Phase 11: Open-space EVA transition StationGrid -> SystemFrame 0.00g.
			_step_check_open_space_system_frame()

	if not _failures.is_empty():
		_finish_and_quit(1)
		return true

	if _phase == 11:
		_finish_and_quit(0 if _failures.is_empty() and _error_logger.errors.is_empty() else 1)
		return true

	return false


func _verify_project_settings() -> void:
	var engine := String(ProjectSettings.get_setting("physics/3d/physics_engine", ""))
	_assert_true(engine == "Jolt Physics", "Expected physics/3d/physics_engine='Jolt Physics', got '%s'" % engine)

	var main_scene := String(ProjectSettings.get_setting("application/run/main_scene", ""))
	_assert_true(
		main_scene == STAGE2_SCENE_PATH,
		"Expected application/run/main_scene='%s', got '%s'" % [STAGE2_SCENE_PATH, main_scene]
	)

	var layer7 := String(ProjectSettings.get_setting("layer_names/3d_physics/layer_7", ""))
	_assert_true(layer7 == "ShuttleHull", "Expected layer_names/3d_physics/layer_7='ShuttleHull', got '%s'" % layer7)


func _verify_input_actions() -> void:
	for action in REQUIRED_INPUT_ACTIONS:
		_assert_true(InputMap.has_action(action), "Missing InputMap action: %s" % action)


func _verify_post_ready_geometry() -> void:
	_assert_true(_scene.get_node_or_null("SystemFrame") != null, "SystemFrame grid node missing")

	if _shuttle_grid != null:
		var csg_count := _count_csg_nodes(_shuttle_grid)
		_assert_true(csg_count == 0, "ShuttleGrid must contain 0 CSGShape3D nodes, found %d" % csg_count)

	if _station_grid != null:
		var containment := _station_grid.get_node_or_null("StationGeometry/CentralZeroGHub/DockingSlotContainment")
		_assert_true(containment == null, "DockingSlotContainment must be omitted when open_docking_slot == true")
		var clamp_jaws := _station_grid.get_node_or_null("StationGeometry/CentralZeroGHub/DockingClampJaws")
		_assert_true(clamp_jaws != null, "DockingClampJaws missing from StationGrid")
		var ext_shell := _station_grid.get_node_or_null("StationGeometry/StationExteriorShell")
		_assert_true(ext_shell != null, "StationExteriorShell missing from StationGrid")
		if ext_shell != null:
			var doorway_box := AABB(Vector3(-3.0, -1.9, -2.5), Vector3(6.0, 3.8, 1.0))
			var shell_meshes: Array[MeshInstance3D] = []
			_collect_mesh_instances(ext_shell, shell_meshes)
			for mi in shell_meshes:
				if mi.mesh == null:
					continue
				var world_aabb := mi.global_transform * mi.mesh.get_aabb()
				_assert_true(
					not world_aabb.intersects(doorway_box),
					"Exterior shell mesh %s obstructs Hub tram doorway: %s" % [mi.name, str(world_aabb)]
				)

	_verify_no_tram_corner_overlaps()


func _check_hub_walkway_spawn_and_enter_cockpit() -> void:
	var grid_id := String(_player.call("get_active_grid_id"))
	var mode_name := String(_player.call("get_locomotion_mode_name"))
	var tram_state := String(_spoke_tram.call("get_state_name"))
	_assert_true(grid_id == "StationGrid", "Expected Hub spawn in StationGrid, got %s" % grid_id)
	_assert_true(mode_name == "MAG_BOOT", "Expected Mag-Boots latched on Hub walkway, got %s" % mode_name)
	_assert_true(tram_state == "AT_HUB", "Expected SpokeTram at AT_HUB, got %s" % tram_state)
	print("[PASS] Phase 1: Hub spawn & Stage 2 project wiring confirmed (grid=%s mode=%s tram=%s)" % [grid_id, mode_name, tram_state])

	# Move player to cockpit stand anchor inside ShuttleGrid and trigger PilotSeatConsole.
	_player.call("teleport_for_test_in_grid", "ShuttleGrid", Vector3(0.0, -0.60, -6.1), Vector3.ZERO, true)
	var pivot := _player.get("camera_pivot") as Node3D
	if pivot != null:
		pivot.rotation = Vector3(-0.36, 0.0, 0.0)

	var seat_console := _shuttle_grid.get_node_or_null("ShuttleHull/Room_Cockpit/PilotSeatConsole")
	_assert_true(seat_console != null, "PilotSeatConsole missing")
	if seat_console != null:
		seat_console.call("trigger", _player)
	_saw_entering_seat = String(_player.call("get_seat_state_name")) == "ENTERING_SEAT"
	_assert_true(_saw_entering_seat, "Expected ENTERING_SEAT transition on PilotSeatConsole trigger")

	_phase = 1
	_phase_ticks = 0


func _step_check_seat_entry() -> void:
	var seat_state := String(_player.call("get_seat_state_name"))
	if seat_state == "ENTERING_SEAT":
		_saw_entering_seat = true
		return
	if seat_state == "SEATED":
		_assert_true(_saw_entering_seat, "Never observed intermediate ENTERING_SEAT state")
		var mfd_center := _shuttle_grid.get_node_or_null("ShuttleHull/Room_Cockpit/CockpitMfdLabel") as Label3D
		var mfd_dock := _shuttle_grid.get_node_or_null("ShuttleHull/Room_Cockpit/CockpitDockMfdLabel") as Label3D
		var mfd_sys := _shuttle_grid.get_node_or_null("ShuttleHull/Room_Cockpit/CockpitSysMfdLabel") as Label3D
		_assert_true(mfd_center != null and not mfd_center.text.is_empty(), "CockpitMfdLabel missing or empty")
		_assert_true(mfd_dock != null and not mfd_dock.text.is_empty(), "CockpitDockMfdLabel missing or empty")
		_assert_true(mfd_sys != null and not mfd_sys.text.is_empty(), "CockpitSysMfdLabel missing or empty")

		var hud_text := String(_debug_hud.call("get_overlay_text"))
		_assert_true(hud_text.contains("Grid ID: ShuttleGrid"), "HUD missing Grid ID: ShuttleGrid while seated")
		_assert_true(hud_text.contains("Ship Heat: 0.0%"), "HUD missing Ship Heat: 0.0% while seated")
		_assert_true(not String(_debug_hud.call("get_flight_status_text")).is_empty(), "FlightStatusLabel empty")
		_assert_true(String(_debug_hud.call("get_combat_lockout_text")).contains("DOCKED_SAFE"), "Expected DOCKED_SAFE lockout while docked")
		_assert_true(not bool(_debug_hud.call("is_combat_reticle_visible")), "Reticle should be hidden while docked")

		print("[PASS] Phase 2: Continuous seat entry & diegetic MFDs confirmed (%s)" % seat_state)

		var undocked := bool(_shuttle_ctrl.call("request_undock"))
		_assert_true(undocked, "ShuttleController.request_undock() failed")
		_saw_undocking = String(_shuttle_ctrl.call("get_docking_state_name")) == "UNDOCKING"
		_assert_true(_saw_undocking, "Expected UNDOCKING state immediately after request_undock()")
		_phase = 2
		_phase_ticks = 0
		return

	if _phase_ticks > 60:
		_fail("Seat entry did not reach SEATED in time (state=%s)" % seat_state)


func _step_check_undocking() -> void:
	var dock_state := String(_shuttle_ctrl.call("get_docking_state_name"))
	if dock_state == "UNDOCKING":
		_saw_undocking = true
		return
	if dock_state == "FREE_FLIGHT":
		_assert_true(_saw_undocking, "Never observed intermediate UNDOCKING state")
		var hatch_body := _shuttle_grid.get_node_or_null("ShuttleHull/Room_Airlock/AftAirlockHatch")
		_assert_true(hatch_body != null and not bool(hatch_body.get_meta("is_open")), "AftAirlockHatch must auto-close on undock")

		var clamp_jaws := _station_grid.get_node_or_null("StationGeometry/CentralZeroGHub/DockingClampJaws")
		_assert_true(clamp_jaws != null and bool(clamp_jaws.get_meta("jaws_open")), "DockingClampJaws must open on undock")

		var err_mps := float(_shuttle_ctrl.call("get_last_handoff_velocity_error_mps"))
		_assert_true(err_mps <= 1e-3, "Undock momentum handoff error %.6f > 1e-3 m/s" % err_mps)
		_assert_true(_shuttle_grid.get_parent() == _scene, "ShuttleGrid must reparent to Stage2Flight root when undocked")
		_assert_true(bool(_shuttle_ctrl.call("is_rotational_correction_active")), "Expected RC active inside bay after undock")
		_assert_true(bool(_debug_hud.call("is_combat_reticle_visible")), "Expected reticle visible in FREE_FLIGHT first-person")

		print("[PASS] Phase 3: Undocked to FREE_FLIGHT (handoff_err=%.6f m/s, hatch closed, clamps open)" % err_mps)
		_max_burn_grav_g = 0.0
		_saw_rc_active_in_bay = true
		_shuttle_ctrl.call("set_test_flight_input", Vector3(0.0, 0.0, -1.0), Vector3.ZERO)
		_phase = 3
		_phase_ticks = 0
		return

	if _phase_ticks > 60:
		_fail("Undocking did not reach FREE_FLIGHT in time (state=%s)" % dock_state)


func _step_check_departure_flight() -> void:
	var grav_g := (_shuttle_ctrl.call("get_apparent_gravity_g_body") as Vector3).length()
	_max_burn_grav_g = maxf(_max_burn_grav_g, grav_g)
	var pos_station := _shuttle_ctrl.call("get_shuttle_pos_in_station") as Vector3
	var rc_active := bool(_shuttle_ctrl.call("is_rotational_correction_active"))
	if pos_station.z < 50.0 and rc_active:
		_saw_rc_active_in_bay = true

	if pos_station.z > 62.0:
		_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, Vector3.ZERO)
		_assert_true(_max_burn_grav_g > 0.5, "Expected apparent gravity > 0.5g during forward burn, got %.3fg" % _max_burn_grav_g)
		_assert_true(_saw_rc_active_in_bay, "Expected rotational_correction_active == true inside bay")
		_assert_true(not rc_active, "Expected rotational_correction_active == false outside bay (z=%.2fm)" % pos_station.z)

		print("[PASS] Phase 4: Departed open slot cleanly (z=%.2fm, max_burn=%.2fg, RC auto-disengaged)" % [pos_station.z, _max_burn_grav_g])

		var fa_enabled := bool(_shuttle_ctrl.call("toggle_flight_assist"))
		_assert_true(not fa_enabled, "Expected toggle_flight_assist() to switch to FA OFF")
		_fa_off_burn_done = false
		_shuttle_ctrl.call("set_test_flight_input", Vector3(0.35, 0.0, 0.35), Vector3(0.0, 0.0, 0.55))
		_phase = 4
		_phase_ticks = 0
		return

	if _phase_ticks > 300:
		_fail("Shuttle did not clear station slot past z=62m (pos=%s)" % str(pos_station))


func _step_check_fa_off_coasting() -> void:
	var flight_model: RefCounted = _shuttle_ctrl.get("flight_model") as RefCounted
	if not _fa_off_burn_done:
		if _phase_ticks >= 15:
			_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, Vector3.ZERO)
			_fa_off_burn_done = true
			_phase_ticks = 0
		return

	if _phase_ticks == 1:
		_coast_ref_speed = float(_shuttle_ctrl.call("get_speed_mps"))
		_coast_ref_ang_speed = (flight_model.get("angular_velocity_body") as Vector3).length()
		_assert_true(_coast_ref_speed > 1.0, "Expected non-zero linear speed in FA OFF, got %.3f" % _coast_ref_speed)
		_assert_true(_coast_ref_ang_speed > 0.1, "Expected non-zero roll rate in FA OFF, got %.3f" % _coast_ref_ang_speed)
		return

	if _phase_ticks >= 21:
		var speed_after := float(_shuttle_ctrl.call("get_speed_mps"))
		var ang_after := (flight_model.get("angular_velocity_body") as Vector3).length()
		_assert_true(absf(speed_after - _coast_ref_speed) <= 0.05, "FA OFF linear speed drifted: %.4f -> %.4f" % [_coast_ref_speed, speed_after])
		_assert_true(absf(ang_after - _coast_ref_ang_speed) <= 0.02, "FA OFF angular speed drifted: %.4f -> %.4f" % [_coast_ref_ang_speed, ang_after])

		print("[PASS] Phase 5: FA OFF Newtonian linear + angular coasting verified (v=%.2fm/s, w=%.2frad/s)" % [speed_after, ang_after])

		# Set up target lock before cycling Vanity Camera Suite.
		_assert_true(bool(_shuttle_ctrl.call("try_acquire_target_lock", "DRONE_TARGET")), "Expected target lock before Vanity Camera")
		_vanity_step_index = 0
		_phase = 5
		_phase_ticks = 0


func _step_check_vanity_camera_and_lockout() -> void:
	var lockout: RefCounted = _shuttle_ctrl.call("get_combat_lockout") as RefCounted
	var fp_cam := _player.get("camera_3d") as Camera3D
	var ext_cam := _vanity_cam.get("camera_3d") as Camera3D
	var boresight := _shuttle_grid.get_node_or_null("ShuttleHull/Room_Cockpit/CockpitCanopyHud/BoreSightReticle") as Node3D

	if _vanity_step_index < 5:
		_shuttle_ctrl.call("cycle_vanity_next")
		_assert_true(bool(_vanity_cam.call("is_vanity_active")), "Vanity cam should be active at step %d" % _vanity_step_index)
		_assert_true(ext_cam != null and ext_cam.current, "Vanity Camera3D should be current")
		_assert_true(fp_cam != null and not fp_cam.current, "First-person Camera3D must not be current in vanity mode")
		_assert_true(bool(lockout.call("is_locked_out")), "CombatLockout must be active in vanity mode")
		_assert_true(bool(lockout.call("is_vanity_lockout_active")), "Vanity lockout flag must be set")
		_assert_true(String(lockout.get("target_lock_id")) == "", "Existing target lock must clear on vanity engage")
		_assert_true(not bool(_debug_hud.call("is_combat_reticle_visible")), "DebugHUD reticle must hide in vanity mode")
		_assert_true(boresight != null and not boresight.visible, "Canopy BoreSightReticle must hide in vanity mode")
		_assert_true(not bool(_shuttle_ctrl.call("try_acquire_target_lock", "LOCK_BLOCKED")), "Target lock must fail in vanity mode")
		_assert_true(not bool(_shuttle_ctrl.call("try_fire_weapon")), "Weapon firing must fail in vanity mode")

		if _vanity_step_index == 4:
			_assert_true(bool(_vanity_cam.call("is_drone_mode_active")), "5th vanity view must be FREE_ORBIT_DRONE")
			_vanity_cam.call("step_camera", 0.5, Vector3(0.0, 0.0, -2.0), Vector2(1.0, 5.0), -10.0)
			var drone_dist := (_vanity_cam as Node3D).position.length()
			_assert_true(drone_dist >= 5.99 and drone_dist <= 60.01, "Free orbit drone distance out of [6,60]m bounds: %.3f" % drone_dist)

		_vanity_step_index += 1
		return

	# Wrap back to preset 0, then toggle off back to FIRST_PERSON.
	_shuttle_ctrl.call("cycle_vanity_next")
	_assert_true(not bool(_vanity_cam.call("is_drone_mode_active")), "Expected wrap from drone back to preset 0")
	_assert_true(not bool(_shuttle_ctrl.call("toggle_vanity_camera")), "toggle_vanity_camera() should return to FIRST_PERSON")
	_assert_true(fp_cam != null and fp_cam.current, "First-person Camera3D must be restored")
	_assert_true(ext_cam != null and not ext_cam.current, "Vanity Camera3D must not be current in FIRST_PERSON")
	_assert_true(not bool(lockout.call("is_locked_out")), "CombatLockout must clear upon returning to FIRST_PERSON")
	_assert_true(bool(_debug_hud.call("is_combat_reticle_visible")), "DebugHUD reticle must return in FIRST_PERSON")
	_assert_true(boresight != null and boresight.visible, "Canopy BoreSightReticle must return in FIRST_PERSON")
	_assert_true(bool(_shuttle_ctrl.call("try_acquire_target_lock", "FINAL_LOCK")), "Target lock should succeed in FIRST_PERSON")
	_assert_true(bool(_shuttle_ctrl.call("try_fire_weapon")), "Weapon fire should succeed in FIRST_PERSON")

	print("[PASS] Phase 6: Vanity Camera Suite (4 presets + drone) & CombatLockout verified")

	var fa_back := bool(_shuttle_ctrl.call("toggle_flight_assist"))
	_assert_true(fa_back, "Expected toggle_flight_assist() to restore FA ON")
	_assert_true(bool(_shuttle_ctrl.call("is_rotational_correction_enabled")), "Expected RC enabled for docking return")
	_dock_return_subphase = 0
	_saw_docking_capture = false
	_phase = 6
	_phase_ticks = 0


func _step_check_return_and_dock() -> void:
	var dock_state := String(_shuttle_ctrl.call("get_docking_state_name"))
	if _dock_return_subphase == 0:
		var pos_st := _shuttle_ctrl.call("get_shuttle_pos_in_station") as Vector3
		var basis_st := _shuttle_ctrl.call("get_shuttle_basis_in_station") as Basis
		var pad_pos := Vector3(0.0, 0.0, 24.0)
		var pad_basis := Basis(Vector3.UP, PI)

		var target_st := pad_pos
		if pos_st.z > 50.0 and Vector2(pos_st.x, pos_st.y).length() > 1.2:
			target_st = Vector3(0.0, 0.0, 56.0)

		var err_body := basis_st.inverse() * (target_st - pos_st)
		var dist := err_body.length()
		var max_approach_speed := 44.0 if pos_st.z > 55.0 else (20.0 if dist > 10.0 else 10.0)
		var desired_vel_body := err_body * (1.6 if dist < 10.0 else 1.1)
		if desired_vel_body.length() > max_approach_speed:
			desired_vel_body = desired_vel_body.normalized() * max_approach_speed

		var lin_cmd := Vector3(
			clampf(desired_vel_body.x / 35.0, -1.0, 1.0),
			clampf(desired_vel_body.y / 35.0, -1.0, 1.0),
			clampf(desired_vel_body.z / (120.0 if desired_vel_body.z < 0.0 else 45.0), -1.0, 1.0)
		)

		var q_err := (basis_st.inverse() * pad_basis).orthonormalized().get_rotation_quaternion().normalized()
		if q_err.w < 0.0:
			q_err = -q_err
		var angle_rad := 2.0 * acos(clampf(q_err.w, -1.0, 1.0))
		var ang_cmd := Vector3.ZERO
		if angle_rad > 1e-4:
			var axis := Vector3(q_err.x, q_err.y, q_err.z).normalized() * angle_rad
			ang_cmd = Vector3(
				clampf(axis.x * 2.5, -1.0, 1.0),
				clampf(axis.y * 2.5, -1.0, 1.0),
				clampf(axis.z * 2.5, -1.0, 1.0)
			)

		_shuttle_ctrl.call("set_test_flight_input", lin_cmd, ang_cmd)

		var alignment: RefCounted = _shuttle_ctrl.get("last_alignment") as RefCounted
		if alignment != null and bool(alignment.get("can_dock")):
			_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, Vector3.ZERO)
			var docked_started := bool(_shuttle_ctrl.call("request_dock"))
			_assert_true(docked_started, "request_dock() failed even when alignment.can_dock == true")
			_saw_docking_capture = String(_shuttle_ctrl.call("get_docking_state_name")) == "DOCKING_CAPTURE"
			_assert_true(_saw_docking_capture, "Expected DOCKING_CAPTURE state after request_dock()")
			_dock_return_subphase = 1
			_phase_ticks = 0
		elif _phase_ticks > 1000:
			_fail("Shuttle failed to align for docking (pos=%s, align=%s)" % [
				str(pos_st),
				String(alignment.get("status_text")) if alignment != null else "null"
			])
		return

	# Subphase 1: DOCKING_CAPTURE -> DOCKED
	if dock_state == "DOCKING_CAPTURE":
		_saw_docking_capture = true
		return
	if dock_state == "DOCKED":
		_assert_true(_saw_docking_capture, "Never observed intermediate DOCKING_CAPTURE state")
		_assert_true(_shuttle_grid.get_parent() == _station_grid, "ShuttleGrid must re-parent under StationGrid on dock")
		var err_mps := float(_shuttle_ctrl.call("get_last_handoff_velocity_error_mps"))
		_assert_true(err_mps <= 1e-3, "Re-dock momentum handoff error %.6f > 1e-3 m/s" % err_mps)
		var lockout: RefCounted = _shuttle_ctrl.call("get_combat_lockout") as RefCounted
		_assert_true(bool(lockout.call("is_locked_out")), "CombatLockout DOCKED_SAFE_ZONE must re-engage after dock")

		# Post-re-dock SpokeTram integrity regression check.
		var tram_node := _spoke_tram as Node3D
		_assert_true(
			tram_node.position.distance_to(Vector3(0.0, -2.0, 0.0)) <= 1e-4,
			"Post-dock SpokeTram position corrupted: %s" % str(tram_node.position)
		)
		_assert_true(
			tram_node.basis.is_equal_approx(Basis.IDENTITY),
			"Post-dock SpokeTram basis corrupted: %s" % str(tram_node.basis)
		)
		_assert_true(bool(_spoke_tram.get("sync_to_physics")), "Post-dock SpokeTram sync_to_physics must be true")
		_assert_true(bool(_spoke_tram.call("are_doors_open")), "Post-dock SpokeTram doors must be open")

		print("[PASS] Phase 7: Re-docked under FA ON + RC ON & SpokeTram integrity verified (handoff_err=%.6f m/s)" % err_mps)

		var exiting := bool(_player.call("exit_pilot_seat"))
		_assert_true(exiting, "exit_pilot_seat() failed")
		_saw_exiting_seat = String(_player.call("get_seat_state_name")) == "EXITING_SEAT"
		_assert_true(_saw_exiting_seat, "Expected EXITING_SEAT state on exit_pilot_seat()")
		_phase = 7
		_phase_ticks = 0
		return

	if _phase_ticks > 80:
		_fail("Docking capture did not reach DOCKED in time (state=%s)" % dock_state)


func _step_check_stand_up_and_ring_regression() -> void:
	var seat_state := String(_player.call("get_seat_state_name"))
	if seat_state == "EXITING_SEAT":
		_saw_exiting_seat = true
		return

	if seat_state == "STANDING" and not _standup_teleported_to_ring:
		_assert_true(_saw_exiting_seat, "Never observed intermediate EXITING_SEAT state")
		_standup_teleported_to_ring = true
		_player.call("teleport_for_test_in_grid", "StationGrid", Vector3(0.0, -499.0, 5.5), Vector3.ZERO, true)
		_phase_ticks = 0
		return

	if seat_state == "STANDING" and _standup_teleported_to_ring and _phase_ticks >= 25:
		var grid_id := String(_player.call("get_active_grid_id"))
		var mode_name := String(_player.call("get_locomotion_mode_name"))
		var grav_g := (_player.call("get_gravity_g") as Vector3).length()
		_assert_true(grid_id == "StationGrid", "Expected StationGrid at Ring Concourse, got %s" % grid_id)
		_assert_true(_player.is_on_floor(), "Expected player standing on Ring Concourse floor")
		_assert_true(mode_name == "WALK", "Expected WALK mode on Ring Concourse, got %s" % mode_name)
		_assert_true(grav_g >= 0.95 and grav_g <= 1.05, "Expected ~1.00g on Ring Concourse, got %.4fg" % grav_g)
		print("[PASS] Phase 8: Continuous seat exit & Ring Concourse ~1.0g physics verified (g=%.3fg)" % grav_g)
		_start_unlatched_tram_down_phase()
		return

	if _phase_ticks > 90:
		_fail("Stand-up / Ring regression check timed out (seat_state=%s)" % seat_state)


func _start_unlatched_tram_down_phase() -> void:
	var loco: RefCounted = _player.get("locomotion") as RefCounted
	if loco != null:
		loco.set("mag_boots_requested", false)
		loco.set("mag_boots_latched", false)
	_player.call("teleport_for_test_in_grid", "StationGrid", Vector3(0.0, -1.0, -5.0), Vector3.ZERO, true)
	var mode_name := String(_player.call("get_locomotion_mode_name"))
	_assert_true(mode_name == "EVA_FLOAT", "Expected EVA_FLOAT inside Hub tram without mag-boots, got %s" % mode_name)

	var started := bool(_spoke_tram.call("dispatch_toggle"))
	_assert_true(started, "Expected SpokeTram dispatch from AT_HUB")
	_assert_true(String(_spoke_tram.call("get_state_name")) == "MOVING_TO_RING", "Expected MOVING_TO_RING state")

	var tram_y := float(_spoke_tram.call("get_current_y"))
	var local_pos := (_station_grid as Node3D).to_local(_player.global_position)
	_tram_prev_rel_y = local_pos.y - tram_y
	_tram_ceil_ticks = 0
	_tram_max_ceil_jitter = 0.0
	_phase = 8
	_phase_ticks = 0


func _step_check_unlatched_tram_down() -> void:
	var local_pos := (_station_grid as Node3D).to_local(_player.global_position)
	var tram_y := float(_spoke_tram.call("get_current_y"))
	var rel_y := local_pos.y - tram_y

	_assert_true(local_pos.x >= -2.02 and local_pos.x <= 2.02, "Downward tram EVA escaped X bounds: x=%.4f" % local_pos.x)
	_assert_true(local_pos.z >= -7.52 and local_pos.z <= -2.46, "Downward tram EVA escaped Z bounds: z=%.4f" % local_pos.z)
	_assert_true(rel_y >= 0.80 and rel_y <= 2.85, "Downward tram EVA escaped Y bounds: rel_y=%.4f" % rel_y)

	if rel_y >= 2.70:
		_tram_ceil_ticks += 1
		if _tram_ceil_ticks > 2:
			_tram_max_ceil_jitter = maxf(_tram_max_ceil_jitter, absf(rel_y - _tram_prev_rel_y))
	_tram_prev_rel_y = rel_y

	if _phase_ticks >= 120:
		_assert_true(_tram_max_ceil_jitter <= 0.02, "Excessive downward tram ceiling jitter: %.5f m" % _tram_max_ceil_jitter)
		print("[PASS] Phase 9: Unlatched downward tram transit contained (x=%.2f z=%.2f rel_y=%.2f jitter=%.5f)" % [
			local_pos.x, local_pos.z, rel_y, _tram_max_ceil_jitter
		])
		_start_unlatched_tram_up_phase()


func _start_unlatched_tram_up_phase() -> void:
	var kin: RefCounted = _spoke_tram.get("kinematics") as RefCounted
	if kin != null:
		kin.set("current_y", -500.0)
		kin.set("current_speed_mps", 0.0)
		kin.set("state", TramKinematicsScript.TramState.AT_RING)
	_spoke_tram.call("set_grid_isolated", false)

	var loco: RefCounted = _player.get("locomotion") as RefCounted
	if loco != null:
		loco.set("mag_boots_requested", false)
		loco.set("mag_boots_latched", false)
	_player.call("teleport_for_test_in_grid", "StationGrid", Vector3(0.0, -499.0, -5.0), Vector3.ZERO, true)

	var started := bool(_spoke_tram.call("dispatch_toggle"))
	_assert_true(started, "Expected SpokeTram dispatch from AT_RING")
	_assert_true(String(_spoke_tram.call("get_state_name")) == "MOVING_TO_HUB", "Expected MOVING_TO_HUB state")

	_phase = 9
	_phase_ticks = 0


func _step_check_unlatched_tram_up() -> void:
	var local_pos := (_station_grid as Node3D).to_local(_player.global_position)
	var tram_y := float(_spoke_tram.call("get_current_y"))
	var tram_vel := _spoke_tram.call("get_signed_velocity") as Vector3
	var physics_floor_y := tram_y - tram_vel.y * _last_delta
	var rel_y_floor := local_pos.y - physics_floor_y
	var rel_y_ceil := local_pos.y - tram_y

	_assert_true(local_pos.x >= -2.02 and local_pos.x <= 2.02, "Upward tram clipped X bounds: x=%.4f" % local_pos.x)
	_assert_true(local_pos.z >= -7.52 and local_pos.z <= -2.46, "Upward tram clipped Z bounds: z=%.4f" % local_pos.z)
	_assert_true(rel_y_floor >= 0.80 and rel_y_ceil <= 2.85 and rel_y_ceil >= 0.35, "Upward tram clipped Y bounds: rel_y_floor=%.4f rel_y_ceil=%.4f" % [rel_y_floor, rel_y_ceil])

	if _phase_ticks >= 120:
		print("[PASS] Phase 10: Unlatched upward tram transit contained (x=%.2f z=%.2f rel_y_floor=%.2f y=%.2f)" % [
			local_pos.x, local_pos.z, rel_y_floor, tram_y
		])
		_player.call("teleport_for_test_in_grid", "StationGrid", Vector3(0.0, 0.0, 52.0), Vector3.ZERO, true)
		_phase = 10
		_phase_ticks = 0


func _step_check_open_space_system_frame() -> void:
	if _phase_ticks < 10:
		return
	var grid_id := String(_player.call("get_active_grid_id"))
	var grav_g := (_player.call("get_gravity_g") as Vector3).length()
	_assert_true(grid_id == "SystemFrame", "Expected open-space EVA transition to SystemFrame, got %s" % grid_id)
	_assert_true(grav_g <= 1e-5, "Expected 0.00g in SystemFrame open-space EVA, got %.6fg" % grav_g)
	print("[PASS] Phase 11: Open-space EVA SystemFrame 0.00g transition verified (grid=%s g=%.6fg)" % [grid_id, grav_g])
	_phase = 11


func _verify_no_tram_corner_overlaps() -> void:
	var tram_mesh_names := [
		"FloorMesh",
		"CeilingMesh",
		"WestWallLowerMesh",
		"WestWallUpperMesh",
		"EastWallLowerMesh",
		"EastWallUpperMesh",
		"NorthWallLowerMesh",
		"NorthWallUpperMesh",
		"DoorJambWestMesh",
		"DoorJambEastMesh",
		"DoorLintelMesh",
	]
	var tram_meshes: Array[MeshInstance3D] = []
	for m_name in tram_mesh_names:
		var mi := _spoke_tram.get_node_or_null(m_name) as MeshInstance3D
		_assert_true(mi != null and mi.mesh != null, "Missing SpokeTram mesh for overlap check: %s" % m_name)
		if mi != null and mi.mesh != null:
			tram_meshes.append(mi)
	_assert_no_positive_aabb_overlaps("SpokeTram", tram_meshes)

	var station_mesh_paths := [
		"StationGeometry/RadialSpokeShaft/ShaftWallWest/Mesh",
		"StationGeometry/RadialSpokeShaft/ShaftWallEast/Mesh",
		"StationGeometry/RadialSpokeShaft/ShaftWallNorth/Mesh",
		"StationGeometry/RadialSpokeShaft/ShaftTopCap/Mesh",
		"StationGeometry/RadialSpokeShaft/ShaftPitCap/Mesh",
		"StationGeometry/RadialSpokeShaft/HubDoorSill/Mesh",
		"StationGeometry/RadialSpokeShaft/RingDoorSill/Mesh",
		"StationGeometry/CentralZeroGHub/AftWallWest/Mesh",
		"StationGeometry/CentralZeroGHub/AftWallEast/Mesh",
		"StationGeometry/CentralZeroGHub/AftWallLower/Mesh",
		"StationGeometry/CentralZeroGHub/AftWallUpper/Mesh",
		"StationGeometry/StationExteriorShell/HubShellAftWest",
		"StationGeometry/StationExteriorShell/HubShellAftEast",
		"StationGeometry/StationExteriorShell/HubShellAftUpper",
		"StationGeometry/StationExteriorShell/HubShellPort",
		"StationGeometry/StationExteriorShell/HubShellStbd",
	]
	var station_meshes: Array[MeshInstance3D] = []
	for rel_path in station_mesh_paths:
		var mi := _station_grid.get_node_or_null(rel_path) as MeshInstance3D
		_assert_true(mi != null and mi.mesh != null, "Missing StationGrid mesh for overlap check: %s" % rel_path)
		if mi != null and mi.mesh != null:
			station_meshes.append(mi)
	var spoke_node := _station_grid.get_node_or_null("StationGeometry/RadialSpokeShaft")
	if spoke_node != null:
		for child in spoke_node.get_children():
			if child is MeshInstance3D and child.name.begins_with("Rib_") and (child as MeshInstance3D).mesh != null:
				station_meshes.append(child as MeshInstance3D)
	_assert_no_positive_aabb_overlaps("StationShaftAndHub", station_meshes)


func _assert_no_positive_aabb_overlaps(group_label: String, meshes: Array[MeshInstance3D]) -> void:
	var aabbs: Array[AABB] = []
	var labels: Array[String] = []
	for mi in meshes:
		aabbs.append(mi.global_transform * mi.mesh.get_aabb())
		labels.append("%s/%s" % [mi.get_parent().name, mi.name] if mi.name == "Mesh" else mi.name)

	for i in range(aabbs.size()):
		for j in range(i + 1, aabbs.size()):
			var inter := aabbs[i].intersection(aabbs[j])
			if inter.size.x > 1e-4 and inter.size.y > 1e-4 and inter.size.z > 1e-4:
				_fail("%s corner AABB overlap between %s and %s: size=%s" % [
					group_label, labels[i], labels[j], str(inter.size)
				])


func _collect_mesh_instances(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_mesh_instances(child, out)


func _count_csg_nodes(node: Node) -> int:
	var count := 1 if node is CSGShape3D else 0
	for child in node.get_children():
		count += _count_csg_nodes(child)
	return count


func _assert_true(condition: bool, message: String) -> void:
	if not condition:
		_fail(message)


func _fail(message: String) -> void:
	_failures.append(message)


func _finish_and_quit(code: int) -> void:
	if _quitting:
		return
	_quitting = true
	if _error_logger != null and not _error_logger.errors.is_empty():
		for err in _error_logger.errors:
			_failures.append("Engine/Script error: %s" % err)
		code = 1

	if not _failures.is_empty():
		for msg in _failures:
			printerr("[FAIL] %s" % msg)
		code = 1
	else:
		print("[PASS] Stage 2 scene verification passed with 0 errors.")

	if _scene != null and is_instance_valid(_scene):
		_scene.free()
		_scene = null
	if _error_logger != null:
		OS.remove_logger(_error_logger)
		_error_logger = null
	quit(code)
