extends "res://tests/test_case.gd"
## Stage 4b: SRV suspension / traction / jump kinematics, deployment states, and turret lockout.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const PlanetTerrainScript := preload("res://src/core/astro/planet_terrain.gd")
const Srv := preload("res://src/core/srv/srv_model.gd")
const Deploy := preload("res://src/core/srv/srv_deployment_model.gd")
const Turret := preload("res://src/core/srv/srv_turret_model.gd")
const VanityCameraModelScript := preload("res://src/core/camera/vanity_camera_model.gd")
const CombatLockoutScript := preload("res://src/core/camera/combat_lockout.gd")

const DT := 1.0 / 60.0
const R := 1.5e6
const GM := 0.3 * 9.81 * R * R

var _m: Srv = null
var _in: Srv.ControlInput = null


func before_each() -> void:
	_m = Srv.new(PlanetTerrainScript.create(R, 0.0), GM)
	_in = Srv.ControlInput.new()
	_m.reset(Vector3dScript.new(0.0, R + _rest(), 0.0), Basis.IDENTITY)


func _rest() -> float:
	_m.position_d = Vector3dScript.new(0.0, R, 0.0)
	return _m.get_rest_height()


func _run(seconds: float) -> void:
	for _i in range(roundi(seconds / DT)):
		_m.step(DT, _in)


func _height() -> float:
	return _m.position_d.length() - R


func test_static_sag_at_point_three_g() -> void:
	assert_almost_eq(_m.get_rest_height(), 0.75, 0.01)
	_run(3.0)
	assert_almost_eq(_height(), _m.get_rest_height(), 0.01)
	assert_eq(_m.wheels_grounded, 4)
	assert_true(_m.asleep, "parked SRV sleeps")
	for c in _m.wheel_compression:
		assert_almost_eq(c, 1800.0 * 2.943 / 4.0 / 11000.0, 0.01)
	assert_almost_eq(_m.apparent_accel_body.length(), 2.943, 1e-3)


func test_drop_settles_without_bouncing_away() -> void:
	_m.reset(Vector3dScript.new(0.0, R + 3.0, 0.0), Basis.IDENTITY)
	var lowest := INF
	for _i in range(360):
		_m.step(DT, _in)
		lowest = minf(lowest, _height())
	assert_gt(lowest, 0.2, "bump stop holds the chassis off the ground")
	assert_almost_eq(_height(), _m.get_rest_height(), 0.02)


func test_traction_limits_acceleration() -> void:
	_run(1.0)
	_in.throttle = 1.0
	_run(3.0)
	var v := _m.get_forward_speed()
	assert_gt(v, 6.0)
	assert_lt(v, 0.95 * 2.943 * 3.0 + 0.1, "cannot exceed mu * g")


func test_top_speed_and_braking() -> void:
	_in.throttle = 1.0
	_run(40.0)
	assert_gt(_m.get_forward_speed(), 25.0)
	assert_lt(_m.get_forward_speed(), 30.5)
	_in.throttle = 0.0
	_in.handbrake = true
	var start := _m.position_d
	_run(14.0)
	assert_lt(_m.get_speed(), 0.1, "stops")
	assert_gt(_m.position_d.distance_to(start), 120.0, "low-g braking distance is long")


func test_reverse_and_steering() -> void:
	_in.throttle = -0.5
	_run(2.0)
	assert_lt(_m.get_forward_speed(), -1.0)
	_m.reset(Vector3dScript.new(0.0, R + 0.75, 0.0), Basis.IDENTITY)
	_in.throttle = 0.6
	_run(2.0)
	_in.steer = 1.0
	_run(2.0)
	assert_lt(_m.basis.z.x, -0.2, "steers right")
	assert_gt(_m.basis.y.y, 0.97, "stays upright")


func test_steering_never_rolls_over_on_flat_ground() -> void:
	_in.throttle = 1.0
	_run(15.0)
	for s in [1.0, -1.0, 1.0, -1.0]:
		_in.steer = s
		_run(1.0)
		assert_gt(_m.basis.y.y, 0.9)


func test_parked_on_slope_holds() -> void:
	var terrain := PlanetTerrainScript.create(R)
	_m.terrain = terrain
	var d := Vector3dScript.new(0.41, 0.62, -0.33).normalized()
	var p := d.mul_scalar(terrain.sample(d.mul_scalar(R)).radius_m)
	var up := d.to_vector3()
	var x := up.cross(Vector3.FORWARD).normalized()
	var pose := _m.compute_rest_pose(p, Basis(x, up, x.cross(up)).orthonormalized())
	_m.reset(p.add(Vector3dScript.from_vector3(pose.origin)), pose.basis)
	_run(3.0)
	var parked := _m.position_d
	_run(20.0)
	assert_lt(_m.position_d.distance_to(parked), 0.05)
	assert_true(_m.asleep)


func test_jump_thrusters() -> void:
	_run(1.0)
	_in.jump = true
	_run(1.5)
	assert_true(_m.jump_active)
	assert_eq(_m.wheels_grounded, 0)
	assert_gt(_height(), 2.5, "net climb at 0.3 g")
	assert_almost_eq(_m.jump_charge_s, 1.5, 0.02)
	_run(3.0)
	assert_eq(_m.jump_charge_s, 0.0)
	assert_false(_m.jump_active, "capacity runs out")
	_in.jump = false
	_run(14.0)
	assert_eq(_m.wheels_grounded, 4, "lands on its wheels")
	assert_gt(_m.basis.y.y, 0.99)
	_run(6.0)
	assert_gt(_m.get_jump_fraction(), 0.9, "recharges on the ground")


func test_free_fall_is_weightless() -> void:
	_m.reset(Vector3dScript.new(0.0, R + 200.0, 0.0), Basis.IDENTITY)
	_run(0.5)
	assert_lt(_m.apparent_accel_body.length(), 1e-4)
	assert_almost_eq(_m.velocity.y, -2.943 * 0.5, 0.02)


func test_air_control_and_auto_level() -> void:
	_m.reset(Vector3dScript.new(0.0, R + 400.0, 0.0), Basis(Vector3.BACK, 0.8))
	_run(4.0)
	assert_gt(_m.basis.y.y, 0.98, "auto-levels")
	_in.roll = 1.0
	_run(0.5)
	assert_gt(absf(_m.basis.x.y), 0.15, "manual roll overrides")


func test_rollover_recovers() -> void:
	_m.reset(Vector3dScript.new(0.0, R + 1.2, 0.0), Basis(Vector3.BACK, PI * 0.98))
	_run(25.0)
	assert_gt(_m.basis.y.y, 0.9, "self-rights")


func test_crater_terrain_drive_stays_on_surface() -> void:
	var terrain := PlanetTerrainScript.create(R)
	_m.terrain = terrain
	var d := Vector3dScript.new(-0.2, 0.85, 0.35).normalized()
	var p := d.mul_scalar(terrain.sample(d.mul_scalar(R)).radius_m)
	var up := d.to_vector3()
	var x := up.cross(Vector3.FORWARD).normalized()
	var pose := _m.compute_rest_pose(p, Basis(x, up, x.cross(up)).orthonormalized())
	_m.reset(p.add(Vector3dScript.from_vector3(pose.origin)), pose.basis)
	var start := _m.position_d
	_in.throttle = 0.7
	for k in range(40):
		_in.steer = sin(k * 0.4) * 0.4
		_run(0.5)
		var alt := terrain.altitude(_m.position_d)
		assert_gt(alt, 0.1, "never sinks through terrain")
		assert_lt(alt, 40.0)
	assert_gt(_m.position_d.distance_to(start), 60.0)


func test_deploy_recover_gates() -> void:
	var d := Deploy.new()
	assert_false(d.request_deploy(false), "must be landed")
	assert_true(d.request_deploy(true))
	assert_true(d.is_lift_moving() and not d.is_driveable())
	assert_false(d.board(0.0), "no boarding while the lift moves")
	var prev := d.get_lift_fraction()
	var done := false
	for _i in range(250):
		done = d.step(DT) or done
		assert_true(d.get_lift_fraction() >= prev)
		prev = d.get_lift_fraction()
	assert_true(done and d.is_driveable())
	assert_eq(d.get_lift_fraction(), 1.0)
	assert_false(d.request_recover(true, 5.0, 0.0, 0.0))
	assert_eq(d.message, "DRIVE UNDER THE SRV BAY")
	assert_false(d.request_recover(true, 1.0, 2.0, 0.0))
	assert_false(d.request_recover(true, 1.0, 0.0, 1.0))
	assert_false(d.request_recover(false, 1.0, 0.0, 0.0))
	assert_true(d.request_recover(true, 1.0, 0.0, 0.1))
	d.step(10.0)
	assert_eq(d.state, Deploy.State.STOWED)


func test_board_and_alight() -> void:
	var d := Deploy.new()
	assert_true(d.board(0.0), "board in the bay")
	assert_false(d.board(0.0))
	assert_true(d.request_deploy(true), "deploy with driver aboard")
	assert_false(d.alight(0.0))
	d.step(10.0)
	assert_false(d.alight(3.0))
	assert_eq(d.message, "STOP BEFORE EXITING")
	assert_true(d.alight(0.2))
	assert_true(d.board(0.0), "re-board outside")


func test_turret_and_vanity_lockout() -> void:
	var lockout := CombatLockoutScript.new()
	var t := Turret.new(lockout)
	lockout.set_pilot_seated(true)
	assert_false(t.try_fire(), "gunner monitor required")
	assert_false(t.is_reticle_visible())
	t.toggle_gunner()
	assert_true(t.is_reticle_visible())
	assert_true(t.try_fire())
	assert_false(t.try_fire(), "cooldown")
	t.step(1.0)
	var cam := VanityCameraModelScript.new(VanityCameraModelScript.create_srv_presets(), lockout)
	assert_eq(cam.presets.size(), 3)
	cam.toggle_vanity_camera()
	assert_false(t.is_reticle_visible(), "external view hides the reticle")
	assert_false(t.try_fire(), "external view blocks firing")
	t.slew(0.5, 5.0)
	assert_almost_eq(t.yaw_rad, 0.5, 1e-9, "traverse still works externally")
	assert_almost_eq(t.pitch_rad, Turret.MAX_PITCH_RAD, 1e-9)
	cam.set_first_person()
	assert_true(t.try_fire())
	assert_eq(t.shots_fired, 2)
	lockout.set_docked_safe_zone(true)
	t.step(1.0)
	assert_false(t.try_fire(), "stowed")
