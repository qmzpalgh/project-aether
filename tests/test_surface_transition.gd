extends "res://tests/test_case.gd"
## Stage 4b: orbital cruise -> glide -> surface normal space, gravity blending, and frame continuity.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const PlanetTerrainScript := preload("res://src/core/astro/planet_terrain.gd")
const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")
const LocalInstanceFrameScript := preload("res://src/core/astro/local_instance_frame.gd")
const SupercruiseModelScript := preload("res://src/core/flight/supercruise_model.gd")
const Model := preload("res://src/core/flight/surface_transition_model.gd")

const DT := 1.0 / 60.0
const R := 1.5e6

var _m: Model = null
var _t: PlanetTerrainScript = null


func before_each() -> void:
	_m = Model.new()
	_t = PlanetTerrainScript.create(R)


func test_phase_by_altitude_and_frame() -> void:
	var P := Model.Phase
	assert_eq(_m.update_phase(1.0e6, true, false, false, false), P.DEEP_SPACE)
	assert_eq(_m.update_phase(1.99e5, true, false, false, false), P.ORBITAL_CRUISE)
	assert_eq(_m.update_phase(2.0e5, true, false, false, false), P.DEEP_SPACE)
	assert_eq(_m.update_phase(2.9e4, false, true, false, false), P.GLIDE)
	assert_eq(_m.update_phase(2.9e3, false, false, true, false), P.SURFACE_FLIGHT)
	assert_eq(_m.update_phase(6.0, false, false, true, true), P.LANDED)
	assert_eq(_m.update_phase(6.0e3, true, false, false, false), P.ORBITAL_CRUISE, "climbing out")


func test_surface_gravity_is_point_three_g() -> void:
	var moon := StarSystemModelScript.create_reference_system().get_body("moon")
	var g := Model.gravity_accel(Vector3dScript.new(0.0, R, 0.0), moon.gm)
	assert_almost_eq(g.y, -0.3 * 9.81, 1e-5)
	assert_almost_eq(
		Model.gravity_accel(Vector3dScript.new(2.0 * R, 0.0, 0.0), moon.gm).x, -0.075 * 9.81, 1e-5
	)
	assert_eq(Model.gravity_accel(Vector3dScript.zero(), moon.gm), Vector3.ZERO)


func test_glide_speed_and_gravity_blend_are_monotonic() -> void:
	_m.begin_glide(30000.0)
	assert_almost_eq(_m.compute_glide_speed(30000.0), 2500.0, 1e-6)
	assert_almost_eq(_m.compute_glide_speed(3000.0), 150.0, 1e-6)
	var prev_v := INF
	var prev_w := -1.0
	for alt in range(30000, 2999, -500):
		_m.glide_altitude_m = float(alt)
		var v := _m.compute_glide_speed(alt)
		assert_lt(v, prev_v)
		assert_true(_m.get_gravity_blend() >= prev_w)
		prev_v = v
		prev_w = _m.get_gravity_blend()
	assert_almost_eq(prev_w, 1.0, 1e-9)
	_m.glide_altitude_m = 30000.0
	assert_almost_eq(_m.get_gravity_blend(), 0.0, 1e-9)


func test_interior_gravity_by_phase() -> void:
	var g := Vector3(0.0, -2.943, 0.0)
	var hover := Vector3(0.0, 2.943, 0.0)
	_m.phase = Model.Phase.ORBITAL_CRUISE
	assert_eq(_m.compute_interior_accel(g, hover), Vector3.ZERO)
	_m.phase = Model.Phase.SURFACE_FLIGHT
	assert_eq(_m.compute_interior_accel(g, hover), g, "hover feels full weight")
	assert_eq(_m.compute_interior_accel(g, Vector3.ZERO), Vector3.ZERO, "free fall")
	_m.phase = Model.Phase.LANDED
	assert_eq(_m.compute_interior_accel(g, Vector3.ZERO), g)


func test_glide_direction_corridor() -> void:
	var up := Vector3dScript.new(0.0, 1.0, 0.0)
	for pitch_deg in [-90.0, -75.0, -30.0, -2.0, 8.0]:
		var p := deg_to_rad(pitch_deg)
		var dir := Model.clamp_glide_direction(Vector3dScript.new(cos(p), sin(p), 0.0), up)
		assert_almost_eq(dir.length(), 1.0, 1e-9)
		var out := rad_to_deg(asin(dir.dot(up)))
		assert_true(out >= -60.001 and out <= -9.999, "%.1f -> %.2f" % [pitch_deg, out])


func test_glide_reaches_surface_flight_without_tunnelling() -> void:
	for dt in [DT, 0.5, 4.0]:
		_m = Model.new()
		var rel := Vector3dScript.new(0.2, 0.9, -0.4).normalized().mul_scalar(R + 30000.0)
		_m.begin_glide(_t.altitude_approx(rel))
		var elapsed := 0.0
		var event := Model.GlideEvent.NONE
		while event == Model.GlideEvent.NONE and elapsed < 200.0:
			var up := rel.normalized()
			var side := Vector3dScript.new(1.0, 0.0, 0.0)
			var heading := side.sub(up.mul_scalar(side.dot(up))).normalized().sub(up).normalized()
			var prev := rel
			var out := _m.step_glide(dt, rel, heading, _t)
			event = out[0]
			rel = out[1]
			assert_lt(rel.distance_to(prev), 2500.1 * dt, "continuous")
			elapsed += dt
		assert_eq(event, Model.GlideEvent.COMPLETE)
		assert_gt(_t.altitude(rel), 2900.0, "stops above terrain, dt=%s" % dt)
		assert_lt(_t.altitude(rel), 3020.0)
		assert_gt(elapsed, 15.0)
		assert_lt(elapsed, 60.0)
		assert_almost_eq(_m.get_exit_velocity().length(), 150.0, 0.01)


func test_glide_abort_by_pulling_up() -> void:
	var rel := Vector3dScript.new(0.0, R + 20000.0, 0.0)
	_m.begin_glide(20000.0)
	var out := _m.step_glide(DT, rel, Vector3dScript.new(1.0, 0.5, 0.0).normalized(), _t)
	assert_eq(out[0], Model.GlideEvent.ABORTED)


func test_low_entry_glide_is_slower() -> void:
	_m.begin_glide(6000.0)
	assert_lt(_m.glide_speed_mps, 600.0)
	_m.begin_glide(1500.0)
	assert_lt(_m.glide_speed_mps, 151.0)


func test_supercruise_boundary_starts_glide_only_when_enabled() -> void:
	var sys := StarSystemModelScript.create_reference_system()
	for enabled in [false, true]:
		var sc := SupercruiseModelScript.new()
		sc.surface_glide_body_id = "moon" if enabled else ""
		var start := sys.get_position("moon").add(Vector3dScript.new(0.0, R + 40000.0, 0.0))
		sc.begin_cruise(sys, start, sys.get_velocity("moon"))
		var event := 0
		var ticks := 0
		while event == 0 and ticks < 900:
			event = sc.step_cruise(DT, sys, Vector3dScript.new(0.0, -1.0, 0.0))
			ticks += 1
		if not enabled:
			assert_eq(event, SupercruiseModelScript.StepEvent.DROP_ARRIVAL)
			assert_false(sc.is_surface_gliding())
			continue
		assert_eq(event, SupercruiseModelScript.StepEvent.SURFACE_GLIDE)
		assert_true(sc.is_surface_gliding() and sc.is_hatch_locked())
		assert_almost_eq(sc.rel_pos_d.length(), R + 30000.0, 1.0)
		assert_lt(sc.speed_mps, 2500.1)
		sc.abort_surface_glide(sys)
		assert_true(sc.is_cruising())
		sc.state = SupercruiseModelScript.State.SURFACE_GLIDE
		sc.end_surface_glide()
		assert_eq(sc.state, SupercruiseModelScript.State.COOLDOWN)


func test_orbit_to_surface_match_is_continuous() -> void:
	var sys := StarSystemModelScript.create_reference_system()
	var f := LocalInstanceFrameScript.new()
	f.anchor_to_parking_orbit(
		sys, "moon", Vector3dScript.new(0.0, 0.0, R + 29000.0), Vector3dScript.new(1.0, 0.0, 0.0)
	)
	assert_eq(f.get_surface_match_fraction(), 0.0)
	var v_orbit := f.get_origin_velocity_d(sys).sub(sys.get_velocity("moon")).length()
	assert_gt(v_orbit, 1900.0)
	var before := f.get_origin_d(sys)
	f.begin_surface_match(sys, Model.SURFACE_MATCH_TIME_S)
	assert_lt(f.get_origin_d(sys).distance_to(before), 1e-3)
	var prev := f.get_anchor_relative_origin(sys)
	var prev_w := 0.0
	for _i in range(int(Model.SURFACE_MATCH_TIME_S / DT) + 2):
		f.step_surface_match(DT)
		var now := f.get_anchor_relative_origin(sys)
		assert_lt(now.distance_to(prev), v_orbit * DT + 1e-3)
		assert_true(f.get_surface_match_fraction() >= prev_w)
		prev = now
		prev_w = f.get_surface_match_fraction()
	assert_eq(prev_w, 1.0)
	assert_lt(f.get_origin_velocity_d(sys).sub(sys.get_velocity("moon")).length(), 1e-6)
	assert_gt(prev.length(), R + 25000.0, "match never digs into terrain")


func test_moon_mass_lock_override() -> void:
	var sys := StarSystemModelScript.create_reference_system()
	var moon := sys.get_body("moon")
	var default_radius := moon.get_mass_lock_radius()
	moon.mass_lock_altitude_m = 5000.0
	assert_lt(moon.get_mass_lock_radius(), default_radius)
	assert_eq(moon.get_mass_lock_radius(), R + 5000.0)
	assert_gt(moon.get_floor_radius(), R)
	moon.has_terrain = true
	assert_eq(moon.get_floor_radius(), 0.0)
	var pos := sys.get_position("moon").add(Vector3dScript.new(0.0, R + 6000.0, 0.0))
	var sc := SupercruiseModelScript.new()
	assert_eq(sc.get_engage_block_reason(sys, pos, Vector3dScript.new(0.0, 1.0, 0.0)), "")
	assert_ne(sc.get_engage_block_reason(sys, pos, Vector3dScript.new(0.0, -1.0, 0.0)), "")


func test_one_au_surface_precision() -> void:
	# A surface point keeps <= 1 mm through SystemFrame magnitudes by staying moon-relative.
	var sys := StarSystemModelScript.create_reference_system()
	var f := LocalInstanceFrameScript.new()
	var site := Vector3dScript.new(0.3, 0.8, -0.5).normalized().mul_scalar(R + 123.456789)
	f.anchor_to_body("moon", site)
	for local in [Vector3(1.234567, -2.5, 900.125), Vector3(-1500.5, 3.25, 7.0)]:
		var rel := f.get_anchor_relative_origin(sys).add(Vector3dScript.from_vector3(local))
		assert_lt((rel.to_local_vector3(site) - local).length(), 1e-3)
