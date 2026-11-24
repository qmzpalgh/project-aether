class_name ShuttleBuilder
extends RefCounted
## Constructs the canonical 5-room greybox ShuttleGrid using ONLY primitive BoxMesh + StaticBody3D colliders.
##
## Zero CSGShape3D nodes are permitted inside ShuttleGrid.

const DebugMaterialsScript := preload("res://src/physics/debug_materials.gd")
const InteractableConsoleScript := preload("res://src/physics/interactable_console.gd")

const LAYER_SHUTTLE_STATIC := 2
const LAYER_SHUTTLE_FERROUS := 10  # Layer 2 (ShuttleStatic) | Layer 4 (FerrousSurface)


## Builds the canonical 5-room shuttle under `shuttle_root` and returns interactive handles.
static func build(shuttle_root: Node3D) -> Dictionary:
	var orange := DebugMaterialsScript.orange_zero_g()
	var green := DebugMaterialsScript.green_interactive()
	var glass := DebugMaterialsScript.canopy_glass()

	var hull_root := Node3D.new()
	hull_root.name = "ShuttleHull"
	shuttle_root.add_child(hull_root)

	var airlock_refs := _build_airlock(hull_root, orange, green)
	_build_engineering_bay(hull_root, orange)
	_build_cargo_hold(hull_root, orange)
	_build_cockpit(hull_root, orange, glass)
	_build_lower_srv_bay(hull_root, orange)

	return {
		"hull_root": hull_root,
		"hatch_console": airlock_refs["console"],
		"hatch_body": airlock_refs["hatch_body"],
	}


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


static func _build_engineering_bay(parent: Node3D, orange: Material) -> void:
	var room := Node3D.new()
	room.name = "Room_EngineeringBay"
	parent.add_child(room)

	# Engineering Bay: z in [+1.5, +7.0], x in [-3.5, +3.5].
	_add_box_body(room, "EngFloor", Vector3(0.0, -1.6, 4.25), Vector3(7.0, 0.2, 5.5), orange, LAYER_SHUTTLE_FERROUS, true)
	_add_box_body(room, "EngCeiling", Vector3(0.0, 1.6, 4.25), Vector3(7.0, 0.2, 5.5), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "EngWallWest", Vector3(-3.6, 0.0, 4.25), Vector3(0.2, 3.4, 5.5), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "EngWallEast", Vector3(3.6, 0.0, 4.25), Vector3(0.2, 3.4, 5.5), orange, LAYER_SHUTTLE_STATIC)

	# Reactor Core at (0, 0, +4.2), leaving >= 2.0 m side aisles (x in [-3.0, -0.9] and [+0.9, +3.0]).
	_add_box_body(room, "ReactorCore", Vector3(0.0, -0.1, 4.2), Vector3(1.8, 2.8, 1.8), orange, LAYER_SHUTTLE_STATIC)
	_add_label(room, "ReactorLabel", Vector3(0.0, 0.9, 5.2), "REACTOR CORE (STAGE 3)", 28)

	# Radiator Manifolds at x = +-3.2.
	_add_box_body(room, "RadiatorManifoldPort", Vector3(-3.2, -0.2, 4.2), Vector3(0.4, 2.0, 3.0), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "RadiatorManifoldStbd", Vector3(3.2, -0.2, 4.2), Vector3(0.4, 2.0, 3.0), orange, LAYER_SHUTTLE_STATIC)
	_add_label(room, "RadiatorLabel", Vector3(-2.9, 0.95, 4.2), "RADIATOR MANIFOLD", 24, Vector3(0.0, PI * 0.5, 0.0))

	# FSD Housing socket on port-aft corner (leaving z = +2.0 clear for boarding/testing).
	_add_box_body(room, "FSDHousing", Vector3(-2.4, -0.4, 6.0), Vector3(1.0, 1.8, 1.2), orange, LAYER_SHUTTLE_STATIC)
	_add_label(room, "FSDLabel", Vector3(-2.4, 0.75, 5.3), "FSD HOUSING", 24)

	# Forward bulkhead at z = +1.5 between Engineering and Cargo Hold (doorway x in [-1.4, +1.4], y in [-1.5, +1.2]).
	_add_box_body(room, "EngCargoBulkheadW", Vector3(-2.55, 0.0, 1.5), Vector3(2.3, 3.4, 0.2), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "EngCargoBulkheadE", Vector3(2.55, 0.0, 1.5), Vector3(2.3, 3.4, 0.2), orange, LAYER_SHUTTLE_STATIC)
	_add_box_body(room, "EngCargoBulkheadLintel", Vector3(0.0, 1.45, 1.5), Vector3(2.8, 0.5, 0.2), orange, LAYER_SHUTTLE_STATIC)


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


static func _build_cockpit(parent: Node3D, orange: Material, glass: Material) -> void:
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
	_add_label(room, "CockpitMfdLabel", Vector3(0.0, -0.05, -8.7), "COCKPIT MFD (STAGE 2)", 28)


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
