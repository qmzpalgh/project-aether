class_name GridManager
extends Node
## Registers nested PhysicsGridNode volumes and executes continuous grid handoffs.

signal grid_changed(old_id: String, new_id: String)

const PhysicsGridNodeScript := preload("res://src/physics/physics_grid_node.gd")
const PhysicsGridFrameScript := preload("res://src/core/physics/physics_grid_frame.gd")
const GridHandoffScript := preload("res://src/core/physics/grid_handoff.gd")
const RotatingFrameScript := preload("res://src/core/physics/rotating_frame.gd")

var system_frame: PhysicsGridFrameScript = null
var _grid_nodes: Dictionary = {}
var _grid_order: Array[String] = []
var _active_grid_node: PhysicsGridNodeScript = null


func _init() -> void:
	system_frame = PhysicsGridFrameScript.new(PhysicsGridFrameScript.GRID_SYSTEM_FRAME, null)
	system_frame.priority = 0


## Registers a PhysicsGridNode under SystemFrame or a parent PhysicsGridNode.
func register_grid_node(
	grid_node: PhysicsGridNodeScript,
	parent_grid_node: PhysicsGridNodeScript = null
) -> void:
	if grid_node == null:
		return
	var id := grid_node.grid_id
	_grid_nodes[id] = grid_node
	if not _grid_order.has(id):
		_grid_order.append(id)

	if id == PhysicsGridFrameScript.GRID_SYSTEM_FRAME:
		grid_node.bind_parent_grid(null)
		grid_node.get_frame().parent_grid = null
		system_frame = grid_node.get_frame()
	elif parent_grid_node != null:
		grid_node.bind_parent_grid(parent_grid_node)
	else:
		grid_node.bind_parent_grid(null)
		grid_node.get_frame().parent_grid = system_frame

	if _active_grid_node == null:
		_active_grid_node = grid_node


## Removes a grid from handoff resolution. The active grid must be switched away first.
func unregister_grid_node(grid_id: String) -> void:
	_grid_nodes.erase(grid_id)
	_grid_order.erase(grid_id)


## Returns the registered PhysicsGridNode matching `grid_id`, or null.
func get_grid_node(grid_id: String) -> PhysicsGridNodeScript:
	return _grid_nodes.get(grid_id, null) as PhysicsGridNodeScript


## Returns the currently active PhysicsGridNode.
func get_active_grid_node() -> PhysicsGridNodeScript:
	return _active_grid_node


## Returns the active grid ID string.
func get_active_grid_id() -> String:
	if _active_grid_node != null:
		return _active_grid_node.grid_id
	return PhysicsGridFrameScript.GRID_SYSTEM_FRAME


## Sets the active grid node explicitly by ID and emits `grid_changed` on change.
func set_active_grid(grid_id: String, emit_signal_if_changed: bool = true) -> PhysicsGridNodeScript:
	var target := get_grid_node(grid_id)
	if target == null:
		return _active_grid_node
	var old_id := get_active_grid_id()
	if _active_grid_node != target:
		_active_grid_node = target
		if emit_signal_if_changed and not old_id.is_empty():
			grid_changed.emit(old_id, target.grid_id)
	return _active_grid_node


## Returns synchronized PhysicsGridFrame instances for all registered grids.
func get_candidate_frames() -> Array:
	var frames: Array = []
	for id in _grid_order:
		var node := _grid_nodes.get(id, null) as PhysicsGridNodeScript
		if node != null:
			frames.append(node.get_frame())
	return frames


## Resolves the active grid for the player's World3D pose and returns a grid-local HandoffState.
func update_player_grid(
	world_pos: Vector3,
	world_vel: Vector3,
	world_basis: Basis
) -> GridHandoffScript.HandoffState:
	if _active_grid_node == null:
		if _grid_order.is_empty():
			var empty_state := GridHandoffScript.HandoffState.new()
			empty_state.grid_id = PhysicsGridFrameScript.GRID_SYSTEM_FRAME
			empty_state.position = world_pos
			empty_state.velocity = world_vel
			empty_state.basis = world_basis.orthonormalized()
			return empty_state
		_active_grid_node = _grid_nodes[_grid_order[0]] as PhysicsGridNodeScript

	var candidates := get_candidate_frames()
	var current_frame := _active_grid_node.get_frame()
	var pos_in_current := _active_grid_node.world_to_local_pos(world_pos)
	var vel_in_current := _active_grid_node.world_to_local_dir(world_vel)
	var basis_in_current := _active_grid_node.world_to_local_basis(world_basis)

	var resolved_frame := GridHandoffScript.resolve_active_grid(
		current_frame,
		pos_in_current,
		candidates,
		_active_grid_node.hysteresis_margin_m
	)

	if resolved_frame != null and resolved_frame != current_frame:
		var next_node := get_grid_node(resolved_frame.grid_id)
		if next_node != null:
			var old_id := _active_grid_node.grid_id
			var handoff := GridHandoffScript.transform_state(
				current_frame,
				resolved_frame,
				pos_in_current,
				vel_in_current,
				basis_in_current
			)
			_active_grid_node = next_node
			grid_changed.emit(old_id, next_node.grid_id)
			return handoff

	var state := GridHandoffScript.HandoffState.new()
	state.grid_id = _active_grid_node.grid_id
	state.position = pos_in_current
	state.velocity = vel_in_current
	state.basis = basis_in_current
	return state
