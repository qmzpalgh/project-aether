class_name VehicleVanityCamera
extends Node3D
## Shared external Vehicle Vanity Camera rig (hull presets + bounded free-orbit drone)
## synced with CombatLockout and first-person camera handoff.

const VanityCameraModelScript := preload("res://src/core/camera/vanity_camera_model.gd")
const CombatLockoutScript := preload("res://src/core/camera/combat_lockout.gd")

var model: VanityCameraModelScript = null
var camera_3d: Camera3D = null
var vehicle_anchor: Node3D = null
var first_person_camera: Camera3D = null
var combat_lockout: CombatLockoutScript = null
var canopy_reticle_node: Node3D = null

var _mouse_orbit_accum: Vector2 = Vector2.ZERO
var _zoom_accum: float = 0.0
var _rig_ready: bool = false


func _init() -> void:
	model = VanityCameraModelScript.new()


func _ready() -> void:
	_ensure_camera()
	_sync_camera_and_lockout()


## Parameterizes the vanity camera against any vehicle anchor (ShuttleGrid, SRVGrid, etc.).
func setup(
	p_vehicle_anchor: Node3D,
	p_first_person_cam: Camera3D,
	p_lockout: CombatLockoutScript,
	p_presets: Array = [],
	p_canopy_reticle_node: Node3D = null
) -> void:
	_ensure_camera()
	vehicle_anchor = p_vehicle_anchor
	first_person_camera = p_first_person_cam
	combat_lockout = p_lockout
	canopy_reticle_node = p_canopy_reticle_node
	model = VanityCameraModelScript.new(p_presets, p_lockout)

	if vehicle_anchor != null and get_parent() == null:
		vehicle_anchor.add_child(self)
	_apply_transform()
	_sync_camera_and_lockout()


## Updates the first-person camera reference when player attaches or switches seats.
func set_first_person_camera(p_cam: Camera3D) -> void:
	first_person_camera = p_cam
	_sync_camera_and_lockout()


## Updates the canopy boresight reticle node controlled by CombatLockout.
func set_canopy_reticle_node(p_node: Node3D) -> void:
	canopy_reticle_node = p_node
	_sync_camera_and_lockout()


## Returns true if any external vanity camera mode (hull preset or free-orbit drone) is active.
func is_vanity_active() -> bool:
	return model.is_vanity_active()


## Returns true specifically when FREE_ORBIT_DRONE mode is active.
func is_drone_mode_active() -> bool:
	return model.mode == VanityCameraModelScript.CameraMode.FREE_ORBIT_DRONE


## Toggles between FIRST_PERSON and the active HULL_PRESET.
func toggle_vanity_camera() -> bool:
	var active: bool = model.toggle_vanity_camera()
	_apply_transform()
	_sync_camera_and_lockout()
	return active


## Forces return to first-person camera and clears the vanity lockout flag.
func set_first_person() -> void:
	model.set_first_person()
	_apply_transform()
	_sync_camera_and_lockout()


## Cycles forward through hull presets -> FREE_ORBIT_DRONE -> wrap to first preset.
func cycle_next_view() -> void:
	model.cycle_next_view()
	_apply_transform()
	_sync_camera_and_lockout()


## Cycles backward through hull presets and FREE_ORBIT_DRONE.
func cycle_prev_view() -> void:
	model.cycle_prev_view()
	_apply_transform()
	_sync_camera_and_lockout()


## Switches directly to the bounded FREE_ORBIT_DRONE mode.
func select_drone_mode() -> void:
	model.select_drone_mode()
	_apply_transform()
	_sync_camera_and_lockout()


## Captures mouse orbit & scroll zoom events when FREE_ORBIT_DRONE is active.
func handle_unhandled_input(event: InputEvent) -> bool:
	if not is_vanity_active() or model.mode != VanityCameraModelScript.CameraMode.FREE_ORBIT_DRONE:
		return false
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		_mouse_orbit_accum += motion.relative * 0.005
		return true
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_zoom_accum -= 2.5
				return true
			if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_accum += 2.5
				return true
	return false


## Steps drone orbit/translation and refreshes camera transform, FOV, and lockout state.
func step_camera(
	delta: float,
	move_input_local: Vector3 = Vector3.ZERO,
	orbit_delta: Vector2 = Vector2.ZERO,
	zoom_delta: float = 0.0
) -> void:
	_ensure_camera()
	if model.mode == VanityCameraModelScript.CameraMode.FREE_ORBIT_DRONE:
		var combined_orbit := orbit_delta + _mouse_orbit_accum
		var combined_zoom := zoom_delta + _zoom_accum
		_mouse_orbit_accum = Vector2.ZERO
		_zoom_accum = 0.0
		model.update_free_drone(combined_orbit, move_input_local, combined_zoom, delta)
	else:
		_mouse_orbit_accum = Vector2.ZERO
		_zoom_accum = 0.0

	_apply_transform()
	_sync_camera_and_lockout()


## Returns the human-readable name of the current camera view.
func get_active_view_name() -> String:
	return model.get_active_view_name()


func _ensure_camera() -> void:
	if _rig_ready and camera_3d != null:
		return
	_rig_ready = true
	camera_3d = get_node_or_null("VanityCamera3D") as Camera3D
	if camera_3d == null:
		camera_3d = Camera3D.new()
		camera_3d.name = "VanityCamera3D"
		camera_3d.fov = 75.0
		camera_3d.near = 0.05
		camera_3d.far = 8000.0
		camera_3d.current = false
		add_child(camera_3d)


func _apply_transform() -> void:
	var local_xform: Transform3D = model.compute_local_transform()
	if vehicle_anchor != null:
		if get_parent() == vehicle_anchor:
			transform = local_xform
		else:
			global_transform = vehicle_anchor.global_transform * local_xform
	else:
		transform = local_xform


func _sync_camera_and_lockout() -> void:
	_ensure_camera()
	var vanity_active := model.is_vanity_active()
	camera_3d.fov = model.get_active_fov()
	if vanity_active:
		camera_3d.current = true
		if first_person_camera != null:
			first_person_camera.current = false
	else:
		camera_3d.current = false
		if first_person_camera != null:
			first_person_camera.current = true

	if canopy_reticle_node != null:
		if combat_lockout != null:
			canopy_reticle_node.visible = combat_lockout.is_combat_reticle_visible()
		else:
			canopy_reticle_node.visible = not vanity_active
