class_name PirateShip
extends "res://src/physics/physics_grid_node.gd"
## Scene wrapper of one AI pirate: hull pose, BoardingGrid, airlock door, guard, and loot.

const PirateAiModelScript := preload("res://src/core/careers/pirate_ai_model.gd")
const BoardingModelScript := preload("res://src/core/careers/boarding_model.gd")
const PirateBuilderScript := preload("res://src/physics/pirate_builder.gd")
const SiteSpaceScript := preload("res://src/entities/site_space.gd")
const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const BOARDING_GRID_ID := "BoardingGrid"
const START_POSITION := Vector3(0.0, 50.0, -600.0)
const GUARD_SIGHT_M := 25.0
const SIGHT_MASK := 1024 | 2 | 4

var ai: PirateAiModelScript = null
var boarding: BoardingModelScript = null
var refs: Dictionary = {}
var active: bool = false
var bounty_paid: bool = false


func _init() -> void:
	create_bounds_area = false
	visible = false


func setup() -> void:
	configure(BOARDING_GRID_ID, 15, Vector3(0.0, 0.0, 0.0), Vector3(2.0, 1.5, 8.0))
	refs = PirateBuilderScript.build(self)
	respawn()


## Fresh hostile at its lurking point.
func respawn() -> void:
	ai = PirateAiModelScript.new()
	boarding = BoardingModelScript.new()
	bounty_paid = false
	ai.flight.position_d = Vector3dScript.from_vector3(START_POSITION)
	ai.flight.orientation = Basis(Vector3.UP, PI)
	var hull := refs["hull"] as Node3D
	for item: StaticBody3D in refs["loot"]:
		if item.get_parent() != hull:
			item.get_parent().remove_child(item)
			hull.add_child(item)
		item.transform = Transform3D(Basis.IDENTITY, item.get_meta("home_position"))
		item.visible = true
		(item.get_node("ConsoleCollider") as CollisionShape3D).disabled = false
	_refresh_presentation()


func needs_respawn() -> bool:
	return ai.mode == PirateAiModelScript.Mode.GONE or boarding.is_commandeered()


func set_active(on: bool) -> void:
	active = on
	visible = on
	_set_colliders(on)


## Advances the pilot; returns damage dealt to the player's ship.
func step_ai(dt: float, player_ship: Vector3dScript, hostile: bool) -> float:
	if not active:
		return 0.0
	return ai.step(dt, player_ship, hostile)


func update_pose(space: SiteSpaceScript) -> void:
	if not active:
		return
	transform = Transform3D(
		space.basis_to_world(ai.flight.orientation), space.to_world(ai.flight.position_d)
	)
	_refresh_presentation()


## Guard, door, and suit simulation; `boarder` is the player body.
func step_boarding(dt: float, boarder: Node3D) -> float:
	if not active:
		return 0.0
	return boarding.step(dt, can_guard_see(boarder))


func can_guard_see(boarder: Node3D) -> bool:
	if boarder == null or boarding.is_guard_down() or not is_inside_tree():
		return false
	var guard := refs["guard"] as StaticBody3D
	if guard.global_position.distance_to(boarder.global_position) > GUARD_SIGHT_M:
		return false
	var params := PhysicsRayQueryParameters3D.create(
		guard.global_position, boarder.global_position, SIGHT_MASK, [guard.get_rid()]
	)
	var hit := get_world_3d().direct_space_state.intersect_ray(params)
	return not hit.is_empty() and hit["collider"] == boarder


func get_door_world() -> Vector3:
	return to_global(PirateBuilderScript.DOOR_POSITION)


func _refresh_presentation() -> void:
	var door := refs["door"] as StaticBody3D
	var open: bool = boarding.door == BoardingModelScript.Door.OPEN
	door.position = PirateBuilderScript.DOOR_POSITION + (Vector3(-2.3, 0.0, 0.25) if open else Vector3.ZERO)
	(refs["hull"] as Node3D).get_node("DoorLabel").visible = not open
	var guard := refs["guard"] as StaticBody3D
	(guard.get_node("Mesh") as Node3D).rotation.x = -PI * 0.45 if boarding.is_guard_down() else 0.0
	(guard.get_node("Collider") as CollisionShape3D).disabled = boarding.is_guard_down() or not active


func _set_colliders(on: bool) -> void:
	for shape in find_children("*", "CollisionShape3D", true, false):
		(shape as CollisionShape3D).disabled = not on
