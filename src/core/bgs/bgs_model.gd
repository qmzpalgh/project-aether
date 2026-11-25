class_name BgsModel
extends RefCounted
## Offline background simulation: seed-derived baselines evaluated only on query plus sparse decaying deltas.

const CORE_SYSTEMS := 20000
const TICK_S := 600.0
const FACTIONS := 4
const DELTA_DECAY := 0.97
const DELTA_EPSILON := 1.0e-4
const WAR_MARGIN := 0.03
const LOCKDOWN_BELOW := -0.65
const FAMINE_BELOW := -0.65
const BUST_BELOW := -0.6
const BOOM_ABOVE := 0.6
const STATES := ["NONE", "BOOM", "BUST", "WAR", "LOCKDOWN", "FAMINE"]
const MULTIPLIERS := {
	"NONE": {},
	"BOOM": {"industrial": 1.35, "mineral": 1.25, "consumer": 1.1},
	"BUST": {"industrial": 0.75, "mineral": 0.75, "consumer": 0.9},
	"WAR": {"military": 1.9, "industrial": 1.3, "consumer": 1.2},
	"LOCKDOWN": {"consumer": 1.5, "military": 0.7, "contraband": 1.8, "mineral": 0.85},
	"FAMINE": {"consumer": 2.2},
}
const FACTION_WORDS_A := ["Free", "United", "Crimson", "Silver", "Outer", "Civic", "Iron", "Dawn"]
const FACTION_WORDS_B := ["Combine", "League", "Syndicate", "Assembly", "Compact", "Guild", "Union", "Front"]

var seed_value: int = 7007
## "system:key" -> [amount, tick].
var deltas: Dictionary = {}


static func tick_of(time_s: float) -> int:
	return floori(time_s / TICK_S)


# --- Baselines -----------------------------------------------------------------------------------


func _hash01(system: int, key: String, t: int) -> float:
	# hash() is an unmixed djb2 chain; run it through the engine RNG's seeding for avalanche.
	return rand_from_seed(hash([seed_value, system, key, t]))[0] / 4294967295.0


func _noise(system: int, key: String, tick: int, period: int) -> float:
	var cell := floori(float(tick) / period)
	var f := float(tick - cell * period) / period
	f = f * f * (3.0 - 2.0 * f)
	return lerpf(_hash01(system, key, cell), _hash01(system, key, cell + 1), f) * 2.0 - 1.0


## Seed-only index in [-1, 1].
func get_baseline(system: int, key: String, tick: int) -> float:
	return clampf(0.7 * _noise(system, key, tick, 24) + 0.3 * _noise(system, key + "'", tick, 6), -1.0, 1.0)


# --- Deltas --------------------------------------------------------------------------------------


func get_delta(system: int, key: String, tick: int) -> float:
	var id := "%d:%s" % [system, key]
	if not deltas.has(id):
		return 0.0
	var value := float(deltas[id][0]) * pow(DELTA_DECAY, maxi(tick - int(deltas[id][1]), 0))
	if absf(value) < DELTA_EPSILON:
		deltas.erase(id)
		return 0.0
	return value


func add_delta(system: int, key: String, amount: float, tick: int) -> void:
	deltas["%d:%s" % [system, key]] = [get_delta(system, key, tick) + amount, tick]


## economy, security, or supply including player deltas.
func get_index(system: int, key: String, tick: int) -> float:
	return clampf(get_baseline(system, key, tick) + get_delta(system, key, tick), -1.0, 1.0)


## Normalized faction influences.
func get_influences(system: int, tick: int, with_deltas: bool = true) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	var total := 0.0
	for f in range(FACTIONS):
		var base := 0.2 + 0.8 * _hash01(system, "rank%d" % f, 0)
		base *= 1.0 + 0.3 * get_baseline(system, "inf%d" % f, tick)
		out.append(base)
		total += base
	for f in range(FACTIONS):
		out[f] /= total
	if not with_deltas:
		return out
	total = 0.0
	for f in range(FACTIONS):
		out[f] = maxf(out[f] + get_delta(system, "inf%d" % f, tick), 0.01)
		total += out[f]
	for f in range(FACTIONS):
		out[f] /= total
	return out


## Faction indices ordered by influence, strongest first.
func get_ranking(system: int, tick: int) -> Array:
	var inf := get_influences(system, tick)
	var order: Array = range(FACTIONS)
	order.sort_custom(func(a: int, b: int) -> bool: return inf[a] > inf[b] or (inf[a] == inf[b] and a < b))
	return order


func get_faction_name(system: int, faction: int) -> String:
	var h := hash([seed_value, system, faction, "name"])
	return "%s %s" % [
		FACTION_WORDS_A[(h >> 3) % FACTION_WORDS_A.size()], FACTION_WORDS_B[(h >> 9) % FACTION_WORDS_B.size()]
	]


# --- States --------------------------------------------------------------------------------------


func _condition(system: int, tick: int, with_deltas: bool) -> String:
	var inf := Array(get_influences(system, tick, with_deltas))
	inf.sort()
	if inf[FACTIONS - 1] - inf[FACTIONS - 2] < WAR_MARGIN:
		return "WAR"
	var value := func(key: String) -> float:
		return get_index(system, key, tick) if with_deltas else get_baseline(system, key, tick)
	if value.call("security") < LOCKDOWN_BELOW:
		return "LOCKDOWN"
	if value.call("supply") < FAMINE_BELOW:
		return "FAMINE"
	var economy: float = value.call("economy")
	if economy < BUST_BELOW:
		return "BUST"
	return "BOOM" if economy > BOOM_ABOVE else "NONE"


func get_state(system: int, tick: int) -> String:
	var now := _condition(system, tick, true)
	# Organic conditions must persist for two ticks; player-driven swings act immediately.
	if now == _condition(system, tick - 1, true) or now != _condition(system, tick, false):
		return now
	return "NONE"


func get_security_level(system: int, tick: int) -> String:
	var s := get_index(system, "security", tick)
	return "HIGH" if s > 0.25 else ("MEDIUM" if s > -0.35 else "LOW")


func get_scan_multiplier(system: int, tick: int) -> float:
	var m: float = {"HIGH": 1.4, "MEDIUM": 1.0, "LOW": 0.6}[get_security_level(system, tick)]
	return m * 2.0 if get_state(system, tick) == "LOCKDOWN" else m


func get_market_multipliers(system: int, tick: int) -> Dictionary:
	return MULTIPLIERS[get_state(system, tick)]


# --- Player actions ------------------------------------------------------------------------------


func record_trade(system: int, credits: float, consumer: bool, tick: int) -> void:
	add_delta(system, "economy", 0.0008 * credits / 100.0, tick)
	add_delta(system, "supply", 0.0008 * credits / 100.0 * (3.0 if consumer else 1.0), tick)


func record_bounty(system: int, credits: float, tick: int) -> void:
	add_delta(system, "security", 0.15 * credits / 10000.0, tick)
	add_delta(system, "inf%d" % int(get_ranking(system, tick)[0]), 0.03 * credits / 10000.0, tick)


func record_smuggling(system: int, tick: int) -> void:
	add_delta(system, "security", -0.12, tick)


## Data sold to a station strengthens its challenger.
func record_support(system: int, credits: float, tick: int) -> void:
	add_delta(system, "inf%d" % int(get_ranking(system, tick)[1]), 0.02 * credits / 10000.0, tick)


func format_status(system: int, tick: int) -> String:
	var ranking := get_ranking(system, tick)
	var inf := get_influences(system, tick)
	return "%s %d%% | State %s | Security %s" % [
		get_faction_name(system, ranking[0]), roundi(inf[ranking[0]] * 100.0),
		get_state(system, tick), get_security_level(system, tick),
	]
