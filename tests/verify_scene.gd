extends SceneTree
## Headless Stage 1 scene instantiation, Jolt physics stepping, and HUD verification script.
##
## Usage:
##   godot --headless --path . -s res://tests/verify_scene.gd

const STAGE1_SCENE_PATH := "res://scenes/stage1_station.tscn"
const REQUIRED_INPUT_ACTIONS := [
	"move_forward",
	"move_backward",
	"move_left",
	"move_right",
	"eva_up",
	"eva_down",
	"eva_roll_left",
	"eva_roll_right",
	"sprint",
	"toggle_mag_boots",
	"interact",
	"toggle_mouse_capture",
]


class _ErrorCaptureLogger extends Logger:
	var errors: PackedStringArray = PackedStringArray()

	func _log_error(
		function: String,
		file: String,
		line: int,
		code: String,
		rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type == Logger.ERROR_TYPE_WARNING:
			return
		var msg := rationale if not rationale.is_empty() else code
		errors.append("%s (%s:%d in %s)" % [msg, file, line, function])


var _error_logger: _ErrorCaptureLogger = null
var _scene: Node = null
var _station_grid: Node = null
var _spoke_tram: Node = null
var _shuttle_grid: Node = null
var _player: CharacterBody3D = null
var _debug_hud: CanvasLayer = null
var _grid_manager: Node = null

var _phase: int = 0
var _phase_ticks: int = 0
var _total_ticks: int = 0
var _failures: PackedStringArray = PackedStringArray()

var _down_prev_rel_y: float = 0.0
var _down_max_rel_y: float = -999.0
var _down_min_rel_x: float = 999.0
var _down_max_ceil_jitter: float = 0.0
var _down_ceiling_ticks: int = 0
var _down_reached_ceiling: bool = false


func _initialize() -> void:
	_error_logger = _ErrorCaptureLogger.new()
	OS.add_logger(_error_logger)

	_verify_project_settings()
	_verify_input_actions()
	if not _failures.is_empty():
		_finish_and_quit(1)
		return

	var packed := ResourceLoader.load(STAGE1_SCENE_PATH) as PackedScene
	if packed == null:
		_fail("Failed to load PackedScene: %s" % STAGE1_SCENE_PATH)
		_finish_and_quit(1)
		return

	_scene = packed.instantiate()
	if _scene == null:
		_fail("Failed to instantiate %s" % STAGE1_SCENE_PATH)
		_finish_and_quit(1)
		return

	root.add_child(_scene)

	_grid_manager = _scene.get_node_or_null("GridManager")
	_station_grid = _scene.get_node_or_null("StationGrid")
	_spoke_tram = _scene.get_node_or_null("StationGrid/SpokeTram")
	_shuttle_grid = _scene.get_node_or_null("StationGrid/ShuttleGrid")
	_player = _scene.get_node_or_null("Player") as CharacterBody3D
	_debug_hud = _scene.get_node_or_null("DebugHUD") as CanvasLayer

	_assert_true(_grid_manager != null, "GridManager node missing")
	_assert_true(_station_grid != null, "StationGrid node missing")
	_assert_true(_spoke_tram != null, "StationGrid/SpokeTram node missing")
	_assert_true(_shuttle_grid != null, "StationGrid/ShuttleGrid node missing")
	_assert_true(_player != null, "Player node missing")
	_assert_true(_debug_hud != null, "DebugHUD node missing")

	if _shuttle_grid != null:
		var csg_count := _count_csg_nodes(_shuttle_grid)
		_assert_true(csg_count == 0, "ShuttleGrid must contain 0 CSGShape3D nodes, found %d" % csg_count)

	if DisplayServer.get_name() == "headless":
		_assert_true(
			Input.mouse_mode != Input.MOUSE_MODE_CAPTURED,
			"Mouse must not be captured in headless mode"
		)

	if not _failures.is_empty():
		_finish_and_quit(1)


func _physics_process(_delta: float) -> bool:
	_total_ticks += 1
	_phase_ticks += 1

	if (_error_logger != null and not _error_logger.errors.is_empty()) or not _failures.is_empty():
		_finish_and_quit(1)
		return true

	if _total_ticks > 900:
		_fail("Timed out waiting for Stage 1 verification phases")
		_finish_and_quit(1)
		return true

	match _phase:
		0:
			# Let Player settle onto StationGrid Ring Concourse floor (~1.00g).
			if _phase_ticks >= 25:
				_check_ring_spawn_state()
				if not _failures.is_empty():
					_finish_and_quit(1)
					return true
				_start_tram_dispatch_phase()
		1:
			# Verify SpokeTram advances toward Hub, then test Hub 0.0g EVA & Mag-Boots.
			if _phase_ticks >= 30:
				_check_tram_moving_and_test_hub_eva()
				if not _failures.is_empty():
					_finish_and_quit(1)
					return true
		2:
			# Confirm Hub EVA_FLOAT, then latch Mag-Boots onto FerrousTransferWalkway.
			if _phase_ticks >= 5:
				_check_hub_eva_and_latch_mag_boots()
				if not _failures.is_empty():
					_finish_and_quit(1)
					return true
		3:
			# Confirm MAG_BOOT latched, then test StationGrid -> ShuttleGrid handoff.
			if _phase_ticks >= 10:
				_check_mag_boot_and_test_shuttle_handoff()
				if not _failures.is_empty():
					_finish_and_quit(1)
					return true
		4:
			# Confirm ShuttleGrid active, 0.00g, HUD Ship Heat 0.0%, and airlock console trigger.
			if _phase_ticks >= 5:
				_check_shuttle_handoff_and_console()
				_verify_console_non_coplanar()
				if not _failures.is_empty():
					_finish_and_quit(1)
					return true
				_start_downward_tram_corner_phase()
		5:
			# Verify downward MOVING_TO_RING corner float has zero ceiling jitter and detaches smoothly.
			if _step_and_check_downward_tram_corner():
				_finish_and_quit(0 if _failures.is_empty() and _error_logger.errors.is_empty() else 1)
				return true

	return false


func _verify_project_settings() -> void:
	var engine := String(ProjectSettings.get_setting("physics/3d/physics_engine", ""))
	_assert_true(engine == "Jolt Physics", "Expected physics/3d/physics_engine='Jolt Physics', got '%s'" % engine)

	var main_scene := String(ProjectSettings.get_setting("application/run/main_scene", ""))
	_assert_true(
		main_scene == STAGE1_SCENE_PATH,
		"Expected application/run/main_scene='%s', got '%s'" % [STAGE1_SCENE_PATH, main_scene]
	)


func _verify_input_actions() -> void:
	for action in REQUIRED_INPUT_ACTIONS:
		_assert_true(InputMap.has_action(action), "Missing InputMap action: %s" % action)


func _check_ring_spawn_state() -> void:
	var grid_id := String(_player.call("get_active_grid_id"))
	var mode_name := String(_player.call("get_locomotion_mode_name"))
	var grav_g := (_player.call("get_gravity_g") as Vector3).length()
	var hud_text := String(_debug_hud.call("get_overlay_text"))

	_assert_true(grid_id == "StationGrid", "Expected initial grid StationGrid, got %s" % grid_id)
	_assert_true(_player.is_on_floor(), "Expected player settled on Ring floor")
	_assert_true(mode_name == "WALK", "Expected WALK mode on Ring, got %s" % mode_name)
	_assert_true(grav_g >= 0.95 and grav_g <= 1.05, "Expected ~1.00g at Ring, got %.4fg" % grav_g)
	_assert_true(hud_text.contains("Grid ID: StationGrid"), "HUD missing Grid ID: StationGrid")
	_assert_true(hud_text.contains("Local Gravity:"), "HUD missing Local Gravity:")
	_assert_true(hud_text.contains("Local Velocity:"), "HUD missing Local Velocity:")
	_assert_true(hud_text.contains("Ship Heat: N/A"), "HUD missing Ship Heat: N/A on StationGrid")
	print("[PASS] Ring spawn settled: grid=%s mode=%s g=%.3fg" % [grid_id, mode_name, grav_g])


func _start_tram_dispatch_phase() -> void:
	var started := bool(_spoke_tram.call("dispatch_toggle"))
	_assert_true(started, "SpokeTram.dispatch_toggle() should start transit from AT_RING")
	_assert_true(
		String(_spoke_tram.call("get_state_name")) == "MOVING_TO_HUB",
		"Expected tram state MOVING_TO_HUB"
	)
	_assert_true(
		not bool(_spoke_tram.call("are_doors_open")),
		"Expected tram safety doors closed while moving"
	)
	_phase = 1
	_phase_ticks = 0


func _check_tram_moving_and_test_hub_eva() -> void:
	var tram_y := float(_spoke_tram.call("get_current_y"))
	_assert_true(tram_y > -500.0, "Expected SpokeTram to move upward toward Hub, y=%.3f" % tram_y)
	print("[PASS] SpokeTram moving toward Hub: state=%s y=%.2fm" % [String(_spoke_tram.call("get_state_name")), tram_y])

	_player.call("teleport_for_test_in_grid", "StationGrid", Vector3(0.0, -1.0, 2.0), Vector3.ZERO)
	_phase = 2
	_phase_ticks = 0


func _check_hub_eva_and_latch_mag_boots() -> void:
	var grav_g := (_player.call("get_gravity_g") as Vector3).length()
	var mode_name := String(_player.call("get_locomotion_mode_name"))
	_assert_true(grav_g < 0.05, "Expected < 0.05g in Hub, got %.4fg" % grav_g)
	_assert_true(mode_name == "EVA_FLOAT", "Expected EVA_FLOAT mode in Hub, got %s" % mode_name)
	print("[PASS] Hub zero-G EVA confirmed: g=%.4fg mode=%s" % [grav_g, mode_name])

	var latched := bool(_player.call("toggle_mag_boots_for_test"))
	_assert_true(latched, "Expected Mag-Boots to latch onto FerrousTransferWalkway in Hub")
	_phase = 3
	_phase_ticks = 0


func _check_mag_boot_and_test_shuttle_handoff() -> void:
	var latched := bool(_player.call("is_mag_boots_latched"))
	var mode_name := String(_player.call("get_locomotion_mode_name"))
	_assert_true(latched, "Expected is_mag_boots_latched() == true")
	_assert_true(mode_name == "MAG_BOOT", "Expected MAG_BOOT mode, got %s" % mode_name)
	print("[PASS] Hub Mag-Boots latched: mode=%s" % mode_name)

	# Release mag-boots before testing StationGrid -> ShuttleGrid handoff.
	_player.call("toggle_mag_boots_for_test")
	_player.call("teleport_for_test_in_grid", "StationGrid", Vector3(0.0, 0.0, 22.0), Vector3(0.0, 0.0, 1.5))
	_phase = 4
	_phase_ticks = 0


func _check_shuttle_handoff_and_console() -> void:
	var grid_id := String(_player.call("get_active_grid_id"))
	var grav_g := (_player.call("get_gravity_g") as Vector3).length()
	var hud_text := String(_debug_hud.call("get_overlay_text"))
	var speed := _player.velocity.length()

	_assert_true(grid_id == "ShuttleGrid", "Expected handoff to ShuttleGrid, got %s" % grid_id)
	_assert_true(grav_g <= 1e-5, "Expected 0.00g inside ShuttleGrid, got %.5fg" % grav_g)
	_assert_true(hud_text.contains("Grid ID: ShuttleGrid"), "HUD missing Grid ID: ShuttleGrid")
	_assert_true(hud_text.contains("Ship Heat: 0.0%"), "HUD missing Ship Heat: 0.0% inside ShuttleGrid")
	_assert_true(speed > 0.5, "Expected velocity continuity across ShuttleGrid handoff, got %.4f" % speed)

	var hatch_console := _shuttle_grid.get_node_or_null("ShuttleHull/Room_Airlock/AirlockHatchConsole")
	var hatch_body := _shuttle_grid.get_node_or_null("ShuttleHull/Room_Airlock/AftAirlockHatch")
	_assert_true(hatch_console != null and hatch_body != null, "Airlock hatch or console missing")
	if hatch_console != null and hatch_body != null:
		var was_open := bool(hatch_body.get_meta("is_open"))
		hatch_console.call("trigger", _player)
		var now_open := bool(hatch_body.get_meta("is_open"))
		_assert_true(was_open and not now_open, "Airlock console should toggle hatch from OPEN to CLOSED")

	print("[PASS] ShuttleGrid handoff & HUD confirmed: grid=%s g=%.3fg vel=%.2f m/s" % [grid_id, grav_g, speed])


func _verify_console_non_coplanar() -> void:
	var console_pairs: Array = [
		["StationGrid/StationGeometry/RingTramCallConsole/ConsoleMesh", "StationGrid/StationGeometry/RingCallPedestal/Mesh"],
		["StationGrid/StationGeometry/HubTramCallConsole/ConsoleMesh", "StationGrid/StationGeometry/HubCallPedestal/Mesh"],
		["StationGrid/SpokeTram/TramDispatchConsole/ConsoleMesh", "StationGrid/SpokeTram/ConsolePedestalMesh"],
	]
	for pair in console_pairs:
		var c_node := _scene.get_node_or_null(String(pair[0])) as MeshInstance3D
		var p_node := _scene.get_node_or_null(String(pair[1])) as MeshInstance3D
		_assert_true(c_node != null and p_node != null, "Missing console mesh pair: %s" % str(pair))
		if c_node == null or p_node == null:
			continue
		var c_mesh := c_node.mesh as BoxMesh
		var p_mesh := p_node.mesh as BoxMesh
		_assert_true(
			c_mesh.size.x < p_mesh.size.x - 0.05 and c_mesh.size.z < p_mesh.size.z - 0.05,
			"Console %s shares coplanar X/Z faces with pedestal %s" % [pair[0], pair[1]]
		)

	var hatch_console := _shuttle_grid.get_node_or_null("ShuttleHull/Room_Airlock/AirlockHatchConsole") as Node3D
	_assert_true(hatch_console != null, "Missing AirlockHatchConsole")
	if hatch_console != null:
		var h_mesh := (hatch_console.get_node("ConsoleMesh") as MeshInstance3D).mesh as BoxMesh
		var max_x := hatch_console.position.x + h_mesh.size.x * 0.5
		_assert_true(max_x > 2.0, "AirlockHatchConsole should seat into AirlockWallEast (x >= 2.0), max_x=%.4f" % max_x)

	print("[PASS] Interactive consoles seated with non-coplanar bounds.")


func _start_downward_tram_corner_phase() -> void:
	_spoke_tram.sync_to_physics = false
	_spoke_tram.kinematics.current_y = -2.0
	_spoke_tram.kinematics.current_speed_mps = 0.0
	_spoke_tram.kinematics.state = _spoke_tram.kinematics.TramState.AT_HUB
	_spoke_tram.position = Vector3(0.0, -2.0, 0.0)
	_spoke_tram.reset_physics_interpolation()
	_spoke_tram.sync_to_physics = true
	_player.call("teleport_for_test_in_grid", "StationGrid", Vector3(0.0, -1.0, -5.0), Vector3.ZERO)
	var started := bool(_spoke_tram.call("dispatch_toggle"))
	_assert_true(started, "Expected downward SpokeTram dispatch from AT_HUB")
	_assert_true(
		String(_spoke_tram.call("get_state_name")) == "MOVING_TO_RING",
		"Expected tram state MOVING_TO_RING"
	)

	_down_prev_rel_y = _player.global_position.y - (_spoke_tram as Node3D).position.y
	_down_max_rel_y = _down_prev_rel_y
	_down_min_rel_x = _player.global_position.x - (_spoke_tram as Node3D).position.x
	_down_max_ceil_jitter = 0.0
	_down_ceiling_ticks = 0
	_down_reached_ceiling = false
	_phase = 5
	_phase_ticks = 0


func _step_and_check_downward_tram_corner() -> bool:
	var tram_pos := (_spoke_tram as Node3D).position
	var rel_y := _player.global_position.y - tram_pos.y
	var rel_x := _player.global_position.x - tram_pos.x
	_down_max_rel_y = maxf(_down_max_rel_y, rel_y)
	_down_min_rel_x = minf(_down_min_rel_x, rel_x)

	if rel_y >= 2.70:
		_down_reached_ceiling = true
		_down_ceiling_ticks += 1
		if _down_ceiling_ticks > 2:
			_down_max_ceil_jitter = maxf(_down_max_ceil_jitter, absf(rel_y - _down_prev_rel_y))

	_down_prev_rel_y = rel_y

	if _down_reached_ceiling and rel_y < 2.50:
		_assert_true(_down_max_rel_y <= 2.78, "Player penetrated tram ceiling: max_rel_y=%.4f" % _down_max_rel_y)
		_assert_true(
			_down_max_ceil_jitter <= 0.02,
			"Excessive tram ceiling jitter detected: %.5f m" % _down_max_ceil_jitter
		)
		_assert_true(
			_down_min_rel_x < -1.0,
			"Expected Coriolis drift into west corner during descent, min_rel_x=%.3f" % _down_min_rel_x
		)
		print(
			"[PASS] Downward tram corner float & release smooth: max_rel_y=%.3f jitter=%.5f min_rel_x=%.2f release_rel_y=%.3f" % [
				_down_max_rel_y,
				_down_max_ceil_jitter,
				_down_min_rel_x,
				rel_y,
			]
		)
		return true

	if _phase_ticks >= 480:
		_fail(
			"Downward tram corner phase did not complete release (reached_ceil=%s rel_y=%.3f min_rel_x=%.3f)" % [
				str(_down_reached_ceiling),
				rel_y,
				_down_min_rel_x,
			]
		)
		return true

	return false


func _count_csg_nodes(node: Node) -> int:
	var count := 1 if node is CSGShape3D else 0
	for child in node.get_children():
		count += _count_csg_nodes(child)
	return count


func _assert_true(condition: bool, message: String) -> void:
	if not condition:
		_fail(message)


func _fail(message: String) -> void:
	_failures.append(message)


func _finish_and_quit(code: int) -> void:
	if _error_logger != null and not _error_logger.errors.is_empty():
		for err in _error_logger.errors:
			_failures.append("Engine/Script error: %s" % err)
		code = 1

	if not _failures.is_empty():
		for msg in _failures:
			printerr("[FAIL] %s" % msg)
		code = 1
	else:
		print("[PASS] Stage 1 scene verification passed with 0 errors.")

	if _scene != null and is_instance_valid(_scene):
		_scene.free()
		_scene = null
	if _error_logger != null:
		OS.remove_logger(_error_logger)
		_error_logger = null
	quit(code)
