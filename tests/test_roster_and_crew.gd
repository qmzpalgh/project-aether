extends "res://tests/test_case.gd"
## Stage 7: hull catalog, ship roster, and NPC crew.

const HullCatalogScript := preload("res://src/core/ships/hull_catalog.gd")
const ShipRosterScript := preload("res://src/core/ships/ship_roster.gd")
const CrewModelScript := preload("res://src/core/ships/crew_model.gd")
const PlayerLedgerScript := preload("res://src/core/careers/player_ledger.gd")
const FuelModelScript := preload("res://src/core/systems/fuel_model.gd")


func _rich() -> PlayerLedgerScript:
	var l := PlayerLedgerScript.new()
	l.credits = 500000
	return l


func test_hulls_scale_and_fit_the_slot() -> void:
	var sizes := {}
	var last_mass := 0.0
	for id in HullCatalogScript.ORDER:
		var h := HullCatalogScript.get_hull(id)
		sizes[h["size"]] = true
		assert_gt(h["dry_mass"], last_mass)
		last_mass = h["dry_mass"]
		assert_lt(h["half_width"] * 2.0, 18.0, "must pass the docking slot")
	assert_eq(sizes.size(), 3)


func test_every_hull_can_bridge_the_cluster() -> void:
	for id in HullCatalogScript.ORDER:
		var h := HullCatalogScript.get_hull(id)
		var f := FuelModelScript.new()
		f.dry_mass_t = h["dry_mass"]
		f.reference_mass_t = h["ref_mass"]
		f.capacity_t = h["tank"]
		f.fuel_t = h["tank"]
		f.max_jump_fuel_t = h["max_jump_fuel"]
		f.cargo_mass_t = 32.0 * h["cargo"]
		assert_gt(f.get_max_range(), 11.0, id)


func test_buy_switch_sell() -> void:
	var r := ShipRosterScript.new()
	var l := PlayerLedgerScript.new()
	assert_false(r.buy("heron", l), "cannot afford")
	l = _rich()
	assert_true(r.buy("heron", l))
	assert_false(r.buy("heron", l), "already owned")
	assert_false(r.switch_to("albatross", {}, 1.0), "not owned")
	assert_false(r.switch_to("heron", {}, 1.0, "SHIP OCCUPIED"))
	assert_eq(r.last_message, "SHIP OCCUPIED")
	assert_true(r.switch_to("heron", {"fsd": 2}, 9.5))
	assert_eq(r.owned["wren"]["grades"]["fsd"], 2, "stored outfit")
	assert_almost_eq(r.owned["wren"]["fuel"], 9.5, 1e-9)
	assert_false(r.sell("heron", l), "active ship")
	var before := l.credits
	assert_true(r.sell("wren", l))
	assert_eq(l.credits, before)
	assert_false(r.sell("wren", l))


func test_roster_persistence() -> void:
	var r := ShipRosterScript.new()
	r.buy("albatross", _rich())
	r.switch_to("albatross", {"scoop": 3}, 4.0)
	var copy := ShipRosterScript.new()
	copy.from_dict(JSON.parse_string(JSON.stringify(r.to_dict())))
	assert_eq(copy.active_id, "albatross")
	assert_eq(copy.owned["wren"]["grades"]["scoop"], 3)
	copy.from_dict({"owned": {"bogus": {}}, "active": "bogus"})
	assert_eq(copy.active_id, "wren", "bad data falls back")


func test_candidates_cover_roles() -> void:
	var a := CrewModelScript.get_candidates(4)
	assert_eq(str(a), str(CrewModelScript.get_candidates(4)))
	var roles := {}
	for c in a:
		roles[c["role"]] = true
	assert_eq(roles.size(), 3)


func test_hire_slots_wages() -> void:
	var m := CrewModelScript.new()
	var l := _rich()
	var c := CrewModelScript.get_candidates(0)
	assert_true(m.hire(c[0], 1, l))
	assert_eq(l.credits, 500000 - int(c[0]["fee"]))
	assert_false(m.hire(c[0], 3, l), "already hired")
	assert_false(m.hire(c[1], 1, l), "no berth")
	assert_true(m.hire(c[1], 2, l))
	var before := l.credits
	assert_eq(m.pay_wages(l), 0)
	assert_lt(l.credits, before)
	l.credits = 0
	assert_eq(m.pay_wages(l), 2, "unpaid crew leave")
	m.hire(c[0], 3, _rich())
	m.hire(c[1], 3, _rich())
	m.trim(1)
	assert_eq(m.hired.size(), 1)
	assert_true(m.dismiss(c[0]["id"]))


func test_role_effects() -> void:
	var m := CrewModelScript.new()
	assert_almost_eq(m.get_spool_factor(), 1.0, 0.0)
	assert_almost_eq(m.step_turret(1.0, true, 100.0, true), 0.0, 0.0, "no gunner")
	for c in CrewModelScript.get_candidates(0):
		m.hire(c, 4, _rich())
	assert_almost_eq(m.get_spool_factor(), 0.6, 1e-9)
	assert_almost_eq(m.step_turret(0.1, true, 100.0, false), 0.0, 0.0, "weapons hold")
	assert_almost_eq(m.step_turret(0.1, true, 900.0, true), 0.0, 0.0, "range")
	assert_almost_eq(m.step_turret(0.1, true, 100.0, true), 5.0, 1e-9)
	assert_almost_eq(m.step_turret(0.1, true, 100.0, true), 0.0, 0.0, "cooldown")
