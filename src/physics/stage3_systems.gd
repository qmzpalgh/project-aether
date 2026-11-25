class_name Stage3Systems
extends Node3D
## Root controller for Stage 3: the Stage 2 station / flight scene plus ship power, thermal, and module
## repair systems. The player spawns standing in the cockpit of the docked shuttle.

const GridManagerScript := preload("res://src/physics/grid_manager.gd")
const PhysicsGridNodeScript := preload("res://src/physics/physics_grid_node.gd")
const SpokeTramScript := preload("res://src/physics/spoke_tram.gd")
const StationBuilderScript := preload("res://src/physics/station_builder.gd")
const ShuttleBuilderScript := preload("res://src/physics/shuttle_builder.gd")
const ShuttleControllerScript := preload("res://src/entities/shuttle_controller.gd")
const PlayerControllerScript := preload("res://src/entities/player_controller.gd")
const DebugHUDScript := preload("res://src/ui/debug_hud.gd")
const VehicleVanityCameraScript := preload("res://src/entities/vehicle_vanity_camera.gd")

const STATION_RADIUS_M := 500.0
const STANDARD_GRAVITY_MPS2 := 9.81

var grid_manager: GridManagerScript = null
var system_grid: PhysicsGridNodeScript = null
var station_grid: PhysicsGridNodeScript = null
var spoke_tram: SpokeTramScript = null
var shuttle_grid: PhysicsGridNodeScript = null
var vanity_camera: VehicleVanityCameraScript = null
var shuttle_controller: ShuttleControllerScript = null
var player: PlayerControllerScript = null
var debug_hud: DebugHUDScript = null
var star_ring: Node3D = null
var sun_light: DirectionalLight3D = null

var _built: bool = false


func _ready() -> void:
	build_stage3()


## Initializes and wires all Stage 3 scene nodes idempotently.
func build_stage3() -> void:
	if _built:
		return
	_built = true

	_ensure_lighting()

	grid_manager = _get_or_create_node("GridManager", GridManagerScript, self) as GridManagerScript
	system_grid = _get_or_create_node("SystemFrame", PhysicsGridNodeScript, self) as PhysicsGridNodeScript
	system_grid.transform = Transform3D.IDENTITY
	system_grid.create_bounds_area = false
	system_grid.configure(
		"SystemFrame",
		0,
		Vector3.ZERO,
		Vector3.ZERO,
		0.35,
		Vector3(0.0, 0.0, 1.0),
		0.0,
		false
	)

	station_grid = _get_or_create_node("StationGrid", PhysicsGridNodeScript, self) as PhysicsGridNodeScript
	station_grid.configure(
		"StationGrid",
		10,
		Vector3(0.0, -245.0, 19.0),
		Vector3(130.0, 270.0, 28.5),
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

	spoke_tram = _get_or_create_node("SpokeTram", SpokeTramScript, station_grid) as SpokeTramScript
	spoke_tram.sync_to_physics = false
	spoke_tram.kinematics.current_y = SpokeTramScript.TRAM_HUB_Y
	spoke_tram.kinematics.current_speed_mps = 0.0
	spoke_tram.kinematics.state = spoke_tram.kinematics.TramState.AT_HUB
	spoke_tram.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, SpokeTramScript.TRAM_HUB_Y, 0.0))
	spoke_tram.reset_physics_interpolation()
	spoke_tram.sync_to_physics = true
	spoke_tram.call("_update_door_and_label")

	var station_refs: Dictionary = StationBuilderScript.build(station_grid, spoke_tram, true)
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
	var shuttle_refs: Dictionary = ShuttleBuilderScript.build(shuttle_grid, true, true)

	_add_interior_lights()

	grid_manager.register_grid_node(system_grid, null)
	grid_manager.register_grid_node(station_grid, system_grid)
	grid_manager.register_grid_node(shuttle_grid, station_grid)
	grid_manager.set_active_grid("ShuttleGrid", false)

	debug_hud = _get_or_create_node("DebugHUD", DebugHUDScript, self) as DebugHUDScript
	player = _get_or_create_node("Player", PlayerControllerScript, self) as PlayerControllerScript
	var seat_anchor := shuttle_refs.get("pilot_seat_anchor", null) as Node3D
	var stand_anchor := shuttle_refs.get("pilot_stand_anchor", null) as Node3D
	player.global_transform = stand_anchor.global_transform
	player.locomotion.mag_boots_requested = true
	player.reset_physics_interpolation()
	player.set_spoke_tram(spoke_tram)
	player.setup_dependencies(grid_manager, debug_hud)

	vanity_camera = _get_or_create_node("VehicleVanityCamera", VehicleVanityCameraScript, shuttle_grid) as VehicleVanityCameraScript
	shuttle_controller = _get_or_create_node("ShuttleController", ShuttleControllerScript, self) as ShuttleControllerScript
	shuttle_controller.setup(
		self,
		grid_manager,
		station_grid,
		shuttle_grid,
		star_ring,
		sun_light,
		vanity_camera,
		player,
		station_refs,
		shuttle_refs
	)
	shuttle_controller.set_spoke_tram(spoke_tram)

	shuttle_controller.setup_stage3(shuttle_refs)
	player.setup_stage2_flight(shuttle_controller, shuttle_grid, seat_anchor, stand_anchor)
	player.setup_stage3(true)

	var seat_console := shuttle_refs.get("pilot_seat_console", null) as Node
	if seat_console != null and seat_console.has_signal("interacted"):
		seat_console.interacted.connect(_on_pilot_seat_interacted)
	var silent_console := shuttle_refs.get("silent_running_console", null) as Node
	if silent_console != null:
		silent_console.interacted.connect(_on_silent_running_interacted)


func _on_pilot_seat_interacted(actor: Node) -> void:
	if actor != null and actor.has_method("enter_pilot_seat"):
		actor.call("enter_pilot_seat")
	elif player != null:
		player.enter_pilot_seat()


func _on_silent_running_interacted(_actor: Node) -> void:
	shuttle_controller.toggle_silent_running()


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

	sun_light = get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if sun_light == null:
		sun_light = DirectionalLight3D.new()
		sun_light.name = "DirectionalLight3D"
		sun_light.rotation_degrees = Vector3(-42.0, 28.0, 0.0)
		sun_light.light_energy = 1.4
		add_child(sun_light)


func _add_interior_lights() -> void:
	if station_grid != null and station_grid.get_node_or_null("RingConcourseLight") == null:
		_create_omni(station_grid, "RingConcourseLight", Vector3(0.0, -495.5, 3.5), 32.0, 1.4)
		_create_omni(station_grid, "HubCenterLight", Vector3(0.0, 4.0, 14.0), 42.0, 1.6)
		_create_omni(station_grid, "HubDockLight", Vector3(0.0, 4.5, 34.0), 42.0, 1.4)
		_create_omni(station_grid, "HubSlotBeaconLight", Vector3(0.0, 4.5, 58.0), 65.0, 1.5)
	if shuttle_grid != null and shuttle_grid.get_node_or_null("ShuttleEngLight") == null:
		_create_omni(shuttle_grid, "ShuttleEngLight", Vector3(0.0, 1.0, 4.0), 16.0, 1.2)
		_create_omni(shuttle_grid, "ShuttleCockpitLight", Vector3(0.0, 1.0, -6.5), 14.0, 1.2)
		_create_omni(shuttle_grid, "EngineeringBayLight", Vector3(0.0, 1.2, 6.0), 7.0, 0.8)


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
