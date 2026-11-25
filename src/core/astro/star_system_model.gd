class_name StarSystemModel
extends RefCounted
## 64-bit heliocentric SystemFrame: one clock and a parent-ordered list of bodies on Keplerian rails.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const KeplerOrbitScript := preload("res://src/core/astro/kepler_orbit.gd")
const CelestialBodyScript := preload("res://src/core/astro/celestial_body.gd")

const AU_M := 1.495978707e11
const LIGHT_SPEED_MPS := 299792458.0
const STANDARD_GRAVITY := 9.81
const SOI_EXIT_HYSTERESIS := 1.05

const STAR := "star"
const STATION := "station"
const GAS_GIANT := "gas_giant"
const MOON := "moon"
const NAV_TARGETS := [STATION, GAS_GIANT, MOON, STAR]

var time_s: float = 0.0
var body_order: Array[String] = []
## Nav cycle order of this system.
var nav_targets: Array = NAV_TARGETS.duplicate()

var _bodies: Dictionary = {}
var _positions: Dictionary = {}


static func create_reference_system() -> StarSystemModel:
	var sys := new()

	var star := CelestialBodyScript.new()
	star.body_id = STAR
	star.display_name = "Aether Prime"
	star.gm = 1.32712440018e20
	star.radius_m = 6.957e8
	star.exclusion_altitude_m = 5.0e7
	sys.add_body(star)

	var station := CelestialBodyScript.new()
	station.body_id = STATION
	station.display_name = "Ring Station"
	station.parent_id = STAR
	station.soi_radius_m = 1.0e6
	station.exclusion_altitude_m = 3.0e3
	station.drop_assist_range_m = 1.0e7
	station.orbit = KeplerOrbitScript.from_elements(AU_M, 0.0, 0.0, 0.0, 0.0, 0.0, star.gm)
	sys.add_body(station)

	var giant := CelestialBodyScript.new()
	giant.body_id = GAS_GIANT
	giant.display_name = "Boreas"
	giant.parent_id = STAR
	giant.gm = 9.0e16
	giant.radius_m = 5.8e7
	giant.exclusion_altitude_m = 2.0e6
	giant.ring_inner_radii = 1.3
	giant.ring_outer_radii = 2.2
	giant.orbit = KeplerOrbitScript.from_elements(
		2.5 * AU_M, 0.04, deg_to_rad(1.5), 0.0, 0.0, deg_to_rad(40.0), star.gm
	)
	giant.soi_radius_m = giant.orbit.semi_major_axis_m * pow(giant.gm / star.gm, 0.4)
	sys.add_body(giant)

	var moon := CelestialBodyScript.new()
	moon.body_id = MOON
	moon.display_name = "Skadi"
	moon.parent_id = GAS_GIANT
	moon.radius_m = 1.5e6
	moon.gm = 0.3 * STANDARD_GRAVITY * moon.radius_m * moon.radius_m
	moon.exclusion_altitude_m = 3.0e4
	moon.orbit = KeplerOrbitScript.from_elements(
		8.0e8, 0.01, deg_to_rad(3.0), 0.0, 0.0, deg_to_rad(200.0), giant.gm
	)
	moon.soi_radius_m = moon.orbit.semi_major_axis_m * pow(moon.gm / giant.gm, 0.4)
	sys.add_body(moon)
	return sys


## Bodies must be added after their parent.
func add_body(body: CelestialBodyScript) -> void:
	_bodies[body.body_id] = body
	body_order.append(body.body_id)
	_update_positions()


func get_body(body_id: String) -> CelestialBodyScript:
	return _bodies.get(body_id, null) as CelestialBodyScript


func has_body(body_id: String) -> bool:
	return _bodies.has(body_id)


## Next entry of this system's own nav cycle.
func get_next_target(current: String) -> String:
	if nav_targets.is_empty():
		return STAR
	return nav_targets[(nav_targets.find(current) + 1) % nav_targets.size()]


func advance(dt: float) -> void:
	set_time(time_s + maxf(dt, 0.0))


func set_time(t: float) -> void:
	time_s = t
	_update_positions()


## Heliocentric position at the current clock.
func get_position(body_id: String) -> Vector3dScript:
	return (_positions[body_id] as Vector3dScript).duplicate()


## Heliocentric velocity at the current clock.
func get_velocity(body_id: String) -> Vector3dScript:
	var total := Vector3dScript.zero()
	var body := get_body(body_id)
	while body != null:
		if body.orbit != null:
			total = total.add(body.orbit.get_velocity(time_s))
		body = get_body(body.parent_id)
	return total


func get_distance_to(body_id: String, system_pos: Vector3dScript) -> float:
	return (_positions[body_id] as Vector3dScript).distance_to(system_pos)


## Distance to the surface (or centre for radius-less bodies).
func get_altitude(body_id: String, system_pos: Vector3dScript) -> float:
	return get_distance_to(body_id, system_pos) - get_body(body_id).radius_m


## Smallest containing sphere of influence; `current_id` is retained within a 5% exit margin.
func find_soi_body(system_pos: Vector3dScript, current_id: String = "") -> String:
	var best_id := ""
	var best_soi := INF
	for id in body_order:
		var body := get_body(id)
		var limit := body.soi_radius_m * (SOI_EXIT_HYSTERESIS if id == current_id else 1.0)
		if get_distance_to(id, system_pos) <= limit and (best_id.is_empty() or body.soi_radius_m < best_soi):
			best_id = id
			best_soi = body.soi_radius_m
	return best_id


## Body whose mass-lock sphere contains the position, or "".
func find_mass_lock(system_pos: Vector3dScript) -> String:
	for id in body_order:
		if get_distance_to(id, system_pos) < get_body(id).get_mass_lock_radius():
			return id
	return ""


## Massive body whose minimum normal-space radius contains the position, or "".
func find_floor_violation(system_pos: Vector3dScript) -> String:
	for id in body_order:
		var body := get_body(id)
		if body.radius_m > 0.0 and get_distance_to(id, system_pos) < body.get_floor_radius():
			return id
	return ""


static func get_next_nav_target(current: String) -> String:
	return NAV_TARGETS[(NAV_TARGETS.find(current) + 1) % NAV_TARGETS.size()]


static func format_distance(metres: float) -> String:
	if metres < 1.0e4:
		return "%.0f m" % metres
	if metres < 1.0e5:
		return "%.1f km" % (metres / 1.0e3)
	if metres < LIGHT_SPEED_MPS:
		return "%.2f Mm" % (metres / 1.0e6)
	if metres < 0.1 * AU_M:
		return "%.2f Ls" % (metres / LIGHT_SPEED_MPS)
	return "%.3f AU" % (metres / AU_M)


static func format_eta(seconds: float) -> String:
	if not is_finite(seconds) or seconds >= 360000.0:
		return "--"
	var total := maxi(ceili(seconds), 0)
	if total < 60:
		return "%ds" % total
	if total < 3600:
		return "%dm %02ds" % [floori(total / 60.0), total % 60]
	return "%dh %02dm" % [floori(total / 3600.0), floori(total / 60.0) % 60]


static func format_light_speed(mps: float) -> String:
	var c := mps / LIGHT_SPEED_MPS
	return "%.5f c" % c if c < 0.1 else "%.2f c" % c


static func format_system_position(pos: Vector3dScript) -> String:
	return "%.6f, %.6f, %.6f AU" % [pos.x / AU_M, pos.y / AU_M, pos.z / AU_M]


func _update_positions() -> void:
	for id in body_order:
		var body := get_body(id)
		var pos := Vector3dScript.zero()
		if body.orbit != null:
			pos = (_positions[body.parent_id] as Vector3dScript).add(body.orbit.get_position(time_s))
		_positions[id] = pos
