class_name RotatingFrame
extends RefCounted
## Pure mathematical model of a rotating reference frame (spin axis + angular speed).
##
## Computes centrifugal acceleration (a = -omega x (omega x r)), Coriolis
## acceleration (a_c = -2 * omega x v_rel), local radial up vectors, and
## velocity transforms between rotating and inertial frames.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const STANDARD_GRAVITY := 9.81
const DEFAULT_STATION_RADIUS_M := 500.0
const DEFAULT_SPIN_AXIS := Vector3(0.0, 0.0, 1.0)
const MIN_RADIUS_EPSILON := 1e-6

var spin_axis: Vector3 = DEFAULT_SPIN_AXIS
var angular_speed_rad_s: float = 0.0


func _init(
	p_spin_axis: Vector3 = DEFAULT_SPIN_AXIS,
	p_angular_speed_rad_s: float = 0.0
) -> void:
	if p_spin_axis.length_squared() > MIN_RADIUS_EPSILON * MIN_RADIUS_EPSILON:
		spin_axis = p_spin_axis.normalized()
	else:
		spin_axis = DEFAULT_SPIN_AXIS
	angular_speed_rad_s = p_angular_speed_rad_s


## Builds a RotatingFrame whose spin yields `target_gravity_mps2` at `radius_m`.
static func from_target_gravity(
	target_gravity_mps2: float,
	radius_m: float,
	p_spin_axis: Vector3 = DEFAULT_SPIN_AXIS
) -> RotatingFrame:
	if radius_m <= MIN_RADIUS_EPSILON or target_gravity_mps2 <= 0.0:
		return new(p_spin_axis, 0.0)
	var omega := sqrt(target_gravity_mps2 / radius_m)
	return new(p_spin_axis, omega)


func get_omega_vector() -> Vector3:
	return spin_axis * angular_speed_rad_s


func get_omega_vector3d() -> Vector3dScript:
	return Vector3dScript.from_vector3(spin_axis).mul_scalar(angular_speed_rad_s)


func compute_radial_vector(local_pos: Vector3) -> Vector3:
	var axis := _normalized_axis()
	return local_pos - axis * local_pos.dot(axis)


func compute_radius(local_pos: Vector3) -> float:
	return compute_radial_vector(local_pos).length()


func compute_centrifugal_acceleration(local_pos: Vector3) -> Vector3:
	var omega := get_omega_vector()
	return -omega.cross(omega.cross(local_pos))


func compute_centrifugal_acceleration_d(local_pos: Vector3dScript) -> Vector3dScript:
	var omega_d := get_omega_vector3d()
	return omega_d.cross(omega_d.cross(local_pos)).negated()


func compute_gravity_in_g(local_pos: Vector3) -> Vector3:
	return compute_centrifugal_acceleration(local_pos) / STANDARD_GRAVITY


func compute_gravity_magnitude_g(local_pos: Vector3) -> float:
	return compute_gravity_in_g(local_pos).length()


func compute_local_up(local_pos: Vector3, fallback_up: Vector3 = Vector3.UP) -> Vector3:
	var radial := compute_radial_vector(local_pos)
	if radial.length() > MIN_RADIUS_EPSILON:
		return -radial.normalized()
	if fallback_up.length_squared() > MIN_RADIUS_EPSILON * MIN_RADIUS_EPSILON:
		return fallback_up.normalized()
	return Vector3.UP


func compute_coriolis_acceleration(local_velocity: Vector3) -> Vector3:
	return -2.0 * get_omega_vector().cross(local_velocity)


func compute_coriolis_acceleration_d(local_velocity: Vector3dScript) -> Vector3dScript:
	return get_omega_vector3d().cross(local_velocity).mul_scalar(-2.0)


func compute_total_fictitious_acceleration(
	local_pos: Vector3,
	local_velocity: Vector3
) -> Vector3:
	return compute_centrifugal_acceleration(local_pos) + compute_coriolis_acceleration(local_velocity)


func compute_tangential_velocity(local_pos: Vector3) -> Vector3:
	return get_omega_vector().cross(local_pos)


func local_velocity_to_inertial(local_pos: Vector3, local_velocity: Vector3) -> Vector3:
	return local_velocity + compute_tangential_velocity(local_pos)


func inertial_velocity_to_local(local_pos: Vector3, inertial_velocity: Vector3) -> Vector3:
	return inertial_velocity - compute_tangential_velocity(local_pos)


func _normalized_axis() -> Vector3:
	if spin_axis.length_squared() > MIN_RADIUS_EPSILON * MIN_RADIUS_EPSILON:
		return spin_axis.normalized()
	return DEFAULT_SPIN_AXIS
