class_name HullSkinBuilder
extends RefCounted
## Stage 7 art pass: dresses a hull in its authored PBR exterior (built by tools/blender/<hull>/build_*.py)
## and hides the greybox exterior pods it replaces.
##
## Visual only: every greybox collider, walkable room, hatch, ramp, gear leg and SRV door stays in place, so
## physics, docking and the scene checks are unaffected. The greybox engine bells keep their nodes (the
## Stage 7 plumes hang off them); only their meshes are swapped out while a skin is shown.

const HullSkinScript := preload("res://src/entities/hull_skin.gd")

const NODE_NAME := "HullSkin"
const SKINS := {"wren": "res://assets/ships/wren/wren_hull.gltf"}
const GREYBOX_MESH_META := "greybox_mesh"


static func has_skin(hull_id: String) -> bool:
	return SKINS.has(hull_id) and ResourceLoader.exists(SKINS[hull_id])


## Rebuilds the skin for `hull_id` under ShuttleHull. Returns the skin, or null when the hull has none
## (Heron / Albatross keep the restyled greybox until their own assets land).
static func apply(shuttle_root: Node3D, hull_id: String) -> HullSkinScript:
	var hull := shuttle_root.get_node("ShuttleHull") as Node3D
	remove(shuttle_root)
	var skinned := has_skin(hull_id)
	var pods := hull.get_node_or_null("ExteriorVisualPods") as Node3D
	if pods != null:
		_set_greybox_pods_hidden(pods, skinned)
	if not skinned:
		return null
	var scene := load(SKINS[hull_id]) as PackedScene
	if scene == null:
		_set_greybox_pods_hidden(pods, false)
		return null
	var skin := HullSkinScript.new()
	skin.name = NODE_NAME
	hull.add_child(skin)
	skin.setup(scene.instantiate() as Node3D)
	return skin


static func remove(shuttle_root: Node3D) -> void:
	var hull := shuttle_root.get_node("ShuttleHull") as Node3D
	var old := hull.get_node_or_null(NODE_NAME)
	if old != null:
		hull.remove_child(old)
		old.free()
	var pods := hull.get_node_or_null("ExteriorVisualPods") as Node3D
	if pods != null:
		_set_greybox_pods_hidden(pods, false)


static func _set_greybox_pods_hidden(pods: Node3D, hidden: bool) -> void:
	if pods == null:
		return
	for child in pods.get_children():
		var mesh_inst := child as MeshInstance3D
		if mesh_inst == null:
			continue
		if not String(mesh_inst.name).begins_with("MainThrusterBell"):
			mesh_inst.visible = not hidden
			continue
		# Keep the bell node (plume parent) visible; park its greybox mesh instead.
		if hidden and mesh_inst.mesh != null:
			mesh_inst.set_meta(GREYBOX_MESH_META, mesh_inst.mesh)
			mesh_inst.mesh = null
		elif not hidden and mesh_inst.has_meta(GREYBOX_MESH_META):
			mesh_inst.mesh = mesh_inst.get_meta(GREYBOX_MESH_META)
			mesh_inst.remove_meta(GREYBOX_MESH_META)
