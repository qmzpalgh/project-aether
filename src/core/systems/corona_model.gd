class_name CoronaModel
extends RefCounted
## Stellar corona: heat load and fuel-scoop intake versus altitude above the exclusion sphere.

const StarRecordScript := preload("res://src/core/galaxy/star_record.gd")

const STAR_HEAT_W := 1.3e6
const SCOOP_HEAT_W := 6.0e4
const SCOOP_RATE_T_PER_S := 0.3
const SUN_TEMPERATURE_K := 5772.0

## Outfitting multiplier; 0 means no scoop fitted.
var scoop_rating: float = 1.0
var depth: float = 0.0
var star_heat_w: float = 0.0
var scoop_rate_t_s: float = 0.0
var scooping: bool = false


static func get_depth(altitude_m: float, band_m: float) -> float:
	return clampf(1.0 - altitude_m / band_m, 0.0, 1.0)


static func get_temperature_factor(record: StarRecordScript) -> float:
	if record.temperature_k <= 0.0:
		return 0.0
	return sqrt(clampf(record.temperature_k / SUN_TEMPERATURE_K, 0.5, 1.6))


static func compute_star_heat_w(record: StarRecordScript, p_depth: float) -> float:
	return STAR_HEAT_W * get_temperature_factor(record) * p_depth * p_depth


## Re-evaluates the corona and returns the fuel gathered this step (t).
func step(
	dt: float,
	record: StarRecordScript,
	altitude_m: float,
	band_m: float,
	cruising: bool,
	tank_full: bool
) -> float:
	depth = get_depth(altitude_m, band_m) if cruising else 0.0
	star_heat_w = compute_star_heat_w(record, depth)
	scoop_rate_t_s = 0.0
	scooping = depth > 0.0 and record.is_scoopable() and scoop_rating > 0.0 and not tank_full
	if not scooping:
		return 0.0
	scoop_rate_t_s = SCOOP_RATE_T_PER_S * scoop_rating * pow(depth, 1.5)
	return scoop_rate_t_s * maxf(dt, 0.0)


func get_heat_w() -> float:
	return star_heat_w + (SCOOP_HEAT_W * depth if scooping else 0.0)
