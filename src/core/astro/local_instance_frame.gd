class_name LocalInstanceFrame
extends RefCounted
## Non-rotating, co-moving local frame with a 64-bit origin: anchor body + optional circular rail + offset.
##
## Ship flight state lives in this frame. `rebase` moves the origin onto the ship so local coordinates
## stay small enough to narrow to 32-bit without jitter anywhere in the star system.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const KeplerOrbitScript := preload("res://src/core/astro/kepler_orbit.gd")
const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")

const REBASE_THRESHOLD_M := 2000.0

var anchor_body_id: String = StarSystemModelScript.STATION
var rail: KeplerOrbitScript = null
var offset_d: Vector3dScript = null
var rebase_count: int = 0

var _residual_v: Vector3dScript = null
var _match_s: float = 0.0
var _match_duration_s: float = 0.0


func _init() -> void:
	offset_d = Vector3dScript.zero()


## Rigidly co-moves with a body at a fixed inertial-axes offset.
func anchor_to_body(body_id: String, rel_pos: Vector3dScript) -> void:
	anchor_body_id = body_id
	rail = null
	_residual_v = null
	offset_d = rel_pos.duplicate()


## Leaves the orbit rail for a body-fixed frame; the orbital velocity bleeds off over `duration_s`.
func begin_surface_match(system: StarSystemModelScript, duration_s: float) -> void:
	if rail == null:
		return
	offset_d = get_anchor_relative_origin(system)
	_residual_v = rail.get_velocity(system.time_s)
	rail = null
	_match_s = 0.0
	_match_duration_s = maxf(duration_s, 1e-3)


## Advances the surface velocity match; position-continuous.
func step_surface_match(dt: float) -> void:
	if _residual_v == null or dt <= 0.0:
		return
	offset_d = offset_d.add(_residual_v.mul_scalar((1.0 - get_surface_match_fraction()) * dt))
	_match_s += dt
	if _match_s >= _match_duration_s:
		_residual_v = null


## 0 = still at orbital velocity (free fall), 1 = fixed to the body (full weight). 0 on a rail.
func get_surface_match_fraction() -> float:
	if rail != null:
		return 0.0
	if _residual_v == null:
		return 1.0
	var t := clampf(_match_s / _match_duration_s, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## Follows a circular free-fall orbit through `rel_pos` about the body.
func anchor_to_parking_orbit(
	system: StarSystemModelScript,
	body_id: String,
	rel_pos: Vector3dScript,
	heading: Vector3dScript
) -> void:
	anchor_body_id = body_id
	_residual_v = null
	rail = KeplerOrbitScript.circular_through(
		rel_pos, heading, system.get_body(body_id).gm, system.time_s
	)
	offset_d = Vector3dScript.zero()


## Origin relative to the anchor body.
func get_anchor_relative_origin(system: StarSystemModelScript) -> Vector3dScript:
	if rail == null:
		return offset_d.duplicate()
	return rail.get_position(system.time_s).add(offset_d)


func get_origin_d(system: StarSystemModelScript) -> Vector3dScript:
	return system.get_position(anchor_body_id).add(get_anchor_relative_origin(system))


func get_origin_velocity_d(system: StarSystemModelScript) -> Vector3dScript:
	var v := system.get_velocity(anchor_body_id)
	if _residual_v != null:
		v = v.add(_residual_v.mul_scalar(1.0 - get_surface_match_fraction()))
	return v if rail == null else v.add(rail.get_velocity(system.time_s))


func local_to_system(system: StarSystemModelScript, local_d: Vector3dScript) -> Vector3dScript:
	return get_origin_d(system).add(local_d)


func system_to_local(system: StarSystemModelScript, system_pos: Vector3dScript) -> Vector3dScript:
	return system_pos.sub(get_origin_d(system))


## Body position in local coordinates; never touches heliocentric magnitudes for the anchor itself.
func body_to_local(system: StarSystemModelScript, body_id: String) -> Vector3dScript:
	if body_id == anchor_body_id:
		return get_anchor_relative_origin(system).negated()
	return system_to_local(system, system.get_position(body_id))


func needs_rebase(local_d: Vector3dScript) -> bool:
	return local_d.length_squared() > REBASE_THRESHOLD_M * REBASE_THRESHOLD_M


## Moves the origin by `local_shift`; callers subtract the same shift from every local coordinate.
func rebase(local_shift: Vector3dScript) -> void:
	offset_d = offset_d.add(local_shift)
	rebase_count += 1
