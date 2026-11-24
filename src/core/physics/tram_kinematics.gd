class_name TramKinematics
extends RefCounted
## Pure trapezoidal motion model for the radial spoke Mag-Lev tram.

enum TramState { AT_RING, MOVING_TO_HUB, AT_HUB, MOVING_TO_RING }

const DEFAULT_RING_Y := -500.0
const DEFAULT_HUB_Y := -2.0
const DEFAULT_MAX_SPEED_MPS := 25.0
const DEFAULT_ACCEL_MPS2 := 5.0
const ARRIVAL_EPSILON_M := 1e-4

var ring_y: float = DEFAULT_RING_Y
var hub_y: float = DEFAULT_HUB_Y
var max_speed_mps: float = DEFAULT_MAX_SPEED_MPS
var accel_mps2: float = DEFAULT_ACCEL_MPS2
var state: int = TramState.AT_RING
var current_y: float = DEFAULT_RING_Y
var current_speed_mps: float = 0.0


func _init(
	p_ring_y: float = DEFAULT_RING_Y,
	p_hub_y: float = DEFAULT_HUB_Y,
	p_max_speed_mps: float = DEFAULT_MAX_SPEED_MPS,
	p_accel_mps2: float = DEFAULT_ACCEL_MPS2
) -> void:
	ring_y = p_ring_y
	hub_y = p_hub_y
	max_speed_mps = maxf(p_max_speed_mps, 0.01)
	accel_mps2 = maxf(p_accel_mps2, 0.01)
	current_y = ring_y
	state = TramState.AT_RING
	current_speed_mps = 0.0


func dispatch_toggle() -> bool:
	if state == TramState.AT_RING:
		state = TramState.MOVING_TO_HUB
		return true
	if state == TramState.AT_HUB:
		state = TramState.MOVING_TO_RING
		return true
	return false


func call_to_ring() -> bool:
	if state == TramState.AT_HUB:
		state = TramState.MOVING_TO_RING
		return true
	return false


func call_to_hub() -> bool:
	if state == TramState.AT_RING:
		state = TramState.MOVING_TO_HUB
		return true
	return false


func is_moving() -> bool:
	return state == TramState.MOVING_TO_HUB or state == TramState.MOVING_TO_RING


func are_doors_open() -> bool:
	return not is_moving()


func get_progress_01() -> float:
	var span := hub_y - ring_y
	if absf(span) <= ARRIVAL_EPSILON_M:
		return 0.0
	return clampf((current_y - ring_y) / span, 0.0, 1.0)


func get_state_name() -> String:
	match state:
		TramState.AT_RING:
			return "AT_RING"
		TramState.MOVING_TO_HUB:
			return "MOVING_TO_HUB"
		TramState.AT_HUB:
			return "AT_HUB"
		TramState.MOVING_TO_RING:
			return "MOVING_TO_RING"
	return "AT_RING"


func step(dt: float) -> float:
	if dt <= 0.0 or not is_moving():
		return 0.0

	var target_y := hub_y if state == TramState.MOVING_TO_HUB else ring_y
	var next_state := TramState.AT_HUB if state == TramState.MOVING_TO_HUB else TramState.AT_RING
	var diff := target_y - current_y
	var remaining_dist := absf(diff)

	if remaining_dist <= ARRIVAL_EPSILON_M:
		var snap_delta := target_y - current_y
		current_y = target_y
		current_speed_mps = 0.0
		state = next_state
		return snap_delta

	var speed_step := accel_mps2 * dt
	var stopping_dist := (current_speed_mps * current_speed_mps) / (2.0 * accel_mps2)
	var safe_braking_speed := minf(max_speed_mps, sqrt(2.0 * accel_mps2 * remaining_dist))

	if remaining_dist > stopping_dist + current_speed_mps * dt + 0.5 * speed_step * dt:
		current_speed_mps = minf(current_speed_mps + speed_step, max_speed_mps)
	else:
		var min_approach_speed := minf(safe_braking_speed, speed_step)
		current_speed_mps = clampf(
			current_speed_mps - speed_step,
			min_approach_speed,
			safe_braking_speed
		)

	var step_dist := current_speed_mps * dt
	if step_dist >= remaining_dist - ARRIVAL_EPSILON_M:
		var final_delta := target_y - current_y
		current_y = target_y
		current_speed_mps = 0.0
		state = next_state
		return final_delta

	var dir := 1.0 if diff >= 0.0 else -1.0
	var delta_y := dir * step_dist
	current_y += delta_y
	return delta_y
