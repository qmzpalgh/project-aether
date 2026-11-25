class_name SeatTransitionModel
extends RefCounted
## Pure headless continuous transform interpolation model for pilot seat entry/exit.
##
## Smoothstep-interpolates position and quaternion orientation across STANDING <->
## ENTERING_SEAT <-> SEATED <-> EXITING_SEAT with zero fade-to-black teleports.

enum SeatState { STANDING, ENTERING_SEAT, SEATED, EXITING_SEAT }

const DEFAULT_TRANSITION_DURATION_S := 0.45

var state: int = SeatState.STANDING
var duration_s: float = DEFAULT_TRANSITION_DURATION_S
var progress_01: float = 0.0
var from_transform: Transform3D = Transform3D.IDENTITY
var to_transform: Transform3D = Transform3D.IDENTITY


func _init(p_duration_s: float = DEFAULT_TRANSITION_DURATION_S) -> void:
	duration_s = maxf(p_duration_s, 0.01)


func begin_enter_seat(from_local: Transform3D, seat_local: Transform3D) -> bool:
	if state != SeatState.STANDING:
		return false
	from_transform = Transform3D(from_local.basis.orthonormalized(), from_local.origin)
	to_transform = Transform3D(seat_local.basis.orthonormalized(), seat_local.origin)
	progress_01 = 0.0
	state = SeatState.ENTERING_SEAT
	return true


func begin_exit_seat(seat_local: Transform3D, stand_local: Transform3D) -> bool:
	if state != SeatState.SEATED:
		return false
	from_transform = Transform3D(seat_local.basis.orthonormalized(), seat_local.origin)
	to_transform = Transform3D(stand_local.basis.orthonormalized(), stand_local.origin)
	progress_01 = 0.0
	state = SeatState.EXITING_SEAT
	return true


func step(dt: float) -> Transform3D:
	if state == SeatState.ENTERING_SEAT or state == SeatState.EXITING_SEAT:
		if dt > 0.0:
			progress_01 = clampf(progress_01 + dt / duration_s, 0.0, 1.0)
		var s := progress_01 * progress_01 * (3.0 - 2.0 * progress_01)
		var pos := from_transform.origin.lerp(to_transform.origin, s)
		var q_from := from_transform.basis.orthonormalized().get_rotation_quaternion().normalized()
		var q_to := to_transform.basis.orthonormalized().get_rotation_quaternion().normalized()
		if q_from.dot(q_to) < 0.0:
			q_to = -q_to
		var rot := Basis(q_from.slerp(q_to, s)).orthonormalized()
		if progress_01 >= 1.0:
			state = SeatState.SEATED if state == SeatState.ENTERING_SEAT else SeatState.STANDING
			return to_transform
		return Transform3D(rot, pos)
	return to_transform


func is_seated() -> bool:
	return state == SeatState.SEATED


func is_transitioning() -> bool:
	return state == SeatState.ENTERING_SEAT or state == SeatState.EXITING_SEAT


func is_standing() -> bool:
	return state == SeatState.STANDING


func get_state_name() -> String:
	match state:
		SeatState.STANDING:
			return "STANDING"
		SeatState.ENTERING_SEAT:
			return "ENTERING_SEAT"
		SeatState.SEATED:
			return "SEATED"
		SeatState.EXITING_SEAT:
			return "EXITING_SEAT"
	return "STANDING"
