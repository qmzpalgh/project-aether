class_name KeplerOrbit
extends RefCounted
## Analytic 64-bit Keplerian rail around a parent body. SystemFrame axes: +Y is the ecliptic normal.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const MAX_NEWTON_ITERATIONS := 12
const NEWTON_TOLERANCE := 1e-14

var semi_major_axis_m: float = 1.0
var eccentricity: float = 0.0
var mean_anomaly_epoch_rad: float = 0.0
var mu: float = 1.0
var epoch_s: float = 0.0
## Perifocal unit axes (toward periapsis, and 90 degrees ahead of it in the direction of motion).
var axis_p: Vector3dScript = null
var axis_q: Vector3dScript = null


## Builds an orbit from classical elements (radians).
static func from_elements(
	a_m: float,
	e: float,
	inclination: float,
	raan: float,
	arg_periapsis: float,
	mean_anomaly: float,
	p_mu: float
) -> KeplerOrbit:
	var o := new()
	o.semi_major_axis_m = a_m
	o.eccentricity = clampf(e, 0.0, 0.99)
	o.mean_anomaly_epoch_rad = mean_anomaly
	o.mu = p_mu
	var co := cos(raan)
	var so := sin(raan)
	var cw := cos(arg_periapsis)
	var sw := sin(arg_periapsis)
	var ci := cos(inclination)
	var si := sin(inclination)
	o.axis_p = _from_standard(co * cw - so * sw * ci, so * cw + co * sw * ci, sw * si)
	o.axis_q = _from_standard(-co * sw - so * cw * ci, -so * sw + co * cw * ci, cw * si)
	return o


## Builds a circular orbit passing through `rel_pos` at `p_epoch_s`, moving toward `heading`.
static func circular_through(
	rel_pos: Vector3dScript,
	heading: Vector3dScript,
	p_mu: float,
	p_epoch_s: float
) -> KeplerOrbit:
	var o := new()
	o.semi_major_axis_m = rel_pos.length()
	o.mu = p_mu
	o.epoch_s = p_epoch_s
	o.axis_p = rel_pos.normalized()
	var tangent := heading.sub(o.axis_p.mul_scalar(heading.dot(o.axis_p)))
	if tangent.length() < 1e-3:
		tangent = Vector3dScript.new(0.0, 1.0, 0.0).cross(o.axis_p)
	if tangent.length() < 1e-3:
		tangent = Vector3dScript.new(1.0, 0.0, 0.0).cross(o.axis_p)
	# Re-orthogonalize after normalizing so the rail passes through `rel_pos` with zero radial rate.
	tangent = tangent.normalized()
	o.axis_q = tangent.sub(o.axis_p.mul_scalar(tangent.dot(o.axis_p))).normalized()
	return o


func get_mean_motion() -> float:
	return sqrt(mu / (semi_major_axis_m * semi_major_axis_m * semi_major_axis_m))


func get_period_s() -> float:
	return TAU / get_mean_motion()


func solve_eccentric_anomaly(time_s: float) -> float:
	var m := fposmod(mean_anomaly_epoch_rad + get_mean_motion() * (time_s - epoch_s), TAU)
	if eccentricity == 0.0:
		return m
	var ecc_anomaly := m if eccentricity < 0.8 else PI
	for _i in range(MAX_NEWTON_ITERATIONS):
		var step := (
			(ecc_anomaly - eccentricity * sin(ecc_anomaly) - m)
			/ (1.0 - eccentricity * cos(ecc_anomaly))
		)
		ecc_anomaly -= step
		if absf(step) < NEWTON_TOLERANCE:
			break
	return ecc_anomaly


## Parent-relative position in metres.
func get_position(time_s: float) -> Vector3dScript:
	var ea := solve_eccentric_anomaly(time_s)
	var x := semi_major_axis_m * (cos(ea) - eccentricity)
	var y := semi_major_axis_m * sqrt(1.0 - eccentricity * eccentricity) * sin(ea)
	return axis_p.mul_scalar(x).add(axis_q.mul_scalar(y))


## Parent-relative velocity in m/s.
func get_velocity(time_s: float) -> Vector3dScript:
	var ea := solve_eccentric_anomaly(time_s)
	var ea_dot := get_mean_motion() / (1.0 - eccentricity * cos(ea))
	var vx := -semi_major_axis_m * sin(ea) * ea_dot
	var vy := (
		semi_major_axis_m * sqrt(1.0 - eccentricity * eccentricity) * cos(ea) * ea_dot
	)
	return axis_p.mul_scalar(vx).add(axis_q.mul_scalar(vy))


static func _from_standard(x: float, y: float, z: float) -> Vector3dScript:
	return Vector3dScript.new(x, z, -y)
