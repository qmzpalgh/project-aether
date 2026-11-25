class_name ShuttleBuilder
extends RefCounted
## Constructs the canonical 5-room greybox ShuttleGrid using ONLY primitive BoxMesh + StaticBody3D colliders.
##
## Zero CSGShape3D nodes are permitted inside ShuttleGrid.

const DebugMaterialsScript := preload("res://src/physics/debug_materials.gd")
const InteractableConsoleScript := preload("res://src/physics/interactable_console.gd")
const ShipModuleNodeScript := preload("res://src/entities/ship_module_node.gd")

const LAYER_SHUTTLE_STATIC := 2
const LAYER_SHUTTLE_FERROUS := 10  # Layer 2 (ShuttleStatic) | Layer 4 (FerrousSurface)


## Builds the canonical 5-room shuttle under `shuttle_root` and returns interactive handles.
static func build(
	shuttle_root: Node3D,
	enable_stage2_cockpit: bool = false,
	enable_stage3_systems: bool = false
) -> Dictionary:
	var stage2_cockpit := enable_stage2_cockpit or enable_stage3_systems
	var orange := DebugMaterialsScript.orange_zero_g()
	var green := DebugMaterialsScript.green_interactive()
	var glass := DebugMaterialsScript.canopy_glass()

	var hull_root := Node3D.new()
	hull_root.name = "ShuttleHull"
	shuttle_root.add_child(hull_root)

	var airlock_refs := _build_airlock(hull_root, orange, green)
	var eng_refs := _build_engineering_bay(hull_root, orange, green, enable_stage3_systems)
	_build_cargo_hold(hull_root, orange)
	var cockpit_refs := _build_cockpit(
		hull_root,
		orange,
		green,
		glass,
		stage2_cockpit,
		enable_stage3_systems
	)
	_build_lower_srv_bay(hull_root, orange)

	var pods_root: Node3D = null
	if stage2_cockpit:
		pods_root = _build_exterior_pods(hull_root, orange)

	var result := {
		"hull_root": hull_root,
		"hatch_console": airlock_refs["console"],
		"hatch_body": airlock_refs["hatch_body"],
		"cockpit_mfd_label": cockpit_refs["mfd_center"],
	}
	if stage2_cockpit:
		result["pilot_seat_console"] = cockpit_refs["seat_console"]
		result["pilot_seat_anchor"] = cockpit_refs["seat_anchor"]
		result["pilot_stand_anchor"] = cockpit_refs["stand_anchor"]
		result["cockpit_dock_mfd_label"] = cockpit_refs["mfd_dock"]
		result["cockpit_sys_mfd_label"] = cockpit_refs["mfd_sys"]
		result["canopy_hud"] = cockpit_refs["canopy_hud"]
		result["boresight_reticle"] = cockpit_refs["boresight_reticle"]
		result["prograde_marker"] = cockpit_refs["prograde_marker"]
		result["retrograde_marker"] = cockpit_refs["retrograde_marker"]
		result["exterior_pods"] = pods_root
	if enable_stage3_systems:
		result["ship_modules"] = eng_refs["ship_modules"]
		result["engineering_status_panel"] = eng_refs["status_panel"]
		result["power_mfd_label"] = cockpit_refs["mfd_power"]
		result["thermal_mfd_label"] = cockpit_refs["mfd_thermal"]
		result["silent_running_console"] = cockpit_refs["silent_console"]
	return result


## Adds the Stage 4a navigation / Supercruise MFD to the upper-right canopy frame (clear of the Debug HUD) of a built shuttle.
static func add_nav_mfd(shuttle_root: Node3D) -> Label3D:
	var room := shuttle_root.get_node("ShuttleHull/Room_Cockpit") as Node3D
	var label := _add_label(room, "CockpitNavMfdLabel", Vector3(0.8, 0.74, -8.9), "NAV MFD", 22, Vector3(0.1, -0.35, 0.0))
	label.pixel_size = 0.0016
	label.modulate = Color(1.0, 0.8, 0.35)
	label.outline_size = 4
	return label


static func _build_airlock(parent: Node3D, orange: Material, green: Material) -> Dictionary:
	var room := Node3D.new()
	room.name = "Room_Airlock"
	parent.add_child(room)

	# Airlock: z in [+7.0, +10.5], x in [-2.0, +2.0], floor top y = -1.5, ceiling bottom y = +1.5.
	_add_box_body(room, "AirlockFloor", Vector3(0.0, -1.6, 8.75), Vector3(4.0, 0.2, 3.5), orange, LAYER_SHUTTLE_FERROUS, true)
	_add_box_body(room, "AirlockCeiling", Vector3(0.0, 1.6, 8.75), Vector3(4.0, 0.2, 3.5), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "AirlockWallWest", Vector3(-2.1, 0.0, 8.75), Vector3(0.2, 3.4, 3.5), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "AirlockWallEast", Vector3(2.1, 0.0, 8.75), Vector3(0.2, 3.4, 3.5), orange, LAYER_SHUTTLE_STATIC)

	# Aft bulkhead at z = +10.5 with doorway opening x in [-1.1, +1.1], y in [-1.5, +1.2].
	_add_box_body(room, "AftFrameWest", Vector3(-1.55, 0.0, 10.5), Vector3(0.9, 3.4, 0.2), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "AftFrameEast", Vector3(1.55, 0.0, 10.5), Vector3(0.9, 3.4, 0.2), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "AftFrameLintel", Vector3(0.0, 1.45, 10.5), Vector3(2.2, 0.5, 0.2), orange, LAYER_SHUTTLE_STATIC)

	# Aft exterior boarding hatch panel: starts OPEN so player can traverse straight in.
	var hatch_body := StaticBody3D.new()
	hatch_body.name = "AftAirlockHatch"
	hatch_body.collision_layer = LAYER_SHUTTLE_STATIC
	hatch_body.collision_mask = 0
	hatch_body.position = Vector3(-1.6, -0.15, 10.32)  # Retracted aside (OPEN)
	hatch_body.set_meta("is_open", true)
	room.add_child(hatch_body)

	var hatch_mesh := MeshInstance3D.new()
	hatch_mesh.name = "HatchMesh"
	var hatch_box := BoxMesh.new()
	hatch_box.size = Vector3(2.2, 2.7, 0.14)
	hatch_mesh.mesh = hatch_box
	hatch_mesh.material_override = green
	hatch_body.add_child(hatch_mesh)

	var hatch_col := CollisionShape3D.new()
	hatch_col.name = "HatchCollider"
	var hatch_shape := BoxShape3D.new()
	hatch_shape.size = Vector3(2.2, 2.7, 0.14)
	hatch_col.shape = hatch_shape
	hatch_col.disabled = true  # Starts OPEN
	hatch_body.add_child(hatch_col)

	# Green InteractableConsole inside airlock seated 5 mm into AirlockWallEast to toggle hatch via [F].
	var hatch_console := InteractableConsoleScript.new()
	hatch_console.name = "AirlockHatchConsole"
	hatch_console.position = Vector3(1.885, -0.25, 9.6)
	hatch_console.setup("airlock_hatch", "[F] Toggle Airlock Hatch (OPEN)", green, Vector3(0.24, 0.32, 0.32))
	hatch_console.interacted.connect(func(_actor: Node) -> void:
		var currently_open := bool(hatch_body.get_meta("is_open"))
		var next_open := not currently_open
		hatch_body.set_meta("is_open", next_open)
		hatch_col.disabled = next_open
		hatch_body.position = Vector3(-1.6 if next_open else 0.0, -0.15, 10.32)
		hatch_console.prompt_text = "[F] Toggle Airlock Hatch (%s)" % ("OPEN" if next_open else "CLOSED")
	)
	room.add_child(hatch_console)

	# Forward bulkhead at z = +7.0 separating Airlock and Engineering Bay (doorway x in [-1.2, +1.2], y in [-1.5, +1.2]).
	_add_box_body(room, "FwdBulkheadWest", Vector3(-2.45, 0.0, 7.0), Vector3(2.5, 3.4, 0.2), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "FwdBulkheadEast", Vector3(2.45, 0.0, 7.0), Vector3(2.5, 3.4, 0.2), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "FwdBulkheadLintel", Vector3(0.0, 1.45, 7.0), Vector3(2.4, 0.5, 0.2), orange, LAYER_SHUTTLE_STATIC)

	_add_label(room, "AirlockLabel", Vector3(0.0, 1.05, 8.8), "AIRLOCK", 32)

	return {
		"console": hatch_console,
		"hatch_body": hatch_body,
	}


static func _build_engineering_bay(
	parent: Node3D,
	orange: Material,
	green: Material,
	enable_stage3_systems: bool = false
) -> Dictionary:
	var room := Node3D.new()
	room.name = "Room_EngineeringBay"
	parent.add_child(room)

	# Engineering Bay: z in [+1.5, +7.0], x in [-3.5, +3.5].
	_add_box_body(room, "EngFloor", Vector3(0.0, -1.6, 4.25), Vector3(7.0, 0.2, 5.5), orange, LAYER_SHUTTLE_FERROUS, true)
	_add_box_body(room, "EngCeiling", Vector3(0.0, 1.6, 4.25), Vector3(7.0, 0.2, 5.5), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "EngWallWest", Vector3(-3.6, 0.0, 4.25), Vector3(0.2, 3.4, 5.5), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "EngWallEast", Vector3(3.6, 0.0, 4.25), Vector3(0.2, 3.4, 5.5), orange, LAYER_SHUTTLE_STATIC)

	# Reactor Core at (0, 0, +4.2), leaving >= 2.0 m side aisles (x in [-3.0, -0.9] and [+0.9, +3.0]).
	# Radiator Manifolds at x = +-3.2.
	var refs := {}
	if enable_stage3_systems:
		refs = _build_stage3_engineering_modules(room, green)
	else:
		_add_box_body(room, "ReactorCore", Vector3(0.0, -0.1, 4.2), Vector3(1.8, 2.8, 1.8), orange, LAYER_SHUTTLE_STATIC)
		_add_box_body(room, "RadiatorManifoldPort", Vector3(-3.2, -0.2, 4.2), Vector3(0.4, 2.0, 3.0), orange, LAYER_SHUTTLE_STATIC)
		_add_box_body(room, "RadiatorManifoldStbd", Vector3(3.2, -0.2, 4.2), Vector3(0.4, 2.0, 3.0), orange, LAYER_SHUTTLE_STATIC)
	var reactor_text := "REACTOR CORE" if enable_stage3_systems else "REACTOR CORE (STAGE 3)"
	_add_label(room, "ReactorLabel", Vector3(0.0, 0.9, 5.2), reactor_text, 28)
	_add_label(room, "RadiatorLabel", Vector3(-2.9, 0.95, 4.2), "RADIATOR MANIFOLD", 24, Vector3(0.0, PI * 0.5, 0.0))

	# FSD Housing socket on port-aft corner (leaving z = +2.0 clear for boarding/testing).
	_add_box_body(room, "FSDHousing", Vector3(-2.4, -0.4, 6.0), Vector3(1.0, 1.8, 1.2), orange, LAYER_SHUTTLE_STATIC)
	_add_label(room, "FSDLabel", Vector3(-2.4, 0.75, 5.3), "FSD HOUSING", 24)

	# Forward bulkhead at z = +1.5 between Engineering and Cargo Hold (doorway x in [-1.4, +1.4], y in [-1.5, +1.2]).
	_add_box_body(room, "EngCargoBulkheadW", Vector3(-2.55, 0.0, 1.5), Vector3(2.3, 3.4, 0.2), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "EngCargoBulkheadE", Vector3(2.55, 0.0, 1.5), Vector3(2.3, 3.4, 0.2), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "EngCargoBulkheadLintel", Vector3(0.0, 1.45, 1.5), Vector3(2.8, 0.5, 0.2), orange, LAYER_SHUTTLE_STATIC)
	return refs


## Replaces the Stage 1-2 static Engineering props with damageable ShipModuleNode casings.
static func _build_stage3_engineering_modules(room: Node3D, green: Material) -> Dictionary:
	var modules := {}
	# [module_id, node_name, center, size, status label offset toward the aisles]
	var specs := [
		["reactor_core", "ReactorCore", Vector3(0.0, -0.1, 4.2), Vector3(1.8, 2.8, 1.8), Vector3(0.0, 1.25, -1.05)],
		["radiator_port", "RadiatorManifoldPort", Vector3(-3.2, -0.2, 4.2), Vector3(0.4, 2.0, 3.0), Vector3(0.45, 1.4, 0.0)],
		["radiator_stbd", "RadiatorManifoldStbd", Vector3(3.2, -0.2, 4.2), Vector3(0.4, 2.0, 3.0), Vector3(-0.45, 1.4, 0.0)],
		["power_conduit", "PowerConduit", Vector3(2.4, -0.4, 6.0), Vector3(1.0, 1.8, 1.2), Vector3(0.0, 1.2, 0.0)],
	]
	for spec in specs:
		var node := ShipModuleNodeScript.new()
		node.name = spec[1]
		node.position = spec[2]
		room.add_child(node)
		node.setup(spec[0], spec[3], green)
		node.set_status_label_position(spec[4])
		modules[spec[0]] = node

	# Mounted on the starboard half of the Engineering/Cargo bulkhead, clear of the doorway.
	var panel := _add_label(room, "EngineeringStatusPanel", Vector3(2.45, 0.6, 1.62), "ENGINEERING STATUS", 24)
	panel.pixel_size = 0.0034
	panel.modulate = Color(0.62, 1.0, 0.7)
	panel.outline_size = 4

	return {
		"ship_modules": modules,
		"status_panel": panel,
	}


static func _build_cargo_hold(parent: Node3D, orange: Material) -> void:
	var room := Node3D.new()
	room.name = "Room_CargoHold"
	parent.add_child(room)

	# Cargo Hold: z in [-4.5, +1.5], x in [-3.5, +3.5].
	_add_box_body(room, "CargoFloor", Vector3(0.0, -1.6, -1.5), Vector3(7.0, 0.2, 6.0), orange, LAYER_SHUTTLE_FERROUS, true)
	_add_box_body(room, "CargoCeiling", Vector3(0.0, 1.6, -1.5), Vector3(7.0, 0.2, 6.0), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "CargoWallWest", Vector3(-3.6, 0.0, -1.5), Vector3(0.2, 3.4, 6.0), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "CargoWallEast", Vector3(3.6, 0.0, -1.5), Vector3(0.2, 3.4, 6.0), orange, LAYER_SHUTTLE_STATIC)

	# Lower SRV bay floor hatch outline (visual strips flush with deck).
	_add_visual_box(room, "SrvHatchStripN", Vector3(0.0, -1.48, -3.4), Vector3(3.6, 0.04, 0.12), orange)
	_add_visual_box(room, "SrvHatchStripS", Vector3(0.0, -1.48, 0.4), Vector3(3.6, 0.04, 0.12), orange)
	_add_visual_box(room, "SrvHatchStripW", Vector3(-1.8, -1.48, -1.5), Vector3(0.12, 0.04, 3.92), orange)
	_add_visual_box(room, "SrvHatchStripE", Vector3(1.8, -1.48, -1.5), Vector3(0.12, 0.04, 3.92), orange)
	_add_label(room, "CargoSrvLabel", Vector3(0.0, -1.43, -1.5), "LOWER SRV BAY (STAGE 4b)", 28, Vector3(-PI * 0.5, 0.0, 0.0))

	# Forward bulkhead at z = -4.5 narrowing into Cockpit (doorway x in [-1.2, +1.2], y in [-1.5, +1.2]).
	_add_box_body(room, "CargoCockpitBulkheadW", Vector3(-2.45, 0.0, -4.5), Vector3(2.5, 3.4, 0.2), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "CargoCockpitBulkheadE", Vector3(2.45, 0.0, -4.5), Vector3(2.5, 3.4, 0.2), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "CargoCockpitLintel", Vector3(0.0, 1.45, -4.5), Vector3(2.4, 0.5, 0.2), orange, LAYER_SHUTTLE_STATIC)


static func _build_cockpit(
	parent: Node3D,
	orange: Material,
	green: Material,
	glass: Material,
	enable_stage2_cockpit: bool = false,
	enable_stage3_systems: bool = false
) -> Dictionary:
	var room := Node3D.new()
	room.name = "Room_Cockpit"
	parent.add_child(room)

	# Cockpit: z in [-10.0, -4.5], x in [-2.5, +2.5].
	_add_box_body(room, "CockpitFloor", Vector3(0.0, -1.6, -7.25), Vector3(5.0, 0.2, 5.5), orange, LAYER_SHUTTLE_FERROUS, true)
	_add_box_body(room, "CockpitAftRoof", Vector3(0.0, 1.6, -5.5), Vector3(5.0, 0.2, 2.0), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "CockpitLowerWallW", Vector3(-2.6, -0.8, -7.25), Vector3(0.2, 1.8, 5.5), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "CockpitLowerWallE", Vector3(2.6, -0.8, -7.25), Vector3(0.2, 1.8, 5.5), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "CockpitNoseConsole", Vector3(0.0, -0.95, -9.6), Vector3(5.0, 1.5, 0.8), orange, LAYER_SHUTTLE_STATIC)

	# Translucent cockpit canopy glass panes.
	_add_box_body(room, "CanopyPaneFront", Vector3(0.0, 0.65, -10.0), Vector3(5.0, 1.7, 0.1), glass, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "CanopyPaneTop", Vector3(0.0, 1.55, -8.25), Vector3(5.0, 0.1, 3.5), glass, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "CanopyPanePort", Vector3(-2.55, 0.8, -7.25), Vector3(0.1, 1.4, 5.5), glass, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "CanopyPaneStbd", Vector3(2.55, 0.8, -7.25), Vector3(0.1, 1.4, 5.5), glass, LAYER_SHUTTLE_STATIC)

	# Greybox pilot seat pedestal at (0, -1.0, -7.5) and MFD placeholder.
	_add_box_body(room, "PilotSeatPedestal", Vector3(0.0, -1.0, -7.5), Vector3(0.7, 1.0, 0.7), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "MfdConsoleBlock", Vector3(0.0, -0.45, -8.8), Vector3(1.4, 0.45, 0.5), orange, LAYER_SHUTTLE_STATIC)
	var mfd_center := _add_label(room, "CockpitMfdLabel", Vector3(0.0, -0.05, -8.7), "COCKPIT MFD (STAGE 2)", 28)

	var refs := {
		"mfd_center": mfd_center,
	}
	if not enable_stage2_cockpit:
		return refs

	mfd_center.position = Vector3(0.0, -0.02, -8.62)
	mfd_center.rotation = Vector3(-0.22, 0.0, 0.0)
	mfd_center.pixel_size = 0.0024
	mfd_center.font_size = 24
	mfd_center.modulate = Color(0.55, 0.96, 1.0)
	mfd_center.outline_size = 4

	# Left & Right angled diegetic MFD consoles.
	var dock_block := _add_box_body(room, "DockMfdConsoleBlock", Vector3(-1.18, -0.45, -8.62), Vector3(0.95, 0.45, 0.42), orange, LAYER_SHUTTLE_STATIC)
	dock_block.rotation = Vector3(0.0, 0.42, 0.0)
	var mfd_dock := _add_label(room, "CockpitDockMfdLabel", Vector3(-1.12, -0.02, -8.46), "DOCKING MFD", 22, Vector3(-0.22, 0.42, 0.0))
	mfd_dock.pixel_size = 0.0024
	mfd_dock.modulate = Color(0.55, 0.98, 0.72)
	mfd_dock.outline_size = 4

	var sys_block := _add_box_body(room, "SysMfdConsoleBlock", Vector3(1.18, -0.45, -8.62), Vector3(0.95, 0.45, 0.42), orange, LAYER_SHUTTLE_STATIC)
	sys_block.rotation = Vector3(0.0, -0.42, 0.0)
	var mfd_sys := _add_label(room, "CockpitSysMfdLabel", Vector3(1.12, -0.02, -8.46), "SYSTEMS MFD", 22, Vector3(-0.22, -0.42, 0.0))
	mfd_sys.pixel_size = 0.0024
	mfd_sys.modulate = Color(1.0, 0.85, 0.45)
	mfd_sys.outline_size = 4

	# Green PilotSeatConsole seated cleanly into PilotSeatPedestal top.
	var seat_console := InteractableConsoleScript.new()
	seat_console.name = "PilotSeatConsole"
	seat_console.position = Vector3(0.0, -0.55, -7.5)
	seat_console.setup("pilot_seat", "[F] Enter Pilot Seat", green, Vector3(0.54, 0.36, 0.54))
	room.add_child(seat_console)

	var seat_anchor := Node3D.new()
	seat_anchor.name = "PilotSeatAnchor"
	seat_anchor.position = Vector3(0.0, -0.35, -7.5)
	room.add_child(seat_anchor)

	var stand_anchor := Node3D.new()
	stand_anchor.name = "PilotStandAnchor"
	stand_anchor.position = Vector3(0.0, -0.60, -6.1)
	room.add_child(stand_anchor)

	# Diegetic Canopy Vector HUD at eye height ahead of PilotSeatAnchor.
	var canopy_hud := Node3D.new()
	canopy_hud.name = "CockpitCanopyHud"
	canopy_hud.position = Vector3(0.0, 0.30, -9.55)
	room.add_child(canopy_hud)

	var boresight := _build_canopy_boresight(canopy_hud)
	var prograde_marker := _build_canopy_vector_marker(canopy_hud, "ProgradeVectorMarker", Color(0.25, 0.98, 0.45), false)
	var retrograde_marker := _build_canopy_vector_marker(canopy_hud, "RetrogradeVectorMarker", Color(1.0, 0.56, 0.16), true)

	refs["seat_console"] = seat_console
	refs["seat_anchor"] = seat_anchor
	refs["stand_anchor"] = stand_anchor
	refs["mfd_dock"] = mfd_dock
	refs["mfd_sys"] = mfd_sys
	refs["canopy_hud"] = canopy_hud
	refs["boresight_reticle"] = boresight
	refs["prograde_marker"] = prograde_marker
	refs["retrograde_marker"] = retrograde_marker
	if enable_stage3_systems:
		_build_stage3_cockpit(room, orange, green, refs)
	return refs


## Adds power / thermal MFDs outboard of the Stage 2 MFDs plus a Silent Running wall console usable while standing.
static func _build_stage3_cockpit(
	room: Node3D,
	orange: Material,
	green: Material,
	refs: Dictionary
) -> void:
	var power_block := _add_box_body(room, "PowerMfdConsoleBlock", Vector3(-2.05, -0.45, -8.1), Vector3(0.75, 0.45, 0.42), orange, LAYER_SHUTTLE_STATIC)
	power_block.rotation = Vector3(0.0, 0.95, 0.0)
	var mfd_power := _add_label(room, "CockpitPowerMfdLabel", Vector3(-1.98, -0.18, -8.04), "POWER MFD", 22, Vector3(-0.22, 0.95, 0.0))
	mfd_power.modulate = Color(0.7, 0.86, 1.0)

	var thermal_block := _add_box_body(room, "ThermalMfdConsoleBlock", Vector3(2.05, -0.45, -8.1), Vector3(0.75, 0.45, 0.42), orange, LAYER_SHUTTLE_STATIC)
	thermal_block.rotation = Vector3(0.0, -0.95, 0.0)
	var mfd_thermal := _add_label(room, "CockpitThermalMfdLabel", Vector3(1.98, -0.18, -8.04), "THERMAL MFD", 22, Vector3(-0.22, -0.95, 0.0))
	mfd_thermal.modulate = Color(1.0, 0.72, 0.5)

	for label in [mfd_power, mfd_thermal]:
		label.pixel_size = 0.0018
		label.outline_size = 4
		# Anchor text to the console top so multi-line readouts grow upward.
		label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM

	var silent_console := InteractableConsoleScript.new()
	silent_console.name = "SilentRunningConsole"
	silent_console.position = Vector3(-2.385, -0.1, -6.2)
	silent_console.setup("silent_running", "[F] Silent Running (OFF)", green, Vector3(0.24, 0.3, 0.36))
	room.add_child(silent_console)
	_add_label(room, "SilentRunningLabel", Vector3(-2.38, 0.2, -6.2), "SILENT RUNNING", 20, Vector3(0.0, PI * 0.5, 0.0))

	refs["mfd_power"] = mfd_power
	refs["mfd_thermal"] = mfd_thermal
	refs["silent_console"] = silent_console


static func _build_canopy_boresight(parent: Node3D) -> Node3D:
	var reticle := Node3D.new()
	reticle.name = "BoreSightReticle"
	parent.add_child(reticle)

	var mat := _make_unshaded_hud_material(Color(0.45, 0.96, 1.0, 0.92))
	_add_hud_bar(reticle, "TickLeft", Vector3(-0.045, 0.0, 0.0), Vector3(0.04, 0.008, 0.008), mat)
	_add_hud_bar(reticle, "TickRight", Vector3(0.045, 0.0, 0.0), Vector3(0.04, 0.008, 0.008), mat)
	_add_hud_bar(reticle, "TickUp", Vector3(0.0, 0.045, 0.0), Vector3(0.008, 0.04, 0.008), mat)
	_add_hud_bar(reticle, "TickDown", Vector3(0.0, -0.045, 0.0), Vector3(0.008, 0.04, 0.008), mat)
	return reticle


static func _build_canopy_vector_marker(
	parent: Node3D,
	marker_name: String,
	color: Color,
	is_retrograde: bool
) -> Node3D:
	var marker := Node3D.new()
	marker.name = marker_name
	marker.visible = false
	parent.add_child(marker)

	var mat := _make_unshaded_hud_material(color)
	if is_retrograde:
		var bar_a := _add_hud_bar(marker, "CrossA", Vector3.ZERO, Vector3(0.11, 0.012, 0.008), mat)
		bar_a.rotation = Vector3(0.0, 0.0, PI * 0.25)
		var bar_b := _add_hud_bar(marker, "CrossB", Vector3.ZERO, Vector3(0.11, 0.012, 0.008), mat)
		bar_b.rotation = Vector3(0.0, 0.0, -PI * 0.25)
	else:
		_add_hud_bar(marker, "RingTop", Vector3(0.0, 0.045, 0.0), Vector3(0.09, 0.01, 0.008), mat)
		_add_hud_bar(marker, "RingBottom", Vector3(0.0, -0.045, 0.0), Vector3(0.09, 0.01, 0.008), mat)
		_add_hud_bar(marker, "RingLeft", Vector3(-0.045, 0.0, 0.0), Vector3(0.01, 0.09, 0.008), mat)
		_add_hud_bar(marker, "RingRight", Vector3(0.045, 0.0, 0.0), Vector3(0.01, 0.09, 0.008), mat)
		_add_hud_bar(marker, "CenterDot", Vector3.ZERO, Vector3(0.016, 0.016, 0.008), mat)
	return marker


static func _make_unshaded_hud_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	return mat


static func _add_hud_bar(
	parent: Node3D,
	bar_name: String,
	pos: Vector3,
	size: Vector3,
	mat: Material
) -> MeshInstance3D:
	var bar := MeshInstance3D.new()
	bar.name = bar_name
	var box := BoxMesh.new()
	box.size = size
	bar.mesh = box
	bar.material_override = mat
	bar.position = pos
	parent.add_child(bar)
	return bar


static func _build_exterior_pods(parent: Node3D, orange: Material) -> Node3D:
	var pods := Node3D.new()
	pods.name = "ExteriorVisualPods"
	parent.add_child(pods)

	_add_visual_box(pods, "WingPylonPort", Vector3(-3.8, -0.3, 2.5), Vector3(1.0, 0.45, 5.0), orange)
	_add_visual_box(pods, "WingPylonStbd", Vector3(3.8, -0.3, 2.5), Vector3(1.0, 0.45, 5.0), orange)
	_add_visual_box(pods, "NacellePort", Vector3(-4.55, -0.3, 3.0), Vector3(1.5, 1.7, 9.0), orange)
	_add_visual_box(pods, "NacelleStbd", Vector3(4.55, -0.3, 3.0), Vector3(1.5, 1.7, 9.0), orange)
	_add_visual_box(pods, "DorsalFin", Vector3(0.0, 2.45, 5.2), Vector3(0.35, 1.7, 5.5), orange)

	for side_tag in ["Port", "Stbd"]:
		var x_bell := -4.55 if side_tag == "Port" else 4.55
		var bell := MeshInstance3D.new()
		bell.name = "MainThrusterBell" + side_tag
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.5
		cyl.bottom_radius = 0.68
		cyl.height = 1.2
		cyl.radial_segments = 12
		bell.mesh = cyl
		bell.material_override = orange
		bell.position = Vector3(x_bell, -0.3, 8.1)
		bell.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		pods.add_child(bell)

	return pods


static func _build_lower_srv_bay(parent: Node3D, orange: Material) -> void:
	var room := Node3D.new()
	room.name = "Room_LowerSrvBay"
	parent.add_child(room)

	# Reserved Lower SRV Bay: z in [-4.5, +2.5], x in [-2.5, +2.5], y in [-3.8, -1.6].
	_add_box_body(room, "SrvBayFloor", Vector3(0.0, -3.7, -1.0), Vector3(5.0, 0.2, 7.0), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "SrvBayWallW", Vector3(-2.4, -2.7, -1.0), Vector3(0.2, 2.0, 7.0), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "SrvBayWallE", Vector3(2.4, -2.7, -1.0), Vector3(0.2, 2.0, 7.0), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "SrvBayBulkheadFwd", Vector3(0.0, -2.7, -4.4), Vector3(5.0, 2.0, 0.2), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "SrvBayBulkheadAft", Vector3(0.0, -2.7, 2.4), Vector3(5.0, 2.0, 0.2), orange, LAYER_SHUTTLE_STATIC)

	# Ventral landing skids resting in station docking clamps.
	_add_box_body(room, "VentralSkidPort", Vector3(-2.2, -3.9, -1.0), Vector3(0.4, 0.2, 7.0), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "VentralSkidStbd", Vector3(2.2, -3.9, -1.0), Vector3(0.4, 0.2, 7.0), orange, LAYER_SHUTTLE_STATIC)


static func _add_box_body(
	parent: Node3D,
	body_name: String,
	center: Vector3,
	size: Vector3,
	mat: Material,
	col_layer: int,
	is_ferrous: bool = false
) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = body_name
	body.position = center
	body.collision_layer = col_layer
	body.collision_mask = 0
	if is_ferrous:
		body.add_to_group("ferrous_surface")
	parent.add_child(body)

	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = "Mesh"
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	mesh_inst.mesh = box_mesh
	mesh_inst.material_override = mat
	body.add_child(mesh_inst)

	var col_shape := CollisionShape3D.new()
	col_shape.name = "Collider"
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	col_shape.shape = box_shape
	body.add_child(col_shape)

	return body


static func _add_visual_box(
	parent: Node3D,
	mesh_name: String,
	center: Vector3,
	size: Vector3,
	mat: Material
) -> MeshInstance3D:
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = mesh_name
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	mesh_inst.mesh = box_mesh
	mesh_inst.material_override = mat
	mesh_inst.position = center
	parent.add_child(mesh_inst)
	return mesh_inst


static func _add_label(
	parent: Node3D,
	label_name: String,
	pos: Vector3,
	text_str: String,
	font_size: int = 28,
	rot: Vector3 = Vector3.ZERO
) -> Label3D:
	var lbl := Label3D.new()
	lbl.name = label_name
	lbl.position = pos
	lbl.rotation = rot
	lbl.pixel_size = 0.005
	lbl.font_size = font_size
	lbl.text = text_str
	lbl.modulate = Color(1.0, 0.9, 0.72)
	parent.add_child(lbl)
	return lbl
