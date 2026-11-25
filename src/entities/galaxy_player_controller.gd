class_name GalaxyPlayerController
extends "res://src/entities/surface_player_controller.gd"
## Stage 5 player: galaxy map and hyperspace controls plus fuel / jump HUD rows.

const GalaxyMapScript := preload("res://src/ui/galaxy_map.gd")
const ShuttleGalaxyControllerScript := preload("res://src/entities/shuttle_galaxy_controller.gd")

const MAP_ORBIT_RATE := 1.6

var galaxy_map: GalaxyMapScript = null
var galaxy_shuttle: ShuttleGalaxyControllerScript = null


func setup_stage5(p_shuttle: ShuttleGalaxyControllerScript, p_map: GalaxyMapScript) -> void:
	galaxy_shuttle = p_shuttle
	galaxy_map = p_map
	_push_hud_snapshot()


func is_map_open() -> bool:
	return galaxy_map != null and galaxy_map.is_open()


func toggle_galaxy_map() -> bool:
	if galaxy_map == null or not is_seated() or _in_srv:
		return false
	var open := galaxy_map.toggle(galaxy_shuttle.fuel.get_max_range())
	_set_map_mouse(open)
	if open:
		surface_shuttle.set_player_flight_input(Vector3.ZERO, Vector3.ZERO)
	return open


func exit_pilot_seat() -> bool:
	if is_map_open():
		toggle_galaxy_map()
	return super()


func _handle_seated_flight_inputs(delta: float) -> void:
	if galaxy_shuttle == null:
		super(delta)
		return
	if Input.is_action_just_pressed("toggle_galaxy_map"):
		toggle_galaxy_map()
	if is_map_open():
		_handle_map_inputs(delta)
		return
	super(delta)
	if not seat_transition.is_seated():
		return
	if Input.is_action_just_pressed("hyperspace_jump"):
		galaxy_shuttle.toggle_hyperspace_jump()
	if debug_hud != null and not galaxy_shuttle.get_vanity_camera().is_vanity_active():
		debug_hud.set_interaction_prompt(debug_hud.get_prompt_text() + " | [U] Map | [H] Jump")


func _handle_map_inputs(delta: float) -> void:
	galaxy_shuttle.set_player_flight_input(Vector3.ZERO, Vector3.ZERO)
	if Input.is_action_just_pressed("cycle_nav_target"):
		galaxy_map.cycle_selection(1)
	if Input.is_action_just_pressed("vanity_camera_prev"):
		galaxy_map.cycle_selection(-1)
	if Input.is_action_just_pressed("galaxy_map_plot"):
		galaxy_map.plot_selected()
	galaxy_map.orbit(
		Input.get_axis("flight_yaw_left", "flight_yaw_right") * MAP_ORBIT_RATE * delta,
		Input.get_axis("flight_pitch_down", "flight_pitch_up") * MAP_ORBIT_RATE * delta,
		exp(Input.get_axis("move_forward", "move_backward") * 1.5 * delta)
	)
	if debug_hud != null:
		debug_hud.set_interaction_prompt("[Enter] Plot route | [U] Close map")


func _set_map_mouse(open: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if is_map_open():
		return
	super(event)


func _decorate_snapshot(snap: DebugHudSnapshotScript) -> void:
	super(snap)
	if galaxy_shuttle == null:
		return
	var aboard := snap.grid_id == SHUTTLE_GRID_ID
	if aboard:
		snap.extra_rows.append_array(galaxy_shuttle.get_extra_hud_rows(aboard))
