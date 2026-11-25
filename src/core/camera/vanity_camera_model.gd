class_name VanityCameraModel
extends RefCounted
## Pure headless Vehicle Vanity Camera state model with hull presets and bounded orbit drone.
##
## Synchronizes external view state with CombatLockout so combat reticles,
## target locks, and weapon firing stay disabled whenever external cameras are active.

const CombatLockoutScript := preload("res://src/core/camera/combat_lockout.gd")

enum CameraMode { FIRST_PERSON, HULL_PRESET, FREE_ORBIT_DRONE }

const DEFAULT_DRONE_MIN_RADIUS_M := 6.0
const DEFAULT_DRONE_MAX_RADIUS_M := 60.0
const DEFAULT_DRONE_START_DISTANCE_M := 22.0
const DEFAULT_DRONE_ORBIT_SPEED_RAD_S := 1.8
const DEFAULT_DRONE_MOVE_SPEED_MPS := 18.0
const DRONE_MAX_PITCH_RAD := 1.48


class HullCameraPreset extends RefCounted:
	var preset_id: String = ""
	var display_name: String = ""
	var local_position: Vector3 = Vector3.ZERO
	var look_at_local: Vector3 = Vector3.ZERO
	var up_hint: Vector3 = Vector3.UP
	var fov_deg: float = 75.0

	func _init(
		p_id: String = "",
		p_name: String = "",
		p_pos: Vector3 = Vector3.ZERO,
		p_look: Vector3 = Vector3.ZERO,
		p_up: Vector3 = Vector3.UP,
		p_fov: float = 75.0
	) -> void:
		preset_id = p_id
		display_name = p_name
		local_position = p_pos
		look_at_local = p_look
		up_hint = p_up
		fov_deg = p_fov


var mode: int = CameraMode.FIRST_PERSON
var presets: Array = []
var active_preset_index: int = 0
var combat_lockout: CombatLockoutScript = null

var drone_min_radius_m: float = DEFAULT_DRONE_MIN_RADIUS_M
var drone_max_radius_m: float = DEFAULT_DRONE_MAX_RADIUS_M
var drone_yaw_rad: float = 0.0
var drone_pitch_rad: float = 0.25
var drone_distance_m: float = DEFAULT_DRONE_START_DISTANCE_M
var drone_pan_offset: Vector3 = Vector3.ZERO


static func create_shuttle_presets() -> Array:
	return [
		HullCameraPreset.new(
			"wingtip",
			"Wingtip Starboard",
			Vector3(10.5, 2.2, 2.5),
			Vector3(0.0, 0.0, -3.0),
			Vector3.UP,
			72.0
		),
		HullCameraPreset.new(
			"dorsal_spine",
			"Dorsal Spine",
			Vector3(0.0, 5.2, 9.5),
			Vector3(0.0, 0.0, -6.0),
			Vector3.UP,
			75.0
		),
		HullCameraPreset.new(
			"landing_gear",
			"Landing Skids",
			Vector3(-6.0, -5.2, 7.0),
			Vector3(0.0, -3.5, 0.0),
			Vector3.UP,
			72.0
		),
		HullCameraPreset.new(
			"thruster_exhaust",
			"Thruster Exhaust",
			Vector3(4.2, 2.5, 16.5),
			Vector3(0.0, 0.0, 0.0),
			Vector3.UP,
			75.0
		),
	]


static func create_srv_presets() -> Array:
	return [
		HullCameraPreset.new("chase", "SRV Chase", Vector3(0.0, 2.6, 7.0), Vector3(0.0, 0.4, -2.0)),
		HullCameraPreset.new(
			"wheel_well", "SRV Wheel Well", Vector3(-2.3, 0.1, 1.9), Vector3(-0.9, -0.2, -2.5)
		),
		HullCameraPreset.new("front_three_quarter", "SRV Front", Vector3(3.6, 1.2, -4.6), Vector3.ZERO),
	]


func _init(p_presets: Array = [], p_lockout: CombatLockoutScript = null) -> void:
	presets = p_presets.duplicate() if not p_presets.is_empty() else create_shuttle_presets()
	combat_lockout = p_lockout if p_lockout != null else CombatLockoutScript.new()
	_sync_lockout()


func is_vanity_active() -> bool:
	return mode != CameraMode.FIRST_PERSON


func toggle_vanity_camera() -> bool:
	if mode == CameraMode.FIRST_PERSON:
		mode = CameraMode.FREE_ORBIT_DRONE if presets.is_empty() else CameraMode.HULL_PRESET
	else:
		mode = CameraMode.FIRST_PERSON
	_sync_lockout()
	return is_vanity_active()


func set_first_person() -> void:
	mode = CameraMode.FIRST_PERSON
	_sync_lockout()


func cycle_next_view() -> void:
	if presets.is_empty():
		mode = CameraMode.FREE_ORBIT_DRONE
		_sync_lockout()
		return

	if mode == CameraMode.FIRST_PERSON:
		mode = CameraMode.HULL_PRESET
		active_preset_index = 0
	elif mode == CameraMode.HULL_PRESET:
		if active_preset_index + 1 < presets.size():
			active_preset_index += 1
		else:
			mode = CameraMode.FREE_ORBIT_DRONE
	else:
		mode = CameraMode.HULL_PRESET
		active_preset_index = 0
	_sync_lockout()


func cycle_prev_view() -> void:
	if presets.is_empty():
		mode = CameraMode.FREE_ORBIT_DRONE
		_sync_lockout()
		return

	if mode == CameraMode.FIRST_PERSON:
		mode = CameraMode.HULL_PRESET
		active_preset_index = presets.size() - 1
	elif mode == CameraMode.FREE_ORBIT_DRONE:
		mode = CameraMode.HULL_PRESET
		active_preset_index = presets.size() - 1
	else:
		if active_preset_index > 0:
			active_preset_index -= 1
		else:
			mode = CameraMode.FREE_ORBIT_DRONE
	_sync_lockout()


func select_drone_mode() -> void:
	mode = CameraMode.FREE_ORBIT_DRONE
	_sync_lockout()


func update_free_drone(
	orbit_delta: Vector2,
	move_input_local: Vector3,
	zoom_delta: float,
	dt: float
) -> void:
	var min_r := maxf(drone_min_radius_m, 0.5)
	var max_r := maxf(drone_max_radius_m, min_r)
	drone_pitch_rad = clampf(drone_pitch_rad, -DRONE_MAX_PITCH_RAD, DRONE_MAX_PITCH_RAD)
	drone_distance_m = clampf(drone_distance_m, min_r, max_r)

	if dt > 0.0:
		drone_yaw_rad = wrapf(
			drone_yaw_rad - orbit_delta.x * DEFAULT_DRONE_ORBIT_SPEED_RAD_S * dt,
			-PI,
			PI
		)
		drone_pitch_rad = clampf(
			drone_pitch_rad + orbit_delta.y * DEFAULT_DRONE_ORBIT_SPEED_RAD_S * dt,
			-DRONE_MAX_PITCH_RAD,
			DRONE_MAX_PITCH_RAD
		)
		drone_distance_m = clampf(
			drone_distance_m + zoom_delta * DEFAULT_DRONE_MOVE_SPEED_MPS * dt,
			min_r,
			max_r
		)

		if move_input_local.length_squared() > 1e-8:
			var orbit_offset_pre := _compute_drone_offset_from_pivot()
			var cam_basis := _safe_looking_at(
				drone_pan_offset + orbit_offset_pre,
				drone_pan_offset,
				Vector3.UP
			).basis
			var move_dir := move_input_local
			if move_dir.length() > 1.0:
				move_dir = move_dir.normalized()
			drone_pan_offset += cam_basis * move_dir * DEFAULT_DRONE_MOVE_SPEED_MPS * dt

	var orbit_offset := _compute_drone_offset_from_pivot()
	var clamped_cam_pos := _clamp_drone_camera_pos(drone_pan_offset + orbit_offset, orbit_offset)
	drone_pan_offset = clamped_cam_pos - orbit_offset


func compute_local_transform() -> Transform3D:
	if mode == CameraMode.HULL_PRESET and not presets.is_empty():
		var idx := clampi(active_preset_index, 0, presets.size() - 1)
		var preset: HullCameraPreset = presets[idx]
		return _safe_looking_at(preset.local_position, preset.look_at_local, preset.up_hint)
	if mode == CameraMode.FREE_ORBIT_DRONE:
		var orbit_offset := _compute_drone_offset_from_pivot()
		var cam_pos := _clamp_drone_camera_pos(drone_pan_offset + orbit_offset, orbit_offset)
		return _safe_looking_at(cam_pos, drone_pan_offset, Vector3.UP)
	return Transform3D.IDENTITY


func get_active_view_name() -> String:
	if mode == CameraMode.FIRST_PERSON:
		return "First-Person Cockpit"
	if mode == CameraMode.FREE_ORBIT_DRONE:
		return "Free Orbit Drone"
	if not presets.is_empty():
		var idx := clampi(active_preset_index, 0, presets.size() - 1)
		var preset: HullCameraPreset = presets[idx]
		return preset.display_name
	return "Vanity Camera"


func get_active_fov() -> float:
	if mode == CameraMode.HULL_PRESET and not presets.is_empty():
		var idx := clampi(active_preset_index, 0, presets.size() - 1)
		var preset: HullCameraPreset = presets[idx]
		return preset.fov_deg
	return 75.0


func _sync_lockout() -> void:
	if combat_lockout != null:
		combat_lockout.set_vanity_camera_active(is_vanity_active())


func _compute_drone_offset_from_pivot() -> Vector3:
	var min_r := maxf(drone_min_radius_m, 0.5)
	var max_r := maxf(drone_max_radius_m, min_r)
	var dist := clampf(drone_distance_m, min_r, max_r)
	var pitch := clampf(drone_pitch_rad, -DRONE_MAX_PITCH_RAD, DRONE_MAX_PITCH_RAD)
	var cp := cos(pitch)
	return Vector3(
		sin(drone_yaw_rad) * cp,
		sin(pitch),
		cos(drone_yaw_rad) * cp
	) * dist


func _clamp_drone_camera_pos(cam_pos: Vector3, fallback_dir: Vector3) -> Vector3:
	var min_r := maxf(drone_min_radius_m, 0.5)
	var max_r := maxf(drone_max_radius_m, min_r)
	var dist := cam_pos.length()
	if dist < min_r:
		if dist > 1e-6:
			return cam_pos * (min_r / dist)
		var dir := (
			fallback_dir.normalized()
			if fallback_dir.length_squared() > 1e-6
			else Vector3.BACK
		)
		return dir * min_r
	if dist > max_r:
		return cam_pos * (max_r / dist)
	return cam_pos


func _safe_looking_at(eye: Vector3, target: Vector3, up_hint: Vector3) -> Transform3D:
	var delta := target - eye
	if delta.length_squared() <= 1e-8:
		return Transform3D(Basis.IDENTITY, eye)
	var forward_dir := delta.normalized()
	var up := up_hint.normalized() if up_hint.length_squared() > 1e-8 else Vector3.UP
	if absf(forward_dir.dot(up)) > 0.995:
		up = Vector3.FORWARD if absf(forward_dir.dot(Vector3.FORWARD)) < 0.99 else Vector3.RIGHT
	var xform := Transform3D(Basis.IDENTITY, eye).looking_at(target, up)
	xform.basis = xform.basis.orthonormalized()
	return xform
