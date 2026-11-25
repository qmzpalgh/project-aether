extends "res://tests/scene_checks/scene_check.gd"
## Stage 6 end-to-end: one complete loop of mining, trading / outfitting, piracy + boarding, and exploration.

const AsteroidModelScript := preload("res://src/core/careers/asteroid_model.gd")
const ShipCombatModelScript := preload("res://src/core/careers/ship_combat_model.gd")
const PirateBuilderScript := preload("res://src/physics/pirate_builder.gd")

const BELT := "site_belt"
const SIGNAL := "site_signal"

var _pirate: Node3D = null


func run() -> void:
	_pirate = scene.get_node("PirateShip") as Node3D
	await take_seat()
	if bool(ship.call("is_docked")):
		await depart_station()
	if failed():
		return
	await warp_to(0)
	for step in [
		_check_mining, _check_market_and_outfitting, _check_smuggling, _check_combat,
		_check_boarding, _check_survey, _check_exobiology, _check_final_sale,
	]:
		await step.call()
		if failed():
			release_stick()
			return


func _ledger() -> RefCounted:
	return ship.get("ledger")


func _rocks() -> Array:
	return ship.get("field").asteroids


func _aim_at_rock(rock: RefCounted) -> void:
	await aim(func() -> Vector3:
		return rock.position_d.sub(ship.get("space").ship_rel_d).normalized().to_vector3(), 1.0)
	check(ship.call("get_aimed_asteroid") == rock, "boresight must be on rock %d" % rock.index)


func _set_group(group_name: String) -> void:
	for _i in range(4):
		if String(ship.call("get_fire_group_name")) == group_name:
			return
		await press("fire_group_next")
	check(String(ship.call("get_fire_group_name")) == group_name, "fire group %s" % group_name)


func _run_until(done: Callable, max_sim_steps: int, message: String) -> void:
	var steps := 0
	while steps < max_sim_steps and not failed():
		if bool(done.call()):
			return
		sim(30)
		steps += 30
		await wait(1)
	check(bool(done.call()), message)


# --- 6B: mining ----------------------------------------------------------------------------------


func _check_mining() -> void:
	await drop_at(BELT)
	if failed():
		return
	check(String(ship.call("get_site_id")) == BELT, "must be at the belt site")
	check(bool(ship.get("field").active), "asteroids must be live")
	var cargo: RefCounted = ship.get("cargo")
	var refinery: RefCounted = ship.get("refinery")
	var rock: RefCounted = _rocks()[0]
	await _aim_at_rock(rock)
	if failed():
		return
	check(not bool(ship.call("launch_limpet", 2)), "hatch breaker needs a ship target")
	await press("limpet_prospector")
	check(ship.get("limpets").size() == 1, "[5] must launch a prospector")
	await _run_until(func() -> bool: return rock.prospected, 900, "prospector must analyse the rock")
	check(String(hud.call("get_extra_text")).contains("%"), "HUD must show the composition")

	await _set_group("MINING")
	var surface := int(rock.surface_left)
	Input.action_press("fire_primary")
	await _run_until(func() -> bool: return rock.surface_left <= surface - 2, 1200, "laser must break fragments loose")
	Input.action_release("fire_primary")
	await wait(2)
	check(ship.get("fragments").size() >= 2, "fragments must float free")
	var heat := float(ship.call("get_ship_heat_percent"))
	check(heat > 0.0, "mining must run the heat loop")

	await press("limpet_collector")
	await press("limpet_collector")
	check(ship.get("limpets").size() == 2, "[6] must launch collectors")
	await press("limpet_collector")
	check(ship.get("limpets").size() == 2, "the controller limits active limpets")
	await _run_until(func() -> bool: return ship.get("fragments").is_empty(), 3600, "collectors must bring every fragment in")

	var drill_rock: RefCounted = _rocks()[1]
	await _aim_at_rock(drill_rock)
	await _set_group("DISPLACEMENT")
	await press("fire_primary")
	check(drill_rock.is_drilling(), "displacement drill must launch")
	for _t in range(400):
		sim(1)
		if drill_rock.is_drill_in_window() and drill_rock.drill_depth_m > float(drill_rock.deposits[drill_rock.drill_deposit]["depth"]) - 2.0:
			break
	var before: int = ship.get("fragments").size()
	await press("detonate_charge")
	check(ship.get("fragments").size() - before == AsteroidModelScript.DRILL_GOOD_YIELD, "in-window detonation must yield %d" % AsteroidModelScript.DRILL_GOOD_YIELD)

	var core: RefCounted = _rocks()[2]
	await _aim_at_rock(core)
	await _set_group("SEISMIC")
	var plan := _plan_charges(core)
	check(not plan.is_empty(), "core must be crackable")
	for level in plan:
		for _i in range(3):
			if int(ship.get("charge_level")) == level:
				break
			await press("cycle_subsystem")
		await press("fire_primary")
	check(core.charges.size() == plan.size(), "every charge must seat")
	await press("detonate_charge")
	check(core.cracked, "seismic charges must crack the core")

	await _run_until(func() -> bool: return cargo.get_total() >= cargo.capacity, 9000, "refinery must fill the hold: %s hopper %d" % [cargo.format_summary(), refinery.hopper.size()])
	var minerals := 0
	for row in cargo.get_manifest():
		check(not row[2], "mined goods are legal")
		minerals += int(row[1])
	check(minerals == 8, "eight tonnes refined")
	check(float(ship.get("fuel").cargo_mass_t) == 8.0, "cargo must add mass")
	var rack := shuttle_grid.get_node("ShuttleHull/Room_CargoHold/CargoRack")
	check((rack.get_node("Canister_07") as Node3D).visible and not (rack.get_node("Canister_08") as Node3D).visible, "canisters must appear in the Cargo Hold")
	passed("Phase C1: Mined laser + displacement + core tiers, collected by limpets, refined %s" % cargo.format_summary())


func _plan_charges(core: RefCounted) -> Array:
	var n: int = core.fissures.size()
	for count in range(1, n + 1):
		for code in range(int(pow(3, count))):
			var total := 0.0
			var levels: Array = []
			var c := code
			for k in range(count):
				levels.append(c % 3)
				total += float(AsteroidModelScript.CHARGE_STRENGTHS[c % 3]) * core.fissures[k]
				c /= 3
			if total >= 0.92 and total <= 1.08:
				return levels
	return []


# --- 6A: trading / outfitting --------------------------------------------------------------------


func _leave_site_and_dock() -> void:
	if not bool(ship.call("is_supercruising")):
		await engage_cruise_away()
	if failed():
		return
	await drop_at("station")
	if failed():
		return
	await dock_here()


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


func _check_market_and_outfitting() -> void:
	await _leave_site_and_dock()
	if failed():
		return
	await leave_seat()
	var ledger := _ledger()
	var cargo: RefCounted = ship.get("cargo")
	var ui := scene.get_node("StationServices")
	await _use_service("market")
	check(bool(ui.call("is_open")) and String(ui.get("service")) == "market", "market must open")
	var start := int(ledger.credits)
	for _i in range(8):
		await _confirm_row("SELL")
		if failed():
			return
	check(cargo.get_total() == 0, "all ore must sell")
	check(int(ledger.credits) > start, "selling must pay: %d -> %d" % [start, ledger.credits])
	check(not (shuttle_grid.get_node("ShuttleHull/Room_CargoHold/CargoRack/Canister_00") as Node3D).visible, "canisters must leave the hold")
	var mid := int(ledger.credits)
	await _confirm_row("BUY Foodstuffs")
	check(cargo.get_units("foodstuffs") == 1 and int(ledger.credits) < mid, "buying must work")
	await _confirm_row("SELL Foodstuffs")
	check(cargo.get_units("foodstuffs") == 0, "round trip sale")
	await press("interact")
	check(not bool(ui.call("is_open")), "[F] must close the terminal")

	await _use_service("outfitting")
	check(String(ui.get("service")) == "outfitting", "outfitting must open")
	var rack_box := shuttle_grid.get_node("ShuttleHull/Room_EngineeringBay/OutfitModules/Outfit_cargo") as Node3D
	var rack_label := shuttle_grid.get_node("ShuttleHull/Room_EngineeringBay/OutfitModules/OutfitLabel_cargo") as Label3D
	var scale_before := rack_box.scale.x
	check(rack_label.text == "Cargo Rack I", "stock rack label")
	await _confirm_row("BUY Cargo Rack II")
	check(int(cargo.capacity) == 16, "rack II must hold 16 t")
	check(rack_box.scale.x > scale_before and rack_label.text == "Cargo Rack II", "Engineering must show the new rack")
	var rich := int(ledger.credits)
	await _confirm_row("SELL DOWN TO Cargo Rack I")
	check(int(cargo.capacity) == 8 and int(ledger.credits) == rich + 3600, "selling a module must refund 90%")
	await _confirm_row("BUY Cargo Rack II")
	check(String(hud.call("get_grid_text")) == "Grid ID: StationGrid", "HUD grid on the concourse")
	passed("Phase C2: Sold ore for %d cr, traded, bought / sold / refitted a rack shown in Engineering" % (mid - start))


func _check_smuggling() -> void:
	var cargo: RefCounted = ship.get("cargo")
	cargo.add("neural_spice", 2)
	ship.call("sync_cargo")
	await take_seat()
	check(bool(ship.call("request_undock")), "undock for the smuggling run")
	ship.call("toggle_silent_running")
	sim(60 * 8)
	var security: RefCounted = ship.get("security")
	check(float(security.progress) < 0.2 and cargo.get_units("neural_spice") == 2, "silent running must defeat the scan (%.2f)" % security.progress)
	ship.call("toggle_silent_running")
	check(not bool(ship.call("is_silent_running")), "vents must reopen")
	await _run_until(func() -> bool: return security.completed, 2400, "an open ship must be scanned")
	check(cargo.get_units("neural_spice") == 0 and int(_ledger().fines) > 0, "contraband must be seized and fined")
	check(String(hud.call("get_extra_text")).contains("FINES"), "HUD must show fines")
	await depart_station()
	passed("Phase C3: Silent Running evaded the scan; running hot cost a %d cr fine" % int(_ledger().fines))


# --- 6C: combat + boarding -----------------------------------------------------------------------


func _check_combat() -> void:
	await engage_cruise()
	if failed():
		return
	await drop_at(SIGNAL)
	if failed():
		return
	check(bool(_pirate.get("active")), "pirate must be present")
	var ai: RefCounted = _pirate.get("ai")
	var to_pirate := func() -> Vector3:
		return (_pirate.get("ai").flight.position_d as Vector3dScript).sub(ship.get("space").ship_rel_d).normalized().to_vector3()
	await _set_group("PULSE")
	await press("target_lock")
	check(String(ship.get("combat_lockout").target_lock_id) == "PIRATE", "target lock")
	for _i in range(4):
		if String(ship.get("target_subsystem")) == "drives":
			break
		await press("cycle_subsystem")
	await press("limpet_hatch_breaker")
	check(String(ship.get("last_career_message")).contains("SHIELDS"), "shields must block the hatch breaker")

	# Vanity lockout: no shots may leave the ship.
	var cap := float(ship.get("combat").capacitor)
	ship.call("toggle_vanity_camera")
	Input.action_press("fire_primary")
	sim(60)
	await wait(5)
	check(float(ship.get("combat").capacitor) >= cap, "vanity view must lock out weapons")
	ship.call("toggle_vanity_camera")
	for _t in range(900):
		for _i in range(4):
			var d: Vector3 = to_pirate.call()
			var dist: float = (ai.flight.position_d as Vector3dScript).distance_to(ship.get("space").ship_rel_d)
			var lin := Vector3(0.0, 0.0, -clampf((dist - 350.0) / 300.0, -0.4, 0.8)) if fwd_dot(d) > 0.9 else Vector3.ZERO
			ship.call("set_test_flight_input", lin, steer_cmd(d))
			ship.call("step_simulation", dt)
		if ai.get_mode_name() == "DISABLED" or failed():
			break
		await wait(1)
	Input.action_release("fire_primary")
	release_stick()
	await wait(2)
	check(ai.get_mode_name() == "DISABLED", "pirate must be disabled: %s S%.0f drives %.0f hits %d" % [ai.get_mode_name(), ai.combat.shield, ai.combat.subsystem["drives"], ship.get("shots_hit")])
	if failed():
		return
	check(not ai.combat.is_destroyed(), "precision fire must leave it boardable")
	check(int(_ledger().vouchers["bounty"]) == 12000, "disabling must pay a bounty voucher")
	sim(60 * 8)
	check(ai.is_boardable(), "wreck must come to rest")
	check(grids.call("get_grid_node", "BoardingGrid") == _pirate, "BoardingGrid must register")
	await press("limpet_hatch_breaker")
	await _run_until(func() -> bool: return ai.combat.is_hatch_open(), 1800, "hatch breaker must breach")
	check(ship.get("fragments").size() == 2, "hatch must spill two canisters")
	await press("limpet_collector")
	await press("limpet_collector")
	await _run_until(func() -> bool: return ship.get("cargo").get_units("reactor_parts", true) + ship.get("cargo").get_units("medical_gel", true) == 2, 4800, "collectors must recover spilled cargo")
	check(ship.get("cargo").get_units("reactor_parts", true) == 1, "pirated cargo is stolen")
	passed("Phase C4: Disabled the pirate (%d hits, player shield %.0f), breached its hatch, collected spilled cargo" % [int(ship.get("shots_hit")), float(ship.get("combat").shield)])


func _airlock_path(outbound: bool) -> Array:
	var path := [
		Vector3(0.0, -0.5, -5.6), Vector3(0.0, -0.5, 0.6), Vector3(1.4, -0.5, 2.4),
		Vector3(1.4, -0.5, 6.3), Vector3(0.0, -0.5, 7.6), Vector3(0.0, -0.4, 9.2),
		Vector3(0.0, -0.4, 13.0),
	]
	if not outbound:
		path.reverse()
	return path


func _check_boarding() -> void:
	var boarding: RefCounted = _pirate.get("boarding")
	var ai: RefCounted = _pirate.get("ai")
	# Park 32 m off the wreck's airlock.
	var park := func() -> Vector3:
		var goal: Vector3dScript = (ai.flight.position_d as Vector3dScript).add(
			Vector3dScript.from_vector3((ai.flight.orientation as Basis) * Vector3(0.0, 0.0, 34.0))
		)
		return goal.to_local_vector3(ship.get("space").ship_rel_d)
	# Stay clear of the wreck on the way: first a point well off its tail.
	var stand_off := func() -> Vector3:
		var goal: Vector3dScript = (ai.flight.position_d as Vector3dScript).add(
			Vector3dScript.from_vector3((ai.flight.orientation as Basis) * Vector3(0.0, 40.0, 90.0))
		)
		return goal.to_local_vector3(ship.get("space").ship_rel_d)
	if not await fly_ship_to(stand_off, 4.0):
		return
	if not await fly_ship_to(park, 1.5):
		return
	await wait(3)
	await leave_seat()
	player.get("locomotion").mag_boots_requested = false
	await wait(5)
	var hatch := shuttle_grid.get_node("ShuttleHull/Room_Airlock/AirlockHatchConsole")
	check(bool(hatch.get("enabled")), "hatch must be usable at a site")
	var out := _airlock_path(true)
	if not await eva_to(shuttle_grid, out.slice(0, 6)):
		return
	if not bool(shuttle_grid.get_node("ShuttleHull/Room_Airlock/AftAirlockHatch").get_meta("is_open")):
		hatch.call("trigger", player)
	if not await eva_to(shuttle_grid, out.slice(6)):
		return
	check(grid_id() == "SystemFrame", "EVA must be in SystemFrame, got %s" % grid_id())
	check((player.call("get_gravity_g") as Vector3).length() < 1e-4, "EVA must be 0 g")
	var ship_pin := shuttle_grid.global_transform
	if not await eva_to(_pirate, [Vector3(0.0, -0.4, 14.0), PirateBuilderScript.APPROACH_POINT], 0.35):
		return
	check(shuttle_grid.global_transform == ship_pin, "EVA must not move the ship")

	# Cut the airlock with the Arc Welder.
	await look_at_point(_pirate.call("get_door_world"), _pirate.global_basis.y)
	await press("toggle_arc_welder")
	player.call("set_test_tool_trigger", true)
	await wait(120)
	check(boarding.get_door_name() == "CUTTING", "welder must cut: %s %.2f" % [boarding.get_door_name(), boarding.cut_progress])
	check(String(hud.call("get_extra_text")).contains("Airlock CUTTING"), "HUD must show cutting")
	for _t in range(420):
		if boarding.get_door_name() == "OPEN":
			break
		# Suit drift: keep the torch on the door.
		if _t % 20 == 0:
			await look_at_point(_pirate.call("get_door_world"), _pirate.global_basis.y)
		await wait(1)
	player.call("set_test_tool_trigger", false)
	check(boarding.get_door_name() == "OPEN", "airlock must open (%.2f)" % boarding.cut_progress)
	await press("toggle_arc_welder")
	await wait(3)
	if failed():
		return
	if not await eva_to(_pirate, [Vector3(0.0, -0.3, 9.0), Vector3(0.0, -0.3, 6.4)]):
		return
	await wait(2)
	check(grid_id() == "BoardingGrid", "must hand off into BoardingGrid, got %s" % grid_id())
	check(String(hud.call("get_grid_text")) == "Grid ID: BoardingGrid", "HUD grid row")
	passed("Phase C5: EVA to the wreck, cut the airlock, entered BoardingGrid at 0 g")

	# Firefight.
	if not await eva_to(_pirate, [Vector3(0.0, -0.3, 2.6)]):
		return
	var guard := _pirate.get_node("PirateHull/Guard") as Node3D
	var suit_before := float(boarding.suit)
	await wait(200)
	check(float(boarding.suit) < suit_before, "guard must shoot back through the doorway")
	for _i in range(8):
		if boarding.is_guard_down():
			break
		await look_at_point(guard.global_position, _pirate.global_basis.y)
		await press("fire_primary")
		await wait(25)
	check(boarding.is_guard_down(), "sidearm must drop the guard (%d shots)" % int(player.get("sidearm_shots")))
	if failed():
		return

	# Cargo canister: grab, carry out, stow.
	var cargo: RefCounted = ship.get("cargo")
	var had := int(cargo.get_total())
	if not await eva_to(_pirate, [Vector3(0.0, -0.6, 2.4)]):
		return
	await _grab("CargoCanisterA")
	await _return_and_stow()
	if failed():
		return
	check(int(cargo.get_total()) == had + 1 and cargo.get_units("machine_tools", true) == 1, "canister must be in the hold")
	check((shuttle_grid.get_node("ShuttleHull/Room_CargoHold/CargoRack/Canister_%02d" % had) as Node3D).visible, "canister must appear in the rack")

	# Data core.
	if not await eva_to(shuttle_grid, _airlock_path(true).slice(1)):
		return
	if not await eva_to(_pirate, [
		Vector3(0.0, -0.4, 14.0), Vector3(0.0, -0.4, 9.0), Vector3(0.0, -0.4, 4.0), Vector3(0.0, -0.4, -2.0), Vector3(0.0, -0.4, -5.6)
	]):
		return
	await _grab("DataCore")
	await _return_and_stow()
	if failed():
		return
	check(boarding.is_commandeered(), "ship must be commandeered")
	check(int(_ledger().vouchers["bounty"]) == 20000, "data core must pay a bounty")
	passed("Phase C6: Won the firefight, carried out a cargo canister and the data core by hand")
	await take_seat()


func _grab(item_name: String) -> void:
	var item := _pirate.get_node("PirateHull/%s" % item_name) as Node3D
	await look_at_point(item.global_position, _pirate.global_basis.y)
	check(String(hud.call("get_prompt_text")).contains("Grab"), "loot prompt for %s: '%s'" % [item_name, hud.call("get_prompt_text")])
	await press("interact")
	check(player.get("carried") == item, "%s must be in hand" % item_name)
	check(item.get_parent() == player.get("camera_3d"), "loot must be physically carried")


func _return_and_stow() -> void:
	if failed():
		return
	var exit_z := _pirate.to_local(player.global_position).z
	var path: Array = []
	for z in [-5.0, -2.0, 2.0, 4.0, 6.4, 9.0, 14.0]:
		if z > exit_z + 0.5:
			path.append(Vector3(0.0, -0.4, z))
	if not await eva_to(_pirate, path):
		return
	if not await eva_to(shuttle_grid, _airlock_path(false).slice(0, 6)):
		return
	check(grid_id() == "ShuttleGrid", "must be back aboard")
	if not await eva_to(shuttle_grid, [Vector3(1.6, -0.5, 0.9)]):
		return
	var stow := shuttle_grid.get_node("ShuttleHull/Room_CargoHold/CargoStowConsole") as Node3D
	await look_at_point(stow.global_position, Vector3.UP)
	check(String(hud.call("get_prompt_text")).contains("Stow"), "stow prompt: '%s'" % hud.call("get_prompt_text"))
	await press("interact")
	check(player.get("carried") == null, "stow console must take the item: %s" % ship.get("last_career_message"))


# --- 6D: exploration -----------------------------------------------------------------------------


func _check_survey() -> void:
	await engage_cruise_away()
	if failed():
		return
	var fss: RefCounted = ship.get("fss")
	place_in_cruise("gas_giant", Vector3(1.0, 0.4, 0.2), 3.0e9)
	ship.call("set_cruise_throttle", 0.0)
	await press("toggle_fss")
	check(bool(fss.active), "[,] must open the FSS")
	var vouchers := int(_ledger().vouchers["exploration"])
	for id in ["gas_giant", "moon"]:
		await aim(func() -> Vector3: return dir_to(id), 5.0)
		check(not fss.is_resolved(id), "%s must start unresolved" % id)
		var want := float(fss.get_frequency(id))
		for _t in range(600):
			var err := want - float(fss.tuning)
			Input.action_release("move_left")
			Input.action_release("move_right")
			if absf(err) < 0.012:
				break
			Input.action_press("move_right" if err > 0.0 else "move_left")
			await wait(1)
		Input.action_release("move_left")
		Input.action_release("move_right")
		await wait(2)
		await _run_until(func() -> bool: return fss.is_resolved(id), 240, "FSS must resolve %s" % id)
		if failed():
			return
	check(int(_ledger().vouchers["exploration"]) == vouchers + 1000, "each resolved body must pay")

	place_in_cruise("moon", Vector3(0.2, 0.1, 1.0), sys().get_body("moon").radius_m * 5.0)
	ship.call("set_nav_target", "moon")
	ship.call("set_cruise_throttle", 0.0)
	var dss: RefCounted = ship.get("dss")
	var key := String(ship.call("get_dss_key", "moon"))
	var radius := sys().get_body("moon").radius_m
	var shots: Array = [[0.0, 0.0]]
	for k in range(4):
		shots.append([0.97, TAU * k / 4.0])
	for k in range(4):
		shots.append([1.32, TAU * (k + 0.5) / 4.0])
	shots.append([1.58, 0.0])
	for k in range(6):
		shots.append([0.8, TAU * (k + 0.5) / 6.0])
	for shot in shots:
		if dss.is_mapped(key):
			break
		var target := func() -> Vector3:
			var to := sys().get_position("moon").sub(ship_pos())
			var d := to.normalized().to_vector3()
			var a := d.cross(Vector3.UP).normalized()
			var off := (a * cos(shot[1]) + d.cross(a) * sin(shot[1])) * (float(shot[0]) * radius)
			return to.add(Vector3dScript.from_vector3(off)).normalized().to_vector3()
		if not await aim(target, 0.6):
			return
		await press("launch_probe")
		sim(150)
	check(dss.is_mapped(key), "probes must map the moon (%.0f%%): %s" % [dss.get_coverage(key) * 100.0, ship.get("last_career_message")])
	check(String(ship.get("last_career_message")).contains("HOTSPOTS"), "mapping must reveal hotspots")
	passed("Phase C7: FSS resolved two bodies; %d probes mapped the moon" % dss.get_survey(key).probes_used)


func _flat_site(hotspot: Vector3) -> Vector3dScript:
	var terrain: RefCounted = ship.get("terrain")
	var n := Vector3dScript.from_vector3(hotspot).normalized()
	var east := Vector3dScript.new(0.0, 1.0, 0.0).cross(n).normalized()
	var north := n.cross(east)
	var best: Vector3dScript = null
	var best_slope := INF
	for i in range(-12, 13):
		for j in range(-12, 13):
			var p := n.mul_scalar(terrain.radius_m).add(east.mul_scalar(i * 180.0)).add(north.mul_scalar(j * 180.0)).normalized()
			var slope := 0.0
			for off in [Vector2.ZERO, Vector2(9, 9), Vector2(-9, 9), Vector2(9, -9), Vector2(-9, -9)]:
				var q := p.mul_scalar(terrain.radius_m).add(east.mul_scalar(off.x)).add(north.mul_scalar(off.y))
				var s: RefCounted = terrain.sample(q)
				slope = maxf(slope, (s.normal as Vector3).angle_to(s.up))
			if slope < best_slope:
				best_slope = slope
				best = p
	check(best_slope < deg_to_rad(9.0), "hotspot has no flat ground (%.1f deg)" % rad_to_deg(best_slope))
	return best


func _check_exobiology() -> void:
	var exo: RefCounted = ship.get("exobiology")
	var terrain: RefCounted = ship.get("terrain")
	var site := _flat_site(exo.hotspots[0])
	if failed():
		return
	var ground: RefCounted = terrain.sample(site.mul_scalar(terrain.radius_m))
	place_in_cruise("moon", site.to_vector3(), terrain.radius_m + 9000.0)
	ship.get("supercruise").force_drop(sys())
	ship.call("_complete_drop", ship.call("_get_heading_d"))
	var up: Vector3 = ground.up
	var fwd := up.cross(Vector3.RIGHT).normalized()
	ship.get("instance_frame").anchor_to_body("moon", site.mul_scalar(ground.radius_m + 14.0))
	fm().reset_state(Vector3dScript.zero(), Basis.looking_at(fwd, up))
	sim(2)
	await press("toggle_landing_gear")
	sim(150)
	check(bool(ship.call("is_in_surface_frame")), "must be in the surface frame")
	for _t in range(200):
		ship.call("set_test_flight_input", Vector3(0.0, -0.06, 0.0), Vector3.ZERO)
		sim(6)
		await wait(1)
		if bool(ship.call("is_landed")):
			break
	release_stick()
	check(bool(ship.call("is_landed")), "must land at the hotspot: %s" % ship.call("get_surface_text"))
	if failed():
		return
	await leave_seat()
	await wait(40)
	var planet: Node3D = grids.call("get_grid_node", "PlanetGrid")
	var field := scene.get_node("PlanetGrid/ExobiologyField")
	check(field.get_specimens().size() >= 2, "specimens must grow in the mapped hotspot, got %d" % field.get_specimens().size())
	var sampled: Array[Vector3] = []
	var before := int(_ledger().vouchers["exobiology"])
	for _n in range(3):
		var pick: Node3D = null
		for s: Node3D in field.get_specimens():
			var clear := true
			for p in sampled:
				clear = clear and s.position.distance_to(p) > 108.0
			if clear and (pick == null or s.position.length() < pick.position.length()):
				pick = s
		check(pick != null, "need a diverse specimen")
		if failed():
			return
		var pos := pick.position
		sampled.append(pos)
		# Cross-country travel is covered by the SRV phases; stand beside the colony.
		var local_up := pick.basis.y
		var stand := pos + pick.basis.x * 1.8 + local_up * 1.2
		player.call("teleport_for_test_in_grid", "PlanetGrid", stand, Vector3.ZERO, true)
		player.global_basis = planet.global_basis * Basis.looking_at(-pick.basis.x, local_up)
		await wait(60)
		check(grid_id() == "PlanetGrid", "must stand on PlanetGrid, got %s" % grid_id())
		var cam: Camera3D = player.get("camera_3d")
		var d := (pick.global_position - cam.global_position)
		var flat := d - player.global_basis.y * d.dot(player.global_basis.y)
		player.global_basis = Basis.looking_at(flat.normalized(), player.global_basis.y)
		player.get("camera_pivot").rotation.x = atan2(d.dot(player.global_basis.y), flat.length())
		await wait(3)
		check(String(hud.call("get_prompt_text")).contains("Sample"), "specimen prompt: '%s'" % hud.call("get_prompt_text"))
		await press("interact")
		if failed():
			return
	check(exo.completed.size() == 1, "three diverse samples must complete a genus: %s" % exo.last_message)
	check(int(_ledger().vouchers["exobiology"]) == before + 15000, "genus must pay a voucher")
	check(absf((player.call("get_gravity_g") as Vector3).length() - 0.3) < 0.01, "surface gravity on PlanetGrid")
	check(String(hud.call("get_grid_text")) == "Grid ID: PlanetGrid", "HUD grid row")
	passed("Phase C8: Landed in a hotspot and sampled three %s colonies on foot" % exo.completed.keys()[0])


func _check_final_sale() -> void:
	await take_seat()
	await wait(5)
	ship.call("set_test_flight_input", Vector3(0.0, 1.0, 0.0), Vector3.ZERO)
	sim(300)
	release_stick()
	check(not bool(ship.call("is_landed")), "must lift off")
	ship.call("toggle_landing_gear")
	ship.get("supercruise").begin_cruise(sys(), ship_pos(), Vector3dScript.zero())
	place_in_cruise("station", Vector3(0.1, 0.1, 1.0), 5.0e6)
	await drop_at("station")
	await dock_here()
	await leave_seat()
	var ledger := _ledger()
	var expected := int(ledger.get_voucher_total())
	check(expected > 35000, "vouchers from every career must be waiting, got %d" % expected)
	var before := int(ledger.credits)
	await _use_service("contacts")
	for kind in ["bounty", "exploration", "exobiology"]:
		await _confirm_row("REDEEM %s" % kind)
	check(int(ledger.credits) == before + expected, "vouchers must be paid out")
	await _confirm_row("PAY FINES")
	check(int(ledger.fines) == 0, "fines must clear")
	await press("interact")
	await _use_service("outfitting")
	var range_before := float(ship.get("fuel").get_max_range())
	await _confirm_row("BUY Frame-Shift Drive II")
	check(float(ship.get("fuel").get_max_range()) > range_before * 1.15, "a better FSD must extend jump range")
	check((shuttle_grid.get_node("ShuttleHull/Room_EngineeringBay/OutfitModules/OutfitLabel_fsd") as Label3D).text == "Frame-Shift Drive II", "Engineering must show the FSD")
	await press("interact")
	passed("Phase C9: Cashed %d cr of vouchers and fitted a longer-range FSD" % expected)
