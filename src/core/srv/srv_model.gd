class_name SrvModel
extends RefCounted
## Headless wheeled Surface Recon Vehicle: raycast suspension, friction-circle traction, jump thrusters, and
## airborne attitude control, integrated at 240 Hz in 64-bit body-relative coordinates.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const PlanetTerrainScript := preload("res://src/core/astro/planet_terrain.gd")
const SurfaceTransitionModelScript := preload("res://src/core/flight/surface_transition_model.gd")

const STANDARD_GRAVITY := 9.81
const MASS_KG := 1800.0
const INERTIA := Vector3(1830.0, 2460.0, 822.0)
const WHEEL_POINTS: Array[Vector3] = [
	Vector3(-1.05, -0.15, -1.25),
	Vector3(1.05, -0.15, -1.25),
	Vector3(-1.05, -0.15, 1.25),
	Vector3(1.05, -0.15, 1.25),
]
const WHEEL_RADIUS_M := 0.4
const SUSPENSION_LENGTH_M := 0.32
const SUSPENSION_TRAVEL_M := 0.5
const SPRING_NPM := 11000.0
const DAMPER_NSPM := 2200.0
const BUMP_STOP_NPM := 80000.0
const FRICTION_MU := 0.95
const DRIVE_FORCE_N := 1800.0
const BRAKE_STIFFNESS := 6000.0
const LATERAL_STIFFNESS := 9000.0
const ROLLING_DRAG := 6.0
const TOP_SPEED_MPS := 30.0
const STEER_MAX_RAD := 0.5236
const STEER_MIN_RAD := 0.1396
const STEER_RATE_RAD_S := 1.6
const JUMP_FORCE_N := 9900.0
const JUMP_CAPACITY_S := 3.0
const JUMP_RECHARGE_RATE := 0.5
const AIR_RATE_RAD_S := 1.2
const AIR_RATE_GAIN := 4.0
const AIR_LEVEL_GAIN := 1.6
const AIR_MAX_ALPHA := 3.0
const CHASSIS_POINTS: Array[Vector3] = [
	Vector3(-1.1, -0.3, -1.7),
	Vector3(1.1, -0.3, -1.7),
	Vector3(-1.1, -0.3, 1.7),
	Vector3(1.1, -0.3, 1.7),
	Vector3(-0.8, 0.95, -0.9),
	Vector3(0.8, 0.95, -0.9),
	Vector3(-0.8, 0.95, 1.1),
	Vector3(0.8, 0.95, 1.1),
]
const CHASSIS_NPM := 60000.0
const CHASSIS_NSPM := 6000.0
const CHASSIS_MU := 0.5
const SUBSTEP_S := 1.0 / 240.0
const MAX_SPEED_MPS := 80.0
const SLEEP_SPEED_MPS := 0.12
const SLEEP_TIME_S := 0.4
const RIGHTING_DELAY_S := 1.5


class ControlInput extends RefCounted:
	## Throttle -1..1, steer -1 (left)..1 (right).
	var throttle: float = 0.0
	var steer: float = 0.0
	var handbrake: bool = false
	var jump: bool = false
	## Airborne pitch (nose up +) and roll (left +).
	var pitch: float = 0.0
	var roll: float = 0.0


var position_d: Vector3dScript = null
var basis: Basis = Basis.IDENTITY
var velocity: Vector3 = Vector3.ZERO
## World-axes angular velocity.
var angular_velocity: Vector3 = Vector3.ZERO
var terrain: PlanetTerrainScript = null
var gm: float = 0.0

var steer_rad: float = 0.0
var jump_charge_s: float = JUMP_CAPACITY_S
var jump_active: bool = false
var wheels_grounded: int = 0
var wheel_compression: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var wheel_slip: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var wheel_spin_rad: float = 0.0
var asleep: bool = false
## Specific force felt by the driver, in body axes (gravity-like direction), m/s^2.
var apparent_accel_body: Vector3 = Vector3.ZERO

var _sleep_s: float = 0.0
var _rollover_s: float = 0.0


func _init(p_terrain: PlanetTerrainScript = null, p_gm: float = 0.0) -> void:
	terrain = p_terrain
	gm = p_gm
	position_d = Vector3dScript.zero()


func reset(
	p_position: Vector3dScript, p_basis: Basis, p_velocity: Vector3 = Vector3.ZERO
) -> void:
	position_d = p_position.duplicate()
	basis = p_basis.orthonormalized()
	velocity = p_velocity
	angular_velocity = Vector3.ZERO
	steer_rad = 0.0
	wake()


func wake() -> void:
	asleep = false
	_sleep_s = 0.0


func get_gravity() -> Vector3:
	return SurfaceTransitionModelScript.gravity_accel(position_d, gm)


func get_forward_speed() -> float:
	return velocity.dot(-basis.z)


func get_speed() -> float:
	return velocity.length()


func is_grounded() -> bool:
	return wheels_grounded >= 2


func get_jump_fraction() -> float:
	return jump_charge_s / JUMP_CAPACITY_S


## Height of the CoM above the terrain when resting level on its springs.
func get_rest_height() -> float:
	var sag := MASS_KG * get_gravity().length() / (4.0 * SPRING_NPM)
	return -WHEEL_POINTS[0].y + SUSPENSION_LENGTH_M + WHEEL_RADIUS_M - sag


## Pose resting on the terrain below `position`, facing as close as possible to `p_basis`.
func compute_rest_pose(position: Vector3dScript, p_basis: Basis) -> Transform3D:
	var ground: Array[Vector3] = []
	var mean := Vector3.ZERO
	for w in WHEEL_POINTS:
		var rel := p_basis * w
		var s := terrain.sample(position.add(Vector3dScript.from_vector3(rel)))
		var point := rel - s.up * s.altitude_m
		ground.append(point)
		mean += point * 0.25
	var normal := (ground[1] - ground[2]).cross(ground[0] - ground[3]).normalized()
	if normal.dot(p_basis.y) < 0.0:
		normal = -normal
	var b := (Basis(Quaternion(p_basis.y.normalized(), normal)) * p_basis).orthonormalized()
	var up := position.normalized().to_vector3()
	# Vertical-only offset keeps the pose directly below the requested point.
	var drop := normal.dot(mean) / normal.dot(up) + get_rest_height()
	return Transform3D(b, up * drop)


func step(dt: float, control: ControlInput) -> void:
	if dt <= 0.0:
		return
	var idle := absf(control.throttle) < 0.01 and not control.jump
	if asleep:
		if idle:
			jump_charge_s = minf(jump_charge_s + JUMP_RECHARGE_RATE * dt, JUMP_CAPACITY_S)
			jump_active = false
			apparent_accel_body = basis.inverse() * get_gravity()
			return
		wake()

	# One terrain facet per wheel per tick; the substeps see fixed planes.
	var planes_n: Array[Vector3] = []
	var planes_p: Array[Vector3] = []
	var origin := position_d.duplicate()
	for w in WHEEL_POINTS:
		var rel := basis * w
		var s := terrain.sample(origin.add(Vector3dScript.from_vector3(rel)))
		planes_n.append(s.normal)
		planes_p.append(rel - s.up * s.altitude_m)

	var gravity := get_gravity()
	var up_dir := -gravity.normalized() if gravity != Vector3.ZERO else basis.y
	var count := maxi(ceili(dt / SUBSTEP_S - 1e-9), 1)
	var h := dt / count
	var offset := Vector3.ZERO
	var specific := Vector3.ZERO
	for _i in range(count):
		specific += _substep(h, control, gravity, up_dir, planes_n, planes_p, offset) / count
		offset += velocity * h
	position_d = origin.add(Vector3dScript.from_vector3(offset))
	basis = basis.orthonormalized()
	apparent_accel_body = basis.inverse() * -specific
	wheel_spin_rad = wrapf(wheel_spin_rad + get_forward_speed() / WHEEL_RADIUS_M * dt, -PI, PI)

	if wheels_grounded >= 3 and idle and velocity.length() < SLEEP_SPEED_MPS and angular_velocity.length() < 0.1:
		_sleep_s += dt
		if _sleep_s >= SLEEP_TIME_S:
			asleep = true
			velocity = Vector3.ZERO
			angular_velocity = Vector3.ZERO
	else:
		_sleep_s = 0.0


## Integrates one substep; returns the non-gravitational acceleration.
func _substep(
	h: float,
	control: ControlInput,
	gravity: Vector3,
	up_dir: Vector3,
	planes_n: Array[Vector3],
	planes_p: Array[Vector3],
	offset: Vector3
) -> Vector3:
	var force := Vector3.ZERO
	var torque := Vector3.ZERO
	var fwd_speed := get_forward_speed()
	var speed_fraction := clampf(absf(fwd_speed) / TOP_SPEED_MPS, 0.0, 1.0)
	var steer_target := -control.steer * lerpf(STEER_MAX_RAD, STEER_MIN_RAD, speed_fraction)
	steer_rad = move_toward(steer_rad, steer_target, STEER_RATE_RAD_S * h)

	var up := basis.y
	wheels_grounded = 0
	for k in range(4):
		var rel := basis * WHEEL_POINTS[k]
		var n := planes_n[k]
		var cos_up := n.dot(up)
		wheel_slip[k] = 0.0
		if cos_up < 0.25:
			wheel_compression[k] = 0.0
			continue
		var travel := (rel + offset - planes_p[k]).dot(n) / cos_up
		var compression := SUSPENSION_LENGTH_M + WHEEL_RADIUS_M - travel
		if compression <= 0.0:
			wheel_compression[k] = 0.0
			continue
		wheels_grounded += 1
		wheel_compression[k] = compression
		var arm := rel - up * travel
		var v := velocity + angular_velocity.cross(arm)
		var normal_force := (
			SPRING_NPM * compression - DAMPER_NSPM * v.dot(n) / cos_up
			+ BUMP_STOP_NPM * maxf(compression - SUSPENSION_TRAVEL_M, 0.0)
		)
		normal_force = maxf(normal_force, 0.0)

		var heading := -basis.z
		if k < 2:
			heading = heading.rotated(up, steer_rad)
		heading = (heading - n * heading.dot(n)).normalized()
		var side := heading.cross(n)
		var v_long := v.dot(heading)
		var v_lat := v.dot(side)
		var f_long := -ROLLING_DRAG * v_long
		if control.handbrake or control.throttle * v_long < -0.3:
			f_long -= BRAKE_STIFFNESS * v_long
		elif absf(control.throttle) > 0.01:
			var headroom := clampf(1.0 - absf(v_long) / TOP_SPEED_MPS, 0.0, 1.0)
			f_long += control.throttle * DRIVE_FORCE_N * minf(headroom * 4.0, 1.0)
		elif absf(v_long) < 1.0:
			# Parking hold; otherwise the SRV would creep down every slope.
			f_long -= BRAKE_STIFFNESS * v_long
		var friction := heading * f_long - side * (LATERAL_STIFFNESS * v_lat)
		var limit := FRICTION_MU * normal_force
		var demand := friction.length()
		if demand > limit:
			friction *= limit / demand
			wheel_slip[k] = demand / maxf(limit, 1.0) - 1.0
		var f := n * normal_force + friction
		force += f
		torque += arm.cross(f)

	for k in range(CHASSIS_POINTS.size()):
		var arm := basis * CHASSIS_POINTS[k]
		var plane := k % 4
		var n := planes_n[plane]
		var depth := -(arm + offset - planes_p[plane]).dot(n)
		if depth <= 0.0:
			continue
		var v := velocity + angular_velocity.cross(arm)
		var normal_force := maxf(CHASSIS_NPM * depth - CHASSIS_NSPM * v.dot(n), 0.0)
		var v_t := v - n * v.dot(n)
		var f := n * normal_force - v_t.limit_length(1.0) * (CHASSIS_MU * normal_force)
		force += f
		torque += arm.cross(f)

	jump_active = control.jump and jump_charge_s > 0.0
	if jump_active:
		force += up * JUMP_FORCE_N
		jump_charge_s = maxf(jump_charge_s - h, 0.0)
	elif wheels_grounded >= 2:
		jump_charge_s = minf(jump_charge_s + JUMP_RECHARGE_RATE * h, JUMP_CAPACITY_S)

	var inv := basis.inverse()
	var alpha := inv * torque / INERTIA
	_rollover_s = _rollover_s + h if up.dot(up_dir) < 0.35 and wheels_grounded < 2 else 0.0
	if wheels_grounded == 0 or _rollover_s > RIGHTING_DELAY_S:
		alpha += _air_control(control, inv, up, up_dir)
	angular_velocity += basis * alpha * h

	var accel := force / MASS_KG
	velocity += (accel + gravity) * h
	velocity = velocity.limit_length(MAX_SPEED_MPS)
	angular_velocity = angular_velocity.limit_length(6.0)
	var w := angular_velocity.length()
	if w > 1e-7:
		basis = Basis(angular_velocity / w, w * h) * basis
	return accel


## Reaction-wheel style rate control with auto-level when the stick is centred.
func _air_control(control: ControlInput, inv: Basis, up: Vector3, up_dir: Vector3) -> Vector3:
	var target := Vector3(control.pitch, 0.0, control.roll) * AIR_RATE_RAD_S
	var level := up.cross(up_dir)
	if up.dot(up_dir) < 0.0 and level.length() < 0.2:
		level = basis.z
	var level_body := inv * level.normalized() * up.angle_to(up_dir) * AIR_LEVEL_GAIN if level != Vector3.ZERO else Vector3.ZERO
	if absf(control.pitch) < 0.01:
		target.x = level_body.x
	if absf(control.roll) < 0.01:
		target.z = level_body.z
	var rate := inv * angular_velocity
	var gain := (target - rate) * AIR_RATE_GAIN
	var limit := AIR_MAX_ALPHA * (3.0 if _rollover_s > RIGHTING_DELAY_S else 1.0)
	return gain.clamp(Vector3.ONE * -limit, Vector3.ONE * limit)
