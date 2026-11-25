class_name ShuttleFleetController
extends "res://src/entities/shuttle_career_controller.gd"
## Stage 7 ship: background simulation coupling, hull roster, NPC crew, and save games.

const BgsModelScript := preload("res://src/core/bgs/bgs_model.gd")
const HullCatalogScript := preload("res://src/core/ships/hull_catalog.gd")
const ShipRosterScript := preload("res://src/core/ships/ship_roster.gd")
const CrewModelScript := preload("res://src/core/ships/crew_model.gd")
const SaveGameScript := preload("res://src/core/save/save_game.gd")
const HullVariantBuilderScript := preload("res://src/physics/hull_variant_builder.gd")

signal hull_changed(hull_id: String)
signal weapon_fired

const CREW_POSTS := {
	"co_pilot": Vector3(-1.75, -0.62, -6.6),
	"gunner": Vector3(2.6, -0.62, -3.9),
	"engineer": Vector3(2.5, -0.62, 2.3),
}
const CREW_COLORS := {
	"co_pilot": Color(0.25, 0.5, 0.85), "gunner": Color(0.75, 0.3, 0.25), "engineer": Color(0.85, 0.7, 0.25),
}
const STANDARD_HALF_WIDTH := 3.4

var bgs: BgsModelScript = null
var roster: ShipRosterScript = null
var crew: CrewModelScript = null
var save_path: String = SaveGameScript.DEFAULT_PATH
var last_bgs_state: String = ""

var _bgs_tick: int = -1
var _wage_tick: int = 0
var _crew_root: Node3D = null
var _loading: bool = false


func setup_stage7() -> void:
	bgs = BgsModelScript.new()
	roster = ShipRosterScript.new()
	crew = CrewModelScript.new()
	_crew_root = Node3D.new()
	_crew_root.name = "Crew"
	shuttle_grid.add_child(_crew_root)
	_wage_tick = get_bgs_tick()
	_enable_terrain_variety()
	apply_hull()
	refresh_bgs()
	_refresh_telemetry_and_hud()


# --- Background simulation -----------------------------------------------------------------------


func get_bgs_tick() -> int:
	return BgsModelScript.tick_of(star_system.time_s)


func get_bgs_state() -> String:
	return bgs.get_state(galaxy.current_index, get_bgs_tick())


## Re-evaluates this system's BGS and pushes its economy into the market.
func refresh_bgs() -> void:
	var index := galaxy.current_index
	_bgs_tick = get_bgs_tick()
	last_bgs_state = get_bgs_state()
	market.category_multiplier = bgs.get_market_multipliers(index, _bgs_tick)
	security.rate_multiplier = bgs.get_scan_multiplier(index, _bgs_tick)


func _finish_star_system_step(delta: float) -> void:
	super(delta)
	if bgs == null:
		return
	if get_bgs_tick() != _bgs_tick:
		refresh_bgs()
		while _wage_tick < _bgs_tick:
			_wage_tick += 1
			if crew.pay_wages(ledger) > 0:
				last_career_message = "UNPAID CREW LEFT"
				refresh_crew_nodes()
	_step_crew(delta)


func _bind_career_system() -> void:
	super()
	if bgs != null:
		refresh_bgs()


func bind_system(system: StarSystemModelScript) -> void:
	super(system)
	if bgs != null:
		_enable_terrain_variety()


## P-03: rebuilds the moon with regional variety before anything samples it.
func _enable_terrain_variety() -> void:
	if not star_system.has_body(MOON):
		return
	terrain.variation_enabled = true
	terrain._cache.clear()
	terrain_view.set_terrain(terrain)
	collision.set_terrain(terrain)


func _sell_one(id: String, stolen: bool) -> String:
	var price := market.get_sell_price(id, stolen)
	var before := cargo.get_units(id, stolen)
	var text := super(id, stolen)
	if bgs != null and cargo.get_units(id, stolen) < before:
		if stolen or CommodityMarketScript.is_illegal(id):
			bgs.record_smuggling(galaxy.current_index, get_bgs_tick())
		else:
			bgs.record_trade(
				galaxy.current_index, price, CommodityMarketScript.COMMODITIES[id][2] == "consumer", get_bgs_tick()
			)
		refresh_bgs()
	return text


func _redeem(kind: String) -> String:
	var amount := float(ledger.vouchers[kind])
	var text := super(kind)
	if bgs != null and amount > 0.0:
		if kind == "bounty":
			bgs.record_bounty(galaxy.current_index, amount, get_bgs_tick())
		else:
			bgs.record_support(galaxy.current_index, amount, get_bgs_tick())
		refresh_bgs()
	return text


# --- Hulls ---------------------------------------------------------------------------------------


func get_hull() -> Dictionary:
	return roster.get_active()


func get_switch_block_reason() -> String:
	if not docking_controller.is_docked():
		return "DOCK FIRST"
	if grid_manager.get_active_grid_id() == "ShuttleGrid" or _pilot_seated:
		return "SHIP OCCUPIED"
	return ""


func switch_hull(id: String) -> bool:
	if HullCatalogScript.has_hull(id) and roster.owns(id) and get_switch_block_reason().is_empty():
		var grades: Dictionary = roster.owned[id]["grades"]
		var rack := float(OutfittingModelScript.SLOTS["cargo"][2][int(grades.get("cargo", 1)) - 1])
		if cargo.get_total() > int(rack * int(HullCatalogScript.get_hull(id)["cargo"])):
			roster.last_message = "UNLOAD CARGO FIRST"
			return false
	if not roster.switch_to(id, outfit.grades, fuel.fuel_t, get_switch_block_reason()):
		return false
	_load_active_ship()
	return true


func _load_active_ship() -> void:
	var stored: Dictionary = roster.owned[roster.active_id]
	for slot in OutfittingModelScript.SLOT_ORDER:
		outfit.grades[slot] = int(stored["grades"].get(slot, 1))
	apply_hull()
	fuel.fuel_t = minf(float(stored["fuel"]), fuel.capacity_t)
	crew.trim(int(get_hull()["crew"]))
	refresh_crew_nodes()
	combat.repair_full()


## Applies the active hull's mass, propulsion, collider, and walkable interior.
func apply_hull() -> void:
	var hull := get_hull()
	hull_thrust_factor = hull["thrust"]
	fuel.dry_mass_t = hull["dry_mass"]
	fuel.reference_mass_t = hull["ref_mass"]
	fuel.capacity_t = hull["tank"]
	fuel.max_jump_fuel_t = hull["max_jump_fuel"]
	fuel.fuel_t = minf(fuel.fuel_t, fuel.capacity_t)
	_hull_query_shape.size = Vector3(
		maxf(HULL_COLLIDER_SIZE.x, 2.0 * float(hull["half_width"])), HULL_COLLIDER_SIZE.y, HULL_COLLIDER_SIZE.z
	)
	var bounds := HullVariantBuilderScript.apply(shuttle_grid, roster.active_id)
	shuttle_grid.get_frame().extra_bounds = bounds
	apply_outfit()
	hull_changed.emit(roster.active_id)


func apply_outfit() -> void:
	super()
	if roster == null:
		return
	var hull := get_hull()
	cargo.capacity = int(outfit.get_value("cargo")) * int(hull["cargo"])
	combat.shield_max = outfit.get_value("shield") * float(hull["shield"])
	combat.shield = minf(combat.shield, combat.shield_max)


func _fit(slot: String, grade: int) -> String:
	# The rack check must use this hull's multiplied capacity.
	var used := ceili(float(cargo.get_total()) / int(get_hull()["cargo"]))
	outfit.set_grade(slot, grade, ledger, used)
	return outfit.last_message


func get_shipyard_rows() -> Array:
	var rows: Array = []
	for id in HullCatalogScript.ORDER:
		var h := HullCatalogScript.get_hull(id)
		var label := "%s (%s)" % [h["name"], h["size"]]
		if roster.active_id == id:
			rows.append({"label": "ACTIVE %s" % label, "action": Callable()})
		elif roster.owns(id):
			rows.append({"label": "SWITCH TO %s" % label, "action": _switch_row.bind(id)})
			rows.append({"label": "SELL %s for %d" % [label, floori(int(h["price"]) * ShipRosterScript.RESALE)], "action": _sell_ship_row.bind(id)})
		else:
			rows.append({"label": "BUY %s @ %d" % [label, h["price"]], "action": _buy_ship_row.bind(id)})
	return rows


func _buy_ship_row(id: String) -> String:
	roster.buy(id, ledger)
	return roster.last_message


func _sell_ship_row(id: String) -> String:
	return "SOLD" if roster.sell(id, ledger) else roster.last_message


func _switch_row(id: String) -> String:
	switch_hull(id)
	return roster.last_message


# --- Crew ----------------------------------------------------------------------------------------


func get_crew_rows() -> Array:
	var rows: Array = [{
		"label": "BERTHS %d/%d" % [crew.hired.size(), int(get_hull()["crew"])], "action": Callable()
	}]
	for c in CrewModelScript.get_candidates(galaxy.current_index):
		if not crew.is_hired(c["id"]):
			rows.append({
				"label": "HIRE %s, %s @ %d" % [c["name"], CrewModelScript.ROLE_NAMES[c["role"]], c["fee"]],
				"action": _hire_row.bind(c),
			})
	for c in crew.hired:
		rows.append({
			"label": "DISMISS %s, %s" % [c["name"], CrewModelScript.ROLE_NAMES[c["role"]]],
			"action": _dismiss_row.bind(String(c["id"])),
		})
	return rows


func _hire_row(candidate: Dictionary) -> String:
	crew.hire(candidate, int(get_hull()["crew"]), ledger)
	refresh_crew_nodes()
	return crew.last_message


func _dismiss_row(id: String) -> String:
	crew.dismiss(id)
	refresh_crew_nodes()
	return "DISMISSED"


## NPC bodies aboard, one per hired role post.
func refresh_crew_nodes() -> void:
	for child in _crew_root.get_children():
		_crew_root.remove_child(child)
		child.free()
	for k in range(crew.hired.size()):
		var c := crew.hired[k]
		var body := Node3D.new()
		body.name = "Crew_%s_%d" % [c["role"], k]
		body.position = CREW_POSTS[c["role"]] + Vector3(0.0, 0.0, 0.5 * k)
		var capsule := CapsuleMesh.new()
		capsule.radius = 0.24
		capsule.height = 1.7
		var mat := StandardMaterial3D.new()
		mat.albedo_color = CREW_COLORS[c["role"]]
		mat.roughness = 0.7
		capsule.material = mat
		var mesh := MeshInstance3D.new()
		mesh.mesh = capsule
		body.add_child(mesh)
		var head := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.16
		sphere.height = 0.32
		head.mesh = sphere
		head.position.y = 0.95
		body.add_child(head)
		var label := Label3D.new()
		label.text = "%s\n%s" % [c["name"], CrewModelScript.ROLE_NAMES[c["role"]]]
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.pixel_size = 0.002
		label.position.y = 1.3
		body.add_child(label)
		_crew_root.add_child(body)
	jump.spool_time_s = JumpDriveModelScript.SPOOL_TIME_S * crew.get_spool_factor()


func _step_crew(delta: float) -> void:
	if crew.has_role("engineer"):
		for id in ShipSystemsModelScript.MODULE_ORDER:
			if ship_systems.get_module(id).is_faulted():
				ship_systems.repair_module(id, CrewModelScript.REPAIR_PER_S * delta)
				break
	if not pirate.active:
		return
	var ai := pirate.ai
	var damage := crew.step_turret(
		delta,
		ai.mode == PirateAiModelScript.Mode.ATTACK,
		ai.flight.position_d.distance_to(space.ship_rel_d),
		not docking_controller.is_docked() and not combat_lockout.is_vanity_lockout_active()
	)
	if damage > 0.0:
		ai.combat.apply_damage(damage, "drives")
		weapon_fired.emit()


func _fire(delta: float) -> void:
	var before := combat.capacitor
	super(delta)
	if combat.capacitor < before:
		weapon_fired.emit()


# --- Saves ---------------------------------------------------------------------------------------


func build_save() -> Dictionary:
	roster.owned[roster.active_id] = {"grades": outfit.grades.duplicate(), "fuel": fuel.fuel_t}
	return {
		"time": star_system.time_s,
		"system": galaxy.current_index,
		"visited": galaxy.visited.keys(),
		"credits": ledger.credits,
		"fines": ledger.fines,
		"vouchers": ledger.vouchers.duplicate(),
		"cargo": cargo.get_manifest(),
		"limpets": limpet_stock,
		"roster": roster.to_dict(),
		"crew": crew.to_array(),
		"bgs": bgs.deltas.duplicate(true),
	}


func save_game() -> bool:
	if not docking_controller.is_docked():
		last_career_message = "SAVE: DOCK FIRST"
		return false
	var ok := SaveGameScript.write(build_save(), save_path)
	last_career_message = "GAME SAVED" if ok else "SAVE FAILED"
	return ok


## Loads while docked; the player must be off the ship because the hull may change.
func load_game() -> bool:
	var block := get_switch_block_reason()
	if not block.is_empty():
		last_career_message = "LOAD: %s" % block
		return false
	var data := SaveGameScript.read(save_path)
	if data.is_empty():
		last_career_message = "NO VALID SAVE"
		return false
	var index := int(data["system"])
	if index < 0 or index >= galaxy.cluster.size() or not galaxy.cluster[index].has_station:
		last_career_message = "SAVE IS DAMAGED"
		return false
	_loading = true
	ledger.credits = int(data["credits"])
	ledger.fines = int(data["fines"])
	for kind in PlayerLedgerScript.VOUCHER_KINDS:
		ledger.vouchers[kind] = int(data["vouchers"].get(kind, 0))
	limpet_stock = int(data["limpets"])
	bgs.deltas = {}
	for key in data["bgs"]:
		bgs.deltas[key] = [float(data["bgs"][key][0]), int(data["bgs"][key][1])]
	galaxy.visited = {}
	for v in data["visited"]:
		galaxy.visited[int(v)] = true
	if index != galaxy.current_index:
		bind_system(galaxy.arrive(index, float(data["time"])))
		instance_frame.anchor_to_body(StarSystemModelScript.STATION, Vector3dScript.zero())
		_sync_station_origin()
		_sync_flight_model_to_docked_pad()
	else:
		star_system.set_time(float(data["time"]))
	galaxy.clear_route()
	roster.from_dict(data["roster"])
	crew.from_array(data["crew"])
	_wage_tick = get_bgs_tick()
	_load_active_ship()
	var rows: Array = []
	for row in data["cargo"]:
		if CommodityMarketScript.COMMODITIES.has(row[0]):
			rows.append([String(row[0]), int(row[1]), bool(row[2])])
	cargo.set_manifest(rows)
	_sync_cargo()
	refresh_bgs()
	_loading = false
	last_career_message = "GAME LOADED"
	_refresh_telemetry_and_hud()
	return true


func _complete_dock_to_station(station_basis_sys: Basis) -> void:
	super(station_basis_sys)
	if bgs != null and DisplayServer.get_name() != "headless":
		save_game()


func get_extra_hud_rows(aboard: bool) -> PackedStringArray:
	var rows := super(aboard)
	if bgs != null:
		rows.insert(2, "Ship: %s (%s) | Crew %d/%d | BGS: %s" % [
			get_hull()["name"], get_hull()["size"], crew.hired.size(), int(get_hull()["crew"]),
			bgs.format_status(galaxy.current_index, _bgs_tick),
		])
	return rows
