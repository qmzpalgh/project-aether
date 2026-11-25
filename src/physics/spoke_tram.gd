class_name SpokeTram
extends AnimatableBody3D
## Radial Mag-Lev tram traveling along the StationGrid spoke between Ring (1.0g) and Hub (0.0g).

const TramKinematicsScript := preload("res://src/core/physics/tram_kinematics.gd")
const DebugMaterialsScript := preload("res://src/physics/debug_materials.gd")
const InteractableConsoleScript := preload("res://src/physics/interactable_console.gd")

const TRAM_RING_Y := -500.0
const TRAM_HUB_Y := -2.0
const MAX_SPEED_MPS := 25.0
const ACCEL_MPS2 := 5.0
const LAYER_STATION_FERROUS := 9  # Layer 1 (StationStatic) | Layer 4 (FerrousSurface)
const CABIN_FLOOR_TOP_Y := 0.0
const CABIN_CEILING_BOTTOM_Y := 3.65

var kinematics: TramKinematicsScript = null
var interior_console: InteractableConsoleScript = null

var _door_mesh: MeshInstance3D = null
var _door_collider: CollisionShape3D = null
var _status_label: Label3D = null
var _built: bool = false
var _grid_isolated: bool = false


func _init() -> void:
	sync_to_physics = true
	collision_layer = LAYER_STATION_FERROUS
	collision_mask = 0
	kinematics = TramKinematicsScript.new(TRAM_RING_Y, TRAM_HUB_Y, MAX_SPEED_MPS, ACCEL_MPS2)


func _ready() -> void:
	sync_to_physics = true
	collision_layer = LAYER_STATION_FERROUS
	collision_mask = 0
	if not is_in_group("ferrous_surface"):
		add_to_group("ferrous_surface")
	if not _built:
		build_cabin()
	transform = Transform3D(Basis.IDENTITY, Vector3(0.0, kinematics.current_y, 0.0))
	_update_door_and_label()


func _physics_process(delta: float) -> void:
	if _grid_isolated:
		return
	step_tram(delta)


## Isolates or restores SpokeTram physics sync during single-World3D undocked flight.
func set_grid_isolated(isolated: bool) -> void:
	if isolated:
		_grid_isolated = true
		sync_to_physics = false
		return

	sync_to_physics = false
	transform = Transform3D(Basis.IDENTITY, Vector3(0.0, kinematics.current_y, 0.0))
	force_update_transform()
	reset_physics_interpolation()
	var rid := get_rid()
	if rid.is_valid():
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, global_transform)
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	sync_to_physics = true
	_grid_isolated = false
	_update_door_and_label()


## Builds the greybox Blue ferrous tram cabin, safety door, and interior dispatch console.
func build_cabin() -> void:
	if _built:
		return
	_built = true
	var blue := DebugMaterialsScript.blue_gravity()
	var green := DebugMaterialsScript.green_interactive()

	# Floor slab: x in [-2.5, +2.5], z in [-8.0, -2.0], top surface at local y = 0.0.
	_add_cabin_part("Floor", Vector3(0.0, -0.2, -5.0), Vector3(5.0, 0.4, 6.0), blue, true)

	# Ceiling visual slab (y in [3.65, 3.85]) and thicker collider (y in [3.65, 4.25]) to prevent tunneling.
	_add_cabin_part("Ceiling", Vector3(0.0, 3.75, -5.0), Vector3(5.0, 0.2, 6.0), blue, false)
	var ceil_col := CollisionShape3D.new()
	ceil_col.name = "CeilingCollider"
	var ceil_shape := BoxShape3D.new()
	ceil_shape.size = Vector3(5.0, 0.6, 6.0)
	ceil_col.shape = ceil_shape
	ceil_col.position = Vector3(0.0, 3.95, -5.0)
	add_child(ceil_col)

	# Full collision side/back walls with waist-high + header visuals leaving viewport windows.
	_add_wall_with_viewport("WestWall", Vector3(-2.42, 1.9, -5.0), Vector3(0.16, 3.8, 5.68), blue)
	_add_wall_with_viewport("EastWall", Vector3(2.42, 1.9, -5.0), Vector3(0.16, 3.8, 5.68), blue)
	_add_wall_with_viewport("NorthWall", Vector3(0.0, 1.9, -7.92), Vector3(5.0, 3.8, 0.16), blue)

	# +Z Doorway frame (door opening x in [-1.8, +1.8], y in [0.0, 2.6], trimmed cleanly under Ceiling at y = 3.65).
	_add_cabin_part("DoorJambWest", Vector3(-2.15, 1.825, -2.08), Vector3(0.7, 3.65, 0.16), blue, true)
	_add_cabin_part("DoorJambEast", Vector3(2.15, 1.825, -2.08), Vector3(0.7, 3.65, 0.16), blue, true)
	_add_cabin_part("DoorLintel", Vector3(0.0, 3.125, -2.08), Vector3(3.6, 1.05, 0.16), blue, true)

	# Automatic safety door on +Z (closes while moving, opens at stops; inset 1 cm from jambs/lintel).
	_door_mesh = MeshInstance3D.new()
	_door_mesh.name = "SafetyDoorMesh"
	var door_box := BoxMesh.new()
	door_box.size = Vector3(3.58, 2.58, 0.1)
	_door_mesh.mesh = door_box
	_door_mesh.material_override = blue
	_door_mesh.position = Vector3(0.0, 1.3, -2.08)
	add_child(_door_mesh)

	_door_collider = CollisionShape3D.new()
	_door_collider.name = "SafetyDoorCollider"
	var door_shape := BoxShape3D.new()
	door_shape.size = Vector3(3.6, 2.6, 0.12)
	_door_collider.shape = door_shape
	_door_collider.position = Vector3(0.0, 1.3, -2.08)
	add_child(_door_collider)

	# Console pedestal and interior green dispatch console (inset X/Z, seated 5 mm into pedestal top).
	_add_cabin_part("ConsolePedestal", Vector3(1.5, 0.45, -2.6), Vector3(0.48, 0.9, 0.38), blue, true)
	interior_console = InteractableConsoleScript.new()
	interior_console.name = "TramDispatchConsole"
	interior_console.position = Vector3(1.5, 1.055, -2.6)
	interior_console.setup("tram_dispatch", "[F] Dispatch Tram (Ring <-> Hub)", green, Vector3(0.36, 0.32, 0.24))
	interior_console.interacted.connect(_on_dispatch_interacted)
	add_child(interior_console)

	_status_label = Label3D.new()
	_status_label.name = "TramStatusLabel"
	_status_label.position = Vector3(1.5, 1.55, -2.6)
	_status_label.rotation = Vector3(0.0, PI, 0.0)
	_status_label.pixel_size = 0.004
	_status_label.font_size = 32
	_status_label.modulate = Color(0.85, 0.95, 1.0)
	add_child(_status_label)

	_add_whs_sign(
		"WhsEntrySign",
		Vector3(0.0, 3.18, -7.80),
		Vector3.ZERO,
		"WHS NOTICE: ZERO-G / DECEL HAZARD\nENGAGE MAG-BOOTS BEFORE TRANSIT\nKEEP ENGAGED UNTIL OUTSIDE TRAM"
	)
	_add_whs_sign(
		"WhsExitSign",
		Vector3(0.0, 3.08, -2.18),
		Vector3(0.0, PI, 0.0),
		"WHS SAFETY NOTICE\nKEEP MAG-BOOTS ENGAGED\nUNTIL CLEAR OF ELEVATOR"
	)

	_update_door_and_label()


## Toggles tram departure from either Ring or Hub endpoint.
func dispatch_toggle() -> bool:
	var started: bool = kinematics.dispatch_toggle()
	_update_door_and_label()
	return started


## Calls the tram from Hub back to Ring.
func call_to_ring() -> bool:
	var started: bool = kinematics.call_to_ring()
	_update_door_and_label()
	return started


## Calls the tram from Ring up to Hub.
func call_to_hub() -> bool:
	var started: bool = kinematics.call_to_hub()
	_update_door_and_label()
	return started


## Returns true while the tram is in transit between endpoints.
func is_moving() -> bool:
	return kinematics.is_moving()


## Returns true when the tram is stopped and safety doors are open.
func are_doors_open() -> bool:
	return kinematics.are_doors_open()


## Returns the current TramKinematics state name string.
func get_state_name() -> String:
	return kinematics.get_state_name()


## Returns the tram floor's current Y coordinate in StationGrid local space.
func get_current_y() -> float:
	return kinematics.current_y


## Returns the tram's signed vertical velocity in StationGrid local space.
func get_signed_velocity() -> Vector3:
	if kinematics.state == TramKinematicsScript.TramState.MOVING_TO_HUB:
		return Vector3(0.0, kinematics.current_speed_mps, 0.0)
	if kinematics.state == TramKinematicsScript.TramState.MOVING_TO_RING:
		return Vector3(0.0, -kinematics.current_speed_mps, 0.0)
	return Vector3.ZERO


## Returns true if `station_local_pos` lies inside the tram cabin enclosure.
func is_local_point_inside_cabin(station_local_pos: Vector3, margin: float = 0.25) -> bool:
	if station_local_pos.x < -2.5 - margin or station_local_pos.x > 2.5 + margin:
		return false
	if station_local_pos.z < -8.0 - margin or station_local_pos.z > -2.0 + margin:
		return false
	return (
		station_local_pos.y >= kinematics.current_y - 0.5
		and station_local_pos.y <= kinematics.current_y + 4.1
	)


## Returns the interior ceiling underside Y coordinate in StationGrid local space.
func get_ceiling_bottom_y() -> float:
	return kinematics.current_y + CABIN_CEILING_BOTTOM_Y


## Returns the interior floor top surface Y coordinate in StationGrid local space.
func get_floor_top_y() -> float:
	return kinematics.current_y + CABIN_FLOOR_TOP_Y


## Advances tram kinematics by `delta` seconds and updates transform/doors.
func step_tram(delta: float) -> float:
	var dy: float = kinematics.step(delta)
	transform = Transform3D(Basis.IDENTITY, Vector3(0.0, kinematics.current_y, 0.0))
	_update_door_and_label()
	return dy


func _on_dispatch_interacted(_actor: Node) -> void:
	dispatch_toggle()


func _update_door_and_label() -> void:
	var open := are_doors_open()
	if _door_mesh != null:
		_door_mesh.position = Vector3(0.0, 3.7 if open else 1.3, -2.08)
		_door_mesh.visible = not open
	if _door_collider != null:
		_door_collider.disabled = open
	if _status_label != null:
		var g_est := absf(kinematics.current_y) / 500.0
		_status_label.text = "TRAM: %s\nY=%.1fm (%.2fg)" % [
			kinematics.get_state_name(),
			kinematics.current_y,
			g_est
		]


func _add_cabin_part(
	part_name: String,
	center: Vector3,
	size: Vector3,
	mat: Material,
	with_collider: bool
) -> void:
	var mesh_node := MeshInstance3D.new()
	mesh_node.name = part_name + "Mesh"
	var box := BoxMesh.new()
	box.size = size
	mesh_node.mesh = box
	mesh_node.material_override = mat
	mesh_node.position = center
	add_child(mesh_node)

	if with_collider:
		var col := CollisionShape3D.new()
		col.name = part_name + "Collider"
		var shape := BoxShape3D.new()
		shape.size = size
		col.shape = shape
		col.position = center
		add_child(col)


func _add_wall_with_viewport(
	wall_name: String,
	center: Vector3,
	size: Vector3,
	mat: Material
) -> void:
	# Continuous collision wall keeps EVA players contained during motion.
	var col := CollisionShape3D.new()
	col.name = wall_name + "Collider"
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = center
	add_child(col)

	# Visual waist rail + upper header leave an unobstructed viewport band and stop at y = 3.65 under Ceiling.
	var lower_size := Vector3(size.x, 1.05, size.z)
	_add_cabin_part(wall_name + "Lower", Vector3(center.x, 0.525, center.z), lower_size, mat, false)
	var upper_size := Vector3(size.x, 0.85, size.z)
	_add_cabin_part(wall_name + "Upper", Vector3(center.x, 3.225, center.z), upper_size, mat, false)


func _add_whs_sign(sign_name: String, pos: Vector3, rot: Vector3, text_str: String) -> void:
	var lbl := Label3D.new()
	lbl.name = sign_name
	lbl.position = pos
	lbl.rotation = rot
	lbl.pixel_size = 0.005
	lbl.font_size = 34
	lbl.modulate = Color(1.0, 0.86, 0.22)
	lbl.outline_size = 8
	lbl.outline_modulate = Color(0.08, 0.08, 0.08)
	lbl.no_depth_test = false
	lbl.text = text_str
	add_child(lbl)
