class_name ShuttleCareerController
extends "res://src/entities/shuttle_galaxy_controller.gd"
## Stage 6 shuttle: sites, weapons, mining, limpets, refinery, scanners, cargo, markets, and outfitting.

const PlayerLedgerScript := preload("res://src/core/careers/player_ledger.gd")
const CargoHoldScript := preload("res://src/core/careers/cargo_hold.gd")
const CommodityMarketScript := preload("res://src/core/careers/commodity_market.gd")
const OutfittingModelScript := preload("res://src/core/careers/outfitting_model.gd")
const SecurityScanModelScript := preload("res://src/core/careers/security_scan_model.gd")
const AsteroidModelScript := preload("res://src/core/careers/asteroid_model.gd")
const RefineryModelScript := preload("res://src/core/careers/refinery_model.gd")
const LimpetModelScript := preload("res://src/core/careers/limpet_model.gd")
const ShipCombatModelScript := preload("res://src/core/careers/ship_combat_model.gd")
const PirateAiModelScript := preload("res://src/core/careers/pirate_ai_model.gd")
const FssModelScript := preload("res://src/core/careers/fss_model.gd")
const DssModelScript := preload("res://src/core/careers/dss_model.gd")
const ExobiologyModelScript := preload("res://src/core/careers/exobiology_model.gd")
const CelestialBodyScript := preload("res://src/core/astro/celestial_body.gd")
const KeplerOrbitScript := preload("res://src/core/astro/kepler_orbit.gd")
const SiteSpaceScript := preload("res://src/entities/site_space.gd")
const AsteroidFieldScript := preload("res://src/entities/asteroid_field.gd")
const PirateShipScript := preload("res://src/entities/pirate_ship.gd")
const ExobiologyFieldScript := preload("res://src/entities/exobiology_field.gd")
const CareerBuilderScript := preload("res://src/physics/career_builder.gd")

const SITE_BELT := "site_belt"
const SITE_SIGNAL := "site_signal"
const FIRE_GROUPS := ["PULSE", "MINING", "DISPLACEMENT", "SEISMIC"]
const MINING_RANGE_M := 500.0
const HULL_RADIUS_M := 9.0
const LIMPET_CAPACITY := 24
const LIMPET_PRICE := 80
const COLLECT_RANGE_M := 2500.0
const PIRATE_BOUNTY := 12000
const FREE_REFUEL_T := 4.0
const FUEL_PRICE := 50
const HATCH_CANISTERS := 2
const REACH_HULL_M := 10.0


class Fragment extends RefCounted:
	var id: int = 0
	var commodity: String = ""
	var stolen: bool = false
	## Raw mineral bound for the refinery rather than packed cargo.
	var raw: bool = true
	var position_d: Vector3dScript = null
	var claimed: bool = false
	var node: MeshInstance3D = null


var ledger: PlayerLedgerScript = null
var cargo: CargoHoldScript = null
var market: CommodityMarketScript = null
var outfit: OutfittingModelScript = null
var security: SecurityScanModelScript = null
var refinery: RefineryModelScript = null
var combat: ShipCombatModelScript = null
var fss: FssModelScript = null
var dss: DssModelScript = null
var exobiology: ExobiologyModelScript = null
var space: SiteSpaceScript = null
var field: AsteroidFieldScript = null
var pirate: PirateShipScript = null
var exo_field: ExobiologyFieldScript = null

var fire_group: int = 0
var charge_level: int = 0
var target_subsystem: String = ""
var limpet_stock: int = LIMPET_CAPACITY
var limpets: Array[LimpetModelScript] = []
var fragments: Array[Fragment] = []
var last_career_message: String = ""
var shots_hit: int = 0

var _fire_held: bool = false
var _fields: Dictionary = {}
var _markets: Dictionary = {}
var _exobiology_models: Dictionary = {}
var _fss_models: Dictionary = {}
var _site_id: String = ""
var _pirate_hostile: bool = false
var _next_fragment_id: int = 1
var _site_root: Node3D = null
var _limpet_nodes: Dictionary = {}
var _career_refs: Dictionary = {}
var _fragment_mat: StandardMaterial3D = null


func setup_stage6(
	p_field: AsteroidFieldScript,
	p_pirate: PirateShipScript,
	p_exo_field: ExobiologyFieldScript,
	p_site_root: Node3D,
	p_refs: Dictionary
) -> void:
	field = p_field
	pirate = p_pirate
	exo_field = p_exo_field
	_site_root = p_site_root
	_career_refs = p_refs
	_fragment_mat = StandardMaterial3D.new()
	_fragment_mat.albedo_color = Color(0.2, 0.85, 0.4)
	_fragment_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ledger = PlayerLedgerScript.new()
	cargo = CargoHoldScript.new()
	outfit = OutfittingModelScript.new()
	security = SecurityScanModelScript.new()
	refinery = RefineryModelScript.new()
	combat = ShipCombatModelScript.new()
	combat.hull_floor = 5.0
	dss = DssModelScript.new()
	space = SiteSpaceScript.new()
	outfit.changed.connect(func(_slot: String, _grade: int) -> void: apply_outfit())
	exo_field.specimen_sampled.connect(_on_specimen_sampled)
	_prepare_system(star_system)
	celestial_view.rebuild(star_system)
	_bind_career_system()
	apply_outfit()
	pirate.set_active(false)
	_refresh_telemetry_and_hud()


# --- System binding ------------------------------------------------------------------------------


## Adds the belt and signal sites every system offers.
func _prepare_system(system: StarSystemModelScript) -> void:
	if system.has_body(SITE_BELT) or system.has_body(SITE_SIGNAL):
		return
	var star := system.get_body(StarSystemModelScript.STAR)
	var host := ""
	for id in system.body_order:
		var body := system.get_body(id)
		if body.parent_id != star.body_id or body.radius_m <= 0.0:
			continue
		if host.is_empty() or (
			body.ring_outer_radii > 0.0 and system.get_body(host).ring_outer_radii <= 0.0
		):
			host = id
	if not host.is_empty():
		var parent := system.get_body(host)
		var radii := 1.75 if parent.ring_outer_radii > 0.0 else 3.0
		system.add_body(_make_site(
			SITE_BELT, "%s Belt" % parent.display_name, parent, parent.radius_m * radii, 0.6
		))
		system.nav_targets.append(SITE_BELT)
	var orbit_m := 0.5 * StarSystemModelScript.AU_M
	if system.has_body(StarSystemModelScript.STATION):
		orbit_m = system.get_body(StarSystemModelScript.STATION).orbit.semi_major_axis_m
	orbit_m = maxf(orbit_m, SystemBuilderScript.get_arrival_radius_m(star) * 2.0)
	system.add_body(_make_site(SITE_SIGNAL, "Unidentified Signal", star, orbit_m, 0.005))
	system.nav_targets.append(SITE_SIGNAL)


func _make_site(
	id: String, label: String, parent: CelestialBodyScript, orbit_m: float, anomaly: float
) -> CelestialBodyScript:
	var site := CelestialBodyScript.new()
	site.body_id = id
	site.display_name = label
	site.kind = "site"
	site.parent_id = parent.body_id
	site.color = Color(0.92, 0.48, 0.12)
	site.soi_radius_m = 1.0e6
	site.exclusion_altitude_m = 1.0e3
	site.drop_assist_range_m = 1.0e6
	site.orbit = KeplerOrbitScript.from_elements(orbit_m, 0.0, 0.0, 0.0, 0.0, anomaly, parent.gm)
	return site


func bind_system(system: StarSystemModelScript) -> void:
	super(system)
	if ledger != null:
		_bind_career_system()


func _bind_career_system() -> void:
	var index := galaxy.current_index
	_leave_site()
	if not _markets.has(index):
		_markets[index] = CommodityMarketScript.create(index)
	market = _markets[index]
	if not _fss_models.has(index):
		var f := FssModelScript.new()
		f.reset(star_system, index)
		_fss_models[index] = f
	fss = _fss_models[index]
	fss.active = false
	if not _fields.has(index):
		_fields[index] = AsteroidModelScript.create_field(hash([6006, index]), AsteroidFieldScript.COUNT)
	field.set_field(_fields[index])
	exo_field.clear()
	exobiology = null
	if star_system.has_body(MOON):
		if not _exobiology_models.has(index):
			_exobiology_models[index] = ExobiologyModelScript.create(
				star_system.get_body(MOON).radius_m, hash([index, "exo"])
			)
		exobiology = _exobiology_models[index]


# --- Queries -------------------------------------------------------------------------------------


func get_site_id() -> String:
	if docking_controller.is_docked() or is_fsd_moving():
		return ""
	var body := star_system.get_body(instance_frame.anchor_body_id)
	return body.body_id if body != null and body.kind == "site" else ""


func get_fire_group_name() -> String:
	return FIRE_GROUPS[fire_group]


func get_dss_key(body_id: String) -> String:
	return "%d:%s" % [galaxy.current_index, body_id]


func is_docked_at_station() -> bool:
	return docking_controller.is_docked()


func get_aimed_asteroid() -> AsteroidModelScript:
	if not field.active:
		return null
	return field.raycast(space.ship_rel_d, _get_heading_d(), MINING_RANGE_M)


func get_free_fragments() -> Array[Fragment]:
	var out: Array[Fragment] = []
	for f in fragments:
		if not f.claimed:
			out.append(f)
	return out


func get_extra_hud_rows(aboard: bool) -> PackedStringArray:
	var rows := super(aboard)
	if ledger == null:
		return rows
	rows.append("Career: %d cr | Cargo %s | Limpets %d%s%s" % [
		ledger.credits, cargo.format_summary(), limpet_stock,
		" | Vouchers %d" % ledger.get_voucher_total() if ledger.get_voucher_total() > 0 else "",
		" | FINES %d" % ledger.fines if ledger.fines > 0 else "",
	])
	rows.append("Weapons: %s | Cap %d%% | Shield %d | Hull %d%%%s" % [
		get_fire_group_name(), roundi(combat.capacitor / ShipCombatModelScript.CAPACITOR_MAX * 100.0),
		roundi(combat.shield), roundi(combat.get_hull_percent()), _get_target_text(),
	])
	if field.active:
		rows.append("Mining: %s | Hopper %d/%d%s" % [
			_get_mining_text(), refinery.hopper.size(), RefineryModelScript.HOPPER_CAPACITY,
			" HOLD FULL" if refinery.blocked else "",
		])
	if fss.active or is_supercruising() or not dss.in_flight.is_empty():
		rows.append("Scan: %s%s" % [fss.get_text(star_system), _get_dss_text()])
	var scan_text := security.get_text()
	if not scan_text.is_empty():
		rows.append("Security: %s" % scan_text)
	if not last_career_message.is_empty():
		rows.append(last_career_message)
	return rows


func _get_target_text() -> String:
	if not pirate.active:
		return ""
	var ai := pirate.ai
	return " | Pirate %s S%d H%d%%%s" % [
		ai.get_mode_name(), roundi(ai.combat.shield), roundi(ai.combat.get_hull_percent()),
		" [%s %d]" % [target_subsystem, roundi(float(ai.combat.subsystem[target_subsystem]))]
		if not target_subsystem.is_empty() else "",
	]


func _get_mining_text() -> String:
	var a := get_aimed_asteroid()
	if a == null:
		return "NO TARGET"
	var text := a.describe()
	if a.is_drilling():
		text += " | DRILL %.1f m%s" % [a.drill_depth_m, " IN WINDOW" if a.is_drill_in_window() else ""]
	if not a.charges.is_empty():
		text += " | CHARGES %.2f (%.1f-%.1f)" % [
			a.get_charge_total(), AsteroidModelScript.BAND_MIN, AsteroidModelScript.BAND_MAX
		]
	if fire_group == 3:
		text += " | LEVEL %d" % (charge_level + 1)
	return text


func _get_dss_text() -> String:
	var key := get_dss_key(nav_target_id)
	if not dss.surveys.has(key):
		return ""
	return " | DSS %s %d%%" % [
		star_system.get_body(nav_target_id).display_name, roundi(dss.get_coverage(key) * 100.0)
	]


# --- Commands ------------------------------------------------------------------------------------


func next_fire_group() -> void:
	fire_group = (fire_group + 1) % FIRE_GROUPS.size()
	_refresh_telemetry_and_hud()


func set_fire_held(held: bool) -> void:
	_fire_held = held


## Edge-triggered tools (displacement drill, seismic charge).
func fire_once() -> bool:
	if not combat_lockout.try_fire_weapon():
		return false
	var a := get_aimed_asteroid()
	if a == null:
		return false
	var ok := false
	if fire_group == 2:
		ok = a.begin_drill()
		last_career_message = "DRILL AWAY" if ok else "NO DEPOSIT"
	elif fire_group == 3:
		ok = a.place_charge(charge_level)
		last_career_message = "CHARGE SET" if ok else "NO FISSURE"
	return ok


## Detonates whatever is armed on the aimed (or drilling) rock.
func detonate() -> bool:
	for a in field.asteroids:
		if a.is_drilling():
			_spawn_fragments(a, a.detonate_drill())
			return true
	var rock := get_aimed_asteroid()
	if rock == null:
		return false
	var result := rock.detonate_charges()
	if result == AsteroidModelScript.CrackResult.NO_CHARGES:
		return false
	last_career_message = ["", "UNDERPOWERED", "CORE CRACKED", "ROCK SHATTERED"][result]
	_spawn_fragments(rock, rock.get_core_fragments(result))
	return true


func cycle_subsystem() -> void:
	if fire_group == 3:
		charge_level = (charge_level + 1) % 3
		return
	var names: Array = [""]
	names.append_array(ShipCombatModelScript.SUBSYSTEMS)
	target_subsystem = names[(names.find(target_subsystem) + 1) % names.size()]
	_refresh_telemetry_and_hud()


func launch_limpet(kind: int) -> bool:
	if get_site_id().is_empty():
		last_career_message = "NO LIMPET TARGET"
		return false
	if limpet_stock <= 0 or limpets.size() >= int(outfit.get_value("limpets")):
		last_career_message = "LIMPETS UNAVAILABLE"
		return false
	var l := LimpetModelScript.new(kind, space.ship_rel_d.duplicate())
	match kind:
		LimpetModelScript.Kind.PROSPECTOR:
			var a := get_aimed_asteroid()
			if a == null:
				last_career_message = "NO ROCK IN SIGHTS"
				return false
			l.target_id = a.index
		LimpetModelScript.Kind.HATCH_BREAKER:
			if not pirate.active or pirate.ai.combat.is_shield_up():
				last_career_message = "TARGET SHIELDS UP"
				return false
		LimpetModelScript.Kind.COLLECTOR:
			l.state = LimpetModelScript.State.IDLE
	limpet_stock -= 1
	limpets.append(l)
	return true


func toggle_fss() -> bool:
	if not is_supercruising() or is_in_hyperspace():
		fss.active = false
		last_career_message = "FSS NEEDS SUPERCRUISE"
		return false
	fss.active = not fss.active
	return fss.active


## Fires a mapping probe along the nose at the current nav target.
func launch_probe() -> bool:
	var body := star_system.get_body(nav_target_id)
	if body == null or body.radius_m <= 0.0 or not fss.is_resolved(nav_target_id) or body.body_id == StarSystemModelScript.STAR:
		last_career_message = "NO RESOLVED BODY TARGETED"
		return false
	var rel := get_ship_system_position_d().sub(star_system.get_position(nav_target_id))
	if rel.length() > body.radius_m * DssModelScript.MAX_RANGE_RADII:
		last_career_message = "OUT OF PROBE RANGE"
		return false
	var impact := DssModelScript.compute_impact(rel, _get_heading_d(), body.radius_m)
	if not dss.launch(get_dss_key(nav_target_id), impact):
		last_career_message = "PROBE WOULD MISS"
		return false
	last_career_message = ""
	return true


func sample_colony(genus: String, position_d: Vector3dScript) -> bool:
	if exobiology == null:
		return false
	var had := exobiology.completed.has(genus)
	var ok := exobiology.sample(genus, position_d)
	last_career_message = exobiology.last_message
	if ok and not had and exobiology.completed.has(genus):
		ledger.add_voucher("exobiology", ExobiologyModelScript.GENUS_VALUE)
	return ok


## Stores a carried loot item. Returns true when it was accepted.
func stow_loot(commodity: String) -> bool:
	if commodity == "data_core":
		pirate.boarding.core_taken = true
		ledger.add_voucher("bounty", pirate.boarding.CORE_BOUNTY)
		last_career_message = "DATA CORE SECURED"
		return true
	if cargo.add(commodity, 1, true) == 0:
		last_career_message = "CARGO HOLD FULL"
		return false
	pirate.boarding.canisters_taken += 1
	_sync_cargo()
	last_career_message = "%s STOWED" % CommodityMarketScript.get_display_name(commodity).to_upper()
	return true


func buy_limpets(count: int) -> int:
	var bought := 0
	for _i in range(count):
		if limpet_stock >= LIMPET_CAPACITY or not ledger.spend(LIMPET_PRICE, "limpet"):
			break
		limpet_stock += 1
		bought += 1
	return bought


func buy_fuel() -> float:
	if not docking_controller.is_docked():
		return 0.0
	var want := floori(fuel.capacity_t - fuel.fuel_t)
	var afford := mini(want, ledger.credits / FUEL_PRICE)
	if afford <= 0 or not ledger.spend(afford * FUEL_PRICE, "fuel"):
		return 0.0
	return fuel.add(afford)


## Applies every outfitting effect to the simulation and the visible Engineering bay.
func apply_outfit() -> void:
	fuel.drive_efficiency = outfit.get_value("fsd")
	corona.scoop_rating = outfit.get_value("scoop")
	combat.shield_max = outfit.get_value("shield")
	combat.shield = minf(combat.shield, combat.shield_max)
	cargo.capacity = int(outfit.get_value("cargo"))
	refinery.refine_time_s = outfit.get_refine_time_s()
	CareerBuilderScript.apply_outfit(_career_refs["outfit_displays"], outfit)
	_sync_cargo()


func sync_cargo() -> void:
	_sync_cargo()


func _sync_cargo() -> void:
	fuel.cargo_mass_t = float(cargo.get_total())
	CareerBuilderScript.apply_cargo(_career_refs["canisters"], cargo.get_total())


# --- Simulation ----------------------------------------------------------------------------------


func _finish_star_system_step(delta: float) -> void:
	super(delta)
	if ledger != null:
		_step_careers(delta)


func _step_docked_refuel(delta: float) -> void:
	if ledger == null:
		super(delta)
	elif fuel.fuel_t < FREE_REFUEL_T:
		fuel.add(minf(FuelModelScript.REFUEL_RATE_T_PER_S * delta, FREE_REFUEL_T - fuel.fuel_t))


func _step_careers(delta: float) -> void:
	_update_space()
	_update_site()
	combat.step(delta, ship_systems.power.get_pips(2))
	if docking_controller.is_docked():
		combat.repair_full()
	if not _site_id.is_empty():
		_guard_site_collision()
	_step_pirate(delta)
	if _fire_held:
		_fire(delta)
	for a in field.asteroids:
		a.step_drill(delta)
	_step_limpets(delta)
	if refinery.step(delta, cargo) > 0:
		_sync_cargo()
	_step_scanners(delta)
	_step_security(delta)
	_step_exobiology()
	market.step(delta)
	_pose_site_objects()


func _update_space() -> void:
	space.ship_rel_d = instance_frame.get_anchor_relative_origin(star_system).add(flight_model.position_d)
	space.ship_orientation = flight_model.orientation
	space.world_offset = world_offset


func _update_site() -> void:
	var site := get_site_id()
	if site == _site_id:
		return
	_leave_site()
	_site_id = site
	if site == SITE_BELT:
		field.set_active(true)
	elif site == SITE_SIGNAL:
		if pirate.needs_respawn():
			pirate.respawn()
		_pirate_hostile = false
		pirate.set_active(true)


func _leave_site() -> void:
	_site_id = ""
	if field != null:
		field.set_active(false)
	if pirate != null and pirate.active:
		_set_boarding_registered(false)
		pirate.set_active(false)
	for l in limpets:
		l.expire()
	limpets.clear()
	for key in _limpet_nodes:
		_limpet_nodes[key].queue_free()
	_limpet_nodes.clear()
	for f in fragments:
		f.node.queue_free()
	fragments.clear()


func _guard_site_collision() -> void:
	var hit := {}
	if field.active:
		hit = field.find_overlap(space.ship_rel_d, HULL_RADIUS_M)
	if pirate.active and hit.is_empty():
		var rel := space.ship_rel_d.sub(pirate.ai.flight.position_d)
		var d := rel.length()
		if d < HULL_RADIUS_M * 2.0 and d > 1e-3:
			hit = {"normal": rel.mul_scalar(1.0 / d), "depth": HULL_RADIUS_M * 2.0 - d}
	if hit.is_empty():
		return
	var normal: Vector3dScript = hit["normal"]
	flight_model.position_d = flight_model.position_d.add(normal.mul_scalar(hit["depth"]))
	flight_model.apply_collision_impulse(normal.to_vector3(), Vector3.ZERO, 0.2)
	_update_space()


func _step_pirate(delta: float) -> void:
	if not pirate.active:
		return
	var was_disabled := pirate.ai.mode == PirateAiModelScript.Mode.DISABLED
	var damage := pirate.step_ai(delta, space.ship_rel_d, _pirate_hostile)
	if damage > 0.0:
		take_damage(damage)
	if not was_disabled and pirate.ai.mode == PirateAiModelScript.Mode.DISABLED and not pirate.bounty_paid:
		pirate.bounty_paid = true
		ledger.add_voucher("bounty", PIRATE_BOUNTY)
		last_career_message = "PIRATE DISABLED: BOUNTY %d" % PIRATE_BOUNTY
	if pirate.ai.mode == PirateAiModelScript.Mode.GONE:
		pirate.visible = false
	_set_boarding_registered(pirate.ai.is_boardable())
	if pirate.ai.is_boardable():
		pirate.step_boarding(delta, pilot_player if not _pilot_seated else null)


func take_damage(amount: float) -> void:
	var hull_hit := combat.apply_damage(amount)
	if hull_hit > 0.0:
		ship_systems.damage_module("power_conduit", hull_hit * 0.004)
	if combat.hull <= combat.hull_floor:
		pirate.ai.break_off()


func _set_boarding_registered(on: bool) -> void:
	var registered := grid_manager.get_grid_node(PirateShipScript.BOARDING_GRID_ID) != null
	if on == registered:
		return
	if on:
		grid_manager.register_grid_node(pirate, _system_grid)
		return
	if grid_manager.get_active_grid_id() == PirateShipScript.BOARDING_GRID_ID:
		grid_manager.set_active_grid("SystemFrame")
	grid_manager.unregister_grid_node(PirateShipScript.BOARDING_GRID_ID)


func _fire(delta: float) -> void:
	if fire_group > 1 or _site_id.is_empty() or not combat_lockout.can_fire_weapons():
		return
	if fire_group == 1:
		var a := get_aimed_asteroid()
		if a != null and combat.capacitor > 0.5:
			combat.capacitor -= 2.0 * delta
			ship_systems.external_heat_w += 40000.0
			_spawn_fragments(a, a.apply_laser(delta, outfit.get_value("mining_laser")))
		return
	if not combat.try_shot():
		return
	ship_systems.external_heat_w += ShipCombatModelScript.SHOT_HEAT_J / maxf(delta, 1e-4)
	if not pirate.active:
		return
	_pirate_hostile = true
	var to_target := pirate.ai.flight.position_d.to_local_vector3(space.ship_rel_d)
	if ShipCombatModelScript.is_in_arc(
		_get_heading_d().to_vector3(), to_target, PirateAiModelScript.HULL_RADIUS_M
	):
		shots_hit += 1
		pirate.ai.combat.apply_damage(
			ShipCombatModelScript.PULSE_DAMAGE * outfit.get_value("laser"), target_subsystem
		)


func _spawn_fragments(a: AsteroidModelScript, minerals: Array[String]) -> void:
	for k in range(minerals.size()):
		# Toward the ship so collectors have a clear line, fanned out around the rock.
		var out := space.ship_rel_d.sub(a.position_d).normalized()
		var side := Vector3dScript.new(0.0, 1.0, 0.0).cross(out).normalized()
		var angle := (fragments.size() % 9 - 4) * 0.12
		var dir := out.mul_scalar(cos(angle)).add(side.mul_scalar(sin(angle)))
		_add_fragment(minerals[k], a.position_d.add(dir.mul_scalar(a.radius_m + 8.0)), true, false)


func _add_fragment(commodity: String, pos: Vector3dScript, raw: bool, stolen: bool) -> Fragment:
	var f := Fragment.new()
	f.id = _next_fragment_id
	_next_fragment_id += 1
	f.commodity = commodity
	f.raw = raw
	f.stolen = stolen
	f.position_d = pos
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * (1.2 if raw else 1.6)
	mesh.material = _fragment_mat
	f.node = MeshInstance3D.new()
	f.node.name = "Fragment_%d" % f.id
	f.node.mesh = mesh
	_site_root.add_child(f.node)
	fragments.append(f)
	return f


func _find_fragment(id: int) -> Fragment:
	for f in fragments:
		if f.id == id:
			return f
	return null


func _step_limpets(delta: float) -> void:
	for l in limpets:
		match l.kind:
			LimpetModelScript.Kind.PROSPECTOR:
				var a := field.asteroids[l.target_id]
				if l.step(delta, a.position_d, a.radius_m) == LimpetModelScript.LimpetEvent.REACHED_TARGET:
					a.prospected = true
					last_career_message = "PROSPECTED: %s" % a.describe()
			LimpetModelScript.Kind.HATCH_BREAKER:
				if l.step(delta, pirate.ai.flight.position_d, REACH_HULL_M) == LimpetModelScript.LimpetEvent.FINISHED and l.work_s > 0.0:
					_break_hatch()
			LimpetModelScript.Kind.COLLECTOR:
				_step_collector(l, delta)
	var alive: Array[LimpetModelScript] = []
	for l in limpets:
		if l.is_active():
			alive.append(l)
		elif l.kind == LimpetModelScript.Kind.COLLECTOR:
			var f := _find_fragment(l.target_id)
			if f != null:
				f.claimed = false
	limpets = alive


func _step_collector(l: LimpetModelScript, delta: float) -> void:
	if l.state == LimpetModelScript.State.IDLE:
		var next := _pick_fragment()
		if next != null:
			next.claimed = true
			l.assign(next.id)
	var frag := _find_fragment(l.target_id)
	if l.state != LimpetModelScript.State.IDLE and frag == null:
		l.state = LimpetModelScript.State.IDLE
		return
	var returning := l.state == LimpetModelScript.State.RETURNING
	var goal := space.ship_rel_d if returning or frag == null else frag.position_d
	var event := l.step(delta, goal, REACH_HULL_M if returning else LimpetModelScript.REACH_M)
	if returning and frag != null:
		frag.position_d = l.position_d.duplicate()
	if event != LimpetModelScript.LimpetEvent.DELIVERED:
		return
	var accepted := (
		refinery.accept(frag.commodity) if frag.raw else cargo.add(frag.commodity, 1, frag.stolen) > 0
	)
	if accepted:
		frag.node.queue_free()
		fragments.erase(frag)
		_sync_cargo()
	else:
		frag.claimed = false
		last_career_message = "HOPPER FULL" if frag.raw else "CARGO HOLD FULL"
	l.target_id = -1


## Nearest free fragment the ship has room for.
func _pick_fragment() -> Fragment:
	var best: Fragment = null
	var best_d := COLLECT_RANGE_M
	for f in get_free_fragments():
		if (f.raw and refinery.get_free() <= 0) or (not f.raw and cargo.get_free() <= 0):
			continue
		var d := f.position_d.distance_to(space.ship_rel_d)
		if d < best_d:
			best = f
			best_d = d
	return best


func _break_hatch() -> void:
	pirate.ai.combat.subsystem["hatch"] = 0.0
	last_career_message = "CARGO HATCH BREACHED"
	for k in range(HATCH_CANISTERS):
		var offset := Vector3((k * 2 - 1) * 12.0, -14.0, 0.0)
		_add_fragment(
			"reactor_parts" if k == 0 else "medical_gel",
			pirate.ai.flight.position_d.add(Vector3dScript.from_vector3(offset)), false, true
		)


func _step_scanners(delta: float) -> void:
	if fss.active and (not is_supercruising() or is_in_hyperspace()):
		fss.active = false
	if fss.active and supercruise.throttle <= FssModelScript.MAX_THROTTLE + 1e-6:
		var heading := _get_heading_d()
		var ship := get_ship_system_position_d()
		var cosines := {}
		for id in fss.get_unresolved():
			cosines[id] = star_system.get_position(id).sub(ship).normalized().dot(heading)
		var got := fss.step(delta, cosines)
		if not got.is_empty():
			ledger.add_voucher("exploration", FssModelScript.BODY_VALUE)
			last_career_message = "RESOLVED %s" % star_system.get_body(got).display_name
	for key in dss.step(delta):
		ledger.add_voucher("exploration", dss.get_value(key))
		last_career_message = "MAPPED %s" % key
		if key == get_dss_key(MOON) and exobiology != null:
			last_career_message = "MAPPED: %d BIOLOGICAL HOTSPOTS" % exobiology.hotspots.size()


func _step_security(delta: float) -> void:
	var in_zone := (
		star_system.has_body(StarSystemModelScript.STATION)
		and docking_controller.is_free_flying()
		and not is_fsd_moving()
		and flight_model.position_d.distance_to(station_origin_d) < SecurityScanModelScript.ZONE_M
	)
	var result := security.step(
		delta, in_zone, get_ship_heat_percent(), ship_systems.silent_running, cargo, ledger
	)
	if result == SecurityScanModelScript.ScanResult.CAUGHT:
		last_career_message = security.last_message
		_sync_cargo()


func _step_exobiology() -> void:
	if exobiology == null or not is_landed() or not dss.is_mapped(get_dss_key(MOON)):
		if not exo_field.get_specimens().is_empty():
			exo_field.clear()
		return
	exo_field.update_focus(
		world_to_moon_d(pilot_player.global_position), exobiology, terrain, _site_d, _site_basis
	)


func _on_specimen_sampled(genus: String, position_d: Vector3dScript) -> void:
	sample_colony(genus, position_d)


func _pose_site_objects() -> void:
	field.update_pose(space)
	pirate.update_pose(space)
	for f in fragments:
		f.node.global_position = space.to_world(f.position_d)
	for key in _limpet_nodes.keys():
		if not limpets.has(key):
			_limpet_nodes[key].queue_free()
			_limpet_nodes.erase(key)
	for l in limpets:
		if not _limpet_nodes.has(l):
			var mesh := SphereMesh.new()
			mesh.radius = 0.4
			mesh.height = 0.8
			mesh.material = _fragment_mat
			var node := MeshInstance3D.new()
			node.mesh = mesh
			_site_root.add_child(node)
			_limpet_nodes[l] = node
		_limpet_nodes[l].global_position = space.to_world(l.position_d)


func _update_nav_mfd() -> void:
	super()
	if ledger == null:
		return
	var label := _career_refs["career_mfd"] as Label3D
	label.text = "%d cr\nCARGO %s\n%s  CAP %d\nSHD %d  HULL %d%%\n%s" % [
		ledger.credits, cargo.format_summary(), get_fire_group_name(), roundi(combat.capacitor),
		roundi(combat.shield), roundi(combat.get_hull_percent()), last_career_message,
	]


# --- Station services ----------------------------------------------------------------------------


func get_market_rows() -> Array:
	var rows: Array = []
	if not docking_controller.is_docked():
		return [{"label": "DOCK YOUR SHIP TO TRADE", "action": Callable()}]
	for row in cargo.get_manifest():
		var id: String = row[0]
		var stolen: bool = row[2]
		var price := market.get_sell_price(id, stolen)
		rows.append({
			"label": "SELL %s%s x%d @ %d%s" % [
				CommodityMarketScript.get_display_name(id), " (stolen)" if stolen else "", row[1], price,
				"" if price > 0 else " (NO BUYER)",
			],
			"action": _sell_one.bind(id, stolen),
		})
	for id in CommodityMarketScript.COMMODITIES:
		if market.get_stock(id) > 0:
			rows.append({
				"label": "BUY %s @ %d (stock %d)" % [
					CommodityMarketScript.get_display_name(id), market.get_buy_price(id), market.get_stock(id)
				],
				"action": _buy_one.bind(id),
			})
	rows.append({"label": "BUY Limpet Drones x4 @ %d" % (LIMPET_PRICE * 4), "action": _buy_limpet_pack})
	return rows


func get_outfitting_rows() -> Array:
	if not docking_controller.is_docked():
		return [{"label": "DOCK YOUR SHIP FOR OUTFITTING", "action": Callable()}]
	var rows: Array = []
	for slot in OutfittingModelScript.SLOT_ORDER:
		for grade in range(1, OutfittingModelScript.MAX_GRADE + 1):
			if grade == outfit.get_grade(slot):
				continue
			var net := outfit.get_net_cost(slot, grade)
			rows.append({
				"label": "%s %s %s %d cr (fitted %s)" % [
					"BUY" if grade > outfit.get_grade(slot) else "SELL DOWN TO",
					outfit.describe(slot, grade), "for" if net >= 0 else "refund", absi(net),
					outfit.describe(slot),
				],
				"action": _fit.bind(slot, grade),
			})
	return rows


func get_contact_rows() -> Array:
	var rows: Array = []
	for kind in PlayerLedgerScript.VOUCHER_KINDS:
		rows.append({
			"label": "REDEEM %s vouchers: %d cr" % [kind, int(ledger.vouchers[kind])],
			"action": _redeem.bind(kind),
		})
	rows.append({"label": "PAY FINES: %d cr" % ledger.fines, "action": _pay_fines})
	return rows


func _sell_one(id: String, stolen: bool) -> String:
	var price := market.get_sell_price(id, stolen)
	var sold := market.sell(id, 1, cargo, ledger, stolen)
	_sync_cargo()
	return "SOLD for %d" % price if sold > 0 else "NO BUYER"


func _buy_one(id: String) -> String:
	var price := market.get_buy_price(id)
	var bought := market.buy(id, 1, cargo, ledger)
	_sync_cargo()
	return "BOUGHT for %d" % price if bought > 0 else "CANNOT BUY"


func _buy_limpet_pack() -> String:
	return "BOUGHT %d LIMPETS" % buy_limpets(4)


func _fit(slot: String, grade: int) -> String:
	outfit.set_grade(slot, grade, ledger, cargo.get_total())
	return outfit.last_message


func _redeem(kind: String) -> String:
	return "REDEEMED %d" % ledger.redeem(kind)


func _pay_fines() -> String:
	return "PAID %d" % ledger.pay_fines()
