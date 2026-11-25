class_name FssModel
extends RefCounted
## Full Spectrum System scanner: tune to a body's signal, point at it, and hold to resolve it.

const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")

const TUNE_TOLERANCE := 0.03
const AIM_COS := 0.9063077870366499  # 25 deg
const RESOLVE_TIME_S := 1.5
const MAX_THROTTLE := 0.1
const TUNE_RATE := 0.25
const BODY_VALUE := 500
const KIND_FREQUENCY := {
	"rocky": 0.2, "ice": 0.35, "moon": 0.5, "gas_giant": 0.7, "site": 0.9,
}

var active: bool = false
var tuning: float = 0.0
var resolved: Dictionary = {}
var progress_s: float = 0.0
var candidate_id: String = ""
var last_resolved: String = ""

var _frequencies: Dictionary = {}


## Begins a new system survey.
func reset(system: StarSystemModelScript, system_key: int) -> void:
	resolved = {}
	_frequencies = {}
	progress_s = 0.0
	candidate_id = ""
	for id in system.body_order:
		var kind := get_kind(system, id)
		if kind == "star" or kind == "station":
			resolved[id] = true
			continue
		var jitter := float(hash([system_key, id]) % 1000) / 1000.0
		_frequencies[id] = clampf(float(KIND_FREQUENCY.get(kind, 0.6)) + (jitter - 0.5) * 0.1, 0.02, 0.98)


## Hand-authored bodies carry no kind; infer it from their id.
static func get_kind(system: StarSystemModelScript, id: String) -> String:
	var kind := system.get_body(id).kind
	if not kind.is_empty():
		return kind
	match id:
		StarSystemModelScript.STAR:
			return "star"
		StarSystemModelScript.STATION:
			return "station"
		StarSystemModelScript.GAS_GIANT:
			return "gas_giant"
		StarSystemModelScript.MOON:
			return "moon"
	return "rocky"


func get_frequency(id: String) -> float:
	return float(_frequencies.get(id, -1.0))


func is_resolved(id: String) -> bool:
	return resolved.has(id)


func get_signal_count() -> int:
	return _frequencies.size()


func get_unresolved() -> Array:
	var out: Array = []
	for id in _frequencies:
		if not resolved.has(id):
			out.append(id)
	return out


func tune(delta: float) -> void:
	tuning = clampf(tuning + delta, 0.0, 1.0)


## Signal strength of a body at the current tuning, 0..1.
func get_strength(id: String) -> float:
	return clampf(1.0 - absf(get_frequency(id) - tuning) / 0.15, 0.0, 1.0)


## `cosines` maps body id -> nose alignment. Returns the id resolved this step, or "".
func step(dt: float, cosines: Dictionary) -> String:
	if not active:
		progress_s = 0.0
		return ""
	var best := ""
	for id in _frequencies:
		if resolved.has(id) or float(cosines.get(id, -1.0)) < AIM_COS:
			continue
		if absf(get_frequency(id) - tuning) > TUNE_TOLERANCE:
			continue
		if best.is_empty() or float(cosines[id]) > float(cosines[best]):
			best = id
	if best != candidate_id:
		candidate_id = best
		progress_s = 0.0
	if best.is_empty():
		return ""
	progress_s += dt
	if progress_s < RESOLVE_TIME_S:
		return ""
	resolved[best] = true
	last_resolved = best
	candidate_id = ""
	progress_s = 0.0
	return best


func get_text(system: StarSystemModelScript) -> String:
	var text := "FSS %s | Tune %.3f | %d/%d signals" % [
		"ON" if active else "OFF", tuning,
		get_signal_count() - get_unresolved().size(), get_signal_count(),
	]
	if active and not candidate_id.is_empty():
		text += " | RESOLVING %d%%" % roundi(progress_s / RESOLVE_TIME_S * 100.0)
	elif active:
		var best := ""
		for id in get_unresolved():
			if best.is_empty() or get_strength(id) > get_strength(best):
				best = id
		if not best.is_empty() and get_strength(best) > 0.0:
			text += " | Signal %s %d%%" % [get_kind(system, best), roundi(get_strength(best) * 100.0)]
	return text
