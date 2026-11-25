class_name ShuttleFlightModel
extends RefCounted
## Pure headless 6-DoF Newtonian shuttle flight model with FA ON/OFF and Rotational Correction.
##
## Operates in 64-bit Vector3d coordinates for system positioning and body/system-frame
## thruster integration without any Godot SceneTree or Node dependencies.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const RotatingFrameScript := preload("res://src/core/physics/rotating_frame.gd")

const STANDARD_GRAVITY := RotatingFrameScript.STANDARD_GRAVITY
const MASS_KG := 42000.0
const INERTIA_TENSOR_DIAG := Vector3(520000.0, 680000.0, 290000.0)

const THRUST_FORWARD_N := 840000.0   # -Z: 20.0 m/s^2
const THRUST_REVERSE_N := 420000.0   # +Z: 10.0 m/s^2
const THRUST_LATERAL_N := 336000.0   # +/-X: 8.0 m/s^2
const THRUST_VERTICAL_N := 420000.0  # +/-Y: 10.0 m/s^2

const TORQUE_PITCH_NM := 780000.0
const TORQUE_YAW_NM := 680000.0
const TORQUE_ROLL_NM := 696000.0

const FA_MAX_FORWARD_SPEED_MPS := 120.0
const FA_MAX_REVERSE_SPEED_MPS := 45.0
const FA_MAX_STRAFE_SPEED_MPS := 35.0
const FA_MAX_HEAVE_SPEED_MPS := 35.0

const FA_MAX_PITCH_RATE_RAD_S := 1.1
const FA_MAX_YAW_RATE_RAD_S := 0.85
const FA_MAX_ROLL_RATE_RAD_S := 1.6

const FA_LINEAR_GAIN := 3.5
const FA_ANGULAR_GAIN := 5.0

const HARD_SPEED_LIMIT_MPS := 250.0
const HARD_ANGULAR_SPEED_LIMIT_RAD_S := 4.0


class FlightControlInput extends RefCounted:
	## Normalized body-frame linear command: x (right/left), y (up/down), z (reverse/+Z, forward/-Z).
	var linear_cmd_body: Vector3 = Vector3.ZERO
	## Normalized body-frame angular command: x (pitch), y (yaw), z (roll).
	var angular_cmd_body: Vector3 = Vector3.ZERO


class RotationalCorrectionContext extends RefCounted:
	var active: bool = false
	var frame_origin_d: Vector3dScript = null
	var frame_omega_sys: Vector3 = Vector3.ZERO
	var frame_linear_vel_sys: Vector3 = Vector3.ZERO


class FlightTelemetrySnapshot extends RefCounted:
	var position_d: Vector3dScript = null
	var orientation: Basis = Basis.IDENTITY
	var linear_velocity_sys: Vector3 = Vector3.ZERO
	var linear_velocity_body: Vector3 = Vector3.ZERO
	var angular_velocity_body: Vector3 = Vector3.ZERO
	var linear_accel_body: Vector3 = Vector3.ZERO
	var apparent_gravity_g_body: Vector3 = Vector3.ZERO
	var thrust_utilization_body: Vector3 = Vector3.ZERO
	var flight_assist_enabled: bool = true
	var rotational_correction_enabled: bool = true
	var rotational_correction_active: bool = false
	var speed_mps: float = 0.0
	var prograde_dir_body: Vector3 = Vector3.FORWARD


var position_d: Vector3dScript
var orientation: Basis = Basis.IDENTITY
var linear_velocity_sys: Vector3 = Vector3.ZERO
var angular_velocity_body: Vector3 = Vector3.ZERO

var flight_assist_enabled: bool = true
var rotational_correction_enabled: bool = true
var rotational_correction_active: bool = false

## Stage 3 power scaling (ENG pips x reactor capacity); 1.0 reproduces Stage 2 exactly.
var thrust_multiplier: float = 1.0

## Gravity acting on the ship in the local frame; FA ON feeds it forward so the ship hovers.
var external_accel_sys: Vector3 = Vector3.ZERO

var last_linear_accel_body: Vector3 = Vector3.ZERO
var last_thrust_utilization_body: Vector3 = Vector3.ZERO


func _init() -> void:
	position_d = Vector3dScript.zero()
	orientation = Basis.IDENTITY


func reset_state(
	p_pos_d: Vector3dScript,
	p_orientation: Basis,
	p_vel_sys: Vector3 = Vector3.ZERO,
	p_ang_vel_body: Vector3 = Vector3.ZERO
) -> void:
	position_d = p_pos_d.duplicate() if p_pos_d != null else Vector3dScript.zero()
	orientation = p_orientation.orthonormalized()
	linear_velocity_sys = p_vel_sys
	angular_velocity_body = p_ang_vel_body
	last_linear_accel_body = Vector3.ZERO
	last_thrust_utilization_body = Vector3.ZERO
	rotational_correction_active = false


func toggle_flight_assist() -> bool:
	flight_assist_enabled = not flight_assist_enabled
	return flight_assist_enabled


func set_flight_assist(enabled: bool) -> void:
	flight_assist_enabled = enabled


func toggle_rotational_correction() -> bool:
	rotational_correction_enabled = not rotational_correction_enabled
	return rotational_correction_enabled


func set_rotational_correction(enabled: bool) -> void:
	rotational_correction_enabled = enabled


func set_thrust_multiplier(m: float) -> void:
	thrust_multiplier = clampf(m, 0.0, 2.0)


## Returns peak per-axis thruster utilization in [0, 1] from the last step.
func get_thrust_utilization() -> float:
	var u := last_thrust_utilization_body.abs()
	return clampf(maxf(u.x, maxf(u.y, u.z)), 0.0, 1.0)


func get_max_linear_accel_body(dir_sign: Vector3) -> Vector3:
	var z_thrust := THRUST_FORWARD_N if dir_sign.z <= 0.0 else THRUST_REVERSE_N
	return Vector3(
		THRUST_LATERAL_N / MASS_KG,
		THRUST_VERTICAL_N / MASS_KG,
		z_thrust / MASS_KG
	) * thrust_multiplier


func get_max_angular_accel_body() -> Vector3:
	return (
		Vector3(TORQUE_PITCH_NM, TORQUE_YAW_NM, TORQUE_ROLL_NM)
		/ INERTIA_TENSOR_DIAG
		* thrust_multiplier
	)


func get_linear_velocity_body() -> Vector3:
	return orientation.orthonormalized().inverse() * linear_velocity_sys


func get_apparent_gravity_g_body() -> Vector3:
	return -last_linear_accel_body / STANDARD_GRAVITY


func build_snapshot() -> FlightTelemetrySnapshot:
	var snap := FlightTelemetrySnapshot.new()
	var b := orientation.orthonormalized()
	var vel_body := b.inverse() * linear_velocity_sys

	snap.position_d = position_d.duplicate() if position_d != null else Vector3dScript.zero()
	snap.orientation = b
	snap.linear_velocity_sys = linear_velocity_sys
	snap.linear_velocity_body = vel_body
	snap.angular_velocity_body = angular_velocity_body
	snap.linear_accel_body = last_linear_accel_body
	snap.apparent_gravity_g_body = get_apparent_gravity_g_body()
	snap.thrust_utilization_body = last_thrust_utilization_body
	snap.flight_assist_enabled = flight_assist_enabled
	snap.rotational_correction_enabled = rotational_correction_enabled
	snap.rotational_correction_active = rotational_correction_active
	snap.speed_mps = linear_velocity_sys.length()
	snap.prograde_dir_body = (
		vel_body.normalized() if vel_body.length_squared() > 1e-6 else Vector3.FORWARD
	)
	return snap


func step(
	control: FlightControlInput,
	dt: float,
	rc_context: RotationalCorrectionContext = null
) -> FlightTelemetrySnapshot:
	var rc_active := (
		flight_assist_enabled
		and rotational_correction_enabled
		and rc_context != null
		and rc_context.active
	)
	rotational_correction_active = rc_active

	if dt <= 0.0:
		return build_snapshot()

	var cmd_lin := Vector3.ZERO
	var cmd_ang := Vector3.ZERO
	if control != null:
		cmd_lin = _clamp_cmd(control.linear_cmd_body)
		cmd_ang = _clamp_cmd(control.angular_cmd_body)

	var b := orientation.orthonormalized()
	var inv_b := b.inverse()
	var vel_body := inv_b * linear_velocity_sys

	var v_ref_body := Vector3.ZERO
	var a_cent_ff_body := Vector3.ZERO
	var omega_ref_body := Vector3.ZERO
	if rc_active:
		var rel_r_sys := (
			position_d.to_local_vector3(rc_context.frame_origin_d)
			if rc_context.frame_origin_d != null
			else position_d.to_vector3()
		)
		var v_ref_sys := (
			rc_context.frame_linear_vel_sys + rc_context.frame_omega_sys.cross(rel_r_sys)
		)
		# Centripetal feed-forward (+omega x (omega x r)) keeps co-rotation locked with zero lag.
		var a_cent_sys := rc_context.frame_omega_sys.cross(
			rc_context.frame_omega_sys.cross(rel_r_sys)
		)
		v_ref_body = inv_b * v_ref_sys
		a_cent_ff_body = inv_b * a_cent_sys
		omega_ref_body = inv_b * rc_context.frame_omega_sys

	var accel_body := Vector3.ZERO
	if flight_assist_enabled:
		var z_cap := FA_MAX_FORWARD_SPEED_MPS if cmd_lin.z < 0.0 else FA_MAX_REVERSE_SPEED_MPS
		var target_rel_vel_body := Vector3(
			cmd_lin.x * FA_MAX_STRAFE_SPEED_MPS,
			cmd_lin.y * FA_MAX_HEAVE_SPEED_MPS,
			cmd_lin.z * z_cap
		) * thrust_multiplier
		var vel_error_body := (v_ref_body + target_rel_vel_body) - vel_body
		var desired_accel_body := vel_error_body * FA_LINEAR_GAIN + a_cent_ff_body - inv_b * external_accel_sys
		var pos_bounds := get_max_linear_accel_body(Vector3(1.0, 1.0, 1.0))
		var neg_bounds := get_max_linear_accel_body(Vector3(-1.0, -1.0, -1.0))
		accel_body = Vector3(
			clampf(desired_accel_body.x, -neg_bounds.x, pos_bounds.x),
			clampf(desired_accel_body.y, -neg_bounds.y, pos_bounds.y),
			clampf(desired_accel_body.z, -neg_bounds.z, pos_bounds.z)
		)
	else:
		var max_for_cmd := get_max_linear_accel_body(cmd_lin)
		accel_body = Vector3(
			cmd_lin.x * max_for_cmd.x,
			cmd_lin.y * max_for_cmd.y,
			cmd_lin.z * max_for_cmd.z
		)

	last_linear_accel_body = accel_body
	var util_denom := get_max_linear_accel_body(accel_body)
	last_thrust_utilization_body = Vector3(
		accel_body.x / maxf(util_denom.x, 1e-6),
		accel_body.y / maxf(util_denom.y, 1e-6),
		accel_body.z / maxf(util_denom.z, 1e-6)
	)

	var alpha_body := Vector3.ZERO
	if flight_assist_enabled:
		var target_omega_body := omega_ref_body + Vector3(
			cmd_ang.x * FA_MAX_PITCH_RATE_RAD_S,
			cmd_ang.y * FA_MAX_YAW_RATE_RAD_S,
			cmd_ang.z * FA_MAX_ROLL_RATE_RAD_S
		)
		var desired_alpha := (target_omega_body - angular_velocity_body) * FA_ANGULAR_GAIN
		var max_alpha := get_max_angular_accel_body()
		alpha_body = Vector3(
			clampf(desired_alpha.x, -max_alpha.x, max_alpha.x),
			clampf(desired_alpha.y, -max_alpha.y, max_alpha.y),
			clampf(desired_alpha.z, -max_alpha.z, max_alpha.z)
		)
	else:
		var torque_body := Vector3(
			cmd_ang.x * TORQUE_PITCH_NM,
			cmd_ang.y * TORQUE_YAW_NM,
			cmd_ang.z * TORQUE_ROLL_NM
		) * thrust_multiplier
		var i_omega := INERTIA_TENSOR_DIAG * angular_velocity_body
		var gyro := angular_velocity_body.cross(i_omega)
		alpha_body = (torque_body - gyro) / INERTIA_TENSOR_DIAG

	var accel_sys := b * accel_body + external_accel_sys
	linear_velocity_sys += accel_sys * dt
	var speed := linear_velocity_sys.length()
	if speed > HARD_SPEED_LIMIT_MPS:
		linear_velocity_sys *= HARD_SPEED_LIMIT_MPS / speed

	position_d = position_d.add(Vector3dScript.from_vector3(linear_velocity_sys * dt))

	angular_velocity_body += alpha_body * dt
	var ang_speed := angular_velocity_body.length()
	if ang_speed > HARD_ANGULAR_SPEED_LIMIT_RAD_S:
		angular_velocity_body *= HARD_ANGULAR_SPEED_LIMIT_RAD_S / ang_speed

	var omega_sys := b * angular_velocity_body
	var omega_len := omega_sys.length()
	if omega_len > 1e-8:
		orientation = (Basis(omega_sys / omega_len, omega_len * dt) * b).orthonormalized()
	else:
		orientation = b

	return build_snapshot()


## Rotates under FA-ON rate control without translating or accelerating (Supercruise attitude).
func step_attitude(angular_cmd_body: Vector3, dt: float) -> void:
	var saved_pos := position_d
	var saved_vel := linear_velocity_sys
	var saved_fa := flight_assist_enabled
	var saved_external := external_accel_sys
	external_accel_sys = Vector3.ZERO
	var control := FlightControlInput.new()
	control.angular_cmd_body = angular_cmd_body
	flight_assist_enabled = true
	linear_velocity_sys = Vector3.ZERO
	step(control, dt)
	position_d = saved_pos
	linear_velocity_sys = saved_vel
	flight_assist_enabled = saved_fa
	external_accel_sys = saved_external


func apply_collision_impulse(
	normal_sys: Vector3,
	surface_vel_sys: Vector3 = Vector3.ZERO,
	restitution: float = 0.2
) -> void:
	if normal_sys.length_squared() <= 1e-12:
		return
	var n := normal_sys.normalized()
	var rel_v := linear_velocity_sys - surface_vel_sys
	var vn := rel_v.dot(n)
	if vn < 0.0:
		linear_velocity_sys += -(1.0 + clampf(restitution, 0.0, 1.0)) * vn * n
		angular_velocity_body *= 0.65


func _clamp_cmd(v: Vector3) -> Vector3:
	return Vector3(
		clampf(v.x, -1.0, 1.0),
		clampf(v.y, -1.0, 1.0),
		clampf(v.z, -1.0, 1.0)
	)
