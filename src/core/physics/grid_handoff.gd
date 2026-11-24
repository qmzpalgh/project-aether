class_name GridHandoff
extends RefCounted
## Stateless boundary handoff and active-grid resolution for nested PhysicsGridFrames.

const PhysicsGridFrameScript := preload("res://src/core/physics/physics_grid_frame.gd")


class HandoffState extends RefCounted:
	var grid_id: String = ""
	var position: Vector3 = Vector3.ZERO
	var velocity: Vector3 = Vector3.ZERO
	var basis: Basis = Basis.IDENTITY


static func find_common_ancestor(
	a: PhysicsGridFrameScript,
	b: PhysicsGridFrameScript
) -> PhysicsGridFrameScript:
	if a == null or b == null:
		return null

	var ancestors_a: Array = []
	var cursor: PhysicsGridFrameScript = a
	var hops := 0
	while cursor != null and hops < 64:
		ancestors_a.append(cursor)
		cursor = cursor.parent_grid
		hops += 1

	cursor = b
	hops = 0
	while cursor != null and hops < 64:
		if ancestors_a.has(cursor):
			return cursor
		cursor = cursor.parent_grid
		hops += 1

	return null


static func transform_state(
	from_grid: PhysicsGridFrameScript,
	to_grid: PhysicsGridFrameScript,
	pos: Vector3,
	vel: Vector3,
	basis: Basis
) -> HandoffState:
	var result := HandoffState.new()
	if from_grid == null or to_grid == null:
		result.grid_id = to_grid.grid_id if to_grid != null else ""
		result.position = pos
		result.velocity = vel
		result.basis = basis
		return result

	if from_grid == to_grid:
		result.grid_id = to_grid.grid_id
		result.position = pos
		result.velocity = vel
		result.basis = basis
		return result

	var ancestor := find_common_ancestor(from_grid, to_grid)
	if ancestor == null:
		result.grid_id = to_grid.grid_id
		result.position = pos
		result.velocity = vel
		result.basis = basis
		return result

	var cur_pos := pos
	var cur_vel := vel
	var cur_basis := basis

	var cursor: PhysicsGridFrameScript = from_grid
	while cursor != ancestor and cursor != null:
		cur_vel = cursor.local_to_parent_velocity(cur_pos, cur_vel)
		cur_pos = cursor.local_to_parent_position(cur_pos)
		cur_basis = cursor.local_to_parent_basis(cur_basis)
		cursor = cursor.parent_grid

	var down_chain: Array = []
	cursor = to_grid
	while cursor != ancestor and cursor != null:
		down_chain.append(cursor)
		cursor = cursor.parent_grid
	down_chain.reverse()

	for step_item in down_chain:
		var step_grid: PhysicsGridFrameScript = step_item
		cur_vel = step_grid.parent_to_local_velocity(cur_pos, cur_vel)
		cur_pos = step_grid.parent_to_local_position(cur_pos)
		cur_basis = step_grid.parent_to_local_basis(cur_basis)

	result.grid_id = to_grid.grid_id
	result.position = cur_pos
	result.velocity = cur_vel
	result.basis = cur_basis
	return result


static func resolve_active_grid(
	current_grid: PhysicsGridFrameScript,
	pos_in_current: Vector3,
	candidate_grids: Array,
	hysteresis_margin_m: float = 0.35
) -> PhysicsGridFrameScript:
	if current_grid == null:
		return candidate_grids[0] if not candidate_grids.is_empty() else null

	var current_score := _candidate_score(current_grid)
	var best_entry: PhysicsGridFrameScript = null
	var best_entry_score := current_score

	for item in candidate_grids:
		var cand: PhysicsGridFrameScript = item
		if cand == null or cand == current_grid:
			continue
		if cand.bounds_extents == Vector3.ZERO:
			continue
		var pos_in_cand := transform_state(
			current_grid,
			cand,
			pos_in_current,
			Vector3.ZERO,
			Basis.IDENTITY
		).position
		if cand.is_point_inside_bounds(pos_in_cand, 0.0):
			var score := _candidate_score(cand)
			if score > best_entry_score:
				best_entry = cand
				best_entry_score = score

	if best_entry != null:
		return best_entry

	if current_grid.bounds_extents == Vector3.ZERO:
		return current_grid

	if current_grid.is_point_inside_bounds(pos_in_current, hysteresis_margin_m):
		return current_grid

	var best_fallback: PhysicsGridFrameScript = null
	var best_fallback_score := -2147483648
	for item in candidate_grids:
		var cand: PhysicsGridFrameScript = item
		if cand == null or cand == current_grid:
			continue
		var pos_in_cand := transform_state(
			current_grid,
			cand,
			pos_in_current,
			Vector3.ZERO,
			Basis.IDENTITY
		).position
		var contains := (
			cand.bounds_extents == Vector3.ZERO
			or cand.is_point_inside_bounds(pos_in_cand, 0.0)
		)
		if contains:
			var score := _candidate_score(cand)
			if score > best_fallback_score:
				best_fallback = cand
				best_fallback_score = score

	if best_fallback != null:
		return best_fallback
	if current_grid.parent_grid != null:
		return current_grid.parent_grid
	return current_grid


static func _candidate_score(grid: PhysicsGridFrameScript) -> int:
	return grid.priority * 100 + grid.get_depth()
