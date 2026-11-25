class_name ShuttleSurfaceBuilder
extends RefCounted
## Adds Stage 4b surface hardware to a built greybox shuttle: landing gear, boarding ramp, SRV bay doors,
## SRV consoles, and the cockpit surface MFD. Colliders are primitive boxes only.

const ShuttleBuilderScript := preload("res://src/physics/shuttle_builder.gd")
const DebugMaterialsScript := preload("res://src/physics/debug_materials.gd")
const InteractableConsoleScript := preload("res://src/physics/interactable_console.gd")
const LandingModelScript := preload("res://src/core/flight/landing_model.gd")

const STRUT_TOP_Y := -1.75
const RAMP_TOP := Vector3(0.0, -1.52, 10.6)
const RAMP_FOOT := Vector3(0.0, -6.95, 19.9)
const RAMP_THICKNESS := 0.16
const DOOR_OPEN_X := 2.45


static func build(shuttle_root: Node3D) -> Dictionary:
	var hull := shuttle_root.get_node("ShuttleHull") as Node3D
	var orange := DebugMaterialsScript.orange_zero_g()
	var green := DebugMaterialsScript.green_interactive()
	var refs := {}

	var gear_root := Node3D.new()
	gear_root.name = "LandingGear"
	hull.add_child(gear_root)
	var legs: Array[Node3D] = []
	for k in range(LandingModelScript.PADS.size()):
		legs.append(_build_leg(gear_root, k, LandingModelScript.PADS[k], orange))
	refs["gear_legs"] = legs

	var ramp := ShuttleBuilderScript._add_box_body(
		hull, "BoardingRamp", Vector3.ZERO, Vector3(2.0, RAMP_THICKNESS, RAMP_TOP.distance_to(RAMP_FOOT)),
		orange, ShuttleBuilderScript.LAYER_SHUTTLE_STATIC
	)
	var along := (RAMP_FOOT - RAMP_TOP).normalized()
	var normal := along.cross(Vector3.RIGHT).normalized()
	ramp.transform = Transform3D(
		Basis(Vector3.RIGHT, normal, along), (RAMP_TOP + RAMP_FOOT) * 0.5 - normal * RAMP_THICKNESS * 0.5
	)
	refs["ramp"] = ramp

	var bay := hull.get_node("Room_LowerSrvBay") as Node3D
	var old_floor := bay.get_node("SrvBayFloor") as StaticBody3D
	old_floor.visible = false
	(old_floor.get_node("Collider") as CollisionShape3D).disabled = true
	var doors: Array[Node3D] = []
	for side in [-1.0, 1.0]:
		var door := ShuttleBuilderScript._add_box_body(
			bay, "SrvBayDoorPort" if side < 0.0 else "SrvBayDoorStbd", Vector3(1.25 * side, -3.7, -1.0),
			Vector3(2.5, 0.2, 7.0), orange, ShuttleBuilderScript.LAYER_SHUTTLE_STATIC
		)
		doors.append(door)
	refs["bay_doors"] = doors

	var cargo := hull.get_node("Room_CargoHold") as Node3D
	(cargo.get_node("CargoSrvLabel") as Label3D).text = "SRV BAY"
	refs["srv_board_console"] = _add_console(
		cargo, "SrvBoardConsole", Vector3(3.385, -0.2, -2.6), "srv_board", "[F] Board SRV", green
	)
	refs["srv_lift_console"] = _add_console(
		cargo, "SrvLiftConsole", Vector3(3.385, -0.2, -0.4), "srv_lift", "[F] Deploy / Recover SRV", green
	)
	for spec in [["SrvBoardLabel", -2.6, "BOARD SRV"], ["SrvLiftLabel", -0.4, "SRV LIFT"]]:
		ShuttleBuilderScript._add_label(
			cargo, spec[0], Vector3(3.38, 0.15, spec[1]), spec[2], 20, Vector3(0.0, -PI * 0.5, 0.0)
		)

	var stand := Node3D.new()
	stand.name = "SrvCargoStandAnchor"
	stand.position = Vector3(0.0, -0.6, -1.5)
	cargo.add_child(stand)
	refs["srv_cargo_stand"] = stand

	var cockpit := hull.get_node("Room_Cockpit") as Node3D
	var mfd := ShuttleBuilderScript._add_label(
		cockpit, "CockpitSurfaceMfdLabel", Vector3(0.95, 0.4, -8.8), "SURFACE MFD", 22, Vector3(0.1, -0.35, 0.0)
	)
	mfd.pixel_size = 0.0016
	mfd.modulate = Color(0.75, 1.0, 0.6)
	mfd.outline_size = 6
	refs["surface_mfd"] = mfd

	var bay_light := OmniLight3D.new()
	bay_light.name = "SrvBayLight"
	bay_light.position = Vector3(0.0, -2.0, -1.0)
	bay_light.omni_range = 8.0
	bay_light.light_energy = 0.8
	bay.add_child(bay_light)
	return refs


## Telescopes a leg: meshes follow the extension, colliders exist only when fully down.
static func set_leg_extension(leg: Node3D, extension: float) -> void:
	var length := (STRUT_TOP_Y - LandingModelScript.PAD_Y_M) * extension
	leg.visible = extension > 0.01
	var strut := leg.get_node("StrutMesh") as Node3D
	strut.scale = Vector3(1.0, maxf(length, 0.01), 1.0)
	strut.position.y = STRUT_TOP_Y - length * 0.5
	var pad := leg.get_node("Pad") as StaticBody3D
	pad.position.y = STRUT_TOP_Y - length + 0.1
	(pad.get_node("Collider") as CollisionShape3D).disabled = extension < 1.0
	(leg.get_node("StrutBody/Collider") as CollisionShape3D).disabled = extension < 1.0


static func set_door_open(doors: Array, open_01: float) -> void:
	for k in range(doors.size()):
		var side := -1.0 if k == 0 else 1.0
		(doors[k] as Node3D).position.x = side * (1.25 + DOOR_OPEN_X * open_01)


static func set_ramp_deployed(ramp: StaticBody3D, deployed: bool) -> void:
	ramp.visible = deployed
	(ramp.get_node("Collider") as CollisionShape3D).disabled = not deployed


static func _build_leg(parent: Node3D, index: int, pad_pos: Vector3, mat: Material) -> Node3D:
	var leg := Node3D.new()
	leg.name = "GearLeg%d" % index
	leg.position = Vector3(pad_pos.x, 0.0, pad_pos.z)
	parent.add_child(leg)
	ShuttleBuilderScript._add_visual_box(leg, "StrutMesh", Vector3.ZERO, Vector3(0.3, 1.0, 0.3), mat)
	ShuttleBuilderScript._add_box_body(
		leg, "Pad", Vector3.ZERO, Vector3(0.9, 0.2, 0.9), mat, ShuttleBuilderScript.LAYER_SHUTTLE_STATIC
	)
	var length := STRUT_TOP_Y - pad_pos.y
	var strut := ShuttleBuilderScript._add_box_body(
		leg, "StrutBody", Vector3(0.0, STRUT_TOP_Y - length * 0.5, 0.0), Vector3(0.3, length, 0.3), mat,
		ShuttleBuilderScript.LAYER_SHUTTLE_STATIC
	)
	(strut.get_node("Mesh") as MeshInstance3D).visible = false
	return leg


static func _add_console(
	parent: Node3D, node_name: String, pos: Vector3, id: String, prompt: String, mat: Material
) -> InteractableConsoleScript:
	var console := InteractableConsoleScript.new()
	console.name = node_name
	console.position = pos
	console.setup(id, prompt, mat, Vector3(0.24, 0.32, 0.4))
	parent.add_child(console)
	return console
