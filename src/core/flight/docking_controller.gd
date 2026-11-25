class_name DockingController
extends RefCounted
## Pure headless docking alignment, capture interpolation, and rotating-frame momentum handoff.
##
## Governs DOCKED <-> UNDOCKING <-> FREE_FLIGHT <-> DOCKING_CAPTURE transitions and
## evaluates bay rotational-correction zone and docking alignment tolerances.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const RotatingFrameScript := preload("res://src/core/physics/rotating_frame.gd")
const PhysicsGridFrameScript := preload("res://src/core/physics/physics_grid_frame.gd")
const GridHandoffScript := preload("res://src/core/physics/grid_handoff.gd")

enum DockingState { DOCKED, UNDOCKING, FREE_FLIGHT, DOCKING_CAPTURE }

const PAD_LOCAL_POSITION := Vector3(0.0, 0.0, 24.0)
const PAD_LOCAL_YAW_RAD := PI

const RC_ZONE_MAX_RADIUS_M := 26.0
const RC_ZONE_MIN_Z := -4.0
const RC_ZONE_MAX_Z := 54.0

const MAX_POSITION_ERROR_M := 2.5
const MAX_ATTITUDE_ERROR_DEG := 15.0
const MAX_REL_LINEAR_SPEED_MPS := 2.0
const MAX_REL_ANGULAR_SPEED_RAD_S := 0.25

const UNDOCK_RELEASE_DURATION_S := 0.35
const DOCK_CAPTURE_DURATION_S := 0.45
const UNDOCK_CLEARANCE_SPEED_MPS := 1.2


class AlignmentStatus extends RefCounted:
	var in_bay_rc_zone: bool = false
	var position_error_local: Vector3 = Vector3.ZERO
	var position_error_m: float = 0.0
	var attitude_error_deg: float = 0.0
	var relative_velocity_station: Vector3 = Vector3.ZERO
	var relative_speed_mps: float = 0.0
	var relative_angular_speed_rad_s: float = 0.0
	var pos_ok: bool = false
	var attitude_ok: bool = false
	var speed_ok: bool = false
	var angular_ok: bool = false
	var can_dock: bool = false
	var status_text: String = ""


class HandoffPose extends RefCounted:
	var position_d: Vector3dScript = null
	var orientation: Basis = Basis.IDENTITY
	var linear_velocity_sys: Vector3 = Vector3.ZERO
	var angular_velocity_body: Vector3 = Vector3.ZERO


var state: int = DockingState.DOCKED
var pad_local_position: Vector3 = PAD_LOCAL_POSITION
var pad_local_basis: Basis = Basis(Vector3.UP, PAD_LOCAL_YAW_RAD).orthonormalized()

var _undock_timer_s: float = 0.0
var _capture_timer_s: float = 0.0
var _capture_start_pos_station: Vector3 = Vector3.ZERO
var _capture_start_basis_station: Basis = Basis.IDENTITY


func get_state_name() -> String:
	match state:
		DockingState.DOCKED:
			return "DOCKED"
		DockingState.UNDOCKING:
			return "UNDOCKING"
		DockingState.FREE_FLIGHT:
			return "FREE_FLIGHT"
		DockingState.DOCKING_CAPTURE:
			return "DOCKING_CAPTURE"
	return "DOCKED"


func is_docked() -> bool:
	return state == DockingState.DOCKED


func is_free_flying() -> bool:
	return state == DockingState.UNDOCKING or state == DockingState.FREE_FLIGHT


static func compute_station_basis(spin_axis: Vector3, station_angle_rad: float) -> Basis:
	var axis := (
		spin_axis.normalized()
		if spin_axis.length_squared() > 1e-12
		else Vector3(0.0, 0.0, 1.0)
	)
	return Basis(axis, station_angle_rad).orthonormalized()


static func compute_undock_handoff(
	station_origin_d: Vector3dScript,
	station_frame: RotatingFrameScript,
	station_angle_rad: float,
	p_pad_pos_station: Vector3,
	p_pad_basis_station: Basis,
	release_vel_station: Vector3 = Vector3.ZERO
) -> HandoffPose:
	var origin_d: Vector3dScript = (
		station_origin_d if station_origin_d != null else Vector3dScript.zero()
	)
	var frame: RotatingFrameScript = (
		station_frame if station_frame != null else RotatingFrameScript.new()
	)
	var station_basis := compute_station_basis(frame.spin_axis, station_angle_rad)

	var pose := HandoffPose.new()
	pose.position_d = origin_d.add(
		Vector3dScript.from_vector3(station_basis * p_pad_pos_station)
	)
	pose.orientation = (station_basis * p_pad_basis_station.orthonormalized()).orthonormalized()

	var v_station := release_vel_station + frame.compute_tangential_velocity(p_pad_pos_station)
	pose.linear_velocity_sys = station_basis * v_station

	var omega_sys := station_basis * frame.get_omega_vector()
	pose.angular_velocity_body = pose.orientation.inverse() * omega_sys
	return pose


func evaluate_alignment(
	shuttle_pos_d: Vector3dScript,
	shuttle_basis: Basis,
	shuttle_vel_sys: Vector3,
	shuttle_ang_vel_body: Vector3,
	station_origin_d: Vector3dScript,
	station_frame: RotatingFrameScript,
	station_angle_rad: float
) -> AlignmentStatus:
	var origin_d: Vector3dScript = (
		station_origin_d if station_origin_d != null else Vector3dScript.zero()
	)
	var s_pos_d: Vector3dScript = (
		shuttle_pos_d if shuttle_pos_d != null else Vector3dScript.zero()
	)
	var frame: RotatingFrameScript = (
		station_frame if station_frame != null else RotatingFrameScript.new()
	)

	var station_basis := compute_station_basis(frame.spin_axis, station_angle_rad)
	var inv_station := station_basis.inverse()

	var pos_sys := s_pos_d.to_local_vector3(origin_d)
	var pos_station := inv_station * pos_sys

	var radial_xy := sqrt(pos_station.x * pos_station.x + pos_station.y * pos_station.y)
	var status := AlignmentStatus.new()
	status.in_bay_rc_zone = (
		radial_xy <= RC_ZONE_MAX_RADIUS_M
		and pos_station.z >= RC_ZONE_MIN_Z
		and pos_station.z <= RC_ZONE_MAX_Z
	)

	status.position_error_local = pos_station - pad_local_position
	status.position_error_m = status.position_error_local.length()

	var s_basis := shuttle_basis.orthonormalized()
	var shuttle_basis_station := (inv_station * s_basis).orthonormalized()
	var q_shuttle := shuttle_basis_station.get_rotation_quaternion().normalized()
	var q_pad := pad_local_basis.orthonormalized().get_rotation_quaternion().normalized()
	status.attitude_error_deg = rad_to_deg(q_shuttle.angle_to(q_pad))

	var vel_station := inv_station * shuttle_vel_sys
	status.relative_velocity_station = vel_station - frame.compute_tangential_velocity(pos_station)
	status.relative_speed_mps = status.relative_velocity_station.length()

	var shuttle_ang_vel_station := inv_station * (s_basis * shuttle_ang_vel_body)
	status.relative_angular_speed_rad_s = (
		shuttle_ang_vel_station - frame.get_omega_vector()
	).length()

	status.pos_ok = status.position_error_m <= MAX_POSITION_ERROR_M
	status.attitude_ok = status.attitude_error_deg <= MAX_ATTITUDE_ERROR_DEG
	status.speed_ok = status.relative_speed_mps <= MAX_REL_LINEAR_SPEED_MPS
	status.angular_ok = status.relative_angular_speed_rad_s <= MAX_REL_ANGULAR_SPEED_RAD_S
	status.can_dock = (
		status.in_bay_rc_zone
		and status.pos_ok
		and status.attitude_ok
		and status.speed_ok
		and status.angular_ok
	)

	status.status_text = _build_status_text(status)
	return status


func begin_undock(
	station_origin_d: Vector3dScript,
	station_frame: RotatingFrameScript,
	station_angle_rad: float,
	clearance_speed_mps: float = UNDOCK_CLEARANCE_SPEED_MPS
) -> HandoffPose:
	if state != DockingState.DOCKED:
		return null
	state = DockingState.UNDOCKING
	_undock_timer_s = 0.0
	var pad_b := pad_local_basis.orthonormalized()
	var release_vel_station := pad_b * Vector3(0.0, clearance_speed_mps, 0.0)
	return compute_undock_handoff(
		station_origin_d,
		station_frame,
		station_angle_rad,
		pad_local_position,
		pad_b,
		release_vel_station
	)


func step_undocking(dt: float) -> int:
	if state != DockingState.UNDOCKING:
		return state
	_undock_timer_s += maxf(dt, 0.0)
	if _undock_timer_s >= UNDOCK_RELEASE_DURATION_S:
		state = DockingState.FREE_FLIGHT
	return state


func begin_dock_capture(
	alignment: AlignmentStatus,
	shuttle_pos_station: Vector3,
	shuttle_basis_station: Basis
) -> bool:
	if state != DockingState.FREE_FLIGHT or alignment == null or not alignment.can_dock:
		return false
	_capture_start_pos_station = shuttle_pos_station
	_capture_start_basis_station = shuttle_basis_station.orthonormalized()
	_capture_timer_s = 0.0
	state = DockingState.DOCKING_CAPTURE
	return true


func step_dock_capture(
	dt: float,
	station_origin_d: Vector3dScript,
	station_frame: RotatingFrameScript,
	station_angle_rad: float
) -> HandoffPose:
	if state == DockingState.DOCKED:
		return compute_undock_handoff(
			station_origin_d,
			station_frame,
			station_angle_rad,
			pad_local_position,
			pad_local_basis,
			Vector3.ZERO
		)
	if state != DockingState.DOCKING_CAPTURE:
		return null

	_capture_timer_s += maxf(dt, 0.0)
	var t := clampf(_capture_timer_s / DOCK_CAPTURE_DURATION_S, 0.0, 1.0)
	var s := t * t * (3.0 - 2.0 * t)
	var ds_dt := (6.0 * t * (1.0 - t)) / DOCK_CAPTURE_DURATION_S

	var pad_b := pad_local_basis.orthonormalized()
	var pos_station: Vector3
	var basis_station: Basis
	var rel_vel_station: Vector3

	if t >= 1.0:
		state = DockingState.DOCKED
		pos_station = pad_local_position
		basis_station = pad_b
		rel_vel_station = Vector3.ZERO
	else:
		pos_station = _capture_start_pos_station.lerp(pad_local_position, s)
		var q_start := _capture_start_basis_station.orthonormalized().get_rotation_quaternion().normalized()
		var q_end := pad_b.get_rotation_quaternion().normalized()
		if q_start.dot(q_end) < 0.0:
			q_end = -q_end
		basis_station = Basis(q_start.slerp(q_end, s)).orthonormalized()
		rel_vel_station = (pad_local_position - _capture_start_pos_station) * ds_dt

	return compute_undock_handoff(
		station_origin_d,
		station_frame,
		station_angle_rad,
		pos_station,
		basis_station,
		rel_vel_station
	)


static func verify_momentum_handoff_error(
	pos_station: Vector3,
	vel_station: Vector3,
	station_frame: RotatingFrameScript,
	station_angle_rad: float
) -> float:
	var frame: RotatingFrameScript = (
		station_frame if station_frame != null else RotatingFrameScript.new()
	)
	var station_basis := compute_station_basis(frame.spin_axis, station_angle_rad)

	var system_grid := PhysicsGridFrameScript.new(PhysicsGridFrameScript.GRID_SYSTEM_FRAME, null)
	var station_grid := PhysicsGridFrameScript.new(PhysicsGridFrameScript.GRID_STATION, system_grid)
	station_grid.local_transform_in_parent = Transform3D(station_basis, Vector3.ZERO)
	station_grid.rotating_frame = frame
	station_grid.is_locked_to_parent = false

	var handoff := GridHandoffScript.transform_state(
		station_grid,
		system_grid,
		pos_station,
		vel_station,
		Basis.IDENTITY
	)
	var expected_sys_vel := station_basis * (
		vel_station + frame.compute_tangential_velocity(pos_station)
	)
	return handoff.velocity.distance_to(expected_sys_vel)


func _build_status_text(status: AlignmentStatus) -> String:
	if status.can_dock:
		return "DOCK READY"
	if not status.in_bay_rc_zone:
		return "OUTSIDE BAY"
	var blockers := PackedStringArray()
	if not status.pos_ok:
		blockers.append("POS %.1fm" % status.position_error_m)
	if not status.attitude_ok:
		blockers.append("ATT %.1fdeg" % status.attitude_error_deg)
	if not status.speed_ok:
		blockers.append("SPD %.1fm/s" % status.relative_speed_mps)
	if not status.angular_ok:
		blockers.append("ROT %.2frad/s" % status.relative_angular_speed_rad_s)
	return "ALIGN: " + " | ".join(blockers)
