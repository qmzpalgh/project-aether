class_name StarRecord
extends RefCounted
## One procedurally forged star system: stellar properties plus its orbital layout description.

const GalacticPositionScript := preload("res://src/core/galaxy/galactic_position.gd")

## class id: [mass min, mass max (Msun), radius min, radius max (Rsun), T min, T max (K), color, scoopable]
const CLASSES := {
	"O": [18.0, 40.0, 7.0, 11.0, 30000.0, 42000.0, Color(0.62, 0.72, 1.0), true],
	"B": [3.0, 16.0, 2.4, 6.0, 11000.0, 28000.0, Color(0.7, 0.8, 1.0), true],
	"A": [1.5, 2.4, 1.5, 2.2, 7600.0, 9900.0, Color(0.85, 0.9, 1.0), true],
	"F": [1.1, 1.45, 1.15, 1.45, 6100.0, 7400.0, Color(1.0, 0.98, 0.92), true],
	"G": [0.85, 1.08, 0.9, 1.1, 5300.0, 5950.0, Color(1.0, 0.93, 0.7), true],
	"K": [0.5, 0.8, 0.65, 0.88, 3800.0, 5150.0, Color(1.0, 0.78, 0.5), true],
	"M": [0.12, 0.45, 0.16, 0.55, 2500.0, 3650.0, Color(1.0, 0.5, 0.32), true],
	"WD": [0.5, 1.1, 0.008, 0.014, 8000.0, 24000.0, Color(0.9, 0.96, 1.0), false],
	"NS": [1.2, 2.0, 1.6e-5, 1.8e-5, 500000.0, 900000.0, Color(0.7, 0.85, 1.0), false],
	"BH": [5.0, 22.0, 2.1e-5, 9.3e-5, 0.0, 0.0, Color(0.05, 0.04, 0.06), false],
}
const CLASS_NAMES := {
	"WD": "White Dwarf", "NS": "Neutron Star", "BH": "Black Hole",
}


class BodyRecord extends RefCounted:
	## "rocky", "ice", "gas_giant", or "moon".
	var type: String = "rocky"
	var display_name: String = ""
	## Semi-major axis around the parent, in metres.
	var orbit_m: float = 0.0
	var eccentricity: float = 0.0
	var inclination: float = 0.0
	var mean_anomaly: float = 0.0
	var radius_m: float = 0.0
	var surface_g: float = 0.0
	var ringed: bool = false
	## Planet index a moon orbits.
	var parent_index: int = -1
	var terrain_seed: int = 0


var index: int = 0
var id64: int = 0
var display_name: String = ""
var position: GalacticPositionScript = null
var spectral_class: String = "G"
var mass_solar: float = 1.0
var radius_solar: float = 1.0
var temperature_k: float = 5772.0
var luminosity_solar: float = 1.0
var bodies: Array[BodyRecord] = []
var has_station: bool = false
var station_name: String = ""
var station_orbit_m: float = 0.0


func is_scoopable() -> bool:
	return CLASSES[spectral_class][7]


func get_color() -> Color:
	return CLASSES[spectral_class][6]


func get_class_label() -> String:
	return CLASS_NAMES.get(spectral_class, "Class %s" % spectral_class)


func get_moon() -> BodyRecord:
	for b in bodies:
		if b.type == "moon":
			return b
	return null


## Stable text of every generated property; equal fingerprints mean equal systems.
func get_fingerprint() -> String:
	var parts := PackedStringArray([
		str(index), str(id64), display_name, spectral_class, var_to_str(mass_solar),
		var_to_str(radius_solar), var_to_str(temperature_k), str(position.cell),
		var_to_str(position.offset_ly.x), var_to_str(position.offset_ly.y),
		var_to_str(position.offset_ly.z), str(has_station), var_to_str(station_orbit_m),
	])
	for b in bodies:
		parts.append("%s:%s:%s:%s:%s:%s:%d" % [
			b.type, var_to_str(b.orbit_m), var_to_str(b.eccentricity), var_to_str(b.radius_m),
			var_to_str(b.mean_anomaly), b.ringed, b.terrain_seed
		])
	return "|".join(parts)
