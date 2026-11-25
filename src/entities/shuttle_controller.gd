class_name ShuttleController
extends Node
## Shuttle flight, single-World3D active-grid isolation, hull collision guard, docking/undocking
## momentum handoff, diegetic cockpit MFDs, and Vanity Camera integration (Stage 2), plus ship
## power / thermal / module systems (Stage 3).

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const RotatingFrameScript := preload("res://src/core/physics/rotating_frame.gd")
const PhysicsGridFrameScript := preload("res://src/core/physics/physics_grid_frame.gd")
const GridHandoffScript := preload("res://src/core/physics/grid_handoff.gd")
const ShuttleFlightModelScript := preload("res://src/core/flight/shuttle_flight_model.gd")
const DockingControllerScript := preload("res://src/core/flight/docking_controller.gd")
const CombatLockoutScript := preload("res://src/core/camera/combat_lockout.gd")
const VanityCameraModelScript := preload("res://src/core/camera/vanity_camera_model.gd")
const PhysicsGridNodeScript := preload("res://src/physics/physics_grid_node.gd")
const GridManagerScript := preload("res://src/physics/grid_manager.gd")
const VehicleVanityCameraScript := preload("res://src/entities/vehicle_vanity_camera.gd")
const ShipSystemsModelScript := preload("res://src/core/systems/ship_systems_model.gd")
const ShipModuleNodeScript := preload("res://src/entities/ship_module_node.gd")
const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")
const LocalInstanceFrameScript := preload("res://src/core/astro/local_instance_frame.gd")
const SupercruiseModelScript := preload("res://src/core/flight/supercruise_model.gd")
const CelestialViewScript := preload("res://src/entities/celestial_view.gd")

const HULL_COLLIDER_SIZE := Vector3(6.8, 5.5, 20.2)
const HULL_COLLIDER_OFFSET := Vector3(0.0, -1.05, 0.2)
const LAYER_STATION_STATIC := 1
const CANOPY_HUD_DEPTH_M := 2.05
## Keeps the single-step auto-vent notice readable on the HUD.
const AUTO_VENT_NOTICE_S := 4.0
## Beyond this range StationGrid is parked out of the way and drawn as a CelestialView proxy.
const STATION_RENDER_RANGE_M := 15000.0
const STATION_PARK_POSITION := Vector3(0.0, -200000.0, 0.0)
## World3D floating-origin thresholds for an EVA player.
const WORLD_REBASE_M := 2000.0
const WORLD_REBASE_RETURN_M := 1500.0
const ETA_REFRESH_S := 1.0

var flight_model: ShuttleFlightModelScript = null
var docking_controller: DockingControllerScript = null
var combat_lockout: CombatLockoutScript = null
var ship_systems: ShipSystemsModelScript = null
var ship_module_nodes: Dictionary = {}
## Hull-size thrust scale; 1.0 is the stock shuttle.
var hull_thrust_factor: float = 1.0

var scene_root: Node3D = null
var grid_manager: GridManagerScript = null
var station_grid: PhysicsGridNodeScript = null
var shuttle_grid: PhysicsGridNodeScript = null
var star_ring: Node3D = null
var sun_light: DirectionalLight3D = null
var vanity_camera: VehicleVanityCameraScript = null
var pilot_player: Node3D = null
var spoke_tram: Node = null

var station_origin_d: Vector3dScript = null
var station_frame: RotatingFrameScript = null
var station_angle_rad: float = 0.0
var last_handoff_velocity_error_mps: float = 0.0
var last_telemetry: ShuttleFlightModelScript.FlightTelemetrySnapshot = null
var last_alignment: DockingControllerScript.AlignmentStatus = null

var _station_omega: float = 0.0
var _base_sun_basis: Basis = Basis.IDENTITY
var _pilot_seated: bool = false
var _setup_done: bool = false

var _player_linear_cmd: Vector3 = Vector3.ZERO
var _player_angular_cmd: Vector3 = Vector3.ZERO
var _test_linear_cmd: Vector3 = Vector3.ZERO
var _test_angular_cmd: Vector3 = Vector3.ZERO
var _has_test_override: bool = false

var _hull_query_shape: BoxShape3D = null
var _clamp_open_factor: float = 0.0

var _hatch_body: StaticBody3D = null
var _hatch_console: Node = null
var _docking_clamp_jaws: Node3D = null
var _pilot_seat_anchor: Node3D = null
var _cockpit_mfd_label: Label3D = null
var _cockpit_dock_mfd_label: Label3D = null
var _cockpit_sys_mfd_label: Label3D = null
var _boresight_reticle: Node3D = null
var _prograde_marker: Node3D = null
var _retrograde_marker: Node3D = null

var _stage3_enabled: bool = false
var _auto_vent_notice_s: float = 0.0
var _power_mfd_label: Label3D = null
var _thermal_mfd_label: Label3D = null
var _engineering_status_panel: Label3D = null
var _silent_running_console: Node = null

# Stage 4a: null until setup_stage4a(), which leaves Stage 1-3 scenes unchanged.
var star_system: StarSystemModelScript = null
var instance_frame: LocalInstanceFrameScript = null
var supercruise: SupercruiseModelScript = null
var celestial_view: CelestialViewScript = null
var nav_target_id: String = StarSystemModelScript.MOON
## World3D position of the pinned grid (StationGrid docked, ShuttleGrid undocked).
var world_offset: Vector3 = Vector3.ZERO
var world_rebase_count: int = 0
## Largest SystemFrame position jump across any frame change (engage, rebase, drop).
var max_frame_change_error_m: float = 0.0

var _system_grid: PhysicsGridNodeScript = null
## Keeps the StationGrid parked in systems that have no station.
var _no_station_origin_d: Vector3dScript = Vector3dScript.new(0.0, -1.0e13, 0.0)
var _nav_mfd_label: Label3D = null
var _station_parked: bool = false
var _nav_eta_s: float = INF
var _eta_refresh_s: float = 0.0


func _init() -> void:
	process_physics_priority = -10
	flight_model = ShuttleFlightModelScript.new()
	docking_controller = DockingControllerScript.new()
	combat_lockout = CombatLockoutScript.new()
	ship_systems = ShipSystemsModelScript.new()
	combat_lockout.set_docked_safe_zone(true)
	combat_lockout.set_pilot_seated(false)
	combat_lockout.set_vanity_camera_active(false)
	station_origin_d = Vector3dScript.zero()
	_hull_query_shape = BoxShape3D.new()
	_hull_query_shape.size = HULL_COLLIDER_SIZE


func _physics_process(delta: float) -> void:
	if not _setup_done:
		return
	step_simulation(delta)


## Wires all Stage 2 scene references, initial docked pose, and Vanity Camera rig.
func setup(
	p_scene_root: Node3D,
	p_grid_manager: GridManagerScript,
	p_station_grid: PhysicsGridNodeScript,
	p_shuttle_grid: PhysicsGridNodeScript,
	p_star_ring: Node3D,
	p_sun_light: DirectionalLight3D,
	p_vanity_camera: VehicleVanityCameraScript,
	p_pilot_player: Node3D,
	p_station_refs: Dictionary,
	p_shuttle_refs: Dictionary
) -> void:
	scene_root = p_scene_root
	grid_manager = p_grid_manager
	station_grid = p_station_grid
	shuttle_grid = p_shuttle_grid
	star_ring = p_star_ring
	sun_light = p_sun_light
	vanity_camera = p_vanity_camera
	pilot_player = p_pilot_player

	if sun_light != null:
		_base_sun_basis = sun_light.global_basis.orthonormalized()

	if station_grid != null:
		station_frame = station_grid.get_frame().rotating_frame
		_station_omega = station_frame.angular_speed_rad_s
	else:
		station_frame = RotatingFrameScript.new()
		_station_omega = 0.0

	_docking_clamp_jaws = p_station_refs.get("docking_clamp_jaws", null) as Node3D
	_hatch_body = p_shuttle_refs.get("hatch_body", null) as StaticBody3D
	_hatch_console = p_shuttle_refs.get("hatch_console", null) as Node
	_pilot_seat_anchor = p_shuttle_refs.get("pilot_seat_anchor", null) as Node3D
	_cockpit_mfd_label = p_shuttle_refs.get("cockpit_mfd_label", null) as Label3D
	_cockpit_dock_mfd_label = p_shuttle_refs.get("cockpit_dock_mfd_label", null) as Label3D
	_cockpit_sys_mfd_label = p_shuttle_refs.get("cockpit_sys_mfd_label", null) as Label3D
	_boresight_reticle = p_shuttle_refs.get("boresight_reticle", null) as Node3D
	_prograde_marker = p_shuttle_refs.get("prograde_marker", null) as Node3D
	_retrograde_marker = p_shuttle_refs.get("retrograde_marker", null) as Node3D

	if shuttle_grid != null:
		docking_controller.pad_local_position = shuttle_grid.position
		docking_controller.pad_local_basis = shuttle_grid.basis.orthonormalized()

	var fp_cam: Camera3D = null
	if pilot_player != null:
		fp_cam = pilot_player.get("camera_3d") as Camera3D
	if vanity_camera != null:
		vanity_camera.setup(
			shuttle_grid,
			fp_cam,
			combat_lockout,
			VanityCameraModelScript.create_shuttle_presets(),
			_boresight_reticle
		)

	_sync_flight_model_to_docked_pad()
	_update_clamp_jaws(0.0, true)
	_refresh_telemetry_and_hud()
	_setup_done = true


## Binds Stage 3 Engineering modules, power / thermal MFDs, status panel, and wall consoles.
func setup_stage3(build_result: Dictionary) -> void:
	_stage3_enabled = true
	ship_module_nodes = build_result.get("ship_modules", {})
	_power_mfd_label = build_result.get("power_mfd_label", null) as Label3D
	_thermal_mfd_label = build_result.get("thermal_mfd_label", null) as Label3D
	_engineering_status_panel = build_result.get("engineering_status_panel", null) as Label3D
	_silent_running_console = build_result.get("silent_running_console", null) as Node
	_refresh_telemetry_and_hud()


## Places the station and shuttle in a 64-bit star system and enables Supercruise.
func setup_stage4a(
	p_system: StarSystemModelScript,
	p_view: CelestialViewScript,
	p_system_grid: PhysicsGridNodeScript,
	p_nav_mfd: Label3D
) -> void:
	star_system = p_system
	celestial_view = p_view
	_system_grid = p_system_grid
	_nav_mfd_label = p_nav_mfd
	instance_frame = LocalInstanceFrameScript.new()
	supercruise = SupercruiseModelScript.new()
	_sync_station_origin()
	_update_sky()
	_refresh_telemetry_and_hud()


## Injects the SpokeTram node so its physics sync is isolated while StationGrid shifts in World3D.
func set_spoke_tram(p_tram: Node) -> void:
	spoke_tram = p_tram


## Advances station rotation, flight integration, hull cast_motion guard, docking capture, and MFDs.
func step_simulation(delta: float) -> void:
	if delta <= 0.0:
		return

	flight_model.set_thrust_multiplier(ship_systems.power.get_thrust_multiplier() * hull_thrust_factor)
	if star_system != null:
		_begin_star_system_step(delta)

	station_angle_rad = fmod(station_angle_rad + _station_omega * delta, TAU)
	var station_basis_sys := DockingControllerScript.compute_station_basis(
		station_frame.spin_axis,
		station_angle_rad
	)

	if docking_controller.is_docked():
		_sync_flight_model_to_docked_pad()
		_apply_docked_world_transforms(station_basis_sys)
		_update_clamp_jaws(delta, false)
	elif docking_controller.state == DockingControllerScript.DockingState.DOCKING_CAPTURE:
		var pose := docking_controller.step_dock_capture(
			delta,
			station_origin_d,
			station_frame,
			station_angle_rad
		)
		flight_model.reset_state(
			pose.position_d,
			pose.orientation,
			pose.linear_velocity_sys,
			pose.angular_velocity_body
		)
		if docking_controller.state == DockingControllerScript.DockingState.DOCKED:
			var pad_tangential_sys := station_basis_sys * station_frame.compute_tangential_velocity(
				docking_controller.pad_local_position
			)
			var frame_err := DockingControllerScript.verify_momentum_handoff_error(
				docking_controller.pad_local_position,
				Vector3.ZERO,
				station_frame,
				station_angle_rad
			)
			last_handoff_velocity_error_mps = maxf(
				frame_err,
				pose.linear_velocity_sys.distance_to(pad_tangential_sys)
			)
			_complete_dock_to_station(station_basis_sys)
		else:
			_apply_undocked_world_transforms(station_basis_sys)
		_update_clamp_jaws(delta, false)
	elif _step_surface_mode(delta, station_basis_sys):
		_update_clamp_jaws(delta, false)
	elif is_station_glide():
		_step_station_glide(delta, station_basis_sys)
		_update_clamp_jaws(delta, false)
	elif is_supercruising():
		_step_supercruise(delta, station_basis_sys)
		_update_clamp_jaws(delta, false)
	else:
		if docking_controller.state == DockingControllerScript.DockingState.UNDOCKING:
			docking_controller.step_undocking(delta)

		var align_pre := docking_controller.evaluate_alignment(
			flight_model.position_d,
			flight_model.orientation,
			flight_model.linear_velocity_sys,
			flight_model.angular_velocity_body,
			station_origin_d,
			station_frame,
			station_angle_rad
		)
		var rc_ctx := ShuttleFlightModelScript.RotationalCorrectionContext.new()
		rc_ctx.active = align_pre.in_bay_rc_zone
		rc_ctx.frame_origin_d = station_origin_d
		rc_ctx.frame_omega_sys = station_basis_sys * station_frame.get_omega_vector()
		rc_ctx.frame_linear_vel_sys = Vector3.ZERO

		var ctrl := ShuttleFlightModelScript.FlightControlInput.new()
		if _has_test_override:
			ctrl.linear_cmd_body = _test_linear_cmd
			ctrl.angular_cmd_body = _test_angular_cmd
		else:
			ctrl.linear_cmd_body = _player_linear_cmd
			ctrl.angular_cmd_body = _player_angular_cmd

		var prev_pos_d := flight_model.position_d.duplicate()
		var prev_orient := flight_model.orientation
		flight_model.step(ctrl, delta, rc_ctx)

		_guard_hull_collision(prev_pos_d, prev_orient, station_basis_sys)
		_guard_body_floor()
		_apply_undocked_world_transforms(station_basis_sys)
		_update_clamp_jaws(delta, false)

	if star_system != null:
		_finish_star_system_step(delta)

	_step_ship_systems(delta)

	if vanity_camera != null and vanity_camera.model.mode != VanityCameraModelScript.CameraMode.FREE_ORBIT_DRONE:
		vanity_camera.step_camera(delta)

	_refresh_telemetry_and_hud()


## Initiates undocking from StationGrid with exact rotational momentum handoff.
func request_undock() -> bool:
	if not docking_controller.is_docked():
		return false

	var pose := docking_controller.begin_undock(
		station_origin_d,
		station_frame,
		station_angle_rad
	)
	if pose == null:
		return false

	var release_vel := Vector3(0.0, DockingControllerScript.UNDOCK_CLEARANCE_SPEED_MPS, 0.0)
	var station_basis_sys := DockingControllerScript.compute_station_basis(
		station_frame.spin_axis,
		station_angle_rad
	)
	var expected_vel := station_basis_sys * (
		release_vel + station_frame.compute_tangential_velocity(docking_controller.pad_local_position)
	)
	var frame_err := DockingControllerScript.verify_momentum_handoff_error(
		docking_controller.pad_local_position,
		release_vel,
		station_frame,
		station_angle_rad
	)
	last_handoff_velocity_error_mps = maxf(frame_err, pose.linear_velocity_sys.distance_to(expected_vel))

	flight_model.reset_state(
		pose.position_d,
		pose.orientation,
		pose.linear_velocity_sys,
		pose.angular_velocity_body
	)

	_close_aft_airlock_hatch()
	combat_lockout.set_docked_safe_zone(false)
	_enter_undocked_world_isolation(station_basis_sys)
	_update_clamp_jaws(0.0, true)
	_refresh_telemetry_and_hud()
	return true


## Initiates smooth DOCKING_CAPTURE when alignment gates inside StationGrid bay are satisfied.
func request_dock() -> bool:
	if docking_controller.state != DockingControllerScript.DockingState.FREE_FLIGHT:
		return false

	var station_basis_sys := DockingControllerScript.compute_station_basis(
		station_frame.spin_axis,
		station_angle_rad
	)
	var alignment := docking_controller.evaluate_alignment(
		flight_model.position_d,
		flight_model.orientation,
		flight_model.linear_velocity_sys,
		flight_model.angular_velocity_body,
		station_origin_d,
		station_frame,
		station_angle_rad
	)
	last_alignment = alignment
	var inv_station := station_basis_sys.inverse()
	var pos_station := inv_station * flight_model.position_d.to_local_vector3(station_origin_d)
	var basis_station := (inv_station * flight_model.orientation).orthonormalized()

	var started := docking_controller.begin_dock_capture(alignment, pos_station, basis_station)
	if started:
		_has_test_override = false
		_test_linear_cmd = Vector3.ZERO
		_test_angular_cmd = Vector3.ZERO
		_player_linear_cmd = Vector3.ZERO
		_player_angular_cmd = Vector3.ZERO
		_refresh_telemetry_and_hud()
	return started


func toggle_flight_assist() -> bool:
	var enabled := flight_model.toggle_flight_assist()
	_refresh_telemetry_and_hud()
	return enabled


func toggle_rotational_correction() -> bool:
	var enabled := flight_model.toggle_rotational_correction()
	_refresh_telemetry_and_hud()
	return enabled


func toggle_vanity_camera() -> bool:
	if vanity_camera == null:
		return false
	var active := vanity_camera.toggle_vanity_camera()
	_refresh_telemetry_and_hud()
	return active


func cycle_vanity_next() -> void:
	if vanity_camera == null:
		return
	vanity_camera.cycle_next_view()
	_refresh_telemetry_and_hud()


func cycle_vanity_prev() -> void:
	if vanity_camera == null:
		return
	vanity_camera.cycle_prev_view()
	_refresh_telemetry_and_hud()


func select_vanity_drone() -> void:
	if vanity_camera == null:
		return
	vanity_camera.select_drone_mode()
	_refresh_telemetry_and_hud()


func try_acquire_target_lock(target_id: String) -> bool:
	var ok := combat_lockout.try_acquire_target_lock(target_id)
	_refresh_telemetry_and_hud()
	return ok


func try_fire_weapon() -> bool:
	var ok := combat_lockout.try_fire_weapon()
	_refresh_telemetry_and_hud()
	return ok


func get_docking_state_name() -> String:
	return docking_controller.get_state_name()


func get_last_handoff_velocity_error_mps() -> float:
	return last_handoff_velocity_error_mps


func get_shuttle_pos_in_station() -> Vector3:
	if docking_controller.is_docked():
		return docking_controller.pad_local_position
	var station_basis_sys := DockingControllerScript.compute_station_basis(
		station_frame.spin_axis,
		station_angle_rad
	)
	return station_basis_sys.inverse() * flight_model.position_d.to_local_vector3(station_origin_d)


func get_shuttle_basis_in_station() -> Basis:
	if docking_controller.is_docked():
		return docking_controller.pad_local_basis
	var station_basis_sys := DockingControllerScript.compute_station_basis(
		station_frame.spin_axis,
		station_angle_rad
	)
	return (station_basis_sys.inverse() * flight_model.orientation).orthonormalized()


func set_test_flight_input(linear_cmd: Vector3, angular_cmd: Vector3) -> void:
	_test_linear_cmd = linear_cmd
	_test_angular_cmd = angular_cmd
	_has_test_override = (
		linear_cmd.length_squared() > 1e-8 or angular_cmd.length_squared() > 1e-8
	)


func set_player_flight_input(linear_cmd: Vector3, angular_cmd: Vector3) -> void:
	_player_linear_cmd = linear_cmd
	_player_angular_cmd = angular_cmd


func set_pilot_seated(seated: bool) -> void:
	_pilot_seated = seated
	combat_lockout.set_pilot_seated(seated)
	if not seated:
		_player_linear_cmd = Vector3.ZERO
		_player_angular_cmd = Vector3.ZERO
	_refresh_telemetry_and_hud()


func is_pilot_seated() -> bool:
	return _pilot_seated


func is_docked() -> bool:
	return docking_controller.is_docked()


func is_flight_assist_enabled() -> bool:
	return flight_model.flight_assist_enabled


func is_rotational_correction_enabled() -> bool:
	return flight_model.rotational_correction_enabled


func is_rotational_correction_active() -> bool:
	return flight_model.rotational_correction_active


func get_apparent_gravity_g_body() -> Vector3:
	return flight_model.get_apparent_gravity_g_body()


func get_linear_velocity_body() -> Vector3:
	if is_fsd_moving():
		return Vector3.FORWARD * supercruise.speed_mps
	return flight_model.get_linear_velocity_body()


func get_speed_mps() -> float:
	if is_fsd_moving():
		return supercruise.speed_mps
	return flight_model.linear_velocity_sys.length()


func get_combat_lockout() -> CombatLockoutScript:
	return combat_lockout


func get_vanity_camera() -> VehicleVanityCameraScript:
	return vanity_camera


func is_stage3_enabled() -> bool:
	return _stage3_enabled


func toggle_silent_running() -> bool:
	var silent := ship_systems.toggle_silent_running()
	_refresh_telemetry_and_hud()
	return silent


func is_silent_running() -> bool:
	return ship_systems.silent_running


func add_pip(pool: int) -> bool:
	var ok := ship_systems.add_pip(pool)
	_refresh_telemetry_and_hud()
	return ok


func reset_pips() -> void:
	ship_systems.reset_pips()
	_refresh_telemetry_and_hud()


func get_pips() -> Array:
	return ship_systems.power.pips.duplicate()


func debug_damage_module(id: String = "reactor_core", amount: float = 0.55) -> bool:
	var ok := ship_systems.damage_module(id, amount)
	_refresh_telemetry_and_hud()
	return ok


func get_ship_heat_percent() -> float:
	return ship_systems.thermal.get_heat_percent()


func get_systems_snapshot() -> ShipSystemsModelScript.SystemsSnapshot:
	return ship_systems.build_snapshot()


func get_ship_systems() -> ShipSystemsModelScript:
	return ship_systems


func get_module_node(id: String) -> ShipModuleNodeScript:
	return ship_module_nodes.get(id, null) as ShipModuleNodeScript


## Inertial apparent acceleration felt inside the hull (ShuttleGrid axes == body axes undocked).
func get_interior_apparent_accel_local() -> Vector3:
	if docking_controller.is_free_flying():
		return -flight_model.last_linear_accel_body
	return Vector3.ZERO


func get_systems_status_text() -> String:
	return "PWR %s" % ship_systems.power.format_pips()


func get_thermal_warning_text() -> String:
	var warning := ship_systems.build_snapshot().warning_text
	if _auto_vent_notice_s > 0.0 and not ship_systems.auto_vented_last_step:
		var notice := "AUTO-VENT: SILENT RUNNING DISENGAGED"
		return notice if warning.is_empty() else "%s | %s" % [warning, notice]
	return warning


func get_flight_status_text() -> String:
	var fa_str := "FA ON" if flight_model.flight_assist_enabled else "FA OFF"
	var rc_str := "RC OFF"
	if flight_model.rotational_correction_active:
		rc_str = "RC ACTIVE"
	elif flight_model.rotational_correction_enabled:
		rc_str = "RC STANDBY"
	if is_fsd_moving():
		return "Flight: %s | %s" % [supercruise.get_state_name(), StarSystemModelScript.format_light_speed(supercruise.speed_mps)]
	return "Flight: %s | %s | %s | %.1f m/s" % [
		fa_str,
		rc_str,
		docking_controller.get_state_name(),
		flight_model.linear_velocity_sys.length(),
	]


func _step_ship_systems(delta: float) -> void:
	if supercruise != null:
		ship_systems.external_heat_w += supercruise.get_heat_w()
	var utilization := (
		flight_model.get_thrust_utilization() if docking_controller.is_free_flying() else 0.0
	)
	ship_systems.step(delta, utilization)
	_auto_vent_notice_s = maxf(_auto_vent_notice_s - delta, 0.0)
	if ship_systems.auto_vented_last_step:
		_auto_vent_notice_s = AUTO_VENT_NOTICE_S


func _sync_flight_model_to_docked_pad() -> void:
	var station_basis_sys := DockingControllerScript.compute_station_basis(
		station_frame.spin_axis,
		station_angle_rad
	)
	var pos_d := station_origin_d.add(
		Vector3dScript.from_vector3(station_basis_sys * docking_controller.pad_local_position)
	)
	var orient := (station_basis_sys * docking_controller.pad_local_basis).orthonormalized()
	var vel_sys := station_basis_sys * station_frame.compute_tangential_velocity(
		docking_controller.pad_local_position
	)
	var omega_sys := station_basis_sys * station_frame.get_omega_vector()
	var omega_body := orient.inverse() * omega_sys
	flight_model.reset_state(pos_d, orient, vel_sys, omega_body)
	flight_model.rotational_correction_active = (
		flight_model.flight_assist_enabled and flight_model.rotational_correction_enabled
	)


func _apply_docked_world_transforms(station_basis_sys: Basis) -> void:
	var inv_station := station_basis_sys.inverse()
	if station_grid != null:
		station_grid.transform = Transform3D(Basis.IDENTITY, world_offset)
	if star_ring != null:
		star_ring.transform = Transform3D(inv_station, Vector3.ZERO)
	if sun_light != null:
		sun_light.global_basis = (inv_station * _base_sun_basis).orthonormalized()


func _apply_undocked_world_transforms(station_basis_sys: Basis) -> void:
	var inv_shuttle := flight_model.orientation.inverse()
	var shuttle_pos_sys := flight_model.position_d.to_local_vector3(station_origin_d)

	if shuttle_grid != null:
		shuttle_grid.transform = Transform3D(Basis.IDENTITY, world_offset)
	if station_grid != null and not _update_station_parking():
		station_grid.transform = Transform3D(
			(inv_shuttle * station_basis_sys).orthonormalized(),
			world_offset + inv_shuttle * (-shuttle_pos_sys)
		)
	if star_ring != null:
		star_ring.transform = Transform3D(inv_shuttle, Vector3.ZERO)
	if sun_light != null:
		sun_light.global_basis = (inv_shuttle * _base_sun_basis).orthonormalized()


func _enter_undocked_world_isolation(station_basis_sys: Basis) -> void:
	if spoke_tram != null:
		spoke_tram.call("set_grid_isolated", true)

	if shuttle_grid != null and scene_root != null and shuttle_grid.get_parent() != scene_root:
		var parent := shuttle_grid.get_parent()
		if parent != null:
			parent.remove_child(shuttle_grid)
		scene_root.add_child(shuttle_grid)
	if shuttle_grid != null:
		shuttle_grid.transform = Transform3D(Basis.IDENTITY, world_offset)
		shuttle_grid.is_locked_to_parent = false
		if grid_manager != null:
			grid_manager.register_grid_node(shuttle_grid, null)
			grid_manager.set_active_grid(shuttle_grid.grid_id, false)

	_apply_undocked_world_transforms(station_basis_sys)

	if shuttle_grid != null:
		shuttle_grid.reset_physics_interpolation()
		shuttle_grid.force_update_transform()
	if station_grid != null:
		station_grid.reset_physics_interpolation()
		station_grid.force_update_transform()
	if star_ring != null:
		star_ring.reset_physics_interpolation()

	_sync_seated_pilot_pose()


func _complete_dock_to_station(station_basis_sys: Basis) -> void:
	if station_grid != null:
		station_grid.transform = Transform3D(Basis.IDENTITY, world_offset)
		station_grid.force_update_transform()

	if spoke_tram != null:
		spoke_tram.call("set_grid_isolated", false)

	if shuttle_grid != null and station_grid != null:
		if shuttle_grid.get_parent() != station_grid:
			var parent := shuttle_grid.get_parent()
			if parent != null:
				parent.remove_child(shuttle_grid)
			station_grid.add_child(shuttle_grid)
		shuttle_grid.position = docking_controller.pad_local_position
		shuttle_grid.basis = docking_controller.pad_local_basis
		shuttle_grid.is_locked_to_parent = true
		if grid_manager != null:
			grid_manager.register_grid_node(shuttle_grid, station_grid)
			grid_manager.set_active_grid(shuttle_grid.grid_id, false)

	_sync_flight_model_to_docked_pad()
	_apply_docked_world_transforms(station_basis_sys)

	if station_grid != null:
		station_grid.reset_physics_interpolation()
	if shuttle_grid != null:
		shuttle_grid.reset_physics_interpolation()
		shuttle_grid.force_update_transform()
	if star_ring != null:
		star_ring.reset_physics_interpolation()

	combat_lockout.set_docked_safe_zone(true)
	_sync_seated_pilot_pose()


func _sync_seated_pilot_pose() -> void:
	if _pilot_seated and pilot_player != null and _pilot_seat_anchor != null:
		pilot_player.global_transform = _pilot_seat_anchor.global_transform
		pilot_player.reset_physics_interpolation()


func _guard_hull_collision(
	prev_pos_d: Vector3dScript,
	prev_orient: Basis,
	station_basis_sys: Basis
) -> void:
	if shuttle_grid == null or station_grid == null or _station_parked:
		return
	if not shuttle_grid.is_inside_tree() or shuttle_grid.get_world_3d() == null:
		return

	var disp_sys := flight_model.position_d.to_local_vector3(prev_pos_d)
	var inv_prev := prev_orient.inverse()
	var motion := inv_prev * disp_sys
	if motion.length_squared() <= 1e-10:
		return

	# Place StationGrid at pre-step pose so cast_motion sweeps shuttle hull cleanly in local World3D.
	var prev_shuttle_sys := prev_pos_d.to_local_vector3(station_origin_d)
	station_grid.transform = Transform3D(
		(inv_prev * station_basis_sys).orthonormalized(),
		world_offset + inv_prev * (-prev_shuttle_sys)
	)
	station_grid.force_update_transform()

	var space_state := shuttle_grid.get_world_3d().direct_space_state
	if space_state == null:
		return

	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _hull_query_shape
	params.collision_mask = LAYER_STATION_STATIC
	params.transform = Transform3D(Basis.IDENTITY, world_offset + HULL_COLLIDER_OFFSET)
	params.motion = motion

	var cast_res: PackedFloat32Array = space_state.cast_motion(params)
	if cast_res.size() >= 2 and cast_res[0] < 1.0:
		var safe_t := clampf(cast_res[0], 0.0, 1.0)
		var unsafe_t := clampf(cast_res[1], safe_t, 1.0)

		var hit_params := PhysicsShapeQueryParameters3D.new()
		hit_params.shape = _hull_query_shape
		hit_params.collision_mask = LAYER_STATION_STATIC
		hit_params.transform = Transform3D(
			Basis.IDENTITY,
			world_offset + HULL_COLLIDER_OFFSET + motion * unsafe_t
		)
		var rest_info: Dictionary = space_state.get_rest_info(hit_params)

		var hit_normal_world := Vector3.ZERO
		if not rest_info.is_empty():
			hit_normal_world = rest_info.get("normal", Vector3.ZERO) as Vector3
		if hit_normal_world.length_squared() < 1e-8:
			hit_normal_world = -motion.normalized()
		elif motion.dot(hit_normal_world) > 0.0:
			hit_normal_world = -hit_normal_world
		else:
			hit_normal_world = hit_normal_world.normalized()

		flight_model.position_d = prev_pos_d.add(
			Vector3dScript.from_vector3(prev_orient * (motion * maxf(safe_t - 0.005, 0.0)))
		)

		var hit_point_world: Vector3 = world_offset + HULL_COLLIDER_OFFSET
		if not rest_info.is_empty():
			hit_point_world = rest_info.get("point", hit_point_world) as Vector3
		var hit_pos_station := station_grid.to_local(hit_point_world)
		var surface_vel_sys := station_basis_sys * station_frame.compute_tangential_velocity(hit_pos_station)
		var normal_sys := (prev_orient * hit_normal_world).normalized()
		flight_model.apply_collision_impulse(normal_sys, surface_vel_sys, 0.2)


func _close_aft_airlock_hatch() -> void:
	if _hatch_body == null:
		return
	_hatch_body.set_meta("is_open", false)
	_hatch_body.position = Vector3(0.0, -0.15, 10.32)
	var hatch_col := _hatch_body.get_node_or_null("HatchCollider") as CollisionShape3D
	if hatch_col != null:
		hatch_col.disabled = false
	if _hatch_console != null:
		_hatch_console.set("prompt_text", "[F] Toggle Airlock Hatch (CLOSED)")


func _update_clamp_jaws(delta: float, snap: bool) -> void:
	if _docking_clamp_jaws == null:
		return
	var target_open := 0.0 if docking_controller.is_docked() else 1.0
	if snap or delta <= 0.0:
		_clamp_open_factor = target_open
	else:
		_clamp_open_factor = move_toward(_clamp_open_factor, target_open, delta * 3.0)
	_docking_clamp_jaws.set_meta("jaws_open", _clamp_open_factor > 0.5)

	var x_mag := lerpf(2.55, 3.65, _clamp_open_factor)
	var rot_mag := lerpf(0.0, 0.45, _clamp_open_factor)
	for child in _docking_clamp_jaws.get_children():
		if not (child is Node3D):
			continue
		var jaw := child as Node3D
		if jaw.name.begins_with("Port"):
			jaw.position.x = -x_mag
			jaw.rotation.z = rot_mag
		elif jaw.name.begins_with("Stbd"):
			jaw.position.x = x_mag
			jaw.rotation.z = -rot_mag


func _refresh_telemetry_and_hud() -> void:
	last_telemetry = flight_model.build_snapshot()
	last_alignment = docking_controller.evaluate_alignment(
		flight_model.position_d,
		flight_model.orientation,
		flight_model.linear_velocity_sys,
		flight_model.angular_velocity_body,
		station_origin_d,
		station_frame,
		station_angle_rad
	)
	_update_diegetic_mfds()
	_update_stage3_displays()
	_update_nav_mfd()
	_update_canopy_vector_hud()
	if _pilot_seated and pilot_player != null and pilot_player.has_method("refresh_seated_hud"):
		pilot_player.call("refresh_seated_hud")


func _update_diegetic_mfds() -> void:
	if last_telemetry == null:
		return

	if _cockpit_mfd_label != null:
		var vel_b := last_telemetry.linear_velocity_body
		var fa_tag := "FA ON" if last_telemetry.flight_assist_enabled else "FA OFF"
		var rc_tag := "RC ACT" if last_telemetry.rotational_correction_active else ("RC STBY" if last_telemetry.rotational_correction_enabled else "RC OFF")
		if is_fsd_moving():
			_cockpit_mfd_label.text = "FLIGHT | %s\nSPD: %s\n%.1f km/s\nTHR: %d%%" % [
				supercruise.get_state_name(),
				StarSystemModelScript.format_light_speed(supercruise.speed_mps),
				supercruise.speed_mps / 1000.0,
				roundi(supercruise.throttle * 100.0),
			]
		else:
			_cockpit_mfd_label.text = (
				"FLIGHT | %s | %s\nSPD: %6.2f m/s\nVEL: (%+.1f, %+.1f, %+.1f)\nSTATE: %s"
				% [fa_tag, rc_tag, last_telemetry.speed_mps, vel_b.x, vel_b.y, vel_b.z, docking_controller.get_state_name()]
			)

	if _cockpit_dock_mfd_label != null and _station_parked:
		_cockpit_dock_mfd_label.text = "DOCKING | NO SIGNAL\nSTATION: %s" % (
			StarSystemModelScript.format_distance(
				flight_model.position_d.distance_to(station_origin_d)
			)
		)
	elif _cockpit_dock_mfd_label != null and last_alignment != null:
		var gate_str := "READY [K]" if last_alignment.can_dock else ("BAY RC" if last_alignment.in_bay_rc_zone else "OPEN SPACE")
		if docking_controller.is_docked():
			gate_str = "CLAMPED [K] UNDOCK"
		_cockpit_dock_mfd_label.text = (
			"DOCKING | %s\nDIST: %5.2f m | ATT: %4.1f deg\nREL V: %4.2f m/s | W: %4.2f\nGATE: %s"
			% [
				docking_controller.get_state_name(),
				last_alignment.position_error_m,
				last_alignment.attitude_error_deg,
				last_alignment.relative_speed_mps,
				last_alignment.relative_angular_speed_rad_s,
				gate_str,
			]
		)

	if _cockpit_sys_mfd_label != null:
		var grav_g := get_apparent_gravity_g_body().length()
		var cam_name := vanity_camera.get_active_view_name() if vanity_camera != null else "FIRST_PERSON"
		var target_str := combat_lockout.target_lock_id if not combat_lockout.target_lock_id.is_empty() else "NONE"
		_cockpit_sys_mfd_label.text = (
			"SYSTEMS | G: %.2fg\nCAM: %s\n%s\nTGT: %s"
			% [grav_g, cam_name, combat_lockout.get_lockout_status_text(), target_str]
		)


func _update_stage3_displays() -> void:
	if not _stage3_enabled:
		return

	for id in ship_module_nodes:
		var node := ship_module_nodes[id] as ShipModuleNodeScript
		if node != null:
			node.apply_state(ship_systems.get_module(id))

	var modules_text := ship_systems.format_mfd_modules()
	if _power_mfd_label != null:
		_power_mfd_label.text = "POWER | CAP %d%%\n%s\nTHRUST x%.2f" % [
			roundi(ship_systems.power.capacity_factor * 100.0),
			ship_systems.power.format_pips(),
			ship_systems.power.get_thrust_multiplier(),
		]
	if _thermal_mfd_label != null:
		_thermal_mfd_label.text = "%s\n%s" % [ship_systems.format_mfd_thermal(), modules_text]
	if _engineering_status_panel != null:
		_engineering_status_panel.text = "ENGINEERING STATUS\n%s" % modules_text

	if _silent_running_console != null:
		_silent_running_console.set(
			"prompt_text",
			"[F] Silent Running (%s)" % ("ON" if ship_systems.silent_running else "OFF")
		)


func _update_canopy_vector_hud() -> void:
	if _boresight_reticle != null:
		_boresight_reticle.visible = combat_lockout.is_combat_reticle_visible()

	if _prograde_marker == null or _retrograde_marker == null or last_telemetry == null:
		return

	if last_telemetry.speed_mps <= 0.25:
		_prograde_marker.visible = false
		_retrograde_marker.visible = false
		return

	var pro := last_telemetry.prograde_dir_body
	if pro.z < -0.15:
		_prograde_marker.visible = true
		_prograde_marker.position = _project_canopy_dir(pro)
	else:
		_prograde_marker.visible = false

	var retro := -pro
	if retro.z < -0.15:
		_retrograde_marker.visible = true
		_retrograde_marker.position = _project_canopy_dir(retro)
	else:
		_retrograde_marker.visible = false


func _project_canopy_dir(dir_body: Vector3) -> Vector3:
	var scale := CANOPY_HUD_DEPTH_M / maxf(-dir_body.z, 0.15)
	return Vector3(
		clampf(dir_body.x * scale, -2.1, 2.1),
		clampf(dir_body.y * scale, -0.45, 0.95),
		0.0
	)


# --- Stage 4a: star system, floating origin, and Supercruise -------------------------------------


func is_supercruising() -> bool:
	return supercruise != null and supercruise.is_cruising()


## True while the assisted drop is carrying the ship to the docking approach.
func is_station_glide() -> bool:
	return supercruise != null and supercruise.is_gliding()


## True while the FSD, not the thrusters, is moving the ship.
func is_fsd_moving() -> bool:
	return is_supercruising() or is_station_glide() or is_surface_glide()


## True while the FSD glide is carrying the ship down to a planetary surface (Stage 4b).
func is_surface_glide() -> bool:
	return supercruise != null and supercruise.is_surface_gliding()


## Stage 4b hook: handles landed / gliding steps. Returns true when it consumed the step.
func _step_surface_mode(_delta: float, _station_basis_sys: Basis) -> bool:
	return false


## Heliocentric ship position (pad position while docked).
func get_ship_system_position_d() -> Vector3dScript:
	if star_system == null:
		return flight_model.position_d.duplicate()
	return instance_frame.local_to_system(star_system, flight_model.position_d)


## Heliocentric position of any World3D point, resolved through the pinned grid in 64-bit.
func world_to_system_d(world_point: Vector3) -> Vector3dScript:
	var rel := world_point - world_offset
	if docking_controller.is_docked():
		return star_system.get_position(StarSystemModelScript.STATION).add(
			Vector3dScript.from_vector3(_get_sky_basis().inverse() * rel)
		)
	return get_ship_system_position_d().add(
		Vector3dScript.from_vector3(flight_model.orientation * rel)
	)


## Toggles charge -> cruise -> drop. Returns true if the request was accepted.
func toggle_supercruise() -> bool:
	if supercruise == null:
		return false
	var ok := false
	if supercruise.is_cruising():
		ok = supercruise.request_drop(star_system)
	elif supercruise.state == SupercruiseModelScript.State.CHARGING:
		supercruise.cancel_charge()
		ok = true
	elif docking_controller.state != DockingControllerScript.DockingState.FREE_FLIGHT:
		supercruise.last_message = "UNDOCK FIRST"
	elif not _pilot_seated:
		supercruise.last_message = "PILOT NOT SEATED"
	else:
		ok = supercruise.request_engage(
			star_system, get_ship_system_position_d(), _get_heading_d()
		)
		if ok:
			_close_aft_airlock_hatch()
	_update_hatch_interlock()
	_refresh_telemetry_and_hud()
	return ok


func cycle_nav_target() -> String:
	nav_target_id = star_system.get_next_target(nav_target_id)
	_eta_refresh_s = 0.0
	_update_nav_eta(0.0)
	_refresh_telemetry_and_hud()
	return nav_target_id


func set_nav_target(body_id: String) -> void:
	nav_target_id = body_id
	_eta_refresh_s = 0.0
	_update_nav_eta(0.0)


func set_cruise_throttle(value: float) -> void:
	if supercruise != null:
		supercruise.set_throttle(value)


func adjust_cruise_throttle(delta_throttle: float) -> void:
	if is_supercruising():
		supercruise.set_throttle(supercruise.throttle + delta_throttle)


func is_station_parked() -> bool:
	return _station_parked


func get_system_frame_text(world_point: Vector3) -> String:
	if star_system == null:
		return ""
	return "SystemFrame: %s" % StarSystemModelScript.format_system_position(
		world_to_system_d(world_point)
	)


func get_nav_text() -> String:
	if star_system == null:
		return ""
	return "Target: %s | %s | ETA %s" % [
		star_system.get_body(nav_target_id).display_name,
		StarSystemModelScript.format_distance(
			star_system.get_altitude(nav_target_id, get_ship_system_position_d())
		),
		get_nav_eta_text(),
	]


func get_nav_eta_s() -> float:
	return _nav_eta_s


func get_nav_eta_text() -> String:
	return StarSystemModelScript.format_eta(_nav_eta_s)


## Cruise ETA replays the speed curve; normal-space ETA is distance over closing speed.
func _update_nav_eta(delta: float) -> void:
	_eta_refresh_s -= delta
	_nav_eta_s = maxf(_nav_eta_s - delta, 0.0)
	if _eta_refresh_s > 0.0:
		return
	_eta_refresh_s = ETA_REFRESH_S
	if is_supercruising():
		_nav_eta_s = supercruise.estimate_eta_s(star_system, nav_target_id, _get_heading_d())
		return
	_nav_eta_s = INF
	if not docking_controller.is_free_flying() or is_fsd_moving():
		return
	var to_target := instance_frame.body_to_local(star_system, nav_target_id).sub(
		flight_model.position_d
	)
	var frame_v := instance_frame.get_origin_velocity_d(star_system).sub(
		star_system.get_velocity(nav_target_id)
	)
	var closing := frame_v.add(
		Vector3dScript.from_vector3(flight_model.linear_velocity_sys)
	).dot(to_target.normalized())
	if closing > 1.0:
		_nav_eta_s = (
			to_target.length() - star_system.get_body(nav_target_id).radius_m
		) / closing


func get_supercruise_text() -> String:
	if star_system == null:
		return ""
	var text := supercruise.get_state_name()
	if is_supercruising():
		text += " %s | Cap %s (%s)%s | THR %d%%" % [
			StarSystemModelScript.format_light_speed(supercruise.speed_mps),
			StarSystemModelScript.format_light_speed(supercruise.cap_mps),
			star_system.get_body(supercruise.cap_body_id).display_name,
			" BRAKING" if supercruise.well_braking else "",
			roundi(supercruise.throttle * 100.0),
		]
		if not supercruise.find_drop_assist(star_system).is_empty():
			text += " | STATION DROP [B]"
		elif supercruise.get_drop_block_reason(star_system).is_empty():
			text += " | DROP READY [B]"
	elif is_surface_glide():
		text += " %s" % StarSystemModelScript.format_light_speed(supercruise.speed_mps)
	elif is_station_glide():
		text += " %s" % StarSystemModelScript.format_distance(supercruise.rel_pos_d.length())
	else:
		if supercruise.state == SupercruiseModelScript.State.CHARGING:
			text += " %d%%" % roundi(
				supercruise.charge_s / SupercruiseModelScript.CHARGE_TIME_S * 100.0
			)
		var well := SupercruiseModelScript.compute_cap(star_system, get_ship_system_position_d())
		text += " | Cap %s (%s)" % [
			StarSystemModelScript.format_light_speed(well.speed_mps),
			star_system.get_body(well.body_id).display_name,
		]
	if not supercruise.last_message.is_empty():
		text += " | %s" % supercruise.last_message
	return text


func _get_heading_d() -> Vector3dScript:
	return Vector3dScript.from_vector3(-flight_model.orientation.z).normalized()


func _get_flight_input(test_cmd: Vector3, player_cmd: Vector3) -> Vector3:
	return test_cmd if _has_test_override else player_cmd


## Rotation taking SystemFrame axes into World3D axes.
func _get_sky_basis() -> Basis:
	if docking_controller.is_docked():
		return DockingControllerScript.compute_station_basis(
			station_frame.spin_axis, station_angle_rad
		).inverse()
	return flight_model.orientation.inverse()


## Advances the ephemeris, then rebases both floating origins before any physics this tick.
func _begin_star_system_step(delta: float) -> void:
	star_system.advance(delta)
	_rebase_world_origin()
	if docking_controller.is_docked():
		if instance_frame.offset_d.length_squared() > 0.0:
			instance_frame.anchor_to_body(StarSystemModelScript.STATION, Vector3dScript.zero())
	elif not is_fsd_moving() and instance_frame.needs_rebase(flight_model.position_d):
		var before := get_ship_system_position_d()
		instance_frame.rebase(flight_model.position_d)
		flight_model.position_d = Vector3dScript.zero()
		_record_frame_change(before)
	_sync_station_origin()


func _finish_star_system_step(delta: float) -> void:
	if not is_supercruising():
		var before := get_ship_system_position_d()
		var event := supercruise.step_idle(
			delta,
			star_system,
			before,
			instance_frame.get_origin_velocity_d(star_system).add(
				Vector3dScript.from_vector3(flight_model.linear_velocity_sys)
			),
			_get_heading_d()
		)
		if event == SupercruiseModelScript.StepEvent.ENGAGED:
			# FSD compression takes over translation; the frame now tracks the ship itself.
			flight_model.reset_state(
				Vector3dScript.zero(),
				flight_model.orientation,
				Vector3.ZERO,
				flight_model.angular_velocity_body
			)
			_anchor_instance_to_cruise()
			_record_frame_change(before)
	_update_nav_eta(delta)
	_update_hatch_interlock()
	_update_sky()


func _step_supercruise(delta: float, station_basis_sys: Basis) -> void:
	var lin := _get_flight_input(_test_linear_cmd, _player_linear_cmd)
	supercruise.set_throttle(
		supercruise.throttle - lin.z * SupercruiseModelScript.THROTTLE_RATE * delta
	)
	flight_model.step_attitude(
		_get_flight_input(_test_angular_cmd, _player_angular_cmd), delta
	)
	var heading := _get_heading_d()
	var event := supercruise.step_cruise(delta, star_system, heading)
	_anchor_instance_to_cruise()
	if event != SupercruiseModelScript.StepEvent.NONE:
		_complete_drop(heading)
	_apply_undocked_world_transforms(station_basis_sys)


func _anchor_instance_to_cruise() -> void:
	instance_frame.anchor_to_body(supercruise.soi_body_id, supercruise.rel_pos_d)
	flight_model.position_d = Vector3dScript.zero()
	_sync_station_origin()


## Carries the ship to the docking approach. Flight state stays at rest in the station frame throughout.
func _step_station_glide(delta: float, station_basis_sys: Basis) -> void:
	var basis := supercruise.step_glide(delta)
	_anchor_instance_to_cruise()
	flight_model.reset_state(Vector3dScript.zero(), basis, Vector3.ZERO, Vector3.ZERO)
	_apply_undocked_world_transforms(station_basis_sys)


## Leaves the ship at rest in a co-moving frame: beside the station, or on a free-fall parking orbit.
func _complete_drop(heading: Vector3dScript) -> void:
	var before := get_ship_system_position_d()
	var body_id := supercruise.soi_body_id
	supercruise.set_glide_attitude(flight_model.orientation)
	if body_id != StarSystemModelScript.STATION:
		instance_frame.anchor_to_parking_orbit(
			star_system, body_id, supercruise.rel_pos_d, heading
		)
	flight_model.reset_state(
		Vector3dScript.zero(),
		flight_model.orientation,
		Vector3.ZERO,
		flight_model.angular_velocity_body
	)
	_sync_station_origin()
	_record_frame_change(before)


func _record_frame_change(before: Vector3dScript) -> void:
	max_frame_change_error_m = maxf(
		max_frame_change_error_m, get_ship_system_position_d().distance_to(before)
	)


func _sync_station_origin() -> void:
	if not star_system.has_body(StarSystemModelScript.STATION):
		station_origin_d = _no_station_origin_d
		return
	station_origin_d = instance_frame.body_to_local(star_system, StarSystemModelScript.STATION)


## Keeps the ship above the Stage 4a placeholder bodies until Stage 4b adds terrain.
func _guard_body_floor() -> void:
	if star_system == null:
		return
	var id := star_system.find_floor_violation(get_ship_system_position_d())
	if id.is_empty():
		return
	var center := instance_frame.body_to_local(star_system, id)
	var up := flight_model.position_d.sub(center).normalized()
	flight_model.position_d = center.add(
		up.mul_scalar(star_system.get_body(id).get_floor_radius())
	)
	var up_local := up.to_vector3()
	var inward := minf(flight_model.linear_velocity_sys.dot(up_local), 0.0)
	flight_model.linear_velocity_sys -= up_local * inward


## Freezes the distant StationGrid out of the way. Returns true while parked.
func _update_station_parking() -> bool:
	if star_system == null:
		return false
	var parked := (
		flight_model.position_d.distance_to(station_origin_d) > STATION_RENDER_RANGE_M
	)
	if parked != _station_parked:
		_station_parked = parked
		station_grid.visible = not parked
		if parked:
			station_grid.transform = Transform3D(Basis.IDENTITY, STATION_PARK_POSITION)
		station_grid.reset_physics_interpolation()
	return parked


## Re-centers World3D on an EVA player; atomic, before the physics step, velocities untouched.
func _rebase_world_origin() -> void:
	if pilot_player == null:
		return
	var player_world := pilot_player.global_position
	var rel := player_world - world_offset
	var next_offset := world_offset
	if world_offset != Vector3.ZERO and rel.length() < WORLD_REBASE_RETURN_M:
		next_offset = Vector3.ZERO
	elif player_world.length() > WORLD_REBASE_M:
		next_offset = -rel
	if next_offset == world_offset:
		return

	var was_centered := world_offset == Vector3.ZERO
	var docked := docking_controller.is_docked()
	if docked and was_centered and spoke_tram != null:
		spoke_tram.call("set_grid_isolated", true)
	var shift := next_offset - world_offset
	world_offset = next_offset
	world_rebase_count += 1
	pilot_player.global_position = player_world + shift
	_system_grid.position = world_offset
	var pinned := station_grid if docked else shuttle_grid
	pinned.transform = Transform3D(Basis.IDENTITY, world_offset)
	if not docked:
		# The free StationGrid is re-posed from 64-bit state later this step; keep it consistent now.
		if not _station_parked:
			station_grid.position += shift
	for node in [pilot_player, _system_grid, station_grid, shuttle_grid]:
		node.reset_physics_interpolation()
		node.force_update_transform()
	if docked and world_offset == Vector3.ZERO and spoke_tram != null:
		spoke_tram.call("set_grid_isolated", false)


func _update_hatch_interlock() -> void:
	if _hatch_console != null:
		_hatch_console.set("enabled", not supercruise.is_hatch_locked())


func _update_sky() -> void:
	var ship_pos := get_ship_system_position_d()
	var light_dir := ship_pos.sub(
		star_system.get_position(StarSystemModelScript.STAR)
	).normalized().to_vector3()
	var up := Vector3.UP if absf(light_dir.y) < 0.99 else Vector3.RIGHT
	_base_sun_basis = Basis.looking_at(light_dir, up)
	var sky_basis := _get_sky_basis()
	if sun_light != null:
		sun_light.global_basis = (sky_basis * _base_sun_basis).orthonormalized()

	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var cam_world := cam.global_position if cam != null else world_offset
	celestial_view.update_view(
		cam_world,
		world_to_system_d(cam_world),
		sky_basis,
		_station_parked,
		_pilot_seated,
		nav_target_id,
		get_nav_eta_text()
	)


func _update_nav_mfd() -> void:
	if _nav_mfd_label == null:
		return
	var ship_pos := get_ship_system_position_d()
	var well := SupercruiseModelScript.compute_cap(star_system, ship_pos)
	var lines := PackedStringArray([
		"NAV | %s" % supercruise.get_state_name(),
		"TGT %s: %s" % [
			star_system.get_body(nav_target_id).display_name,
			StarSystemModelScript.format_distance(star_system.get_altitude(nav_target_id, ship_pos)),
		],
		"ETA %s" % get_nav_eta_text(),
		"SPD %s | THR %d%%" % [
			StarSystemModelScript.format_light_speed(get_speed_mps()),
			roundi(supercruise.throttle * 100.0),
		],
		"CAP %s (%s)" % [
			StarSystemModelScript.format_light_speed(well.speed_mps),
			star_system.get_body(well.body_id).display_name,
		],
		"SYS " + StarSystemModelScript.format_system_position(ship_pos),
	])
	if not supercruise.last_message.is_empty():
		lines.append(supercruise.last_message)
	_nav_mfd_label.text = "\n".join(lines)
