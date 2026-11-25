class_name ShuttleSurfaceController
extends "res://src/entities/shuttle_controller.gd"
## Stage 4b shuttle: orbital-to-surface descent, planetary gravity, landing gear and touchdown, PlanetGrid,
## terrain streaming, and the SRV bay on top of the Stage 4a controller.

const PlanetTerrainScript := preload("res://src/core/astro/planet_terrain.gd")
const SurfaceTransitionModelScript := preload("res://src/core/flight/surface_transition_model.gd")
const LandingModelScript := preload("res://src/core/flight/landing_model.gd")
const PlanetTerrainViewScript := preload("res://src/physics/planet_terrain_view.gd")
const PlanetCollisionScript := preload("res://src/physics/planet_collision.gd")
const ShuttleSurfaceBuilderScript := preload("res://src/physics/shuttle_surface_builder.gd")
const SrvControllerScript := preload("res://src/entities/srv_controller.gd")

const MOON := StarSystemModelScript.MOON
const PLANET_GRID_ID := "PlanetGrid"
const PLANET_GRID_HALF_EXTENT_M := 60000.0
const RESITE_DISTANCE_M := 5000.0
const CONTACT_CHECK_ALTITUDE_M := 60.0
const GROUND_FRICTION_RATE := 3.0

var terrain: PlanetTerrainScript = null
var surface: SurfaceTransitionModelScript = null
var landing: LandingModelScript = null
var srv: SrvControllerScript = null
var terrain_view: PlanetTerrainViewScript = null
var collision: PlanetCollisionScript = null
var planet_grid: PhysicsGridNodeScript = null
## Terrain altitude of the ship's lowest gear / belly plane, and vertical speed; valid in the surface frame.
var radar_altitude_m: float = 0.0
var vertical_speed_mps: float = 0.0
var last_impact_mps: float = 0.0

var _surface_refs: Dictionary = {}
var _site_d: Vector3dScript = null
var _site_basis: Basis = Basis.IDENTITY
var _planet_grid_registered: bool = false


func setup_stage4b(
	p_terrain: PlanetTerrainScript,
	p_view: PlanetTerrainViewScript,
	p_planet_grid: PhysicsGridNodeScript,
	p_collision: PlanetCollisionScript,
	p_srv: SrvControllerScript,
	p_refs: Dictionary
) -> void:
	terrain = p_terrain
	terrain_view = p_view
	planet_grid = p_planet_grid
	collision = p_collision
	srv = p_srv
	_surface_refs = p_refs
	surface = SurfaceTransitionModelScript.new()
	landing = LandingModelScript.new()
	var moon := star_system.get_body(MOON)
	moon.has_terrain = true
	moon.mass_lock_altitude_m = 5000.0
	supercruise.surface_glide_body_id = MOON
	_apply_gear_visuals()
	_set_landed_environment(false)
	_refresh_telemetry_and_hud()


# --- Queries -------------------------------------------------------------------------------------


func is_landed() -> bool:
	return landing != null and landing.is_landed()


## Normal space, fixed to the moon's surface (as opposed to a free-fall orbit).
func is_in_surface_frame() -> bool:
	return (
		landing != null
		and not docking_controller.is_docked()
		and not is_fsd_moving()
		and instance_frame.anchor_body_id == MOON
		and instance_frame.rail == null
	)


func is_near_moon() -> bool:
	return (
		landing != null
		and not docking_controller.is_docked()
		and instance_frame.anchor_body_id == MOON
	)


## Ship position relative to the moon's centre (exact while anchored to it).
func get_moon_relative_d() -> Vector3dScript:
	if instance_frame.anchor_body_id == MOON:
		return instance_frame.get_anchor_relative_origin(star_system).add(flight_model.position_d)
	if not star_system.has_body(MOON):
		return _no_station_origin_d
	return get_ship_system_position_d().sub(star_system.get_position(MOON))


func get_moon_gravity(rel: Vector3dScript) -> Vector3:
	return SurfaceTransitionModelScript.gravity_accel(rel, star_system.get_body(MOON).gm)


## Moon-relative position of a World3D point; only meaningful near the moon.
func world_to_moon_d(world_point: Vector3) -> Vector3dScript:
	return get_moon_relative_d().add(
		Vector3dScript.from_vector3(flight_model.orientation * (world_point - world_offset))
	)


func moon_to_world(rel: Vector3dScript) -> Vector3:
	return world_offset + flight_model.orientation.inverse() * rel.to_local_vector3(
		get_moon_relative_d()
	)


func get_site_d() -> Vector3dScript:
	return _site_d


func get_interior_apparent_accel_local() -> Vector3:
	if surface == null or not (is_surface_glide() or landing.is_grounded()):
		return super()
	return surface.compute_interior_accel(
		flight_model.orientation.inverse() * get_moon_gravity(get_moon_relative_d()),
		flight_model.last_linear_accel_body
	)


func get_apparent_gravity_g_body() -> Vector3:
	if surface == null or not (is_surface_glide() or landing.is_grounded()):
		return super()
	return get_interior_apparent_accel_local() / ShuttleFlightModelScript.STANDARD_GRAVITY


func get_flight_status_text() -> String:
	if is_landed():
		return "Flight: LANDED | [Space] Lift off"
	return super()


func get_surface_text() -> String:
	if not is_near_moon() and not is_landed():
		return ""
	var rel := get_moon_relative_d()
	if surface.phase == SurfaceTransitionModelScript.Phase.DEEP_SPACE and rel.length() > terrain.radius_m + 600000.0:
		return ""
	var up := rel.normalized()
	var text := "Surface: %s | Alt %s | VS %+.1f | Gear %s | %.2f, %.2f" % [
		surface.get_phase_name(),
		StarSystemModelScript.format_distance(maxf(_get_display_altitude(rel), 0.0)),
		vertical_speed_mps,
		landing.get_gear_name(),
		rad_to_deg(asin(clampf(up.y, -1.0, 1.0))),
		rad_to_deg(atan2(-up.z, up.x)),
	]
	if is_in_surface_frame() and instance_frame.get_surface_match_fraction() < 1.0:
		text += " | MATCHING SURFACE %d%%" % roundi(instance_frame.get_surface_match_fraction() * 100.0)
	if not landing.message.is_empty():
		text += " | %s" % landing.message
	return text


# --- Commands ------------------------------------------------------------------------------------


func toggle_landing_gear() -> bool:
	if docking_controller.is_docked() or is_fsd_moving():
		landing.message = "GEAR UNAVAILABLE"
		return false
	var ok := landing.toggle_gear()
	_refresh_telemetry_and_hud()
	return ok


func toggle_supercruise() -> bool:
	if is_surface_glide():
		_finish_glide()
		_refresh_telemetry_and_hud()
		return true
	if landing != null and landing.is_grounded():
		supercruise.last_message = "LIFT OFF FIRST"
		return false
	return super()


func request_dock() -> bool:
	var ok := super()
	if ok and landing != null:
		landing.retract_gear()
	return ok


# --- Step overrides ------------------------------------------------------------------------------


func _begin_star_system_step(delta: float) -> void:
	var prev_offset := world_offset
	super(delta)
	if landing == null:
		return
	landing.step_gear(delta)
	_apply_gear_visuals()
	if is_near_moon() and not is_fsd_moving():
		if (
			instance_frame.rail != null
			and get_moon_relative_d().length()
			< terrain.radius_m + SurfaceTransitionModelScript.SURFACE_FRAME_ALTITUDE_M
		):
			var before := get_ship_system_position_d()
			instance_frame.begin_surface_match(
				star_system, SurfaceTransitionModelScript.SURFACE_MATCH_TIME_S
			)
			_record_frame_change(before)
		instance_frame.step_surface_match(delta)
		_sync_station_origin()
	flight_model.external_accel_sys = Vector3.ZERO
	if is_in_surface_frame() and not landing.is_grounded():
		flight_model.external_accel_sys = (
			get_moon_gravity(get_moon_relative_d()) * instance_frame.get_surface_match_fraction()
		)
	if world_offset != prev_offset:
		_pose_planet_grid()
		planet_grid.reset_physics_interpolation()
		planet_grid.force_update_transform()
		srv.reset_interpolation()


func _step_surface_mode(delta: float, station_basis_sys: Basis) -> bool:
	if landing == null:
		return false
	if is_surface_glide():
		_step_glide(delta)
		_apply_undocked_world_transforms(station_basis_sys)
		return true
	if not landing.is_grounded():
		return false
	var heave := _get_flight_input(_test_linear_cmd, _player_linear_cmd).y
	if landing.try_lift_off(heave, _pilot_seated, srv.deployment.is_lift_moving()):
		_lift_off()
		return false
	if not landing.is_landed():
		var pose := landing.step_settle(delta)
		_place_ship(pose.position_d, pose.basis)
		if landing.is_landed():
			_complete_touchdown()
	else:
		var rest := landing.step_settle(0.0)
		_place_ship(rest.position_d, rest.basis)
	_apply_undocked_world_transforms(station_basis_sys)
	return true


func _step_glide(delta: float) -> void:
	flight_model.step_attitude(
		_get_flight_input(_test_angular_cmd, _player_angular_cmd), delta
	)
	var out := surface.step_glide(delta, supercruise.rel_pos_d, _get_heading_d(), terrain)
	supercruise.rel_pos_d = out[1]
	supercruise.speed_mps = surface.glide_speed_mps
	_anchor_instance_to_cruise()
	if out[0] == SurfaceTransitionModelScript.GlideEvent.COMPLETE:
		_finish_glide()
	elif out[0] == SurfaceTransitionModelScript.GlideEvent.ABORTED:
		supercruise.abort_surface_glide(star_system)


## Hands the glide's velocity to the flight model in the surface frame.
func _finish_glide() -> void:
	var before := get_ship_system_position_d()
	var velocity := surface.get_exit_velocity()
	supercruise.end_surface_glide()
	instance_frame.anchor_to_body(MOON, supercruise.rel_pos_d)
	flight_model.reset_state(
		Vector3dScript.zero(), flight_model.orientation, velocity, flight_model.angular_velocity_body
	)
	_sync_station_origin()
	_record_frame_change(before)


func _complete_drop(heading: Vector3dScript) -> void:
	if landing == null:
		super(heading)
		return
	if is_surface_glide():
		surface.begin_glide(terrain.altitude_approx(supercruise.rel_pos_d))
		_close_aft_airlock_hatch()
		return
	var low := (
		supercruise.soi_body_id == MOON
		and supercruise.rel_pos_d.length()
		< terrain.radius_m + SurfaceTransitionModelScript.SURFACE_FRAME_ALTITUDE_M
	)
	if not low:
		super(heading)
		return
	# Too low for a parking orbit: drop straight into the surface frame.
	var before := get_ship_system_position_d()
	instance_frame.anchor_to_body(MOON, supercruise.rel_pos_d)
	flight_model.reset_state(
		Vector3dScript.zero(),
		flight_model.orientation,
		Vector3.ZERO,
		flight_model.angular_velocity_body
	)
	_sync_station_origin()
	_record_frame_change(before)


func _guard_body_floor() -> void:
	super()
	if not is_in_surface_frame():
		return
	var rel := get_moon_relative_d()
	var ground := terrain.sample(rel)
	if ground.altitude_m > CONTACT_CHECK_ALTITUDE_M:
		return
	var contact := landing.evaluate_contact(rel, flight_model.orientation, terrain)
	if not contact.touching:
		return
	if landing.can_touch_down():
		var reason := landing.get_touchdown_block_reason(
			contact, rel, flight_model.orientation, flight_model.linear_velocity_sys, terrain
		)
		if reason.is_empty() and instance_frame.get_surface_match_fraction() >= 1.0:
			landing.begin_settle(rel, flight_model.orientation, terrain)
			flight_model.linear_velocity_sys = Vector3.ZERO
			flight_model.angular_velocity_body = Vector3.ZERO
			return
		landing.message = reason
	flight_model.position_d = flight_model.position_d.add(
		Vector3dScript.from_vector3(contact.normal * contact.depth_m)
	)
	var impact := -flight_model.linear_velocity_sys.dot(contact.normal)
	if impact > 0.0:
		last_impact_mps = impact
		flight_model.apply_collision_impulse(
			contact.normal, Vector3.ZERO, LandingModelScript.RESTITUTION
		)
		var damage := LandingModelScript.compute_impact_damage(impact)
		if damage > 0.0:
			ship_systems.damage_module("reactor_core", damage)
	var normal_part := contact.normal * flight_model.linear_velocity_sys.dot(contact.normal)
	var slide := flight_model.linear_velocity_sys - normal_part
	flight_model.linear_velocity_sys = normal_part + slide * exp(-GROUND_FRICTION_RATE / 60.0)


func _place_ship(rel: Vector3dScript, basis: Basis) -> void:
	flight_model.reset_state(
		rel.sub(instance_frame.get_anchor_relative_origin(star_system)), basis
	)


func _complete_touchdown() -> void:
	_resite()
	grid_manager.register_grid_node(shuttle_grid, planet_grid)
	shuttle_grid.is_locked_to_parent = true
	_set_landed_environment(true)


func _lift_off() -> void:
	flight_model.linear_velocity_sys = flight_model.orientation.y * LandingModelScript.LIFTOFF_SPEED_MPS
	_close_aft_airlock_hatch()
	shuttle_grid.is_locked_to_parent = false
	grid_manager.register_grid_node(shuttle_grid, null)
	_set_landed_environment(false)


func _set_landed_environment(landed: bool) -> void:
	ShuttleSurfaceBuilderScript.set_ramp_deployed(_surface_refs["ramp"], landed)
	if not landed:
		collision.clear()


func _apply_gear_visuals() -> void:
	for leg in _surface_refs["gear_legs"]:
		ShuttleSurfaceBuilderScript.set_leg_extension(leg, landing.gear_extension)


func _apply_docked_world_transforms(station_basis_sys: Basis) -> void:
	super(station_basis_sys)
	_set_planet_grid_registered(false)


func _apply_undocked_world_transforms(station_basis_sys: Basis) -> void:
	super(station_basis_sys)
	if landing == null:
		return
	if is_in_surface_frame():
		if not landing.is_grounded() and (
			_site_d == null
			or not _planet_grid_registered
			or get_moon_relative_d().distance_to(_site_d) > RESITE_DISTANCE_M
		):
			_resite()
		_set_planet_grid_registered(true)
		_pose_planet_grid()
	else:
		_set_planet_grid_registered(false)


## Moves the PlanetGrid origin to the terrain directly below the ship.
func _resite() -> void:
	var rel := get_moon_relative_d()
	var ground := terrain.sample(rel)
	_site_d = rel.normalized().mul_scalar(ground.radius_m)
	var up := ground.up
	var north := Vector3.UP if absf(up.y) < 0.9 else Vector3.RIGHT
	var east := north.cross(up).normalized()
	_site_basis = Basis(east, up, east.cross(up)).orthonormalized()
	collision.set_site(_site_d, _site_basis)
	var frame := planet_grid.get_frame()
	frame.planet_gm = star_system.get_body(MOON).gm
	frame.planet_center_local = _site_basis.inverse() * _site_d.negated().to_vector3()
	_pose_planet_grid()


func _pose_planet_grid() -> void:
	if _site_d == null or not is_near_moon():
		return
	var inv := flight_model.orientation.inverse()
	planet_grid.transform = Transform3D(
		(inv * _site_basis).orthonormalized(),
		world_offset + inv * _site_d.to_local_vector3(get_moon_relative_d())
	)


func _set_planet_grid_registered(on: bool) -> void:
	if landing == null or on == _planet_grid_registered:
		return
	_planet_grid_registered = on
	if on:
		grid_manager.register_grid_node(planet_grid, _system_grid)
	else:
		if grid_manager.get_active_grid_id() == PLANET_GRID_ID:
			grid_manager.set_active_grid("SystemFrame")
		grid_manager.unregister_grid_node(PLANET_GRID_ID)


func _finish_star_system_step(delta: float) -> void:
	if landing == null:
		super(delta)
		return
	var rel := get_moon_relative_d()
	var was_surface := surface.phase == SurfaceTransitionModelScript.Phase.SURFACE_FLIGHT
	surface.update_phase(
		rel.length() - terrain.radius_m,
		is_supercruising(),
		is_surface_glide(),
		is_in_surface_frame(),
		landing.is_grounded()
	)
	if not was_surface and surface.phase == SurfaceTransitionModelScript.Phase.SURFACE_FLIGHT:
		_close_aft_airlock_hatch()
	vertical_speed_mps = 0.0
	if is_in_surface_frame():
		vertical_speed_mps = flight_model.linear_velocity_sys.dot(rel.normalized().to_vector3())
		radar_altitude_m = terrain.altitude(rel) + (
			LandingModelScript.PAD_Y_M if landing.is_gear_down() else LandingModelScript.BELLY_Y_M
		)
	elif is_surface_glide():
		vertical_speed_mps = surface.glide_speed_mps * surface.glide_direction.dot(rel.normalized())
	if is_landed() and pilot_player != null:
		collision.update_focus(world_to_moon_d(pilot_player.global_position))
	srv.ship_apparent_accel = get_interior_apparent_accel_local()
	srv.step(
		delta, rel, flight_model.orientation, world_offset, is_near_moon(), is_landed()
	)
	super(delta)


func _update_hatch_interlock() -> void:
	super()
	if landing == null or _hatch_console == null:
		return
	if is_in_surface_frame() and not is_landed():
		_hatch_console.set("enabled", false)


func _update_sky() -> void:
	super()
	if terrain_view == null or not star_system.has_body(MOON):
		return
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var cam_world := cam.global_position if cam != null else world_offset
	var cam_rel: Vector3dScript
	if is_near_moon():
		cam_rel = world_to_moon_d(cam_world)
	else:
		cam_rel = world_to_system_d(cam_world).sub(star_system.get_position(MOON))
	terrain_view.update_view(cam_rel, _get_sky_basis(), cam_world)
	if terrain_view.is_ready_to_show():
		celestial_view.get_proxy(MOON).visible = false


func _get_display_altitude(rel: Vector3dScript) -> float:
	if is_in_surface_frame():
		return radar_altitude_m
	if is_surface_glide():
		return surface.glide_altitude_m
	return rel.length() - terrain.radius_m


func _update_nav_mfd() -> void:
	super()
	if landing == null:
		return
	var label := _surface_refs["surface_mfd"] as Label3D
	var lines := PackedStringArray(["SURFACE | %s" % surface.get_phase_name()])
	if is_near_moon():
		var rel := get_moon_relative_d()
		var up := rel.normalized().to_vector3()
		var v := flight_model.linear_velocity_sys
		lines.append("ALT %s" % StarSystemModelScript.format_distance(maxf(_get_display_altitude(rel), 0.0)))
		lines.append("VS %+.1f  HS %.1f" % [vertical_speed_mps, (v - up * v.dot(up)).length()])
		lines.append("TILT %.0f  G %.2f" % [
			rad_to_deg(flight_model.orientation.y.angle_to(up)), get_apparent_gravity_g_body().length()
		])
	lines.append("GEAR %s [L]" % landing.get_gear_name())
	lines.append("SRV %s" % srv.deployment.get_state_name())
	if not landing.message.is_empty():
		lines.append(landing.message)
	label.text = "\n".join(lines)


func _update_diegetic_mfds() -> void:
	super()
	if is_landed() and _cockpit_mfd_label != null:
		_cockpit_mfd_label.text = "FLIGHT | LANDED\nSPD:   0.00 m/s\nHEAVE UP TO LIFT OFF"
