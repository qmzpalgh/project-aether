extends SceneTree
## Stage 5 (galaxy), Stage 6 (careers), and Stage 7 (BGS, fleet, crew, polish) run last, on top of the full earlier regression:
## Headless Stage 4b scene verification: orbit -> glide -> touchdown -> walk -> SRV -> launch on the landable moon,
## on top of the Stage 4a regression: 64-bit star system, floating-origin rebasing, and a full Supercruise
## round trip (station -> gas giant -> moon -> station), on top of the Stage 3 regression: power pips, Silent Running / auto-vent thermal loop,
## module faults + hazard shocks, mid-flight seat exit under FA OFF / FA ON, Arc Welder repair, and HUD,
## followed by the full Stage 2 flight / vanity / re-dock / tram regression on the Stage 4a scene.
##
## Usage:
##   godot --headless --path . -s res://tests/verify_scene.gd
##   godot --headless --path . -s res://tests/verify_scene.gd -- --only=stage5   (development shortcut)

const MAIN_SCENE_PATH := "res://scenes/stage7_polish.tscn"
const LEGACY_SCENE_PATHS := [
	"res://scenes/stage1_station.tscn",
	"res://scenes/stage2_flight.tscn",
	"res://scenes/stage3_systems.tscn",
	"res://scenes/stage4a_system.tscn",
	"res://scenes/stage4b_surface.tscn",
	"res://scenes/stage5_galaxy.tscn",
	"res://scenes/stage6_careers.tscn",
]
const MODULE_NODE_PATHS := {
	"reactor_core": "ShuttleHull/Room_EngineeringBay/ReactorCore",
	"radiator_port": "ShuttleHull/Room_EngineeringBay/RadiatorManifoldPort",
	"radiator_stbd": "ShuttleHull/Room_EngineeringBay/RadiatorManifoldStbd",
	"power_conduit": "ShuttleHull/Room_EngineeringBay/PowerConduit",
}
const LAYER_SHIP_MODULE := 128
const WALK_STEP_M := 0.12
const ShipModuleNodeScript := preload("res://src/entities/ship_module_node.gd")
const FAULT_COLOR := Color(0.85, 0.12, 0.08)
const REPAIR_COLOR := Color(0.95, 0.8, 0.1)
const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")
const PlayerLocomotionModelScript := preload("res://src/core/physics/player_locomotion_model.gd")
const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const LIGHT_SPEED := StarSystemModelScript.LIGHT_SPEED_MPS
const PHASE_DEPART := 20
const PHASE_CHARGE := 21
const PHASE_TO_GIANT := 22
const PHASE_TO_MOON := 23
const PHASE_ORBIT_WALK := 24
const PHASE_LEAVE_MOON := 25
const PHASE_TO_STATION := 26
const PHASE_APPROACH := 27
const PHASE_EVA_REBASE := 28
const PHASE_DESCEND := 30
const PHASE_GLIDE := 31
const PHASE_LAND := 32
const PHASE_TOUCHDOWN := 33
const PHASE_WALK_OUT := 34
const PHASE_SRV_BOARD := 35
const PHASE_SRV_DRIVE := 36
const PHASE_SRV_REBASE := 37
const PHASE_SRV_RETURN := 38
const PHASE_REBOARD := 39
const PHASE_LAUNCH := 40
const PHASE_DONE := 17
const PHASE_STAGE_CHECKS := 50
const STAGE_CHECKS := [
	["stage5", "res://tests/scene_checks/stage5_check.gd"],
	["stage6", "res://tests/scene_checks/stage6_check.gd"],
	["stage7", "res://tests/scene_checks/stage7_check.gd"],
]
const MAX_TICKS := 40000
const SIM_STEPS_PER_TICK := 8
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
	# Stage 3 actions
	"pip_sys",
	"pip_eng",
	"pip_wep",
	"pip_reset",
	"toggle_silent_running",
	"toggle_arc_welder",
	"fire_tool",
	"debug_damage_module",
	# Stage 4a actions
	"toggle_supercruise",
	"cycle_nav_target",
	"cruise_throttle_up",
	"cruise_throttle_down",
	# Stage 4b actions
	"toggle_landing_gear",
	"srv_deploy_recover",
	"toggle_gunner_monitor",
	# Stage 5 actions
	"toggle_galaxy_map",
	"galaxy_map_plot",
	"hyperspace_jump",
	# Stage 6 actions
	"fire_group_next",
	"limpet_prospector",
	"limpet_collector",
	"limpet_hatch_breaker",
	"detonate_charge",
	"toggle_fss",
	"launch_probe",
	"cycle_subsystem",
	"services_confirm",
	# Stage 7 actions
	"toggle_debug_hud",
	"quick_save",
	"quick_load",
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

var _subphase: int = 0
var _hold_ref_vel: Vector3 = Vector3.ZERO
var _hold_ref_basis: Basis = Basis.IDENTITY
var _max_hold_dv: float = 0.0
var _max_hold_att_deg: float = 0.0
var _max_interior_g: float = 0.0
var _healthy_material: Material = null
var _weld_start_battery: float = 0.0
var _shock_start_z: float = 0.0
var _saw_repairing: bool = false
var _pressed_actions: Dictionary = {}
var _max_cruise_c: float = 0.0
var _saw_well_braking: bool = false
var _orbit_ref_local: Vector3 = Vector3.ZERO
var _max_orbit_drift: float = 0.0
var _rebases_before: int = 0
var _site_d: Vector3dScript = null
var _max_blend: float = 0.0
var _saw_orbital_cruise: bool = false
var _max_interior_accel: float = 0.0
var _drive_start_d: Vector3dScript = null
var _prev_rel: Vector3dScript = null
var _walk_mode_grids: Dictionary = {}
var _hold_action: String = ""
var _stage_checks_started: bool = false
var _stage_checks_done: bool = false
var _only: String = ""


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			_only = arg.trim_prefix("--only=")
	_error_logger = _ErrorCaptureLogger.new()
	OS.add_logger(_error_logger)

	_verify_project_settings()
	_verify_input_actions()
	if not _failures.is_empty():
		_finish_and_quit(1)
		return

	for legacy_path in LEGACY_SCENE_PATHS:
		var legacy := ResourceLoader.load(legacy_path) as PackedScene
		_assert_true(legacy != null and legacy.can_instantiate(), "Legacy scene failed to load: %s" % legacy_path)
		if legacy != null:
			var legacy_inst := legacy.instantiate()
			_assert_true(legacy_inst != null, "Legacy scene failed to instantiate: %s" % legacy_path)
			if legacy_inst != null:
				legacy_inst.free()

	var packed := ResourceLoader.load(MAIN_SCENE_PATH) as PackedScene
	if packed == null:
		_fail("Failed to load PackedScene: %s" % MAIN_SCENE_PATH)
		_finish_and_quit(1)
		return

	_scene = packed.instantiate()
	if _scene == null:
		_fail("Failed to instantiate %s" % MAIN_SCENE_PATH)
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
	_release_pressed_actions()

	if (_error_logger != null and not _error_logger.errors.is_empty()) or not _failures.is_empty():
		_finish_and_quit(1)
		return true

	if not _post_ready_checked:
		_post_ready_checked = true
		_verify_post_ready_geometry()
		if not _failures.is_empty():
			_finish_and_quit(1)
			return true

	if _total_ticks > MAX_TICKS:
		_fail("Timed out waiting for verification phases (phase=%d)" % _phase)
		_finish_and_quit(1)
		return true

	if not _only.is_empty() and _phase == 0 and _phase_ticks >= 10:
		_goto_phase(PHASE_STAGE_CHECKS)

	match _phase:
		0:
			# Cockpit spawn, module wiring, MFDs, pips, consoles -> enter seat.
			if _phase_ticks >= 10:
				_check_cockpit_spawn_and_systems()
		1:
			# Continuous ENTERING_SEAT -> SEATED transition, MFDs, live heat HUD -> undock.
			_step_check_seat_entry()
		2:
			# UNDOCKING -> FREE_FLIGHT, hatch close, clamp open, handoff error.
			_step_check_undocking()
		3:
			# Thrust out of the open docking slot past z > 60 m; apparent g & RC zone disengage.
			_step_check_departure_flight()
		4:
			# Silent Running -> thermal warning -> auto-vent -> cooldown; reactor fault feedback.
			_step_check_thermal_and_fault()
		5:
			# Build speed, FA OFF, stand up mid-flight -> coast unattended for 120 frames.
			_step_check_coasting_standup()
		6:
			# Walk cockpit -> Engineering, take a hazard shock from the sparking reactor.
			_step_check_walk_to_engineering()
		7:
			# Weld the reactor back to OPERATIONAL.
			_step_check_weld_repair()
		8:
			# Unattended FA ON braking (interior thrust gravity), vents cool the hull.
			_step_check_fa_on_braking_and_cooldown()
		9:
			# Walk back, re-seat, stick input flies the ship again.
			_step_check_return_to_seat()
		10:
			# FA OFF thrust + roll, release controls, verify Newtonian coasting.
			_step_check_fa_off_coasting()
		11:
			# Vanity presets + drone, CombatLockout, return to FIRST_PERSON.
			_step_check_vanity_camera_and_lockout()
		12:
			# FA ON + RC ON, fly back inside bay, align, request_dock() -> DOCKED.
			_step_check_return_and_dock()
		13:
			# Stand up via EXITING_SEAT -> STANDING, check Ring Concourse ~1.0g.
			_step_check_stand_up_and_ring_regression()
		14:
			# Unlatched SpokeTram downward transit (MOVING_TO_RING, EVA_FLOAT).
			_step_check_unlatched_tram_down()
		15:
			# Unlatched SpokeTram upward transit (MOVING_TO_HUB from Ring).
			_step_check_unlatched_tram_up()
		16:
			# Open-space EVA transition StationGrid -> SystemFrame 0.00g.
			_step_check_open_space_system_frame()
		PHASE_DEPART:
			_step_check_depart_mass_lock()
		PHASE_CHARGE:
			_step_check_charge()
		PHASE_TO_GIANT:
			_step_check_cruise_to_giant()
		PHASE_TO_MOON:
			_step_check_cruise_to_moon()
		PHASE_ORBIT_WALK:
			_step_check_orbit_walk()
		PHASE_LEAVE_MOON:
			_step_check_leave_moon()
		PHASE_TO_STATION:
			_step_check_cruise_to_station()
		PHASE_APPROACH:
			_step_check_station_approach()
		PHASE_DESCEND:
			_step_check_descend()
		PHASE_GLIDE:
			_step_check_glide()
		PHASE_LAND:
			_step_check_land()
		PHASE_TOUCHDOWN:
			_step_check_touchdown()
		PHASE_WALK_OUT:
			_step_check_walk_out()
		PHASE_SRV_BOARD:
			_step_check_srv_board()
		PHASE_SRV_DRIVE:
			_step_check_srv_drive()
		PHASE_SRV_REBASE:
			_step_check_srv_rebase()
		PHASE_SRV_RETURN:
			_step_check_srv_return()
		PHASE_REBOARD:
			_step_check_reboard()
		PHASE_LAUNCH:
			_step_check_launch()
		PHASE_EVA_REBASE:
			_step_check_eva_rebase()
		PHASE_STAGE_CHECKS:
			_step_stage_checks()

	if not _failures.is_empty():
		_finish_and_quit(1)
		return true

	if _phase == PHASE_DONE:
		_finish_and_quit(0 if _failures.is_empty() and _error_logger.errors.is_empty() else 1)
		return true

	return false


func _verify_project_settings() -> void:
	var engine := String(ProjectSettings.get_setting("physics/3d/physics_engine", ""))
	_assert_true(engine == "Jolt Physics", "Expected physics/3d/physics_engine='Jolt Physics', got '%s'" % engine)

	var main_scene := String(ProjectSettings.get_setting("application/run/main_scene", ""))
	_assert_true(
		main_scene == MAIN_SCENE_PATH,
		"Expected application/run/main_scene='%s', got '%s'" % [MAIN_SCENE_PATH, main_scene]
	)

	var layer7 := String(ProjectSettings.get_setting("layer_names/3d_physics/layer_7", ""))
	_assert_true(layer7 == "ShuttleHull", "Expected layer_names/3d_physics/layer_7='ShuttleHull', got '%s'" % layer7)

	var layer8 := String(ProjectSettings.get_setting("layer_names/3d_physics/layer_8", ""))
	_assert_true(layer8 == "ShipModule", "Expected layer_names/3d_physics/layer_8='ShipModule', got '%s'" % layer8)


func _verify_input_actions() -> void:
	_assert_true(REQUIRED_INPUT_ACTIONS.size() == 54, "Expected 54 required input actions")
	for action in REQUIRED_INPUT_ACTIONS:
		_assert_true(InputMap.has_action(action), "Missing InputMap action: %s" % action)


func _verify_post_ready_geometry() -> void:
	_assert_true(_scene.get_node_or_null("SystemFrame") != null, "SystemFrame grid node missing")

	if _shuttle_grid != null:
		var csg_count := _count_csg_nodes(_shuttle_grid)
		_assert_true(csg_count == 0, "ShuttleGrid must contain 0 CSGShape3D nodes, found %d" % csg_count)
		for id in MODULE_NODE_PATHS:
			var module_node := _shuttle_grid.get_node_or_null(MODULE_NODE_PATHS[id])
			_assert_true(module_node is ShipModuleNodeScript, "ShipModuleNode missing: %s" % MODULE_NODE_PATHS[id])
			if module_node is ShipModuleNodeScript:
				_assert_true(String(module_node.call("get_module_id")) == id, "Module id mismatch for %s" % id)
				_assert_true(
					(module_node as CollisionObject3D).collision_layer == (2 | 16 | LAYER_SHIP_MODULE),
					"%s collision layer must be ShuttleStatic|Interactive|ShipModule" % id
				)
				_assert_true(module_node == _shuttle_ctrl.call("get_module_node", id), "ShuttleController not bound to %s" % id)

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


func _check_cockpit_spawn_and_systems() -> void:
	var grid_id := String(_player.call("get_active_grid_id"))
	var mode_name := String(_player.call("get_locomotion_mode_name"))
	_assert_true(grid_id == "ShuttleGrid", "Expected cockpit spawn in ShuttleGrid, got %s" % grid_id)
	_assert_true(mode_name == "MAG_BOOT", "Expected Mag-Boots latched on cockpit deck, got %s" % mode_name)
	_assert_true(bool(_shuttle_ctrl.call("is_docked")), "Shuttle must start DOCKED")
	var spawn_local := (_shuttle_grid as Node3D).to_local(_player.global_position)
	_assert_true(spawn_local.distance_to(Vector3(0.0, -0.6, -6.1)) < 0.1, "Unexpected spawn pose %s" % str(spawn_local))
	var fwd_local := (_shuttle_grid as Node3D).global_basis.inverse() * (-_player.global_basis.z)
	_assert_true(fwd_local.dot(Vector3.FORWARD) > 0.99, "Player must spawn facing the pilot seat")

	var heat_text := String(_debug_hud.call("get_heat_text"))
	_assert_true(_is_live_heat(heat_text), "Expected live numeric Ship Heat %%, got '%s'" % heat_text)

	var power_text := _mfd_text("CockpitPowerMfdLabel")
	var thermal_text := _mfd_text("CockpitThermalMfdLabel")
	_assert_true(power_text.contains("SYS ███░ ENG ███░ WEP ██░░"), "Power MFD missing default pips: %s" % power_text)
	_assert_true(thermal_text.contains("HEAT") and thermal_text.contains("Reactor Core"), "Thermal MFD incomplete: %s" % thermal_text)
	var panel := _shuttle_grid.get_node_or_null("ShuttleHull/Room_EngineeringBay/EngineeringStatusPanel") as Label3D
	_assert_true(panel != null and panel.text.contains("Reactor Core: OPERATIONAL 100%"), "EngineeringStatusPanel missing module status")

	# Check layout at its tallest / widest: critical heat while Silent Running.
	var systems: RefCounted = _shuttle_ctrl.call("get_ship_systems") as RefCounted
	var saved_heat := _heat()
	systems.get("thermal").call("set_heat_percent", 160.0)
	systems.call("set_silent_running", true)
	_shuttle_ctrl.call("_refresh_telemetry_and_hud")
	_verify_stage3_display_layout(panel)
	systems.call("set_silent_running", false)
	systems.get("thermal").call("set_heat_percent", saved_heat)
	_shuttle_ctrl.call("_refresh_telemetry_and_hud")

	# Pip routing: cap enforcement, conserved total, thrust multiplier, and MFD refresh.
	_assert_true(bool(_shuttle_ctrl.call("add_pip", 1)), "First add_pip(ENG) must succeed")
	_assert_true(not bool(_shuttle_ctrl.call("add_pip", 1)), "Second add_pip(ENG) must hit the 4-pip cap")
	_assert_true(_shuttle_ctrl.call("get_pips") == [2, 4, 2], "Expected pips [2,4,2], got %s" % str(_shuttle_ctrl.call("get_pips")))
	_assert_true(absf(_thrust_multiplier() - 1.1) < 1e-6, "Expected thrust multiplier 1.1, got %.4f" % _thrust_multiplier())
	_assert_true(_mfd_text("CockpitPowerMfdLabel").contains("ENG ████"), "Power MFD must reflect ENG 4 pips")
	_shuttle_ctrl.call("reset_pips")
	_assert_true(_shuttle_ctrl.call("get_pips") == [3, 3, 2], "reset_pips() must restore [3,3,2]")

	# Silent Running wall console is reachable and wired while standing.
	var silent_console := _shuttle_grid.get_node_or_null("ShuttleHull/Room_Cockpit/SilentRunningConsole")
	_assert_true(silent_console != null, "SilentRunningConsole missing")
	if silent_console != null:
		_assert_true((silent_console as Node3D).global_position.distance_to(_player.global_position) < 3.0, "SilentRunningConsole out of reach")
		silent_console.call("trigger", _player)
		_assert_true(bool(_shuttle_ctrl.call("is_silent_running")), "SilentRunningConsole must engage Silent Running")
		_assert_true(String(silent_console.call("get_prompt")).contains("ON"), "Silent console prompt must read ON")
		_assert_true(_mfd_text("CockpitThermalMfdLabel").contains("CLOSED (SILENT)"), "Thermal MFD must show closed vents")
		silent_console.call("trigger", _player)
		_assert_true(not bool(_shuttle_ctrl.call("is_silent_running")), "SilentRunningConsole must toggle back off")

	print("[PASS] Phase 1: Cockpit spawn, 4 ship modules, MFDs, pips & console confirmed (%s)" % heat_text)

	var seat_console := _shuttle_grid.get_node_or_null("ShuttleHull/Room_Cockpit/PilotSeatConsole")
	_assert_true(seat_console != null, "PilotSeatConsole missing")
	if seat_console != null:
		seat_console.call("trigger", _player)
	_saw_entering_seat = String(_player.call("get_seat_state_name")) == "ENTERING_SEAT"
	_assert_true(_saw_entering_seat, "Expected ENTERING_SEAT transition on PilotSeatConsole trigger")
	_goto_phase(1)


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
		_assert_true(_is_live_heat(String(_debug_hud.call("get_heat_text"))), "HUD missing live Ship Heat % while seated")
		_assert_true(String(_debug_hud.call("get_systems_status_text")).begins_with("PWR SYS"), "SystemsStatusLabel missing while seated")
		_assert_true(String(_debug_hud.call("get_tool_status_text")).is_empty(), "Tool status must hide while seated")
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
		_assert_true(_shuttle_grid.get_parent() == _scene, "ShuttleGrid must reparent to the scene root when undocked")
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

		_goto_phase(4)
		return

	if _phase_ticks > 300:
		_fail("Shuttle did not clear station slot past z=62m (pos=%s)" % str(pos_station))


func _step_check_thermal_and_fault() -> void:
	var systems: RefCounted = _shuttle_ctrl.call("get_ship_systems") as RefCounted
	if _subphase == 0:
		# Let FA ON brake the ship to rest so fast-forwarded steps stay put.
		if float(_shuttle_ctrl.call("get_speed_mps")) > 0.05:
			if _phase_ticks > 900:
				_fail("Shuttle did not brake to rest before thermal fast-forward")
			return
		_press("toggle_silent_running")
		_subphase = 1
		_phase_ticks = 0
		return
	if _phase_ticks < 2:
		return

	_assert_true(bool(_shuttle_ctrl.call("is_silent_running")), "[X] must engage Silent Running")
	var sim_t := 0.0
	var prev_heat := _heat()
	var warn_t := -1.0
	while sim_t < 200.0 and bool(_shuttle_ctrl.call("is_silent_running")):
		_shuttle_ctrl.call("step_simulation", 0.1)
		sim_t += 0.1
		var h := _heat()
		_assert_true(h > prev_heat, "Heat must rise monotonically under Silent Running (%.3f -> %.3f)" % [prev_heat, h])
		prev_heat = h
		if warn_t < 0.0 and h >= 100.0:
			warn_t = sim_t
			var warn_label := _debug_hud.find_child("ThermalWarningLabel", true, false) as Label
			_assert_true(warn_label != null and warn_label.visible, "ThermalWarningLabel must show at >= 100% heat")
			_assert_true(String(_debug_hud.call("get_thermal_warning_text")).contains("THERMAL WARNING"), "Missing THERMAL WARNING text")
			_assert_true(String(_debug_hud.call("get_thermal_warning_text")).contains("SILENT RUNNING"), "Missing SILENT RUNNING text")
		if not _failures.is_empty():
			return

	_assert_true(warn_t > 0.0, "Silent Running never reached the thermal warning")
	_assert_true(prev_heat >= 150.0 and prev_heat < 151.0, "Auto-vent must trigger at 150%%, got %.2f%%" % prev_heat)
	_assert_true(not bool(_shuttle_ctrl.call("is_silent_running")), "Auto-vent must disengage Silent Running")
	_assert_true(String(_debug_hud.call("get_thermal_warning_text")).contains("AUTO-VENT"), "HUD must announce the auto-vent")
	var snap: RefCounted = _shuttle_ctrl.call("get_systems_snapshot") as RefCounted
	var integrity: Dictionary = snap.get("module_integrity")
	_assert_true(float(integrity["reactor_core"]) < 0.95, "Overheat must damage the reactor (%.3f)" % integrity["reactor_core"])
	_assert_true(float(integrity["radiator_port"]) < 0.98, "Overheat must damage the radiators (%.3f)" % integrity["radiator_port"])
	print("[PASS] Phase 5a: Silent Running warning at t=%.1fs, auto-vent at t=%.1fs, reactor integrity %.2f" % [
		warn_t, sim_t, integrity["reactor_core"]
	])

	for _i in range(600):
		_shuttle_ctrl.call("step_simulation", 0.1)
	_assert_true(_heat() < 60.0, "Reopened vents must cool the hull, got %.1f%%" % _heat())
	_assert_true(String(_debug_hud.call("get_thermal_warning_text")).is_empty(), "Thermal warning must clear after cooldown")

	# Test-only reset of heat-induced wear so the debug fault lands on a known integrity.
	for id in MODULE_NODE_PATHS:
		var module: RefCounted = systems.call("get_module", id) as RefCounted
		module.call("apply_damage", 1.0)
		module.call("apply_repair", 1.0)
	_shuttle_ctrl.call("step_simulation", _last_delta)
	_assert_true(absf(_thrust_multiplier() - 1.0) < 1e-6, "Healthy ship must have thrust multiplier 1.0")

	var reactor := _module_node("reactor_core")
	_healthy_material = _module_material(reactor)
	_assert_true(bool(_shuttle_ctrl.call("debug_damage_module", "reactor_core")), "debug_damage_module() failed")
	_shuttle_ctrl.call("step_simulation", _last_delta)
	_shuttle_ctrl.call("step_simulation", _last_delta)
	_assert_true(_module_state("reactor_core") == "DAMAGED", "Reactor must be DAMAGED, got %s" % _module_state("reactor_core"))
	_assert_true(bool(reactor.call("is_sparking")), "Damaged reactor node must spark")
	_assert_true((reactor.get_node("SparkEmitter") as CPUParticles3D).emitting, "SparkEmitter must emit")
	_assert_true(_module_color(reactor).is_equal_approx(FAULT_COLOR), "Damaged reactor must be red")
	_assert_true(absf(_thrust_multiplier() - 0.6) < 1e-6, "Damaged reactor must cut thrust to 0.6, got %.3f" % _thrust_multiplier())
	var flight_model: RefCounted = _shuttle_ctrl.get("flight_model") as RefCounted
	_assert_true(absf(float(flight_model.get("thrust_multiplier")) - 0.6) < 1e-6, "Flight model must receive the reduced multiplier")
	print("[PASS] Phase 5b: Cooldown, reactor fault (DAMAGED, sparking, thrust x%.2f) verified" % _thrust_multiplier())

	_shuttle_ctrl.call("set_test_flight_input", Vector3(0.1, 0.0, -0.4), Vector3.ZERO)
	_goto_phase(5)


func _step_check_coasting_standup() -> void:
	var flight_model: RefCounted = _shuttle_ctrl.get("flight_model") as RefCounted
	if _subphase == 0:
		if float(_shuttle_ctrl.call("get_speed_mps")) < 18.0:
			if _phase_ticks > 400:
				_fail("Shuttle did not reach drift speed on reduced thrust")
			return
		_shuttle_ctrl.call("toggle_flight_assist")
		_assert_true(not bool(_shuttle_ctrl.call("is_flight_assist_enabled")), "Expected FA OFF before standing up")
		_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, Vector3.ZERO)
		_hold_ref_vel = flight_model.get("linear_velocity_sys")
		_hold_ref_basis = flight_model.get("orientation")
		_assert_true(bool(_player.call("exit_pilot_seat")), "exit_pilot_seat() failed mid-flight")
		_saw_exiting_seat = String(_player.call("get_seat_state_name")) == "EXITING_SEAT"
		_assert_true(_saw_exiting_seat, "Expected EXITING_SEAT mid-flight")
		_assert_true(not bool(_shuttle_ctrl.call("is_flight_assist_enabled")), "Leaving the seat must not change Flight Assist")
		_max_hold_dv = 0.0
		_max_hold_att_deg = 0.0
		_subphase = 1
		_phase_ticks = 0
		return

	var vel := flight_model.get("linear_velocity_sys") as Vector3
	var basis := flight_model.get("orientation") as Basis
	_max_hold_dv = maxf(_max_hold_dv, vel.distance_to(_hold_ref_vel))
	_max_hold_att_deg = maxf(_max_hold_att_deg, rad_to_deg(
		basis.get_rotation_quaternion().angle_to(_hold_ref_basis.get_rotation_quaternion())
	))
	if _phase_ticks < 120:
		return

	_assert_true(String(_player.call("get_seat_state_name")) == "STANDING", "Player must be STANDING mid-flight")
	_assert_true(_max_hold_dv < 0.5, "FA OFF coast |dv| %.3f >= 0.5 m/s" % _max_hold_dv)
	_assert_true(_max_hold_att_deg < 1.0, "FA OFF coast attitude drift %.3f >= 1 deg" % _max_hold_att_deg)
	var grav_g := (_player.call("get_gravity_g") as Vector3).length()
	_assert_true(grav_g < 0.02, "Coasting interior must be ~0g, got %.3fg" % grav_g)
	_assert_true(_is_live_heat(String(_debug_hud.call("get_heat_text"))), "HUD heat must stay live while standing in flight")
	_assert_true(String(_debug_hud.call("get_flight_status_text")).contains("FA OFF"), "HUD must show FA OFF while standing")
	print("[PASS] Phase 6: Stood up at %.1f m/s coasting FA OFF (max dv=%.4f m/s, att=%.4f deg, %.3fg)" % [
		vel.length(), _max_hold_dv, _max_hold_att_deg, grav_g
	])
	_press("toggle_mag_boots")
	_goto_phase(6)


func _step_check_walk_to_engineering() -> void:
	var reactor := _module_node("reactor_core")
	if _subphase == 0:
		if _phase_ticks == 4:
			_assert_true(bool(_player.call("is_mag_boots_latched")), "Mag-Boots must latch on the shuttle deck")
			_player.global_basis = (_shuttle_grid as Node3D).global_basis * Basis(Vector3.UP, PI)
		if _phase_ticks < 4:
			return
		if (_shuttle_grid as Node3D).to_local(_player.global_position).z < 1.9:
			_assert_true(int(reactor.call("get_shock_count")) == 0, "No shock expected outside the hazard zone")
		elif int(reactor.call("get_shock_count")) >= 1:
			_subphase = 1
		if _subphase == 0:
			if _drive_player_to_z(2.35):
				_subphase = 1
				_phase_ticks = 0
			return

	var player_z := (_shuttle_grid as Node3D).to_local(_player.global_position).z
	if _subphase == 1 and int(reactor.call("get_shock_count")) >= 1:
		_shock_start_z = player_z
		_subphase = 2
		_phase_ticks = 0
		return
	if _subphase == 2:
		if _phase_ticks < 20:
			return
		_assert_true(bool(_player.call("is_mag_boots_latched")), "Shock must not break the Mag-Boot latch")
		_assert_true(player_z < _shock_start_z - 0.25, "Shock must shove the player off the reactor (z %.2f -> %.2f)" % [_shock_start_z, player_z])
		print("[PASS] Phase 7: Walked to Engineering mid-flight; HazardZone shock shoved player z %.2f -> %.2f" % [_shock_start_z, player_z])
		_press("toggle_arc_welder")
		_goto_phase(7)
		return
	if _phase_ticks > 90:
		_fail("Reactor HazardZone never shocked the player")


func _step_check_weld_repair() -> void:
	var reactor := _module_node("reactor_core")
	var welder := _player.call("get_arc_welder_tool") as Node
	if _subphase == 0:
		_drive_player_to_z(1.75)
		if _phase_ticks < 40:
			return
		_assert_true(welder != null and bool(welder.call("is_equipped")), "[G] must equip the Arc Welder")
		# The real camera WeldRay must resolve the reactor before the deterministic override is set.
		_assert_true(String(welder.call("get_target_module_id")) == "reactor_core", "WeldRay must target the reactor, got '%s'" % String(welder.call("get_target_module_id")))
		_assert_true(String(_debug_hud.call("get_tool_status_text")).contains("ARC WELDER: READY"), "HUD tool status must read READY")
		welder.call("set_test_target", reactor)
		_weld_start_battery = float(welder.call("get_battery_percent"))
		_saw_repairing = false
		_player.call("set_test_tool_trigger", true)
		_subphase = 1
		_phase_ticks = 0
		return

	if _module_state("reactor_core") == "REPAIRING" and _phase_ticks > 5:
		if not _saw_repairing:
			_saw_repairing = true
			_assert_true(not bool(reactor.call("is_sparking")), "Welding must suppress sparks")
			_assert_true(_module_color(reactor).is_equal_approx(REPAIR_COLOR), "Reactor must be yellow while REPAIRING")
			_assert_true(bool(welder.call("is_firing")), "Welder must be firing")
			_assert_true(String(_debug_hud.call("get_tool_status_text")).contains("WELDING"), "HUD tool status must read WELDING")
		return

	if _module_state("reactor_core") == "OPERATIONAL":
		var sim_s := _phase_ticks * _last_delta
		_player.call("set_test_tool_trigger", false)
		welder.call("set_test_target", null)
		_shuttle_ctrl.call("step_simulation", _last_delta)
		_assert_true(_saw_repairing, "Never observed REPAIRING state")
		_assert_true(not bool(reactor.call("is_sparking")), "Repaired reactor must not spark")
		_assert_true(not (reactor.get_node("SparkEmitter") as CPUParticles3D).emitting, "SparkEmitter must stop")
		_assert_true(_module_material(reactor) == _healthy_material, "Green material must be restored")
		_assert_true(absf(_thrust_multiplier() - 1.0) < 1e-6, "Repaired reactor must restore full thrust")
		var battery := float(welder.call("get_battery_percent"))
		_assert_true(battery < _weld_start_battery - 5.0, "Welding must drain the battery (%.1f -> %.1f)" % [_weld_start_battery, battery])
		print("[PASS] Phase 8: Arc Welder repaired reactor in %.2fs (battery %.0f%% -> %.0f%%)" % [sim_s, _weld_start_battery, battery])
		_press("toggle_arc_welder")
		# Hand the unattended ship back to FA ON; it must brake itself with nobody in the seat.
		_assert_true(bool(_shuttle_ctrl.call("toggle_flight_assist")), "Expected FA ON")
		_max_interior_g = 0.0
		_goto_phase(8)
		return

	if _phase_ticks > 320:
		_fail("Reactor not repaired in ~5 s (state=%s)" % _module_state("reactor_core"))


func _step_check_fa_on_braking_and_cooldown() -> void:
	if _phase_ticks <= 2:
		return
	_max_interior_g = maxf(_max_interior_g, (_player.call("get_gravity_g") as Vector3).length())
	if float(_shuttle_ctrl.call("get_speed_mps")) > 0.05:
		if _phase_ticks > 900:
			_fail("Unattended FA ON did not brake the drift")
		return
	_assert_true(_max_interior_g > 0.3, "Braking must produce interior thrust gravity, got %.3fg" % _max_interior_g)

	# Trap some heat, then confirm open vents shed it.
	_shuttle_ctrl.call("toggle_silent_running")
	for _i in range(300):
		_shuttle_ctrl.call("step_simulation", 0.1)
	_shuttle_ctrl.call("toggle_silent_running")
	var hot := _heat()
	var hud_hot := String(_debug_hud.call("get_heat_text"))
	for _i in range(400):
		_shuttle_ctrl.call("step_simulation", 0.1)
	_assert_true(_heat() < hot - 10.0, "Open vents must cool the ship (%.1f%% -> %.1f%%)" % [hot, _heat()])
	_player.call("_push_hud_snapshot")
	_assert_true(String(_debug_hud.call("get_heat_text")) != hud_hot, "HUD heat must update during cooldown")
	for text in [
		_debug_hud.call("get_grid_text"),
		_debug_hud.call("get_gravity_text"),
		_debug_hud.call("get_velocity_text"),
		_debug_hud.call("get_heat_text"),
	]:
		_assert_true(not String(text).is_empty(), "All four required HUD fields must be non-empty")
	print("[PASS] Phase 9: Unattended FA ON braked to rest (peak %.2fg interior), vents cooled %.1f%% -> %.1f%%" % [
		_max_interior_g, hot, _heat()
	])
	_goto_phase(9)


func _step_check_return_to_seat() -> void:
	if _subphase == 0:
		if _drive_player_to_z(-6.1):
			_subphase = 1
			_phase_ticks = 0
			_player.global_basis = (_shuttle_grid as Node3D).global_basis
			_assert_true(bool(_player.call("enter_pilot_seat")), "enter_pilot_seat() failed on return")
		return
	if String(_player.call("get_seat_state_name")) != "SEATED":
		if _phase_ticks > 60:
			_fail("Return seat entry did not reach SEATED")
		return

	_assert_true(bool(_shuttle_ctrl.call("is_flight_assist_enabled")), "Sitting down must not change Flight Assist")
	_shuttle_ctrl.call("set_player_flight_input", Vector3(0.0, 0.0, -0.2), Vector3.ZERO)
	_shuttle_ctrl.call("step_simulation", _last_delta)
	_assert_true(float(_shuttle_ctrl.call("get_speed_mps")) > 0.1, "Stick input must fly the ship after re-seating")
	_assert_true(int(_module_node("reactor_core").call("get_shock_count")) >= 1, "Shock count must persist")
	print("[PASS] Phase 10: Returned to seat; stick input flies the ship")

	var fa_enabled := bool(_shuttle_ctrl.call("toggle_flight_assist"))
	_assert_true(not fa_enabled, "Expected toggle_flight_assist() to switch to FA OFF")
	_fa_off_burn_done = false
	_shuttle_ctrl.call("set_test_flight_input", Vector3(0.6, 0.0, 1.0), Vector3(0.0, 0.0, 0.55))
	_goto_phase(10)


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

		print("[PASS] Phase 11: FA OFF Newtonian linear + angular coasting verified (v=%.2fm/s, w=%.2frad/s)" % [speed_after, ang_after])

		# Set up target lock before cycling Vanity Camera Suite.
		_assert_true(bool(_shuttle_ctrl.call("try_acquire_target_lock", "DRONE_TARGET")), "Expected target lock before Vanity Camera")
		_vanity_step_index = 0
		_phase = 11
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

	print("[PASS] Phase 12: Vanity Camera Suite (4 presets + drone) & CombatLockout verified")

	var fa_back := bool(_shuttle_ctrl.call("toggle_flight_assist"))
	_assert_true(fa_back, "Expected toggle_flight_assist() to restore FA ON")
	_assert_true(bool(_shuttle_ctrl.call("is_rotational_correction_enabled")), "Expected RC enabled for docking return")
	_dock_return_subphase = 0
	_saw_docking_capture = false
	_goto_phase(PHASE_DEPART)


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

		print("[PASS] Phase 13: Re-docked under FA ON + RC ON & SpokeTram integrity verified (handoff_err=%.6f m/s)" % err_mps)

		var exiting := bool(_player.call("exit_pilot_seat"))
		_assert_true(exiting, "exit_pilot_seat() failed")
		_saw_exiting_seat = String(_player.call("get_seat_state_name")) == "EXITING_SEAT"
		_assert_true(_saw_exiting_seat, "Expected EXITING_SEAT state on exit_pilot_seat()")
		_phase = 13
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
		print("[PASS] Phase 14: Continuous seat exit & Ring Concourse ~1.0g physics verified (g=%.3fg)" % grav_g)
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
	_phase = 14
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
		print("[PASS] Phase 15: Unlatched downward tram transit contained (x=%.2f z=%.2f rel_y=%.2f jitter=%.5f)" % [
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

	_phase = 15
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
		print("[PASS] Phase 16: Unlatched upward tram transit contained (x=%.2f z=%.2f rel_y_floor=%.2f y=%.2f)" % [
			local_pos.x, local_pos.z, rel_y_floor, tram_y
		])
		_player.call("teleport_for_test_in_grid", "StationGrid", Vector3(0.0, 0.0, 52.0), Vector3.ZERO, true)
		_phase = 16
		_phase_ticks = 0


func _step_check_open_space_system_frame() -> void:
	if _phase_ticks < 10:
		return
	var grid_id := String(_player.call("get_active_grid_id"))
	var grav_g := (_player.call("get_gravity_g") as Vector3).length()
	_assert_true(grid_id == "SystemFrame", "Expected open-space EVA transition to SystemFrame, got %s" % grid_id)
	_assert_true(grav_g <= 1e-5, "Expected 0.00g in SystemFrame open-space EVA, got %.6fg" % grav_g)
	print("[PASS] Phase 17: Open-space EVA SystemFrame 0.00g transition verified (grid=%s g=%.6fg)" % [grid_id, grav_g])
	_goto_phase(PHASE_EVA_REBASE)


# --- Stage 4a phases -----------------------------------------------------------------------------


func _sys() -> StarSystemModelScript:
	return _shuttle_ctrl.get("star_system") as StarSystemModelScript


func _cruise() -> RefCounted:
	return _shuttle_ctrl.get("supercruise") as RefCounted


func _ship_pos() -> Vector3dScript:
	return _shuttle_ctrl.call("get_ship_system_position_d") as Vector3dScript


func _is_cruising() -> bool:
	return bool(_shuttle_ctrl.call("is_supercruising"))


## Angular stick command turning the nose toward a SystemFrame direction.
func _steer(dir_sys: Vector3) -> Vector3:
	var orient: Basis = _shuttle_ctrl.get("flight_model").orientation
	var d := orient.inverse() * dir_sys
	if d.z > 0.0:
		return Vector3(clampf(d.y * 4.0, -1.0, 1.0), -1.0 if d.x >= 0.0 else 1.0, 0.0)
	return Vector3(clampf(d.y * 6.0, -1.0, 1.0), clampf(-d.x * 6.0, -1.0, 1.0), 0.0)


func _dir_to(body_id: String) -> Vector3:
	return _sys().get_position(body_id).sub(_ship_pos()).normalized().to_vector3()


## Flies toward (or away from) a body for several sim steps per tick until `done` or the drive drops out.
func _cruise_steps(dir_source: Callable, done: Callable) -> bool:
	for _i in range(SIM_STEPS_PER_TICK):
		if not _is_cruising() or bool(done.call()):
			_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, Vector3.ZERO)
			return true
		_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, _steer(dir_source.call()))
		_shuttle_ctrl.call("step_simulation", _last_delta)
		_max_cruise_c = maxf(_max_cruise_c, float(_cruise().get("speed_mps")) / LIGHT_SPEED)
		_saw_well_braking = _saw_well_braking or bool(_cruise().get("well_braking"))
		var cruise := _cruise()
		_assert_true(
			float(cruise.get("speed_mps")) <= float(cruise.get("cap_mps")) * (1.0 + 1e-9) or not _is_cruising(),
			"Cruise speed exceeds the gravity-well cap"
		)
		_assert_true(
			(_shuttle_grid as Node3D).global_transform == Transform3D.IDENTITY,
			"ShuttleGrid must stay pinned at the World3D origin in Supercruise"
		)
		_assert_true((_player.get_gravity_g() as Vector3).length() < 1e-6, "Supercruise interior must be 0.0g")
		if not _failures.is_empty():
			return true
	return false


func _hatch_console() -> Node:
	return _shuttle_grid.get_node("ShuttleHull/Room_Airlock/AirlockHatchConsole")


func _step_check_depart_mass_lock() -> void:
	if _subphase == 0:
		_assert_true(String(_player.call("get_seat_state_name")) == "SEATED", "Pilot must be seated to engage")
		_press("toggle_supercruise")
		_subphase = 1
		_phase_ticks = 0
		return
	if _subphase == 1:
		if _phase_ticks < 2:
			return
		_assert_true(not bool(_cruise().call("is_hatch_locked")), "Engage must be refused beside the station")
		_assert_true(String(_debug_hud.call("get_supercruise_text")).contains("MASS LOCKED: Ring Station"), "HUD must show the mass lock: %s" % _debug_hud.call("get_supercruise_text"))
		_assert_true(String(_debug_hud.call("get_system_frame_text")).contains("AU"), "HUD must show SystemFrame coordinates")
		_assert_true(_sys().get_position("station").length() > 0.999 * StarSystemModelScript.AU_M, "Station must orbit at 1 AU")
		_rebases_before = int(_shuttle_ctrl.get("instance_frame").rebase_count)
		_subphase = 2
		_phase_ticks = 0
	for _i in range(SIM_STEPS_PER_TICK):
		var away := -_dir_to("station")
		var fwd: Vector3 = -_shuttle_ctrl.get("flight_model").orientation.z
		var thrust := Vector3(0.0, 0.0, -1.0) if fwd.dot(away) > 0.9 else Vector3.ZERO
		_shuttle_ctrl.call("set_test_flight_input", thrust, _steer(away))
		_shuttle_ctrl.call("step_simulation", _last_delta)
	if _sys().get_distance_to("station", _ship_pos()) > 2300.0:
		_assert_true(int(_shuttle_ctrl.get("instance_frame").rebase_count) > _rebases_before, "Origin must rebase past 2000 m")
		_assert_true((_station_grid as Node3D).visible, "StationGrid must still render at 2.3 km")
		_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, Vector3.ZERO)
		print("[PASS] Phase S1: Mass lock refused engage; cleared station with LocalInstanceFrame rebase")
		_press("toggle_supercruise")
		_goto_phase(PHASE_CHARGE)
	elif _phase_ticks > 400:
		_fail("Shuttle did not clear the station mass lock")


func _step_check_charge() -> void:
	if _phase_ticks < 3:
		return
	if _phase_ticks == 3:
		_assert_true(String(_cruise().call("get_state_name")) == "FSD CHARGING", "[B] must start charging: %s" % _cruise().get("last_message"))
		_assert_true(not bool(_hatch_console().get("enabled")), "Hatch console must lock while charging")
	for _i in range(SIM_STEPS_PER_TICK):
		if _is_cruising():
			break
		_shuttle_ctrl.call("step_simulation", _last_delta)
	if _is_cruising():
		_assert_true(float(_shuttle_ctrl.get("max_frame_change_error_m")) < 1e-3, "Engage must be position-continuous")
		_shuttle_ctrl.call("set_nav_target", "gas_giant")
		_shuttle_ctrl.call("set_cruise_throttle", 1.0)
		print("[PASS] Phase S2: FSD charged, hatch locked, entered Supercruise sub-light at %.1f km/s" % (float(_cruise().get("speed_mps")) / 1000.0))
		_goto_phase(PHASE_TO_GIANT)
	elif _phase_ticks > 120:
		_fail("FSD never engaged: %s" % _cruise().get("last_message"))


func _step_check_cruise_to_giant() -> void:
	var arrived := func() -> bool: return _sys().get_distance_to("gas_giant", _ship_pos()) < 2.0e9
	if not _cruise_steps(func() -> Vector3: return _dir_to("gas_giant"), arrived):
		if _phase_ticks == 60:
			_assert_true(bool(_shuttle_ctrl.call("is_station_parked")), "Distant StationGrid must be parked")
			_assert_true(not (_station_grid as Node3D).visible, "Parked StationGrid must be hidden")
			_assert_true((_station_grid as Node3D).position.length() < 3.0e5, "Parked StationGrid must keep small coordinates")
			var vel_text := String(_debug_hud.call("get_velocity_text"))
			_assert_true(vel_text.contains("m/s |") and vel_text.contains("km/s") and vel_text.ends_with("c"), "HUD cruise velocity units: %s" % vel_text)
			_assert_true(String(_debug_hud.call("get_supercruise_text")).contains("Cap"), "HUD must show the gravity-well cap")
			_assert_true(String(_debug_hud.call("get_nav_text")).contains("Boreas"), "HUD must show the nav target")
			var nav := _mfd_text("CockpitNavMfdLabel")
			_assert_true(nav.contains("SUPERCRUISE") and nav.contains("CAP") and nav.contains("SYS") and nav.contains("TGT Boreas"), "Nav MFD incomplete: %s" % nav)
			_assert_true(String(_debug_hud.call("get_grid_text")) == "Grid ID: ShuttleGrid", "Grid ID must stay ShuttleGrid")
			_assert_true(not bool(_shuttle_ctrl.call("toggle_supercruise")), "Drop must be refused at cruise speed")
		elif _phase_ticks > 1500:
			_fail("Never reached the gas giant (%s)" % _debug_hud.call("get_nav_text"))
		return
	_assert_true(_is_cruising(), "Dropped early en route to the gas giant: %s" % _cruise().get("soi_body_id"))
	_assert_true(_max_cruise_c > 100.0, "Expected multi-c cruise, peak %.1f c" % _max_cruise_c)
	_assert_true(_saw_well_braking, "Gravity well must brake the approach")
	_assert_true(String(_cruise().get("soi_body_id")) == "gas_giant", "Must be in the gas giant SOI")
	var view := _scene.get_node("CelestialView")
	var proxy := view.call("get_proxy", "gas_giant") as Node3D
	_assert_true(proxy.get_node_or_null("Ring") != null, "Gas giant must have a ring")
	var cam := _player.get("camera_3d") as Camera3D
	var drawn := proxy.global_basis.get_scale().x / proxy.global_position.distance_to(cam.global_position)
	var real := 5.8e7 / _sys().get_distance_to("gas_giant", _ship_pos())
	_assert_true(absf(drawn - real) < 0.02 * real, "Projected angular size %.5f vs %.5f" % [drawn, real])
	print("[PASS] Phase S3: Crossed to ringed gas giant (peak %.1f c, well braking, station parked)" % _max_cruise_c)
	_shuttle_ctrl.call("set_nav_target", "moon")
	_goto_phase(PHASE_TO_MOON)


func _step_check_cruise_to_moon() -> void:
	if _subphase == 0:
		var near := func() -> bool: return _sys().get_altitude("moon", _ship_pos()) < 2.5e5
		if not _cruise_steps(func() -> Vector3: return _dir_to("moon"), near):
			if _phase_ticks > 600:
				_fail("Never reached the moon (%s)" % _debug_hud.call("get_nav_text"))
			return
		_assert_true(_is_cruising(), "Must still be cruising at 250 km altitude")
		_assert_true(String(_cruise().get("soi_body_id")) == "moon", "Must be SOI-matched to the moon")
		_assert_true(float(_cruise().call("get_soi_match_fraction")) == 1.0, "SOI velocity match must be complete")
		_press("toggle_supercruise")
		_subphase = 1
		_phase_ticks = 0
		return
	if _phase_ticks < 4:
		return
	_assert_true(not _is_cruising(), "[B] must drop out of Supercruise: %s" % _cruise().get("last_message"))
	_assert_true(int(_cruise().get("last_drop_event")) == 3, "Expected a clean manual drop, got %s" % _cruise().get("last_drop_event"))
	_assert_true(float(_shuttle_ctrl.get("max_frame_change_error_m")) < 1e-3, "Drop must be position-continuous")
	_assert_true(float(_shuttle_ctrl.call("get_speed_mps")) < 1e-3, "Must drop at rest in the co-moving orbit")
	var frame: RefCounted = _shuttle_ctrl.get("instance_frame")
	var v_orbit: float = frame.call("get_origin_velocity_d", _sys()).sub(_sys().get_velocity("moon")).length()
	_assert_true(v_orbit > 1500.0 and v_orbit < 2200.0, "Expected a free-fall parking orbit, got %.1f m/s" % v_orbit)
	_assert_true(String(_debug_hud.call("get_velocity_text")).begins_with("Local Velocity: 0.00 m/s ("), "HUD must return to m/s: %s" % _debug_hud.call("get_velocity_text"))
	print("[PASS] Phase S4: Dropped to Normal Space %s above the moon, orbiting at %.0f m/s" % [
		StarSystemModelScript.format_distance(_sys().get_altitude("moon", _ship_pos())), v_orbit
	])
	_goto_phase(PHASE_ORBIT_WALK)


func _step_check_orbit_walk() -> void:
	var grid := _shuttle_grid as Node3D
	match _subphase:
		0:
			# Coast at ~100 m/s so the origin keeps rebasing while the player walks.
			_shuttle_ctrl.call("set_test_flight_input", Vector3(0.0, 0.0, -1.0), _steer(-_dir_to("moon")))
			if float(_shuttle_ctrl.call("get_speed_mps")) < 100.0:
				if _phase_ticks > 600:
					_fail("Never reached orbital coast speed")
				return
			_shuttle_ctrl.call("toggle_flight_assist")
			_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, Vector3.ZERO)
			_assert_true(bool(_player.call("exit_pilot_seat")), "exit_pilot_seat() failed in orbit")
			_rebases_before = int(_shuttle_ctrl.get("instance_frame").rebase_count)
			_subphase = 1
			_phase_ticks = 0
		1:
			if String(_player.call("get_seat_state_name")) != "STANDING":
				return
			_press("toggle_mag_boots")
			_subphase = 2
			_phase_ticks = 0
		2:
			if _phase_ticks < 60:
				return
			_assert_true(bool(_player.call("is_mag_boots_latched")), "Mag-Boots must latch in orbit")
			_assert_true((_player.call("get_gravity_g") as Vector3).length() < 1e-6, "Coasting orbit interior must be 0.0g")
			_assert_true(String(_debug_hud.call("get_system_frame_text")).contains("AU"), "HUD SystemFrame row while standing")
			_orbit_ref_local = grid.to_local(_player.global_position)
			_max_orbit_drift = 0.0
			_subphase = 3
			_phase_ticks = 0
		3:
			for _i in range(SIM_STEPS_PER_TICK):
				_shuttle_ctrl.call("step_simulation", _last_delta)
			_max_orbit_drift = maxf(_max_orbit_drift, grid.to_local(_player.global_position).distance_to(_orbit_ref_local))
			_assert_true(grid.global_transform == Transform3D.IDENTITY, "ShuttleGrid must not move in World3D")
			if _phase_ticks < 240:
				return
			var rebases := int(_shuttle_ctrl.get("instance_frame").rebase_count) - _rebases_before
			_assert_true(rebases >= 1, "Expected origin rebases during the orbital coast")
			_assert_true(_max_orbit_drift < 1e-3, "Standing jitter %.6f m >= 1e-3 m" % _max_orbit_drift)
			_assert_true(float(_shuttle_ctrl.get("max_frame_change_error_m")) < 1e-3, "Rebases must be position-continuous")
			var cam := _player.get("camera_3d") as Camera3D
			var world_sys: Vector3dScript = _shuttle_ctrl.call("world_to_system_d", cam.global_position)
			_assert_true(absf(world_sys.distance_to(_ship_pos()) - cam.global_position.length()) < 1e-3, "world_to_system_d must hold 1 mm at 2.5 AU")
			print("[PASS] Phase S5a: Stood 240 frames in orbit across %d rebases (max drift %.7f m, frame error %.7f m)" % [
				rebases, _max_orbit_drift, float(_shuttle_ctrl.get("max_frame_change_error_m"))
			])
			_subphase = 4
			_phase_ticks = 0
		4:
			if _drive_player_to_z(1.75):
				_assert_true(bool(_player.call("is_mag_boots_latched")), "Mag-Boots must hold while walking in orbit")
				_assert_true(String(_player.call("get_active_grid_id")) == "ShuttleGrid", "Must remain in ShuttleGrid")
				_subphase = 5
		5:
			if _drive_player_to_z(-6.1):
				_assert_true(bool(_player.call("enter_pilot_seat")), "enter_pilot_seat() failed in orbit")
				_subphase = 6
				_phase_ticks = 0
		6:
			if String(_player.call("get_seat_state_name")) != "SEATED":
				if _phase_ticks > 60:
					_fail("Orbit seat entry timed out")
				return
			_shuttle_ctrl.call("toggle_flight_assist")
			print("[PASS] Phase S5b: Walked cockpit -> Engineering -> cockpit in lunar orbit")
			_shuttle_ctrl.call("set_nav_target", "moon")
			_goto_phase(PHASE_DESCEND)


func _step_check_leave_moon() -> void:
	if _subphase == 0:
		for _i in range(SIM_STEPS_PER_TICK):
			_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, _steer(-_dir_to("moon")))
			_shuttle_ctrl.call("step_simulation", _last_delta)
		var fwd: Vector3 = -_shuttle_ctrl.get("flight_model").orientation.z
		if fwd.dot(-_dir_to("moon")) > 0.98 and String(_cruise().call("get_state_name")) == "NORMAL SPACE":
			_press("toggle_supercruise")
			_subphase = 1
			_phase_ticks = 0
		elif _phase_ticks > 200:
			_fail("Could not line up the lunar departure")
		return
	if not _is_cruising():
		if _phase_ticks > 3:
			for _i in range(SIM_STEPS_PER_TICK):
				if not _is_cruising():
					_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, _steer(-_dir_to("moon")))
					_shuttle_ctrl.call("step_simulation", _last_delta)
		if _phase_ticks > 120:
			_fail("Lunar departure never engaged: %s" % _cruise().get("last_message"))
		return
	_shuttle_ctrl.call("set_cruise_throttle", 1.0)
	var clear := func() -> bool: return _sys().get_altitude("moon", _ship_pos()) > 5.0e6
	if _cruise_steps(func() -> Vector3: return -_dir_to("moon"), clear):
		_assert_true(_is_cruising(), "Dropped while leaving the moon")
		_goto_phase(PHASE_TO_STATION)


func _step_check_cruise_to_station() -> void:
	# Press [B] on the first tick inside range, then keep cruising normally until the key is read.
	var in_range := func() -> bool: return not String(_cruise().call("find_drop_assist", _sys())).is_empty()
	if _subphase == 0 and _is_cruising():
		if _cruise_steps(func() -> Vector3: return _dir_to("station"), in_range) and not _pressed_actions.has("toggle_supercruise"):
			_assert_true(String(_shuttle_ctrl.call("get_supercruise_text")).contains("STATION DROP [B]"), "HUD must offer the station drop")
			_press("toggle_supercruise")
		if _phase_ticks == 30:
			_assert_true(is_finite(float(_shuttle_ctrl.call("get_nav_eta_s"))), "ETA must be live in cruise")
			_assert_true(String(_debug_hud.call("get_nav_text")).contains("ETA ") and not String(_debug_hud.call("get_nav_text")).contains("--"), "HUD must show the ETA: %s" % _debug_hud.call("get_nav_text"))
			_assert_true(_mfd_text("CockpitNavMfdLabel").contains("ETA"), "Nav MFD must show the ETA")
		if _phase_ticks > 1500:
			_fail("Never returned to the station (%s)" % _debug_hud.call("get_nav_text"))
		return
	if _subphase == 0:
		# Dropped by key well short of the station: the assisted glide must take over without a jump.
		_assert_true(String(_cruise().call("get_state_name")) == "STATION APPROACH", "Expected the assisted glide, got %s" % _cruise().call("get_state_name"))
		_assert_true(not bool(_hatch_console().get("enabled")), "Hatch must stay locked during the glide")
		_subphase = 1
		_phase_ticks = 0
		return
	if bool(_shuttle_ctrl.call("is_station_glide")):
		_assert_true((_shuttle_grid as Node3D).global_transform == Transform3D.IDENTITY, "Glide must not move ShuttleGrid in World3D")
		_assert_true((_player.call("get_gravity_g") as Vector3).length() < 1e-6, "Glide interior must be 0.0g")
		if _phase_ticks > 300:
			_fail("Station glide never finished")
		return
	var pos: Vector3 = _shuttle_ctrl.get("flight_model").position_d.to_local_vector3(_shuttle_ctrl.get("station_origin_d"))
	_assert_true(pos.distance_to(Vector3(0.0, 0.0, 1000.0)) < 1e-2, "Glide must end 1 km off the slot, got %s" % str(pos))
	_assert_true(float(_shuttle_ctrl.call("get_speed_mps")) < 1e-3, "Glide must end at rest")
	_assert_true((_station_grid as Node3D).visible and not bool(_shuttle_ctrl.call("is_station_parked")), "StationGrid must be restored on arrival")
	_assert_true((_station_grid as Node3D).global_position.distance_to(Vector3(0.0, 0.0, -1000.0)) < 0.1, "Station must be dead ahead, got %s" % str((_station_grid as Node3D).global_position))
	_assert_true(float(_shuttle_ctrl.get("max_frame_change_error_m")) < 1e-3, "Arrival must be position-continuous")
	print("[PASS] Phase S6: Station drop glided to 1 km off the docking slot, facing it")
	_goto_phase(PHASE_APPROACH)


## Flies around the ring in non-rotating station axes to the mouth of the docking slot.
func _step_check_station_approach() -> void:
	for _i in range(SIM_STEPS_PER_TICK):
		var fm: RefCounted = _shuttle_ctrl.get("flight_model")
		var pos: Vector3 = fm.position_d.to_local_vector3(_shuttle_ctrl.get("station_origin_d"))
		var radial := Vector3(pos.x, pos.y, 0.0)
		var out := radial.normalized() if radial.length() > 1.0 else Vector3.RIGHT
		# Latched waypoints: clear the ring, climb above the hub, center on the axis, descend to the slot.
		var waypoints: Array[Vector3] = [
			out * 900.0 + Vector3(0.0, 0.0, pos.z),
			out * 900.0 + Vector3(0.0, 0.0, 300.0),
			Vector3(0.0, 0.0, 300.0),
			Vector3(0.0, 0.0, 80.0),
		]
		var tolerances := [60.0, 40.0, 0.5, 0.5]
		var err := waypoints[_subphase] - pos
		if err.length() < float(tolerances[_subphase]):
			_subphase += 1
			if _subphase == waypoints.size():
				_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, Vector3.ZERO)
				print("[PASS] Phase S7: Flew arrival point -> docking slot mouth")
				_dock_return_subphase = 0
				_saw_docking_capture = false
				_goto_phase(12)
				return
			continue
		var v_body: Vector3 = fm.orientation.inverse() * (err.normalized() * minf(err.length() * 0.8, 110.0))
		var lin := Vector3(v_body.x / 35.0, v_body.y / 35.0, v_body.z / (120.0 if v_body.z < 0.0 else 45.0))
		# Scale uniformly so saturating one axis does not bend the flight path.
		lin /= maxf(1.0, maxf(absf(lin.x), maxf(absf(lin.y), absf(lin.z))))
		_shuttle_ctrl.call("set_test_flight_input", lin, _steer(err.normalized()) if err.length() > 60.0 else Vector3.ZERO)
		_shuttle_ctrl.call("step_simulation", _last_delta)
	if _phase_ticks > 1500:
		_fail("Station approach timed out at %s" % str(_shuttle_ctrl.call("get_shuttle_pos_in_station")))


func _step_check_eva_rebase() -> void:
	var system_grid := _scene.get_node("SystemFrame") as Node3D
	var station := _station_grid as Node3D
	if _subphase == 0:
		_assert_true((_shuttle_ctrl.get("world_offset") as Vector3) == Vector3.ZERO, "World origin must be centered")
		_rebases_before = int(_shuttle_ctrl.get("world_rebase_count"))
		_player.call("teleport_for_test_in_grid", "SystemFrame", Vector3(0.0, 0.0, 2100.0), Vector3(0.0, 0.0, 3.0), true)
		_subphase = 1
		_phase_ticks = 0
		return
	if _subphase == 1:
		if _phase_ticks < 4:
			return
		_assert_true(int(_shuttle_ctrl.get("world_rebase_count")) == _rebases_before + 1, "EVA past 2000 m must re-center World3D exactly once")
		_assert_true(_player.global_position.length() < 5.0, "Player must be near the World3D origin, got %s" % str(_player.global_position))
		# Only the EVA suit's own damping may change the velocity; the re-center itself must not.
		var damped := 3.0 * exp(-PlayerLocomotionModelScript.EVA_DAMPING_RATE * _last_delta * _phase_ticks)
		_assert_true(absf(_player.velocity.z - damped) < 1e-3, "Re-centering must preserve EVA velocity, got %s" % str(_player.velocity))
		var local_z := system_grid.to_local(_player.global_position).z
		_assert_true(absf(local_z - (2100.0 + 3.0 * _last_delta * _phase_ticks)) < 0.11, "SystemFrame position must be continuous, got %.4f" % local_z)
		_assert_true(absf(station.global_position.distance_to(_player.global_position) - local_z) < 1e-2, "StationGrid must shift with the player")
		_player.call("teleport_for_test_in_grid", "SystemFrame", Vector3(0.0, 0.0, 1400.0), Vector3.ZERO, true)
		_subphase = 2
		_phase_ticks = 0
		return
	if _phase_ticks < 4:
		return
	_assert_true((_shuttle_ctrl.get("world_offset") as Vector3) == Vector3.ZERO, "World origin must restore near the station")
	_assert_true(station.global_transform == Transform3D.IDENTITY, "StationGrid must return to identity")
	_assert_true(absf(_player.global_position.z - 1400.0) < 1e-2, "Player position must be continuous, got %s" % str(_player.global_position))
	_assert_true(bool(_spoke_tram.get("sync_to_physics")), "SpokeTram sync must be restored")
	print("[PASS] Phase S8: EVA floating-origin re-centering out and back verified")
	_goto_phase(PHASE_STAGE_CHECKS)


# --- Stage 5+ coroutine checks -------------------------------------------------------------------


func has_failed() -> bool:
	return _quitting or not _failures.is_empty() or (
		_error_logger != null and not _error_logger.errors.is_empty()
	)


func _step_stage_checks() -> void:
	if not _stage_checks_started:
		_stage_checks_started = true
		_run_stage_checks()
	if _stage_checks_done:
		_phase = PHASE_DONE


func _run_stage_checks() -> void:
	for entry in STAGE_CHECKS:
		if not _only.is_empty() and _only != entry[0]:
			continue
		var checker: RefCounted = load(entry[1]).new()
		checker.call("bind", self, _scene)
		await checker.call("run")
		if has_failed():
			return
	_stage_checks_done = true


# --- Stage 4b phases -----------------------------------------------------------------------------


func _srv() -> Node:
	return _scene.get_node("SrvController")


func _moon_rel() -> Vector3dScript:
	return _shuttle_ctrl.call("get_moon_relative_d") as Vector3dScript


func _fm() -> RefCounted:
	return _shuttle_ctrl.get("flight_model") as RefCounted


func _moon_up() -> Vector3:
	return _moon_rel().normalized().to_vector3()


func _surface_phase() -> String:
	return String(_shuttle_ctrl.get("surface").get_phase_name())


func _step_sim(count: int = SIM_STEPS_PER_TICK) -> void:
	for _i in range(count):
		_shuttle_ctrl.call("step_simulation", _last_delta)


func _player_g() -> float:
	return (_player.call("get_gravity_g") as Vector3).length()


## Angular stick command levelling the ship against the local vertical.
func _level_cmd() -> Vector3:
	var fm := _fm()
	var err: Vector3 = fm.orientation.inverse() * (fm.orientation.y as Vector3).cross(_moon_up())
	return Vector3(clampf(err.x * 3.0, -1.0, 1.0), 0.0, clampf(err.z * 3.0, -1.0, 1.0))


func _step_check_descend() -> void:
	if _subphase == 0:
		for _i in range(SIM_STEPS_PER_TICK):
			_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, _steer(_dir_to("moon")))
			_shuttle_ctrl.call("step_simulation", _last_delta)
		var fwd: Vector3 = -_fm().orientation.z
		if fwd.dot(_dir_to("moon")) > 0.99 and String(_cruise().call("get_state_name")) == "NORMAL SPACE":
			_press("toggle_supercruise")
			_subphase = 1
			_phase_ticks = 0
		elif _phase_ticks > 300:
			_fail("Could not line up the descent")
		return
	if _subphase == 1:
		if _phase_ticks > 3:
			_step_sim()
		if _is_cruising():
			_shuttle_ctrl.call("set_cruise_throttle", 1.0)
			_subphase = 2
			_phase_ticks = 0
		elif _phase_ticks > 120:
			_fail("Descent cruise never engaged: %s" % _cruise().get("last_message"))
		return
	if not bool(_shuttle_ctrl.call("is_surface_glide")):
		_assert_true(_is_cruising(), "Descent must stay in Supercruise until the glide")
		# Slow near the boundary so the glide hand-over tick is observable.
		var near := _sys().get_altitude("moon", _ship_pos()) < 60000.0
		for _i in range(1 if near else SIM_STEPS_PER_TICK):
			if not _is_cruising():
				break
			_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, _steer(_dir_to("moon")))
			_shuttle_ctrl.call("step_simulation", _last_delta)
			_saw_orbital_cruise = _saw_orbital_cruise or _surface_phase() == "ORBITAL CRUISE"
		if _phase_ticks > 1500:
			_fail("Never reached the glide boundary")
		return
	_assert_true(_saw_orbital_cruise, "ORBITAL CRUISE phase must precede the glide")
	_assert_true(_surface_phase() == "GLIDE", "Expected GLIDE, got %s" % _surface_phase())
	_assert_true(not bool(_hatch_console().get("enabled")), "Hatch must lock during the glide")
	_assert_true(float(_shuttle_ctrl.get("max_frame_change_error_m")) < 1e-3, "Glide entry must be position-continuous")
	print("[PASS] Phase P1: Orbital cruise -> glide at %s" % StarSystemModelScript.format_distance(_sys().get_altitude("moon", _ship_pos())))
	_prev_rel = _moon_rel()
	_max_blend = 0.0
	_goto_phase(PHASE_GLIDE)


func _step_check_glide() -> void:
	for _i in range(4):
		if not bool(_shuttle_ctrl.call("is_surface_glide")):
			break
		var up := _moon_up()
		var fwd: Vector3 = -_fm().orientation.z
		var horizontal := (fwd - up * fwd.dot(up))
		horizontal = horizontal.normalized() if horizontal.length() > 0.05 else up.cross(Vector3.RIGHT).normalized()
		_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, _steer((horizontal - up * 0.7).normalized()))
		_shuttle_ctrl.call("step_simulation", _last_delta)
		var rel := _moon_rel()
		_assert_true(rel.distance_to(_prev_rel) < 2500.0 * _last_delta * 4.0 + 1.0, "Glide must be continuous")
		_prev_rel = rel
		_max_interior_accel = (_shuttle_ctrl.call("get_interior_apparent_accel_local") as Vector3).length()
		if bool(_shuttle_ctrl.call("is_surface_glide")):
			var blend: float = _shuttle_ctrl.get("surface").get_gravity_blend()
			_assert_true(blend >= _max_blend - 0.02, "Gravity blend must rise through the glide")
			_max_blend = maxf(_max_blend, blend)
			_assert_true(_max_interior_accel < 3.0, "Glide interior must not exceed surface gravity")
	if bool(_shuttle_ctrl.call("is_surface_glide")):
		if _phase_ticks == 20:
			_assert_true(String(_debug_hud.call("get_surface_text")).contains("GLIDE"), "HUD must show the glide: %s" % _debug_hud.call("get_surface_text"))
			_assert_true(String(_debug_hud.call("get_velocity_text")).contains("km/s"), "Glide velocity must show km/s")
		if _phase_ticks > 1500:
			_fail("Glide never finished")
		return
	if _subphase == 0:
		_subphase = 1
		_phase_ticks = 0
		_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, Vector3.ZERO)
		_assert_true(_max_blend > 0.95, "Gravity must blend to full weight, peak %.2f" % _max_blend)
		var speed := float(_shuttle_ctrl.call("get_speed_mps"))
		_assert_true(speed > 50.0 and speed <= 200.0, "Glide must hand over its velocity, got %.1f" % speed)
		_assert_true(float(_shuttle_ctrl.get("max_frame_change_error_m")) < 1e-3, "Glide exit must be position-continuous")
		return
	if _phase_ticks < 30:
		return
	_assert_true(_surface_phase() == "SURFACE FLIGHT", "Expected SURFACE FLIGHT, got %s" % _surface_phase())
	_step_sim(1300)
	_assert_true(float(_shuttle_ctrl.call("get_speed_mps")) < 0.05, "FA ON must hover at 0.3 g, %.3f m/s" % float(_shuttle_ctrl.call("get_speed_mps")))
	var hover_g := (_shuttle_ctrl.call("get_apparent_gravity_g_body") as Vector3).length()
	_assert_true(absf(hover_g - 0.3) < 0.01, "Hover interior must feel 0.3 g, got %.3f" % hover_g)
	_assert_true(_grid_manager.call("get_grid_node", "PlanetGrid") != null, "PlanetGrid must be registered in surface flight")
	var view := _scene.get_node("PlanetTerrainView")
	_assert_true(bool(view.call("is_ready_to_show")), "Terrain must be streaming")
	_assert_true(not (_scene.get_node("CelestialView").call("get_proxy", "moon") as Node3D).visible, "Sphere proxy must hide behind real terrain")
	print("[PASS] Phase P2: Glide handed over to surface flight; hovering at %.3f g" % hover_g)
	_goto_phase(PHASE_LAND)


## Flattest spot within reach of the ship.
func _find_site() -> Vector3dScript:
	var terrain: RefCounted = _shuttle_ctrl.get("terrain")
	var rel := _moon_rel()
	var up := _moon_up()
	var a := up.cross(Vector3.RIGHT).normalized()
	var b := up.cross(a)
	var best: Vector3dScript = null
	var best_score := INF
	for i in range(-8, 9):
		for j in range(-8, 9):
			var p := rel.add(Vector3dScript.from_vector3(a * i * 60.0 + b * j * 60.0))
			var score := 0.0
			for o in [Vector3.ZERO, a * 12.0, a * -12.0, b * 12.0, b * -12.0]:
				var s: RefCounted = terrain.sample(p.add(Vector3dScript.from_vector3(o)))
				score = maxf(score, (s.normal as Vector3).angle_to(s.up))
			if score < best_score:
				best_score = score
				best = p
	return best.normalized().mul_scalar(float(terrain.sample(best).radius_m))


func _step_check_land() -> void:
	if _subphase == 0:
		_site_d = _find_site()
		_press("toggle_landing_gear")
		_subphase = 1
		_phase_ticks = 0
		return
	var landing: RefCounted = _shuttle_ctrl.get("landing")
	for _i in range(SIM_STEPS_PER_TICK):
		if bool(landing.is_grounded()):
			break
		var rel := _moon_rel()
		var up := _moon_up()
		var to_site := _site_d.to_local_vector3(rel)
		var lateral := to_site - up * to_site.dot(up)
		var height := -to_site.dot(up) - 6.5
		var sink := clampf(height * 0.25, 1.0, 30.0) if lateral.length() < maxf(height * 0.5, 4.0) else 0.0
		var v := lateral.normalized() * minf(lateral.length() * 0.25, 30.0) - up * sink
		if height < 8.0:
			v = v.limit_length(1.5)
		var v_body: Vector3 = _fm().orientation.inverse() * v
		_shuttle_ctrl.call("set_test_flight_input", Vector3(v_body.x / 35.0, v_body.y / 35.0, v_body.z / (120.0 if v_body.z < 0.0 else 45.0)), _level_cmd())
		_shuttle_ctrl.call("step_simulation", _last_delta)
	if not bool(landing.is_grounded()):
		if _phase_ticks > 1500:
			_fail("Never touched down: %s" % _shuttle_ctrl.call("get_surface_text"))
		return
	_shuttle_ctrl.call("set_test_flight_input", Vector3.ZERO, Vector3.ZERO)
	_assert_true(bool(landing.is_gear_down()), "[L] must deploy the landing gear")
	_assert_true(float(_shuttle_ctrl.get("last_impact_mps")) < 0.01, "Touchdown must settle, not bounce")
	_goto_phase(PHASE_TOUCHDOWN)


func _step_check_touchdown() -> void:
	if _phase_ticks < 90:
		return
	if _subphase == 0:
		_assert_true(bool(_shuttle_ctrl.call("is_landed")), "Ship must settle to LANDED")
		_assert_true(_surface_phase() == "LANDED", "Phase must be LANDED")
		_assert_true((_shuttle_grid as Node3D).global_transform == Transform3D.IDENTITY, "Landed ShuttleGrid must stay pinned")
		var terrain: RefCounted = _shuttle_ctrl.get("terrain")
		for pad in [Vector3(-2.4, -6.5, -7.5), Vector3(3.4, -6.5, 6.0)]:
			var p := _moon_rel().add(Vector3dScript.from_vector3(_fm().orientation * pad))
			_assert_true(absf(float(terrain.altitude(p))) < 0.6, "Gear pad must rest on terrain, %.2f m" % float(terrain.altitude(p)))
		# Local deviation through the 2.5 AU heliocentric frame.
		var frame_rel := _moon_rel()
		_assert_true(frame_rel.distance_to(_ship_pos().sub(_sys().get_position("moon"))) < 1e-3, "Moon-relative position must agree with SystemFrame to 1 mm")
		_assert_true(absf(_player_g() - 0.3) < 0.01, "Seated pilot must feel 0.3 g, got %.3f" % _player_g())
		_assert_true(String(_debug_hud.call("get_surface_text")).contains("LANDED"), "HUD must show LANDED")
		_assert_true(String(_debug_hud.call("get_gravity_text")).contains("0.30g"), "HUD must show 0.30g: %s" % _debug_hud.call("get_gravity_text"))
		_assert_true(_mfd_text("CockpitSurfaceMfdLabel").contains("LANDED"), "Surface MFD must show LANDED")
		_assert_true(_mfd_text("CockpitSysMfdLabel").contains("G: 0.30g"), "Systems MFD must show surface gravity: %s" % _mfd_text("CockpitSysMfdLabel"))
		_assert_true(bool(_hatch_console().get("enabled")), "Hatch must unlock on the surface")
		_assert_true((_shuttle_grid.get_node("ShuttleHull/BoardingRamp") as Node3D).visible, "Boarding ramp must deploy")
		_assert_true(not bool(_shuttle_ctrl.call("toggle_supercruise")), "Supercruise must be refused on the surface")
		_press("toggle_landing_gear")
		_assert_true(bool(_player.call("exit_pilot_seat")), "exit_pilot_seat() failed on the surface")
		print("[PASS] Phase P3: Landed on the moon; gear on terrain, 0.3 g on ShuttleGrid")
		_subphase = 1
		_phase_ticks = 0
		return
	_assert_true(String(_player.call("get_locomotion_mode_name")) == "WALK", "Interior must be walkable at 0.3 g")
	_assert_true(_player.is_on_floor(), "Player must stand on the deck")
	_assert_true(absf(_player_g() - 0.3) < 0.01, "Standing player must feel 0.3 g, got %.3f" % _player_g())
	_assert_true(bool(_shuttle_ctrl.get("landing").is_gear_down()), "Gear must refuse to retract on the surface")
	_goto_phase(PHASE_WALK_OUT)


func _hold(action: String) -> void:
	if not _hold_action.is_empty():
		Input.action_release(_hold_action)
	_hold_action = action
	if not action.is_empty():
		Input.action_press(action)


func _face_ship_dir(dir: Vector3) -> void:
	_player.global_basis = Basis.looking_at(dir, Vector3.UP)


func _step_check_walk_out() -> void:
	var grid := _shuttle_grid as Node3D
	match _subphase:
		0:
			# Around the reactor through the starboard aisle.
			var z := grid.to_local(_player.global_position).z
			if _phase_ticks > 900:
				_fail("Never reached the airlock, at %s" % str(grid.to_local(_player.global_position)))
			elif _drive_player_to_z(8.75, 1.4 if z > 1.9 and z < 6.0 else 0.0):
				_assert_true(String(_player.call("get_active_grid_id")) == "ShuttleGrid", "Airlock is in ShuttleGrid")
				_hatch_console().call("trigger", _player)
				_face_ship_dir(Vector3.BACK)
				_walk_mode_grids.clear()
				_hold("move_forward")
				_subphase = 1
				_phase_ticks = 0
		1:
			var id := String(_player.call("get_active_grid_id"))
			_walk_mode_grids[id] = true
			_assert_true(absf(_player_g() - 0.3) < 0.015, "Gravity must stay 0.3 g across the hatch, %.3f in %s" % [_player_g(), id])
			var local := grid.to_local(_player.global_position)
			if local.z < 23.0:
				if _phase_ticks > 600:
					_hold("")
					_fail("Never walked down the ramp, at %s" % str(local))
				return
			_hold("")
			_subphase = 2
			_phase_ticks = 0
		2:
			if _phase_ticks < 60:
				return
			_assert_true(_walk_mode_grids.has("ShuttleGrid") and _walk_mode_grids.has("PlanetGrid"), "Must hand off ShuttleGrid -> PlanetGrid: %s" % str(_walk_mode_grids.keys()))
			_assert_true(String(_debug_hud.call("get_grid_text")) == "Grid ID: PlanetGrid", "HUD must show PlanetGrid: %s" % _debug_hud.call("get_grid_text"))
			_assert_true(String(_debug_hud.call("get_gravity_text")).contains("0.30g"), "HUD must show 0.30g outside")
			_assert_true(String(_debug_hud.call("get_heat_text")) == "Ship Heat: N/A", "Ship heat is N/A on foot outside")
			_assert_true(_player.is_on_floor(), "Player must stand on terrain collision")
			_assert_true(String(_player.call("get_locomotion_mode_name")) == "WALK", "Must walk on the moon")
			var feet: Vector3dScript = _shuttle_ctrl.call("world_to_moon_d", _player.global_position - _player.up_direction * 0.875)
			var alt := float(_shuttle_ctrl.get("terrain").altitude(feet))
			_assert_true(absf(alt) < 0.25, "Feet must match the analytic surface, %.3f m" % alt)
			_assert_true(int(_scene.get_node("PlanetGrid/PlanetCollision").call("get_tile_count")) == 9, "3x3 collision tiles expected")
			_assert_true(_terrain_view_settled(), "Finest terrain LOD must stream in around the player")
			_press("eva_up")
			_subphase = 3
			_phase_ticks = 0
			_hold_ref_vel = _player.global_position
			_max_orbit_drift = 0.0
		3:
			_max_orbit_drift = maxf(_max_orbit_drift, (_player.global_position - _hold_ref_vel).dot(_player.up_direction))
			if _phase_ticks < 240:
				return
			_assert_true(_max_orbit_drift > 2.5 and _max_orbit_drift < 4.0, "0.3 g jump apex expected ~3.4 m, got %.2f" % _max_orbit_drift)
			_assert_true(_player.is_on_floor(), "Player must land again")
			print("[PASS] Phase P4: Walked out of the airlock onto PlanetGrid; 0.3 g jump apex %.2f m" % _max_orbit_drift)
			_goto_phase(PHASE_SRV_BOARD)


func _terrain_view_settled() -> bool:
	return int(_scene.get_node("PlanetTerrainView").get("deepest_visible_level")) == 14


func _step_check_srv_board() -> void:
	var srv := _srv()
	match _subphase:
		0:
			_assert_true(String(srv.get("deployment").get_state_name()) == "STOWED", "SRV starts stowed")
			_shuttle_grid.get_node("ShuttleHull/Room_CargoHold/SrvLiftConsole").call("trigger", _player)
			_assert_true(bool(srv.get("deployment").is_lift_moving()), "Console must lower the SRV: %s" % srv.get("deployment").message)
			_subphase = 1
			_phase_ticks = 0
		1:
			if _phase_ticks < 260:
				return
			_assert_true(bool(srv.get("deployment").is_driveable()), "SRV must be on the surface")
			_step_sim(120)
			_assert_true(int(srv.get("model").wheels_grounded) == 4, "SRV must rest on four wheels, %d" % srv.get("model").wheels_grounded)
			var console := srv.get("grid").get_node("SrvBoardPort") as Node3D
			_player.global_position = console.global_position - (srv.get("grid") as Node3D).global_basis.x * 1.2 + _player.up_direction * 0.4
			_subphase = 2
			_phase_ticks = 0
		2:
			if _phase_ticks < 30:
				return
			var console: Node = srv.get("grid").get_node("SrvBoardPort")
			_assert_true(bool(console.get("enabled")), "Side console must offer boarding")
			console.call("trigger", _player)
			_assert_true(String(_player.call("get_seat_state_name")) == "ENTERING_SEAT", "Boarding must interpolate into the seat")
			_subphase = 3
			_phase_ticks = 0
		3:
			if String(_player.call("get_seat_state_name")) != "SEATED":
				if _phase_ticks > 60:
					_fail("SRV seat entry timed out")
				return
			if _phase_ticks < 40:
				return
			_assert_true(String(_debug_hud.call("get_grid_text")) == "Grid ID: SRVGrid", "HUD must show SRVGrid")
			_assert_true(String(_debug_hud.call("get_gravity_text")).contains("0.30g"), "SRV must feel 0.30g: %s" % _debug_hud.call("get_gravity_text"))
			_assert_true(_is_live_heat(String(_debug_hud.call("get_heat_text"))), "SRV datalink heat must be live")
			_assert_true(String(_debug_hud.call("get_srv_text")).contains("DEPLOYED"), "HUD must show SRV state")
			var dash := srv.get("grid").get_node("SrvDashLabel") as Label3D
			_assert_true(dash.text.contains("SPD") and dash.text.contains("JUMP"), "Dashboard incomplete: %s" % dash.text)
			var cam := _player.get("camera_3d") as Camera3D
			_assert_true(cam.current, "Driver must be first-person")
			print("[PASS] Phase P5: SRV lowered to the surface and boarded in first person")
			_drive_start_d = srv.get("model").position_d
			_hold("move_forward")
			_goto_phase(PHASE_SRV_DRIVE)


func _step_check_srv_drive() -> void:
	var srv := _srv()
	var model: RefCounted = srv.get("model")
	var lockout: RefCounted = srv.get("lockout")
	match _subphase:
		0:
			var alt := float(_shuttle_ctrl.get("terrain").altitude(model.position_d))
			_assert_true(alt > 0.05 and alt < 30.0, "SRV must stay on the surface, %.2f m" % alt)
			if model.position_d.distance_to(_drive_start_d) < 80.0:
				if _phase_ticks > 1200:
					_hold("")
					_fail("SRV did not drive away: %s" % _debug_hud.call("get_srv_text"))
				return
			_assert_true(String(_debug_hud.call("get_velocity_text")).begins_with("Local Velocity: ") and float(srv.call("get_speed")) > 1.0, "HUD must show SRV velocity")
			_hold("eva_up")
			_subphase = 1
			_phase_ticks = 0
		1:
			if _phase_ticks < 60:
				return
			_assert_true(bool(model.jump_active) and int(model.wheels_grounded) == 0, "[Space] must fire the jump thrusters")
			_hold("eva_down")
			_subphase = 2
			_phase_ticks = 0
		2:
			if float(srv.call("get_speed")) > 0.2:
				if _phase_ticks > 1500:
					_hold("")
					_fail("SRV never stopped (%.2f m/s)" % float(srv.call("get_speed")))
				return
			_hold("")
			_assert_true(not bool(srv.call("try_fire")), "Turret must need the gunner monitor")
			_press("toggle_gunner_monitor")
			_subphase = 3
			_phase_ticks = 0
		3:
			if _phase_ticks < 5:
				return
			_assert_true(bool(srv.get("turret").gunner_active), "[Y] must power the gunner monitor")
			_assert_true((srv.get("grid").get_node("GunnerMonitor/GunnerReticle") as Node3D).visible, "Gunner reticle must show")
			_assert_true(bool(_debug_hud.call("is_combat_reticle_visible")), "HUD reticle must show while armed")
			srv.call("slew_turret", 0.3, -0.1)
			_press("fire_primary")
			_subphase = 4
			_phase_ticks = 0
		4:
			if _phase_ticks < 5:
				return
			_assert_true(int(srv.get("turret").shots_fired) >= 1, "[J] must fire the turret")
			_press("toggle_vanity_camera")
			_subphase = 5
			_phase_ticks = 0
		5:
			if _phase_ticks < 5:
				return
			var shots := int(srv.get("turret").shots_fired)
			var ext := srv.get("vanity_camera").get("camera_3d") as Camera3D
			_assert_true(ext.current and not (_player.get("camera_3d") as Camera3D).current, "SRV Vanity Camera must be current")
			_assert_true(bool(lockout.is_vanity_lockout_active()), "SRV CombatLockout must engage")
			_assert_true(not bool(_debug_hud.call("is_combat_reticle_visible")), "HUD reticle must hide in the SRV vanity view")
			_assert_true(not (srv.get("grid").get_node("GunnerMonitor/GunnerReticle") as Node3D).visible, "Gunner reticle must hide")
			_assert_true(not bool(srv.call("try_fire")) and int(srv.get("turret").shots_fired) == shots, "Vanity view must block firing")
			_assert_true(not bool(lockout.try_acquire_target_lock("X")), "Vanity view must block target locks")
			srv.get("vanity_camera").call("set_first_person")
			_press("toggle_gunner_monitor")
			_subphase = 6
			_phase_ticks = 0
		6:
			if _phase_ticks < 5:
				return
			_assert_true((_player.get("camera_3d") as Camera3D).current, "First person must be restored")
			print("[PASS] Phase P6: SRV drove %.0f m, jumped, fired, and locked out in the vanity view" % model.position_d.distance_to(_drive_start_d))
			_goto_phase(PHASE_SRV_REBASE)


## Floating-origin check: the SRV 2.5 km from the pinned ship must re-center World3D.
func _step_check_srv_rebase() -> void:
	var srv := _srv()
	var model: RefCounted = srv.get("model")
	if _subphase == 0:
		_rebases_before = int(_shuttle_ctrl.get("world_rebase_count"))
		_site_d = model.position_d
		_hold_ref_basis = model.basis
		_place_srv(_site_d.add(Vector3dScript.from_vector3(_moon_up().cross(Vector3.RIGHT).normalized() * 2500.0)))
		_subphase = 1
		_phase_ticks = 0
		return
	if _phase_ticks < 30:
		return
	if _subphase == 1:
		_assert_true(int(_shuttle_ctrl.get("world_rebase_count")) == _rebases_before + 1, "SRV past 2 km must re-center World3D once")
		_assert_true(_player.global_position.length() < 20.0, "Driver must be near the World3D origin, %s" % str(_player.global_position))
		var moon_point: Vector3dScript = _shuttle_ctrl.call("world_to_moon_d", (srv.get("grid") as Node3D).global_position)
		_assert_true(moon_point.distance_to(model.position_d) < 1e-3, "SRV pose must hold 1 mm at 2.5 km, %.5f" % moon_point.distance_to(model.position_d))
		var planet := _scene.get_node("PlanetGrid") as Node3D
		var expect: Vector3 = _shuttle_ctrl.call("moon_to_world", _shuttle_ctrl.call("get_site_d"))
		_assert_true(planet.global_position.distance_to(expect) < 1e-2, "PlanetGrid must shift with the origin")
		_assert_true(String(_debug_hud.call("get_grid_text")) == "Grid ID: SRVGrid", "Grid must stay SRVGrid across the re-center")
		_place_srv(_site_d, _hold_ref_basis)
		_subphase = 2
		_phase_ticks = 0
		return
	_assert_true((_shuttle_ctrl.get("world_offset") as Vector3) == Vector3.ZERO, "World origin must restore near the ship")
	print("[PASS] Phase P7: SRV floating-origin re-center out and back (1 mm at 2.5 km)")
	_goto_phase(PHASE_SRV_RETURN)


func _place_srv(p: Vector3dScript, basis: Basis = Basis.IDENTITY) -> void:
	var model: RefCounted = _srv().get("model")
	var up := p.normalized().to_vector3()
	var b := basis
	if basis == Basis.IDENTITY:
		b = (Basis(Quaternion((model.basis as Basis).y.normalized(), up)) * (model.basis as Basis)).orthonormalized()
	var rest: Transform3D = model.compute_rest_pose(p, b)
	model.reset(p.add(Vector3dScript.from_vector3(rest.origin)), rest.basis)


## Backs the SRV under the bay along the ship's axis, then raises it.
func _step_check_srv_return() -> void:
	var srv := _srv()
	var model: RefCounted = srv.get("model")
	match _subphase:
		0:
			var c: RefCounted = model.ControlInput.new()
			for _i in range(2):
				var local: Transform3D = srv.call("_get_ship_local_pose")
				var fwd := -local.basis.z
				# Reversing (+z in ship axes): rear must track x = 0.
				var want_yaw := clampf(local.origin.x * 0.08, -0.5, 0.5)
				var yaw := atan2(-fwd.x, -fwd.z)
				c.steer = clampf((yaw + want_yaw) * -2.5, -1.0, 1.0)
				var remaining := -1.0 - local.origin.z
				var target_v := -clampf(remaining * 0.3, -2.0, 6.0)
				c.throttle = clampf((target_v - float(model.get_forward_speed())) * 0.8, -1.0, 1.0)
				c.handbrake = absf(remaining) < 0.6
				srv.set("test_control", c)
				_shuttle_ctrl.call("step_simulation", _last_delta)
			if float(srv.call("get_bay_distance")) < 2.2 and float(srv.call("get_speed")) < 0.4:
				srv.set("test_control", null)
				_hold("")
				_press("srv_deploy_recover")
				_subphase = 1
				_phase_ticks = 0
			elif _phase_ticks > 2500:
				_fail("SRV never returned to the bay: %s at %s" % [_debug_hud.call("get_srv_text"), str(srv.call("_get_ship_local_pose").origin)])
		1:
			if _phase_ticks < 4:
				return
			_assert_true(bool(srv.get("deployment").is_lift_moving()), "[O] must raise the SRV: %s" % srv.get("deployment").message)
			_subphase = 2
		2:
			if bool(srv.get("deployment").is_lift_moving()):
				if _phase_ticks > 300:
					_fail("SRV lift never finished")
				return
			_assert_true(String(srv.get("deployment").get_state_name()) == "STOWED", "SRV must be stowed")
			_assert_true((srv.get("grid") as Node3D).global_position.distance_to((_shuttle_grid as Node3D).to_global(Vector3(0.0, -2.82, -1.0))) < 1e-2, "SRV must sit in the bay")
			print("[PASS] Phase P8: Drove back under the ship and recovered the SRV")
			_press("interact")
			_goto_phase(PHASE_REBOARD)


func _step_check_reboard() -> void:
	match _subphase:
		0:
			if String(_player.call("get_seat_state_name")) != "STANDING":
				if _phase_ticks > 90:
					_fail("SRV exit to the cargo deck timed out")
				return
			if _phase_ticks < 60:
				return
			_assert_true(String(_player.call("get_active_grid_id")) == "ShuttleGrid", "Must step out into ShuttleGrid")
			_assert_true(_grid_manager.call("get_grid_node", "SRVGrid") == null, "SRVGrid must unregister when empty")
			_assert_true(_player.is_on_floor() and absf(_player_g() - 0.3) < 0.01, "Must stand on the cargo deck at 0.3 g")
			_subphase = 1
		1:
			if _drive_player_to_z(-6.1):
				_assert_true(bool(_player.call("enter_pilot_seat")), "enter_pilot_seat() failed on the surface")
				_subphase = 2
				_phase_ticks = 0
		2:
			if String(_player.call("get_seat_state_name")) != "SEATED":
				if _phase_ticks > 60:
					_fail("Surface seat entry timed out")
				return
			print("[PASS] Phase P9: Re-boarded through the SRV bay and took the pilot seat")
			_goto_phase(PHASE_LAUNCH)


func _step_check_launch() -> void:
	if _subphase == 0:
		_hold("eva_up")
		_subphase = 1
		_phase_ticks = 0
		return
	if _subphase == 1:
		if _phase_ticks < 120:
			return
		_hold("")
		_assert_true(not bool(_shuttle_ctrl.get("landing").is_grounded()), "[Space] must lift off")
		_assert_true(not bool(_hatch_console().get("enabled")), "Hatch must lock after lift-off")
		_assert_true(not bool(_shuttle_grid.get_node("ShuttleHull/Room_Airlock/AftAirlockHatch").get_meta("is_open")), "Hatch must close on lift-off")
		_assert_true(not (_shuttle_grid.get_node("ShuttleHull/BoardingRamp") as Node3D).visible, "Ramp must retract on lift-off")
		_press("toggle_landing_gear")
		_press("toggle_supercruise")
		_subphase = 2
		_phase_ticks = 0
		return
	if _phase_ticks == 5:
		_assert_true(String(_shuttle_ctrl.call("get_supercruise_text")).contains("MASS LOCKED: Skadi"), "Low altitude must mass-lock: %s" % _shuttle_ctrl.call("get_supercruise_text"))
	for _i in range(SIM_STEPS_PER_TICK):
		var up := _moon_up()
		var fwd: Vector3 = -_fm().orientation.z
		var thrust := Vector3(0.0, 0.0, -1.0) if fwd.dot(up) > 0.8 else Vector3.ZERO
		_shuttle_ctrl.call("set_test_flight_input", thrust, _steer(up))
		_shuttle_ctrl.call("step_simulation", _last_delta)
	if _sys().get_altitude("moon", _ship_pos()) > 5100.0:
		_assert_true(String(_shuttle_ctrl.get("landing").get_gear_name()) == "UP", "Gear must retract")
		_assert_true(float(_shuttle_ctrl.get("max_frame_change_error_m")) < 1e-3, "Ascent must be position-continuous")
		print("[PASS] Phase P10: Launched and climbed clear of the mass lock; engaging Supercruise")
		_shuttle_ctrl.call("set_nav_target", "station")
		_goto_phase(PHASE_LEAVE_MOON)
	elif _phase_ticks > 1500:
		_fail("Never climbed out: %s" % _shuttle_ctrl.call("get_surface_text"))


## Diegetic readouts must fit their mounting surface and not overlap one another.
func _verify_stage3_display_layout(panel: Label3D) -> void:
	var boxes: Dictionary = {}
	for label_name in [
		"CockpitMfdLabel",
		"CockpitDockMfdLabel",
		"CockpitSysMfdLabel",
		"CockpitPowerMfdLabel",
		"CockpitThermalMfdLabel",
		"CockpitNavMfdLabel",
		"CockpitSurfaceMfdLabel",
	]:
		var label := _shuttle_grid.get_node_or_null("ShuttleHull/Room_Cockpit/%s" % label_name) as Label3D
		_assert_true(label != null, "Missing %s" % label_name)
		if label != null:
			boxes[label_name] = label.transform * label.get_aabb()
			var box: AABB = boxes[label_name]
			_assert_true(box.position.x > -2.5 and box.end.x < 2.5, "%s clips the cockpit wall: %s" % [label_name, str(box)])
			_assert_true(box.end.y < 1.0, "%s reaches the canopy roof: %s" % [label_name, str(box)])
	for stage3_name in ["CockpitPowerMfdLabel", "CockpitThermalMfdLabel", "CockpitNavMfdLabel", "CockpitSurfaceMfdLabel"]:
		for other_name in boxes:
			if other_name != stage3_name:
				_assert_true(not (boxes[stage3_name] as AABB).intersects(boxes[other_name]), "%s overlaps %s" % [stage3_name, other_name])

	var panel_box: AABB = panel.transform * panel.get_aabb()
	_assert_true(panel_box.position.x > 1.4 and panel_box.end.x < 3.5, "EngineeringStatusPanel must fit the bulkhead: %s" % str(panel_box))
	_assert_true(panel_box.position.y > -1.5 and panel_box.end.y < 1.5, "EngineeringStatusPanel exceeds room height: %s" % str(panel_box))


## Slides the player along the shuttle centerline in small steps; returns true on arrival.
func _drive_player_to_z(target_z: float, lane_x: float = 0.0) -> bool:
	var grid := _shuttle_grid as Node3D
	var pos := grid.to_local(_player.global_position)
	# Change lanes before advancing so doorways and the reactor are cleared.
	var next_z := move_toward(pos.z, target_z, WALK_STEP_M if absf(pos.x - lane_x) < 0.2 else 0.0)
	_player.global_position = grid.to_global(Vector3(move_toward(pos.x, lane_x, WALK_STEP_M), pos.y, next_z))
	return absf(next_z - target_z) < 1e-3


## Taps an input action so real key routing is exercised. Input.action_press() only becomes
## "just pressed" on the following physics tick, so the release waits until the tick after that.
func _press(action: String) -> void:
	Input.action_press(action)
	_pressed_actions[action] = _total_ticks + 2


func _release_pressed_actions() -> void:
	for action in _pressed_actions.keys():
		if _total_ticks >= int(_pressed_actions[action]):
			Input.action_release(action)
			_pressed_actions.erase(action)


func _goto_phase(phase: int) -> void:
	_phase = phase
	_phase_ticks = 0
	_subphase = 0


func _is_live_heat(text: String) -> bool:
	return text.begins_with("Ship Heat: ") and text.ends_with("%") and not text.contains("N/A")


func _heat() -> float:
	return float(_shuttle_ctrl.call("get_ship_heat_percent"))


func _thrust_multiplier() -> float:
	return float((_shuttle_ctrl.call("get_systems_snapshot") as RefCounted).get("thrust_multiplier"))


func _module_state(id: String) -> String:
	var snap: RefCounted = _shuttle_ctrl.call("get_systems_snapshot") as RefCounted
	return String((snap.get("module_states") as Dictionary)[id])


func _module_node(id: String) -> Node:
	return _shuttle_ctrl.call("get_module_node", id) as Node


func _module_material(node: Node) -> Material:
	return (node.get_node("Mesh") as MeshInstance3D).material_override


func _module_color(node: Node) -> Color:
	return (_module_material(node) as StandardMaterial3D).albedo_color


func _mfd_text(label_name: String) -> String:
	var label := _shuttle_grid.get_node_or_null("ShuttleHull/Room_Cockpit/%s" % label_name) as Label3D
	return label.text if label != null else ""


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
		print("[PASS] Scene verification passed with 0 errors.")

	if _scene != null and is_instance_valid(_scene):
		_scene.free()
		_scene = null
	if _error_logger != null:
		OS.remove_logger(_error_logger)
		_error_logger = null
	quit(code)
