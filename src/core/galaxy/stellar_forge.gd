class_name StellarForge
extends RefCounted
## Deterministic procedural generator for the 50-star cluster and its orbital layouts.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const GalacticPositionScript := preload("res://src/core/galaxy/galactic_position.gd")
const GalacticBoxelScript := preload("res://src/core/galaxy/galactic_boxel.gd")
const StarRecordScript := preload("res://src/core/galaxy/star_record.gd")

const DEFAULT_SEED := 5005
const CLUSTER_SIZE := 50
const HOME_LY := [25870.5, 64.2, -1200.8]
const MIN_SPACING_LY := 3.0
const LINK_MIN_LY := 5.0
const LINK_MAX_LY := 10.0
const MAX_PLANETS := 6
const STATION_CHANCE := 0.4
const AU_M := 1.495978707e11

## Classes guaranteed to appear (record 0 is the G-class home star).
const FORCED_CLASSES := ["K", "M", "F", "WD", "A", "NS", "B", "O", "BH"]
const CLASS_WEIGHTS := [
	["M", 0.44], ["K", 0.22], ["G", 0.14], ["F", 0.09], ["A", 0.05], ["B", 0.03], ["O", 0.03],
]
const SYLLABLES_A := ["Vel", "Tor", "Ash", "Kir", "Mon", "Sel", "Dra", "Ony", "Hal", "Quin", "Bre", "Ith"]
const SYLLABLES_B := ["a", "en", "or", "i", "ua", "esh", "im", "ar"]
const SYLLABLES_C := ["dis", "rion", "this", "var", "mere", "lok", "nara", "stead", "phos", "wyn"]


static func generate_cluster(seed_value: int = DEFAULT_SEED, size: int = CLUSTER_SIZE) -> Array[StarRecordScript]:
	var out: Array[StarRecordScript] = []
	var used_names := {}
	for i in range(size):
		out.append(_generate_record(seed_value, i, out, used_names))
	return out


static func get_cluster_fingerprint(cluster: Array[StarRecordScript]) -> String:
	var parts := PackedStringArray()
	for r in cluster:
		parts.append(r.get_fingerprint())
	return "\n".join(parts).sha256_text()


static func _rng(seed_value: int, index: int, salt: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, index, salt])
	return rng


static func _generate_record(
	seed_value: int, index: int, earlier: Array[StarRecordScript], used_names: Dictionary
) -> StarRecordScript:
	var r := StarRecordScript.new()
	r.index = index
	if index == 0:
		_fill_home(r)
	else:
		r.position = _place(_rng(seed_value, index, "pos"), earlier)
		r.display_name = _make_name(_rng(seed_value, index, "name"), used_names)
		_fill_star(r, _rng(seed_value, index, "star"))
		_fill_layout(r, _rng(seed_value, index, "layout"))
	used_names[r.display_name] = true
	r.id64 = GalacticBoxelScript.containing(r.position).to_id64(index)
	return r


static func _fill_home(r: StarRecordScript) -> void:
	r.position = GalacticPositionScript.from_ly(HOME_LY[0], HOME_LY[1], HOME_LY[2])
	r.display_name = "Aether Prime"
	r.spectral_class = "G"
	r.has_station = true
	r.station_name = "Ring Station"
	r.station_orbit_m = AU_M
	# Chart summary of the hand-authored reference system; SystemBuilder uses the original bodies.
	for spec in [["gas_giant", "Boreas", 2.5 * AU_M, 5.8e7, 2.72, true], ["moon", "Skadi", 8.0e8, 1.5e6, 0.3, false]]:
		var b := StarRecordScript.BodyRecord.new()
		b.type = spec[0]
		b.display_name = spec[1]
		b.orbit_m = spec[2]
		b.radius_m = spec[3]
		b.surface_g = spec[4]
		b.ringed = spec[5]
		b.parent_index = 0 if b.type == "moon" else -1
		b.terrain_seed = 4204 if b.type == "moon" else 0
		r.bodies.append(b)


static func _place(rng: RandomNumberGenerator, earlier: Array[StarRecordScript]) -> GalacticPositionScript:
	var best: GalacticPositionScript = null
	var best_clearance := -1.0
	for _try in range(64):
		var anchor := earlier[rng.randi_range(0, earlier.size() - 1)].position
		var dir := Vector3dScript.new(rng.randfn(), rng.randfn() * 0.6, rng.randfn()).normalized()
		var candidate := anchor.translated(dir.mul_scalar(rng.randf_range(LINK_MIN_LY, LINK_MAX_LY)))
		var clearance := INF
		for other in earlier:
			clearance = minf(clearance, candidate.distance_ly(other.position))
		if clearance >= MIN_SPACING_LY:
			return candidate
		if clearance > best_clearance:
			best = candidate
			best_clearance = clearance
	return best


static func _make_name(rng: RandomNumberGenerator, used: Dictionary) -> String:
	for _try in range(32):
		var text := "%s%s%s" % [
			SYLLABLES_A[rng.randi() % SYLLABLES_A.size()],
			SYLLABLES_B[rng.randi() % SYLLABLES_B.size()],
			SYLLABLES_C[rng.randi() % SYLLABLES_C.size()],
		]
		if not used.has(text):
			return text
	return "Survey %d" % used.size()


static func _fill_star(r: StarRecordScript, rng: RandomNumberGenerator) -> void:
	if r.index <= FORCED_CLASSES.size():
		r.spectral_class = FORCED_CLASSES[r.index - 1]
	else:
		var pick := rng.randf()
		for entry in CLASS_WEIGHTS:
			r.spectral_class = entry[0]
			pick -= entry[1]
			if pick <= 0.0:
				break
	var c: Array = StarRecordScript.CLASSES[r.spectral_class]
	var t := rng.randf()
	r.mass_solar = lerpf(c[0], c[1], t)
	r.radius_solar = lerpf(c[2], c[3], t)
	r.temperature_k = lerpf(c[4], c[5], rng.randf())
	r.luminosity_solar = r.radius_solar * r.radius_solar * pow(r.temperature_k / 5772.0, 4.0)


static func _fill_layout(r: StarRecordScript, rng: RandomNumberGenerator) -> void:
	var count := rng.randi_range(0, MAX_PLANETS)
	# The innermost orbit clears the star's corona; spacing then grows geometrically.
	var orbit := maxf(0.25 * AU_M * sqrt(maxf(r.mass_solar, 0.05)), r.radius_solar * 6.957e8 * 12.0)
	var frost := 2.6 * AU_M * sqrt(clampf(r.luminosity_solar, 0.01, 400.0))
	var moon_parent := -1
	for k in range(count):
		var b := StarRecordScript.BodyRecord.new()
		if orbit > frost and rng.randf() < 0.65:
			b.type = "gas_giant"
			b.radius_m = rng.randf_range(2.2e7, 7.5e7)
			b.surface_g = rng.randf_range(0.8, 2.6)
			b.ringed = rng.randf() < 0.5
		else:
			b.type = "ice" if orbit > frost else "rocky"
			b.radius_m = rng.randf_range(2.4e6, 8.0e6)
			b.surface_g = rng.randf_range(0.3, 1.3)
		b.display_name = "%s %s" % [r.display_name, String.chr(98 + k)]
		b.orbit_m = orbit
		b.eccentricity = rng.randf_range(0.0, 0.08)
		b.inclination = deg_to_rad(rng.randf_range(-3.0, 3.0))
		b.mean_anomaly = rng.randf_range(0.0, TAU)
		r.bodies.append(b)
		orbit *= rng.randf_range(1.5, 2.1)
		if moon_parent < 0 or b.type == "gas_giant":
			moon_parent = k
	if moon_parent < 0:
		return
	var parent := r.bodies[moon_parent]
	var m := StarRecordScript.BodyRecord.new()
	m.type = "moon"
	m.display_name = "%s Minor" % parent.display_name
	m.parent_index = moon_parent
	m.radius_m = minf(rng.randf_range(0.9e6, 1.8e6), parent.radius_m * 0.5)
	m.surface_g = rng.randf_range(0.05, 0.4)
	m.orbit_m = parent.radius_m * rng.randf_range(12.0, 18.0)
	m.eccentricity = rng.randf_range(0.0, 0.02)
	m.inclination = deg_to_rad(rng.randf_range(-4.0, 4.0))
	m.mean_anomaly = rng.randf_range(0.0, TAU)
	m.terrain_seed = rng.randi_range(1000, 900000)
	r.bodies.append(m)
	if rng.randf() < STATION_CHANCE:
		r.has_station = true
		r.station_name = "%s Ring" % r.display_name
		# Midway (geometrically) between the innermost planet and the star's corona limit.
		r.station_orbit_m = r.bodies[0].orbit_m * 0.75
