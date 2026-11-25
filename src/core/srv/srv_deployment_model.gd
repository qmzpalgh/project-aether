class_name SrvDeploymentModel
extends RefCounted
## SRV bay lift and crew-access state machine between the shuttle's SRV bay and the planetary surface.

enum State { STOWED, LOWERING, DEPLOYED, RAISING }

const LIFT_TIME_S := 4.0
const RECOVER_RADIUS_M := 2.5
const RECOVER_MAX_SPEED_MPS := 0.5
const RECOVER_MAX_YAW_RAD := PI / 6.0
const BOARD_MAX_SPEED_MPS := 1.0

var state: int = State.STOWED
var progress_01: float = 0.0
var driver_aboard: bool = false
var message: String = ""


func get_state_name() -> String:
	return ["STOWED", "LOWERING", "DEPLOYED", "RAISING"][state]


func is_lift_moving() -> bool:
	return state == State.LOWERING or state == State.RAISING


func is_driveable() -> bool:
	return state == State.DEPLOYED


## Lift position: 0 = stowed in the bay, 1 = on the ground (smoothstep).
func get_lift_fraction() -> float:
	match state:
		State.STOWED:
			return 0.0
		State.DEPLOYED:
			return 1.0
	var t := progress_01 * progress_01 * (3.0 - 2.0 * progress_01)
	return t if state == State.LOWERING else 1.0 - t


func request_deploy(ship_landed: bool) -> bool:
	if state != State.STOWED:
		message = "SRV NOT STOWED"
		return false
	if not ship_landed:
		message = "LAND BEFORE DEPLOYING"
		return false
	state = State.LOWERING
	progress_01 = 0.0
	message = ""
	return true


## "" when recoverable. `yaw_error_rad` is the angle to the ship axis, either way round.
func get_recover_block_reason(
	ship_landed: bool, bay_distance_m: float, speed_mps: float, yaw_error_rad: float
) -> String:
	if state != State.DEPLOYED:
		return "SRV NOT DEPLOYED"
	if not ship_landed:
		return "SHIP NOT LANDED"
	if bay_distance_m > RECOVER_RADIUS_M:
		return "DRIVE UNDER THE SRV BAY"
	if speed_mps > RECOVER_MAX_SPEED_MPS:
		return "STOP TO RECOVER"
	if yaw_error_rad > RECOVER_MAX_YAW_RAD:
		return "ALIGN WITH THE SHIP"
	return ""


func request_recover(
	ship_landed: bool, bay_distance_m: float, speed_mps: float, yaw_error_rad: float
) -> bool:
	message = get_recover_block_reason(ship_landed, bay_distance_m, speed_mps, yaw_error_rad)
	if not message.is_empty():
		return false
	state = State.RAISING
	progress_01 = 0.0
	return true


## Returns true on the step that completes a lift movement.
func step(dt: float) -> bool:
	if not is_lift_moving() or dt <= 0.0:
		return false
	progress_01 = minf(progress_01 + dt / LIFT_TIME_S, 1.0)
	if progress_01 < 1.0:
		return false
	state = State.DEPLOYED if state == State.LOWERING else State.STOWED
	return true


## Crew may enter or leave only while the lift is still and the vehicle is nearly stopped.
func can_transfer_crew(speed_mps: float) -> bool:
	return not is_lift_moving() and speed_mps <= BOARD_MAX_SPEED_MPS


func board(speed_mps: float) -> bool:
	if driver_aboard or not can_transfer_crew(speed_mps):
		return false
	driver_aboard = true
	message = ""
	return true


func alight(speed_mps: float) -> bool:
	if not driver_aboard:
		return false
	if not can_transfer_crew(speed_mps):
		message = "STOP BEFORE EXITING"
		return false
	driver_aboard = false
	message = ""
	return true
