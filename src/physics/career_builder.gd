class_name CareerBuilder
extends RefCounted
## Stage 6 greybox hardware: concourse service consoles, Cargo Hold canisters, stow console, Engineering
## outfit modules, and the cockpit career MFD.

const ShuttleBuilderScript := preload("res://src/physics/shuttle_builder.gd")
const DebugMaterialsScript := preload("res://src/physics/debug_materials.gd")
const InteractableConsoleScript := preload("res://src/physics/interactable_console.gd")
const OutfittingModelScript := preload("res://src/core/careers/outfitting_model.gd")

const SERVICES := [
	["market", "COMMODITY MARKET", -7.0],
	["outfitting", "OUTFITTING", -3.5],
	["contacts", "CONTACTS", 4.0],
	["refuel", "REFUEL", 8.0],
]
const STAGE7_SERVICES := [
	["shipyard", "SHIPYARD", 12.0],
	["crew", "CREW LOUNGE", -11.0],
]
const SERVICE_Z := 7.6
const RING_RADIUS_M := 500.0
const MAX_CANISTERS := 32
const LAYER_STATION_STATIC := 1


## Adds service consoles to the ring concourse; returns id -> console.
static func build_services(station_root: Node3D, services: Array = SERVICES) -> Dictionary:
	var parent := station_root.get_node("StationGeometry/RingConcourse") as Node3D
	var blue := DebugMaterialsScript.blue_gravity()
	var green := DebugMaterialsScript.green_interactive()
	var out := {}
	for spec in services:
		var theta: float = float(spec[2]) / RING_RADIUS_M
		var root := Node3D.new()
		root.name = "Service_%s" % spec[0]
		root.transform = Transform3D(
			Basis(Vector3.BACK, theta), Vector3(sin(theta), -cos(theta), 0.0) * RING_RADIUS_M
		)
		parent.add_child(root)
		ShuttleBuilderScript._add_box_body(
			root, "Pedestal", Vector3(0.0, 0.5, SERVICE_Z), Vector3(1.0, 1.0, 0.5), blue, LAYER_STATION_STATIC
		)
		var console := InteractableConsoleScript.new()
		console.name = "Console"
		console.position = Vector3(0.0, 1.18, SERVICE_Z - 0.05)
		console.setup(spec[0], "[F] %s" % String(spec[1]).capitalize(), green, Vector3(0.8, 0.4, 0.3))
		root.add_child(console)
		var sign_label := ShuttleBuilderScript._add_label(
			root, "Sign", Vector3(0.0, 2.2, SERVICE_Z + 0.3), spec[1], 40, Vector3(0.0, PI, 0.0)
		)
		sign_label.modulate = Color(0.7, 1.0, 0.8)
		out[spec[0]] = console
	return out


static func build_ship(shuttle_root: Node3D) -> Dictionary:
	var hull := shuttle_root.get_node("ShuttleHull") as Node3D
	var green := DebugMaterialsScript.green_interactive()
	var orange := DebugMaterialsScript.orange_zero_g()
	var cargo := hull.get_node("Room_CargoHold") as Node3D
	var refs := {}

	var rack := Node3D.new()
	rack.name = "CargoRack"
	cargo.add_child(rack)
	var canisters: Array[MeshInstance3D] = []
	for k in range(MAX_CANISTERS):
		var col := k / 4
		var canister := ShuttleBuilderScript._add_visual_box(
			rack, "Canister_%02d" % k,
			Vector3(-3.18, -1.22 + (k % 4) * 0.56, 1.1 - col * 0.7), Vector3(0.5, 0.5, 0.6), green
		)
		canister.visible = false
		canisters.append(canister)
	refs["canisters"] = canisters

	var stow := InteractableConsoleScript.new()
	stow.name = "CargoStowConsole"
	stow.position = Vector3(3.385, -0.2, 0.9)
	stow.setup("cargo_stow", "[F] Stow Cargo", green, Vector3(0.24, 0.32, 0.4))
	cargo.add_child(stow)
	ShuttleBuilderScript._add_label(
		cargo, "CargoStowLabel", Vector3(3.38, 0.15, 0.9), "STOW CARGO", 20, Vector3(0.0, -PI * 0.5, 0.0)
	)
	refs["stow_console"] = stow

	var eng := hull.get_node("Room_EngineeringBay") as Node3D
	var modules := Node3D.new()
	modules.name = "OutfitModules"
	eng.add_child(modules)
	var displays := {}
	for k in range(OutfittingModelScript.SLOT_ORDER.size()):
		var slot: String = OutfittingModelScript.SLOT_ORDER[k]
		var side := -1.0 if k < 4 else 1.0
		var z: float = [2.0, 3.0, 5.4, 6.4][k % 4]
		var box := ShuttleBuilderScript._add_visual_box(
			modules, "Outfit_%s" % slot, Vector3(3.2 * side, 1.12, z), Vector3(0.5, 0.5, 0.5), orange
		)
		var label := ShuttleBuilderScript._add_label(
			modules, "OutfitLabel_%s" % slot, Vector3(2.75 * side, 1.12, z), slot, 18,
			Vector3(0.0, -PI * 0.5 * side, 0.0)
		)
		label.pixel_size = 0.0032
		label.outline_size = 4
		displays[slot] = [box, label]
	refs["outfit_displays"] = displays

	var cockpit := hull.get_node("Room_Cockpit") as Node3D
	var mfd := ShuttleBuilderScript._add_label(
		cockpit, "CockpitCareerMfdLabel", Vector3(-0.95, 0.75, -8.9), "CAREER MFD", 22, Vector3(0.1, 0.35, 0.0)
	)
	mfd.pixel_size = 0.0016
	mfd.modulate = Color(1.0, 0.62, 0.55)
	mfd.outline_size = 4
	refs["career_mfd"] = mfd
	return refs


## Reflects fitted modules physically: larger casings and new labels.
static func apply_outfit(displays: Dictionary, outfit: OutfittingModelScript) -> void:
	for slot in displays:
		var grade := outfit.get_grade(slot)
		(displays[slot][0] as MeshInstance3D).scale = Vector3.ONE * (0.7 + 0.3 * grade)
		(displays[slot][1] as Label3D).text = outfit.describe(slot)


static func apply_cargo(canisters: Array, units: int) -> void:
	for k in range(canisters.size()):
		(canisters[k] as MeshInstance3D).visible = k < units
