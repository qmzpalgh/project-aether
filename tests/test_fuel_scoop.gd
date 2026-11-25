extends "res://tests/test_case.gd"
## Stage 5: corona heat, scoop intake, and the scooping thermal equilibrium.

const CoronaModelScript := preload("res://src/core/systems/corona_model.gd")
const StarRecordScript := preload("res://src/core/galaxy/star_record.gd")
const ShipSystemsModelScript := preload("res://src/core/systems/ship_systems_model.gd")
const ThermalModelScript := preload("res://src/core/systems/thermal_model.gd")
const SupercruiseModelScript := preload("res://src/core/flight/supercruise_model.gd")

const DT := 1.0 / 60.0
const BAND := 7.0e8


func _star(spectral: String, temperature: float) -> StarRecordScript:
	var r := StarRecordScript.new()
	r.spectral_class = spectral
	r.temperature_k = temperature
	return r


func test_heat_and_rate_rise_with_depth() -> void:
	var c := CoronaModelScript.new()
	var last_heat := -1.0
	var last_rate := -1.0
	for alt in [0.9, 0.6, 0.3, 0.1, 0.0]:
		c.step(DT, _star("G", 5772.0), alt * BAND, BAND, true, false)
		assert_gt(c.star_heat_w, last_heat)
		assert_gt(c.scoop_rate_t_s, last_rate)
		last_heat = c.star_heat_w
		last_rate = c.scoop_rate_t_s
	assert_almost_eq(last_heat, CoronaModelScript.STAR_HEAT_W, 1.0)


func test_no_scooping_outside_band_or_wrong_class() -> void:
	var c := CoronaModelScript.new()
	assert_almost_eq(c.step(DT, _star("G", 5772.0), BAND * 1.01, BAND, true, false), 0.0, 0.0)
	assert_almost_eq(c.star_heat_w, 0.0, 0.0)
	assert_almost_eq(c.step(DT, _star("G", 5772.0), 0.3 * BAND, BAND, false, false), 0.0, 0.0, "cruise only")
	assert_almost_eq(c.step(DT, _star("WD", 15000.0), 0.3 * BAND, BAND, true, false), 0.0, 0.0)
	assert_gt(c.star_heat_w, 0.0, "a white dwarf still heats the hull")
	c.step(DT, _star("BH", 0.0), 0.0, BAND, true, false)
	assert_almost_eq(c.star_heat_w, 0.0, 0.0, "a black hole has no corona")
	c.step(DT, _star("G", 5772.0), 0.3 * BAND, BAND, true, true)
	assert_false(c.scooping, "full tank stops the scoop")
	c.scoop_rating = 0.0
	c.step(DT, _star("G", 5772.0), 0.3 * BAND, BAND, true, false)
	assert_false(c.scooping, "no scoop fitted")


func test_hotter_stars_heat_more() -> void:
	assert_gt(
		CoronaModelScript.compute_star_heat_w(_star("O", 35000.0), 0.5),
		CoronaModelScript.compute_star_heat_w(_star("M", 3000.0), 0.5)
	)


func _equilibrium(altitude_fraction: float) -> float:
	var ship := ShipSystemsModelScript.new()
	var c := CoronaModelScript.new()
	for _i in range(60 * 180):
		c.step(DT, _star("G", 5772.0), altitude_fraction * BAND, BAND, true, false)
		ship.external_heat_w += c.get_heat_w() + SupercruiseModelScript.CRUISE_HEAT_W
		ship.thermal.step(DT, ship.compute_heat_in_w(0.0), 1.0, ship.power.get_radiator_boost())
		ship.external_heat_w = 0.0
	return ship.thermal.get_heat_percent()


func test_scooping_thermal_equilibrium() -> void:
	var outer := _equilibrium(0.6)
	var inner := _equilibrium(0.0)
	assert_lt(outer, 100.0, "shallow scooping is sustainable")
	assert_gt(inner, 100.0, "the corona floor overheats the ship")
	var ship := ShipSystemsModelScript.new()
	var heat := (
		ship.compute_heat_in_w(0.0) + SupercruiseModelScript.CRUISE_HEAT_W
		+ CoronaModelScript.STAR_HEAT_W + CoronaModelScript.SCOOP_HEAT_W
	)
	var g := ThermalModelScript.RADIATOR_CONDUCTANCE_W_PER_K * ship.power.get_radiator_boost()
	assert_almost_eq(inner, ThermalModelScript.equilibrium_percent(heat, g), 0.05, "matches the analytic limit")


func test_fuel_gain_is_dt_independent() -> void:
	var a := CoronaModelScript.new()
	var b := CoronaModelScript.new()
	var coarse := a.step(1.0, _star("K", 4500.0), 0.4 * BAND, BAND, true, false)
	var fine := 0.0
	for _i in range(60):
		fine += b.step(DT, _star("K", 4500.0), 0.4 * BAND, BAND, true, false)
	assert_almost_eq(coarse, fine, 1e-9)
