class_name CareerPlayerController
extends "res://src/entities/galaxy_player_controller.gd"
## Stage 6 player: ship career controls, station terminals, sidearm, airlock cutting, and carrying loot.

const ShuttleCareerControllerScript := preload("res://src/entities/shuttle_career_controller.gd")
const StationServicesScript := preload("res://src/ui/station_services.gd")
const LimpetModelScript := preload("res://src/core/careers/limpet_model.gd")
const BoardingModelScript := preload("res://src/core/careers/boarding_model.gd")
const FssModelScript := preload("res://src/core/careers/fss_model.gd")

const LAYER_SITE_OBJECT := 1024
const CUT_RANGE_M := 2.5
const CARRY_OFFSET := Vector3(0.0, -0.4, -0.95)
const SERVICE_RANGE_M := 4.0
const BOARDING_GRID_ID := "BoardingGrid"

var career: ShuttleCareerControllerScript = null
var services: StationServicesScript = null
var carried: StaticBody3D = null
var sidearm_shots: int = 0

var _service_console: Node3D = null


func _init() -> void:
	super()
	_world_mask |= LAYER_SITE_OBJECT
	collision_mask = _world_mask


func setup_stage6(p_career: ShuttleCareerControllerScript, p_services: StationServicesScript) -> void:
	career = p_career
	services = p_services
	_push_hud_snapshot()


func _physics_process(delta: float) -> void:
	super(delta)
	if career == null or delta <= 0.0:
		return
	if carried != null and carried.get_parent() != camera_3d:
		# The pirate respawned and reclaimed it.
		carried = null
	if seat_transition.is_standing():
		career.set_fire_held(false)
		_step_services()
		_step_cutter(delta)
		if Input.is_action_just_pressed("fire_primary"):
			fire_sidearm()
		if career.pirate.boarding.is_incapacitated():
			velocity *= 0.9
			drop_carried()


# --- Ship controls -------------------------------------------------------------------------------


func _handle_seated_flight_inputs(delta: float) -> void:
	super(delta)
	if career == null or is_map_open() or not seat_transition.is_seated():
		return
	career.set_fire_held(Input.is_action_pressed("fire_primary"))
	if Input.is_action_just_pressed("fire_primary"):
		career.fire_once()
	if Input.is_action_just_pressed("fire_group_next"):
		career.next_fire_group()
	if Input.is_action_just_pressed("limpet_prospector"):
		career.launch_limpet(LimpetModelScript.Kind.PROSPECTOR)
	if Input.is_action_just_pressed("limpet_collector"):
		career.launch_limpet(LimpetModelScript.Kind.COLLECTOR)
	if Input.is_action_just_pressed("limpet_hatch_breaker"):
		career.launch_limpet(LimpetModelScript.Kind.HATCH_BREAKER)
	if Input.is_action_just_pressed("detonate_charge"):
		career.detonate()
	if Input.is_action_just_pressed("cycle_subsystem"):
		career.cycle_subsystem()
	if Input.is_action_just_pressed("toggle_fss"):
		career.toggle_fss()
	if Input.is_action_just_pressed("launch_probe"):
		career.launch_probe()
	if Input.is_action_just_pressed("target_lock") and career.pirate.active:
		career.try_acquire_target_lock("PIRATE")
	if career.fss.active:
		career.fss.tune(Input.get_axis("move_left", "move_right") * FssModelScript.TUNE_RATE * delta)
	if debug_hud != null and not career.get_vanity_camera().is_vanity_active() and not career.get_site_id().is_empty():
		debug_hud.set_interaction_prompt(
			debug_hud.get_prompt_text() + "\n[J] Fire | [;] Group | [5/6/7] Limpets | [0] Detonate | [/] Subsystem"
		)


# --- Station terminals ---------------------------------------------------------------------------


func open_service(id: String, console: Node3D) -> void:
	if services.is_open() and services.service == id:
		services.close()
		return
	_service_console = console
	match id:
		"market":
			services.open(id, career.get_market_rows)
		"outfitting":
			services.open(id, career.get_outfitting_rows)
		"contacts":
			services.open(id, career.get_contact_rows)
		"refuel":
			var added := career.buy_fuel()
			career.last_career_message = "REFUELLED %.0f t" % added


func _step_services() -> void:
	if services == null or not services.is_open():
		return
	if _service_console == null or global_position.distance_to(_service_console.global_position) > SERVICE_RANGE_M:
		services.close()
		return
	if Input.is_action_just_pressed("flight_pitch_up"):
		services.move_selection(-1)
	if Input.is_action_just_pressed("flight_pitch_down"):
		services.move_selection(1)
	if Input.is_action_just_pressed("services_confirm"):
		services.confirm()


# --- Boarding ------------------------------------------------------------------------------------


func fire_sidearm() -> bool:
	if carried != null or is_seated() or not career.pirate.active:
		return false
	var hit := _camera_ray(BoardingModelScript.SIDEARM_RANGE_M, LAYER_SITE_OBJECT | 2)
	var hits_guard: bool = not hit.is_empty() and (hit["collider"] as Node).is_in_group("hostile_npc")
	var fired := career.pirate.boarding.fire_sidearm(hits_guard)
	if fired:
		sidearm_shots += 1
	return fired


## Cuts while the Arc Welder is firing at a sealed airlock door.
func _step_cutter(delta: float) -> void:
	if _arc_welder == null or not _arc_welder.is_firing():
		return
	var hit := _camera_ray(CUT_RANGE_M, LAYER_SITE_OBJECT)
	if not hit.is_empty() and (hit["collider"] as Node).is_in_group("cuttable_door"):
		career.pirate.boarding.cut(delta)


func _camera_ray(range_m: float, mask: int) -> Dictionary:
	var from := camera_3d.global_position
	var params := PhysicsRayQueryParameters3D.create(
		from, from - camera_3d.global_basis.z * range_m, mask, [get_rid()]
	)
	return get_world_3d().direct_space_state.intersect_ray(params)


## Takes a physical loot item in hand.
func pick_up(item: StaticBody3D) -> bool:
	if carried != null or career.pirate.boarding.is_incapacitated():
		return false
	carried = item
	(item.get_node("ConsoleCollider") as CollisionShape3D).disabled = true
	item.get_parent().remove_child(item)
	camera_3d.add_child(item)
	item.transform = Transform3D(Basis.IDENTITY, CARRY_OFFSET)
	return true


func drop_carried() -> void:
	if carried == null:
		return
	var item := carried
	carried = null
	var world := item.global_transform
	camera_3d.remove_child(item)
	(career.pirate.refs["hull"] as Node3D).add_child(item)
	item.global_transform = world
	(item.get_node("ConsoleCollider") as CollisionShape3D).disabled = false


## Hands the carried item to the Cargo Hold.
func stow_carried() -> bool:
	if carried == null or not career.stow_loot(String(carried.get_meta("commodity"))):
		return false
	var item := carried
	carried = null
	camera_3d.remove_child(item)
	(career.pirate.refs["hull"] as Node3D).add_child(item)
	item.visible = false
	return true


func _decorate_snapshot(snap: DebugHudSnapshotScript) -> void:
	super(snap)
	if career == null or snap.locomotion_mode == "PILOT_SEATED":
		return
	if not career.pirate.active and carried == null:
		return
	var b := career.pirate.boarding
	snap.extra_rows.append("Suit: %d%% | Airlock %s %d%% | Guard %s%s%s" % [
		roundi(b.suit), b.get_door_name(), roundi(b.cut_progress * 100.0),
		"DOWN" if b.is_guard_down() else "ACTIVE",
		" | CARRYING %s" % carried.name if carried != null else "",
		" | COMMANDEERED" if b.is_commandeered() else "",
	])
