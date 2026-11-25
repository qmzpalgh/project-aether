extends "res://tests/scene_checks/scene_check.gd"
## Stage 5 end-to-end: map -> multi-hop route -> hyperspace -> fresh SystemFrame -> fuel scoop -> next hop.

const SystemBuilderScript := preload("res://src/core/galaxy/system_builder.gd")


func run() -> void:
	await take_seat()
	if failed():
		return
	await depart_station()
	if failed():
		return
	await _check_map_and_route()
	if failed():
		return
	await _check_jump(true)
	if failed():
		return
	await _check_scoop()
	if failed():
		return
	await _check_jump(false)
	if failed():
		return
	await _check_compact_object()
	if failed():
		return
	await _check_foreign_moon()


func _galaxy() -> RefCounted:
	return ship.get("galaxy")


func _check_map_and_route() -> void:
	var map := scene.get_node("GalaxyMap")
	var galaxy := _galaxy()
	check(not bool(ship.call("toggle_hyperspace_jump")), "jump without a route must be refused")
	check(String(ship.call("get_jump_text")).contains("NO ROUTE PLOTTED"), "HUD must explain the refusal")
	await press("toggle_galaxy_map")
	check(bool(map.call("is_open")), "[U] must open the galaxy map")
	check(int(map.call("get_star_count")) == 50, "map must show 50 stars")
	check(String(map.call("get_info_text")).contains("Aether Prime"), "map must show the current system")

	# Farthest star whose first hop is scoopable: a genuine multi-hop route.
	var target := -1
	var best := 0.0
	for r in galaxy.cluster:
		if r.index == 0 or not bool(ship.call("plot_route", r.index)):
			continue
		var first: RefCounted = galaxy.cluster[galaxy.route[1]]
		if galaxy.route.size() >= 4 and first.is_scoopable() and galaxy.get_distance_ly(r.index) > best:
			best = galaxy.get_distance_ly(r.index)
			target = r.index
	check(target > 0, "cluster needs a multi-hop destination")
	galaxy.clear_route()
	map.call("select", target)
	await press("galaxy_map_plot")
	check(galaxy.route.size() >= 4, "[Enter] must plot a multi-hop route, got %s" % str(galaxy.route))
	check(String(map.call("get_info_text")).contains("ROUTE"), "map must list the route")
	var before := ship_pos()
	await press("toggle_galaxy_map")
	check(not bool(map.call("is_open")), "[U] must close the map")
	check(ship_pos().distance_to(before) < 1.0e6, "the simulation must run on while the map is open")
	passed("Phase G1: Plotted a %d-jump route across the 50-star map" % (galaxy.route.size() - 1))


func _check_jump(from_normal_space: bool) -> void:
	var galaxy := _galaxy()
	var fuel: RefCounted = ship.get("fuel")
	var hop: RefCounted = galaxy.get_next_hop()
	check(hop != null, "route must have a next hop")
	if failed():
		return
	check(bool(ship.call("is_supercruising")) == not from_normal_space, "unexpected drive state")
	if not from_normal_space:
		# Climb out of the corona first so the spool does not overheat the ship.
		ship.call("set_cruise_throttle", 1.0)
		for _t in range(200):
			for _i in range(8):
				ship.call("set_test_flight_input", Vector3.ZERO, steer_cmd(-dir_to("star")))
				ship.call("step_simulation", dt)
			if float(ship.get("corona").depth) <= 0.0 and float(ship.call("get_ship_heat_percent")) < 70.0:
				break
			await wait(1)
		release_stick()
		ship.call("set_cruise_throttle", 0.0)
	var old_system := sys()
	var cost := float(fuel.get_jump_fuel(galaxy.get_distance_ly(hop.index)))
	var fuel_before := float(fuel.fuel_t)
	await press("hyperspace_jump")
	check(ship.get("jump").get_state_name() == "SPOOLING", "[H] must spool: %s" % ship.call("get_jump_text"))
	var dir: Vector3 = galaxy.get_direction(hop.index).to_vector3()
	if not await aim(func() -> Vector3: return dir, 4.0):
		return
	var tunnel_seen := false
	var tunnel_grid_ok := true
	var world_pos := player.global_position
	for _t in range(400):
		sim(3)
		if bool(ship.call("is_in_hyperspace")):
			if not tunnel_seen:
				tunnel_seen = true
				fuel_before -= cost
				check(absf(float(fuel.fuel_t) - fuel_before) < 0.02, "jump must burn the quoted %.3f t" % cost)
			tunnel_grid_ok = tunnel_grid_ok and shuttle_grid.global_transform == Transform3D.IDENTITY
			check((player.call("get_gravity_g") as Vector3).length() < 1e-6, "hyperspace interior must be 0.0g")
			check(grid_id() == "ShuttleGrid", "Grid ID must stay ShuttleGrid")
			check(player.global_position.distance_to(world_pos) < 0.05, "no teleport: the pilot must not move in World3D")
			check(scene.is_inside_tree(), "scene must persist")
		await wait(1)
		if tunnel_seen and not bool(ship.call("is_in_hyperspace")):
			break
		if failed():
			return
	check(tunnel_seen, "never entered hyperspace: %s" % ship.call("get_jump_text"))
	check(tunnel_grid_ok, "ShuttleGrid must stay pinned in hyperspace")
	if failed():
		return
	check(sys() != old_system, "a fresh SystemFrame must be live")
	check(int(galaxy.current_index) == int(hop.index), "must be in the target system")
	check(bool(ship.call("is_supercruising")), "must arrive in Supercruise")
	var star := sys().get_body("star")
	check(star.display_name == String(hop.display_name), "star must match the map")
	var arrival := SystemBuilderScript.get_arrival_radius_m(star)
	var dist := sys().get_distance_to("star", ship_pos())
	check(absf(dist - arrival) < 0.02 * arrival, "must arrive at the exclusion margin: %.0f vs %.0f" % [dist, arrival])
	check(fwd_dot(dir_to("star")) > 0.99, "must arrive facing the star")
	var view := scene.get_node("CelestialView")
	check((view as Node3D).visible, "sky must be visible after arrival")
	check(not scene.get_node("HyperspaceView").call("is_tunnel_visible"), "tunnel must end")
	for id in sys().body_order:
		check(view.call("get_proxy", id) != null, "missing proxy %s" % id)
	if not sys().has_body("station"):
		check(bool(ship.call("is_station_parked")), "StationGrid must park in a system without a station")
	check(String(hud.call("get_grid_text")).begins_with("Grid ID:"), "HUD grid row")
	check(String(hud.call("get_gravity_text")).contains("g"), "HUD gravity row")
	check(String(hud.call("get_velocity_text")).contains("m/s"), "HUD velocity row")
	check(String(hud.call("get_heat_text")).contains("%"), "HUD heat row")
	check(String(hud.call("get_extra_text")).contains(star.display_name), "HUD system row: %s" % hud.call("get_extra_text"))
	passed("Phase G2: Hyperspace jump to %s (%s), %.2f t burned, %d bodies on rails" % [
		star.display_name, hop.spectral_class, cost, sys().body_order.size()
	])


func _check_scoop() -> void:
	var fuel: RefCounted = ship.get("fuel")
	var corona: RefCounted = ship.get("corona")
	var star := sys().get_body("star")
	var band := SystemBuilderScript.get_corona_band_m(star)
	check(_galaxy().get_current().is_scoopable(), "first hop must be scoopable")
	ship.call("set_cruise_throttle", 1.0)
	# Dive to 45% depth, then hold with the nose tangent to the star.
	var deep := func() -> bool: return float(ship.call("get_star_altitude_m")) < 0.55 * band
	if not await cruise_to("star", deep):
		return
	check(bool(ship.call("is_supercruising")), "must stay in Supercruise through the corona")
	ship.call("set_cruise_throttle", 0.0)
	var fuel_before := float(fuel.fuel_t)
	var heat_before := float(ship.call("get_ship_heat_percent"))
	check(not bool(fuel.is_full()), "tank must have room")
	for _t in range(60):
		for _i in range(8):
			var up := -dir_to("star")
			var side := up.cross(Vector3.UP)
			ship.call("set_test_flight_input", Vector3.ZERO, steer_cmd(side.normalized()))
			ship.call("step_simulation", dt)
		await wait(1)
		if float(fuel.fuel_t) - fuel_before > 0.5:
			break
	release_stick()
	check(bool(ship.call("is_supercruising")), "scooping must not drop the ship")
	check(float(corona.depth) > 0.0, "must be inside the corona")
	check(float(fuel.fuel_t) > fuel_before + 0.2, "fuel must rise: %.3f -> %.3f" % [fuel_before, fuel.fuel_t])
	check(float(ship.call("get_ship_heat_percent")) > heat_before + 1.0, "heat must rise: %.1f -> %.1f" % [heat_before, ship.call("get_ship_heat_percent")])
	check(String(hud.call("get_extra_text")).contains("SCOOPING"), "HUD must show scooping")
	passed("Phase G3: Scooped %.2f t in the corona; heat %.1f%% -> %.1f%%" % [
		float(fuel.fuel_t) - fuel_before, heat_before, float(ship.call("get_ship_heat_percent"))
	])


## Flies to a non-scoopable remnant and confirms the scoop refuses to work there.
func _check_compact_object() -> void:
	var galaxy := _galaxy()
	var fuel: RefCounted = ship.get("fuel")
	fuel.fuel_t = fuel.capacity_t
	var target := -1
	for r in galaxy.cluster:
		if not r.is_scoopable() and r.index != galaxy.current_index and bool(ship.call("plot_route", r.index)):
			if target < 0 or galaxy.get_distance_ly(r.index) < galaxy.get_distance_ly(target):
				target = r.index
	check(target > 0, "cluster must hold remnants")
	ship.call("plot_route", target)
	while not failed() and galaxy.route.size() >= 2:
		fuel.fuel_t = fuel.capacity_t
		await _check_jump(false)
	if failed():
		return
	check(not galaxy.get_current().is_scoopable(), "must be at the remnant")
	fuel.fuel_t = 5.0
	ship.call("set_cruise_throttle", 1.0)
	var star := sys().get_body("star")
	var band := SystemBuilderScript.get_corona_band_m(star)
	if not await cruise_to("star", func() -> bool: return float(ship.call("get_star_altitude_m")) < 0.7 * band):
		return
	ship.call("set_cruise_throttle", 0.0)
	sim(30)
	check(float(fuel.fuel_t) <= 5.0 and not bool(ship.get("corona").scooping), "remnants must not refuel the ship")
	passed("Phase G4: Multi-hop to %s; scoop correctly refused" % galaxy.get_current().get_class_label())


## A generated system's landable moon must stream its own terrain and accept a surface glide.
func _check_foreign_moon() -> void:
	var galaxy := _galaxy()
	if not sys().has_body("moon"):
		var target := -1
		for r in galaxy.cluster:
			if r.index != 0 and r.get_moon() != null and (
				target < 0 or galaxy.get_distance_ly(r.index) < galaxy.get_distance_ly(target)
			):
				target = r.index
		ship.call("plot_route", target)
		while not failed() and galaxy.route.size() >= 2:
			ship.get("fuel").fuel_t = 16.0
			await _check_jump(false)
		if failed():
			return
	var moon := sys().get_body("moon")
	check(moon != null, "system needs a moon")
	check(is_equal_approx(float(ship.get("terrain").radius_m), moon.radius_m), "terrain must match the new moon")
	place_in_cruise("moon", Vector3(0.3, 0.2, 1.0).normalized(), moon.radius_m + 80000.0)
	ship.call("set_cruise_throttle", 1.0)
	if not await aim(func() -> Vector3: return dir_to("moon"), 4.0):
		return
	if not await cruise_to("moon", func() -> bool: return bool(ship.call("is_surface_glide"))):
		return
	check(bool(ship.call("is_surface_glide")), "must glide onto %s: %s" % [moon.display_name, ship.call("get_supercruise_text")])
	var pending := func() -> bool: return bool(scene.get_node("PlanetTerrainView").call("is_ready_to_show"))
	for _t in range(200):
		sim(1)
		if bool(pending.call()):
			break
		await wait(1)
	check(bool(pending.call()), "new moon terrain must stream in")
	check(String(hud.call("get_surface_text")).contains("GLIDE"), "HUD surface row: %s" % hud.call("get_surface_text"))
	passed("Phase G5: Gliding over %s (%.2f g) with its own terrain" % [
		moon.display_name, moon.get_surface_gravity_mps2() / 9.81
	])
