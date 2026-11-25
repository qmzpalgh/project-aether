class_name SrvController
extends Node
## Poses the SRV grid from 64-bit state, runs the bay lift, hull collision guard, turret, gunner monitor,
## dashboard, and the SRV's own Vanity Camera / CombatLockout. Stepped by ShuttleSurfaceController.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const PlanetTerrainScript := preload("res://src/core/astro/planet_terrain.gd")
const SrvModelScript := preload("res://src/core/srv/srv_model.gd")
const SrvDeploymentModelScript := preload("res://src/core/srv/srv_deployment_model.gd")
const SrvTurretModelScript := preload("res://src/core/srv/srv_turret_model.gd")
const CombatLockoutScript := preload("res://src/core/camera/combat_lockout.gd")
const VanityCameraModelScript := preload("res://src/core/camera/vanity_camera_model.gd")
const VehicleVanityCameraScript := preload("res://src/entities/vehicle_vanity_camera.gd")
const PhysicsGridNodeScript := preload("res://src/physics/physics_grid_node.gd")
const ShuttleSurfaceBuilderScript := preload("res://src/physics/shuttle_surface_builder.gd")

## CoM of the stowed SRV in ShuttleGrid: wheels on the bay door plane.
const STOW_POSITION := Vector3(0.0, -2.82, -1.0)
const HULL_BOX_SIZE := Vector3(2.2, 0.9, 3.4)
const HULL_BOX_OFFSET := Vector3(0.0, 0.2, 0.0)
const LAYER_SHUTTLE_STATIC := 2
const HULL_GUARD_RANGE_M := 40.0
const RENDER_RANGE_M := 20000.0
const SHOT_RANGE_M := 1500.0
const SHOT_SEGMENTS := 60
const MAX_IMPACTS := 12

var model: SrvModelScript = null
var deployment: SrvDeploymentModelScript = null
var turret: SrvTurretModelScript = null
var lockout: CombatLockoutScript = null
var vanity_camera: VehicleVanityCameraScript = null
var grid: PhysicsGridNodeScript = null
var seat_anchor: Node3D = null
var control: SrvModelScript.ControlInput = null
var test_control: SrvModelScript.ControlInput = null
## True while the ship rests on the moon.
var ship_landed: bool = false
## Interior apparent acceleration of the carrying ship, ShuttleGrid axes; felt while stowed.
var ship_apparent_accel: Vector3 = Vector3.ZERO
## Distance of the last terrain hit, or -1.
var last_shot_range_m: float = -1.0
var last_shot_point_d: Vector3dScript = null

var _terrain: PlanetTerrainScript = null
var _ship_rel_d: Vector3dScript = null
var _ship_orientation: Basis = Basis.IDENTITY
var _world_offset: Vector3 = Vector3.ZERO
var _near_moon: bool = false
var _shuttle_grid: Node3D = null
var _bay_doors: Array = []
var _refs: Dictionary = {}
var _stow_basis: Basis = Basis.IDENTITY
var _lift_top: Transform3D = Transform3D.IDENTITY
var _lift_bottom: Transform3D = Transform3D.IDENTITY
var _hull_shape: BoxShape3D = null
var _impact_points: Array[Vector3dScript] = []
var _impact_nodes: Array[MeshInstance3D] = []


func _init() -> void:
	lockout = CombatLockoutScript.new()
	lockout.set_pilot_seated(false)
	lockout.set_docked_safe_zone(true)
	deployment = SrvDeploymentModelScript.new()
	turret = SrvTurretModelScript.new(lockout)
	control = SrvModelScript.ControlInput.new()
	_hull_shape = BoxShape3D.new()
	_hull_shape.size = HULL_BOX_SIZE


func setup(
	p_terrain: PlanetTerrainScript,
	p_gm: float,
	p_grid: PhysicsGridNodeScript,
	p_shuttle_grid: Node3D,
	p_bay_doors: Array,
	p_refs: Dictionary,
	p_vanity: VehicleVanityCameraScript
) -> void:
	_terrain = p_terrain
	model = SrvModelScript.new(p_terrain, p_gm)
	grid = p_grid
	_shuttle_grid = p_shuttle_grid
	_bay_doors = p_bay_doors
	_refs = p_refs
	seat_anchor = p_refs["seat_anchor"]
	vanity_camera = p_vanity
	vanity_camera.setup(grid, null, lockout, VanityCameraModelScript.create_srv_presets())
	(_refs["monitor_material"] as StandardMaterial3D).albedo_texture = (
		_refs["gunner_viewport"] as SubViewport
	).get_texture()
	_ship_rel_d = Vector3dScript.zero()
	_set_monitor_powered(false)
	_pose()


## Advances lift, vehicle, and presentation. Ship pose arrives in moon axes.
func step(
	delta: float,
	ship_rel: Vector3dScript,
	ship_orientation: Basis,
	p_world_offset: Vector3,
	near_moon: bool,
	p_ship_landed: bool
) -> void:
	_ship_rel_d = ship_rel
	_ship_orientation = ship_orientation
	_world_offset = p_world_offset
	_near_moon = near_moon
	ship_landed = p_ship_landed
	turret.step(delta)
	if deployment.step(delta):
		_finish_lift()
	if deployment.is_driveable() and near_moon:
		var input := _get_effective_control()
		var prev_pos := model.position_d
		var prev_basis := model.basis
		model.step(delta, input)
		if not model.asleep:
			_guard_shuttle_hull(prev_pos, prev_basis)
	_pose()
	_update_presentation()


## Rebinds the stowed SRV to another landable body.
func set_body(p_terrain: PlanetTerrainScript, p_gm: float) -> void:
	_terrain = p_terrain
	model.terrain = p_terrain
	model.gm = p_gm
	for node in _impact_nodes:
		node.queue_free()
	_impact_nodes.clear()
	_impact_points.clear()


func is_vanity_active() -> bool:
	return vanity_camera.is_vanity_active()


func get_speed() -> float:
	return model.get_speed() if deployment.is_driveable() else 0.0


## World pose of a moon-relative point.
func moon_to_world(rel: Vector3dScript) -> Vector3:
	return _world_offset + _ship_orientation.inverse() * rel.to_local_vector3(_ship_rel_d)


func world_to_moon(point: Vector3) -> Vector3dScript:
	return _ship_rel_d.add(
		Vector3dScript.from_vector3(_ship_orientation * (point - _world_offset))
	)


## Gravity-like apparent acceleration inside the cab, SRV axes, m/s^2.
func get_apparent_accel_local() -> Vector3:
	if deployment.is_driveable():
		return model.apparent_accel_body
	return grid.global_basis.inverse() * (_shuttle_grid.global_basis * ship_apparent_accel)


func get_local_velocity() -> Vector3:
	return model.basis.inverse() * model.velocity if deployment.is_driveable() else Vector3.ZERO


## Deploys or recovers depending on state.
func toggle_lift() -> bool:
	if deployment.state == SrvDeploymentModelScript.State.STOWED:
		return request_deploy()
	return request_recover()


func request_deploy() -> bool:
	if not deployment.request_deploy(ship_landed):
		return false
	_lift_top = Transform3D(_stow_basis, STOW_POSITION)
	_lift_bottom = _compute_ground_pose()
	return true


func request_recover() -> bool:
	var local := _get_ship_local_pose()
	var flat := Vector2(local.origin.x - STOW_POSITION.x, local.origin.z - STOW_POSITION.z)
	var fwd := -local.basis.z
	var yaw := absf(atan2(fwd.x, -fwd.z))
	var yaw_error := minf(yaw, PI - yaw)
	if not deployment.request_recover(ship_landed, flat.length(), model.get_speed(), yaw_error):
		return false
	_stow_basis = Basis(Vector3.UP, PI) if fwd.z > 0.0 else Basis.IDENTITY
	_lift_top = Transform3D(_stow_basis, STOW_POSITION)
	_lift_bottom = local
	return true


func get_bay_distance() -> float:
	var local := _get_ship_local_pose()
	return Vector2(local.origin.x - STOW_POSITION.x, local.origin.z - STOW_POSITION.z).length()


## Called once the driver is in the seat, or has left it.
func set_driver_seated(seated: bool, first_person_camera: Camera3D) -> void:
	lockout.set_pilot_seated(seated)
	vanity_camera.first_person_camera = first_person_camera if seated else null
	if not seated:
		turret.gunner_active = false
		control = SrvModelScript.ControlInput.new()
	_set_monitor_powered(turret.gunner_active)


func toggle_gunner_monitor() -> bool:
	if not lockout.is_locked_out() or turret.gunner_active:
		turret.toggle_gunner()
	_set_monitor_powered(turret.gunner_active)
	return turret.gunner_active


func slew_turret(yaw_delta: float, pitch_delta: float) -> void:
	turret.slew(yaw_delta, pitch_delta)
	_update_turret_pose()


func try_fire() -> bool:
	if not turret.try_fire():
		return false
	_resolve_shot()
	return true


func get_status_text() -> String:
	var text := "SRV: %s" % deployment.get_state_name()
	if deployment.is_driveable():
		text += " | %.1f m/s | Wheels %d/4 | Jump %d%%%s" % [
			absf(model.get_forward_speed()),
			model.wheels_grounded,
			roundi(model.get_jump_fraction() * 100.0),
			" BURN" if model.jump_active else "",
		]
		if ship_landed:
			text += " | Bay %.0f m" % get_bay_distance()
	if turret.gunner_active:
		text += " | GUNNER"
	if not deployment.message.is_empty():
		text += " | %s" % deployment.message
	return text


func reset_interpolation() -> void:
	grid.reset_physics_interpolation()
	grid.force_update_transform()


func _get_effective_control() -> SrvModelScript.ControlInput:
	if test_control != null:
		return test_control
	if deployment.driver_aboard and lockout.active_reasons & CombatLockoutScript.LockoutReason.NOT_SEATED == 0:
		return control
	var parked := SrvModelScript.ControlInput.new()
	parked.handbrake = true
	return parked


func _finish_lift() -> void:
	if deployment.state == SrvDeploymentModelScript.State.DEPLOYED:
		model.reset(
			_ship_rel_d.add(Vector3dScript.from_vector3(_ship_orientation * _lift_bottom.origin)),
			_ship_orientation * _lift_bottom.basis
		)
		lockout.set_docked_safe_zone(false)
	else:
		lockout.set_docked_safe_zone(true)
		turret.gunner_active = false
		_set_monitor_powered(false)


func _get_ship_local_pose() -> Transform3D:
	var inv := _ship_orientation.inverse()
	return Transform3D(
		(inv * model.basis).orthonormalized(), inv * model.position_d.to_local_vector3(_ship_rel_d)
	)


## Resting pose on the terrain below the bay, in ship axes.
func _compute_ground_pose() -> Transform3D:
	var below := _ship_rel_d.add(Vector3dScript.from_vector3(_ship_orientation * STOW_POSITION))
	var rest := model.compute_rest_pose(below, _ship_orientation * _stow_basis)
	var inv := _ship_orientation.inverse()
	return Transform3D((inv * rest.basis).orthonormalized(), STOW_POSITION + inv * rest.origin)


func _pose() -> void:
	var door_open := 0.0
	match deployment.state:
		SrvDeploymentModelScript.State.STOWED:
			_set_grid_transform(
				_shuttle_grid.global_transform * Transform3D(_stow_basis, STOW_POSITION)
			)
			grid.visible = true
		SrvDeploymentModelScript.State.DEPLOYED:
			grid.visible = (
				_near_moon and model.position_d.distance_to(_ship_rel_d) < RENDER_RANGE_M
			)
			if grid.visible:
				_set_grid_transform(Transform3D(
					(_ship_orientation.inverse() * model.basis).orthonormalized(),
					moon_to_world(model.position_d)
				))
			door_open = 1.0 if ship_landed else 0.0
		_:
			var f := deployment.get_lift_fraction()
			var q := _lift_top.basis.get_rotation_quaternion().slerp(
				_lift_bottom.basis.get_rotation_quaternion(), f
			)
			_set_grid_transform(_shuttle_grid.global_transform * Transform3D(
				Basis(q), _lift_top.origin.lerp(_lift_bottom.origin, f)
			))
			door_open = clampf(f * 4.0, 0.0, 1.0)
	ShuttleSurfaceBuilderScript.set_door_open(_bay_doors, door_open)


func _set_grid_transform(xform: Transform3D) -> void:
	if not grid.global_transform.is_equal_approx(xform) or model.asleep == false:
		grid.global_transform = xform


## Sweeps the SRV hull against the pinned ShuttleGrid colliders.
func _guard_shuttle_hull(prev_pos: Vector3dScript, prev_basis: Basis) -> void:
	if not ship_landed or not grid.is_inside_tree():
		return
	if model.position_d.distance_to(_ship_rel_d) > HULL_GUARD_RANGE_M:
		return
	var space := grid.get_world_3d().direct_space_state
	if space == null:
		return
	var inv := _ship_orientation.inverse()
	var world_basis := (inv * prev_basis).orthonormalized()
	var start := moon_to_world(prev_pos)
	var motion := moon_to_world(model.position_d) - start
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _hull_shape
	params.collision_mask = LAYER_SHUTTLE_STATIC
	params.transform = Transform3D(world_basis, start + world_basis * HULL_BOX_OFFSET)
	var rest := space.get_rest_info(params)
	if not rest.is_empty():
		# Already touching: only remove motion into the hull and ease out.
		var n: Vector3 = rest.get("normal", Vector3.ZERO)
		if n.length_squared() > 1e-6:
			_block_along(n, 0.01)
		return
	if motion.length_squared() < 1e-10:
		return
	params.motion = motion
	var cast := space.cast_motion(params)
	if cast.size() < 2 or cast[0] >= 1.0:
		return
	var hit := PhysicsShapeQueryParameters3D.new()
	hit.shape = _hull_shape
	hit.collision_mask = LAYER_SHUTTLE_STATIC
	hit.transform = Transform3D(
		world_basis, params.transform.origin + motion * minf(cast[1] + 0.02, 1.0)
	)
	var info := space.get_rest_info(hit)
	var normal: Vector3 = info.get("normal", -motion.normalized())
	if normal.dot(motion) > 0.0:
		normal = -normal
	model.position_d = prev_pos.add(
		Vector3dScript.from_vector3(_ship_orientation * (motion * maxf(cast[0] - 0.01, 0.0)))
	)
	_block_along(normal.normalized(), 0.0)


func _block_along(normal_world: Vector3, push_m: float) -> void:
	var n := _ship_orientation * normal_world
	model.velocity -= n * minf(model.velocity.dot(n), 0.0)
	model.angular_velocity *= 0.8
	if push_m > 0.0:
		model.position_d = model.position_d.add(Vector3dScript.from_vector3(n * push_m))


func _resolve_shot() -> void:
	var muzzle := _refs["muzzle"] as Node3D
	var origin := world_to_moon(muzzle.global_position)
	var dir := Vector3dScript.from_vector3(_ship_orientation * (-muzzle.global_basis.z)).normalized()
	last_shot_range_m = -1.0
	last_shot_point_d = null
	var step_m := SHOT_RANGE_M / SHOT_SEGMENTS
	var lo := 0.0
	for k in range(1, SHOT_SEGMENTS + 1):
		var hi := k * step_m
		if _terrain.altitude(origin.add(dir.mul_scalar(hi))) < 0.0:
			for _i in range(12):
				var mid := 0.5 * (lo + hi)
				if _terrain.altitude(origin.add(dir.mul_scalar(mid))) < 0.0:
					hi = mid
				else:
					lo = mid
			last_shot_range_m = hi
			last_shot_point_d = origin.add(dir.mul_scalar(hi))
			_add_impact(last_shot_point_d)
			return
		lo = hi


func _add_impact(point: Vector3dScript) -> void:
	_impact_points.append(point)
	if _impact_points.size() > MAX_IMPACTS:
		_impact_points.pop_front()
	while _impact_nodes.size() < _impact_points.size():
		var mesh := MeshInstance3D.new()
		mesh.name = "TurretImpact%d" % _impact_nodes.size()
		var sphere := SphereMesh.new()
		sphere.radius = 0.25
		sphere.height = 0.5
		sphere.radial_segments = 8
		sphere.rings = 4
		mesh.mesh = sphere
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.55, 0.2)
		mesh.material_override = mat
		add_child(mesh)
		_impact_nodes.append(mesh)


func _set_monitor_powered(on: bool) -> void:
	(_refs["gunner_viewport"] as SubViewport).render_target_update_mode = (
		SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	)
	(_refs["monitor_material"] as StandardMaterial3D).albedo_color = (
		Color.WHITE if on else Color(0.03, 0.05, 0.06)
	)


func _update_turret_pose() -> void:
	(_refs["turret"] as Node3D).basis = turret.get_basis()


func _update_presentation() -> void:
	_update_turret_pose()
	(_refs["reticle"] as Node3D).visible = turret.is_reticle_visible()
	(_refs["gunner_camera"] as Camera3D).global_transform = (
		_refs["muzzle"] as Node3D
	).global_transform.orthonormalized()
	for k in range(4):
		var wheel: Node3D = _refs["wheels"][k]
		var point := SrvModelScript.WHEEL_POINTS[k]
		var drop := SrvModelScript.SUSPENSION_LENGTH_M
		if deployment.is_driveable():
			drop = maxf(drop - model.wheel_compression[k], -0.1)
		wheel.position = point + Vector3(0.0, -drop, 0.0)
		wheel.rotation = Vector3(
			-model.wheel_spin_rad, model.steer_rad if k < 2 else 0.0, 0.0
		)
	for k in range(_impact_nodes.size()):
		var point_d := _impact_points[k]
		_impact_nodes[k].visible = _near_moon and point_d.distance_to(_ship_rel_d) < RENDER_RANGE_M
		if _impact_nodes[k].visible:
			_impact_nodes[k].global_position = moon_to_world(point_d)
	var up := -model.get_gravity().normalized() if deployment.is_driveable() else model.basis.y
	(_refs["dash_label"] as Label3D).text = "SRV | %s\nSPD %5.1f m/s  G %.2f\nJUMP %3d%%  WHL %d/4\nPITCH %+3.0f ROLL %+3.0f\nBAY %s\n%s" % [
		deployment.get_state_name(),
		absf(model.get_forward_speed()) if deployment.is_driveable() else 0.0,
		get_apparent_accel_local().length() / SrvModelScript.STANDARD_GRAVITY,
		roundi(model.get_jump_fraction() * 100.0),
		model.wheels_grounded if deployment.is_driveable() else 0,
		rad_to_deg(asin(clampf(-model.basis.z.dot(up), -1.0, 1.0))),
		rad_to_deg(asin(clampf(-model.basis.x.dot(up), -1.0, 1.0))),
		"%.0f m" % get_bay_distance() if deployment.is_driveable() else "--",
		("TURRET %+.0f/%+.0f %s" % [
			rad_to_deg(turret.yaw_rad), rad_to_deg(turret.pitch_rad),
			"ARMED" if turret.is_reticle_visible() else "SAFE",
		]),
	]
