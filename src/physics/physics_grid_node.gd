class_name PhysicsGridNode
extends Node3D
## Scene-tree wrapper around a pure headless PhysicsGridFrame.

const PhysicsGridFrameScript := preload("res://src/core/physics/physics_grid_frame.gd")
const RotatingFrameScript := preload("res://src/core/physics/rotating_frame.gd")

const LAYER_GRID_VOLUME := 32

@export var grid_id: String = "StationGrid"
@export var priority: int = 10
@export var hysteresis_margin_m: float = 0.35
@export var bounds_center: Vector3 = Vector3.ZERO
@export var bounds_extents: Vector3 = Vector3.ZERO
@export var spin_axis: Vector3 = Vector3(0.0, 0.0, 1.0)
@export var angular_speed_rad_s: float = 0.0
@export var is_locked_to_parent: bool = false
@export var create_bounds_area: bool = true

var _frame: PhysicsGridFrameScript = null
var _parent_grid_node: PhysicsGridNode = null
var _bounds_area: Area3D = null
var _bounds_shape: CollisionShape3D = null


func _ready() -> void:
	_ensure_frame()
	sync_frame_from_node()
	_sync_bounds_area()


## Configures all grid metadata, bounds, and rotational frame parameters.
func configure(
	p_grid_id: String,
	p_priority: int,
	p_bounds_center: Vector3,
	p_bounds_extents: Vector3,
	p_hysteresis_margin_m: float = 0.35,
	p_spin_axis: Vector3 = Vector3(0.0, 0.0, 1.0),
	p_angular_speed_rad_s: float = 0.0,
	p_locked_to_parent: bool = false
) -> void:
	grid_id = p_grid_id
	priority = p_priority
	bounds_center = p_bounds_center
	bounds_extents = p_bounds_extents
	hysteresis_margin_m = p_hysteresis_margin_m
	spin_axis = p_spin_axis.normalized() if p_spin_axis.length_squared() > 1e-12 else Vector3(0.0, 0.0, 1.0)
	angular_speed_rad_s = p_angular_speed_rad_s
	is_locked_to_parent = p_locked_to_parent
	_ensure_frame()
	sync_frame_from_node()
	_sync_bounds_area()


## Sets angular speed from target centrifugal gravity at a reference radius.
func set_target_centrifugal_gravity(
	target_gravity_mps2: float,
	radius_m: float,
	p_spin_axis: Vector3 = Vector3(0.0, 0.0, 1.0)
) -> void:
	var rf: RotatingFrameScript = RotatingFrameScript.from_target_gravity(
		target_gravity_mps2,
		radius_m,
		p_spin_axis
	)
	spin_axis = rf.spin_axis
	angular_speed_rad_s = rf.angular_speed_rad_s
	_ensure_frame()
	_frame.rotating_frame = rf
	sync_frame_from_node()


## Binds this grid node to a parent PhysicsGridNode.
func bind_parent_grid(p_parent: PhysicsGridNode) -> void:
	_parent_grid_node = p_parent
	_ensure_frame()
	_frame.parent_grid = p_parent.get_frame() if p_parent != null else null
	sync_frame_from_node()


## Synchronizes node properties and local transform into the underlying PhysicsGridFrame.
func sync_frame_from_node() -> void:
	_ensure_frame()
	_frame.grid_id = grid_id
	_frame.priority = priority
	_frame.bounds_center = bounds_center
	_frame.bounds_extents = bounds_extents
	_frame.is_locked_to_parent = is_locked_to_parent
	_frame.local_transform_in_parent = _compute_transform_in_parent()
	if _frame.rotating_frame == null:
		_frame.rotating_frame = RotatingFrameScript.new(spin_axis, angular_speed_rad_s)
	else:
		_frame.rotating_frame.spin_axis = spin_axis.normalized() if spin_axis.length_squared() > 1e-12 else Vector3(0.0, 0.0, 1.0)
		_frame.rotating_frame.angular_speed_rad_s = angular_speed_rad_s


## Returns the synchronized PhysicsGridFrame for pure simulation math.
func get_frame() -> PhysicsGridFrameScript:
	sync_frame_from_node()
	return _frame


## Converts a World3D position into this grid's local coordinates.
func world_to_local_pos(global_pos: Vector3) -> Vector3:
	if is_inside_tree():
		return to_local(global_pos)
	return _compute_world_transform_fallback().affine_inverse() * global_pos


## Converts a grid-local position into World3D coordinates.
func local_to_world_pos(local_pos: Vector3) -> Vector3:
	if is_inside_tree():
		return to_global(local_pos)
	return _compute_world_transform_fallback() * local_pos


## Converts a World3D direction or velocity vector into this grid's local basis.
func world_to_local_dir(global_dir: Vector3) -> Vector3:
	var inv_b := _get_world_basis().inverse()
	return inv_b * global_dir


## Converts a grid-local direction or velocity vector into World3D basis.
func local_to_world_dir(local_dir: Vector3) -> Vector3:
	return _get_world_basis() * local_dir


## Converts a World3D orthonormal basis into this grid's local basis.
func world_to_local_basis(world_basis: Basis) -> Basis:
	return (_get_world_basis().inverse() * world_basis).orthonormalized()


## Converts a grid-local basis into a World3D orthonormal basis.
func local_to_world_basis(local_basis: Basis) -> Basis:
	return (_get_world_basis() * local_basis).orthonormalized()


func _ensure_frame() -> void:
	if _frame == null:
		_frame = PhysicsGridFrameScript.new(grid_id, null)


func _get_world_basis() -> Basis:
	if is_inside_tree():
		return global_transform.basis.orthonormalized()
	return _compute_world_transform_fallback().basis.orthonormalized()


func _compute_transform_in_parent() -> Transform3D:
	if _parent_grid_node != null and get_parent() == _parent_grid_node:
		return transform
	if _parent_grid_node != null and is_inside_tree() and _parent_grid_node.is_inside_tree():
		return _parent_grid_node.global_transform.affine_inverse() * global_transform
	return transform


func _compute_world_transform_fallback() -> Transform3D:
	if _parent_grid_node != null:
		return _parent_grid_node._compute_world_transform_fallback() * _compute_transform_in_parent()
	return transform


func _sync_bounds_area() -> void:
	if not create_bounds_area or bounds_extents == Vector3.ZERO:
		return
	if _bounds_area == null:
		_bounds_area = get_node_or_null("GridBoundsArea") as Area3D
	if _bounds_area == null:
		_bounds_area = Area3D.new()
		_bounds_area.name = "GridBoundsArea"
		add_child(_bounds_area)
	_bounds_area.collision_layer = LAYER_GRID_VOLUME
	_bounds_area.collision_mask = 0
	_bounds_area.monitoring = false
	_bounds_area.monitorable = true
	_bounds_area.position = bounds_center

	if _bounds_shape == null:
		_bounds_shape = _bounds_area.get_node_or_null("BoundsShape") as CollisionShape3D
	if _bounds_shape == null:
		_bounds_shape = CollisionShape3D.new()
		_bounds_shape.name = "BoundsShape"
		_bounds_area.add_child(_bounds_shape)

	var box := BoxShape3D.new()
	box.size = bounds_extents * 2.0
	_bounds_shape.shape = box
