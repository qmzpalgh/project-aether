extends "res://tests/test_case.gd"

const ShipModuleScript := preload("res://src/core/systems/ship_module.gd")
const ShipSystemsModelScript := preload("res://src/core/systems/ship_systems_model.gd")
const ThermalModelScript := preload("res://src/core/systems/thermal_model.gd")

const State := ShipModuleScript.ModuleState


func _make() -> ShipModuleScript:
	return ShipModuleScript.new("reactor_core", "Reactor Core", 120000.0, 1.0)


func test_damage_state_transitions() -> void:
	var m := _make()
	assert_eq(m.state, State.OPERATIONAL)
	assert_almost_eq(m.get_output_factor(), 1.0)
	assert_almost_eq(m.get_heat_w(), 0.0)

	m.apply_damage(-1.0)
	m.apply_damage(0.0)
	assert_almost_eq(m.integrity, 1.0, 1e-9, "Non-positive damage ignored")

	m.apply_damage(0.55)
	assert_eq(m.get_state_name(), "DAMAGED")
	assert_true(m.is_sparking() and m.is_faulted())
	assert_almost_eq(m.get_output_factor(), 0.6)
	assert_almost_eq(m.get_heat_w(), 120000.0)
	assert_eq(m.format_status(), "Reactor Core: DAMAGED 45%")

	m.apply_damage(0.35)
	assert_eq(m.get_state_name(), "OFFLINE")
	assert_true(m.is_sparking())
	assert_almost_eq(m.get_output_factor(), 0.0)

	m.apply_damage(5.0)
	assert_almost_eq(m.integrity, 0.0, 1e-9, "Integrity clamps at 0")


func test_hysteresis_requires_full_repair() -> void:
	var m := _make()
	m.apply_damage(0.1)
	assert_eq(m.state, State.OPERATIONAL, "Light damage keeps module OPERATIONAL")
	m.apply_repair(0.05)
	assert_almost_eq(m.integrity, 0.9, 1e-9, "Repair ignored while OPERATIONAL")

	m.apply_damage(0.45)
	assert_eq(m.state, State.DAMAGED)
	m.apply_repair(0.45)
	assert_almost_eq(m.integrity, 0.9, 1e-9)
	assert_eq(m.state, State.REPAIRING, "0.9 is still not OPERATIONAL")
	m.set_being_welded(false)
	assert_eq(m.state, State.DAMAGED, "Breaking the arc at 0.9 falls back to DAMAGED")
	m.apply_repair(0.1)
	assert_eq(m.state, State.OPERATIONAL, "Only full integrity clears the fault")
	assert_eq(m.integrity, 1.0)


func test_welding_flag_and_sparks_suppressed() -> void:
	var m := _make()
	m.set_being_welded(true)
	assert_eq(m.state, State.OPERATIONAL, "Welding a healthy module is a no-op")

	m.apply_damage(0.9)
	assert_eq(m.state, State.OFFLINE)
	m.set_being_welded(true)
	assert_eq(m.state, State.REPAIRING)
	assert_false(m.is_sparking(), "Welding suppresses sparks")
	assert_almost_eq(m.get_output_factor(), 0.0, 1e-9, "REPAIRING below OFFLINE threshold has no output")
	m.apply_damage(0.01)
	assert_eq(m.state, State.REPAIRING, "Overheat damage under an active arc does not flicker state")
	m.apply_repair(0.3)
	assert_almost_eq(m.get_output_factor(), 0.6, 1e-9, "Output recovers above OFFLINE threshold")

	m.set_being_welded(false)
	assert_eq(m.state, State.DAMAGED)
	assert_true(m.is_sparking(), "Sparks resume when the arc breaks")


func test_thermal_overload_damages_modules() -> void:
	var s := ShipSystemsModelScript.new()
	# Vents closed so each pinned 140% step stays within a fraction of a percent of 140%.
	s.set_silent_running(true)
	for _i in range(100):
		s.thermal.set_heat_percent(140.0)
		s.step(0.1)
	var reactor_loss := 1.0 - s.get_module(ShipSystemsModelScript.MODULE_REACTOR).integrity
	var radiator_loss := 1.0 - s.get_module(ShipSystemsModelScript.MODULE_RADIATOR_PORT).integrity
	assert_almost_eq(reactor_loss, 0.11, 1e-3)
	assert_almost_eq(radiator_loss, reactor_loss * 0.5, 1e-6)

	var cool := ShipSystemsModelScript.new()
	for _i in range(100):
		cool.thermal.set_heat_percent(95.0)
		cool.step(0.1)
	assert_eq(cool.get_module(ShipSystemsModelScript.MODULE_REACTOR).integrity, 1.0, "No damage below 100%")


func test_reactor_and_radiator_damage_feed_back_into_power_and_cooling() -> void:
	var s := ShipSystemsModelScript.new()
	s.step(0.1)
	assert_eq(s.last_snapshot.thrust_multiplier, 1.0)
	var base_heat := s.compute_heat_in_w(0.0)

	assert_true(s.damage_module("reactor_core", 0.55))
	assert_false(s.damage_module("warp_core", 0.5), "Unknown module id rejected")
	assert_false(s.repair_module("warp_core", 0.5), "Unknown module id rejected")
	s.step(0.1)
	assert_almost_eq(s.power.capacity_factor, 0.6, 1e-9)
	assert_almost_eq(s.last_snapshot.thrust_multiplier, 0.6, 1e-9)
	assert_almost_eq(s.power.get_pip_heat_w(), 144000.0, 1e-6)
	assert_almost_eq(s.compute_heat_in_w(0.0) - base_heat, 120000.0 - 96000.0, 1e-6)
	assert_eq(s.last_snapshot.module_states["reactor_core"], "DAMAGED")
	assert_eq(s.last_snapshot.sparking_module_ids, ["reactor_core"] as Array[String])

	# Conduit fault halves only part of the capacity: 1.0 * (0.5 + 0.5 * 0.6) = 0.8.
	var c := ShipSystemsModelScript.new()
	c.damage_module("power_conduit", 0.5)
	c.step(0.1)
	assert_almost_eq(c.power.capacity_factor, 0.8, 1e-9)

	# One DAMAGED radiator: factor 0.8, plus 40 kW leak -> 440 kW / (4000 * 0.8 * 1.2).
	var r := ShipSystemsModelScript.new()
	r.damage_module("radiator_port", 0.5)
	for _i in range(6000):
		r.step(0.1)
	assert_almost_eq(r.compute_radiator_factor(), 0.8, 1e-9)
	assert_almost_eq(
		r.thermal.get_heat_percent(),
		ThermalModelScript.equilibrium_percent(440000.0, 3840.0),
		0.2
	)
