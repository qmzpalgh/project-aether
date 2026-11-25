class_name LandingModel
extends RefCounted
## Landing gear travel, touchdown gating, settle pose, and lift-off for a ship over PlanetTerrain.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const PlanetTerrainScript := preload("res://src/core/astro/planet_terrain.gd")

enum GearState { RETRACTED, DEPLOYING, DEPLOYED, RETRACTING }
enum State { AIRBORNE, SETTLING, LANDED }

const GEAR_TRAVEL_S := 2.0
const PAD_Y_M := -6.5
const BELLY_Y_M := -4.0
const PADS: Array[Vector3] = [
	Vector3(-2.4, PAD_Y_M, -7.5),
	Vector3(2.4, PAD_Y_M, -7.5),
	Vector3(3.4, PAD_Y_M, 6.0),
	Vector3(-3.4, PAD_Y_M, 6.0),
]
## Hull points that must never enter terrain.
const HULL_POINTS: Array[Vector3] = [
	Vector3(-2.6, -1.8, -10.0),
	Vector3(2.6, -1.8, -10.0),
	Vector3(-2.4, BELLY_Y_M, -4.5),
	Vector3(2.4, BELLY_Y_M, -4.5),
	Vector3(-2.4, BELLY_Y_M, 2.5),
	Vector3(2.4, BELLY_Y_M, 2.5),
	Vector3(-5.3, -1.2, 7.5),
	Vector3(5.3, -1.2, 7.5),
	Vector3(0.0, -1.7, 10.5),
	Vector3(-2.6, 1.7, -8.0),
	Vector3(2.6, 1.7, -8.0),
	Vector3(0.0, 3.3, 8.0),
]
const MAX_SINK_MPS := 4.0
const MAX_LATERAL_MPS := 3.0
const MAX_TILT_DEG := 15.0
const SETTLE_TIME_S := 1.0
const LIFTOFF_SPEED_MPS := 1.0
const LIFTOFF_GRACE_S := 1.5
const LIFTOFF_COMMAND := 0.2
const SAFE_IMPACT_MPS := 6.0
const IMPACT_DAMAGE_PER_MPS := 0.03
const RESTITUTION := 0.2


class Contact extends RefCounted:
	var touching: bool = false
	var pads_touching: int = 0
	var hull_touching: bool = false
	## Deepest penetration along `normal`.
	var depth_m: float = 0.0
	var normal: Vector3 = Vector3.UP


class Pose extends RefCounted:
	var position_d: Vector3dScript = null
	var basis: Basis = Basis.IDENTITY


var gear_state: int = GearState.RETRACTED
var gear_extension: float = 0.0
var state: int = State.AIRBORNE
var message: String = ""

var _settle_s: float = 0.0
var _grace_s: float = 0.0
var _from: Pose = null
var _to: Pose = null


func is_landed() -> bool:
	return state == State.LANDED


func is_grounded() -> bool:
	return state != State.AIRBORNE


func is_gear_down() -> bool:
	return gear_state == GearState.DEPLOYED


func get_gear_name() -> String:
	return ["UP", "DEPLOYING", "DOWN", "RETRACTING"][gear_state]


func toggle_gear() -> bool:
	if is_grounded():
		message = "GEAR LOCKED: ON SURFACE"
		return false
	if gear_state == GearState.RETRACTED or gear_state == GearState.RETRACTING:
		gear_state = GearState.DEPLOYING
	else:
		gear_state = GearState.RETRACTING
	message = ""
	return true


func retract_gear() -> void:
	if not is_grounded() and gear_state != GearState.RETRACTED:
		gear_state = GearState.RETRACTING


func step_gear(dt: float) -> void:
	_grace_s = maxf(_grace_s - dt, 0.0)
	if gear_state == GearState.DEPLOYING:
		gear_extension = minf(gear_extension + dt / GEAR_TRAVEL_S, 1.0)
		if gear_extension >= 1.0:
			gear_state = GearState.DEPLOYED
	elif gear_state == GearState.RETRACTING:
		gear_extension = maxf(gear_extension - dt / GEAR_TRAVEL_S, 0.0)
		if gear_extension <= 0.0:
			gear_state = GearState.RETRACTED


## Tests pads (gear down) and hull points against the terrain.
func evaluate_contact(
	position: Vector3dScript, basis: Basis, terrain: PlanetTerrainScript
) -> Contact:
	var c := Contact.new()
	var worst := 0.0
	var count := HULL_POINTS.size() + (PADS.size() if is_gear_down() else 0)
	for k in range(count):
		var is_pad := k >= HULL_POINTS.size()
		var local := PADS[k - HULL_POINTS.size()] if is_pad else HULL_POINTS[k]
		var s := terrain.sample(position.add(Vector3dScript.from_vector3(basis * local)))
		if s.altitude_m > 0.0:
			continue
		c.touching = true
		if is_pad:
			c.pads_touching += 1
		else:
			c.hull_touching = true
		var depth := -s.altitude_m * s.normal.dot(s.up)
		if depth >= worst:
			worst = depth
			c.depth_m = depth
			c.normal = s.normal
	return c


## "" when a contact may settle into a landing, otherwise the reason it is refused.
func get_touchdown_block_reason(
	contact: Contact, position: Vector3dScript, basis: Basis, velocity: Vector3, terrain: PlanetTerrainScript
) -> String:
	if not is_gear_down():
		return "GEAR NOT DOWN"
	if contact.pads_touching == 0 or contact.hull_touching:
		return "HULL CONTACT"
	var up := terrain.sample(position).up
	var sink := -velocity.dot(up)
	if sink > MAX_SINK_MPS:
		return "SINK RATE"
	if (velocity + up * sink).length() > MAX_LATERAL_MPS:
		return "DRIFT"
	var rest := compute_rest_pose(position, basis, terrain)
	if rad_to_deg(basis.y.angle_to(rest.basis.y)) > MAX_TILT_DEG:
		return "TILT"
	if rad_to_deg(up.angle_to(rest.basis.y)) > MAX_TILT_DEG * 1.5:
		return "SLOPE"
	return ""


## Pose with the four pads resting on the terrain plane below them, heading preserved.
func compute_rest_pose(
	position: Vector3dScript, basis: Basis, terrain: PlanetTerrainScript
) -> Pose:
	var ground: Array[Vector3] = []
	var mean := Vector3.ZERO
	for pad in PADS:
		var p := position.add(Vector3dScript.from_vector3(basis * pad))
		var g := terrain.sample(p)
		var point := (basis * pad) - g.up * g.altitude_m
		ground.append(point)
		mean += point * 0.25
	# Pads are ordered nose-port, nose-stbd, aft-stbd, aft-port; the diagonals span the plane.
	var normal := (ground[1] - ground[3]).cross(ground[0] - ground[2]).normalized()
	if normal.dot(basis.y) < 0.0:
		normal = -normal
	var pose := Pose.new()
	pose.basis = (Basis(Quaternion(basis.y.normalized(), normal)) * basis).orthonormalized()
	var pad_mean := Vector3.ZERO
	for pad in PADS:
		pad_mean += pose.basis * pad * 0.25
	# Only the normal offset matters; tangential drift would slide the ship sideways.
	pose.position_d = position.add(
		Vector3dScript.from_vector3(normal * normal.dot(mean - pad_mean))
	)
	return pose


func can_touch_down() -> bool:
	return state == State.AIRBORNE and _grace_s <= 0.0


func begin_settle(position: Vector3dScript, basis: Basis, terrain: PlanetTerrainScript) -> void:
	state = State.SETTLING
	message = ""
	_settle_s = 0.0
	_from = Pose.new()
	_from.position_d = position.duplicate()
	_from.basis = basis.orthonormalized()
	_to = compute_rest_pose(position, basis, terrain)


## Eases the ship onto its gear. Returns the current pose.
func step_settle(dt: float) -> Pose:
	if state == State.LANDED:
		return _to
	_settle_s += maxf(dt, 0.0)
	var t := clampf(_settle_s / SETTLE_TIME_S, 0.0, 1.0)
	if t >= 1.0:
		state = State.LANDED
		return _to
	var w := t * t * (3.0 - 2.0 * t)
	var pose := Pose.new()
	pose.position_d = _from.position_d.lerp(_to.position_d, w)
	pose.basis = Basis(
		_from.basis.get_rotation_quaternion().slerp(_to.basis.get_rotation_quaternion(), w)
	).orthonormalized()
	return pose


## Leaves the surface when a seated pilot commands lift.
func try_lift_off(heave_command: float, pilot_seated: bool, blocked: bool) -> bool:
	if state != State.LANDED or heave_command <= LIFTOFF_COMMAND:
		return false
	if not pilot_seated:
		return false
	if blocked:
		message = "SRV LIFT IN MOTION"
		return false
	state = State.AIRBORNE
	_grace_s = LIFTOFF_GRACE_S
	message = ""
	return true


static func compute_impact_damage(speed_mps: float) -> float:
	return maxf(speed_mps - SAFE_IMPACT_MPS, 0.0) * IMPACT_DAMAGE_PER_MPS
