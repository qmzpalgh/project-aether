class_name PlayerController
extends CharacterBody3D
## First-person player controller supporting WALK (1.0g->0.05g), EVA_FLOAT (0.0g), and MAG_BOOT traversal.

const PlayerLocomotionModelScript := preload("res://src/core/physics/player_locomotion_model.gd")
const DebugHudSnapshotScript := preload("res://src/core/telemetry/debug_hud_snapshot.gd")
const PhysicsGridNodeScript := preload("res://src/physics/physics_grid_node.gd")
const GridManagerScript := preload("res://src/physics/grid_manager.gd")
const DebugHUDScript := preload("res://src/ui/debug_hud.gd")
const InteractableConsoleScript := preload("res://src/physics/interactable_console.gd")
const SpokeTramScript := preload("res://src/physics/spoke_tram.gd")
const SeatTransitionModelScript := preload("res://src/core/flight/seat_transition_model.gd")
const ShuttleControllerScript := preload("res://src/entities/shuttle_controller.gd")
const ArcWelderToolScript := preload("res://src/entities/arc_welder_tool.gd")

const LAYER_PLAYER := 4
const MASK_WORLD_SOLIDS := 11  # Layer 1 (StationStatic) | Layer 2 (ShuttleStatic) | Layer 4 (FerrousSurface)
const LAYER_FERROUS := 8
const LAYER_INTERACTIVE := 16
const SHUTTLE_GRID_ID := "ShuttleGrid"
const CAPSULE_HALF_HEIGHT := 0.875
const TRAM_CEILING_CLEARANCE := 0.015
const KNOCKBACK_DECAY_RATE := 4.0

@export var mouse_sensitivity: float = 0.0022
@export var max_pitch_deg: float = 85.0

var locomotion: PlayerLocomotionModelScript = null
var seat_transition: SeatTransitionModelScript = null
var grid_manager: GridManagerScript = null
var debug_hud: DebugHUDScript = null
var spoke_tram: SpokeTramScript = null
var shuttle_controller: ShuttleControllerScript = null

var camera_pivot: Node3D = null
var camera_3d: Camera3D = null
var ferrous_ray: RayCast3D = null
var forward_ferrous_ray: RayCast3D = null
var interact_ray: RayCast3D = null

var _rig_ready: bool = false
var _last_gravity_g: Vector3 = Vector3.ZERO
var _last_local_vel: Vector3 = Vector3.ZERO
var _shuttle_grid_ref: PhysicsGridNodeScript = null
var _seat_anchor: Node3D = null
var _stand_anchor: Node3D = null
var _player_collider: CollisionShape3D = null

var _stage3_enabled: bool = false
var _stage4a_enabled: bool = false
var _arc_welder: ArcWelderToolScript = null
var _test_tool_trigger: bool = false
## Decaying world-space knockback; grounded locomotion modes recompute velocity every step.
var _knockback_vel: Vector3 = Vector3.ZERO
var _world_mask: int = MASK_WORLD_SOLIDS


func _init() -> void:
	collision_layer = LAYER_PLAYER
	collision_mask = _world_mask
	floor_snap_length = 0.25
	floor_max_angle = deg_to_rad(52.0)
	platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_ADD_VELOCITY
	locomotion = PlayerLocomotionModelScript.new()
	seat_transition = SeatTransitionModelScript.new()


func _ready() -> void:
	_ensure_rig()


## Injects GridManager and DebugHUD dependencies from Stage1Station.
func setup_dependencies(p_grid_manager: GridManagerScript, p_debug_hud: DebugHUDScript) -> void:
	grid_manager = p_grid_manager
	debug_hud = p_debug_hud
	_ensure_rig()
	_push_hud_snapshot()


## Injects the active SpokeTram reference for moving-cabin frame reconciliation.
func set_spoke_tram(p_tram: SpokeTramScript) -> void:
	spoke_tram = p_tram


## Injects Stage 2 ShuttleController and cockpit seat/stand anchors.
func setup_stage2_flight(
	p_shuttle_controller: ShuttleControllerScript,
	p_shuttle_grid: PhysicsGridNodeScript,
	p_seat_anchor: Node3D,
	p_stand_anchor: Node3D
) -> void:
	shuttle_controller = p_shuttle_controller
	_shuttle_grid_ref = p_shuttle_grid
	_seat_anchor = p_seat_anchor
	_stand_anchor = p_stand_anchor
	_ensure_rig()
	if shuttle_controller != null and shuttle_controller.get_vanity_camera() != null:
		shuttle_controller.get_vanity_camera().set_first_person_camera(camera_3d)
	_push_hud_snapshot()


## Enables Stage 3 ship-systems input, HUD telemetry, and (optionally) the handheld Arc Welder.
func setup_stage3(tool_enabled: bool = true) -> void:
	_ensure_rig()
	_stage3_enabled = true
	if tool_enabled and _arc_welder == null:
		_arc_welder = ArcWelderToolScript.new()
		_arc_welder.name = "ArcWelderTool"
		camera_3d.add_child(_arc_welder)
		_arc_welder.setup(camera_3d)
	_push_hud_snapshot()


## Enables Stage 4a Supercruise input and SystemFrame / nav HUD rows.
func setup_stage4a() -> void:
	_stage4a_enabled = true
	_push_hud_snapshot()


func get_arc_welder_tool() -> ArcWelderToolScript:
	return _arc_welder


## Deterministic test helper holding / releasing the tool trigger.
func set_test_tool_trigger(held: bool) -> void:
	_test_tool_trigger = held


## Applies a hazard shove: free-floating velocity change plus a decaying grounded knockback.
func apply_hazard_impulse(impulse_world: Vector3) -> void:
	velocity += impulse_world
	if locomotion.mode != PlayerLocomotionModelScript.LocomotionMode.EVA_FLOAT:
		_knockback_vel = impulse_world


func _unhandled_input(event: InputEvent) -> void:
	if DisplayServer.get_name() == "headless":
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return

	if event.is_action_pressed("toggle_mouse_capture"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		if seat_transition != null and seat_transition.is_seated():
			if _handle_seated_mouse(event):
				return
			_apply_cockpit_head_look(motion.relative)
			return
		_apply_mouse_look(motion.relative)


## Lets the occupied vehicle consume mouse motion. Returns false for cockpit head-look.
func _handle_seated_mouse(event: InputEvent) -> bool:
	if shuttle_controller == null or shuttle_controller.get_vanity_camera() == null:
		return false
	return shuttle_controller.get_vanity_camera().handle_unhandled_input(event)


## Stage 4b hook: adds optional rows before a snapshot is shown.
func _decorate_snapshot(_snap: DebugHudSnapshotScript) -> void:
	pass


func _physics_process(delta: float) -> void:
	_ensure_rig()
	if grid_manager == null or delta <= 0.0:
		return

	if seat_transition != null and not seat_transition.is_standing():
		_step_seated_or_transition(delta)
		return

	var handoff := grid_manager.update_player_grid(global_position, velocity, global_basis)
	var active_node := grid_manager.get_active_grid_node()
	if active_node == null:
		return

	var frame := active_node.get_frame()
	var local_pos: Vector3 = handoff.position
	var local_vel: Vector3 = handoff.velocity
	var local_basis: Basis = handoff.basis

	var gravity_accel: Vector3 = frame.compute_gravity_acceleration(local_pos)
	var coriolis_accel: Vector3 = frame.compute_coriolis_acceleration(local_vel)
	var gravity_g: Vector3 = frame.compute_gravity_in_g(local_pos)
	var local_up: Vector3 = frame.compute_local_up(local_pos, Vector3.UP)
	var interior_accel := _get_interior_apparent_accel(active_node)
	if interior_accel != Vector3.ZERO:
		gravity_accel += interior_accel
		gravity_g += interior_accel / PlayerLocomotionModelScript.STANDARD_GRAVITY
		if gravity_g.length() >= PlayerLocomotionModelScript.WALK_GRAVITY_EXIT_G:
			local_up = -gravity_g.normalized()
	var gravity_mag_g: float = gravity_g.length()

	var in_moving_tram: bool = (
		active_node.grid_id == "StationGrid"
		and spoke_tram != null
		and spoke_tram.is_moving()
		and spoke_tram.is_local_point_inside_cabin(local_pos)
	)
	var tram_vel: Vector3 = spoke_tram.get_signed_velocity() if in_moving_tram else Vector3.ZERO

	var ferrous_hit := _probe_ferrous_surface(active_node)
	var has_ferrous := bool(ferrous_hit["hit"])
	var ferrous_normal_local: Vector3 = ferrous_hit["normal"]

	if Input.is_action_just_pressed("toggle_mag_boots"):
		locomotion.toggle_mag_boots(has_ferrous, ferrous_normal_local)

	var mode: int = locomotion.update_mode(gravity_mag_g, has_ferrous, ferrous_normal_local)
	_configure_character_body_mode(active_node, mode, local_up)
	local_basis = _update_orientation(local_basis, mode, local_up, delta)
	global_basis = active_node.local_to_world_basis(local_basis)

	var new_local_vel := _compute_step_velocity(
		active_node,
		mode,
		local_vel,
		local_basis,
		local_up,
		gravity_accel,
		coriolis_accel,
		delta,
		in_moving_tram,
		tram_vel
	)

	velocity = active_node.local_to_world_dir(new_local_vel) + _step_knockback(mode, delta)
	move_and_slide()
	_reconcile_moving_tram_and_colliders(active_node, in_moving_tram, tram_vel, delta)

	_update_interaction_ray()
	_handle_stage3_systems_inputs()
	_handle_stage3_tool_inputs()
	_step_tool(delta, Input.is_action_pressed("fire_tool") or _test_tool_trigger)
	_push_hud_snapshot()


## Returns the currently active physics grid ID.
func get_active_grid_id() -> String:
	if grid_manager == null:
		return ""
	return grid_manager.get_active_grid_id()


## Returns the active locomotion mode string ("WALK", "EVA_FLOAT", or "MAG_BOOT").
func get_locomotion_mode_name() -> String:
	return locomotion.get_mode_name()


## Returns the most recent local gravity vector in g units.
func get_gravity_g() -> Vector3:
	return _last_gravity_g


## Returns true if magnetic boots are currently latched to a ferrous surface.
func is_mag_boots_latched() -> bool:
	return locomotion.mag_boots_latched


## Returns the current SeatTransitionModel state name ("STANDING", "ENTERING_SEAT", "SEATED", "EXITING_SEAT").
func get_seat_state_name() -> String:
	if seat_transition == null:
		return "STANDING"
	return seat_transition.get_state_name()


## Returns true when the player has completed seat entry and is seated in the cockpit.
func is_seated() -> bool:
	return seat_transition != null and seat_transition.is_seated()


## Immediately pushes seated telemetry and CombatLockout reticle state to DebugHUD.
func refresh_seated_hud() -> void:
	if is_seated():
		_push_hud_snapshot()


## Begins continuous smoothstep transition from standing deck into the pilot seat.
func enter_pilot_seat() -> bool:
	_ensure_rig()
	if seat_transition == null or not seat_transition.is_standing():
		return false
	if _shuttle_grid_ref == null or _seat_anchor == null:
		return false

	var shuttle_inv := _shuttle_grid_ref.global_transform.affine_inverse()
	var from_local := shuttle_inv * global_transform
	var to_local := shuttle_inv * _seat_anchor.global_transform
	if not seat_transition.begin_enter_seat(from_local, to_local):
		return false

	_set_player_collision_enabled(false)
	velocity = Vector3.ZERO
	_knockback_vel = Vector3.ZERO
	if _arc_welder != null:
		_arc_welder.holster()
	locomotion.mag_boots_requested = false
	locomotion.mag_boots_latched = false
	_push_hud_snapshot()
	return true


## Begins continuous smoothstep transition from pilot seat back onto the cockpit floor.
func exit_pilot_seat() -> bool:
	_ensure_rig()
	if seat_transition == null or not seat_transition.is_seated():
		return false
	if _shuttle_grid_ref == null or _seat_anchor == null or _stand_anchor == null:
		return false

	if shuttle_controller != null:
		var vanity_cam := shuttle_controller.get_vanity_camera()
		if vanity_cam != null and vanity_cam.is_vanity_active():
			vanity_cam.set_first_person()
		shuttle_controller.set_pilot_seated(false)
		shuttle_controller.set_player_flight_input(Vector3.ZERO, Vector3.ZERO)

	var shuttle_inv := _shuttle_grid_ref.global_transform.affine_inverse()
	var seat_local := shuttle_inv * _seat_anchor.global_transform
	var stand_local := shuttle_inv * _stand_anchor.global_transform
	if not seat_transition.begin_exit_seat(seat_local, stand_local):
		return false

	if camera_pivot != null:
		camera_pivot.rotation = Vector3.ZERO
	_push_hud_snapshot()
	return true


## Deterministic test helper toggling mag-boots against the current ferrous raycast.
func toggle_mag_boots_for_test() -> bool:
	_ensure_rig()
	if grid_manager == null:
		return false
	var active_node := grid_manager.get_active_grid_node()
	if active_node == null:
		return false
	var ferrous_hit := _probe_ferrous_surface(active_node)
	var latched: bool = locomotion.toggle_mag_boots(
		bool(ferrous_hit["hit"]),
		ferrous_hit["normal"] as Vector3
	)
	var frame := active_node.get_frame()
	var local_pos := active_node.world_to_local_pos(global_position)
	var grav_mag := frame.compute_gravity_in_g(local_pos).length()
	locomotion.update_mode(grav_mag, bool(ferrous_hit["hit"]), ferrous_hit["normal"] as Vector3)
	_push_hud_snapshot()
	return latched


## Deterministic test helper placing the player at a local pose inside `grid_id`.
func teleport_for_test_in_grid(
	grid_id: String,
	local_pos: Vector3,
	local_vel: Vector3 = Vector3.ZERO,
	reset_orientation: bool = true
) -> void:
	_ensure_rig()
	if grid_manager == null:
		return
	var target_node := grid_manager.get_grid_node(grid_id)
	if target_node == null:
		return

	global_position = target_node.local_to_world_pos(local_pos)
	velocity = target_node.local_to_world_dir(local_vel)
	if reset_orientation:
		global_basis = target_node.local_to_world_basis(Basis.IDENTITY)
		if camera_pivot != null:
			camera_pivot.rotation = Vector3.ZERO
	reset_physics_interpolation()

	grid_manager.set_active_grid(grid_id, false)
	var handoff := grid_manager.update_player_grid(global_position, velocity, global_basis)
	var active_node := grid_manager.get_active_grid_node()
	if active_node != null:
		var frame := active_node.get_frame()
		var resolved_pos: Vector3 = handoff.position
		var grav_mag: float = frame.compute_gravity_in_g(resolved_pos).length()
		var ferrous_hit := _probe_ferrous_surface(active_node)
		locomotion.update_mode(grav_mag, bool(ferrous_hit["hit"]), ferrous_hit["normal"] as Vector3)
		var local_up := frame.compute_local_up(resolved_pos, Vector3.UP)
		_configure_character_body_mode(active_node, locomotion.mode, local_up)
	_push_hud_snapshot()


func _ensure_rig() -> void:
	if _rig_ready:
		return
	_rig_ready = true

	collision_layer = LAYER_PLAYER
	collision_mask = _world_mask

	var col_shape := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col_shape == null:
		col_shape = CollisionShape3D.new()
		col_shape.name = "CollisionShape3D"
		add_child(col_shape)
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.75
	col_shape.shape = cap
	_player_collider = col_shape

	camera_pivot = get_node_or_null("CameraPivot") as Node3D
	if camera_pivot == null:
		camera_pivot = Node3D.new()
		camera_pivot.name = "CameraPivot"
		camera_pivot.position = Vector3(0.0, 0.65, 0.0)
		add_child(camera_pivot)

	camera_3d = camera_pivot.get_node_or_null("Camera3D") as Camera3D
	if camera_3d == null:
		camera_3d = Camera3D.new()
		camera_3d.name = "Camera3D"
		camera_3d.fov = 75.0
		camera_3d.near = 0.05
		camera_3d.far = 5000.0
		camera_pivot.add_child(camera_3d)
	camera_3d.current = true

	ferrous_ray = get_node_or_null("FerrousRayCast") as RayCast3D
	if ferrous_ray == null:
		ferrous_ray = RayCast3D.new()
		ferrous_ray.name = "FerrousRayCast"
		ferrous_ray.position = Vector3.ZERO
		ferrous_ray.target_position = Vector3(0.0, -PlayerLocomotionModelScript.MAG_BOOT_ATTACH_RANGE_M, 0.0)
		ferrous_ray.collision_mask = LAYER_FERROUS
		ferrous_ray.enabled = true
		add_child(ferrous_ray)

	forward_ferrous_ray = camera_pivot.get_node_or_null("ForwardFerrousRayCast") as RayCast3D
	if forward_ferrous_ray == null:
		forward_ferrous_ray = RayCast3D.new()
		forward_ferrous_ray.name = "ForwardFerrousRayCast"
		forward_ferrous_ray.position = Vector3.ZERO
		forward_ferrous_ray.target_position = Vector3(0.0, 0.0, -PlayerLocomotionModelScript.MAG_BOOT_ATTACH_RANGE_M)
		forward_ferrous_ray.collision_mask = LAYER_FERROUS
		forward_ferrous_ray.enabled = true
		camera_pivot.add_child(forward_ferrous_ray)

	interact_ray = camera_pivot.get_node_or_null("InteractRayCast") as RayCast3D
	if interact_ray == null:
		interact_ray = RayCast3D.new()
		interact_ray.name = "InteractRayCast"
		interact_ray.position = Vector3.ZERO
		interact_ray.target_position = Vector3(0.0, 0.0, -3.0)
		interact_ray.collision_mask = LAYER_INTERACTIVE
		interact_ray.collide_with_bodies = true
		interact_ray.collide_with_areas = true
		interact_ray.enabled = true
		camera_pivot.add_child(interact_ray)


func _apply_mouse_look(relative: Vector2) -> void:
	if locomotion.mode == PlayerLocomotionModelScript.LocomotionMode.EVA_FLOAT:
		rotate_object_local(Vector3.UP, -relative.x * mouse_sensitivity)
		rotate_object_local(Vector3.RIGHT, -relative.y * mouse_sensitivity)
		if camera_pivot != null:
			camera_pivot.rotation.x = lerpf(camera_pivot.rotation.x, 0.0, 0.25)
	else:
		rotate_object_local(Vector3.UP, -relative.x * mouse_sensitivity)
		if camera_pivot != null:
			var max_rad := deg_to_rad(max_pitch_deg)
			camera_pivot.rotation.x = clampf(
				camera_pivot.rotation.x - relative.y * mouse_sensitivity,
				-max_rad,
				max_rad
			)


func _probe_ferrous_surface(active_node: PhysicsGridNodeScript) -> Dictionary:
	var result := {"hit": false, "normal": Vector3.UP}
	if ferrous_ray != null and ferrous_ray.is_inside_tree():
		ferrous_ray.force_raycast_update()
		if _extract_ferrous_hit(ferrous_ray, active_node, result):
			return result

	if (
		locomotion.mode == PlayerLocomotionModelScript.LocomotionMode.EVA_FLOAT
		and forward_ferrous_ray != null
		and forward_ferrous_ray.is_inside_tree()
	):
		forward_ferrous_ray.force_raycast_update()
		_extract_ferrous_hit(forward_ferrous_ray, active_node, result)
	return result


func _extract_ferrous_hit(
	ray: RayCast3D,
	active_node: PhysicsGridNodeScript,
	out_result: Dictionary
) -> bool:
	if not ray.is_colliding():
		return false
	var collider := ray.get_collider()
	if collider == null:
		return false
	var is_ferrous: bool = collider is Node and (collider as Node).is_in_group("ferrous_surface")
	if not is_ferrous and collider is CollisionObject3D:
		is_ferrous = ((collider as CollisionObject3D).collision_layer & LAYER_FERROUS) != 0
	if not is_ferrous:
		return false

	var world_normal := ray.get_collision_normal()
	if world_normal.length_squared() < 1e-8:
		return false
	out_result["hit"] = true
	out_result["normal"] = active_node.world_to_local_dir(world_normal).normalized()
	return true


func _configure_character_body_mode(
	active_node: PhysicsGridNodeScript,
	mode: int,
	local_up: Vector3
) -> void:
	if mode == PlayerLocomotionModelScript.LocomotionMode.EVA_FLOAT:
		motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
		up_direction = active_node.local_to_world_dir(local_up).normalized()
	elif mode == PlayerLocomotionModelScript.LocomotionMode.MAG_BOOT:
		motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
		up_direction = active_node.local_to_world_dir(locomotion.latched_surface_normal).normalized()
	else:
		motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
		up_direction = active_node.local_to_world_dir(local_up).normalized()


func _update_orientation(
	local_basis: Basis,
	mode: int,
	local_up: Vector3,
	delta: float
) -> Basis:
	if mode == PlayerLocomotionModelScript.LocomotionMode.EVA_FLOAT:
		var roll_input := Input.get_axis("eva_roll_right", "eva_roll_left")
		if absf(roll_input) > 1e-4:
			var roll_angle: float = roll_input * PlayerLocomotionModelScript.EVA_ROLL_SPEED_RAD_S * delta
			local_basis = (local_basis * Basis(Vector3.BACK, roll_angle)).orthonormalized()
		return local_basis

	var target_up := local_up
	if mode == PlayerLocomotionModelScript.LocomotionMode.MAG_BOOT:
		target_up = locomotion.latched_surface_normal

	var current_up := local_basis.y.normalized()
	var target_n := target_up.normalized()
	var dot_val := clampf(current_up.dot(target_n), -1.0, 1.0)
	if dot_val < 0.99999:
		var align_quat: Quaternion
		if dot_val < -0.9999:
			align_quat = Quaternion(local_basis.x.normalized(), PI)
		else:
			align_quat = Quaternion(current_up, target_n)
		var current_quat := local_basis.get_rotation_quaternion()
		var target_quat := align_quat * current_quat
		var t := clampf(PlayerLocomotionModelScript.UP_ALIGN_RATE_RAD_S * delta, 0.0, 1.0)
		local_basis = Basis(current_quat.slerp(target_quat, t)).orthonormalized()
	return local_basis


func _compute_step_velocity(
	active_node: PhysicsGridNodeScript,
	mode: int,
	local_vel: Vector3,
	local_basis: Basis,
	local_up: Vector3,
	gravity_accel: Vector3,
	coriolis_accel: Vector3,
	delta: float,
	in_moving_tram: bool = false,
	tram_vel: Vector3 = Vector3.ZERO
) -> Vector3:
	var move_x := Input.get_axis("move_left", "move_right")
	var move_z := Input.get_axis("move_forward", "move_backward")
	var move_input_local := local_basis.x * move_x + local_basis.z * move_z

	if mode == PlayerLocomotionModelScript.LocomotionMode.EVA_FLOAT:
		var cam_basis_local := local_basis
		if camera_pivot != null:
			cam_basis_local = active_node.world_to_local_basis(camera_pivot.global_basis)
		var eva_y := Input.get_axis("eva_down", "eva_up")
		var thrust_dir := cam_basis_local.x * move_x + cam_basis_local.y * eva_y + cam_basis_local.z * move_z
		if in_moving_tram:
			var rel_vel := local_vel - tram_vel
			return tram_vel + locomotion.compute_eva_velocity_step(
				rel_vel,
				thrust_dir,
				gravity_accel + coriolis_accel,
				delta
			)
		return locomotion.compute_eva_velocity_step(
			local_vel,
			thrust_dir,
			gravity_accel + coriolis_accel,
			delta
		)

	if mode == PlayerLocomotionModelScript.LocomotionMode.MAG_BOOT:
		var step_vel: Vector3 = locomotion.compute_mag_boot_velocity_step(
			move_input_local,
			locomotion.latched_surface_normal,
			is_on_floor(),
			delta
		)
		if not is_on_floor():
			var n := locomotion.latched_surface_normal.normalized()
			var current_n_speed := minf(local_vel.dot(n), 0.0)
			var pull_speed: float = clampf(
				current_n_speed - PlayerLocomotionModelScript.MAG_BOOT_HOLD_ACCEL_MPS2 * delta,
				-6.0,
				-0.5
			)
			var tangent_part := step_vel - n * step_vel.dot(n)
			return tangent_part + n * pull_speed
		return step_vel

	return locomotion.compute_walk_velocity_step(
		local_vel,
		move_input_local,
		local_up,
		gravity_accel,
		coriolis_accel,
		is_on_floor(),
		Input.is_action_just_pressed("eva_up"),
		Input.is_action_pressed("sprint"),
		delta
	)


func _reconcile_moving_tram_and_colliders(
	active_node: PhysicsGridNodeScript,
	in_moving_tram: bool,
	tram_vel: Vector3,
	delta: float
) -> void:
	for i in range(get_slide_collision_count()):
		var col := get_slide_collision(i)
		var col_vel := col.get_collider_velocity()
		if col_vel.length_squared() > 1e-6:
			var n := col.get_normal()
			var rel_n := velocity.dot(n) - col_vel.dot(n)
			if rel_n < 0.0:
				velocity += n * (-rel_n)

	if in_moving_tram:
		var post_local_pos := active_node.world_to_local_pos(global_position)
		var post_local_vel := active_node.world_to_local_dir(velocity)
		var clamped := false

		if post_local_pos.x < -1.97:
			post_local_pos.x = -1.97
			if post_local_vel.x < 0.0:
				post_local_vel.x = 0.0
			clamped = true
		elif post_local_pos.x > 1.97:
			post_local_pos.x = 1.97
			if post_local_vel.x > 0.0:
				post_local_vel.x = 0.0
			clamped = true

		if post_local_pos.z < -7.47:
			post_local_pos.z = -7.47
			if post_local_vel.z < 0.0:
				post_local_vel.z = 0.0
			clamped = true
		elif post_local_pos.z > -2.51:
			post_local_pos.z = -2.51
			if post_local_vel.z > 0.0:
				post_local_vel.z = 0.0
			clamped = true

		if not is_on_floor():
			var max_center_y := spoke_tram.get_ceiling_bottom_y() - CAPSULE_HALF_HEIGHT - TRAM_CEILING_CLEARANCE
			var physics_floor_y := spoke_tram.get_floor_top_y() - tram_vel.y * delta
			var min_center_y := physics_floor_y + CAPSULE_HALF_HEIGHT - 0.02
			if post_local_pos.y > max_center_y:
				post_local_pos.y = max_center_y
				if post_local_vel.y > tram_vel.y:
					post_local_vel.y = tram_vel.y
				clamped = true
			elif post_local_pos.y < min_center_y:
				post_local_pos.y = physics_floor_y + CAPSULE_HALF_HEIGHT + 0.002
				post_local_vel.y = maxf(post_local_vel.y, tram_vel.y)
				clamped = true

		if clamped:
			global_position = active_node.local_to_world_pos(post_local_pos)
			velocity = active_node.local_to_world_dir(post_local_vel)


func _update_interaction_ray() -> void:
	if interact_ray == null or not interact_ray.is_inside_tree():
		return
	interact_ray.force_raycast_update()
	var prompt := ""
	if interact_ray.is_colliding():
		var col := interact_ray.get_collider()
		if col is InteractableConsoleScript:
			var console := col as InteractableConsoleScript
			prompt = console.get_prompt()
			if Input.is_action_just_pressed("interact"):
				console.trigger(self)
		elif col != null and col.has_method("trigger"):
			prompt = String(col.call("get_prompt")) if col.has_method("get_prompt") else "[F] Interact"
			if Input.is_action_just_pressed("interact"):
				col.call("trigger", self)
	if debug_hud != null:
		debug_hud.set_interaction_prompt(prompt)


func _apply_cockpit_head_look(relative: Vector2) -> void:
	if camera_pivot == null:
		return
	var max_rad := deg_to_rad(max_pitch_deg)
	camera_pivot.rotation.y = clampf(
		camera_pivot.rotation.y - relative.x * mouse_sensitivity,
		-max_rad,
		max_rad
	)
	camera_pivot.rotation.x = clampf(
		camera_pivot.rotation.x - relative.y * mouse_sensitivity,
		-max_rad,
		max_rad
	)


func _set_player_collision_enabled(enabled_col: bool) -> void:
	if _player_collider != null:
		_player_collider.disabled = not enabled_col
	collision_layer = LAYER_PLAYER if enabled_col else 0
	collision_mask = _world_mask if enabled_col else 0


func _step_seated_or_transition(delta: float) -> void:
	_step_tool(delta, false)
	if seat_transition.is_transitioning():
		if _shuttle_grid_ref == null:
			return
		var prev_state := seat_transition.state
		var local_xform := seat_transition.step(delta)
		global_transform = _shuttle_grid_ref.global_transform * local_xform
		velocity = Vector3.ZERO
		if camera_pivot != null:
			camera_pivot.rotation = camera_pivot.rotation.lerp(Vector3.ZERO, clampf(delta * 12.0, 0.0, 1.0))

		if prev_state == SeatTransitionModelScript.SeatState.ENTERING_SEAT and seat_transition.is_seated():
			if camera_pivot != null:
				camera_pivot.rotation = Vector3.ZERO
			if _seat_anchor != null:
				global_transform = _seat_anchor.global_transform
			reset_physics_interpolation()
			if shuttle_controller != null:
				shuttle_controller.set_pilot_seated(true)
			grid_manager.set_active_grid(SHUTTLE_GRID_ID, false)
		elif prev_state == SeatTransitionModelScript.SeatState.EXITING_SEAT and seat_transition.is_standing():
			if _stand_anchor != null:
				global_transform = _stand_anchor.global_transform
			_set_player_collision_enabled(true)
			reset_physics_interpolation()
			grid_manager.update_player_grid(global_position, Vector3.ZERO, global_basis)

		_push_hud_snapshot()
		return

	if seat_transition.is_seated():
		if _seat_anchor != null:
			global_transform = _seat_anchor.global_transform
		velocity = Vector3.ZERO
		_handle_seated_flight_inputs(delta)
		_push_hud_snapshot()


func _handle_seated_flight_inputs(delta: float) -> void:
	if Input.is_action_just_pressed("interact"):
		exit_pilot_seat()
		return

	if shuttle_controller == null:
		return

	_handle_stage3_systems_inputs()

	_handle_stage4a_inputs(delta)

	if Input.is_action_just_pressed("toggle_flight_assist"):
		shuttle_controller.toggle_flight_assist()
	if Input.is_action_just_pressed("toggle_rotational_correction"):
		shuttle_controller.toggle_rotational_correction()
	if Input.is_action_just_pressed("dock_undock"):
		if shuttle_controller.is_docked():
			shuttle_controller.request_undock()
		else:
			shuttle_controller.request_dock()
	if Input.is_action_just_pressed("toggle_vanity_camera"):
		shuttle_controller.toggle_vanity_camera()
	if Input.is_action_just_pressed("vanity_camera_next"):
		shuttle_controller.cycle_vanity_next()
	if Input.is_action_just_pressed("vanity_camera_prev"):
		shuttle_controller.cycle_vanity_prev()
	if Input.is_action_just_pressed("fire_primary"):
		shuttle_controller.try_fire_weapon()
	if Input.is_action_just_pressed("target_lock"):
		shuttle_controller.try_acquire_target_lock("STATION_BEACON")

	var vanity_cam := shuttle_controller.get_vanity_camera()
	var vanity_active := vanity_cam != null and vanity_cam.is_vanity_active()
	if vanity_cam != null and vanity_cam.is_drone_mode_active():
		var drone_move := Vector3(
			Input.get_axis("move_left", "move_right"),
			Input.get_axis("eva_down", "eva_up"),
			Input.get_axis("move_forward", "move_backward")
		)
		var drone_orbit := Vector2(
			Input.get_axis("flight_yaw_right", "flight_yaw_left"),
			Input.get_axis("flight_pitch_down", "flight_pitch_up")
		)
		vanity_cam.step_camera(delta, drone_move, drone_orbit, 0.0)
		shuttle_controller.set_player_flight_input(Vector3.ZERO, Vector3.ZERO)
	else:
		var lin_cmd := Vector3(
			Input.get_axis("move_left", "move_right"),
			Input.get_axis("eva_down", "eva_up"),
			Input.get_axis("move_forward", "move_backward")
		)
		var ang_cmd := Vector3(
			Input.get_axis("flight_pitch_down", "flight_pitch_up"),
			Input.get_axis("flight_yaw_right", "flight_yaw_left"),
			Input.get_axis("eva_roll_right", "eva_roll_left")
		)
		shuttle_controller.set_player_flight_input(lin_cmd, ang_cmd)

	if debug_hud != null:
		if vanity_active:
			debug_hud.set_interaction_prompt("")
		else:
			var dock_action := "Undock" if shuttle_controller.is_docked() else "Dock"
			var prompt := "[F] Exit Seat | [K] %s | [Z] FA | [C] RC | [V] Vanity" % dock_action
			if _stage3_enabled:
				prompt += " | [1-4] Pips | [X] Silent"
			if _stage4a_enabled:
				prompt += "\n[B] %s | [N] Target" % (
					"Drop" if shuttle_controller.is_supercruising() else "Supercruise"
				)
				if shuttle_controller.is_supercruising():
					prompt += " | [W/S] or [-/=] Throttle"
			debug_hud.set_interaction_prompt(prompt)


func _push_hud_snapshot() -> void:
	if grid_manager == null or debug_hud == null:
		return

	if shuttle_controller != null and seat_transition != null and seat_transition.is_seated():
		var grav_g := shuttle_controller.get_apparent_gravity_g_body()
		var vel_body := shuttle_controller.get_linear_velocity_body()
		_last_gravity_g = grav_g
		_last_local_vel = vel_body

		var seated_snap := DebugHudSnapshotScript.new()
		seated_snap.grid_id = SHUTTLE_GRID_ID
		seated_snap.local_gravity_g = grav_g
		seated_snap.local_velocity_mps = vel_body
		seated_snap.ship_heat_percent = shuttle_controller.get_ship_heat_percent()
		seated_snap.locomotion_mode = "PILOT_SEATED"
		seated_snap.mag_boots_latched = locomotion.mag_boots_latched
		seated_snap.flight_status = shuttle_controller.get_flight_status_text()
		seated_snap.combat_lockout_text = shuttle_controller.get_combat_lockout().get_lockout_status_text()
		_apply_stage3_hud_fields(seated_snap, true, false)
		_apply_stage4a_hud_fields(seated_snap, true)
		if shuttle_controller.is_fsd_moving():
			seated_snap.cruise_speed_mps = shuttle_controller.get_speed_mps()
		_decorate_snapshot(seated_snap)
		debug_hud.update_snapshot(seated_snap)
		debug_hud.set_combat_reticle_visible(shuttle_controller.get_combat_lockout().is_combat_reticle_visible())
		return

	var active_node := grid_manager.get_active_grid_node()
	if active_node == null:
		return
	var frame := active_node.get_frame()
	var local_pos := active_node.world_to_local_pos(global_position)
	var world_vel := velocity
	if is_on_floor() and get_platform_velocity().length_squared() > 1e-4:
		world_vel = get_real_velocity()
	var local_vel := active_node.world_to_local_dir(world_vel)

	_last_gravity_g = (
		frame.compute_gravity_in_g(local_pos)
		+ _get_interior_apparent_accel(active_node) / PlayerLocomotionModelScript.STANDARD_GRAVITY
	)
	_last_local_vel = local_vel

	var snap := DebugHudSnapshotScript.new()
	snap.grid_id = active_node.grid_id
	snap.local_gravity_g = _last_gravity_g
	snap.local_velocity_mps = local_vel
	var in_shuttle := active_node.grid_id == SHUTTLE_GRID_ID
	if in_shuttle:
		snap.ship_heat_percent = (
			shuttle_controller.get_ship_heat_percent() if shuttle_controller != null else 0.0
		)
	snap.locomotion_mode = locomotion.get_mode_name()
	snap.mag_boots_latched = locomotion.mag_boots_latched
	if shuttle_controller != null and in_shuttle:
		snap.flight_status = shuttle_controller.get_flight_status_text()
		snap.combat_lockout_text = shuttle_controller.get_combat_lockout().get_lockout_status_text()
	_apply_stage3_hud_fields(snap, in_shuttle, seat_transition == null or seat_transition.is_standing())
	_apply_stage4a_hud_fields(snap, in_shuttle)
	debug_hud.set_combat_reticle_visible(true)
	_decorate_snapshot(snap)
	debug_hud.update_snapshot(snap)


func _apply_stage3_hud_fields(
	snap: DebugHudSnapshotScript,
	in_shuttle: bool,
	show_tool: bool
) -> void:
	if not _stage3_enabled:
		return
	if in_shuttle and shuttle_controller != null:
		snap.systems_status = shuttle_controller.get_systems_status_text()
		snap.thermal_warning_text = shuttle_controller.get_thermal_warning_text()
	if show_tool and _arc_welder != null:
		snap.tool_status = _arc_welder.get_status_text()


func _apply_stage4a_hud_fields(snap: DebugHudSnapshotScript, in_shuttle: bool) -> void:
	if not _stage4a_enabled:
		return
	snap.system_frame_text = shuttle_controller.get_system_frame_text(global_position)
	if in_shuttle:
		snap.nav_text = shuttle_controller.get_nav_text()
		snap.supercruise_text = shuttle_controller.get_supercruise_text()


## Linear-thrust apparent acceleration while aboard the free-flying shuttle (zero otherwise).
func _get_interior_apparent_accel(active_node: PhysicsGridNodeScript) -> Vector3:
	if not _stage3_enabled or shuttle_controller == null or active_node.grid_id != SHUTTLE_GRID_ID:
		return Vector3.ZERO
	return shuttle_controller.get_interior_apparent_accel_local()


func _step_knockback(mode: int, delta: float) -> Vector3:
	# Floating / airborne motion already carries the impulse in `velocity`; re-adding it every step
	# would compound. Only modes that overwrite velocity each step need the decaying term.
	var overwrites_velocity := (
		mode == PlayerLocomotionModelScript.LocomotionMode.MAG_BOOT
		or (mode == PlayerLocomotionModelScript.LocomotionMode.WALK and is_on_floor())
	)
	if not overwrites_velocity:
		_knockback_vel = Vector3.ZERO
		return Vector3.ZERO
	_knockback_vel *= exp(-KNOCKBACK_DECAY_RATE * delta)
	if _knockback_vel.length_squared() < 0.0025:
		_knockback_vel = Vector3.ZERO
	return _knockback_vel


## Ship power / Silent Running keys; live while seated or standing aboard the shuttle.
func _handle_stage3_systems_inputs() -> void:
	if not _stage3_enabled or shuttle_controller == null:
		return
	if not is_seated() and get_active_grid_id() != SHUTTLE_GRID_ID:
		return
	if Input.is_action_just_pressed("pip_sys"):
		shuttle_controller.add_pip(0)
	if Input.is_action_just_pressed("pip_eng"):
		shuttle_controller.add_pip(1)
	if Input.is_action_just_pressed("pip_wep"):
		shuttle_controller.add_pip(2)
	if Input.is_action_just_pressed("pip_reset"):
		shuttle_controller.reset_pips()
	if Input.is_action_just_pressed("toggle_silent_running"):
		shuttle_controller.toggle_silent_running()
	if Input.is_action_just_pressed("debug_damage_module"):
		shuttle_controller.debug_damage_module()


func _handle_stage4a_inputs(delta: float) -> void:
	if not _stage4a_enabled:
		return
	if Input.is_action_just_pressed("toggle_supercruise"):
		shuttle_controller.toggle_supercruise()
	if Input.is_action_just_pressed("cycle_nav_target"):
		shuttle_controller.cycle_nav_target()
	shuttle_controller.adjust_cruise_throttle(
		Input.get_axis("cruise_throttle_down", "cruise_throttle_up")
		* ShuttleControllerScript.SupercruiseModelScript.THROTTLE_RATE
		* delta
	)


func _handle_stage3_tool_inputs() -> void:
	if _arc_welder != null and Input.is_action_just_pressed("toggle_arc_welder"):
		_arc_welder.toggle_equipped()


func _step_tool(delta: float, trigger_held: bool) -> void:
	if _arc_welder == null or shuttle_controller == null:
		return
	var systems := shuttle_controller.get_ship_systems()
	_arc_welder.step_tool(delta, trigger_held, systems.power.get_tool_recharge_rate(), systems)
