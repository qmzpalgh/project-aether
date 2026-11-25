class_name SurfaceTransitionModel
extends RefCounted
## Seamless orbital-to-surface state machine: orbital cruise -> glide -> surface normal space -> landed,
## plus the planetary gravity and the blend that carries a ship from 0 g space to full surface weight.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const PlanetTerrainScript := preload("res://src/core/astro/planet_terrain.gd")

enum Phase { DEEP_SPACE, ORBITAL_CRUISE, GLIDE, SURFACE_FLIGHT, LANDED }
enum GlideEvent { NONE, COMPLETE, ABORTED }

const ORBITAL_CRUISE_ALTITUDE_M := 200000.0
## Normal-space altitude below which the ship flies in the body-fixed surface frame.
const SURFACE_FRAME_ALTITUDE_M := 30000.0
const SURFACE_MATCH_TIME_S := 15.0
const GLIDE_END_ALTITUDE_M := 3000.0
const GLIDE_START_SPEED_MPS := 2500.0
const GLIDE_END_SPEED_MPS := 150.0
const GLIDE_EARLY_EXIT_SPEED_MPS := 200.0
const GLIDE_MIN_PITCH_RAD := -PI / 3.0
const GLIDE_MAX_PITCH_RAD := -PI / 18.0
const GLIDE_ABORT_PITCH_RAD := PI / 18.0
const MAX_SUBSTEP_S := 1.0 / 60.0

var phase: int = Phase.DEEP_SPACE
var glide_speed_mps: float = 0.0
var glide_direction: Vector3dScript = null
## Height above terrain of the last glide step.
var glide_altitude_m: float = 0.0
var _glide_start_altitude_m: float = SURFACE_FRAME_ALTITUDE_M


func _init() -> void:
	glide_direction = Vector3dScript.zero()


func get_phase_name() -> String:
	return ["DEEP SPACE", "ORBITAL CRUISE", "GLIDE", "SURFACE FLIGHT", "LANDED"][phase]


## Re-derives the phase from the ship's situation. `in_surface_frame` is normal space fixed to the body.
func update_phase(
	altitude_m: float, cruising: bool, gliding: bool, in_surface_frame: bool, landed: bool
) -> int:
	if landed:
		phase = Phase.LANDED
	elif gliding:
		phase = Phase.GLIDE
	elif in_surface_frame:
		phase = Phase.SURFACE_FLIGHT
	elif cruising and altitude_m < ORBITAL_CRUISE_ALTITUDE_M:
		phase = Phase.ORBITAL_CRUISE
	else:
		phase = Phase.DEEP_SPACE
	return phase


## Newtonian gravity at a body-relative point, in body axes.
static func gravity_accel(rel: Vector3dScript, gm: float) -> Vector3:
	var r := rel.length()
	if r <= 0.0 or gm <= 0.0:
		return Vector3.ZERO
	return rel.mul_scalar(-gm / (r * r * r)).to_vector3()


## 0 at the top of the glide, 1 at the bottom.
func get_gravity_blend() -> float:
	if phase == Phase.SURFACE_FLIGHT or phase == Phase.LANDED:
		return 1.0
	if phase != Phase.GLIDE:
		return 0.0
	var s := 1.0 - _glide_fraction(glide_altitude_m)
	return s * s * (3.0 - 2.0 * s)


## Apparent acceleration felt inside the hull, in body axes.
func compute_interior_accel(gravity_body: Vector3, thrust_accel_body: Vector3) -> Vector3:
	match phase:
		Phase.LANDED:
			return gravity_body
		Phase.GLIDE:
			return gravity_body * get_gravity_blend()
		Phase.ORBITAL_CRUISE:
			return Vector3.ZERO
	return -thrust_accel_body


func begin_glide(altitude_agl_m: float) -> void:
	phase = Phase.GLIDE
	_glide_start_altitude_m = maxf(altitude_agl_m, GLIDE_END_ALTITUDE_M + 1.0)
	glide_altitude_m = altitude_agl_m
	glide_speed_mps = compute_glide_speed(altitude_agl_m)


## Constant-deceleration speed profile by height above terrain.
func compute_glide_speed(altitude_agl_m: float) -> float:
	var f := _glide_fraction(altitude_agl_m)
	# A glide entered low (ascent turned back down) starts proportionally slower.
	var top := lerpf(
		GLIDE_END_SPEED_MPS,
		GLIDE_START_SPEED_MPS,
		clampf(
			(_glide_start_altitude_m - GLIDE_END_ALTITUDE_M)
			/ (SURFACE_FRAME_ALTITUDE_M - GLIDE_END_ALTITUDE_M),
			0.0,
			1.0
		)
	)
	return sqrt(
		GLIDE_END_SPEED_MPS * GLIDE_END_SPEED_MPS
		+ (top * top - GLIDE_END_SPEED_MPS * GLIDE_END_SPEED_MPS) * f
	)


## Nose direction with its flight-path angle limited to the glide corridor.
static func clamp_glide_direction(heading: Vector3dScript, up: Vector3dScript) -> Vector3dScript:
	var sin_pitch := clampf(heading.dot(up), -1.0, 1.0)
	var horizontal := heading.sub(up.mul_scalar(sin_pitch))
	if horizontal.length() < 1e-6:
		horizontal = Vector3dScript.new(0.0, 1.0, 0.0).cross(up)
		if horizontal.length() < 1e-6:
			horizontal = Vector3dScript.new(1.0, 0.0, 0.0).cross(up)
	var pitch := clampf(asin(sin_pitch), GLIDE_MIN_PITCH_RAD, GLIDE_MAX_PITCH_RAD)
	return horizontal.normalized().mul_scalar(cos(pitch)).add(up.mul_scalar(sin(pitch)))


## Advances `rel` along the glide. Returns [GlideEvent, new_rel].
func step_glide(
	dt: float, rel: Vector3dScript, heading: Vector3dScript, terrain: PlanetTerrainScript
) -> Array:
	if phase != Phase.GLIDE or dt <= 0.0:
		return [GlideEvent.NONE, rel]
	var count := maxi(ceili(dt / MAX_SUBSTEP_S - 1e-9), 1)
	var sub := dt / count
	var pos := rel
	for _i in range(count):
		var up := pos.normalized()
		if heading.dot(up) > sin(GLIDE_ABORT_PITCH_RAD):
			return [GlideEvent.ABORTED, pos]
		glide_direction = clamp_glide_direction(heading, up)
		glide_speed_mps = compute_glide_speed(glide_altitude_m)
		pos = pos.add(glide_direction.mul_scalar(glide_speed_mps * sub))
		glide_altitude_m = terrain.altitude_approx(pos)
		if glide_altitude_m <= GLIDE_END_ALTITUDE_M:
			glide_speed_mps = minf(glide_speed_mps, GLIDE_END_SPEED_MPS)
			return [GlideEvent.COMPLETE, pos]
	return [GlideEvent.NONE, pos]


## Velocity handed to the flight model when the glide ends (also when ended early).
func get_exit_velocity() -> Vector3:
	return glide_direction.mul_scalar(
		minf(glide_speed_mps, GLIDE_EARLY_EXIT_SPEED_MPS)
	).to_vector3()


func _glide_fraction(altitude_agl_m: float) -> float:
	return clampf(
		(altitude_agl_m - GLIDE_END_ALTITUDE_M) / (_glide_start_altitude_m - GLIDE_END_ALTITUDE_M),
		0.0,
		1.0
	)
