extends "res://tests/test_case.gd"
## Stage 7: BGS determinism, lazy queries, deltas, states, and market coupling.

const BgsModelScript := preload("res://src/core/bgs/bgs_model.gd")
const CommodityMarketScript := preload("res://src/core/careers/commodity_market.gd")
const StellarForgeScript := preload("res://src/core/galaxy/stellar_forge.gd")


func test_at_least_ten_inhabited_core_systems() -> void:
	var n := 0
	for r in StellarForgeScript.generate_cluster():
		n += 1 if r.has_station else 0
	assert_true(n >= 10, "inhabited systems: %d" % n)


func test_baselines_are_deterministic_and_store_nothing() -> void:
	var a := BgsModelScript.new()
	var b := BgsModelScript.new()
	for system in [0, 7, 19999]:
		for tick in [0, 5, 100000]:
			assert_eq(a.get_state(system, tick), b.get_state(system, tick))
			assert_eq(a.get_influences(system, tick), b.get_influences(system, tick))
	assert_eq(a.deltas.size(), 0, "queries must not allocate state")
	b.seed_value = 1
	var differs := false
	for tick in range(40):
		differs = differs or a.get_baseline(3, "economy", tick) != b.get_baseline(3, "economy", tick)
	assert_true(differs, "seed matters")


func test_influences_normalize() -> void:
	var m := BgsModelScript.new()
	m.record_bounty(4, 50000.0, 10)
	for tick in range(10, 30):
		var total := 0.0
		for v in m.get_influences(4, tick):
			assert_gt(v, 0.0)
			total += v
		assert_almost_eq(total, 1.0, 1e-9)


func test_lazy_query_equals_stepped_query() -> void:
	var lazy := BgsModelScript.new()
	var stepped := BgsModelScript.new()
	for m in [lazy, stepped]:
		m.record_trade(2, 40000.0, true, 3)
	for tick in range(3, 60):
		stepped.get_index(2, "economy", tick)
		stepped.get_state(2, tick)
	assert_almost_eq(lazy.get_index(2, "economy", 60), stepped.get_index(2, "economy", 60), 1e-12)
	assert_eq(lazy.get_state(2, 60), stepped.get_state(2, 60))


func test_deltas_decay_and_drop() -> void:
	var m := BgsModelScript.new()
	m.add_delta(1, "economy", 0.5, 0)
	assert_almost_eq(m.get_delta(1, "economy", 10), 0.5 * pow(0.97, 10), 1e-12)
	m.add_delta(1, "economy", 0.1, 10)
	assert_almost_eq(m.get_delta(1, "economy", 10), 0.5 * pow(0.97, 10) + 0.1, 1e-12)
	assert_almost_eq(m.get_delta(1, "economy", 1000), 0.0, 0.0)
	assert_eq(m.deltas.size(), 0, "dead deltas are dropped")


func test_all_states_occur_organically_across_the_core() -> void:
	var m := BgsModelScript.new()
	var seen := {}
	for system in range(0, BgsModelScript.CORE_SYSTEMS, 13):
		seen[m.get_state(system, 50)] = true
	for state in BgsModelScript.STATES:
		assert_true(seen.has(state), "state %s never occurs" % state)


## A system that is calm for a while, so tests can push it.
func _calm(m: BgsModelScript) -> int:
	for system in range(500):
		var inf := Array(m.get_influences(system, 10))
		inf.sort()
		if m.get_state(system, 10) == "NONE" and inf[3] - inf[2] > 0.06:
			return system
	return -1


func test_player_actions_drive_transitions() -> void:
	var m := BgsModelScript.new()
	var s := _calm(m)
	assert_true(s >= 0)
	m.record_trade(s, 250000.0, false, 10)
	assert_eq(m.get_state(s, 10), "BOOM")
	for _k in range(20):
		m.record_smuggling(s, 10)
	assert_eq(m.get_state(s, 10), "LOCKDOWN", "lockdown outranks boom")
	var runs := 0
	while m.get_state(s, 10) != "WAR" and runs < 200:
		m.record_support(s, 4000.0, 10)
		runs += 1
	assert_eq(m.get_state(s, 10), "WAR", "a rising challenger starts a war")
	assert_ne(m.get_state(s, 400), "", "state remains defined long after")


func test_states_move_prices() -> void:
	var market := CommodityMarketScript.create(0)
	var base := market.get_price("side_arms")
	market.category_multiplier = BgsModelScript.MULTIPLIERS["WAR"]
	assert_almost_eq(market.get_price("side_arms"), base * 1.9, 1e-6)
	var food := CommodityMarketScript.create(0).get_price("foodstuffs")
	market.category_multiplier = BgsModelScript.MULTIPLIERS["FAMINE"]
	assert_almost_eq(market.get_price("foodstuffs"), food * 2.2, 1e-6)


func test_security_levels_scale_scans() -> void:
	var m := BgsModelScript.new()
	var s := _calm(m)
	m.add_delta(s, "security", 2.0, 10)
	assert_eq(m.get_security_level(s, 10), "HIGH")
	assert_almost_eq(m.get_scan_multiplier(s, 10), 1.4, 1e-9)
	m.add_delta(s, "security", -4.0, 10)
	assert_eq(m.get_security_level(s, 10), "LOW")
	assert_almost_eq(m.get_scan_multiplier(s, 10), 1.2, 1e-9, "lockdown doubles the low rate")
