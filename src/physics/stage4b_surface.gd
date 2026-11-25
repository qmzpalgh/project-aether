class_name Stage4bSurface
extends "res://src/physics/stage4a_system.gd"
## Root controller for Stage 4b: the Stage 4a star system with a landable 0.3 g moon and a deployable SRV.

const PlanetTerrainScript := preload("res://src/core/astro/planet_terrain.gd")
const PlanetTerrainViewScript := preload("res://src/physics/planet_terrain_view.gd")
const PlanetCollisionScript := preload("res://src/physics/planet_collision.gd")
const ShuttleSurfaceBuilderScript := preload("res://src/physics/shuttle_surface_builder.gd")
const SrvBuilderScript := preload("res://src/physics/srv_builder.gd")
const SrvControllerScript := preload("res://src/entities/srv_controller.gd")
const ShuttleSurfaceControllerScript := preload("res://src/entities/shuttle_surface_controller.gd")
const SurfacePlayerControllerScript := preload("res://src/entities/surface_player_controller.gd")

var terrain: PlanetTerrainScript = null
var terrain_view: PlanetTerrainViewScript = null
var planet_grid: PhysicsGridNodeScript = null
var planet_collision: PlanetCollisionScript = null
var srv_grid: PhysicsGridNodeScript = null
var srv_controller: SrvControllerScript = null


func _ready() -> void:
	build_stage3()
	build_stage4a()
	build_stage4b()


func build_stage4b() -> void:
	if terrain != null:
		return
	var moon := star_system.get_body(StarSystemModelScript.MOON)
	terrain = PlanetTerrainScript.create(moon.radius_m)
	terrain_view = _get_or_create_node("PlanetTerrainView", PlanetTerrainViewScript, self) as PlanetTerrainViewScript
	terrain_view.setup(terrain)

	planet_grid = _get_or_create_node("PlanetGrid", PhysicsGridNodeScript, self) as PhysicsGridNodeScript
	planet_grid.create_bounds_area = false
	planet_grid.configure(
		"PlanetGrid",
		5,
		Vector3.ZERO,
		Vector3.ONE * ShuttleSurfaceControllerScript.PLANET_GRID_HALF_EXTENT_M
	)
	planet_collision = _get_or_create_node("PlanetCollision", PlanetCollisionScript, planet_grid) as PlanetCollisionScript
	planet_collision.setup(terrain)

	var surface_refs: Dictionary = ShuttleSurfaceBuilderScript.build(shuttle_grid)

	srv_grid = _get_or_create_node("SRVGrid", PhysicsGridNodeScript, self) as PhysicsGridNodeScript
	srv_grid.create_bounds_area = false
	srv_grid.configure("SRVGrid", 30, Vector3(0.0, 0.5, -0.3), Vector3(0.8, 0.4, 0.9))
	var srv_refs: Dictionary = SrvBuilderScript.build(srv_grid)
	var srv_vanity := _get_or_create_node("SrvVanityCamera", VehicleVanityCameraScript, srv_grid) as VehicleVanityCameraScript
	srv_controller = _get_or_create_node("SrvController", SrvControllerScript, self) as SrvControllerScript
	srv_controller.setup(
		terrain, moon.gm, srv_grid, shuttle_grid, surface_refs["bay_doors"], srv_refs, srv_vanity
	)
	for cam: Camera3D in [srv_vanity.camera_3d, srv_refs["gunner_camera"]]:
		cam.far = CelestialViewScript.CAMERA_FAR_M
		cam.near = CelestialViewScript.CAMERA_NEAR_M

	var surface_shuttle := shuttle_controller as ShuttleSurfaceControllerScript
	surface_shuttle.setup_stage4b(
		terrain, terrain_view, planet_grid, planet_collision, srv_controller, surface_refs
	)
	var surface_player := player as SurfacePlayerControllerScript
	surface_player.setup_stage4b(surface_shuttle, srv_controller, surface_refs["srv_cargo_stand"])

	var board: Node = surface_refs["srv_board_console"]
	board.interacted.connect(_on_srv_board)
	for console in srv_refs["board_consoles"]:
		console.interacted.connect(_on_srv_board)
	var lift: Node = surface_refs["srv_lift_console"]
	lift.interacted.connect(func(_actor: Node) -> void: srv_controller.toggle_lift())


func _on_srv_board(_actor: Node) -> void:
	(player as SurfacePlayerControllerScript).enter_srv_seat()
