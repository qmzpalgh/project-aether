extends "res://tests/test_case.gd"

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const ShuttleFlightModelScript := preload("res://src/core/flight/shuttle_flight_model.gd")
const ArcWelderModelScript := preload("res://src/core/systems/arc_welder_model.gd")
const DebugHudSnapshotScript := preload("res://src/core/telemetry/debug_hud_snapshot.gd")

const DT := 1.0 / 60.0


## With the pilot out of the seat the stick is neutral: FA ON brakes to rest, FA OFF coasts.
func test_unattended_flight_assist_holds_or_coasts() -> void:
	var neutral := ShuttleFlightModelScript.FlightControlInput.new()
	var vel := Vector3(6.0, -4.0, -30.0)
	for mult in [1.0, 0.6, 0.25]:
		var held := ShuttleFlightModelScript.new()
		held.set_thrust_multiplier(mult)
		held.reset_state(Vector3dScript.zero(), Basis.IDENTITY, vel, Vector3(0.3, -0.2, 0.4))
		for _i in range(roundi(20.0 / DT)):
			held.step(neutral, DT)
		assert_lt(held.linear_velocity_sys.length(), 0.05, "FA ON brakes to rest, mult=%.2f" % mult)
		assert_lt(held.angular_velocity_body.length(), 0.005, "FA ON stops rotation, mult=%.2f" % mult)

		var coast := ShuttleFlightModelScript.new()
		coast.set_thrust_multiplier(mult)
		coast.set_flight_assist(false)
		coast.reset_state(Vector3dScript.zero(), Basis.IDENTITY, vel)
		for _i in range(roundi(20.0 / DT)):
			coast.step(neutral, DT)
		assert_almost_eq(coast.linear_velocity_sys.distance_to(vel), 0.0, 1e-4, "FA OFF coasts")


func test_arc_welder_repair_battery_and_heat() -> void:
	var w := ArcWelderModelScript.new()
	assert_almost_eq(w.step(0.1, true, true, 5.0), 0.0, 1e-9, "Holstered welder cannot fire")
	assert_false(w.firing)
	assert_true(w.toggle_equipped())

	var repaired := 0.0
	for _i in range(40):
		repaired += w.step(0.1, true, true, 5.0)
		assert_almost_eq(w.get_arc_heat_w(), 15000.0)
	assert_almost_eq(repaired, 1.0, 1e-6)
	assert_almost_eq(w.battery_percent, 60.0, 1e-6)
	assert_eq(w.format_status("Reactor Core"), "ARC WELDER: WELDING | Battery 60% | Target: Reactor Core")

	assert_almost_eq(w.step(1.0, false, true, 5.0), 0.0)
	assert_almost_eq(w.battery_percent, 65.0, 1e-6, "Idle recharge")
	assert_almost_eq(w.get_arc_heat_w(), 0.0)
	assert_eq(w.format_status(), "ARC WELDER: READY | Battery 65%")

	assert_almost_eq(w.step(0.1, true, false, 5.0), 0.0, 1e-9, "Out of range yields no repair")
	assert_true(w.firing, "Arc still burns battery out of range")
	assert_almost_eq(w.battery_percent, 64.0, 1e-6)

	w.battery_percent = 0.0
	assert_almost_eq(w.step(0.1, true, true, 0.0), 0.0, 1e-9, "Empty battery cannot fire")
	assert_false(w.firing)

	var before := w.battery_percent
	assert_almost_eq(w.step(0.0, true, true, 50.0), 0.0)
	assert_eq(w.battery_percent, before, "dt <= 0 is inert")

	w.battery_percent = 99.9
	w.step(10.0, false, false, 5.0)
	assert_almost_eq(w.battery_percent, 100.0, 1e-9, "Recharge caps at 100%")

	w.step(0.1, true, true, 0.0)
	assert_true(w.firing)
	assert_false(w.toggle_equipped())
	assert_false(w.firing, "Holstering kills the arc")
	assert_eq(w.format_status(), "ARC WELDER: HOLSTERED | Battery 99%")


func test_thrust_multiplier_and_hud_snapshot_compat() -> void:
	var ctrl := ShuttleFlightModelScript.FlightControlInput.new()
	ctrl.linear_cmd_body = Vector3(0.0, 0.0, -1.0)
	for pair in [[1.0, 20.0], [1.1, 22.0], [0.25, 5.0]]:
		var model := ShuttleFlightModelScript.new()
		model.set_flight_assist(false)
		model.set_thrust_multiplier(pair[0])
		var snap := model.step(ctrl, 0.1)
		assert_almost_eq(snap.linear_accel_body.z, -float(pair[1]), 1e-5)
		assert_almost_eq(model.get_thrust_utilization(), 1.0, 1e-5)

	var fa := ShuttleFlightModelScript.new()
	fa.set_thrust_multiplier(0.6)
	for _i in range(1200):
		fa.step(ctrl, DT)
	assert_almost_eq(fa.linear_velocity_sys.length(), 72.0, 0.1, "FA ON speed cap scales with multiplier")

	var clamped := ShuttleFlightModelScript.new()
	clamped.set_thrust_multiplier(9.0)
	assert_almost_eq(clamped.thrust_multiplier, 2.0)
	clamped.set_thrust_multiplier(-1.0)
	assert_almost_eq(clamped.thrust_multiplier, 0.0)
	var dead := clamped.step(ctrl, 0.1)
	assert_true(dead.thrust_utilization_body.is_finite(), "Zero multiplier stays finite")

	var hud := DebugHudSnapshotScript.new()
	hud.flight_status = "Flight: FA ON"
	hud.combat_lockout_text = "LOCKOUT"
	var base := hud.format_full_overlay()
	assert_eq(base, "\n".join([
		hud.format_grid_id(),
		hud.format_gravity(),
		hud.format_velocity(),
		"Ship Heat: N/A",
		"Mode: WALK | Mag-Boots: OFF",
		"Flight: FA ON",
		"LOCKOUT",
	]), "Empty Stage 3 fields reproduce the Stage 2 overlay")

	hud.systems_status = "PWR"
	hud.thermal_warning_text = "THERMAL WARNING"
	hud.tool_status = "ARC WELDER: READY"
	assert_eq(hud.format_full_overlay(), base + "\nPWR\nTHERMAL WARNING\nARC WELDER: READY")
	hud.thermal_warning_text = ""
	assert_eq(hud.format_full_overlay(), base + "\nPWR\nARC WELDER: READY")
