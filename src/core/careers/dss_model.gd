class_name DssModel
extends RefCounted
## Detailed Surface Scanner: probe ballistics and spherical coverage of one body at a time.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const POINTS := 400
const CAP_RAD := 0.7853981633974483  # 45 deg
const MAPPED_FRACTION := 0.9
const EFFICIENT_PROBES := 8
const FLIGHT_TIME_S := 2.0
const MAX_RANGE_RADII := 12.0
const LIMB_MAX := 1.6
const MAP_VALUE := 3000
const EFFICIENCY_BONUS := 1.5


class Survey extends RefCounted:
	var covered: PackedByteArray = PackedByteArray()
	var probes_used: int = 0
	var mapped: bool = false


var surveys: Dictionary = {}
var in_flight: Array = []
static var _points: PackedVector3Array = PackedVector3Array()


static func get_points() -> PackedVector3Array:
	if _points.is_empty():
		var golden := PI * (3.0 - sqrt(5.0))
		for k in range(POINTS):
			var y := 1.0 - 2.0 * (k + 0.5) / POINTS
			var r := sqrt(1.0 - y * y)
			_points.append(Vector3(cos(golden * k) * r, y, sin(golden * k) * r))
	return _points


func get_survey(key: String) -> Survey:
	if not surveys.has(key):
		var s := Survey.new()
		s.covered.resize(POINTS)
		surveys[key] = s
	return surveys[key]


func is_mapped(key: String) -> bool:
	return surveys.has(key) and (surveys[key] as Survey).mapped


func get_coverage(key: String) -> float:
	if not surveys.has(key):
		return 0.0
	return float((surveys[key] as Survey).covered.count(1)) / POINTS


## Unit impact direction for a probe fired along `heading`, or zero when it misses.
## Shots past the limb curve around to the far side, deeper the wider the miss.
static func compute_impact(rel: Vector3dScript, heading: Vector3dScript, radius_m: float) -> Vector3:
	var closest := -rel.dot(heading)
	if closest <= 0.0:
		return Vector3.ZERO
	var perp := rel.add(heading.mul_scalar(closest))
	var b := perp.length()
	var ratio := b / radius_m
	if ratio > LIMB_MAX:
		return Vector3.ZERO
	if ratio <= 1.0:
		var back := sqrt(maxf(radius_m * radius_m - b * b, 0.0))
		return rel.add(heading.mul_scalar(closest - back)).normalized().to_vector3()
	var side := perp.normalized().to_vector3()
	var fwd := heading.to_vector3().normalized()
	var wrap := (ratio - 1.0) / (LIMB_MAX - 1.0) * PI * 0.5
	return (side * cos(wrap) + fwd * sin(wrap)).normalized()


func launch(key: String, impact: Vector3) -> bool:
	if impact == Vector3.ZERO:
		return false
	get_survey(key).probes_used += 1
	in_flight.append({"key": key, "impact": impact, "t": FLIGHT_TIME_S})
	return true


## Advances probes; returns keys of bodies whose mapping completed this step.
func step(dt: float) -> Array:
	var done: Array = []
	var remaining: Array = []
	for probe in in_flight:
		probe["t"] -= dt
		if float(probe["t"]) > 0.0:
			remaining.append(probe)
			continue
		if apply_impact(probe["key"], probe["impact"]):
			done.append(probe["key"])
	in_flight = remaining
	return done


## Marks the probe's cap; returns true when this completes the map.
func apply_impact(key: String, impact: Vector3) -> bool:
	var survey := get_survey(key)
	var cos_cap := cos(CAP_RAD)
	var points := get_points()
	for k in range(POINTS):
		if points[k].dot(impact) >= cos_cap:
			survey.covered[k] = 1
	if survey.mapped or get_coverage(key) < MAPPED_FRACTION:
		return false
	survey.mapped = true
	return true


func get_value(key: String) -> int:
	var survey := get_survey(key)
	if not survey.mapped:
		return 0
	return roundi(MAP_VALUE * (EFFICIENCY_BONUS if survey.probes_used <= EFFICIENT_PROBES else 1.0))
