class_name Stage6Careers
extends "res://src/physics/stage5_galaxy.gd"
## Root controller for Stage 6: the Stage 5 galaxy plus the four sandbox careers.

const CareerBuilderScript := preload("res://src/physics/career_builder.gd")
const AsteroidFieldScript := preload("res://src/entities/asteroid_field.gd")
const PirateShipScript := preload("res://src/entities/pirate_ship.gd")
const ExobiologyFieldScript := preload("res://src/entities/exobiology_field.gd")
const StationServicesScript := preload("res://src/ui/station_services.gd")
const ShuttleCareerControllerScript := preload("res://src/entities/shuttle_career_controller.gd")
const CareerPlayerControllerScript := preload("res://src/entities/career_player_controller.gd")

var services: StationServicesScript = null
var pirate: PirateShipScript = null
var asteroid_field: AsteroidFieldScript = null
var exobiology_field: ExobiologyFieldScript = null
var service_consoles: Dictionary = {}


func _ready() -> void:
	build_stage3()
	build_stage4a()
	build_stage4b()
	build_stage5()
	build_stage6()


func build_stage6() -> void:
	if services != null:
		return
	var refs := CareerBuilderScript.build_ship(shuttle_grid)
	service_consoles = CareerBuilderScript.build_services(station_grid)
	services = _get_or_create_node("StationServices", StationServicesScript, self) as StationServicesScript
	asteroid_field = _get_or_create_node("AsteroidField", AsteroidFieldScript, self) as AsteroidFieldScript
	pirate = _get_or_create_node("PirateShip", PirateShipScript, self) as PirateShipScript
	pirate.setup()
	exobiology_field = _get_or_create_node("ExobiologyField", ExobiologyFieldScript, planet_grid) as ExobiologyFieldScript
	var site_root := Node3D.new()
	site_root.name = "SiteObjects"
	add_child(site_root)

	var career := shuttle_controller as ShuttleCareerControllerScript
	career.setup_stage6(asteroid_field, pirate, exobiology_field, site_root, refs)
	var career_player := player as CareerPlayerControllerScript
	career_player.setup_stage6(career, services)

	for id in service_consoles:
		var console: Node3D = service_consoles[id]
		console.interacted.connect(
			func(_actor: Node) -> void: career_player.open_service(id, console)
		)
	(refs["stow_console"] as Node).interacted.connect(
		func(_actor: Node) -> void: career_player.stow_carried()
	)
	for item in pirate.refs["loot"]:
		item.interacted.connect(func(_actor: Node) -> void: career_player.pick_up(item))
