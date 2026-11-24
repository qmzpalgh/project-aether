class_name Stage1Station
extends Node3D
## Root controller for Stage 1: wires StationGrid, SpokeTram, ShuttleGrid, Player, and DebugHUD.

const GridManagerScript := preload("res://src/physics/grid_manager.gd")
const PhysicsGridNodeScript := preload("res://src/physics/physics_grid_node.gd")
const SpokeTramScript := preload("res://src/physics/spoke_tram.gd")
const StationBuilderScript := preload("res://src/physics/station_builder.gd")
const ShuttleBuilderScript := preload("res://src/physics/shuttle_builder.gd")
const PlayerControllerScript := preload("res://src/entities/player_controller.gd")
const DebugHUDScript := preload("res://src/ui/debug_hud.gd")

const STATION_RADIUS_M := 500.0
const STANDARD_GRAVITY_MPS2 := 9.81
const PLAYER_SPAWN_LOCAL := Vector3(0.0, -499.0, 5.5)

var grid_manager: GridManagerScript = null
var station_grid: PhysicsGridNodeScript = null
var spoke_tram: SpokeTramScript = null
var shuttle_grid: PhysicsGridNodeScript = null
var player: PlayerControllerScript = null
var debug_hud: DebugHUDScript = null
var star_ring: Node3D = null

var _station_omega: float = 0.0
var _built: bool = false


func _ready() -> void:
	build_stage1()


func _physics_process(delta: float) -> void:
	if star_ring != null and delta > 0.0 and _station_omega > 0.0:
		star_ring.rotate_z(-_station_omega * delta)


## Initializes and wires all Stage 1 scene nodes idempotently.
func build_stage1() -> void:
	if _built:
		return
	_built = true

	_ensure_lighting()

	grid_manager = _get_or_create_node("GridManager", GridManagerScript, self) as GridManagerScript
	station_grid = _get_or_create_node("StationGrid", PhysicsGridNodeScript, self) as PhysicsGridNodeScript
	station_grid.configure(
		"StationGrid",
		10,
		Vector3(0.0, -245.0, 20.0),
		Vector3(130.0, 270.0, 35.0),
		0.35,
		Vector3(0.0, 0.0, 1.0),
		0.0,
		false
	)
	station_grid.set_target_centrifugal_gravity(
		STANDARD_GRAVITY_MPS2,
		STATION_RADIUS_M,
		Vector3(0.0, 0.0, 1.0)
	)
	_station_omega = station_grid.angular_speed_rad_s

	spoke_tram = _get_or_create_node("SpokeTram", SpokeTramScript, station_grid) as SpokeTramScript
	var station_refs: Dictionary = StationBuilderScript.build(station_grid, spoke_tram)
	star_ring = station_refs.get("star_ring", null) as Node3D

	shuttle_grid = _get_or_create_node("ShuttleGrid", PhysicsGridNodeScript, station_grid) as PhysicsGridNodeScript
	shuttle_grid.position = Vector3(0.0, 0.0, 24.0)
	shuttle_grid.rotation = Vector3(0.0, PI, 0.0)
	shuttle_grid.configure(
		"ShuttleGrid",
		20,
		Vector3(0.0, 0.0, 0.2),
		Vector3(3.7, 1.7, 10.5),
		0.35,
		Vector3(0.0, 0.0, 1.0),
		0.0,
		true
	)
	ShuttleBuilderScript.build(shuttle_grid)

	_add_interior_lights()

	grid_manager.register_grid_node(station_grid, null)
	grid_manager.register_grid_node(shuttle_grid, station_grid)
	grid_manager.set_active_grid("StationGrid", false)

	debug_hud = _get_or_create_node("DebugHUD", DebugHUDScript, self) as DebugHUDScript
	player = _get_or_create_node("Player", PlayerControllerScript, self) as PlayerControllerScript
	player.global_position = station_grid.local_to_world_pos(PLAYER_SPAWN_LOCAL)
	player.global_basis = Basis.IDENTITY
	player.set_spoke_tram(spoke_tram)
	player.setup_dependencies(grid_manager, debug_hud)


func _ensure_lighting() -> void:
	if get_node_or_null("WorldEnvironment") == null:
		var env_node := WorldEnvironment.new()
		env_node.name = "WorldEnvironment"
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.015, 0.022, 0.045)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.32, 0.38, 0.48)
		env.ambient_light_energy = 0.85
		env_node.environment = env
		add_child(env_node)

	if get_node_or_null("DirectionalLight3D") == null:
		var sun := DirectionalLight3D.new()
		sun.name = "DirectionalLight3D"
		sun.rotation_degrees = Vector3(-42.0, 28.0, 0.0)
		sun.light_energy = 1.4
		add_child(sun)


func _add_interior_lights() -> void:
	if station_grid != null and station_grid.get_node_or_null("RingConcourseLight") == null:
		_create_omni(station_grid, "RingConcourseLight", Vector3(0.0, -495.5, 3.5), 32.0, 1.4)
		_create_omni(station_grid, "HubCenterLight", Vector3(0.0, 4.0, 14.0), 42.0, 1.6)
		_create_omni(station_grid, "HubDockLight", Vector3(0.0, 4.5, 34.0), 42.0, 1.4)
	if shuttle_grid != null and shuttle_grid.get_node_or_null("ShuttleEngLight") == null:
		_create_omni(shuttle_grid, "ShuttleEngLight", Vector3(0.0, 1.0, 4.0), 16.0, 1.2)
		_create_omni(shuttle_grid, "ShuttleCockpitLight", Vector3(0.0, 1.0, -6.5), 14.0, 1.2)


func _create_omni(
	parent: Node3D,
	light_name: String,
	pos: Vector3,
	light_range: float,
	energy: float
) -> void:
	var light := OmniLight3D.new()
	light.name = light_name
	light.position = pos
	light.omni_range = light_range
	light.light_energy = energy
	parent.add_child(light)


func _get_or_create_node(node_name: String, script_res: GDScript, parent: Node) -> Node:
	var existing := parent.get_node_or_null(node_name)
	if existing != null:
		if existing.get_script() == null:
			existing.set_script(script_res)
		return existing
	var created: Node = script_res.new()
	created.name = node_name
	parent.add_child(created)
	return created
