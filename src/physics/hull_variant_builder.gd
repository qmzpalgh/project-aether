class_name HullVariantBuilder
extends RefCounted
## Adds or removes the walkable flank rooms that distinguish Small / Medium / Large hulls.

const ShuttleBuilderScript := preload("res://src/physics/shuttle_builder.gd")
const DebugMaterialsScript := preload("res://src/physics/debug_materials.gd")
const HullCatalogScript := preload("res://src/core/ships/hull_catalog.gd")

const ROOT_NAME := "HullExtension"
const DOOR_Z_MIN := -2.2
const DOOR_Z_MAX := -0.8
const DOOR_TOP_Y := 1.0
const CARGO_Z_MIN := -4.5
const CARGO_Z_MAX := 1.5
const INNER_X := 3.7
const LAYER_STATIC := 2
const LAYER_FERROUS := 10
## Canister columns whose stock position would block the port doorway.
const BLOCKED_COLUMNS := [2, 3, 4]


## Rebuilds the extension for a hull and returns its extra grid bounds (ShuttleGrid space).
static func apply(shuttle_root: Node3D, hull_id: String) -> Array[AABB]:
	var hull := shuttle_root.get_node("ShuttleHull") as Node3D
	var old := hull.get_node_or_null(ROOT_NAME)
	if old != null:
		hull.remove_child(old)
		old.free()
	var spec := HullCatalogScript.get_hull(hull_id)
	var extended: bool = not spec["rooms"].is_empty()
	var cargo := hull.get_node("Room_CargoHold") as Node3D
	for wall_name in ["CargoWallWest", "CargoWallEast"]:
		var wall := cargo.get_node(wall_name) as StaticBody3D
		wall.visible = not extended
		(wall.get_node("Collider") as CollisionShape3D).disabled = extended
	(hull.get_node("ExteriorVisualPods") as Node3D).visible = not extended
	_place_canisters(cargo, extended)
	var bounds: Array[AABB] = []
	if not extended:
		return bounds

	var root := Node3D.new()
	root.name = ROOT_NAME
	hull.add_child(root)
	var orange := DebugMaterialsScript.orange_zero_g()
	var outer: float = spec["half_width"]
	var large: bool = spec["size"] == "Large"
	var z_max := 7.0 if large else CARGO_Z_MAX
	for side in [-1.0, 1.0]:
		var tag := "Port" if side < 0.0 else "Stbd"
		_cargo_doorway(root, tag, side, orange)
		var width := outer - INNER_X
		var cx: float = side * (INNER_X + width * 0.5)
		var depth := z_max - CARGO_Z_MIN
		var cz := (z_max + CARGO_Z_MIN) * 0.5
		_box(root, tag + "Floor", Vector3(cx, -1.6, cz), Vector3(width, 0.2, depth), orange, true)
		_box(root, tag + "Roof", Vector3(cx, 1.6, cz), Vector3(width, 0.2, depth), orange)
		_box(root, tag + "Outer", Vector3(side * (outer - 0.1), 0.0, cz), Vector3(0.2, 3.4, depth), orange)
		_box(root, tag + "Fwd", Vector3(cx, 0.0, CARGO_Z_MIN - 0.1), Vector3(width, 3.4, 0.2), orange)
		_box(root, tag + "Aft", Vector3(cx, 0.0, z_max + 0.1), Vector3(width, 3.4, 0.2), orange)
		# Threshold across the old hull wall.
		_box(root, tag + "Sill", Vector3(side * 3.6, -1.6, cz), Vector3(0.2, 0.2, depth), orange, true)
		if large:
			var gap_x: float = side * (outer - 1.3)
			_box(root, tag + "MidInner", Vector3(side * (INNER_X + 0.9), 0.0, 1.6), Vector3(1.8, 3.4, 0.2), orange)
			_box(root, tag + "MidOuter", Vector3(side * (outer - 0.3), 0.0, 1.6), Vector3(0.5, 3.4, 0.2), orange)
			_box(root, tag + "MidLintel", Vector3(gap_x, 1.35, 1.6), Vector3(2.2, 0.6, 0.2), orange)
		_engine(root, tag, side, outer, z_max, orange)
		bounds.append(AABB(
			Vector3(minf(side * 3.4, side * outer), -1.7, CARGO_Z_MIN), Vector3(outer - 3.4, 3.4, depth)
		))
	_room(root, "CrewQuarters", Vector3(-outer + 1.0, 0.0, -3.4), "CREW QUARTERS", orange, [
		[Vector3(0.0, -1.1, 0.0), Vector3(1.2, 0.5, 1.9)], [Vector3(0.0, 0.1, 0.0), Vector3(1.2, 0.2, 1.9)],
	])
	_room(root, "CargoAnnex", Vector3(outer - 1.0, 0.0, -3.4), "CARGO ANNEX", orange, [
		[Vector3(0.0, -1.0, 0.0), Vector3(1.2, 1.0, 1.6)],
	])
	if large:
		_room(root, "Workshop", Vector3(-outer + 1.0, 0.0, 5.2), "WORKSHOP", orange, [
			[Vector3(0.0, -1.0, 0.0), Vector3(1.0, 1.0, 2.4)],
		])
		_room(root, "MedBay", Vector3(outer - 1.0, 0.0, 5.2), "MED BAY", orange, [
			[Vector3(0.0, -1.05, 0.0), Vector3(0.9, 0.8, 2.0)],
		])
	return bounds


static func _cargo_doorway(root: Node3D, tag: String, side: float, mat: Material) -> void:
	var x := side * 3.6
	var fwd := DOOR_Z_MIN - CARGO_Z_MIN
	var aft := CARGO_Z_MAX - DOOR_Z_MAX
	_box(root, tag + "JambFwd", Vector3(x, 0.0, CARGO_Z_MIN + fwd * 0.5), Vector3(0.2, 3.4, fwd), mat)
	_box(root, tag + "JambAft", Vector3(x, 0.0, DOOR_Z_MAX + aft * 0.5), Vector3(0.2, 3.4, aft), mat)
	_box(
		root, tag + "Lintel", Vector3(x, (DOOR_TOP_Y + 1.7) * 0.5, (DOOR_Z_MIN + DOOR_Z_MAX) * 0.5),
		Vector3(0.2, 1.7 - DOOR_TOP_Y, DOOR_Z_MAX - DOOR_Z_MIN), mat
	)


static func _room(
	root: Node3D, room_name: String, center: Vector3, label: String, mat: Material, fittings: Array
) -> void:
	var room := Node3D.new()
	room.name = "Room_%s" % room_name
	room.position = center
	root.add_child(room)
	for k in range(fittings.size()):
		_box(room, "Fitting%d" % k, fittings[k][0], fittings[k][1], mat)
	var text := ShuttleBuilderScript._add_label(room, "Label", Vector3(0.0, 1.1, 0.0), label, 28)
	text.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	var light := OmniLight3D.new()
	light.name = "Light"
	light.position = Vector3(0.0, 1.0, 0.0)
	light.omni_range = 6.0
	light.light_energy = 0.9
	room.add_child(light)


static func _engine(root: Node3D, tag: String, side: float, outer: float, z_max: float, mat: Material) -> void:
	var bell := MeshInstance3D.new()
	bell.name = "MainThrusterBell" + tag
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.7
	cyl.bottom_radius = 0.95
	cyl.height = 1.4
	bell.mesh = cyl
	bell.material_override = mat
	bell.position = Vector3(side * (outer - 1.4), -0.2, z_max + 0.9)
	bell.rotation.x = PI * 0.5
	root.add_child(bell)


static func _place_canisters(cargo: Node3D, extended: bool) -> void:
	var rack := cargo.get_node_or_null("CargoRack")
	if rack == null:
		return
	for k in range(rack.get_child_count()):
		var col := k / 4
		var canister := rack.get_child(k) as Node3D
		var z := 1.1 - col * 0.7
		if extended and BLOCKED_COLUMNS.has(col):
			# Second tier inboard of the remaining forward columns.
			z = 1.1 - float(BLOCKED_COLUMNS.find(col) + 5) * 0.7
			canister.position = Vector3(-2.55, -1.22 + (k % 4) * 0.56, z)
		else:
			canister.position = Vector3(-3.18, -1.22 + (k % 4) * 0.56, z)


static func _box(
	root: Node3D, node_name: String, pos: Vector3, size: Vector3, mat: Material, ferrous: bool = false
) -> void:
	ShuttleBuilderScript._add_box_body(
		root, node_name, pos, size, mat, LAYER_FERROUS if ferrous else LAYER_STATIC, ferrous
	)
