class_name PirateBuilder
extends RefCounted
## Greybox pirate hull with a walkable 0 g interior (airlock, hold, bridge), guard, and physical loot.

const ShuttleBuilderScript := preload("res://src/physics/shuttle_builder.gd")
const DebugMaterialsScript := preload("res://src/physics/debug_materials.gd")
const InteractableConsoleScript := preload("res://src/physics/interactable_console.gd")

const LAYER_SITE_OBJECT := 1024
const LAYER_DECK := 1024 | 8  # SiteObject | FerrousSurface
const DOOR_POSITION := Vector3(0.0, -0.2, 8.0)
const GUARD_POSITION := Vector3(0.8, -0.6, -5.0)
## Standing point for a boarder just outside the aft door.
const APPROACH_POINT := Vector3(0.0, -0.4, 10.2)


static func build(root: Node3D) -> Dictionary:
	var orange := DebugMaterialsScript.orange_zero_g()
	var green := DebugMaterialsScript.green_interactive()
	var hull := Node3D.new()
	hull.name = "PirateHull"
	root.add_child(hull)
	_box(hull, "Deck", Vector3(0.0, -1.6, 0.0), Vector3(4.0, 0.2, 16.4), orange, true)
	_box(hull, "Roof", Vector3(0.0, 1.6, 0.0), Vector3(4.0, 0.2, 16.4), orange)
	_box(hull, "WallPort", Vector3(-2.1, 0.0, 0.0), Vector3(0.2, 3.4, 16.4), orange)
	_box(hull, "WallStbd", Vector3(2.1, 0.0, 0.0), Vector3(0.2, 3.4, 16.4), orange)
	_box(hull, "Nose", Vector3(0.0, 0.0, -8.1), Vector3(4.0, 3.4, 0.2), orange)
	# Aft frame (door), hold bulkhead, and bridge bulkhead, each with a 2.0 x 2.6 m opening.
	for spec in [["Aft", 8.1], ["HoldBulkhead", 5.0], ["BridgeBulkhead", -3.0]]:
		_box(hull, spec[0] + "W", Vector3(-1.5, 0.0, spec[1]), Vector3(1.0, 3.0, 0.2), orange)
		_box(hull, spec[0] + "E", Vector3(1.5, 0.0, spec[1]), Vector3(1.0, 3.0, 0.2), orange)
		_box(hull, spec[0] + "Lintel", Vector3(0.0, 1.3, spec[1]), Vector3(2.0, 0.4, 0.2), orange)
	var door := _box(hull, "AirlockDoor", DOOR_POSITION, Vector3(2.0, 2.6, 0.16), green)
	door.add_to_group("cuttable_door")
	ShuttleBuilderScript._add_label(hull, "DoorLabel", Vector3(0.0, 0.6, 8.22), "CUT HERE", 32)

	for side in [-1.0, 1.0]:
		ShuttleBuilderScript._add_visual_box(
			hull, "Pod%d" % int(side), Vector3(3.4 * side, -0.2, 2.0), Vector3(1.6, 1.4, 8.0), orange
		)
	ShuttleBuilderScript._add_visual_box(hull, "Fin", Vector3(0.0, 2.4, 4.0), Vector3(0.3, 1.6, 4.0), orange)

	var guard := StaticBody3D.new()
	guard.name = "Guard"
	guard.position = GUARD_POSITION
	guard.collision_layer = LAYER_SITE_OBJECT
	guard.collision_mask = 0
	guard.add_to_group("hostile_npc")
	hull.add_child(guard)
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.35
	capsule.height = 1.75
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.8, 0.15, 0.12)
	capsule.material = red
	var guard_mesh := MeshInstance3D.new()
	guard_mesh.name = "Mesh"
	guard_mesh.mesh = capsule
	guard.add_child(guard_mesh)
	var guard_col := CollisionShape3D.new()
	guard_col.name = "Collider"
	var guard_shape := CapsuleShape3D.new()
	guard_shape.radius = 0.35
	guard_shape.height = 1.75
	guard_col.shape = guard_shape
	guard.add_child(guard_col)

	var loot: Array[StaticBody3D] = []
	loot.append(_loot(hull, "CargoCanisterA", Vector3(-1.3, -1.2, 1.2), "machine_tools", green))
	loot.append(_loot(hull, "CargoCanisterB", Vector3(1.3, -1.2, -1.0), "side_arms", green))
	loot.append(_loot(hull, "DataCore", Vector3(0.0, -0.7, -7.2), "data_core", green))
	_box(hull, "CorePedestal", Vector3(0.0, -1.25, -7.2), Vector3(0.6, 0.5, 0.6), orange)

	for spec in [[0.0, 6.5], [0.0, 1.0], [0.0, -5.5]]:
		var light := OmniLight3D.new()
		light.position = Vector3(spec[0], 1.2, spec[1])
		light.omni_range = 7.0
		light.light_energy = 0.9
		hull.add_child(light)
	return {"hull": hull, "door": door, "guard": guard, "loot": loot}


static func _loot(
	parent: Node3D, node_name: String, pos: Vector3, commodity: String, mat: Material
) -> StaticBody3D:
	var c := InteractableConsoleScript.new()
	c.name = node_name
	c.position = pos
	c.setup(node_name, "[F] Grab %s" % node_name, mat, Vector3(0.5, 0.5, 0.5))
	c.set_meta("commodity", commodity)
	c.set_meta("home_position", pos)
	c.add_to_group("loot")
	parent.add_child(c)
	return c


static func _box(
	parent: Node3D, node_name: String, pos: Vector3, size: Vector3, mat: Material, ferrous: bool = false
) -> StaticBody3D:
	return ShuttleBuilderScript._add_box_body(
		parent, node_name, pos, size, mat, LAYER_DECK if ferrous else LAYER_SITE_OBJECT, ferrous
	)
