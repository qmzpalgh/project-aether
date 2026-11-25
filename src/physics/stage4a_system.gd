class_name Stage4aSystem
extends "res://src/physics/stage3_systems.gd"
## Root controller for Stage 4a: the Stage 3 scene placed in a 64-bit star system with Supercruise.

const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")
const CelestialViewScript := preload("res://src/entities/celestial_view.gd")

var star_system: StarSystemModelScript = null
var celestial_view: CelestialViewScript = null


func _ready() -> void:
	build_stage3()
	build_stage4a()


## Adds the star system, celestial projections, and Supercruise wiring on top of Stage 3.
func build_stage4a() -> void:
	if star_system != null:
		return
	star_system = StarSystemModelScript.create_reference_system()

	celestial_view = _get_or_create_node("CelestialView", CelestialViewScript, self) as CelestialViewScript
	celestial_view.setup(star_system)

	# The Stage 1 marker boxes are superseded by the CelestialView star field.
	shuttle_controller.star_ring = null
	if star_ring != null:
		star_ring.queue_free()
		star_ring = null

	var nav_mfd := ShuttleBuilderScript.add_nav_mfd(shuttle_grid)
	shuttle_controller.setup_stage4a(star_system, celestial_view, system_grid, nav_mfd)
	player.setup_stage4a()
	player.camera_3d.far = CelestialViewScript.CAMERA_FAR_M
	player.camera_3d.near = CelestialViewScript.CAMERA_NEAR_M
	vanity_camera.camera_3d.far = CelestialViewScript.CAMERA_FAR_M
	vanity_camera.camera_3d.near = CelestialViewScript.CAMERA_NEAR_M
