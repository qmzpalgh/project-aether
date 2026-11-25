class_name SurfacePlayerController
extends "res://src/entities/player_controller.gd"
## Stage 4b player: planetary walking plus the SRV driver's seat, gunner monitor, and surface HUD rows.

const ShuttleSurfaceControllerScript := preload("res://src/entities/shuttle_surface_controller.gd")
const SrvControllerScript := preload("res://src/entities/srv_controller.gd")
const SrvModelScript := preload("res://src/core/srv/srv_model.gd")
const SrvTurretModelScript := preload("res://src/core/srv/srv_turret_model.gd")
const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const SRV_GRID_ID := "SRVGrid"
const PLANET_GRID_ID := "PlanetGrid"
const LAYER_PLANET_SURFACE := 256
const LAYER_SRV_HULL := 512
const FEET_OFFSET_M := 0.875
const TERRAIN_RESCUE_DEPTH_M := 0.3
const ALIGHT_OFFSETS: Array[Vector3] = [
	Vector3(-2.2, 0.0, 0.0),
	Vector3(2.2, 0.0, 0.0),
	Vector3(0.0, 0.0, 3.2),
	Vector3(0.0, 0.0, -3.2),
]

var surface_shuttle: ShuttleSurfaceControllerScript = null
var srv: SrvControllerScript = null

var _in_srv: bool = false
var _srv_exit_stowed: bool = false
var _cargo_stand: Node3D = null


func _init() -> void:
	super()
	_world_mask = MASK_WORLD_SOLIDS | LAYER_PLANET_SURFACE | LAYER_SRV_HULL
	collision_mask = _world_mask


func setup_stage4b(
	p_shuttle: ShuttleSurfaceControllerScript, p_srv: SrvControllerScript, p_cargo_stand: Node3D
) -> void:
	surface_shuttle = p_shuttle
	srv = p_srv
	_cargo_stand = p_cargo_stand
	_push_hud_snapshot()


func is_in_srv() -> bool:
	return _in_srv


func _physics_process(delta: float) -> void:
	super(delta)
	if srv == null:
		return
	if seat_transition.is_standing():
		_rescue_from_below_terrain()
		_update_srv_prompts()


## Begins the continuous transition into the SRV driver's seat (from the cargo deck or the surface).
func enter_srv_seat() -> bool:
	if srv == null or not seat_transition.is_standing():
		return false
	if not srv.deployment.board(srv.get_speed()):
		return false
	var from_local := srv.grid.global_transform.affine_inverse() * global_transform
	if not seat_transition.begin_enter_seat(from_local, srv.seat_anchor.transform):
		srv.deployment.driver_aboard = false
		return false
	_in_srv = true
	_set_player_collision_enabled(false)
	velocity = Vector3.ZERO
	_knockback_vel = Vector3.ZERO
	if _arc_welder != null:
		_arc_welder.holster()
	locomotion.mag_boots_requested = false
	locomotion.mag_boots_latched = false
	_push_hud_snapshot()
	return true


func exit_srv_seat() -> bool:
	if not _in_srv or not seat_transition.is_seated():
		return false
	if not srv.deployment.alight(srv.get_speed()):
		return false
	if srv.vanity_camera.is_vanity_active():
		srv.vanity_camera.set_first_person()
	_srv_exit_stowed = not srv.deployment.is_driveable()
	var stand := _compute_stand_pose()
	var srv_inv := srv.grid.global_transform.affine_inverse()
	srv.set_driver_seated(false, null)
	_bind_shuttle_vanity(true)
	seat_transition.begin_exit_seat(srv.seat_anchor.transform, srv_inv * stand)
	if camera_pivot != null:
		camera_pivot.rotation = Vector3.ZERO
	_push_hud_snapshot()
	return true


func _step_seated_or_transition(delta: float) -> void:
	if not _in_srv:
		super(delta)
		return
	_step_tool(delta, false)
	if seat_transition.is_transitioning():
		var entering := seat_transition.state == SeatTransitionModelScript.SeatState.ENTERING_SEAT
		var local := seat_transition.step(delta)
		global_transform = srv.grid.global_transform * local
		velocity = Vector3.ZERO
		if entering and seat_transition.is_seated():
			camera_pivot.rotation = Vector3.ZERO
			grid_manager.register_grid_node(
				srv.grid, grid_manager.get_grid_node(PLANET_GRID_ID)
			)
			grid_manager.set_active_grid(SRV_GRID_ID)
			_bind_shuttle_vanity(false)
			srv.set_driver_seated(true, camera_3d)
		elif not entering and seat_transition.is_standing():
			_finish_srv_exit()
		_push_hud_snapshot()
		return
	global_transform = srv.seat_anchor.global_transform.orthonormalized()
	velocity = Vector3.ZERO
	_handle_srv_inputs(delta)
	_push_hud_snapshot()


func _finish_srv_exit() -> void:
	_in_srv = false
	grid_manager.set_active_grid(SHUTTLE_GRID_ID if _srv_exit_stowed else PLANET_GRID_ID)
	grid_manager.unregister_grid_node(SRV_GRID_ID)
	_set_player_collision_enabled(true)
	reset_physics_interpolation()
	grid_manager.update_player_grid(global_position, Vector3.ZERO, global_basis)


## The ship's vanity rig re-asserts its first-person camera every step; release it while in the SRV.
func _bind_shuttle_vanity(bound: bool) -> void:
	surface_shuttle.get_vanity_camera().first_person_camera = camera_3d if bound else null


func _compute_stand_pose() -> Transform3D:
	if _srv_exit_stowed:
		return _cargo_stand.global_transform
	var rel := srv.model.position_d
	var up_moon := rel.normalized().to_vector3()
	var world_from_moon := surface_shuttle.flight_model.orientation.inverse()
	var up := (world_from_moon * up_moon).normalized()
	var fwd := -srv.grid.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var stand_basis := Basis(fwd.cross(up), up, -fwd).orthonormalized()
	var best := Transform3D.IDENTITY
	for k in range(ALIGHT_OFFSETS.size()):
		var p := surface_shuttle.world_to_moon_d(srv.grid.global_transform * ALIGHT_OFFSETS[k])
		var ground := srv.model.terrain.sample(p)
		var feet := p.normalized().mul_scalar(ground.radius_m + FEET_OFFSET_M + 0.06)
		var pose := Transform3D(stand_basis, surface_shuttle.moon_to_world(feet))
		if k == 0:
			best = pose
		if _is_stand_clear(pose):
			return pose
	return best


func _is_stand_clear(pose: Transform3D) -> bool:
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _player_collider.shape
	params.collision_mask = ShuttleControllerScript.LAYER_STATION_STATIC | 2 | LAYER_SRV_HULL
	params.transform = pose
	return get_world_3d().direct_space_state.intersect_shape(params, 1).is_empty()


func _handle_seated_mouse(event: InputEvent) -> bool:
	if not _in_srv:
		return super(event)
	if srv.vanity_camera.handle_unhandled_input(event):
		return true
	if srv.turret.gunner_active and event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		srv.slew_turret(-motion.relative.x * 0.0015, -motion.relative.y * 0.0015)
		return true
	return false


func _handle_srv_inputs(delta: float) -> void:
	if Input.is_action_just_pressed("interact"):
		if exit_srv_seat():
			return
	if Input.is_action_just_pressed("srv_deploy_recover"):
		srv.toggle_lift()
	if Input.is_action_just_pressed("toggle_gunner_monitor"):
		srv.toggle_gunner_monitor()
	if Input.is_action_just_pressed("toggle_vanity_camera"):
		srv.vanity_camera.toggle_vanity_camera()
	if Input.is_action_just_pressed("vanity_camera_next"):
		srv.vanity_camera.cycle_next_view()
	if Input.is_action_just_pressed("vanity_camera_prev"):
		srv.vanity_camera.cycle_prev_view()
	if Input.is_action_pressed("fire_primary"):
		srv.try_fire()
	if Input.is_action_just_pressed("target_lock"):
		srv.lockout.try_acquire_target_lock("TURRET_AIM")

	var look := Vector2(
		Input.get_axis("flight_yaw_right", "flight_yaw_left"),
		Input.get_axis("flight_pitch_down", "flight_pitch_up")
	)
	var slewing := srv.turret.gunner_active or (
		srv.is_vanity_active() and not srv.vanity_camera.is_drone_mode_active()
	)
	if slewing and look != Vector2.ZERO:
		var rate := SrvTurretModelScript.SLEW_RATE_RAD_S * delta
		srv.slew_turret(look.x * rate, look.y * rate)

	var c := SrvModelScript.ControlInput.new()
	if srv.vanity_camera.is_drone_mode_active():
		srv.vanity_camera.step_camera(delta, Vector3(
			Input.get_axis("move_left", "move_right"),
			Input.get_axis("eva_down", "eva_up"),
			Input.get_axis("move_forward", "move_backward")
		), look, 0.0)
		c.handbrake = true
	else:
		srv.vanity_camera.step_camera(delta)
		c.throttle = Input.get_axis("move_backward", "move_forward")
		c.steer = Input.get_axis("move_left", "move_right")
		c.handbrake = Input.is_action_pressed("eva_down")
		c.jump = Input.is_action_pressed("eva_up")
		c.roll = Input.get_axis("eva_roll_right", "eva_roll_left")
		c.pitch = 0.0 if slewing else look.y
	srv.control = c

	if debug_hud != null:
		var prompt := ""
		if not srv.is_vanity_active():
			if srv.deployment.is_driveable():
				prompt = "[F] Exit | [WASD] Drive | [Space] Jump | [Ctrl] Brake | [Y] Gunner%s | [V] Vanity%s" % [
					" [J] Fire" if srv.turret.gunner_active else "",
					" | [O] Recover" if srv.ship_landed and srv.get_bay_distance() < 4.0 else "",
				]
			elif srv.deployment.is_lift_moving():
				prompt = "SRV LIFT IN MOTION"
			else:
				prompt = "[F] Exit to Cargo | [O] Deploy SRV"
		debug_hud.set_interaction_prompt(prompt)


func _handle_seated_flight_inputs(delta: float) -> void:
	super(delta)
	if surface_shuttle == null or not seat_transition.is_seated():
		return
	if Input.is_action_just_pressed("toggle_landing_gear"):
		surface_shuttle.toggle_landing_gear()
	if surface_shuttle.is_near_moon() and debug_hud != null and not surface_shuttle.get_vanity_camera().is_vanity_active():
		debug_hud.set_interaction_prompt(
			debug_hud.get_prompt_text() + " | [L] Gear" + (" | [Space] Lift off" if surface_shuttle.is_landed() else "")
		)


## Keeps the interior and roadside consoles honest about what they will do.
func _update_srv_prompts() -> void:
	srv.grid.get_node("SrvBoardPort").set("enabled", srv.deployment.is_driveable())
	srv.grid.get_node("SrvBoardStbd").set("enabled", srv.deployment.is_driveable())


## Analytic safety net: never below the deterministic surface even if a tile is late.
func _rescue_from_below_terrain() -> void:
	if get_active_grid_id() != PLANET_GRID_ID or not surface_shuttle.is_landed():
		return
	var up := up_direction.normalized()
	var feet := surface_shuttle.world_to_moon_d(global_position - up * FEET_OFFSET_M)
	var ground := surface_shuttle.terrain.sample(feet)
	if ground.altitude_m >= -TERRAIN_RESCUE_DEPTH_M:
		return
	var world_up := surface_shuttle.flight_model.orientation.inverse() * ground.up
	global_position += world_up * (0.05 - ground.altitude_m)
	velocity -= world_up * minf(velocity.dot(world_up), 0.0)


func _decorate_snapshot(snap: DebugHudSnapshotScript) -> void:
	if surface_shuttle == null:
		return
	snap.surface_text = surface_shuttle.get_surface_text()
	if surface_shuttle.is_near_moon():
		snap.srv_text = srv.get_status_text()


func _push_hud_snapshot() -> void:
	if not (_in_srv and seat_transition.is_seated()):
		super()
		return
	var apparent := srv.get_apparent_accel_local()
	_last_gravity_g = apparent / PlayerLocomotionModelScript.STANDARD_GRAVITY
	_last_local_vel = srv.get_local_velocity()
	var snap := DebugHudSnapshotScript.new()
	snap.grid_id = SRV_GRID_ID
	snap.local_gravity_g = _last_gravity_g
	snap.local_velocity_mps = _last_local_vel
	snap.ship_heat_percent = surface_shuttle.get_ship_heat_percent()
	snap.locomotion_mode = "SRV_DRIVER"
	snap.combat_lockout_text = srv.lockout.get_lockout_status_text()
	snap.system_frame_text = surface_shuttle.get_system_frame_text(global_position)
	_decorate_snapshot(snap)
	debug_hud.update_snapshot(snap)
	debug_hud.set_combat_reticle_visible(srv.turret.is_reticle_visible())
