extends "res://tests/scene_checks/scene_check.gd"
## Stage 7 end-to-end: BGS transitions -> prices, Small / Medium / Large hulls, NPC crew, saves, polish.

const DebugMaterialsScript := preload("res://src/physics/debug_materials.gd")
const HullSkinBuilderScript := preload("res://src/physics/hull_skin_builder.gd")

const SaveGameScript := preload("res://src/core/save/save_game.gd")
const SAVE_PATH := "user://verify_aether_save.json"
const ROOMS := {
	"wren": [],
	"heron": ["Room_CrewQuarters", "Room_CargoAnnex"],
	"albatross": ["Room_CrewQuarters", "Room_Workshop", "Room_CargoAnnex", "Room_MedBay"],
}


func run() -> void:
	await _ensure_docked_home()
	if failed():
		return
	for step in [_check_bgs, _check_hulls, _check_crew, _check_save, _check_polish]:
		await step.call()
		if failed():
			return


func _ensure_docked_home() -> void:
	if not bool(ship.call("is_docked")):
		await warp_to(0)
		await drop_at("station")
		await dock_here()
	check(int(ship.get("galaxy").current_index) == 0, "must be docked at home")
	if String(player.call("get_seat_state_name")) == "SEATED":
		await leave_seat()


func _ledger() -> RefCounted:
	return ship.get("ledger")


func _market_row(text: String) -> int:
	var ui := scene.get_node("StationServices")
	var row := int(ui.call("find_row", text))
	check(row >= 0, "market row '%s' missing" % text)
	return int(String(ui.call("get_row_label", row)).get_slice("@ ", 1).get_slice(" ", 0).to_int()) if row >= 0 else 0


func _price(id: String) -> float:
	return float(ship.get("market").get_price(id))


## BOOM by trading at the terminal, LOCKDOWN by smuggling, WAR by backing the challenger.
func _check_bgs() -> void:
	var bgs: RefCounted = ship.get("bgs")
	bgs.deltas.clear()
	# Advance to a calm tick so transitions are attributable to the player.
	var tick := int(ship.call("get_bgs_tick"))
	for k in range(400):
		var inf := Array(bgs.get_influences(0, tick + k))
		inf.sort()
		if bgs.get_state(0, tick + k) == "NONE" and inf[3] - inf[2] > 0.06 and absf(bgs.get_index(0, "security", tick + k)) < 0.4:
			tick += k
			break
	sys().set_time((tick + 0.2) * 600.0)
	sim(2)
	check(String(ship.call("get_bgs_state")) == "NONE", "must start calm")
	var base := {}
	for id in ["reactor_parts", "side_arms", "foodstuffs"]:
		base[id] = _price(id)
	await _use_service("market")
	var calm_row := _market_row("BUY Reactor Parts")
	await press("interact")

	# Boom: sell enough legal goods through the real terminal action.
	var cargo: RefCounted = ship.get("cargo")
	var sold := 0
	while String(ship.get("last_bgs_state")) != "BOOM" and sold < 400 and not failed():
		if cargo.get_units("core_diamondoid") == 0:
			cargo.add("core_diamondoid", cargo.get_free())
		ship.call("_sell_one", "core_diamondoid", false)
		sold += 1
	check(String(ship.call("get_bgs_state")) == "BOOM", "trade must drive a Boom (sold %d)" % sold)
	cargo.clear()
	check(absf(_price("reactor_parts") / base["reactor_parts"] - 1.35) < 0.01, "Boom must raise industrial prices x1.35, got %.3f" % (_price("reactor_parts") / base["reactor_parts"]))
	await _use_service("market")
	var boom_row := _market_row("BUY Reactor Parts")
	check(absf(float(boom_row) / calm_row - 1.35) < 0.02, "the terminal must show Boom prices: %d -> %d" % [calm_row, boom_row])
	await press("interact")

	for _k in range(30):
		if String(ship.call("get_bgs_state")) == "LOCKDOWN":
			break
		bgs.record_smuggling(0, tick)
		ship.call("refresh_bgs")
	check(String(ship.get("last_bgs_state")) == "LOCKDOWN", "smuggling must cause a Lockdown")
	check(absf(_price("foodstuffs") / base["foodstuffs"] - 1.5) < 0.01, "Lockdown must raise consumer prices")
	check(_price("side_arms") < base["side_arms"], "Lockdown must suppress military prices")
	check(float(ship.get("security").rate_multiplier) >= 1.2, "Lockdown must intensify scans")

	for _k in range(300):
		if String(ship.call("get_bgs_state")) == "WAR":
			break
		_ledger().add_voucher("exploration", 4000)
		ship.call("_redeem", "exploration")
	check(String(ship.get("last_bgs_state")) == "WAR", "backing the challenger must start a War")
	check(absf(_price("side_arms") / base["side_arms"] - 1.9) < 0.01, "War must raise military prices x1.9")
	# The lazy simulation relaxes by itself once the clock moves on.
	sys().set_time((tick + 400) * 600.0)
	sim(2)
	check(int(ship.get("_bgs_tick")) == tick + 400, "BGS must follow the clock")
	check(not bgs.get_state(19999, tick).is_empty() and bgs.deltas.size() < 12, "20 000 systems must stay query-only")
	_ledger().credits = maxi(int(_ledger().credits), 300000)
	passed("Phase F1: BOOM (%d sales) -> LOCKDOWN -> WAR; terminal prices followed (%d -> %d)" % [sold, calm_row, boom_row])


func _check_hulls() -> void:
	ship.get("roster").from_dict({})
	ship.call("_load_active_ship")
	var signatures := {}
	for id in ["wren", "heron", "albatross"]:
		if id != "wren":
			var label: String = {"heron": "Heron (Medium)", "albatross": "Albatross (Large)"}[id]
			await _use_service("shipyard")
			await _confirm_row("BUY %s" % label)
			check(bool(ship.get("roster").owns(id)), "must own %s" % id)
			await _confirm_row("SWITCH TO %s" % label)
			await press("interact")
		check(String(ship.get("roster").active_id) == id, "%s must be active: %s" % [id, ship.get("roster").last_message])
		if failed():
			return
		var ext := shuttle_grid.get_node_or_null("ShuttleHull/HullExtension")
		check((ext != null) == (id != "wren"), "%s extension" % id)
		for room in ROOMS[id]:
			check(ext.get_node_or_null(room) != null, "%s needs %s" % [id, room])
		check(host.call("_count_csg_nodes", shuttle_grid) == 0, "ship hulls must not use CSG")
		_check_hull_skin(id)
		signatures["%s/%.1f/%d" % [str(ROOMS[id]), float(ship.get("fuel").capacity_t), int(ship.get("cargo").capacity)]] = true
		await _walk_hull(id)
		if failed():
			return
	check(signatures.size() == 3, "hulls must be distinct")
	check(not bool(ship.call("switch_hull", "wren")) and ship.get("roster").last_message == "SHIP OCCUPIED", "cannot swap a ship you stand in")
	# The large hull must still undock through the slot and dock again.
	await take_seat()
	await depart_station()
	if failed():
		return
	check(float(ship.get("hull_thrust_factor")) == 0.7, "large hull must be slower")
	await engage_cruise()
	await drop_at("station")
	await dock_here()
	await leave_seat()
	passed("Phase F2: Bought, switched, and walked Small / Medium / Large hulls; flew the Large through the slot")


## Walks real deck: through both cargo doorways into the flank rooms with mag-boots.
func _walk_hull(id: String) -> void:
	player.call("teleport_for_test_in_grid", "ShuttleGrid", Vector3(0.0, -0.6, -1.5), Vector3.ZERO, true)
	player.get("locomotion").mag_boots_requested = true
	await wait(30)
	check(grid_id() == "ShuttleGrid", "must be aboard %s" % id)
	for side in [-1.0, 1.0]:
		player.call("teleport_for_test_in_grid", "ShuttleGrid", Vector3(0.0, -0.6, -1.5), Vector3.ZERO, true)
		player.get("locomotion").mag_boots_requested = true
		await wait(20)
		player.global_basis = shuttle_grid.global_basis * Basis(Vector3.UP, -PI * 0.5 * side)
		await hold("move_forward", 150)
		var x: float = shuttle_grid.to_local(player.global_position).x * side
		if id == "wren":
			check(x < 3.5, "Small hull must end at its wall, x=%.2f" % x)
			continue
		var limit: float = {"heron": 6.9, "albatross": 8.4}[id]
		check(x > limit - 2.2 and x < limit, "%s flank must be walkable to x=%.1f, got %.2f" % [id, limit, x])
		check(grid_id() == "ShuttleGrid", "flank must stay on ShuttleGrid, got %s" % grid_id())
		check(String(player.call("get_locomotion_mode_name")) == "MAG_BOOT", "flank deck must be ferrous")
		if id == "albatross":
			# Through the mid bulkhead into the aft flank room.
			player.call("teleport_for_test_in_grid", "ShuttleGrid", Vector3(side * 7.1, -0.6, -0.6), Vector3.ZERO, true)
			player.get("locomotion").mag_boots_requested = true
			await wait(20)
			player.global_basis = shuttle_grid.global_basis * Basis(Vector3.UP, PI)
			await hold("move_forward", 80)
			var z := shuttle_grid.to_local(player.global_position).z
			check(z > 2.4, "aft flank room must be reachable, z=%.2f" % z)
			check(grid_id() == "ShuttleGrid", "aft flank must stay on ShuttleGrid")


func _check_crew() -> void:
	var crew: RefCounted = ship.get("crew")
	var spool := float(ship.get("jump").spool_time_s)
	await _use_service("crew")
	await _confirm_row("Co-Pilot")
	check(crew.has_role("co_pilot"), "co-pilot must be hired: %s" % crew.last_message)
	await _confirm_row("Engineer")
	await _confirm_row("Turret Operator")
	check(crew.hired.size() == 3, "large hull berths three, got %d" % crew.hired.size())
	await press("interact")
	check(shuttle_grid.get_node("Crew").get_child_count() == 3, "crew must be aboard as NPCs")
	check(shuttle_grid.get_node_or_null("Crew/Crew_co_pilot_0") != null, "co-pilot NPC node")
	check(float(ship.get("jump").spool_time_s) < spool, "co-pilot must shorten the spool")
	ship.call("debug_damage_module", "reactor_core", 0.5)
	var module: RefCounted = ship.get("ship_systems").get_module("reactor_core")
	check(module.is_faulted(), "module must fault")
	sim(60 * 20)
	check(not module.is_faulted(), "the engineer must repair it: %s" % module.format_status())
	passed("Phase F3: Hired co-pilot, engineer, and turret operator; NPCs aboard and working")


func _check_save() -> void:
	ship.set("save_path", SAVE_PATH)
	var credits := int(_ledger().credits)
	ship.get("cargo").add("auralite", 3)
	ship.call("sync_cargo")
	await press("quick_save")
	check(String(ship.get("last_career_message")) == "GAME SAVED", "[F5] must save: %s" % ship.get("last_career_message"))
	_ledger().credits = 1
	ship.get("cargo").clear()
	ship.get("crew").hired.clear()
	ship.call("switch_hull", "wren")
	check(String(ship.get("roster").active_id) == "wren", "switch away before loading")
	await press("quick_load")
	check(String(ship.get("last_career_message")) == "GAME LOADED", "[F9] must load: %s" % ship.get("last_career_message"))
	check(int(_ledger().credits) == credits, "credits must restore")
	check(ship.get("cargo").get_units("auralite") == 3, "cargo must restore")
	check(String(ship.get("roster").active_id) == "albatross", "active hull must restore")
	check(ship.get("crew").hired.size() == 3 and shuttle_grid.get_node("Crew").get_child_count() == 3, "crew must restore")
	check(shuttle_grid.get_node_or_null("ShuttleHull/HullExtension/Room_MedBay") != null, "interior must restore")
	# A save made in another inhabited system must put the docked ship there, and back again.
	var other := -1
	for r in ship.get("galaxy").cluster:
		if r.index != 0 and r.has_station:
			other = r.index
			break
	var away: Dictionary = ship.call("build_save")
	away["system"] = other
	SaveGameScript.write(away, SAVE_PATH)
	check(bool(ship.call("load_game")), "cross-system load: %s" % ship.get("last_career_message"))
	sim(30)
	await wait(5)
	check(int(ship.get("galaxy").current_index) == other and bool(ship.call("is_docked")), "must be docked in the saved system")
	check(sys().get_distance_to("station", ship_pos()) < 100.0, "must sit on that system's pad")
	away["system"] = 0
	SaveGameScript.write(away, SAVE_PATH)
	check(bool(ship.call("load_game")), "load home again")
	sim(30)
	await wait(5)
	check(int(ship.get("galaxy").current_index) == 0, "must be home")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	passed("Phase F4: Saved and reloaded ledger, cargo, fleet, and crew")


## The authored exterior shows exactly on hulls that have one, and the greybox pods it replaces hide
## without losing the plume anchors.
func _check_hull_skin(id: String) -> void:
	var skin := shuttle_grid.get_node_or_null("ShuttleHull/HullSkin")
	var expected := HullSkinBuilderScript.has_skin(id)
	check((skin != null) == expected, "%s hull skin present=%s, expected %s" % [id, skin != null, expected])
	if skin == null:
		return
	check(skin.call("get_model_mesh", "WrenHull") != null, "hull skin must carry the baked hull mesh")
	check(skin.call("get_model_mesh", "WrenCanopyGlass") != null, "hull skin must carry canopy glass")
	check((skin.get("glow_meshes") as Array).size() == 2, "hull skin needs two thruster glows")
	var pods := shuttle_grid.get_node("ShuttleHull/ExteriorVisualPods") as Node3D
	check(pods.visible, "plume anchors must stay live under the skin")
	for child in pods.get_children():
		var mesh_inst := child as MeshInstance3D
		if mesh_inst == null:
			continue
		if String(mesh_inst.name).begins_with("MainThrusterBell"):
			check(mesh_inst.visible and mesh_inst.mesh == null, "%s greybox mesh must be parked" % mesh_inst.name)
		else:
			check(not mesh_inst.visible, "%s greybox pod must hide under the skin" % mesh_inst.name)


func _check_polish() -> void:
	check(bool(hud.call("is_panel_visible")), "Debug HUD starts visible")
	await press("toggle_debug_hud")
	check(not bool(hud.call("is_panel_visible")), "[F3] must hide the Debug HUD")
	check(String(hud.call("get_grid_text")).begins_with("Grid ID:"), "hidden telemetry must keep updating")
	await press("toggle_debug_hud")
	check(bool(hud.call("is_panel_visible")), "[F3] must show it again")
	check(DebugMaterialsScript.is_pbr_style(), "PBR style must be on")
	check(DebugMaterialsScript.orange_zero_g().normal_enabled and DebugMaterialsScript.orange_zero_g().metallic > 0.0, "hull must use PBR maps")
	var audio: Dictionary = scene.get("ship_audio").players
	check(audio.size() >= 6, "spatial audio sources")
	for id in audio:
		check(audio[id] is AudioStreamPlayer3D and audio[id].stream.data.size() > 1000, "audio %s" % id)
	check(int(scene.get("polish_effects").get_plume_count()) == 2, "two thruster plumes")
	_check_hull_skin(String(ship.get("roster").active_id))
	check(bool(ship.get("terrain").variation_enabled), "P-03 terrain variety must be live")

	# P-01 / P-02: approach the moon and watch chunks morph in with relief maps.
	await take_seat()
	await depart_station()
	await engage_cruise()
	var view := scene.get_node("PlanetTerrainView")
	var radius := sys().get_body("moon").radius_m
	place_in_cruise("moon", Vector3(0.3, 0.2, 1.0), radius + 3.0e6)
	ship.call("set_cruise_throttle", 0.0)
	for _t in range(400):
		sim(1)
		if bool(view.call("is_ready_to_show")):
			break
		await wait(1)
	check(bool(view.call("is_ready_to_show")), "P-02: terrain must draw from 3000 km")
	var mesh := view.get_node_or_null("Chunk_0_0_0_0") as MeshInstance3D
	var mat := mesh.mesh.surface_get_material(0) as ShaderMaterial if mesh != null else null
	check(mat != null and mat.get_shader_parameter("relief") is ImageTexture, "P-02: orbital chunks need relief maps")
	place_in_cruise("moon", Vector3(0.3, 0.2, 1.0), radius + 1.2e5)
	var saw_morph := false
	for _t in range(600):
		sim(1)
		for child in view.get_children():
			var m: Variant = (child as MeshInstance3D).get_instance_shader_parameter("morph")
			if (child as MeshInstance3D).visible and m != null and float(m) > 0.02 and float(m) < 0.98:
				saw_morph = true
		if saw_morph and int(view.get("deepest_visible_level")) >= 3:
			break
		await wait(1)
	check(saw_morph, "P-01: chunks must geomorph instead of popping")
	check(int(view.get("deepest_visible_level")) >= 3, "terrain must refine")
	passed("Phase F5: PBR, spatial audio, plumes, HUD toggle, geomorphing relief terrain")
