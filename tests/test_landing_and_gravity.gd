extends "res://tests/test_case.gd"
## Stage 4b: landing gear, touchdown gates, and 0.3 g handoffs onto ShuttleGrid and the player.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const PlanetTerrainScript := preload("res://src/core/astro/planet_terrain.gd")
const LandingModelScript := preload("res://src/core/flight/landing_model.gd")
const FlightModel := preload("res://src/core/flight/shuttle_flight_model.gd")
const Surface := preload("res://src/core/flight/surface_transition_model.gd")
const Frame := preload("res://src/core/physics/physics_grid_frame.gd")
const Handoff := preload("res://src/core/physics/grid_handoff.gd")
const Locomotion := preload("res://src/core/physics/player_locomotion_model.gd")
const DebugHudSnapshotScript := preload("res://src/core/telemetry/debug_hud_snapshot.gd")

const DT := 1.0 / 60.0
const R := 1.5e6
const GM := 0.3 * 9.81 * R * R

var _flat: PlanetTerrainScript = null
var _l: LandingModelScript = null


func before_each() -> void:
	_flat = PlanetTerrainScript.create(R, 0.0)
	_l = LandingModelScript.new()


func _pos(height: float) -> Vector3dScript:
	return Vector3dScript.new(0.0, R + height, 0.0)


func _gear_down() -> void:
	_l.toggle_gear()
	for _i in range(130):
		_l.step_gear(DT)


func _reason(height: float, basis: Basis, vel: Vector3) -> String:
	var c := _l.evaluate_contact(_pos(height), basis, _flat)
	return _l.get_touchdown_block_reason(c, _pos(height), basis, vel, _flat)


func test_gear_travel() -> void:
	assert_eq(_l.get_gear_name(), "UP")
	assert_true(_l.toggle_gear())
	_l.step_gear(1.0)
	assert_eq(_l.get_gear_name(), "DEPLOYING")
	assert_false(_l.is_gear_down())
	assert_almost_eq(_l.gear_extension, 0.5, 1e-6)
	_l.step_gear(1.1)
	assert_true(_l.is_gear_down())
	_l.toggle_gear()
	_l.step_gear(3.0)
	assert_eq(_l.gear_state, LandingModelScript.GearState.RETRACTED)


func test_touchdown_gates() -> void:
	assert_eq(_reason(3.9, Basis.IDENTITY, Vector3.ZERO), "GEAR NOT DOWN")
	_gear_down()
	assert_false(_l.evaluate_contact(_pos(6.6), Basis.IDENTITY, _flat).touching)
	assert_eq(_l.evaluate_contact(_pos(6.45), Basis.IDENTITY, _flat).pads_touching, 4)
	assert_eq(_reason(6.45, Basis.IDENTITY, Vector3(0.0, -3.0, 0.0)), "")
	assert_eq(_reason(6.45, Basis.IDENTITY, Vector3(0.0, -5.0, 0.0)), "SINK RATE")
	assert_eq(_reason(6.45, Basis.IDENTITY, Vector3(4.0, -1.0, 0.0)), "DRIFT")
	assert_eq(_reason(6.45, Basis(Vector3.RIGHT, deg_to_rad(20.0)), Vector3.ZERO), "TILT")
	assert_eq(_reason(6.45, Basis(Vector3.RIGHT, deg_to_rad(8.0)), Vector3.ZERO), "")
	assert_eq(_reason(3.0, Basis.IDENTITY, Vector3.ZERO), "HULL CONTACT")


func test_settle_is_continuous_and_rests_on_pads() -> void:
	_gear_down()
	var basis := Basis(Vector3.RIGHT, deg_to_rad(6.0)) * Basis(Vector3.UP, 0.7)
	_l.begin_settle(_pos(6.2), basis, _flat)
	assert_false(_l.toggle_gear(), "gear locked on the surface")
	var prev := _pos(6.2)
	var pose: LandingModelScript.Pose = null
	for _i in range(70):
		pose = _l.step_settle(DT)
		assert_lt(pose.position_d.distance_to(prev), 0.05)
		prev = pose.position_d
	assert_true(_l.is_landed())
	assert_lt(pose.basis.y.distance_to(Vector3.UP), 1e-4)
	for pad in LandingModelScript.PADS:
		var p := pose.position_d.add(Vector3dScript.from_vector3(pose.basis * pad))
		assert_lt(absf(_flat.altitude(p)), 0.01)
	var fwd := -basis.z
	assert_lt((-pose.basis.z).angle_to(Vector3(fwd.x, 0.0, fwd.z)), deg_to_rad(1.0), "heading kept")


func test_settle_on_rough_terrain() -> void:
	var rough := PlanetTerrainScript.create(R)
	_gear_down()
	var up := Vector3dScript.new(0.31, 0.72, 0.4).normalized()
	var u := up.to_vector3()
	var basis := Basis(u.cross(Vector3.RIGHT).cross(u).normalized(), u, Vector3.ZERO)
	basis.z = basis.x.cross(basis.y)
	basis = basis.orthonormalized()
	var pos := up.mul_scalar(rough.sample(up.mul_scalar(R)).radius_m + 7.0)
	var pose := _l.compute_rest_pose(pos, basis, rough)
	var total := 0.0
	for pad in LandingModelScript.PADS:
		total += rough.altitude(pose.position_d.add(Vector3dScript.from_vector3(pose.basis * pad)))
	assert_lt(absf(total / 4.0), 0.3, "pads average onto the surface")


func test_lift_off_requires_pilot_and_still_lift() -> void:
	_gear_down()
	_l.begin_settle(_pos(6.5), Basis.IDENTITY, _flat)
	_l.step_settle(2.0)
	assert_false(_l.try_lift_off(1.0, false, false), "no pilot")
	assert_false(_l.try_lift_off(0.1, true, false), "no command")
	assert_false(_l.try_lift_off(1.0, true, true), "SRV lift moving")
	assert_true(_l.try_lift_off(1.0, true, false))
	assert_false(_l.can_touch_down(), "contact grace")
	_l.step_gear(2.0)
	assert_true(_l.can_touch_down())


func test_impact_damage() -> void:
	assert_eq(LandingModelScript.compute_impact_damage(5.0), 0.0)
	assert_almost_eq(LandingModelScript.compute_impact_damage(16.0), 0.3, 1e-9)


func test_flight_assist_hovers_and_fa_off_falls() -> void:
	var g := Vector3(0.0, -2.943, 0.0)
	var fm := FlightModel.new()
	fm.external_accel_sys = g
	for _i in range(300):
		fm.step(null, DT)
	assert_lt(fm.linear_velocity_sys.length(), 1e-3, "FA ON hovers")
	assert_almost_eq(fm.get_apparent_gravity_g_body().y, -0.3, 1e-4, "0.3 g on ShuttleGrid in hover")
	# Any attitude: gravity is cancelled by whichever thrusters face down.
	fm.orientation = Basis(Vector3.RIGHT, PI * 0.5)
	for _i in range(120):
		fm.step(null, DT)
	assert_lt(fm.linear_velocity_sys.length(), 1e-2)
	assert_almost_eq(fm.get_apparent_gravity_g_body().length(), 0.3, 1e-3)
	fm.set_flight_assist(false)
	for _i in range(60):
		fm.step(null, DT)
	assert_almost_eq(fm.linear_velocity_sys.y, -2.943, 0.02, "FA OFF free-falls")
	assert_lt(fm.get_apparent_gravity_g_body().length(), 1e-6, "weightless in free fall")


func test_step_attitude_ignores_gravity() -> void:
	var fm := FlightModel.new()
	fm.external_accel_sys = Vector3(0.0, -2.943, 0.0)
	fm.step_attitude(Vector3.UP, DT)
	assert_eq(fm.last_linear_accel_body, Vector3.ZERO)
	assert_eq(fm.external_accel_sys, Vector3(0.0, -2.943, 0.0))


func _planet_frame(system: Frame) -> Frame:
	var f := Frame.new("PlanetGrid", system)
	f.priority = 5
	f.bounds_extents = Vector3.ONE * 60000.0
	f.planet_gm = GM
	f.planet_center_local = Vector3(0.0, -R, 0.0)
	return f


func test_planet_grid_gravity_on_player() -> void:
	var planet := _planet_frame(Frame.new("SystemFrame"))
	var g := planet.compute_gravity_in_g(Vector3(0.0, 1.0, 0.0))
	assert_almost_eq(g.y, -0.3, 1e-4)
	assert_lt(planet.compute_local_up(Vector3(5.0, 1.0, 5.0)).distance_to(Vector3.UP), 1e-4)
	assert_almost_eq(planet.compute_gravity_acceleration(Vector3.ZERO).length(), 2.943, 1e-3)
	# Up follows the curvature across the site.
	var far_up := planet.compute_local_up(Vector3(15000.0, 0.0, 0.0))
	assert_almost_eq(rad_to_deg(far_up.angle_to(Vector3.UP)), rad_to_deg(0.01), 0.01)
	var loco := Locomotion.new()
	loco.mode = Locomotion.LocomotionMode.EVA_FLOAT
	assert_eq(loco.update_mode(g.length(), false), Locomotion.LocomotionMode.WALK)
	var v := loco.compute_walk_velocity_step(
		Vector3.ZERO, Vector3.ZERO, Vector3.UP, g * 9.81, Vector3.ZERO, true, true, false, DT
	)
	var apex := v.y * v.y / (2.0 * 2.943)
	assert_gt(apex, 3.0, "0.3 g jump clears 3 m")


func test_non_planet_frames_are_unchanged() -> void:
	var f := Frame.new("StationGrid")
	assert_eq(f.compute_gravity_in_g(Vector3.ONE), Vector3.ZERO)
	assert_eq(
		f.compute_local_up(Vector3.ONE, Vector3.UP),
		f.rotating_frame.compute_local_up(Vector3.ONE, Vector3.UP)
	)


func test_shuttle_to_planet_handoff_preserves_momentum() -> void:
	var system := Frame.new("SystemFrame")
	var planet := _planet_frame(system)
	planet.local_transform_in_parent = Transform3D(Basis(Vector3.FORWARD, 0.4), Vector3(0.0, -6.5, 0.0))
	var shuttle := Frame.new("ShuttleGrid", planet)
	shuttle.priority = 20
	shuttle.bounds_center = Vector3(0.0, 0.0, 0.2)
	shuttle.bounds_extents = Vector3(3.7, 1.7, 10.5)
	shuttle.is_locked_to_parent = true
	shuttle.local_transform_in_parent = planet.local_transform_in_parent.affine_inverse()
	var inside := Vector3(0.0, -0.6, 10.0)
	var vel := Vector3(0.0, 0.0, 3.0)
	assert_eq(Handoff.resolve_active_grid(shuttle, inside, [system, planet, shuttle]), shuttle)
	var outside := Vector3(0.0, -1.0, 11.5)
	assert_eq(Handoff.resolve_active_grid(shuttle, outside, [system, planet, shuttle]), planet)
	var st := Handoff.transform_state(shuttle, planet, outside, vel, Basis.IDENTITY)
	assert_almost_eq(st.velocity.length(), 3.0, 1e-5)
	var back := Handoff.transform_state(planet, shuttle, st.position, st.velocity, st.basis)
	assert_lt(back.position.distance_to(outside), 1e-4)
	assert_lt(back.velocity.distance_to(vel), 1e-4)
	assert_eq(Handoff.resolve_active_grid(planet, Handoff.transform_state(shuttle, planet, inside, vel, Basis.IDENTITY).position, [system, planet, shuttle]), shuttle)


func test_interior_gravity_matches_across_landed_hatch() -> void:
	var s := Surface.new()
	s.phase = Surface.Phase.LANDED
	var g := Surface.gravity_accel(_pos(0.0), GM)
	var orient := Basis(Vector3.RIGHT, 0.1)
	var felt := orient * s.compute_interior_accel(orient.inverse() * g, Vector3.ZERO)
	assert_lt(felt.distance_to(g), 1e-5, "ShuttleGrid and PlanetGrid agree at the threshold")


func test_hud_rows_are_optional() -> void:
	var snap := DebugHudSnapshotScript.new()
	assert_false(snap.format_full_overlay().contains("Surface:"))
	snap.surface_text = "Surface: LANDED"
	snap.srv_text = "SRV: STOWED"
	assert_true(snap.format_full_overlay().ends_with("Surface: LANDED\nSRV: STOWED"))
