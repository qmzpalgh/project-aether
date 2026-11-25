class_name PlanetTerrainView
extends Node3D
## Cube-sphere quadtree that streams greybox terrain meshes from orbit to touchdown.
##
## Vertex work runs on WorkerThreadPool. A chunk only splits once all four children are ready, so there are
## never holes. High above the ground the whole visual root is scaled about the camera (which preserves the
## image) so every chunk draws in front of the CelestialView shells.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const PlanetTerrainScript := preload("res://src/core/astro/planet_terrain.gd")

const SPLIT_FACTOR := 1.8
const MERGE_FACTOR := 2.4
const MAX_JOBS := 6
const MAX_UPLOADS_PER_UPDATE := 4
const REANCHOR_M := 2000.0
const SCALED_EXTENT_M := 105000.0
const RELIEF_MARGIN_M := 65000.0
const RELIEF_BOUND_M := 2500.0
const ACTIVE_ALTITUDE_M := 600000.0
const CELLS := PlanetTerrainScript.CHUNK_CELLS


class Chunk extends RefCounted:
	var face: int = 0
	var level: int = 0
	var x: int = 0
	var y: int = 0
	var size_m: float = 0.0
	var center_d: Vector3dScript = null
	## Centre relative to the view anchor.
	var local: Vector3 = Vector3.ZERO
	var children: Array[Chunk] = []
	var mesh: MeshInstance3D = null
	var queued: bool = false
	var discarded: bool = false


var terrain: PlanetTerrainScript = null
var active: bool = false
var visible_chunk_count: int = 0
var deepest_visible_level: int = 0

var _roots: Array[Chunk] = []
var _anchor_d: Vector3dScript = null
var _cam_local: Vector3 = Vector3.ZERO
var _horizon_m: float = 0.0
var _material: StandardMaterial3D = null
var _indices: PackedInt32Array
var _wanted: Array[Chunk] = []
var _tasks: Dictionary = {}
var _results: Array = []
var _mutex := Mutex.new()


func setup(p_terrain: PlanetTerrainScript) -> void:
	terrain = p_terrain
	_anchor_d = Vector3dScript.zero()
	_indices = _build_indices()
	_material = StandardMaterial3D.new()
	_material.vertex_color_use_as_albedo = true
	_material.vertex_color_is_srgb = true
	_material.roughness = 0.95
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	for face in range(6):
		_roots.append(_make_chunk(face, 0, 0, 0))
	visible = false


func _exit_tree() -> void:
	_flush_jobs()


## Replaces the body being drawn. Null hides the view.
func set_terrain(p_terrain: PlanetTerrainScript) -> void:
	_flush_jobs()
	for root in _roots:
		_discard_children(root)
		if root.mesh != null:
			root.mesh.queue_free()
			root.mesh = null
	_roots.clear()
	active = false
	visible = false
	terrain = p_terrain
	if terrain == null:
		return
	_anchor_d = Vector3dScript.zero()
	for face in range(6):
		_roots.append(_make_chunk(face, 0, 0, 0))


func _flush_jobs() -> void:
	for id in _tasks.keys():
		WorkerThreadPool.wait_for_task_completion(id)
	_tasks.clear()
	_results.clear()


## True once the coarse planet is drawable, so the far sphere proxy can hide.
func is_ready_to_show() -> bool:
	if not active:
		return false
	for root in _roots:
		if root.mesh == null:
			return false
	return true


func get_pending_job_count() -> int:
	return _tasks.size()


## `cam_rel` is the camera relative to the body centre; `world_from_body` rotates body axes into World3D.
func update_view(
	cam_rel: Vector3dScript, world_from_body: Basis, cam_world: Vector3
) -> void:
	var altitude := cam_rel.length() - terrain.radius_m
	active = altitude < ACTIVE_ALTITUDE_M
	_collect_results()
	if not active:
		visible = false
		return
	if cam_rel.distance_to(_anchor_d) > REANCHOR_M:
		_anchor_d = cam_rel.duplicate()
		for root in _roots:
			_reanchor(root)
	_cam_local = cam_rel.to_local_vector3(_anchor_d)

	var r := terrain.radius_m
	var low := r - RELIEF_BOUND_M
	_horizon_m = (
		sqrt(maxf(cam_rel.length_squared() - low * low, 0.0))
		+ sqrt((r + RELIEF_BOUND_M) * (r + RELIEF_BOUND_M) - low * low)
	)
	var reach := sqrt(maxf(cam_rel.length_squared() - r * r, 0.0)) + RELIEF_MARGIN_M
	var view_scale := minf(1.0, SCALED_EXTENT_M / reach)
	global_transform = Transform3D(
		world_from_body.scaled_local(Vector3.ONE * view_scale),
		cam_world - world_from_body * _cam_local * view_scale
	)

	_wanted.clear()
	visible_chunk_count = 0
	deepest_visible_level = 0
	for root in _roots:
		if root.mesh == null:
			_wanted.append(root)
		else:
			_visit(root)
	visible = is_ready_to_show()
	_start_jobs()


func _visit(chunk: Chunk) -> void:
	var distance := chunk.local.distance_to(_cam_local)
	if distance - chunk.size_m > _horizon_m:
		_hide(chunk)
		return
	if chunk.level < PlanetTerrainScript.MAX_LEVEL and distance < SPLIT_FACTOR * chunk.size_m:
		if chunk.children.is_empty():
			for k in range(4):
				chunk.children.append(
					_make_chunk(chunk.face, chunk.level + 1, chunk.x * 2 + (k & 1), chunk.y * 2 + (k >> 1))
				)
		var all_ready := true
		for child in chunk.children:
			if child.mesh == null:
				all_ready = false
				_wanted.append(child)
		if all_ready:
			chunk.mesh.visible = false
			for child in chunk.children:
				_visit(child)
			return
	elif not chunk.children.is_empty():
		if distance > MERGE_FACTOR * chunk.size_m:
			_discard_children(chunk)
	for child in chunk.children:
		_hide(child)
	chunk.mesh.visible = true
	visible_chunk_count += 1
	deepest_visible_level = maxi(deepest_visible_level, chunk.level)


func _hide(chunk: Chunk) -> void:
	if chunk.mesh != null:
		chunk.mesh.visible = false
	for child in chunk.children:
		_hide(child)


func _discard_children(chunk: Chunk) -> void:
	for child in chunk.children:
		_discard_children(child)
		child.discarded = true
		if child.mesh != null:
			child.mesh.queue_free()
			child.mesh = null
	chunk.children.clear()


func _reanchor(chunk: Chunk) -> void:
	chunk.local = chunk.center_d.to_local_vector3(_anchor_d)
	if chunk.mesh != null:
		chunk.mesh.position = chunk.local
	for child in chunk.children:
		_reanchor(child)


func _make_chunk(face: int, level: int, x: int, y: int) -> Chunk:
	var c := Chunk.new()
	c.face = face
	c.level = level
	c.x = x
	c.y = y
	var count := 1 << level
	c.size_m = terrain.radius_m * PI * 0.5 / count
	c.center_d = PlanetTerrainScript.face_direction(
		face, 2.0 * (x + 0.5) / count - 1.0, 2.0 * (y + 0.5) / count - 1.0
	).mul_scalar(terrain.radius_m)
	c.local = c.center_d.to_local_vector3(_anchor_d)
	return c


func _start_jobs() -> void:
	if _tasks.size() >= MAX_JOBS:
		return
	_wanted.sort_custom(func(a: Chunk, b: Chunk) -> bool:
		return a.level < b.level or (
			a.level == b.level
			and a.local.distance_squared_to(_cam_local) < b.local.distance_squared_to(_cam_local)
		)
	)
	for chunk in _wanted:
		if _tasks.size() >= MAX_JOBS:
			return
		if chunk.queued:
			continue
		chunk.queued = true
		var id := WorkerThreadPool.add_task(_build_job.bind(chunk), false, "terrain chunk")
		_tasks[id] = true


## Worker thread: touches only immutable chunk coordinates and the stateless terrain functions.
func _build_job(chunk: Chunk) -> void:
	var stride := 1 << (PlanetTerrainScript.MAX_LEVEL - chunk.level)
	var span := CELLS * stride
	var patch := terrain.build_patch(chunk.face, chunk.x * span, chunk.y * span, CELLS, stride, true)
	var up := patch.center_d.normalized().to_vector3()
	var verts := patch.vertices
	var norms := patch.normals
	var base := verts.size()
	var colors := PackedColorArray()
	colors.resize(base + 4 * (CELLS + 1))
	for k in range(base):
		# Debug blue (gravity-active), lighter on heights and darker on slopes.
		var shade := clampf(0.72 + patch.heights[k] / 5000.0, 0.35, 1.05)
		shade *= lerpf(0.55, 1.0, clampf(norms[k].dot(up) * 2.0 - 1.0, 0.0, 1.0))
		# Per-vertex speckle gives a sense of speed and scale over smooth ground.
		shade *= 0.9 + 0.2 * float((k * 2654435761 + chunk.x * 97 + chunk.y * 193) >> 7 & 15) / 15.0
		colors[k] = Color(0.36 * shade, 0.48 * shade, 0.7 * shade)
	verts.resize(base + 4 * (CELLS + 1))
	norms.resize(base + 4 * (CELLS + 1))
	var drop := up * (chunk.size_m * 0.03 + 4.0)
	var edge := base
	for side in range(4):
		for k in range(CELLS + 1):
			var src := _edge_index(side, k)
			verts[edge] = verts[src] - drop
			norms[edge] = norms[src]
			colors[edge] = colors[src]
			edge += 1
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = colors
	_mutex.lock()
	_results.append([chunk, patch.center_d, arrays])
	_mutex.unlock()


func _collect_results() -> void:
	for id in _tasks.keys():
		if WorkerThreadPool.is_task_completed(id):
			WorkerThreadPool.wait_for_task_completion(id)
			_tasks.erase(id)
	var batch: Array = []
	_mutex.lock()
	while not _results.is_empty() and batch.size() < MAX_UPLOADS_PER_UPDATE:
		batch.append(_results.pop_front())
	_mutex.unlock()
	for entry in batch:
		var chunk: Chunk = entry[0]
		chunk.queued = false
		if chunk.discarded:
			continue
		var arrays: Array = entry[2]
		arrays[Mesh.ARRAY_INDEX] = _indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, _material)
		chunk.center_d = entry[1]
		chunk.local = chunk.center_d.to_local_vector3(_anchor_d)
		chunk.mesh = MeshInstance3D.new()
		chunk.mesh.name = "Chunk_%d_%d_%d_%d" % [chunk.face, chunk.level, chunk.x, chunk.y]
		chunk.mesh.mesh = mesh
		chunk.mesh.position = chunk.local
		chunk.mesh.visible = false
		chunk.mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(chunk.mesh)


static func _edge_index(side: int, k: int) -> int:
	var w := CELLS + 1
	match side:
		0:
			return k
		1:
			return CELLS * w + k
		2:
			return k * w
	return k * w + CELLS


static func _build_indices() -> PackedInt32Array:
	var out := PlanetTerrainScript.grid_indices(CELLS)
	var base := (CELLS + 1) * (CELLS + 1)
	for side in range(4):
		for k in range(CELLS):
			var a := _edge_index(side, k)
			var b := _edge_index(side, k + 1)
			var c := base + side * (CELLS + 1) + k
			out.append_array([a, b, c, b, c + 1, c])
	return out
