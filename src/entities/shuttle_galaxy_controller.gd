class_name ShuttleGalaxyController
extends "res://src/entities/shuttle_surface_controller.gd"
## Stage 5 shuttle: fuel tank, hyperspace jumps between procedural SystemFrames, and corona fuel scooping.

const GalaxyModelScript := preload("res://src/core/galaxy/galaxy_model.gd")
const StarRecordScript := preload("res://src/core/galaxy/star_record.gd")
const SystemBuilderScript := preload("res://src/core/galaxy/system_builder.gd")
const FuelModelScript := preload("res://src/core/systems/fuel_model.gd")
const CoronaModelScript := preload("res://src/core/systems/corona_model.gd")
const JumpDriveModelScript := preload("res://src/core/flight/jump_drive_model.gd")
const HyperspaceViewScript := preload("res://src/entities/hyperspace_view.gd")
const SrvDeploymentModelScript := preload("res://src/core/srv/srv_deployment_model.gd")

signal system_changed(index: int)

const MOON_MASS_LOCK_M := 5000.0

var galaxy: GalaxyModelScript = null
var fuel: FuelModelScript = null
var corona: CoronaModelScript = null
var jump: JumpDriveModelScript = null
var hyperspace_view: HyperspaceViewScript = null
var jumps_completed: int = 0

var _fuel_mfd: Label3D = null


func setup_stage5(
	p_galaxy: GalaxyModelScript, p_view: HyperspaceViewScript, p_fuel_mfd: Label3D
) -> void:
	galaxy = p_galaxy
	hyperspace_view = p_view
	_fuel_mfd = p_fuel_mfd
	fuel = FuelModelScript.new()
	corona = CoronaModelScript.new()
	jump = JumpDriveModelScript.new()
	_refresh_telemetry_and_hud()


# --- Queries -------------------------------------------------------------------------------------


func is_in_hyperspace() -> bool:
	return jump != null and jump.is_in_tunnel()


func get_star_altitude_m() -> float:
	var star := star_system.get_body(StarSystemModelScript.STAR)
	return star_system.get_distance_to(star.body_id, get_ship_system_position_d()) - star.get_exclusion_radius()


## "" when a jump to the next hop may start or continue.
func get_jump_block_reason() -> String:
	var hop := galaxy.get_next_hop()
	if hop == null:
		return "NO ROUTE PLOTTED"
	if not is_supercruising():
		if docking_controller.state != DockingControllerScript.DockingState.FREE_FLIGHT:
			return "UNDOCK FIRST"
		if landing.is_grounded():
			return "LIFT OFF FIRST"
		if is_fsd_moving():
			return "GLIDE IN PROGRESS"
		if supercruise.state == SupercruiseModelScript.State.COOLDOWN:
			return "FSD COOLDOWN"
		var block := supercruise.get_engage_block_reason(
			star_system, get_ship_system_position_d(), _get_heading_d()
		)
		if not block.is_empty():
			return block
	if srv.deployment.state != SrvDeploymentModelScript.State.STOWED:
		return "RECOVER SRV FIRST"
	if not _pilot_seated and not jump.is_active():
		return "PILOT NOT SEATED"
	return fuel.get_jump_block_reason(galaxy.get_distance_ly(hop.index))


func get_fuel_text() -> String:
	if fuel == null:
		return ""
	var text := "Fuel: %.2f / %.0f t (%d%%) | Range %.1f ly" % [
		fuel.fuel_t, fuel.capacity_t, roundi(fuel.get_percent()), fuel.get_jump_range()
	]
	if corona.scooping:
		text += " | SCOOPING %.3f t/s" % corona.scoop_rate_t_s
	if corona.depth > 0.0:
		text += " | CORONA %d%%" % roundi(corona.depth * 100.0)
	return text


func get_jump_text() -> String:
	if galaxy == null:
		return ""
	var current := galaxy.get_current()
	var text := "System: %s (%s)" % [current.display_name, current.get_class_label()]
	if not current.is_scoopable():
		text += " NO SCOOP"
	var hop := galaxy.get_next_hop()
	if hop != null:
		text += " | Next: %s %.1f ly (%d hops)" % [
			hop.display_name, galaxy.get_distance_ly(hop.index), galaxy.route.size() - 1
		]
	text += " | %s" % jump.get_state_name()
	if jump.state == JumpDriveModelScript.State.COUNTDOWN:
		text += " %.1f" % (JumpDriveModelScript.COUNTDOWN_TIME_S - jump.timer_s)
	if not jump.last_message.is_empty():
		text += " | %s" % jump.last_message
	return text


func get_extra_hud_rows(_aboard: bool) -> PackedStringArray:
	return PackedStringArray([get_fuel_text(), get_jump_text()])


# --- Commands ------------------------------------------------------------------------------------


func toggle_hyperspace_jump() -> bool:
	if jump.is_active():
		var cancelled := jump.cancel()
		_refresh_telemetry_and_hud()
		return cancelled
	var hop := galaxy.get_next_hop()
	var ok := jump.request(hop.index if hop != null else -1, get_jump_block_reason())
	if ok:
		_close_aft_airlock_hatch()
	_refresh_telemetry_and_hud()
	return ok


func plot_route(to_index: int) -> bool:
	if jump.is_active():
		jump.last_message = "DRIVE BUSY"
		return false
	var ok := galaxy.plot_route(to_index, fuel.get_max_range())
	jump.last_message = "" if ok else "NO ROUTE"
	_refresh_telemetry_and_hud()
	return ok


func toggle_supercruise() -> bool:
	if jump != null:
		if jump.is_active():
			supercruise.last_message = "JUMP IN PROGRESS"
			return false
		if not is_supercruising() and not is_surface_glide() and fuel.is_empty():
			supercruise.last_message = "NO FUEL"
			return false
	return super()


func request_dock() -> bool:
	if jump != null and jump.is_active():
		return false
	return super()


# --- Step overrides ------------------------------------------------------------------------------


func _step_supercruise(delta: float, station_basis_sys: Basis) -> void:
	if not is_in_hyperspace():
		super(delta, station_basis_sys)
		return
	flight_model.step_attitude(
		_get_flight_input(_test_angular_cmd, _player_angular_cmd) * 0.25, delta
	)
	_anchor_instance_to_cruise()
	_apply_undocked_world_transforms(station_basis_sys)


func _finish_star_system_step(delta: float) -> void:
	super(delta)
	if jump == null:
		return
	_step_fuel_and_corona(delta)
	_step_jump(delta)


func _step_fuel_and_corona(delta: float) -> void:
	var star := star_system.get_body(StarSystemModelScript.STAR)
	var cruising := is_supercruising() and not is_in_hyperspace()
	fuel.add(corona.step(
		delta,
		galaxy.get_current(),
		get_star_altitude_m(),
		SystemBuilderScript.get_corona_band_m(star),
		cruising,
		fuel.is_full()
	))
	if docking_controller.is_docked():
		_step_docked_refuel(delta)
	elif cruising:
		if not corona.scooping:
			fuel.step_cruise(delta)
		if fuel.is_empty():
			_force_fuel_drop()
	elif not is_fsd_moving():
		fuel.step_normal_space(delta)


func _step_docked_refuel(delta: float) -> void:
	fuel.step_refuel(delta)


func _force_fuel_drop() -> void:
	var heading := _get_heading_d()
	supercruise.force_drop(star_system)
	_complete_drop(heading)
	supercruise.last_message = "FUEL EXHAUSTED"


func _step_jump(delta: float) -> void:
	if not jump.is_active():
		_update_hyperspace_view(delta)
		return
	var block := "" if is_in_hyperspace() else get_jump_block_reason()
	var dot := galaxy.get_direction(jump.target_index).dot(_get_heading_d())
	if is_in_hyperspace():
		dot = 1.0
	match jump.step(delta, dot, block):
		JumpDriveModelScript.JumpEvent.ENTER_TUNNEL:
			_enter_hyperspace()
		JumpDriveModelScript.JumpEvent.SWAP_SYSTEM:
			_swap_system(jump.target_index)
		JumpDriveModelScript.JumpEvent.ARRIVED:
			jumps_completed += 1
			supercruise.last_message = ""
	_update_hyperspace_view(delta)
	_refresh_telemetry_and_hud()


func _enter_hyperspace() -> void:
	fuel.consume_jump(galaxy.get_distance_ly(jump.target_index))
	supercruise.cancel_charge()
	if not is_supercruising():
		supercruise.begin_cruise(
			star_system,
			get_ship_system_position_d(),
			instance_frame.get_origin_velocity_d(star_system).add(
				Vector3dScript.from_vector3(flight_model.linear_velocity_sys)
			)
		)
	flight_model.reset_state(
		Vector3dScript.zero(), flight_model.orientation, Vector3.ZERO, flight_model.angular_velocity_body
	)
	supercruise.set_throttle(0.0)
	_anchor_instance_to_cruise()


## Swaps SystemFrames mid-tunnel. ShuttleGrid, player, and World3D origin are untouched.
func _swap_system(index: int) -> void:
	var direction := galaxy.get_direction(index)
	bind_system(galaxy.arrive(index, star_system.time_s))
	var star := star_system.get_body(StarSystemModelScript.STAR)
	var pos := direction.mul_scalar(-SystemBuilderScript.get_arrival_radius_m(star))
	supercruise.begin_cruise(star_system, pos, star_system.get_velocity(star.body_id))
	supercruise.set_throttle(0.0)
	# Arrive facing the star along the jump line.
	var fwd := direction.to_vector3()
	var up := flight_model.orientation.y
	if absf(up.dot(fwd)) > 0.95:
		up = Vector3.UP if absf(fwd.y) < 0.9 else Vector3.RIGHT
	flight_model.reset_state(Vector3dScript.zero(), Basis.looking_at(fwd, up))
	_anchor_instance_to_cruise()
	_update_station_parking()
	_update_sky()
	system_changed.emit(index)


## Rebinds every per-system dependency to a new SystemFrame.
func bind_system(system: StarSystemModelScript) -> void:
	_prepare_system(system)
	star_system = system
	celestial_view.rebuild(system)
	nav_target_id = system.nav_targets[0] if not system.nav_targets.is_empty() else StarSystemModelScript.STAR
	_site_d = null
	_set_planet_grid_registered(false)
	collision.clear()
	radar_altitude_m = 0.0
	if not system.has_body(MOON):
		supercruise.surface_glide_body_id = ""
		terrain_view.set_terrain(null)
		return
	var moon := system.get_body(MOON)
	var record := galaxy.get_current().get_moon()
	terrain = PlanetTerrainScript.create(moon.radius_m, 1.0, record.terrain_seed)
	moon.has_terrain = true
	moon.mass_lock_altitude_m = MOON_MASS_LOCK_M
	supercruise.surface_glide_body_id = MOON
	terrain_view.set_terrain(terrain)
	collision.set_terrain(terrain)
	srv.set_body(terrain, moon.gm)


## Later-stage hook: add sites to a freshly built system before it goes live.
func _prepare_system(_system: StarSystemModelScript) -> void:
	pass


func _step_ship_systems(delta: float) -> void:
	if jump != null:
		ship_systems.external_heat_w += jump.get_heat_w() + corona.get_heat_w()
	super(delta)


func _update_hyperspace_view(delta: float) -> void:
	if hyperspace_view == null or not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	var cam_world := cam.global_position if cam != null else world_offset
	var tunnel := is_in_hyperspace()
	hyperspace_view.update_tunnel(
		tunnel, jump.get_tunnel_fraction(), Vector3.FORWARD, cam_world, delta
	)
	celestial_view.visible = not tunnel
	if tunnel:
		terrain_view.visible = false
	var hop := galaxy.get_next_hop()
	var show := hop != null and _pilot_seated and not tunnel
	var dir := Vector3.FORWARD
	var text := ""
	if show:
		dir = _get_sky_basis() * galaxy.get_direction(hop.index).to_vector3()
		text = "◇\n%s\n%.1f ly" % [hop.display_name, galaxy.get_distance_ly(hop.index)]
	hyperspace_view.update_marker(show, dir, cam_world, text)


func _update_nav_mfd() -> void:
	super()
	if _fuel_mfd == null:
		return
	var hop := galaxy.get_next_hop()
	_fuel_mfd.text = "FUEL %.2f t  RNG %.1f ly\n%s\nNEXT %s\nJUMP %s" % [
		fuel.fuel_t,
		fuel.get_jump_range(),
		"SCOOP %.3f t/s" % corona.scoop_rate_t_s if corona.scooping else "SCOOP IDLE",
		hop.display_name if hop != null else "--",
		jump.get_state_name(),
	]
