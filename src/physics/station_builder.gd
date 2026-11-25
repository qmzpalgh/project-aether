class_name StationBuilder
extends RefCounted
## Constructs the StationGrid greybox geometry: 500 m outer ring, radial spoke, zero-G hub, and star ring.

const DebugMaterialsScript := preload("res://src/physics/debug_materials.gd")
const InteractableConsoleScript := preload("res://src/physics/interactable_console.gd")

const LAYER_STATION_STATIC := 1
const LAYER_STATION_FERROUS := 9  # Layer 1 (StationStatic) | Layer 4 (FerrousSurface)

const RING_RADIUS_M := 500.0
const CONCOURSE_CEILING_HEIGHT := 6.0
const CONCOURSE_Z_MIN := -1.5
const CONCOURSE_Z_MAX := 8.5


## Builds all StationGrid geometry under `station_root` and wires Ring/Hub tram call consoles.
static func build(
	station_root: Node3D,
	tram: Node = null,
	open_docking_slot: bool = false
) -> Dictionary:
	var blue := DebugMaterialsScript.blue_gravity()
	var orange := DebugMaterialsScript.orange_zero_g()
	var green := DebugMaterialsScript.green_interactive()

	var geo_root := Node3D.new()
	geo_root.name = "StationGeometry"
	station_root.add_child(geo_root)

	_build_visual_ring(geo_root, blue)
	_build_navigable_concourse(geo_root, blue)
	_build_spoke_shaft(geo_root, blue, orange)
	var hub_refs := _build_central_hub(geo_root, orange, green, open_docking_slot)
	if open_docking_slot:
		_build_exterior_shell(geo_root, blue, orange, green)
	var consoles := _build_call_consoles(geo_root, blue, orange, green, tram)
	var star_ring := _build_exterior_star_ring(station_root)

	return {
		"geometry_root": geo_root,
		"ring_call_console": consoles["ring"],
		"hub_call_console": consoles["hub"],
		"star_ring": star_ring,
		"docking_clamp_jaws": hub_refs.get("docking_clamp_jaws", null),
	}


static func _build_visual_ring(parent: Node3D, blue: Material) -> void:
	var visual_ring := Node3D.new()
	visual_ring.name = "VisualOuterRing"
	parent.add_child(visual_ring)

	var seg_count := 36
	var chord_len := 2.0 * RING_RADIUS_M * sin(deg_to_rad(5.0)) + 0.6
	for i in range(seg_count):
		var theta := deg_to_rad(float(i) * 10.0)
		var radial := Vector3(sin(theta), -cos(theta), 0.0)
		var inward := -radial
		var tangent := Vector3(cos(theta), sin(theta), 0.0)
		var seg_basis := Basis(tangent, inward, Vector3.BACK)

		var seg := Node3D.new()
		seg.name = "VisualRingSeg_%02d" % i
		seg.transform = Transform3D(seg_basis, radial * (RING_RADIUS_M + 0.6))
		visual_ring.add_child(seg)

		# Exterior hull spine + twin roof trusses visible overhead from concourse & hub.
		_add_visual_box(seg, "OuterSpine", Vector3(0.0, -0.35, 3.5), Vector3(chord_len, 0.5, 10.6), blue)
		_add_visual_box(seg, "UpperBeamNegZ", Vector3(0.0, 6.5, -1.7), Vector3(chord_len, 0.5, 0.6), blue)
		_add_visual_box(seg, "UpperBeamPosZ", Vector3(0.0, 6.5, 8.7), Vector3(chord_len, 0.5, 0.6), blue)


static func _build_navigable_concourse(parent: Node3D, blue: Material) -> void:
	var concourse := Node3D.new()
	concourse.name = "RingConcourse"
	parent.add_child(concourse)

	var z_center := 0.5 * (CONCOURSE_Z_MIN + CONCOURSE_Z_MAX)
	var z_width := CONCOURSE_Z_MAX - CONCOURSE_Z_MIN
	var chord_len := 2.0 * RING_RADIUS_M * sin(deg_to_rad(1.5)) + 0.12  # ~26.18 m chord + overlap

	# 9-segment high-resolution curved concourse arc: -12 deg to +12 deg in 3 deg steps.
	for i in range(-4, 5):
		var theta_deg := float(i) * 3.0
		var theta := deg_to_rad(theta_deg)
		var radial := Vector3(sin(theta), -cos(theta), 0.0)
		var inward := -radial
		var tangent := Vector3(cos(theta), sin(theta), 0.0)
		var seg_basis := Basis(tangent, inward, Vector3.BACK)

		var seg := Node3D.new()
		seg.name = "ConcourseArc_%+03d" % int(theta_deg)
		seg.transform = Transform3D(seg_basis, radial * RING_RADIUS_M)
		concourse.add_child(seg)

		# Walkable floor: inner surface at r = 500.0 m (local y = 0.0), thickness 0.6 m.
		_add_static_box(
			seg,
			"Floor",
			Vector3(0.0, -0.3, z_center),
			Vector3(chord_len, 0.6, z_width),
			blue,
			LAYER_STATION_STATIC
		)

		# Outer (+Z) solid corridor wall at z = +8.5.
		_add_static_box(
			seg,
			"OuterWallPosZ",
			Vector3(0.0, 3.0, CONCOURSE_Z_MAX + 0.15),
			Vector3(chord_len, CONCOURSE_CEILING_HEIGHT, 0.3),
			blue,
			LAYER_STATION_STATIC
		)

		# Ceiling side ledges at r = 494.0 m (local y = +6.0) leaving wide central observation skylight.
		_add_static_box(
			seg,
			"CeilingSideNegZ",
			Vector3(0.0, CONCOURSE_CEILING_HEIGHT + 0.2, -0.65),
			Vector3(chord_len, 0.4, 1.7),
			blue,
			LAYER_STATION_STATIC
		)
		_add_static_box(
			seg,
			"CeilingSidePosZ",
			Vector3(0.0, CONCOURSE_CEILING_HEIGHT + 0.2, 7.65),
			Vector3(chord_len, 0.4, 1.7),
			blue,
			LAYER_STATION_STATIC
		)
		_add_visual_box(
			seg,
			"CeilingRib",
			Vector3(0.0, CONCOURSE_CEILING_HEIGHT + 0.2, z_center),
			Vector3(0.6, 0.4, z_width),
			blue
		)

		# Inward (-Z) wall / observation gallery overlooking the spoke and central hub.
		if i == 0:
			# Segment 0 deg leaves x in [-3.2, +3.2], y in [0.0, +4.0] open for the Spoke Tram gate.
			var side_w := (chord_len * 0.5) - 3.2
			var side_cx := 3.2 + side_w * 0.5
			_add_static_box(
				seg,
				"GalleryParapetLeft",
				Vector3(-side_cx, 0.55, CONCOURSE_Z_MIN - 0.15),
				Vector3(side_w, 1.1, 0.3),
				blue,
				LAYER_STATION_STATIC
			)
			_add_static_box(
				seg,
				"GalleryParapetRight",
				Vector3(side_cx, 0.55, CONCOURSE_Z_MIN - 0.15),
				Vector3(side_w, 1.1, 0.3),
				blue,
				LAYER_STATION_STATIC
			)
			_add_static_box(
				seg,
				"GalleryHeader",
				Vector3(0.0, 5.0, CONCOURSE_Z_MIN - 0.15),
				Vector3(chord_len, 2.0, 0.3),
				blue,
				LAYER_STATION_STATIC
			)
			_add_invisible_collider(
				seg,
				"GalleryGlassLeft",
				Vector3(-side_cx, 2.55, CONCOURSE_Z_MIN - 0.15),
				Vector3(side_w, 2.9, 0.15),
				LAYER_STATION_STATIC
			)
			_add_invisible_collider(
				seg,
				"GalleryGlassRight",
				Vector3(side_cx, 2.55, CONCOURSE_Z_MIN - 0.15),
				Vector3(side_w, 2.9, 0.15),
				LAYER_STATION_STATIC
			)
		else:
			_add_static_box(
				seg,
				"GalleryParapet",
				Vector3(0.0, 0.55, CONCOURSE_Z_MIN - 0.15),
				Vector3(chord_len, 1.1, 0.3),
				blue,
				LAYER_STATION_STATIC
			)
			_add_static_box(
				seg,
				"GalleryHeader",
				Vector3(0.0, 5.0, CONCOURSE_Z_MIN - 0.15),
				Vector3(chord_len, 2.0, 0.3),
				blue,
				LAYER_STATION_STATIC
			)
			_add_invisible_collider(
				seg,
				"GalleryGlass",
				Vector3(0.0, 2.55, CONCOURSE_Z_MIN - 0.15),
				Vector3(chord_len, 2.9, 0.15),
				LAYER_STATION_STATIC
			)

	# End bulkheads at +/- 13.5 degrees to cap the navigable concourse arc.
	for end_sign in [-1.0, 1.0]:
		var end_theta := deg_to_rad(end_sign * 13.5)
		var radial := Vector3(sin(end_theta), -cos(end_theta), 0.0)
		var inward := -radial
		var tangent := Vector3(cos(end_theta), sin(end_theta), 0.0)
		var end_basis := Basis(tangent, inward, Vector3.BACK)
		var cap := Node3D.new()
		cap.name = "ConcourseEndCap_%s" % ("Neg" if end_sign < 0.0 else "Pos")
		cap.transform = Transform3D(end_basis, radial * RING_RADIUS_M)
		concourse.add_child(cap)
		_add_static_box(
			cap,
			"Bulkhead",
			Vector3(0.0, 3.0, z_center),
			Vector3(0.4, CONCOURSE_CEILING_HEIGHT, z_width + 0.6),
			blue,
			LAYER_STATION_STATIC
		)

	# Ring spawn directional signage facing player spawn (0, -499, 5.5).
	var sign_label := Label3D.new()
	sign_label.name = "RingConcourseSign"
	sign_label.position = Vector3(0.0, -496.2, -1.2)
	sign_label.pixel_size = 0.006
	sign_label.font_size = 42
	sign_label.text = "RING CONCOURSE (1.00g)\nSPOKE MAG-LEV TRAM ->"
	sign_label.modulate = Color(0.85, 0.94, 1.0)
	concourse.add_child(sign_label)


static func _build_spoke_shaft(parent: Node3D, blue: Material, orange: Material) -> void:
	var spoke := Node3D.new()
	spoke.name = "RadialSpokeShaft"
	parent.add_child(spoke)

	# Shaft interior clearance: x in [-3.2, +3.2], z in [-8.5, -1.5], y in [-500.0, -2.0].
	var shaft_len := 502.6
	var shaft_cy := -249.3

	# Continuous shaft walls on -X, +X, -Z, and bottom/top caps (trimmed cleanly at corner seams).
	_add_static_box(spoke, "ShaftWallWest", Vector3(-3.35, shaft_cy, -5.15), Vector3(0.3, shaft_len, 6.7), blue, LAYER_STATION_STATIC)
	_add_static_box(spoke, "ShaftWallEast", Vector3(3.35, shaft_cy, -5.15), Vector3(0.3, shaft_len, 6.7), blue, LAYER_STATION_STATIC)
	_add_static_box(spoke, "ShaftWallNorth", Vector3(0.0, shaft_cy, -8.65), Vector3(7.0, shaft_len, 0.3), blue, LAYER_STATION_STATIC)
	_add_static_box(spoke, "ShaftPitCap", Vector3(0.0, -500.8, -5.30), Vector3(7.0, 0.4, 7.0), blue, LAYER_STATION_STATIC)
	_add_static_box(spoke, "ShaftTopCap", Vector3(0.0, 2.2, -5.30), Vector3(7.0, 0.4, 7.0), orange, LAYER_STATION_STATIC)

	# +Z shaft containment between Ring doorway (y < -496.0) and Hub doorway (y > -2.0).
	_add_invisible_collider(spoke, "ShaftWallSouthBarrier", Vector3(0.0, -249.0, -1.35), Vector3(6.4, 494.0, 0.3), LAYER_STATION_STATIC)

	# Doorway threshold sills bridging z in [-1.98, -1.5] cleanly at Ring and Hub.
	_add_static_box(spoke, "RingDoorSill", Vector3(0.0, -500.2, -1.74), Vector3(6.4, 0.4, 0.48), blue, LAYER_STATION_STATIC)
	_add_static_box(spoke, "HubDoorSill", Vector3(0.0, -2.2, -1.74), Vector3(6.4, 0.4, 0.48), orange, LAYER_STATION_FERROUS, true)

	# Structural Blue ribs every 25 m along the spoke (omitting -500 and -2 endpoints to clear door sills).
	for step_idx in range(1, 20):
		var rib_y := -500.0 + float(step_idx) * 25.0
		var rib_name := "Rib_%03d" % int(absf(rib_y))
		_add_visual_box(spoke, rib_name + "_W", Vector3(-3.12, rib_y, -5.17), Vector3(0.16, 0.35, 6.34), blue)
		_add_visual_box(spoke, rib_name + "_E", Vector3(3.12, rib_y, -5.17), Vector3(0.16, 0.35, 6.34), blue)
		_add_visual_box(spoke, rib_name + "_N", Vector3(0.0, rib_y, -8.42), Vector3(6.4, 0.35, 0.16), blue)
		if rib_y > -496.0 and rib_y < -2.0:
			_add_visual_box(spoke, rib_name + "_S", Vector3(0.0, rib_y, -1.85), Vector3(6.08, 0.3, 0.2), blue)

	# Altitude & gravity Label3D markers facing +Z inside the shaft.
	var markers: Array = [
		[-498.5, "500m | 1.00g RING"],
		[-375.0, "375m | 0.75g"],
		[-250.0, "250m | 0.50g"],
		[-125.0, "125m | 0.25g"],
		[-25.0, "25m | 0.05g EVA"],
		[-0.5, "0m | 0.00g HUB"],
	]
	for marker in markers:
		var lbl := Label3D.new()
		lbl.name = "GravityMarker_%d" % int(absf(marker[0]))
		lbl.position = Vector3(0.0, float(marker[0]), -8.3)
		lbl.pixel_size = 0.008
		lbl.font_size = 48
		lbl.text = String(marker[1])
		lbl.modulate = Color(0.95, 0.96, 1.0)
		spoke.add_child(lbl)


static func _build_central_hub(
	parent: Node3D,
	orange: Material,
	green: Material = null,
	open_docking_slot: bool = false
) -> Dictionary:
	var hub := Node3D.new()
	hub.name = "CentralZeroGHub"
	parent.add_child(hub)

	# Bay enclosure: x in [-18, +18], y in [-12, +16], z in [-1.5, +46.0].
	_add_static_box(hub, "BayFloor", Vector3(0.0, -12.25, 22.25), Vector3(36.0, 0.5, 47.5), orange, LAYER_STATION_STATIC)
	_add_static_box(hub, "BayWallWest", Vector3(-18.25, 2.0, 22.25), Vector3(0.5, 28.0, 47.5), orange, LAYER_STATION_STATIC)
	_add_static_box(hub, "BayWallEast", Vector3(18.25, 2.0, 22.25), Vector3(0.5, 28.0, 47.5), orange, LAYER_STATION_STATIC)

	# Ceiling ribs leaving open central skylight strip to observe exterior spinning star markers.
	_add_static_box(hub, "BayCeilingWest", Vector3(-12.5, 16.25, 22.25), Vector3(11.0, 0.5, 47.5), orange, LAYER_STATION_STATIC)
	_add_static_box(hub, "BayCeilingEast", Vector3(12.5, 16.25, 22.25), Vector3(11.0, 0.5, 47.5), orange, LAYER_STATION_STATIC)
	_add_invisible_collider(hub, "BayCeilingSkylightBarrier", Vector3(0.0, 16.25, 22.25), Vector3(14.0, 0.4, 47.5), LAYER_STATION_STATIC)
	for z_rib in [4.0, 16.0, 28.0, 40.0]:
		_add_static_box(hub, "BayCeilingRib_%d" % int(z_rib), Vector3(0.0, 16.25, float(z_rib)), Vector3(14.0, 0.5, 1.2), orange, LAYER_STATION_STATIC)

	# Aft bay wall at z = -1.65 leaving spoke doorway open at x in [-3.2, +3.2], y in [-2.0, +2.0] and clear of HubDoorSill.
	_add_static_box(hub, "AftWallWest", Vector3(-10.6, 2.0, -1.65), Vector3(14.8, 28.0, 0.3), orange, LAYER_STATION_STATIC)
	_add_static_box(hub, "AftWallEast", Vector3(10.6, 2.0, -1.65), Vector3(14.8, 28.0, 0.3), orange, LAYER_STATION_STATIC)
	_add_static_box(hub, "AftWallLower", Vector3(0.0, -7.2, -1.65), Vector3(6.4, 9.6, 0.3), orange, LAYER_STATION_STATIC)
	_add_static_box(hub, "AftWallUpper", Vector3(0.0, 9.0, -1.65), Vector3(6.4, 14.0, 0.3), orange, LAYER_STATION_STATIC)

	# Forward bay wall at z = +46.25 framing Stage 2 docking slot aperture (x in [-9, +9], y in [-5, +5]).
	_add_static_box(hub, "FwdWallWest", Vector3(-13.5, 2.0, 46.25), Vector3(9.0, 28.0, 0.5), orange, LAYER_STATION_STATIC)
	_add_static_box(hub, "FwdWallEast", Vector3(13.5, 2.0, 46.25), Vector3(9.0, 28.0, 0.5), orange, LAYER_STATION_STATIC)
	_add_static_box(hub, "FwdWallLower", Vector3(0.0, -8.5, 46.25), Vector3(18.0, 7.0, 0.5), orange, LAYER_STATION_STATIC)
	_add_static_box(hub, "FwdWallUpper", Vector3(0.0, 10.5, 46.25), Vector3(18.0, 11.0, 0.5), orange, LAYER_STATION_STATIC)
	if not open_docking_slot:
		_add_invisible_collider(hub, "DockingSlotContainment", Vector3(0.0, 0.0, 46.35), Vector3(18.0, 10.0, 0.3), LAYER_STATION_STATIC)

	var slot_label := Label3D.new()
	slot_label.name = "DockingSlotLabel"
	slot_label.position = Vector3(0.0, 5.6, 45.8)
	slot_label.rotation = Vector3(0.0, PI, 0.0)
	slot_label.pixel_size = 0.01
	slot_label.font_size = 48
	slot_label.text = "DOCKING SLOT APERTURE (OPEN)" if open_docking_slot else "DOCKING SLOT APERTURE (STAGE 2)"
	slot_label.modulate = Color(1.0, 0.72, 0.35)
	hub.add_child(slot_label)

	# Ferrous Transfer Walkway: x in [-4, +4], z in [-1.5, +13.5], top at y = -2.0.
	_add_static_box(
		hub,
		"FerrousTransferWalkway",
		Vector3(0.0, -2.2, 6.0),
		Vector3(8.0, 0.4, 15.0),
		orange,
		LAYER_STATION_FERROUS,
		true
	)

	# Gentle ferrous boarding ramp from walkway (z = +11.8, y = -2.0) up to shuttle aft deck (z = +13.5, y = -1.5).
	var ramp_body := _add_static_box(
		hub,
		"ShuttleBoardingRamp",
		Vector3(0.0, -1.95, 12.65),
		Vector3(4.0, 0.4, 1.8),
		orange,
		LAYER_STATION_FERROUS,
		true
	)
	ramp_body.rotation = Vector3(-atan2(0.5, 1.7), 0.0, 0.0)

	# Port & Starboard EVA Ferrous Test Plates centered at (+-10.0, 0.0, +16.0).
	for side_sign in [-1.0, 1.0]:
		var side_name := "Port" if side_sign < 0.0 else "Starboard"
		_add_static_box(
			hub,
			side_name + "EvaFerrousPlate",
			Vector3(side_sign * 10.0, 0.0, 16.0),
			Vector3(0.4, 6.0, 8.0),
			orange,
			LAYER_STATION_FERROUS,
			true
		)
		var plate_lbl := Label3D.new()
		plate_lbl.name = side_name + "PlateLabel"
		plate_lbl.position = Vector3(side_sign * 9.7, 2.2, 16.0)
		plate_lbl.rotation = Vector3(0.0, side_sign * -PI * 0.5, 0.0)
		plate_lbl.pixel_size = 0.006
		plate_lbl.font_size = 38
		plate_lbl.text = "%s EVA FERROUS TEST PLATE\n[M] MAG-BOOTS" % side_name.to_upper()
		plate_lbl.modulate = Color(1.0, 0.82, 0.45)
		hub.add_child(plate_lbl)

	# Mechanical docking clamp pylons around (0, -3.5, 24) securing shuttle ventral skids.
	var pylon_y := -8.025 if open_docking_slot else -7.9
	var pylon_h := 7.95 if open_docking_slot else 8.2
	var cradle_y := -4.22 if open_docking_slot else -3.9
	for x_side in [-2.2, 2.2]:
		for z_clamp in [20.5, 27.5]:
			_add_static_box(
				hub,
				"DockingPylon_%d_%d" % [int(x_side * 10.0), int(z_clamp)],
				Vector3(x_side, pylon_y, z_clamp),
				Vector3(0.6, pylon_h, 0.9),
				orange,
				LAYER_STATION_STATIC
			)
	_add_static_box(hub, "DockingCradleBeamW", Vector3(-2.2, cradle_y, 24.0), Vector3(0.7, 0.35, 9.0), orange, LAYER_STATION_STATIC)
	_add_static_box(hub, "DockingCradleBeamE", Vector3(2.2, cradle_y, 24.0), Vector3(0.7, 0.35, 9.0), orange, LAYER_STATION_STATIC)

	var clamp_jaws: Node3D = null
	if open_docking_slot and green != null:
		clamp_jaws = Node3D.new()
		clamp_jaws.name = "DockingClampJaws"
		clamp_jaws.set_meta("jaws_open", false)
		hub.add_child(clamp_jaws)
		for z_jaw in [22.0, 26.5]:
			var jaw_tag := "Fwd" if z_jaw > 24.0 else "Aft"
			_add_visual_box(clamp_jaws, "PortJaw" + jaw_tag, Vector3(-2.55, -3.92, z_jaw), Vector3(0.32, 0.48, 0.9), green)
			_add_visual_box(clamp_jaws, "StbdJaw" + jaw_tag, Vector3(2.55, -3.92, z_jaw), Vector3(0.32, 0.48, 0.9), green)

	return {
		"docking_clamp_jaws": clamp_jaws,
	}


static func _build_exterior_shell(
	parent: Node3D,
	blue: Material,
	orange: Material,
	green: Material
) -> void:
	var ext := Node3D.new()
	ext.name = "StationExteriorShell"
	parent.add_child(ext)

	# Exterior radial spoke arm casing from Hub (-12.5) down to Ring (-494.0).
	_add_visual_box(ext, "SpokeArmShellWest", Vector3(-4.2, -253.0, -5.0), Vector3(0.8, 481.0, 8.6), blue)
	_add_visual_box(ext, "SpokeArmShellEast", Vector3(4.2, -253.0, -5.0), Vector3(0.8, 481.0, 8.6), blue)
	_add_visual_box(ext, "SpokeArmShellNorth", Vector3(0.0, -253.0, -9.2), Vector3(8.8, 481.0, 0.6), blue)

	# Exterior Hub hull armor ribs & octagonal collar framing the open docking slot.
	_add_visual_box(ext, "HubShellPort", Vector3(-19.2, 2.0, 22.25), Vector3(1.2, 29.0, 49.0), orange)
	_add_visual_box(ext, "HubShellStbd", Vector3(19.2, 2.0, 22.25), Vector3(1.2, 29.0, 49.0), orange)
	_add_visual_box(ext, "HubShellBottom", Vector3(0.0, -13.1, 22.25), Vector3(38.4, 1.2, 49.0), orange)
	_add_visual_box(ext, "HubShellTopPort", Vector3(-13.2, 17.1, 22.25), Vector3(12.0, 1.2, 49.0), orange)
	_add_visual_box(ext, "HubShellTopStbd", Vector3(13.2, 17.1, 22.25), Vector3(12.0, 1.2, 49.0), orange)
	_add_visual_box(ext, "HubShellAftWest", Vector3(-11.1, 2.0, -2.42), Vector3(15.0, 29.0, 1.2), orange)
	_add_visual_box(ext, "HubShellAftEast", Vector3(11.1, 2.0, -2.42), Vector3(15.0, 29.0, 1.2), orange)
	_add_visual_box(ext, "HubShellAftUpper", Vector3(0.0, 9.45, -2.42), Vector3(7.2, 14.1, 1.2), orange)

	# Exterior forward aperture collar at z = 46.8 (clear of x in [-9, +9], y in [-5, +5]).
	_add_visual_box(ext, "ApertureCollarTop", Vector3(0.0, 6.2, 46.8), Vector3(22.0, 2.0, 0.8), orange)
	_add_visual_box(ext, "ApertureCollarBottom", Vector3(0.0, -6.2, 46.8), Vector3(22.0, 2.0, 0.8), orange)
	_add_visual_box(ext, "ApertureCollarWest", Vector3(-10.2, 0.0, 46.8), Vector3(2.0, 10.4, 0.8), orange)
	_add_visual_box(ext, "ApertureCollarEast", Vector3(10.2, 0.0, 46.8), Vector3(2.0, 10.4, 0.8), orange)

	# Docking approach beacon frame posts at z = +58, +78, +100 (wide 21 m x 11 m clear tunnel).
	for z_beacon in [58.0, 78.0, 100.0]:
		var frame := Node3D.new()
		frame.name = "ApproachBeaconFrame_%d" % int(z_beacon)
		frame.position = Vector3(0.0, 0.0, float(z_beacon))
		ext.add_child(frame)
		_add_visual_box(frame, "BeaconTop", Vector3(0.0, 6.6, 0.0), Vector3(24.0, 0.6, 0.6), orange)
		_add_visual_box(frame, "BeaconBottom", Vector3(0.0, -6.6, 0.0), Vector3(24.0, 0.6, 0.6), orange)
		_add_visual_box(frame, "BeaconPort", Vector3(-11.7, 0.0, 0.0), Vector3(0.6, 12.6, 0.6), orange)
		_add_visual_box(frame, "BeaconStbd", Vector3(11.7, 0.0, 0.0), Vector3(0.6, 12.6, 0.6), orange)
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				_add_visual_box(
					frame,
					"CornerLight_%s_%s" % ["W" if sx < 0.0 else "E", "S" if sy < 0.0 else "N"],
					Vector3(sx * 10.9, sy * 5.8, 0.0),
					Vector3(0.55, 0.55, 0.75),
					green
				)


static func _build_call_consoles(
	parent: Node3D,
	blue: Material,
	orange: Material,
	green: Material,
	tram: Node
) -> Dictionary:
	# Ring call console at (2.8, -498.945, -1.2), seated 5 mm into pedestal top with inset X/Z.
	_add_static_box(parent, "RingCallPedestal", Vector3(2.8, -499.55, -1.2), Vector3(0.48, 0.9, 0.38), blue, LAYER_STATION_STATIC)
	var ring_console := InteractableConsoleScript.new()
	ring_console.name = "RingTramCallConsole"
	ring_console.position = Vector3(2.8, -498.945, -1.2)
	ring_console.setup("call_to_ring", "[F] Call Tram to Ring", green, Vector3(0.36, 0.32, 0.24))
	if tram != null:
		ring_console.interacted.connect(func(_actor: Node) -> void:
			tram.call("call_to_ring")
		)
	parent.add_child(ring_console)

	# Hub call console at (2.8, -0.945, -1.2), seated 5 mm into pedestal top with inset X/Z.
	_add_static_box(parent, "HubCallPedestal", Vector3(2.8, -1.55, -1.2), Vector3(0.48, 0.9, 0.38), orange, LAYER_STATION_STATIC)
	var hub_console := InteractableConsoleScript.new()
	hub_console.name = "HubTramCallConsole"
	hub_console.position = Vector3(2.8, -0.945, -1.2)
	hub_console.setup("call_to_hub", "[F] Call Tram to Hub", green, Vector3(0.36, 0.32, 0.24))
	if tram != null:
		hub_console.interacted.connect(func(_actor: Node) -> void:
			tram.call("call_to_hub")
		)
	parent.add_child(hub_console)

	return {
		"ring": ring_console,
		"hub": hub_console,
	}


static func _build_exterior_star_ring(parent: Node3D) -> Node3D:
	var star_ring := Node3D.new()
	star_ring.name = "ExteriorStarRing"
	parent.add_child(star_ring)

	var star_mat := StandardMaterial3D.new()
	star_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_mat.albedo_color = Color(0.9, 0.95, 1.0)

	var count := 36
	for i in range(count):
		var angle := (TAU * float(i)) / float(count)
		var r := 650.0
		var z_off := float((i % 5) - 2) * 45.0 + 25.0
		var star := MeshInstance3D.new()
		star.name = "StarMarker_%02d" % i
		var mesh := BoxMesh.new()
		mesh.size = Vector3(4.5, 4.5, 4.5)
		star.mesh = mesh
		star.material_override = star_mat
		star.position = Vector3(cos(angle) * r, sin(angle) * r, z_off)
		star_ring.add_child(star)

	# Additional high-radial stars ahead of the forward docking slot for obvious spin cue.
	for j in range(12):
		var angle_f := (TAU * float(j)) / 12.0
		var r_f := 180.0
		var star_f := MeshInstance3D.new()
		star_f.name = "ForwardStarMarker_%02d" % j
		var mesh_f := BoxMesh.new()
		mesh_f.size = Vector3(3.0, 3.0, 3.0)
		star_f.mesh = mesh_f
		star_f.material_override = star_mat
		star_f.position = Vector3(cos(angle_f) * r_f, sin(angle_f) * r_f, 320.0)
		star_ring.add_child(star_f)

	return star_ring


static func _add_static_box(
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


static func _add_invisible_collider(
	parent: Node3D,
	body_name: String,
	center: Vector3,
	size: Vector3,
	col_layer: int
) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = body_name
	body.position = center
	body.collision_layer = col_layer
	body.collision_mask = 0
	parent.add_child(body)

	var col_shape := CollisionShape3D.new()
	col_shape.name = "Collider"
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	col_shape.shape = box_shape
	body.add_child(col_shape)
	return body
