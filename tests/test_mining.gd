extends "res://tests/test_case.gd"
## Stage 6B: asteroid tiers, limpets, and refinery.

const AsteroidModelScript := preload("res://src/core/careers/asteroid_model.gd")
const RefineryModelScript := preload("res://src/core/careers/refinery_model.gd")
const LimpetModelScript := preload("res://src/core/careers/limpet_model.gd")
const CargoHoldScript := preload("res://src/core/careers/cargo_hold.gd")
const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const DT := 1.0 / 60.0


func test_field_is_deterministic_with_all_tiers() -> void:
	var a := AsteroidModelScript.create_field(9, 24)
	var b := AsteroidModelScript.create_field(9, 24)
	for i in range(24):
		assert_eq(a[i].radius_m, b[i].radius_m)
		assert_eq(a[i].composition, b[i].composition)
		var total := 0.0
		for id in a[i].composition:
			total += a[i].composition[id]
		assert_almost_eq(total, 1.0, 1e-9)
	assert_gt(a[1].deposits.size(), 0, "arrival trio: displacement rock")
	assert_true(a[2].has_core, "arrival trio: core rock")


func test_laser_pool_depletes_and_prospecting_speeds_it() -> void:
	var slow: int = _laser_ticks(false)
	var fast: int = _laser_ticks(true)
	assert_almost_eq(float(slow) / fast, AsteroidModelScript.PROSPECT_YIELD, 0.02)


func _laser_ticks(prospected: bool) -> int:
	var a := AsteroidModelScript.create_field(9, 1)[0]
	a.prospected = prospected
	var got := 0
	var ticks := 0
	while got < AsteroidModelScript.SURFACE_POOL and ticks < 10000:
		got += a.apply_laser(DT).size()
		ticks += 1
	assert_eq(got, AsteroidModelScript.SURFACE_POOL)
	assert_eq(a.apply_laser(10.0).size(), 0, "depleted")
	return ticks


func test_laser_yield_follows_composition() -> void:
	var a := AsteroidModelScript.create_field(9, 1)[0]
	var counts := {}
	for id in a.apply_laser(1000.0):
		counts[id] = int(counts.get(id, 0)) + 1
	for id in a.composition:
		assert_almost_eq(
			float(counts.get(id, 0)), a.composition[id] * AsteroidModelScript.SURFACE_POOL, 1.0, id
		)


func test_displacement_window() -> void:
	var a := AsteroidModelScript.create_field(9, 2)[1]
	assert_true(a.begin_drill())
	assert_false(a.begin_drill(), "one drill at a time")
	while not a.is_drill_in_window():
		a.step_drill(DT)
	assert_eq(a.detonate_drill().size(), AsteroidModelScript.DRILL_GOOD_YIELD)
	assert_true(a.begin_drill(), "second deposit")
	assert_eq(a.detonate_drill().size(), 1, "detonating at the surface wastes it")
	assert_false(a.begin_drill(), "deposits are exhausted")


func test_seismic_band() -> void:
	var results := {}
	for level_total in range(3):
		var a := AsteroidModelScript.create_field(9, 3)[2]
		assert_eq(a.detonate_charges(), AsteroidModelScript.CrackResult.NO_CHARGES)
		for _k in range(a.fissures.size()):
			a.place_charge(level_total)
		assert_false(a.place_charge(0), "all fissures used")
		results[a.detonate_charges()] = a
	var under := AsteroidModelScript.create_field(9, 3)[2]
	under.place_charge(0)
	assert_eq(under.detonate_charges(), AsteroidModelScript.CrackResult.UNDER)
	assert_false(under.cracked)
	var good := AsteroidModelScript.create_field(9, 3)[2]
	assert_true(charge_to_band(good), "some combination must reach the band")
	var r := good.detonate_charges()
	assert_eq(r, AsteroidModelScript.CrackResult.CRACKED)
	assert_eq(good.get_core_fragments(r).size(), AsteroidModelScript.CORE_YIELD)
	var over := AsteroidModelScript.create_field(9, 3)[2]
	over.fissures = PackedFloat32Array([1.2, 1.2, 1.2, 1.2])
	for _k in range(4):
		over.place_charge(2)
	r = over.detonate_charges()
	assert_eq(r, AsteroidModelScript.CrackResult.SHATTERED)
	assert_eq(over.get_core_fragments(r).size(), AsteroidModelScript.CORE_OVER_YIELD)


## Exhaustive charge search, shared with the scene check.
static func charge_to_band(a: AsteroidModelScript) -> bool:
	var n := a.fissures.size()
	for count in range(1, n + 1):
		for code in range(int(pow(3, count))):
			var total := 0.0
			var c := code
			for k in range(count):
				total += AsteroidModelScript.CHARGE_STRENGTHS[c % 3] * a.fissures[k]
				c /= 3
			if total >= 0.92 and total <= 1.08:
				c = code
				for k in range(count):
					a.place_charge(c % 3)
					c /= 3
				return true
	return false


func test_every_core_rock_can_reach_the_band() -> void:
	for seed_value in range(40):
		for a in AsteroidModelScript.create_field(seed_value, 24):
			if a.has_core:
				assert_true(charge_to_band(a), "seed %d rock %d" % [seed_value, a.index])


func test_prospector_limpet() -> void:
	var l := LimpetModelScript.new(LimpetModelScript.Kind.PROSPECTOR)
	var events: Array = []
	for _i in range(600):
		var e := l.step(DT, Vector3dScript.new(0.0, 0.0, -300.0), 25.0)
		if e != LimpetModelScript.LimpetEvent.NONE:
			events.append(e)
	assert_eq(events, [LimpetModelScript.LimpetEvent.REACHED_TARGET])
	assert_false(l.is_active())
	assert_almost_eq(l.position_d.length(), 275.0, 1e-6, "stops at the surface")


func test_collector_round_trip_repeats() -> void:
	var l := LimpetModelScript.new(LimpetModelScript.Kind.COLLECTOR)
	var ship := Vector3dScript.zero()
	var frag := Vector3dScript.new(120.0, 0.0, 0.0)
	var delivered := 0
	l.assign(7)
	for _i in range(60 * 20):
		var goal := frag if l.state == LimpetModelScript.State.OUTBOUND else ship
		if l.step(DT, goal) == LimpetModelScript.LimpetEvent.DELIVERED:
			assert_eq(l.carrying, 7)
			delivered += 1
			l.assign(7)
	assert_gt(delivered, 3)
	l.age_s = LimpetModelScript.LIFETIME_S
	l.step(DT, ship)
	assert_false(l.is_active(), "limpets expire")


func test_hatch_breaker_works_then_finishes() -> void:
	var l := LimpetModelScript.new(LimpetModelScript.Kind.HATCH_BREAKER)
	var t := 0.0
	var finished := false
	while not finished and t < 30.0:
		finished = l.step(DT, Vector3dScript.new(100.0, 0.0, 0.0)) == LimpetModelScript.LimpetEvent.FINISHED
		t += DT
	assert_almost_eq(t, 97.0 / 50.0 + LimpetModelScript.HATCH_TIME_S, 0.1)


func test_refinery_timing_and_full_hold() -> void:
	var r := RefineryModelScript.new()
	var h := CargoHoldScript.new()
	for _k in range(RefineryModelScript.HOPPER_CAPACITY):
		assert_true(r.accept("ferrite"))
	assert_false(r.accept("ferrite"), "hopper full")
	var t := 0.0
	while h.get_units("ferrite") < 1:
		r.step(DT, h)
		t += DT
	assert_almost_eq(t, r.refine_time_s, 0.05)
	r.step(1000.0, h)
	assert_eq(h.get_total(), 8)
	r.step(1000.0, h)
	assert_true(r.blocked, "a full hold pauses refining")
	assert_eq(r.hopper.size(), 4)
	h.clear()
	r.step(1000.0, h)
	assert_eq(h.get_total(), 4)
