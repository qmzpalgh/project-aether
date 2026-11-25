class_name DebugHUD
extends CanvasLayer
## Persistent telemetry HUD overlay required on every playable stage.

const DebugHudSnapshotScript := preload("res://src/core/telemetry/debug_hud_snapshot.gd")

var _panel: PanelContainer = null
var _grid_label: Label = null
var _gravity_label: Label = null
var _velocity_label: Label = null
var _heat_label: Label = null
var _mode_label: Label = null
var _flight_status_label: Label = null
var _combat_lockout_label: Label = null
var _systems_status_label: Label = null
var _thermal_warning_label: Label = null
var _tool_status_label: Label = null
var _system_frame_label: Label = null
var _nav_label: Label = null
var _supercruise_label: Label = null
var _surface_label: Label = null
var _srv_label: Label = null
var _extra_label: Label = null
var _prompt_label: Label = null
var _crosshair: ColorRect = null

var _last_snapshot: DebugHudSnapshotScript = null
var _overlay_text: String = ""
var _prompt_text: String = ""
var _ui_built: bool = false


func _ready() -> void:
	layer = 10
	_ensure_ui()
	if _last_snapshot == null:
		update_snapshot(DebugHudSnapshotScript.new())


## Updates all HUD telemetry labels from a pure DebugHudSnapshot.
func update_snapshot(snapshot: DebugHudSnapshotScript) -> void:
	_ensure_ui()
	if snapshot == null:
		return
	_last_snapshot = snapshot
	_grid_label.text = snapshot.format_grid_id()
	_gravity_label.text = snapshot.format_gravity()
	_velocity_label.text = snapshot.format_velocity()
	_heat_label.text = snapshot.format_ship_heat()
	_mode_label.text = "Mode: %s | Mag-Boots: %s" % [
		snapshot.locomotion_mode,
		"LATCHED" if snapshot.mag_boots_latched else "OFF"
	]

	var flight_text := String(snapshot.get("flight_status")) if snapshot.get("flight_status") != null else ""
	if _flight_status_label != null:
		_flight_status_label.text = flight_text
		_flight_status_label.visible = not flight_text.is_empty()

	var lockout_text := String(snapshot.get("combat_lockout_text")) if snapshot.get("combat_lockout_text") != null else ""
	if _combat_lockout_label != null:
		_combat_lockout_label.text = lockout_text
		_combat_lockout_label.visible = not lockout_text.is_empty()
		if lockout_text.contains("LOCKOUT"):
			_combat_lockout_label.add_theme_color_override("font_color", Color(1.0, 0.48, 0.36))
		else:
			_combat_lockout_label.add_theme_color_override("font_color", Color(0.52, 0.96, 0.62))

	_set_optional_row(_systems_status_label, snapshot.systems_status)
	_set_optional_row(_thermal_warning_label, snapshot.thermal_warning_text)
	_set_optional_row(_tool_status_label, snapshot.tool_status)
	_set_optional_row(_system_frame_label, snapshot.system_frame_text)
	_set_optional_row(_nav_label, snapshot.nav_text)
	_set_optional_row(_supercruise_label, snapshot.supercruise_text)
	_set_optional_row(_surface_label, snapshot.surface_text)
	_set_optional_row(_srv_label, snapshot.srv_text)
	_set_optional_row(_extra_label, "\n".join(snapshot.extra_rows))

	_overlay_text = snapshot.format_full_overlay()


## Hides or shows the telemetry panel; values keep updating either way.
func toggle_panel() -> bool:
	_ensure_ui()
	_panel.visible = not _panel.visible
	return _panel.visible


func is_panel_visible() -> bool:
	_ensure_ui()
	return _panel.visible


## Shows or hides the center combat reticle dot (disabled while CombatLockout is active).
func set_combat_reticle_visible(is_visible: bool) -> void:
	_ensure_ui()
	if _crosshair != null:
		_crosshair.visible = is_visible


## Returns true if the center combat reticle is currently visible.
func is_combat_reticle_visible() -> bool:
	_ensure_ui()
	return _crosshair != null and _crosshair.visible


## Returns the optional Stage 2 flight status label text.
func get_flight_status_text() -> String:
	_ensure_ui()
	return _flight_status_label.text if _flight_status_label != null else ""


## Returns the optional Stage 2 combat lockout label text.
func get_combat_lockout_text() -> String:
	_ensure_ui()
	return _combat_lockout_label.text if _combat_lockout_label != null else ""


## Returns the optional Stage 3 power status label text.
func get_systems_status_text() -> String:
	_ensure_ui()
	return _systems_status_label.text


## Returns the optional Stage 3 thermal warning label text.
func get_thermal_warning_text() -> String:
	_ensure_ui()
	return _thermal_warning_label.text


## Returns the optional Stage 3 handheld tool status label text.
func get_tool_status_text() -> String:
	_ensure_ui()
	return _tool_status_label.text


## Returns the optional Stage 4a heliocentric coordinate row.
func get_system_frame_text() -> String:
	_ensure_ui()
	return _system_frame_label.text


## Returns the optional Stage 4a navigation target row.
func get_nav_text() -> String:
	_ensure_ui()
	return _nav_label.text


## Returns the optional Stage 4a Supercruise row.
func get_supercruise_text() -> String:
	_ensure_ui()
	return _supercruise_label.text


## Returns the optional Stage 4b planetary surface row.
func get_surface_text() -> String:
	_ensure_ui()
	return _surface_label.text


## Returns the optional Stage 4b SRV row.
func get_srv_text() -> String:
	_ensure_ui()
	return _srv_label.text


## Returns the Stage 5+ extension rows.
func get_extra_text() -> String:
	_ensure_ui()
	return _extra_label.text


## Displays or clears the bottom-center [F] interaction prompt.
func set_interaction_prompt(prompt: String) -> void:
	_ensure_ui()
	_prompt_text = prompt
	_prompt_label.text = prompt
	_prompt_label.visible = not prompt.is_empty()


## Returns the full formatted multi-line telemetry text block.
func get_overlay_text() -> String:
	_ensure_ui()
	if not _overlay_text.is_empty():
		return _overlay_text
	return "\n".join([
		_grid_label.text,
		_gravity_label.text,
		_velocity_label.text,
		_heat_label.text,
		_mode_label.text,
	])


func get_grid_text() -> String:
	_ensure_ui()
	return _grid_label.text


func get_gravity_text() -> String:
	_ensure_ui()
	return _gravity_label.text


func get_velocity_text() -> String:
	_ensure_ui()
	return _velocity_label.text


func get_heat_text() -> String:
	_ensure_ui()
	return _heat_label.text


func get_mode_text() -> String:
	_ensure_ui()
	return _mode_label.text


func get_prompt_text() -> String:
	_ensure_ui()
	return _prompt_text


func _ensure_ui() -> void:
	if _ui_built:
		return
	_ui_built = true

	_panel = PanelContainer.new()
	_panel.name = "TelemetryPanel"
	_panel.position = Vector2(16.0, 16.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.08, 0.12, 0.74)
	style.border_color = Color(0.28, 0.56, 0.88, 0.85)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.name = "TelemetryRows"
	vbox.add_theme_constant_override("separation", 4)
	margin.add_child(vbox)

	_grid_label = _create_row_label("GridLabel", "Grid ID: StationGrid")
	_gravity_label = _create_row_label("GravityLabel", "Local Gravity: 0.00g (0.00, 0.00, 0.00)")
	_velocity_label = _create_row_label("VelocityLabel", "Local Velocity: 0.00 m/s (0.00, 0.00, 0.00)")
	_heat_label = _create_row_label("HeatLabel", "Ship Heat: N/A")
	_mode_label = _create_row_label("ModeLabel", "Mode: WALK | Mag-Boots: OFF")
	_flight_status_label = _create_row_label("FlightStatusLabel", "")
	_flight_status_label.visible = false
	_combat_lockout_label = _create_row_label("CombatLockoutLabel", "")
	_combat_lockout_label.visible = false
	_systems_status_label = _create_row_label("SystemsStatusLabel", "")
	_systems_status_label.visible = false
	_thermal_warning_label = _create_row_label("ThermalWarningLabel", "")
	_thermal_warning_label.add_theme_color_override("font_color", Color(1.0, 0.36, 0.16))
	_thermal_warning_label.visible = false
	_tool_status_label = _create_row_label("ToolStatusLabel", "")
	_tool_status_label.visible = false
	_system_frame_label = _create_row_label("SystemFrameLabel", "")
	_system_frame_label.visible = false
	_nav_label = _create_row_label("NavLabel", "")
	_nav_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.35))
	_nav_label.visible = false
	_supercruise_label = _create_row_label("SupercruiseLabel", "")
	_supercruise_label.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))
	_supercruise_label.visible = false
	_surface_label = _create_row_label("SurfaceLabel", "")
	_surface_label.add_theme_color_override("font_color", Color(0.62, 0.8, 1.0))
	_surface_label.visible = false
	_srv_label = _create_row_label("SrvLabel", "")
	_srv_label.add_theme_color_override("font_color", Color(0.62, 1.0, 0.7))
	_srv_label.visible = false

	_extra_label = _create_row_label("ExtraLabel", "")
	_extra_label.add_theme_color_override("font_color", Color(0.86, 0.78, 1.0))
	_extra_label.visible = false

	vbox.add_child(_grid_label)
	vbox.add_child(_gravity_label)
	vbox.add_child(_velocity_label)
	vbox.add_child(_heat_label)
	vbox.add_child(_mode_label)
	vbox.add_child(_flight_status_label)
	vbox.add_child(_combat_lockout_label)
	vbox.add_child(_systems_status_label)
	vbox.add_child(_thermal_warning_label)
	vbox.add_child(_tool_status_label)
	vbox.add_child(_system_frame_label)
	vbox.add_child(_nav_label)
	vbox.add_child(_supercruise_label)
	vbox.add_child(_surface_label)
	vbox.add_child(_srv_label)
	vbox.add_child(_extra_label)

	_prompt_label = Label.new()
	_prompt_label.name = "InteractionPrompt"
	_prompt_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt_label.anchor_left = 0.5
	_prompt_label.anchor_right = 0.5
	_prompt_label.anchor_top = 1.0
	_prompt_label.anchor_bottom = 1.0
	_prompt_label.offset_left = -220.0
	_prompt_label.offset_right = 220.0
	_prompt_label.offset_top = -64.0
	_prompt_label.offset_bottom = -28.0
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 18)
	_prompt_label.add_theme_color_override("font_color", Color(0.55, 0.98, 0.62))
	_prompt_label.visible = false
	add_child(_prompt_label)

	_crosshair = ColorRect.new()
	_crosshair.name = "ReticleDot"
	_crosshair.anchor_left = 0.5
	_crosshair.anchor_right = 0.5
	_crosshair.anchor_top = 0.5
	_crosshair.anchor_bottom = 0.5
	_crosshair.offset_left = -2.0
	_crosshair.offset_right = 2.0
	_crosshair.offset_top = -2.0
	_crosshair.offset_bottom = 2.0
	_crosshair.color = Color(0.9, 0.96, 1.0, 0.75)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_crosshair)


func _set_optional_row(label: Label, text: String) -> void:
	label.text = text
	label.visible = not text.is_empty()


func _create_row_label(label_name: String, initial_text: String) -> Label:
	var lbl := Label.new()
	lbl.name = label_name
	lbl.text = initial_text
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	return lbl
