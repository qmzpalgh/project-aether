class_name FleetPlayerController
extends "res://src/entities/career_player_controller.gd"
## Stage 7 player: shipyard and crew terminals, Debug HUD toggle, and save / load keys.

const ShuttleFleetControllerScript := preload("res://src/entities/shuttle_fleet_controller.gd")

var fleet: ShuttleFleetControllerScript = null


func setup_stage7(p_fleet: ShuttleFleetControllerScript) -> void:
	fleet = p_fleet
	_push_hud_snapshot()


func _physics_process(delta: float) -> void:
	super(delta)
	if fleet == null:
		return
	if Input.is_action_just_pressed("toggle_debug_hud"):
		debug_hud.toggle_panel()
	if Input.is_action_just_pressed("quick_save"):
		fleet.save_game()
	if Input.is_action_just_pressed("quick_load"):
		fleet.load_game()


func open_service(id: String, console: Node3D) -> void:
	if fleet == null or (id != "shipyard" and id != "crew"):
		super(id, console)
		return
	if services.is_open() and services.service == id:
		services.close()
		return
	_service_console = console
	services.open(id, fleet.get_shipyard_rows if id == "shipyard" else fleet.get_crew_rows)
