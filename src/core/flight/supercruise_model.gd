class_name SupercruiseModel
extends RefCounted
## Headless Frame-Shift Drive: charge, gravity-well-capped cruise kinematics, SOI velocity match, and drop.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const CelestialBodyScript := preload("res://src/core/astro/celestial_body.gd")
const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")

enum State { NORMAL, CHARGING, SUPERCRUISE, COOLDOWN, DROP_GLIDE, SURFACE_GLIDE }
enum StepEvent { NONE, ENGAGED, CHARGE_ABORTED, DROP_MANUAL, DROP_ARRIVAL, DROP_EMERGENCY, SURFACE_GLIDE }

const C := StarSystemModelScript.LIGHT_SPEED_MPS
const V_MIN_MPS := 2500.0
const V_MAX_MPS := 2001.0 * C
const CHARGE_TIME_S := 5.0
const COOLDOWN_TIME_S := 4.0
const WELL_TIME_CONSTANT_S := 3.0
const WELL_DEPTH_COEFF := 10.0
const WELL_FACTOR_MAX := 6.0
const ACCEL_RATE := 1.0
const BRAKE_RATE := 1.5
const THROTTLE_RATE := 0.5
const DEFAULT_THROTTLE := 0.5
const SOI_MATCH_TIME_S := 2.0
const DROP_MAX_SPEED_MPS := 1.0e6
const OBSTRUCTION_MARGIN := 1.1
const MAX_SUBSTEP_S := 1.0 / 60.0
const MAX_SUBSTEPS := 64
## Assisted drop: glide to this point on the station spin axis, facing the docking slot (SystemFrame axes).
const GLIDE_TIME_S := 4.0
const GLIDE_END_DISTANCE_M := 1000.0
const ETA_STEP_S := 0.1
const ETA_MAX_STEPS := 2000
const ETA_MIN_ALIGNMENT := 0.5
const CHARGE_HEAT_W := 200000.0
const CRUISE_HEAT_W := 100000.0


class WellCap extends RefCounted:
	var speed_mps: float = 0.0
	var body_id: String = ""


var state: int = State.NORMAL
var throttle: float = DEFAULT_THROTTLE
var speed_mps: float = 0.0
var cap_mps: float = 0.0
var cap_body_id: String = ""
## True while the gravity well forced speed down during the last step.
var well_braking: bool = false
var soi_body_id: String = ""
var rel_pos_d: Vector3dScript = null
var charge_s: float = 0.0
var last_message: String = ""
## Landable body whose exclusion boundary starts a surface glide instead of a drop; "" disables it.
var surface_glide_body_id: String = ""
var last_drop_event: int = StepEvent.NONE

var _cooldown_s: float = 0.0
var _residual_v: Vector3dScript = null
var _match_s: float = SOI_MATCH_TIME_S
var _drop_requested: bool = false
var _glide_s: float = 0.0
var _glide_start: Vector3dScript = null
var _glide_start_basis: Basis = Basis.IDENTITY


func _init() -> void:
	rel_pos_d = Vector3dScript.zero()
	_residual_v = Vector3dScript.zero()


func is_cruising() -> bool:
	return state == State.SUPERCRUISE


func is_hatch_locked() -> bool:
	return (
		state == State.CHARGING
		or state == State.SUPERCRUISE
		or state == State.DROP_GLIDE
		or state == State.SURFACE_GLIDE
	)


func is_gliding() -> bool:
	return state == State.DROP_GLIDE


func is_surface_gliding() -> bool:
	return state == State.SURFACE_GLIDE


func get_state_name() -> String:
	return [
		"NORMAL SPACE",
		"FSD CHARGING",
		"SUPERCRUISE",
		"FSD COOLDOWN",
		"STATION APPROACH",
		"SURFACE GLIDE",
	][state]


## Leaves the surface glide for normal space.
func end_surface_glide() -> void:
	if state == State.SURFACE_GLIDE:
		state = State.COOLDOWN
		_cooldown_s = COOLDOWN_TIME_S
		speed_mps = 0.0
		last_message = ""


## Pulls back up out of the surface glide into Supercruise.
func abort_surface_glide(system: StarSystemModelScript) -> void:
	if state == State.SURFACE_GLIDE:
		state = State.SUPERCRUISE
		speed_mps = V_MIN_MPS
		last_message = "GLIDE ABORTED"
		_refresh_cap(system)


func get_heat_w() -> float:
	if state == State.CHARGING:
		return CHARGE_HEAT_W
	return CRUISE_HEAT_W if state == State.SUPERCRUISE else 0.0


## 0 = just crossed an SOI boundary, 1 = fully co-moving with `soi_body_id`.
func get_soi_match_fraction() -> float:
	var t := clampf(_match_s / SOI_MATCH_TIME_S, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


func get_ship_position_d(system: StarSystemModelScript) -> Vector3dScript:
	return system.get_position(soi_body_id).add(rel_pos_d)


## Velocity of the cruise frame itself (SOI body plus the decaying match residual), without FSD speed.
func get_frame_velocity_d(system: StarSystemModelScript) -> Vector3dScript:
	return system.get_velocity(soi_body_id).add(
		_residual_v.mul_scalar(1.0 - get_soi_match_fraction())
	)


static func compute_body_cap(body: CelestialBodyScript, distance_m: float) -> float:
	var alt := maxf(distance_m - body.get_exclusion_radius(), 0.0)
	var factor := WELL_FACTOR_MAX
	if body.gm > 0.0:
		factor = minf(1.0 + alt / (WELL_DEPTH_COEFF * sqrt(body.gm)), WELL_FACTOR_MAX)
	return minf(V_MIN_MPS + alt / WELL_TIME_CONSTANT_S * factor, V_MAX_MPS)


static func compute_cap(system: StarSystemModelScript, system_pos: Vector3dScript) -> WellCap:
	var result := WellCap.new()
	result.speed_mps = INF
	for id in system.body_order:
		var cap := compute_body_cap(system.get_body(id), system.get_distance_to(id, system_pos))
		if cap < result.speed_mps:
			result.speed_mps = cap
			result.body_id = id
	return result


## Returns "" when the drive may engage, otherwise the human-readable reason.
func get_engage_block_reason(
	system: StarSystemModelScript,
	ship_pos: Vector3dScript,
	heading: Vector3dScript
) -> String:
	var locked := system.find_mass_lock(ship_pos)
	if not locked.is_empty():
		return "MASS LOCKED: %s" % system.get_body(locked).display_name
	for id in system.body_order:
		var body := system.get_body(id)
		var to_body := system.get_position(id).sub(ship_pos)
		if (
			to_body.length() < body.get_exclusion_radius() * OBSTRUCTION_MARGIN
			and to_body.dot(heading) > 0.0
		):
			return "OBSTRUCTED: TURN AWAY FROM %s" % body.display_name
	return ""


func request_engage(
	system: StarSystemModelScript,
	ship_pos: Vector3dScript,
	heading: Vector3dScript
) -> bool:
	if state != State.NORMAL:
		last_message = "FSD NOT READY"
		return false
	last_message = get_engage_block_reason(system, ship_pos, heading)
	if not last_message.is_empty():
		return false
	state = State.CHARGING
	charge_s = 0.0
	return true


func cancel_charge() -> void:
	if state == State.CHARGING:
		state = State.NORMAL
		last_message = "CHARGE CANCELLED"


## Body offering an assisted drop at the current position, or "".
func find_drop_assist(system: StarSystemModelScript) -> String:
	if state != State.SUPERCRUISE:
		return ""
	var pos := get_ship_position_d(system)
	for id in system.body_order:
		if system.get_distance_to(id, pos) < system.get_body(id).drop_assist_range_m:
			return id
	return ""


func get_drop_block_reason(system: StarSystemModelScript) -> String:
	if state != State.SUPERCRUISE:
		return "NOT IN SUPERCRUISE"
	# The assisted glide sheds the speed and matches velocity itself.
	if not find_drop_assist(system).is_empty():
		return ""
	if speed_mps > DROP_MAX_SPEED_MPS:
		return "TOO FAST TO DROP"
	if get_soi_match_fraction() < 1.0:
		return "MATCHING ORBITAL VELOCITY"
	return ""


## Queues a drop for the next step.
func request_drop(system: StarSystemModelScript) -> bool:
	last_message = get_drop_block_reason(system)
	if not last_message.is_empty():
		return false
	_drop_requested = true
	return true


## Immediate drop regardless of speed (drive failure / empty tank).
func force_drop(system: StarSystemModelScript) -> int:
	if state != State.SUPERCRUISE:
		return StepEvent.NONE
	return _finish_drop(StepEvent.DROP_EMERGENCY, system)


func set_throttle(value: float) -> void:
	throttle = clampf(value, 0.0, 1.0)


## Advances timers outside of cruise. `ship_pos` / `frame_velocity` are only read when the charge completes.
func step_idle(
	dt: float,
	system: StarSystemModelScript,
	ship_pos: Vector3dScript,
	frame_velocity: Vector3dScript,
	heading: Vector3dScript
) -> int:
	if dt <= 0.0:
		return StepEvent.NONE
	if state == State.COOLDOWN:
		_cooldown_s -= dt
		if _cooldown_s <= 0.0:
			state = State.NORMAL
		return StepEvent.NONE
	if state != State.CHARGING:
		return StepEvent.NONE
	charge_s += dt
	if charge_s < CHARGE_TIME_S:
		return StepEvent.NONE
	last_message = get_engage_block_reason(system, ship_pos, heading)
	if not last_message.is_empty():
		state = State.NORMAL
		return StepEvent.CHARGE_ABORTED
	begin_cruise(system, ship_pos, frame_velocity)
	return StepEvent.ENGAGED


func begin_cruise(
	system: StarSystemModelScript,
	ship_pos: Vector3dScript,
	frame_velocity: Vector3dScript
) -> void:
	state = State.SUPERCRUISE
	throttle = DEFAULT_THROTTLE
	speed_mps = V_MIN_MPS
	last_message = ""
	_drop_requested = false
	soi_body_id = system.find_soi_body(ship_pos)
	rel_pos_d = ship_pos.sub(system.get_position(soi_body_id))
	_begin_match(frame_velocity.sub(system.get_velocity(soi_body_id)))
	_refresh_cap(system)


## Integrates cruise motion. Call after `system.advance(dt)`.
func step_cruise(dt: float, system: StarSystemModelScript, heading: Vector3dScript) -> int:
	if state != State.SUPERCRUISE or dt <= 0.0:
		return StepEvent.NONE
	if _drop_requested:
		return _finish_drop(StepEvent.DROP_MANUAL, system)

	well_braking = false
	var count := clampi(ceili(dt / MAX_SUBSTEP_S - 1e-9), 1, MAX_SUBSTEPS)
	var sub_dt := dt / count
	for _i in range(count):
		_step_speed(sub_dt, system)
		var residual := _residual_v.mul_scalar(1.0 - get_soi_match_fraction())
		var displacement := heading.mul_scalar(speed_mps).add(residual).mul_scalar(sub_dt)
		_match_s += sub_dt

		var hit_fraction := _sweep_exclusion(system, displacement)
		if hit_fraction <= 1.0:
			rel_pos_d = rel_pos_d.add(displacement.mul_scalar(hit_fraction))
			_refresh_cap(system)
			var clean := speed_mps <= DROP_MAX_SPEED_MPS and get_soi_match_fraction() >= 1.0
			clean = clean or not find_drop_assist(system).is_empty()
			return _finish_drop(
				StepEvent.DROP_ARRIVAL if clean else StepEvent.DROP_EMERGENCY, system
			)

		rel_pos_d = rel_pos_d.add(displacement)
		_update_soi(system)
	_clamp_to_cap(system)
	return StepEvent.NONE


func _step_speed(dt: float, system: StarSystemModelScript) -> void:
	_clamp_to_cap(system)
	var target := clampf(throttle * cap_mps, V_MIN_MPS, cap_mps)
	if speed_mps < target:
		speed_mps = minf(speed_mps * exp(ACCEL_RATE * dt), target)
	else:
		speed_mps = maxf(speed_mps * exp(-BRAKE_RATE * dt), target)


## Involuntary gravity-well braking: speed never exceeds the local cap.
func _clamp_to_cap(system: StarSystemModelScript) -> void:
	_refresh_cap(system)
	if speed_mps > cap_mps:
		well_braking = true
		speed_mps = cap_mps


func _refresh_cap(system: StarSystemModelScript) -> void:
	var cap := compute_cap(system, get_ship_position_d(system))
	cap_mps = cap.speed_mps
	cap_body_id = cap.body_id


func _update_soi(system: StarSystemModelScript) -> void:
	var pos := get_ship_position_d(system)
	var next_id := system.find_soi_body(pos, soi_body_id)
	if next_id == soi_body_id:
		return
	var frame_v := get_frame_velocity_d(system)
	soi_body_id = next_id
	rel_pos_d = pos.sub(system.get_position(next_id))
	_begin_match(frame_v.sub(system.get_velocity(next_id)))


func _begin_match(residual: Vector3dScript) -> void:
	_residual_v = residual
	_match_s = 0.0


## Earliest fraction in [0, 1] at which the displacement enters an exclusion sphere, or INF.
func _sweep_exclusion(system: StarSystemModelScript, displacement: Vector3dScript) -> float:
	var start := get_ship_position_d(system)
	var best := INF
	var a := displacement.length_squared()
	if a <= 0.0:
		return best
	for id in system.body_order:
		var radius := system.get_body(id).get_exclusion_radius()
		# Exact for the SOI body; heliocentric difference (sub-mm) for the rest.
		var rel := rel_pos_d if id == soi_body_id else start.sub(system.get_position(id))
		var b := rel.dot(displacement)
		if b >= 0.0:
			continue
		var c := rel.length_squared() - radius * radius
		if c <= 0.0:
			return 0.0
		var disc := b * b - a * c
		if disc < 0.0:
			continue
		# Numerically stable smaller root of a t^2 + 2 b t + c.
		var t := c / (-b + sqrt(disc))
		if t <= 1.0:
			best = minf(best, t)
	return best


## Starts easing toward the docking approach; `start_basis` is the attitude to turn from.
func set_glide_attitude(start_basis: Basis) -> void:
	_glide_start_basis = start_basis.orthonormalized()


## Advances the assisted drop. Radius shrinks logarithmically while the bearing arcs around the station,
## so the path is continuous and can never pass inside GLIDE_END_DISTANCE_M. Returns the new attitude.
func step_glide(dt: float) -> Basis:
	if state != State.DROP_GLIDE:
		return _glide_start_basis
	_glide_s += maxf(dt, 0.0)
	var t := clampf(_glide_s / GLIDE_TIME_S, 0.0, 1.0)
	var w := t * t * (3.0 - 2.0 * t)
	var prev := rel_pos_d
	var slot := Vector3dScript.new(0.0, 0.0, 1.0)
	if t >= 1.0:
		rel_pos_d = slot.mul_scalar(GLIDE_END_DISTANCE_M)
		speed_mps = 0.0
		state = State.COOLDOWN
		_cooldown_s = COOLDOWN_TIME_S
		return Basis.IDENTITY
	var r0 := _glide_start.length()
	var radius := r0 * pow(GLIDE_END_DISTANCE_M / r0, w)
	var d0 := _glide_start.normalized()
	var cos_angle := clampf(d0.dot(slot), -1.0, 1.0)
	var side := slot.sub(d0.mul_scalar(cos_angle))
	if side.length() < 1e-6:
		side = Vector3dScript.new(0.0, 1.0, 0.0).cross(d0)
	var angle := acos(cos_angle) * w
	rel_pos_d = (
		d0.mul_scalar(cos(angle)).add(side.normalized().mul_scalar(sin(angle))).mul_scalar(radius)
	)
	if dt > 0.0:
		speed_mps = rel_pos_d.distance_to(prev) / dt
	return Basis(
		_glide_start_basis.get_rotation_quaternion().slerp(Quaternion.IDENTITY, w)
	).orthonormalized()


## Predicted seconds to a body's arrival boundary at the current throttle, replaying the acceleration and
## gravity-well curve along the straight line. INF when not cruising toward it.
func estimate_eta_s(
	system: StarSystemModelScript,
	target_id: String,
	heading: Vector3dScript
) -> float:
	if state != State.SUPERCRUISE:
		return INF
	var start := get_ship_position_d(system)
	var to_target := system.get_position(target_id).sub(start)
	var dir := to_target.normalized()
	if dir.dot(heading) < ETA_MIN_ALIGNMENT:
		return INF
	var total := to_target.length() - system.get_body(target_id).get_exclusion_radius()

	var bodies: Array[CelestialBodyScript] = []
	var along := PackedFloat64Array()
	var dist_sq := PackedFloat64Array()
	for id in system.body_order:
		var rel := system.get_position(id).sub(start)
		bodies.append(system.get_body(id))
		along.append(rel.dot(dir))
		dist_sq.append(rel.length_squared())

	var travelled := 0.0
	var elapsed := 0.0
	var v := maxf(speed_mps, V_MIN_MPS)
	for _i in range(ETA_MAX_STEPS):
		var remaining := total - travelled
		if remaining <= 1.0:
			return elapsed
		var cap := INF
		for k in range(bodies.size()):
			var d2 := dist_sq[k] - 2.0 * travelled * along[k] + travelled * travelled
			cap = minf(cap, compute_body_cap(bodies[k], sqrt(maxf(d2, 0.0))))
		v = minf(v, cap)
		# Mean speed over the step, so coarse steps stay accurate while accelerating.
		var dt := minf(ETA_STEP_S, 0.2 * remaining / v + 0.02)
		var target_v := clampf(throttle * cap, V_MIN_MPS, cap)
		var next_v := (
			minf(v * exp(ACCEL_RATE * dt), target_v)
			if v < target_v
			else maxf(v * exp(-BRAKE_RATE * dt), target_v)
		)
		var step := 0.5 * (v + next_v) * dt
		if step >= remaining:
			return elapsed + dt * remaining / step
		travelled += step
		elapsed += dt
		v = next_v
	return INF


func _finish_drop(event: int, system: StarSystemModelScript) -> int:
	last_drop_event = event
	var assist := find_drop_assist(system)
	if not assist.is_empty():
		rel_pos_d = get_ship_position_d(system).sub(system.get_position(assist))
		soi_body_id = assist
		_begin_match(Vector3dScript.zero())
		_glide_start = rel_pos_d.duplicate()
		_glide_s = 0.0
		state = State.DROP_GLIDE
		well_braking = false
		_drop_requested = false
		last_message = ""
		return event
	if event == StepEvent.DROP_ARRIVAL and soi_body_id == surface_glide_body_id:
		last_drop_event = StepEvent.SURFACE_GLIDE
		state = State.SURFACE_GLIDE
		well_braking = false
		last_message = ""
		return StepEvent.SURFACE_GLIDE
	state = State.COOLDOWN
	_cooldown_s = COOLDOWN_TIME_S * (2.0 if event == StepEvent.DROP_EMERGENCY else 1.0)
	speed_mps = 0.0
	well_braking = false
	_drop_requested = false
	last_message = "EMERGENCY DROP" if event == StepEvent.DROP_EMERGENCY else ""
	return event
