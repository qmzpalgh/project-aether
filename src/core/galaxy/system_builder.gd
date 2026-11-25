class_name SystemBuilder
extends RefCounted
## Turns a StarRecord into a 64-bit SystemFrame of bodies on Keplerian rails.

const StarRecordScript := preload("res://src/core/galaxy/star_record.gd")
const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")
const CelestialBodyScript := preload("res://src/core/astro/celestial_body.gd")
const KeplerOrbitScript := preload("res://src/core/astro/kepler_orbit.gd")

const SUN_GM := 1.32712440018e20
const SUN_RADIUS_M := 6.957e8
const EXCLUSION_FRACTION := 0.072
const EXCLUSION_FLOOR_M := {"WD": 3.0e7, "NS": 5.0e7, "BH": 1.0e8}
const MIN_CORONA_BAND_M := 1.0e8
const ARRIVAL_BANDS := 1.2
const PLANET_COLORS := {
	"rocky": Color(0.5, 0.42, 0.36),
	"ice": Color(0.68, 0.8, 0.88),
	"gas_giant": Color(0.82, 0.66, 0.46),
	"moon": Color(0.18, 0.46, 0.88),
}


static func build(record: StarRecordScript) -> StarSystemModelScript:
	if record.index == 0:
		var home := StarSystemModelScript.create_reference_system()
		home.get_body(StarSystemModelScript.STAR).color = record.get_color()
		return home
	var sys := StarSystemModelScript.new()
	var star := CelestialBodyScript.new()
	star.body_id = StarSystemModelScript.STAR
	star.display_name = record.display_name
	star.kind = "star"
	star.color = record.get_color()
	star.gm = SUN_GM * record.mass_solar
	star.radius_m = SUN_RADIUS_M * record.radius_solar
	star.exclusion_altitude_m = maxf(
		EXCLUSION_FRACTION * star.radius_m,
		EXCLUSION_FLOOR_M.get(record.spectral_class, 0.0)
	)
	sys.add_body(star)
	var targets: Array = []
	if record.has_station:
		sys.add_body(_make_station(record, star))
		targets.append(StarSystemModelScript.STATION)
	for k in range(record.bodies.size()):
		var b := record.bodies[k]
		var body := _make_body(b, star, sys, k)
		sys.add_body(body)
		targets.append(body.body_id)
	targets.append(StarSystemModelScript.STAR)
	sys.nav_targets = targets
	return sys


## Corona width over which heat and fuel scooping act, above the exclusion sphere.
static func get_corona_band_m(star: CelestialBodyScript) -> float:
	return maxf(star.radius_m, MIN_CORONA_BAND_M)


## Thermal / gravity safety radius where a hyperspace jump arrives.
static func get_arrival_radius_m(star: CelestialBodyScript) -> float:
	return star.get_exclusion_radius() + ARRIVAL_BANDS * get_corona_band_m(star)


static func _make_station(record: StarRecordScript, star: CelestialBodyScript) -> CelestialBodyScript:
	var station := CelestialBodyScript.new()
	station.body_id = StarSystemModelScript.STATION
	station.display_name = record.station_name
	station.kind = "station"
	station.parent_id = star.body_id
	station.soi_radius_m = 1.0e6
	station.exclusion_altitude_m = 3.0e3
	station.drop_assist_range_m = 1.0e7
	station.orbit = KeplerOrbitScript.from_elements(
		record.station_orbit_m, 0.0, 0.0, 0.0, 0.0, 0.0, star.gm
	)
	return station


static func _make_body(
	b: StarRecordScript.BodyRecord,
	star: CelestialBodyScript,
	sys: StarSystemModelScript,
	index: int
) -> CelestialBodyScript:
	var body := CelestialBodyScript.new()
	var parent := star
	if b.type == "moon":
		body.body_id = StarSystemModelScript.MOON
		parent = sys.get_body("planet_%d" % (b.parent_index + 1))
		body.exclusion_altitude_m = 3.0e4
	else:
		body.body_id = "planet_%d" % (index + 1)
		body.exclusion_altitude_m = 0.0345 * b.radius_m
	body.kind = b.type
	body.display_name = b.display_name
	body.parent_id = parent.body_id
	body.color = PLANET_COLORS[b.type]
	body.radius_m = b.radius_m
	body.gm = b.surface_g * StarSystemModelScript.STANDARD_GRAVITY * b.radius_m * b.radius_m
	if b.ringed:
		body.ring_inner_radii = 1.3
		body.ring_outer_radii = 2.2
	body.orbit = KeplerOrbitScript.from_elements(
		b.orbit_m, b.eccentricity, b.inclination, 0.0, 0.0, b.mean_anomaly, parent.gm
	)
	body.soi_radius_m = maxf(
		b.orbit_m * pow(body.gm / parent.gm, 0.4), body.get_exclusion_radius() * 1.5
	)
	return body
