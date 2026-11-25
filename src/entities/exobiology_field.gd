class_name ExobiologyField
extends Node3D
## Spawns sampleable specimens on PlanetGrid around a landed player inside a mapped biological hotspot.

const ExobiologyModelScript := preload("res://src/core/careers/exobiology_model.gd")
const PlanetTerrainScript := preload("res://src/core/astro/planet_terrain.gd")
const InteractableConsoleScript := preload("res://src/physics/interactable_console.gd")
const DebugMaterialsScript := preload("res://src/physics/debug_materials.gd")
const Vector3dScript := preload("res://src/core/math/vector3d.gd")

signal specimen_sampled(genus: String, position_d: Vector3dScript)

const RANGE_M := 250.0
const REFRESH_M := 25.0

var _specimens: Dictionary = {}
var _last_focus: Vector3dScript = null


func clear() -> void:
	for id in _specimens:
		_specimens[id].queue_free()
	_specimens.clear()
	_last_focus = null


func get_specimens() -> Array:
	return _specimens.values()


## `focus` is the player's moon-relative position; site pose comes from PlanetGrid.
func update_focus(
	focus: Vector3dScript,
	model: ExobiologyModelScript,
	terrain: PlanetTerrainScript,
	site_d: Vector3dScript,
	site_basis: Basis
) -> void:
	if _last_focus != null and focus.distance_to(_last_focus) < REFRESH_M:
		return
	_last_focus = focus.duplicate()
	var wanted := {}
	var inv := site_basis.inverse()
	for c in model.get_colonies_near(focus.normalized(), RANGE_M):
		wanted[c.id] = true
		if _specimens.has(c.id):
			continue
		var ground := terrain.sample(c.direction.mul_scalar(terrain.radius_m))
		var pos_d := c.direction.mul_scalar(ground.radius_m)
		var node := InteractableConsoleScript.new()
		node.name = "Specimen_%d" % c.id
		node.setup(
			"specimen", "[F] Sample %s" % c.genus,
			DebugMaterialsScript.green_interactive(), Vector3(0.7, 1.2, 0.7)
		)
		add_child(node)
		var up := inv * ground.up
		var side := up.cross(Vector3.BACK if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
		node.transform = Transform3D(
			Basis(side, up, side.cross(up)), inv * pos_d.to_local_vector3(site_d) + up * 0.55
		)
		node.set_meta("genus", c.genus)
		node.interacted.connect(func(_actor: Node) -> void: specimen_sampled.emit(c.genus, pos_d))
		_specimens[c.id] = node
	for id in _specimens.keys():
		if not wanted.has(id):
			_specimens[id].queue_free()
			_specimens.erase(id)
