class_name PhysicsGridFrame
extends RefCounted
## Pure hierarchical local physics frame with optional 64-bit parent offset and rotation.
##
## Supports nested coordinate transforms (SystemFrame -> StationGrid -> ShuttleGrid)
## for positions, bases, linear/rotating velocities, and axis-aligned bounds.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const RotatingFrameScript := preload("res://src/core/physics/rotating_frame.gd")

const GRID_SYSTEM_FRAME := "SystemFrame"
const GRID_STATION := "StationGrid"
const GRID_SHUTTLE := "ShuttleGrid"
const GRID_PLANET := "PlanetGrid"
const GRID_SRV := "SRVGrid"
const STANDARD_GRAVITY := RotatingFrameScript.STANDARD_GRAVITY

var grid_id: String = ""
var parent_grid: PhysicsGridFrame = null
var local_transform_in_parent: Transform3D = Transform3D.IDENTITY
var parent_offset_d: Vector3dScript
var use_parent_offset_d: bool = false
var linear_velocity_in_parent: Vector3 = Vector3.ZERO
var rotating_frame: RotatingFrameScript
var is_locked_to_parent: bool = false
var bounds_center: Vector3 = Vector3.ZERO
var bounds_extents: Vector3 = Vector3.ZERO
var priority: int = 0
## Additional boxes (grid-local) that also count as inside, e.g. hull extensions.
var extra_bounds: Array[AABB] = []
## Planetary mass acting in this grid: GM (0 = none) and the body centre in grid-local coordinates.
var planet_gm: float = 0.0
var planet_center_local: Vector3 = Vector3.ZERO


func _init(p_grid_id: String = "", p_parent: PhysicsGridFrame = null) -> void:
	grid_id = p_grid_id
	parent_grid = p_parent
	parent_offset_d = Vector3dScript.zero()
	rotating_frame = RotatingFrameScript.new()


func set_parent_offset_d(offset_d: Vector3dScript) -> void:
	if offset_d == null:
		parent_offset_d = Vector3dScript.zero()
	else:
		parent_offset_d = offset_d.duplicate()
	use_parent_offset_d = true


func get_depth() -> int:
	var depth := 0
	var cursor := parent_grid
	while cursor != null and depth < 64:
		depth += 1
		cursor = cursor.parent_grid
	return depth


func is_point_inside_bounds(local_pos: Vector3, margin: float = 0.0) -> bool:
	if bounds_extents == Vector3.ZERO:
		return false
	for box in extra_bounds:
		if box.grow(margin).has_point(local_pos):
			return true
	var delta := (local_pos - bounds_center).abs()
	return (
		delta.x <= bounds_extents.x + margin
		and delta.y <= bounds_extents.y + margin
		and delta.z <= bounds_extents.z + margin
	)


func compute_gravity_acceleration(local_pos: Vector3) -> Vector3:
	var accel := compute_planet_acceleration(local_pos)
	if rotating_frame != null:
		accel += rotating_frame.compute_centrifugal_acceleration(local_pos)
	return accel


## Newtonian planetary gravity at a grid-local point.
func compute_planet_acceleration(local_pos: Vector3) -> Vector3:
	if planet_gm <= 0.0:
		return Vector3.ZERO
	var to_center := planet_center_local - local_pos
	var r := to_center.length()
	return to_center / r * (planet_gm / (r * r)) if r > 1.0 else Vector3.ZERO


## Total gravity (centrifugal + planetary) in g.
func compute_gravity_in_g(local_pos: Vector3) -> Vector3:
	var g := compute_planet_acceleration(local_pos) / STANDARD_GRAVITY
	if rotating_frame != null:
		g += rotating_frame.compute_gravity_in_g(local_pos)
	return g


func compute_local_up(local_pos: Vector3, fallback: Vector3 = Vector3.UP) -> Vector3:
	if planet_gm > 0.0:
		return -compute_planet_acceleration(local_pos).normalized()
	return rotating_frame.compute_local_up(local_pos, fallback)


func compute_coriolis_acceleration(local_vel: Vector3) -> Vector3:
	if rotating_frame == null:
		return Vector3.ZERO
	return rotating_frame.compute_coriolis_acceleration(local_vel)


func local_to_parent_position(local_pos: Vector3) -> Vector3:
	return local_transform_in_parent * local_pos


func parent_to_local_position(parent_pos: Vector3) -> Vector3:
	return local_transform_in_parent.affine_inverse() * parent_pos


func local_to_parent_basis(local_basis: Basis) -> Basis:
	return local_transform_in_parent.basis.orthonormalized() * local_basis


func parent_to_local_basis(parent_basis: Basis) -> Basis:
	return local_transform_in_parent.basis.orthonormalized().inverse() * parent_basis


func local_to_parent_velocity(local_pos: Vector3, local_vel: Vector3) -> Vector3:
	var p_basis := local_transform_in_parent.basis.orthonormalized()
	if is_locked_to_parent:
		return p_basis * local_vel + linear_velocity_in_parent

	var v_self_inertial := local_vel
	if rotating_frame != null:
		v_self_inertial = rotating_frame.local_velocity_to_inertial(local_pos, local_vel)

	var v_world := linear_velocity_in_parent + p_basis * v_self_inertial
	if parent_grid != null and parent_grid.rotating_frame != null:
		var pos_in_parent := local_to_parent_position(local_pos)
		return parent_grid.rotating_frame.inertial_velocity_to_local(pos_in_parent, v_world)
	return v_world


func parent_to_local_velocity(parent_pos: Vector3, parent_vel: Vector3) -> Vector3:
	var p_basis := local_transform_in_parent.basis.orthonormalized()
	if is_locked_to_parent:
		return p_basis.inverse() * (parent_vel - linear_velocity_in_parent)

	var v_world := parent_vel
	if parent_grid != null and parent_grid.rotating_frame != null:
		v_world = parent_grid.rotating_frame.local_velocity_to_inertial(parent_pos, parent_vel)

	var v_self_inertial := p_basis.inverse() * (v_world - linear_velocity_in_parent)
	if rotating_frame != null:
		var local_pos := parent_to_local_position(parent_pos)
		return rotating_frame.inertial_velocity_to_local(local_pos, v_self_inertial)
	return v_self_inertial


func local_to_parent_position_d(local_pos_d: Vector3dScript) -> Vector3dScript:
	var b := local_transform_in_parent.basis.orthonormalized()
	var bx := Vector3dScript.from_vector3(b.x)
	var by := Vector3dScript.from_vector3(b.y)
	var bz := Vector3dScript.from_vector3(b.z)
	var rotated_d := (
		bx.mul_scalar(local_pos_d.x)
		.add(by.mul_scalar(local_pos_d.y))
		.add(bz.mul_scalar(local_pos_d.z))
	)
	var offset := (
		parent_offset_d
		if use_parent_offset_d
		else Vector3dScript.from_vector3(local_transform_in_parent.origin)
	)
	return rotated_d.add(offset)


func local_to_system_position_d(local_pos: Vector3) -> Vector3dScript:
	var pos_d := Vector3dScript.from_vector3(local_pos)
	var cursor: PhysicsGridFrame = self
	var hops := 0
	while cursor != null and cursor.parent_grid != null and hops < 64:
		pos_d = cursor.local_to_parent_position_d(pos_d)
		cursor = cursor.parent_grid
		hops += 1
	return pos_d
