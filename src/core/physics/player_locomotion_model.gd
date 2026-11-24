class_name PlayerLocomotionModel
extends RefCounted
## Pure locomotion state machine and velocity integration laws for Stage 1.
##
## Handles gravity-threshold hysteresis between WALK and EVA_FLOAT, ferrous
## Mag-Boot latching/detaching, 6-DoF EVA thrusters with inertial damping, and
## rotating-frame walk/jump dynamics with Coriolis deflection.

enum LocomotionMode { WALK, EVA_FLOAT, MAG_BOOT }

const STANDARD_GRAVITY := 9.81
const WALK_GRAVITY_ENTER_G := 0.08
const WALK_GRAVITY_EXIT_G := 0.05
const WALK_SPEED_MPS := 5.0
const SPRINT_SPEED_MPS := 8.0
const JUMP_SPEED_MPS := 4.5
const EVA_THRUST_ACCEL_MPS2 := 4.5
const EVA_MAX_SPEED_MPS := 8.0
const EVA_DAMPING_RATE := 1.2
const EVA_ROLL_SPEED_RAD_S := 1.8
const MAG_BOOT_SPEED_MPS := 3.2
const MAG_BOOT_ATTACH_RANGE_M := 1.5
const MAG_BOOT_HOLD_ACCEL_MPS2 := 12.0
const UP_ALIGN_RATE_RAD_S := 6.0

var mode: int = LocomotionMode.WALK
var mag_boots_requested: bool = false
var mag_boots_latched: bool = false
var latched_surface_normal: Vector3 = Vector3.UP


func toggle_mag_boots(
	has_ferrous_surface: bool,
	surface_normal: Vector3 = Vector3.UP
) -> bool:
	mag_boots_requested = not mag_boots_requested
	if mag_boots_requested and has_ferrous_surface:
		mag_boots_latched = true
		latched_surface_normal = _safe_normalize(surface_normal, Vector3.UP)
		mode = LocomotionMode.MAG_BOOT
	else:
		mag_boots_latched = false
		if not mag_boots_requested and mode == LocomotionMode.MAG_BOOT:
			mode = LocomotionMode.EVA_FLOAT
	return mag_boots_latched


func update_mode(
	gravity_magnitude_g: float,
	has_ferrous_surface: bool,
	surface_normal: Vector3 = Vector3.UP
) -> int:
	mag_boots_latched = mag_boots_requested and has_ferrous_surface
	if mag_boots_latched:
		latched_surface_normal = _safe_normalize(surface_normal, Vector3.UP)
		mode = LocomotionMode.MAG_BOOT
		return mode

	if mode == LocomotionMode.EVA_FLOAT:
		if gravity_magnitude_g >= WALK_GRAVITY_ENTER_G:
			mode = LocomotionMode.WALK
	else:
		if gravity_magnitude_g >= WALK_GRAVITY_EXIT_G:
			mode = LocomotionMode.WALK
		else:
			mode = LocomotionMode.EVA_FLOAT
	return mode


func get_mode_name() -> String:
	match mode:
		LocomotionMode.WALK:
			return "WALK"
		LocomotionMode.EVA_FLOAT:
			return "EVA_FLOAT"
		LocomotionMode.MAG_BOOT:
			return "MAG_BOOT"
	return "WALK"


func compute_eva_velocity_step(
	current_vel: Vector3,
	thrust_dir_local: Vector3,
	external_accel: Vector3,
	dt: float
) -> Vector3:
	if dt <= 0.0:
		return current_vel

	var vel := current_vel
	if thrust_dir_local.length_squared() > 1e-6:
		vel += thrust_dir_local.normalized() * EVA_THRUST_ACCEL_MPS2 * dt
	else:
		vel *= exp(-EVA_DAMPING_RATE * dt)

	vel += external_accel * dt

	var speed := vel.length()
	if speed > EVA_MAX_SPEED_MPS:
		vel *= EVA_MAX_SPEED_MPS / speed
	return vel


func compute_walk_velocity_step(
	current_vel: Vector3,
	move_dir_tangent: Vector3,
	up_dir: Vector3,
	gravity_accel: Vector3,
	coriolis_accel: Vector3,
	is_on_floor: bool,
	jump_pressed: bool,
	sprinting: bool,
	dt: float
) -> Vector3:
	if dt <= 0.0:
		return current_vel

	var up := _safe_normalize(up_dir, Vector3.UP)
	if is_on_floor:
		var tangent_input := move_dir_tangent - up * move_dir_tangent.dot(up)
		var target_speed := SPRINT_SPEED_MPS if sprinting else WALK_SPEED_MPS
		var desired_horiz := Vector3.ZERO
		if tangent_input.length_squared() > 1e-6:
			desired_horiz = tangent_input.normalized() * target_speed

		var vert_speed := JUMP_SPEED_MPS if jump_pressed else gravity_accel.dot(up) * dt
		return desired_horiz + up * vert_speed

	return current_vel + (gravity_accel + coriolis_accel) * dt


func compute_mag_boot_velocity_step(
	move_dir_tangent: Vector3,
	surface_normal: Vector3,
	is_on_floor: bool,
	dt: float
) -> Vector3:
	if dt <= 0.0:
		return Vector3.ZERO

	var normal := _safe_normalize(surface_normal, Vector3.UP)
	var tangent_input := move_dir_tangent - normal * move_dir_tangent.dot(normal)
	var desired_horiz := Vector3.ZERO
	if tangent_input.length_squared() > 1e-6:
		desired_horiz = tangent_input.normalized() * MAG_BOOT_SPEED_MPS

	var pull_speed := MAG_BOOT_HOLD_ACCEL_MPS2 * dt
	if is_on_floor:
		pull_speed = minf(pull_speed, MAG_BOOT_HOLD_ACCEL_MPS2 * 0.05)
	return desired_horiz - normal * pull_speed


func _safe_normalize(vec: Vector3, fallback: Vector3) -> Vector3:
	if vec.length_squared() > 1e-12:
		return vec.normalized()
	return fallback
