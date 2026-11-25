extends "res://tests/test_case.gd"
## Stage 5: fuel consumption / range curves and the hyperspace jump state machine.

const FuelModelScript := preload("res://src/core/systems/fuel_model.gd")
const JumpDriveModelScript := preload("res://src/core/flight/jump_drive_model.gd")

const DT := 1.0 / 60.0


func test_jump_fuel_grows_with_distance_and_mass() -> void:
	var f := FuelModelScript.new()
	assert_gt(f.get_jump_fuel(10.0), f.get_jump_fuel(5.0))
	var light := f.get_jump_fuel(10.0)
	f.cargo_mass_t = 20.0
	assert_gt(f.get_jump_fuel(10.0), light, "cargo mass costs fuel")
	assert_almost_eq(f.get_jump_fuel(0.0), FuelModelScript.BASE_JUMP_T, 1e-12)


func test_range_is_the_inverse_of_fuel_cost() -> void:
	var f := FuelModelScript.new()
	for fuel_t in [0.5, 1.5, 3.0, 16.0]:
		f.fuel_t = fuel_t
		var d := f.get_jump_range()
		assert_almost_eq(f.get_jump_fuel(d), minf(fuel_t, f.max_jump_fuel_t), 1e-9, "fuel at range")
	f.fuel_t = 0.1
	assert_almost_eq(f.get_jump_range(), 0.0, 1e-12)


func test_jump_refused_without_range_or_fuel() -> void:
	var f := FuelModelScript.new()
	assert_eq(f.get_jump_block_reason(60.0), "OUT OF RANGE")
	f.fuel_t = 1.0
	assert_eq(f.get_jump_block_reason(10.0), "INSUFFICIENT FUEL")
	assert_false(f.consume_jump(10.0))
	assert_almost_eq(f.fuel_t, 1.0, 1e-12, "refused jump burns nothing")


func test_consume_matches_quote() -> void:
	var f := FuelModelScript.new()
	var cost := f.get_jump_fuel(9.0)
	assert_true(f.consume_jump(9.0))
	assert_almost_eq(f.fuel_t, 16.0 - cost, 1e-9)


func test_reserve_prevents_soft_lock() -> void:
	var f := FuelModelScript.new()
	f.fuel_t = 0.0
	assert_true(f.is_empty())
	for _i in range(60 * 130):
		f.step_normal_space(DT)
	assert_almost_eq(f.fuel_t, FuelModelScript.RESERVE_T, 1e-6)
	assert_gt(f.get_jump_range(), 10.0, "reserve must reach the nearest cluster link")
	f.step_cruise(1.0)
	assert_almost_eq(f.fuel_t, FuelModelScript.RESERVE_T - FuelModelScript.CRUISE_BURN_T_PER_S, 1e-9)


func test_tank_clamps() -> void:
	var f := FuelModelScript.new()
	f.fuel_t = 15.9
	assert_almost_eq(f.add(5.0), 0.1, 1e-9)
	assert_true(f.is_full())


func test_full_jump_sequence_and_timing() -> void:
	var j := JumpDriveModelScript.new()
	assert_true(j.request(3, ""))
	var events: Array = []
	var elapsed := 0.0
	while j.is_active() and elapsed < 30.0:
		var e := j.step(DT, 1.0)
		elapsed += DT
		if e != JumpDriveModelScript.JumpEvent.NONE:
			events.append(e)
	assert_eq(events, [
		JumpDriveModelScript.JumpEvent.ENTER_TUNNEL,
		JumpDriveModelScript.JumpEvent.SWAP_SYSTEM,
		JumpDriveModelScript.JumpEvent.ARRIVED,
	])
	assert_almost_eq(elapsed, 16.0, 0.1, "5 s spool + 3 s countdown + 8 s tunnel")


func test_misalignment_holds_the_countdown() -> void:
	var j := JumpDriveModelScript.new()
	j.request(1, "")
	for _i in range(60 * 20):
		j.step(DT, cos(deg_to_rad(12.0)))
	assert_eq(j.get_state_name(), "COUNTDOWN", "must hold until aligned")
	for _i in range(60 * 3 + 2):
		j.step(DT, cos(deg_to_rad(8.0)))
	assert_true(j.is_in_tunnel())


func test_abort_rules() -> void:
	var j := JumpDriveModelScript.new()
	assert_false(j.request(1, "NO ROUTE PLOTTED"))
	assert_eq(j.last_message, "NO ROUTE PLOTTED")
	j.request(1, "")
	assert_gt(j.get_heat_w(), 0.0, "spooling makes heat")
	assert_eq(j.step(DT, 1.0, "MASS LOCKED"), JumpDriveModelScript.JumpEvent.ABORTED)
	assert_false(j.is_active())
	j.request(1, "")
	assert_true(j.cancel())
	j.request(1, "")
	for _i in range(60 * 9):
		j.step(DT, 1.0)
	assert_true(j.is_in_tunnel())
	assert_false(j.cancel(), "no abort inside hyperspace")
	assert_eq(j.step(DT, -1.0, "MASS LOCKED"), JumpDriveModelScript.JumpEvent.NONE, "tunnel ignores blocks")
