class_name Stage5Galaxy
extends "res://src/physics/stage4b_surface.gd"
## Root controller for Stage 5: the Stage 4b scene inside a procedural 50-star cluster with hyperspace.

const GalaxyModelScript := preload("res://src/core/galaxy/galaxy_model.gd")
const GalaxyMapScript := preload("res://src/ui/galaxy_map.gd")
const HyperspaceViewScript := preload("res://src/entities/hyperspace_view.gd")
const ShuttleGalaxyControllerScript := preload("res://src/entities/shuttle_galaxy_controller.gd")
const GalaxyPlayerControllerScript := preload("res://src/entities/galaxy_player_controller.gd")

var galaxy: GalaxyModelScript = null
var galaxy_map: GalaxyMapScript = null
var hyperspace_view: HyperspaceViewScript = null


func _ready() -> void:
	build_stage3()
	build_stage4a()
	build_stage4b()
	build_stage5()


func build_stage5() -> void:
	if galaxy != null:
		return
	galaxy = GalaxyModelScript.create()
	hyperspace_view = _get_or_create_node("HyperspaceView", HyperspaceViewScript, self) as HyperspaceViewScript
	galaxy_map = _get_or_create_node("GalaxyMap", GalaxyMapScript, self) as GalaxyMapScript
	galaxy_map.setup(galaxy)

	var cockpit := shuttle_grid.get_node("ShuttleHull/Room_Cockpit") as Node3D
	var mfd := ShuttleBuilderScript._add_label(
		cockpit, "CockpitFuelMfdLabel", Vector3(0.95, 1.12, -8.95), "FUEL MFD", 22, Vector3(0.1, -0.35, 0.0)
	)
	mfd.pixel_size = 0.0016
	mfd.modulate = Color(0.86, 0.78, 1.0)
	mfd.outline_size = 4

	var galaxy_shuttle := shuttle_controller as ShuttleGalaxyControllerScript
	galaxy_shuttle.setup_stage5(galaxy, hyperspace_view, mfd)
	var galaxy_player := player as GalaxyPlayerControllerScript
	galaxy_player.setup_stage5(galaxy_shuttle, galaxy_map)
	galaxy_map.route_requested.connect(func(index: int) -> void: galaxy_shuttle.plot_route(index))
	galaxy_shuttle.system_changed.connect(func(_index: int) -> void: galaxy_map.refresh())
