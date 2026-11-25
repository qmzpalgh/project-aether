extends "res://tests/test_case.gd"

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")
const LocalInstanceFrameScript := preload("res://src/core/astro/local_instance_frame.gd")
const SupercruiseModelScript := preload("res://src/core/flight/supercruise_model.gd")
const ShuttleFlightModelScript := preload("res://src/core/flight/shuttle_flight_model.gd")

const C := StarSystemModelScript.LIGHT_SPEED_MPS
const AU := StarSystemModelScript.AU_M
const Event := SupercruiseModelScript.StepEvent
const DT := 1.0 / 60.0

var _s: StarSystemModelScript
var _m: SupercruiseModelScript


func before_each() -> void:
	_s = StarSystemModelScript.create_reference_system()
	_m = SupercruiseModelScript.new()


func test_cap_is_monotonic_and_starts_at_v_min() -> void:
	for id in _s.body_order:
		var body := _s.get_body(id)
		var prev := 0.0
		for i in range(200):
			var cap := SupercruiseModelScript.compute_body_cap(
				body, body.get_exclusion_radius() + (pow(1.2, i) - 1.0)
			)
			assert_true(cap >= prev and cap >= 2500.0, "%s cap monotonic" % id)
			prev = cap
		assert_eq(SupercruiseModelScript.compute_body_cap(body, body.get_exclusion_radius()), 2500.0)
		assert_eq(SupercruiseModelScript.compute_body_cap(body, 0.0), 2500.0)


func test_heavier_bodies_have_deeper_wells() -> void:
	for alt in [1.0e8, 1.0e10, 1.0e11]:
		var caps := PackedFloat64Array()
		for id in ["star", "gas_giant", "moon"]:
			var body := _s.get_body(id)
			caps.append(SupercruiseModelScript.compute_body_cap(body, body.get_exclusion_radius() + alt))
		assert_true(caps[0] < caps[1] and caps[1] <= caps[2], "well depth ordered by mass at %s" % alt)


func test_system_cap_range_and_limiting_body() -> void:
	var near := _s.get_position("moon").add(Vector3dScript.new(0.0, 1.6e6, 0.0))
	var cap := SupercruiseModelScript.compute_cap(_s, near)
	assert_eq(cap.body_id, "moon")
	assert_lt(cap.speed_mps, 1.0e5)
	var far := SupercruiseModelScript.compute_cap(_s, Vector3dScript.new(0.0, 20.0 * AU, 0.0))
	assert_gt(far.speed_mps / C, 2000.0)
	var at_1au := SupercruiseModelScript.compute_cap(_s, Vector3dScript.new(-AU, 0.0, 0.0))
	assert_eq(at_1au.body_id, "star")
	assert_true(at_1au.speed_mps > 100.0 * C and at_1au.speed_mps < 1000.0 * C)


func test_speed_scales_from_sublight_past_2000c() -> void:
	_m.begin_cruise(_s, Vector3dScript.new(0.0, 20.0 * AU, 0.0), Vector3dScript.zero())
	_m.set_throttle(1.0)
	assert_lt(_m.speed_mps, 0.1 * C)
	var prev := 0.0
	for _i in range(60 * 24):
		_m.step_cruise(DT, _s, Vector3dScript.new(0.0, 1.0, 0.0))
		assert_true(_m.speed_mps >= prev, "monotonic acceleration in open space")
		prev = _m.speed_mps
	assert_gt(_m.speed_mps / C, 2000.0)
	_m.set_throttle(0.0)
	for _i in range(60 * 14):
		_m.step_cruise(DT, _s, Vector3dScript.new(0.0, 1.0, 0.0))
	assert_almost_eq(_m.speed_mps, 2500.0, 1e-6, "throttle zero settles at V_MIN")


func test_charge_gates_and_cooldown() -> void:
	var station := _s.get_position("station")
	var up := Vector3dScript.new(0.0, 1.0, 0.0)
	var near := station.add(Vector3dScript.new(0.0, 1000.0, 0.0))
	assert_false(_m.request_engage(_s, near, up))
	assert_true(_m.last_message.contains("MASS LOCKED"))
	var ok := station.add(Vector3dScript.new(0.0, 2500.0, 0.0))
	assert_false(_m.request_engage(_s, ok, up.negated()), "heading into the station")
	assert_true(_m.last_message.contains("OBSTRUCTED"))
	assert_true(_m.request_engage(_s, ok, up))
	assert_true(_m.is_hatch_locked())
	assert_false(_m.request_engage(_s, ok, up), "already charging")
	_m.cancel_charge()
	assert_eq(_m.state, SupercruiseModelScript.State.NORMAL)
	_m.request_engage(_s, ok, up)
	# Drifting back inside the lock before completion aborts.
	assert_eq(_m.step_idle(5.1, _s, near, Vector3dScript.zero(), up), Event.CHARGE_ABORTED)
	_m.request_engage(_s, ok, up)
	assert_eq(_m.step_idle(4.9, _s, ok, _s.get_velocity("station"), up), Event.NONE)
	assert_eq(_m.step_idle(0.2, _s, ok, _s.get_velocity("station"), up), Event.ENGAGED)
	assert_eq(_m.soi_body_id, "station")
	assert_lt(_m.get_ship_position_d(_s).distance_to(ok), 1e-3, "entry position continuous")
	# Beyond station drop-assist range a manual drop goes straight to cooldown.
	_m.begin_cruise(
		_s, _s.get_position("moon").add(Vector3dScript.new(0.0, 1.8e6, 0.0)), _s.get_velocity("moon")
	)
	_m.set_throttle(0.0)
	for _i in range(150):
		_m.step_cruise(DT, _s, up)
	assert_true(_m.request_drop(_s))
	assert_eq(_m.step_cruise(DT, _s, up), Event.DROP_MANUAL)
	assert_eq(_m.state, SupercruiseModelScript.State.COOLDOWN)
	_m.step_idle(3.9, _s, ok, Vector3dScript.zero(), up)
	assert_eq(_m.state, SupercruiseModelScript.State.COOLDOWN)
	_m.step_idle(0.2, _s, ok, Vector3dScript.zero(), up)
	assert_eq(_m.state, SupercruiseModelScript.State.NORMAL)


func test_drop_refused_when_fast_or_unmatched() -> void:
	_m.begin_cruise(_s, Vector3dScript.new(0.0, 5.0 * AU, 0.0), Vector3dScript.zero())
	assert_false(_m.request_drop(_s))
	assert_eq(_m.last_message, "MATCHING ORBITAL VELOCITY")
	for _i in range(60 * 10):
		_m.step_cruise(DT, _s, Vector3dScript.new(0.0, 1.0, 0.0))
	assert_false(_m.request_drop(_s))
	assert_eq(_m.last_message, "TOO FAST TO DROP")


func test_soi_crossing_is_continuous_and_matches_velocity() -> void:
	var soi := _s.get_body("moon").soi_radius_m
	var start := _s.get_position("moon").add(Vector3dScript.new(0.0, soi * 1.002, 0.0))
	_m.begin_cruise(_s, start, _s.get_velocity("gas_giant"))
	_m.set_throttle(0.2)
	assert_eq(_m.soi_body_id, "gas_giant")
	var down := Vector3dScript.new(0.0, -1.0, 0.0)
	var crossed := false
	var prev_pos := _m.get_ship_position_d(_s)
	var prev_v := _m.get_frame_velocity_d(_s)
	for _i in range(60 * 10):
		_s.advance(DT)
		_m.step_cruise(DT, _s, down)
		var pos := _m.get_ship_position_d(_s)
		var v := _m.get_frame_velocity_d(_s)
		assert_lt(pos.distance_to(prev_pos), (_m.speed_mps * 1.2 + 60000.0) * DT, "no position jump")
		assert_lt(v.distance_to(prev_v), 800.0, "frame velocity blends instead of stepping")
		prev_pos = pos
		prev_v = v
		crossed = crossed or _m.soi_body_id == "moon"
		if crossed and _m.get_soi_match_fraction() >= 1.0:
			break
	assert_true(crossed)
	assert_eq(_m.get_soi_match_fraction(), 1.0)
	assert_lt(_m.get_frame_velocity_d(_s).distance_to(_s.get_velocity("moon")), 1e-3, "co-moving match")


func test_swept_exclusion_never_tunnels() -> void:
	for dt in [DT, 0.1, 1.0, 5.0]:
		for id in ["star", "gas_giant", "moon", "station"]:
			_s = StarSystemModelScript.create_reference_system()
			_m = SupercruiseModelScript.new()
			var radius := _s.get_body(id).get_exclusion_radius()
			# Above the ecliptic, so the line of flight meets nothing else first.
			var start := _s.get_position(id).add(Vector3dScript.new(0.0, radius * 3.0 + 2.0e5, 0.0))
			_m.begin_cruise(_s, start, _s.get_velocity(id))
			_m.set_throttle(1.0)
			var event := Event.NONE
			var elapsed := 0.0
			while event == Event.NONE and elapsed < 400.0:
				_s.advance(dt)
				event = _m.step_cruise(
					dt, _s, _s.get_position(id).sub(_m.get_ship_position_d(_s)).normalized()
				)
				elapsed += dt
				assert_gt(_s.get_distance_to(id, _m.get_ship_position_d(_s)), radius - 1.0, "%s dt=%s" % [id, dt])
			assert_true(event == Event.DROP_ARRIVAL or event == Event.DROP_EMERGENCY, "%s dt=%s dropped" % [id, dt])


func test_step_attitude_rotates_without_translation() -> void:
	var fm := ShuttleFlightModelScript.new()
	fm.linear_velocity_sys = Vector3(3.0, 2.0, 1.0)
	fm.set_flight_assist(false)
	for _i in range(60):
		fm.step_attitude(Vector3(0.0, 1.0, 0.0), DT)
	assert_gt(fm.orientation.get_rotation_quaternion().angle_to(Quaternion.IDENTITY), 0.3)
	assert_eq(fm.linear_velocity_sys, Vector3(3.0, 2.0, 1.0))
	assert_eq(fm.position_d.length(), 0.0)
	assert_eq(fm.last_linear_accel_body, Vector3.ZERO, "0.0g interior")
	assert_false(fm.flight_assist_enabled)


func test_full_flight_station_to_moon() -> void:
	var station := _s.get_position("station")
	_m.begin_cruise(
		_s, station.add(Vector3dScript.new(0.0, 4000.0, 0.0)), _s.get_velocity("station")
	)
	_m.set_throttle(1.0)
	var event := Event.NONE
	var t := 0.0
	var max_c := 0.0
	var braked := false
	while event == Event.NONE and t < 300.0:
		_s.advance(DT)
		event = _m.step_cruise(
			DT, _s, _s.get_position("moon").sub(_m.get_ship_position_d(_s)).normalized()
		)
		t += DT
		max_c = maxf(max_c, _m.speed_mps / C)
		braked = braked or _m.well_braking
	assert_eq(event, Event.DROP_ARRIVAL)
	assert_gt(max_c, 100.0)
	assert_true(braked, "gravity well forced braking")
	assert_lt(t, 180.0, "flight time is playable")
	assert_almost_eq(_s.get_altitude("moon", _m.get_ship_position_d(_s)), 3.0e4, 1.0)
	var f := LocalInstanceFrameScript.new()
	var pos := _m.get_ship_position_d(_s)
	f.anchor_to_parking_orbit(_s, "moon", _m.rel_pos_d, Vector3dScript.new(1.0, 0.0, 0.0))
	assert_lt(f.get_origin_d(_s).distance_to(pos), 1e-3)


func test_station_drop_assist_glides_to_slot() -> void:
	var dirs := [
		Vector3dScript.new(1.0, 0.0, 0.0),
		Vector3dScript.new(0.0, 0.0, -1.0),
		Vector3dScript.new(0.0, 0.0, 1.0),
		Vector3dScript.new(0.3, -0.8, -0.5),
	]
	for dir in dirs:
		_m = SupercruiseModelScript.new()
		var start := _s.get_position("station").add(dir.normalized().mul_scalar(9.0e6))
		_m.begin_cruise(_s, start, Vector3dScript.zero())
		# Fast and unmatched: refused in open space, accepted by the station.
		_m.speed_mps = 1.5e7
		assert_true(_m.request_drop(_s))
		assert_eq(_m.step_cruise(DT, _s, dir.negated()), Event.DROP_MANUAL)
		assert_true(_m.is_gliding() and _m.is_hatch_locked())
		assert_lt(_m.get_ship_position_d(_s).distance_to(start), 1e-2, "glide starts where the drop happened")
		_m.set_glide_attitude(Basis(Vector3.UP, 2.0))
		var basis := Basis.IDENTITY
		var prev := _m.rel_pos_d
		var ticks := 0
		while _m.is_gliding() and ticks < 400:
			basis = _m.step_glide(DT)
			assert_gt(_m.rel_pos_d.length(), 999.99, "never cuts through the station")
			assert_lt(_m.rel_pos_d.distance_to(prev), prev.length() * 0.1 + 1.0, "continuous, no jump")
			prev = _m.rel_pos_d
			ticks += 1
		assert_lt(ticks, 245)
		assert_lt(_m.rel_pos_d.distance_to(Vector3dScript.new(0.0, 0.0, 1000.0)), 1e-6)
		assert_lt((-basis.z).distance_to(Vector3(0.0, 0.0, -1.0)), 1e-5, "faces the slot")
		assert_eq(_m.state, SupercruiseModelScript.State.COOLDOWN)
		assert_eq(_m.speed_mps, 0.0)


func test_drop_assist_range_boundary() -> void:
	var up := Vector3dScript.new(0.0, 1.0, 0.0)
	_m.begin_cruise(_s, _s.get_position("station").add(up.mul_scalar(1.01e7)), Vector3dScript.zero())
	_m.speed_mps = 1.5e7
	assert_eq(_m.find_drop_assist(_s), "")
	assert_false(_m.request_drop(_s))
	_m.begin_cruise(_s, _s.get_position("station").add(up.mul_scalar(0.99e7)), Vector3dScript.zero())
	assert_eq(_m.find_drop_assist(_s), "station")


func test_eta_predicts_simulated_flight() -> void:
	var start := _s.get_position("station").add(Vector3dScript.new(0.0, 4000.0, 0.0))
	_m.begin_cruise(_s, start, _s.get_velocity("station"))
	_m.set_throttle(0.8)
	var predictions: Array = []
	var t := 0.0
	var event := Event.NONE
	while event == Event.NONE and t < 400.0:
		var heading := _s.get_position("moon").sub(_m.get_ship_position_d(_s)).normalized()
		if predictions.is_empty() or t - float(predictions[-1][0]) >= 10.0:
			predictions.append([t, _m.estimate_eta_s(_s, "moon", heading)])
		_s.advance(DT)
		event = _m.step_cruise(DT, _s, heading)
		t += DT
	assert_gt(predictions.size(), 4)
	for p in predictions:
		assert_almost_eq(float(p[0]) + float(p[1]), t, 3.0, "ETA at t=%.0f" % p[0])
	_m.begin_cruise(_s, start, _s.get_velocity("station"))
	assert_eq(_m.estimate_eta_s(_s, "moon", _s.get_position("moon").sub(start).normalized().negated()), INF)


func test_format_eta() -> void:
	assert_eq(StarSystemModelScript.format_eta(INF), "--")
	assert_eq(StarSystemModelScript.format_eta(41.2), "42s")
	assert_eq(StarSystemModelScript.format_eta(125.0), "2m 05s")
	assert_eq(StarSystemModelScript.format_eta(3700.0), "1h 01m")
