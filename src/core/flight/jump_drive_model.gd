class_name JumpDriveModel
extends RefCounted
## Hyperspace jump state machine: spool -> aligned countdown -> tunnel -> arrival.

enum State { IDLE, SPOOLING, COUNTDOWN, TUNNEL }
enum JumpEvent { NONE, ENTER_TUNNEL, SWAP_SYSTEM, ARRIVED, ABORTED }

const SPOOL_TIME_S := 5.0
const COUNTDOWN_TIME_S := 3.0
const TUNNEL_TIME_S := 8.0
const SWAP_TIME_S := 4.0
const ALIGN_COS := 0.984807753012208  # cos(10 deg)
const SPOOL_HEAT_W := 200000.0

var state: int = State.IDLE
var timer_s: float = 0.0
var spool_time_s: float = SPOOL_TIME_S
var target_index: int = -1
var aligned: bool = false
var last_message: String = ""
var _swapped: bool = false


func get_state_name() -> String:
	return ["READY", "SPOOLING", "COUNTDOWN", "HYPERSPACE"][state]


func is_active() -> bool:
	return state != State.IDLE


func is_in_tunnel() -> bool:
	return state == State.TUNNEL


func get_heat_w() -> float:
	return SPOOL_HEAT_W if state == State.SPOOLING or state == State.COUNTDOWN else 0.0


func get_tunnel_fraction() -> float:
	return clampf(timer_s / TUNNEL_TIME_S, 0.0, 1.0) if state == State.TUNNEL else 0.0


## Starts spooling toward a system. `block_reason` is "" when the ship may jump.
func request(index: int, block_reason: String) -> bool:
	if state != State.IDLE:
		last_message = "DRIVE BUSY"
		return false
	last_message = block_reason
	if not block_reason.is_empty():
		return false
	target_index = index
	state = State.SPOOLING
	timer_s = 0.0
	return true


## Cancels before the tunnel; a ship already in hyperspace cannot abort.
func cancel(reason: String = "JUMP CANCELLED") -> bool:
	if state != State.SPOOLING and state != State.COUNTDOWN:
		return false
	state = State.IDLE
	timer_s = 0.0
	last_message = reason
	return true


## Advances one step. `heading_dot` is the nose-to-target cosine.
func step(dt: float, heading_dot: float, block_reason: String = "") -> int:
	if dt <= 0.0 or state == State.IDLE:
		return JumpEvent.NONE
	aligned = heading_dot >= ALIGN_COS
	if state != State.TUNNEL and not block_reason.is_empty():
		cancel(block_reason)
		return JumpEvent.ABORTED
	match state:
		State.SPOOLING:
			timer_s += dt
			if timer_s >= spool_time_s:
				state = State.COUNTDOWN
				timer_s = 0.0
		State.COUNTDOWN:
			if not aligned:
				timer_s = 0.0
				last_message = "ALIGN WITH TARGET"
				return JumpEvent.NONE
			last_message = ""
			timer_s += dt
			if timer_s >= COUNTDOWN_TIME_S:
				state = State.TUNNEL
				timer_s = 0.0
				_swapped = false
				return JumpEvent.ENTER_TUNNEL
		State.TUNNEL:
			timer_s += dt
			if not _swapped and timer_s >= SWAP_TIME_S:
				_swapped = true
				return JumpEvent.SWAP_SYSTEM
			if timer_s >= TUNNEL_TIME_S:
				state = State.IDLE
				timer_s = 0.0
				return JumpEvent.ARRIVED
	return JumpEvent.NONE
