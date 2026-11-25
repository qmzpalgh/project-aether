extends "res://tests/test_case.gd"

const ThermalModelScript := preload("res://src/core/systems/thermal_model.gd")
const ShipSystemsModelScript := preload("res://src/core/systems/ship_systems_model.gd")

const DT := 0.1


func _run(s: ShipSystemsModelScript, seconds: float, util: float = 0.0) -> void:
	for _i in range(roundi(seconds / DT)):
		s.step(DT, util)


func test_equilibrium_matches_analytic() -> void:
	var s := ShipSystemsModelScript.new()
	assert_almost_eq(s.thermal.get_heat_percent(), 0.0, 1e-9, "Starts at sink temperature")
	_run(s, 600.0)
	var expected := ThermalModelScript.equilibrium_percent(400000.0, 4800.0)
	assert_almost_eq(expected, 33.3333, 1e-3)
	assert_almost_eq(s.thermal.get_heat_percent(), expected, 0.2)
	assert_almost_eq(s.thermal.last_heat_out_w, s.thermal.last_heat_in_w, 1.0, "In == out at equilibrium")
	assert_eq(s.last_snapshot.warning_text, "")

	# Full thrust raises equilibrium to 640 kW / 4800 W/K = 53.3%.
	_run(s, 600.0, 1.0)
	assert_almost_eq(s.thermal.get_heat_percent(), 53.3333, 0.2)


func test_silent_running_traps_heat_and_warns() -> void:
	var s := ShipSystemsModelScript.new()
	_run(s, 600.0)
	assert_true(s.toggle_silent_running())
	assert_false(s.thermal.vents_open, "Silent running closes the vents")

	var t := 0.0
	var prev := s.thermal.get_heat_percent()
	while t < 120.0 and not s.last_snapshot.thermal_warning:
		s.step(DT)
		t += DT
		assert_gt(s.thermal.get_heat_percent(), prev, "Heat rises monotonically while silent")
		prev = s.thermal.get_heat_percent()
	assert_gt(t, 40.0)
	assert_lt(t, 60.0)
	assert_true(s.last_snapshot.warning_text.begins_with("THERMAL WARNING"))
	assert_true(s.last_snapshot.warning_text.ends_with("SILENT RUNNING"))

	assert_false(s.toggle_silent_running())
	assert_true(s.thermal.vents_open)
	s.step(DT)
	assert_lt(s.thermal.get_heat_percent(), prev, "Reopened vents shed heat immediately")


func test_auto_vent_on_critical_and_cooldown() -> void:
	var s := ShipSystemsModelScript.new()
	_run(s, 600.0)
	s.set_silent_running(true)
	var t := 0.0
	while t < 150.0 and s.silent_running:
		s.step(DT)
		t += DT
	assert_false(s.silent_running, "Auto-vent disengages Silent Running")
	assert_true(s.thermal.vents_open)
	assert_true(s.auto_vented_last_step)
	assert_true(s.thermal.get_heat_percent() >= ThermalModelScript.CRITICAL_PERCENT)
	assert_eq(s.last_snapshot.warning_text, "AUTO-VENT: SILENT RUNNING DISENGAGED")
	assert_gt(t, 70.0)
	assert_lt(t, 95.0)

	s.step(DT)
	assert_false(s.auto_vented_last_step, "Auto-vent flag lasts exactly one step")

	_run(s, 200.0)
	assert_lt(s.thermal.get_heat_percent(), 50.0, "Cools below 50% within 200 s")


func test_exponential_step_stability_and_dt_guard() -> void:
	var m := ThermalModelScript.new()
	m.set_heat_percent(120.0)
	m.step(1000.0, 400000.0, 1.0, 1.2)
	assert_almost_eq(m.get_heat_percent(), 33.3333, 1e-3, "Huge dt lands on equilibrium, no overshoot")

	var before := m.temperature_k
	m.step(0.0, 1.0e9)
	m.step(-5.0, 1.0e9)
	assert_eq(m.temperature_k, before, "dt <= 0 leaves state untouched")

	m.step(1000.0, 1.0e9)
	assert_almost_eq(m.temperature_k, ThermalModelScript.MAX_TEMPERATURE_K, 1e-6, "Clamped at 200%")
	m.step(DT, 0.0, 0.0, 1.0)
	assert_true(m.temperature_k <= ThermalModelScript.MAX_TEMPERATURE_K, "Zero conductance stays finite")
	assert_false(is_nan(m.temperature_k))

	var s := ShipSystemsModelScript.new()
	s.external_heat_w = 5000.0
	s.step(0.0)
	assert_almost_eq(s.external_heat_w, 5000.0, 1e-9, "dt <= 0 does not consume external heat")
	assert_almost_eq(s.compute_heat_in_w(0.0), 405000.0, 1e-6)
	s.step(DT)
	assert_almost_eq(s.external_heat_w, 0.0, 1e-9, "External heat is one-frame")
