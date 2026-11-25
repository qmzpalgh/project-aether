extends RefCounted
## Shared driver for end-to-end scene checks. Each stage check runs as one coroutine on the live scene.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")

var host: SceneTree = null
var scene: Node = null
var ship: Node = null
var player: CharacterBody3D = null
var hud: CanvasLayer = null
var grids: Node = null
var shuttle_grid: Node3D = null
var station_grid: Node3D = null
var dt: float = 1.0 / 60.0


func bind(p_host: SceneTree, p_scene: Node) -> void:
	host = p_host
	scene = p_scene
	ship = scene.get_node("ShuttleController")
	player = scene.get_node("Player") as CharacterBody3D
	hud = scene.get_node("DebugHUD") as CanvasLayer
	grids = scene.get_node("GridManager")
	shuttle_grid = grids.call("get_grid_node", "ShuttleGrid") as Node3D
	station_grid = grids.call("get_grid_node", "StationGrid") as Node3D


## Overridden by each stage.
func run() -> void:
	pass


func check(condition: bool, message: String) -> void:
	host.call("_assert_true", condition, message)


## True once anything failed; coroutines return early.
func failed() -> bool:
	return bool(host.call("has_failed"))


func passed(text: String) -> void:
	if not failed():
		print("[PASS] %s" % text)


func wait(ticks: int) -> void:
	for _i in range(ticks):
		await host.physics_frame


func press(action: String) -> void:
	host.call("_press", action)
	await wait(3)


func hold(action: String, ticks: int) -> void:
	Input.action_press(action)
	await wait(ticks)
	Input.action_release(action)
	await wait(1)


## Extra deterministic simulation steps inside the current tick.
func sim(steps: int) -> void:
	for _i in range(steps):
		ship.call("step_simulation", dt)


func sys() -> StarSystemModelScript:
	return ship.get("star_system")


func fm() -> RefCounted:
	return ship.get("flight_model")


func ship_pos() -> Vector3dScript:
	return ship.call("get_ship_system_position_d")


func dir_to(body_id: String) -> Vector3:
	return sys().get_position(body_id).sub(ship_pos()).normalized().to_vector3()


func steer_cmd(dir_sys: Vector3) -> Vector3:
	return host.call("_steer", dir_sys)


func release_stick() -> void:
	ship.call("set_test_flight_input", Vector3.ZERO, Vector3.ZERO)


func fwd_dot(dir_sys: Vector3) -> float:
	return (-(fm().orientation as Basis).z).dot(dir_sys)


## Turns the nose onto a direction provider; returns false on timeout.
func aim(dir_source: Callable, tolerance_deg: float = 2.0, max_ticks: int = 400) -> bool:
	for _t in range(max_ticks):
		for _i in range(4):
			var d: Vector3 = dir_source.call()
			ship.call("set_test_flight_input", Vector3.ZERO, steer_cmd(d))
			ship.call("step_simulation", dt)
		if fwd_dot(dir_source.call()) > cos(deg_to_rad(tolerance_deg)) and (fm().angular_velocity_body as Vector3).length() < 0.06:
			release_stick()
			sim(30)
			return true
		await wait(1)
	release_stick()
	check(false, "aim timed out")
	return false


func grid_id() -> String:
	return String(player.call("get_active_grid_id"))


## Puts the pilot in the seat from anywhere aboard (or from a test teleport).
func take_seat() -> void:
	if String(player.call("get_seat_state_name")) == "SEATED":
		return
	if grid_id() != "ShuttleGrid" or player.global_position.distance_to(shuttle_grid.to_global(Vector3(0.0, -0.6, -6.1))) > 1.0:
		player.call("teleport_for_test_in_grid", "ShuttleGrid", Vector3(0.0, -0.6, -6.1), Vector3.ZERO, true)
		await wait(4)
	check(bool(player.call("enter_pilot_seat")), "enter_pilot_seat() failed")
	for _i in range(90):
		if String(player.call("get_seat_state_name")) == "SEATED":
			break
		await wait(1)
	check(String(player.call("get_seat_state_name")) == "SEATED", "seat entry timed out")


func leave_seat() -> void:
	check(bool(player.call("exit_pilot_seat")), "exit_pilot_seat() failed")
	for _i in range(90):
		if String(player.call("get_seat_state_name")) == "STANDING":
			break
		await wait(1)
	check(String(player.call("get_seat_state_name")) == "STANDING", "seat exit timed out")


## Undocks and flies out past the station mass lock.
func depart_station() -> void:
	ship.get("flight_model").set_flight_assist(true)
	if bool(ship.call("is_docked")):
		check(bool(ship.call("request_undock")), "request_undock() failed")
	sim(60)
	for _t in range(400):
		for _i in range(8):
			var local: Vector3 = ship.call("get_shuttle_pos_in_station")
			# Straight out of the slot along the spin axis until clear of the collar, then away.
			var axis := Vector3(0.0, 0.0, 1.0)
			var thrust := Vector3.ZERO
			var rot := Vector3.ZERO
			if local.z < 120.0:
				var v_body: Vector3 = (fm().orientation as Basis).inverse() * axis
				thrust = v_body * 0.9
			else:
				rot = steer_cmd(axis)
				if fwd_dot(axis) > 0.9:
					thrust = Vector3(0.0, 0.0, -1.0)
			ship.call("set_test_flight_input", thrust, rot)
			ship.call("step_simulation", dt)
		if sys().get_distance_to("station", ship_pos()) > 3600.0:
			release_stick()
			sim(120)
			return
		await wait(1)
	release_stick()
	check(false, "never cleared the station: %s" % str(ship.call("get_shuttle_pos_in_station")))


## Charges the FSD and enters Supercruise.
func engage_cruise() -> void:
	if bool(ship.call("is_supercruising")):
		return
	for _i in range(40):
		if ship.get("supercruise").get_state_name() == "NORMAL SPACE":
			break
		sim(12)
		await wait(1)
	check(bool(ship.call("toggle_supercruise")), "engage refused: %s" % ship.get("supercruise").last_message)
	for _i in range(120):
		if bool(ship.call("is_supercruising")) or failed():
			break
		sim(8)
		await wait(1)
	check(bool(ship.call("is_supercruising")), "FSD never engaged: %s" % ship.get("supercruise").last_message)


## Cruises toward a body until `done`, or until the drive drops out.
func cruise_to(body_id: String, done: Callable, max_ticks: int = 1500) -> bool:
	ship.call("set_nav_target", body_id)
	for _t in range(max_ticks):
		for _i in range(8):
			if bool(done.call()) or not bool(ship.call("is_supercruising")):
				release_stick()
				return true
			ship.call("set_test_flight_input", Vector3.ZERO, steer_cmd(dir_to(body_id)))
			ship.call("step_simulation", dt)
		await wait(1)
	release_stick()
	check(false, "cruise to %s timed out" % body_id)
	return false


## Test placement: puts the ship in Supercruise at a body-relative point (skips transit time only).
func place_in_cruise(body_id: String, dir_sys: Vector3, distance_m: float) -> void:
	var pos := sys().get_position(body_id).add(
		Vector3dScript.from_vector3(dir_sys.normalized()).mul_scalar(distance_m)
	)
	ship.get("supercruise").begin_cruise(sys(), pos, sys().get_velocity(body_id))
	fm().reset_state(Vector3dScript.zero(), fm().orientation)
	ship.call("_anchor_instance_to_cruise")
	sim(2)


## Re-homes the ship into another system through the same swap the hyperspace tunnel uses.
func warp_to(index: int) -> void:
	if bool(ship.call("is_surface_glide")):
		ship.get("supercruise").abort_surface_glide(sys())
	if not bool(ship.call("is_supercruising")):
		ship.get("supercruise").begin_cruise(sys(), ship_pos(), Vector3dScript.zero())
	ship.get("galaxy").clear_route()
	if int(ship.get("galaxy").current_index) != index:
		ship.call("_swap_system", index)
	sim(3)
	await wait(2)


## Drops out at a site or station through the assisted glide.
func drop_at(body_id: String) -> void:
	var body := sys().get_body(body_id)
	place_in_cruise(body_id, Vector3(0.1, 0.15, 1.0), body.drop_assist_range_m * 0.5)
	check(bool(ship.call("toggle_supercruise")), "assisted drop refused: %s" % ship.get("supercruise").last_message)
	for _t in range(120):
		sim(8)
		if not bool(ship.call("is_fsd_moving")):
			break
		await wait(1)
	release_stick()
	sim(10)
	await wait(2)
	check(not bool(ship.call("is_fsd_moving")), "glide to %s never finished" % body_id)
	check(sys().get_distance_to(body_id, ship_pos()) < 1200.0, "must arrive 1 km from %s" % body_id)


## Docks from the station approach point: matches the pad pose, then uses the real capture.
func dock_here() -> void:
	var dc: RefCounted = ship.get("docking_controller")
	var angle := float(ship.get("station_angle_rad"))
	var frame: RefCounted = ship.get("station_frame")
	var origin: Vector3dScript = ship.get("station_origin_d")
	var pose: RefCounted = dc.compute_undock_handoff(
		origin, frame, angle, dc.pad_local_position + Vector3(0.0, 0.4, 0.3), dc.pad_local_basis
	)
	fm().reset_state(pose.position_d, pose.orientation, pose.linear_velocity_sys, pose.angular_velocity_body)
	check(bool(ship.call("request_dock")), "dock refused")
	sim(60)
	await wait(2)
	check(bool(ship.call("is_docked")), "docking capture failed")


## Dead-stops the ship and flies it to a point given in its instance frame.
func fly_ship_to(target: Callable, tolerance_m: float, max_ticks: int = 900) -> bool:
	for _t in range(max_ticks):
		for _i in range(6):
			var err: Vector3 = target.call()
			var v := err.normalized() * minf(err.length() * 0.5, 60.0)
			var body: Vector3 = (fm().orientation as Basis).inverse() * v
			var lin := Vector3(body.x / 35.0, body.y / 35.0, body.z / (120.0 if body.z < 0.0 else 45.0))
			lin /= maxf(1.0, maxf(absf(lin.x), maxf(absf(lin.y), absf(lin.z))))
			ship.call("set_test_flight_input", lin, Vector3.ZERO)
			ship.call("step_simulation", dt)
		if (target.call() as Vector3).length() < tolerance_m:
			release_stick()
			sim(240)
			return true
		await wait(1)
	release_stick()
	check(false, "ship never reached its waypoint")
	return false


## Points the first-person camera at a World3D point.
func look_at_point(point: Vector3, up: Vector3) -> void:
	player.get("camera_pivot").rotation = Vector3.ZERO
	for _i in range(3):
		var cam: Camera3D = player.get("camera_3d")
		var dir := (point - cam.global_position).normalized()
		var ref := up if absf(dir.dot(up)) < 0.98 else up.cross(Vector3(0.3, 0.8, 0.5)).normalized()
		player.global_basis = Basis.looking_at(dir, ref)
		player.force_update_transform()
	await wait(2)


## Floats the EVA player through points expressed in a grid node's local space using real thrusters.
func eva_to(node: Node3D, points: Array, tolerance_m: float = 0.3) -> bool:
	for p: Vector3 in points:
		var reached := false
		for _t in range(1500):
			var target := node.to_global(p)
			var to := target - player.global_position
			if to.length() < tolerance_m and player.velocity.length() < 0.5:
				reached = true
				break
			var up := node.global_basis.y
			var dir := to.normalized()
			player.get("camera_pivot").rotation = Vector3.ZERO
			if absf(dir.dot(up)) > 0.95:
				up = node.global_basis.z
			player.global_basis = Basis.looking_at(dir, up)
			# Thrust while the suit's damping would not already coast that far.
			if to.length() > player.velocity.dot(dir) / 1.2 + 0.05:
				Input.action_press("move_forward")
			else:
				Input.action_release("move_forward")
			await wait(1)
			if failed():
				break
		Input.action_release("move_forward")
		if failed():
			return false
		if not reached:
			check(false, "EVA stalled short of %s at %s in %s" % [str(p), str(node.to_local(player.global_position)), node.name])
			return false
	return true


func engage_cruise_away() -> void:
	var anchor: String = ship.get("instance_frame").anchor_body_id
	await aim(func() -> Vector3: return -dir_to(anchor), 10.0)
	for _t in range(300):
		if sys().get_distance_to(anchor, ship_pos()) > 1200.0:
			break
		ship.call("set_test_flight_input", Vector3(0.0, 0.0, -1.0), Vector3.ZERO)
		sim(8)
		await wait(1)
	release_stick()
	sim(60)
	if not failed():
		await engage_cruise()


## Stands at a concourse terminal and uses it with a real look-at ray and [F].
func _use_service(id: String) -> void:
	var console: Node3D = scene.get("service_consoles")[id]
	var stand: Vector3 = station_grid.to_local(console.global_position) + Vector3(0.0, -0.3, -1.5)
	player.call("teleport_for_test_in_grid", "StationGrid", stand, Vector3.ZERO, true)
	await wait(20)
	check(absf((player.call("get_gravity_g") as Vector3).length() - 1.0) < 0.02, "concourse must be ~1.0 g")
	var cam: Camera3D = player.get("camera_3d")
	player.global_basis = Basis(Vector3.UP, PI)
	var d := console.global_position - cam.global_position
	player.get("camera_pivot").rotation.x = atan2(d.y, Vector2(d.x, d.z).length())
	await wait(2)
	check(String(hud.call("get_prompt_text")).contains("[F]"), "terminal %s must show a prompt" % id)
	await press("interact")


func _confirm_row(text: String) -> String:
	var ui := scene.get_node("StationServices")
	var row := int(ui.call("find_row", text))
	check(row >= 0, "terminal has no row '%s'" % text)
	if row < 0:
		return ""
	for _i in range(60):
		if int(ui.get("selected")) == row:
			break
		await press("flight_pitch_down")
	check(int(ui.get("selected")) == row, "could not select '%s'" % text)
	await press("services_confirm")
	return String(ui.call("get_text"))
