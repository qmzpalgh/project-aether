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
## Stage 7 polish.
const POLISH_ACTIVE_ALTITUDE_M := 6000000.0
const MORPH_RATE := 1.0 / 36.0
const RELIEF_MAX_LEVEL := 8
const TerrainShader := preload("res://src/shaders/terrain_polish.gdshader")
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
	## 1 = drawn on the parent surface, 0 = full detail.
	var morph: float = 0.0
	var showing_children: bool = false


var terrain: PlanetTerrainScript = null
var active: bool = false
var polish: bool = false
var visible_chunk_count: int = 0
var deepest_visible_level: int = 0

var _roots: Array[Chunk] = []
var _anchor_d: Vector3dScript = null
var _cam_local: Vector3 = Vector3.ZERO
var _horizon_m: float = 0.0
var _material: StandardMaterial3D = null
var _shared_polish: ShaderMaterial = null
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


## Enables geomorphing, baked relief maps, and natural regolith colors; rebuilds the view.
func enable_polish() -> void:
	polish = true
	set_terrain(terrain)


## Relief baking costs several meshes' worth of noise, so polish streams on more workers.
func get_max_jobs() -> int:
	return clampi(OS.get_processor_count() - 4, MAX_JOBS, 12) if polish else MAX_JOBS


func get_active_altitude_m() -> float:
	return POLISH_ACTIVE_ALTITUDE_M if polish else ACTIVE_ALTITUDE_M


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
	active = altitude < get_active_altitude_m()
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
			if polish and not chunk.showing_children:
				for child in chunk.children:
					child.morph = 1.0
			chunk.showing_children = true
			if polish:
				for child in chunk.children:
					_set_morph(child, maxf(child.morph - MORPH_RATE, 0.0))
			chunk.mesh.visible = false
			for child in chunk.children:
				_visit(child)
			return
	elif polish and chunk.showing_children and _morph_out(chunk):
		return
	elif not chunk.children.is_empty():
		if distance > MERGE_FACTOR * chunk.size_m:
			_discard_children(chunk)
	chunk.showing_children = false
	for child in chunk.children:
		_hide(child)
	chunk.mesh.visible = true
	visible_chunk_count += 1
	deepest_visible_level = maxi(deepest_visible_level, chunk.level)


## Eases leaf children back onto this chunk's surface before it replaces them. True while still easing.
func _morph_out(chunk: Chunk) -> bool:
	var easing := false
	for child in chunk.children:
		if child.mesh == null:
			return false
		if child.showing_children:
			easing = true
		else:
			_set_morph(child, minf(child.morph + MORPH_RATE, 1.0))
			easing = easing or child.morph < 1.0
	if easing:
		chunk.mesh.visible = false
		for child in chunk.children:
			_visit(child)
	return easing


func _set_morph(chunk: Chunk, value: float) -> void:
	chunk.morph = value
	if chunk.mesh != null:
		chunk.mesh.set_instance_shader_parameter("morph", value)


## Offsets moving each vertex onto the half-resolution parent lattice (diagonal (0,0)-(1,1) split).
static func compute_morph_offsets(verts: PackedVector3Array, cells: int) -> PackedVector3Array:
	var w := cells + 1
	var out := PackedVector3Array()
	out.resize(w * w)
	for y in range(w):
		for x in range(w):
			var p := y * w + x
			var a := p
			var b := p
			if x & 1 == 1 and y & 1 == 1:
				a = p - w - 1
				b = p + w + 1
			elif x & 1 == 1:
				a = p - 1
				b = p + 1
			elif y & 1 == 1:
				a = p - w
				b = p + w
			out[p] = Vector3.ZERO if a == p else (verts[a] + verts[b]) * 0.5 - verts[p]
	return out


## Deterministic per-lattice-vertex grain in [0, 1]; shared edges hash identically across chunks and LODs.
static func vertex_grain(face: int, gx: int, gy: int) -> float:
	var h := ((gx * 374761393) ^ (gy * 668265263) ^ (face * 1274126177)) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float((h ^ (h >> 16)) & 255) / 255.0


func _hide(chunk: Chunk) -> void:
	if chunk.mesh != null:
		chunk.mesh.visible = false
	for child in chunk.children:
		_hide(child)


func _discard_children(chunk: Chunk) -> void:
	chunk.showing_children = false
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
	if _tasks.size() >= get_max_jobs():
		return
	_wanted.sort_custom(func(a: Chunk, b: Chunk) -> bool:
		return a.level < b.level or (
			a.level == b.level
			and a.local.distance_squared_to(_cam_local) < b.local.distance_squared_to(_cam_local)
		)
	)
	for chunk in _wanted:
		if _tasks.size() >= get_max_jobs():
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
	var morphs := compute_morph_offsets(verts, CELLS) if polish else PackedVector3Array()
	var tint := 0.0
	var base := verts.size()
	var colors := PackedColorArray()
	colors.resize(base + 4 * (CELLS + 1))
	var w := CELLS + 1
	for k in range(base):
		var q := patch.center_d.to_vector3() + verts[k]
		var v_up := q.normalized()
		# Debug blue (gravity-active), lighter on heights and darker on slopes.
		var shade := clampf(0.72 + patch.heights[k] / 5000.0, 0.35, 1.05)
		shade *= lerpf(0.55, 1.0, clampf(norms[k].dot(v_up) * 2.0 - 1.0, 0.0, 1.0))
		# Per-vertex speckle gives a sense of speed and scale over smooth ground.
		var gx := chunk.x * span + (k % w) * stride
		var gy := chunk.y * span + (k / w) * stride
		var grain := vertex_grain(chunk.face, gx, gy)
		shade *= (0.97 + 0.06 * grain) if polish else (0.9 + 0.2 * grain)
		if polish:
			# Regolith: regional warm / cool tint, brighter highlands.
			tint = terrain.get_region_mask(q.x, q.y, q.z, 7)
			colors[k] = Color(lerpf(0.46, 0.4, tint) * shade, lerpf(0.42, 0.41, tint) * shade, lerpf(0.37, 0.44, tint) * shade)
		else:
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
	var relief: Image = null
	if polish:
		_add_polish_arrays(arrays, morphs, norms)
		if chunk.level <= RELIEF_MAX_LEVEL:
			relief = _bake_relief(chunk)
	_mutex.lock()
	_results.append([chunk, patch.center_d, arrays, relief])
	_mutex.unlock()


## CUSTOM0 = morph offset, CUSTOM1 = parent normal, UV = chunk coordinates (skirts copy their edge).
func _add_polish_arrays(arrays: Array, morphs: PackedVector3Array, norms: PackedVector3Array) -> void:
	var w := CELLS + 1
	var base := w * w
	var total := base + 4 * w
	var c0 := PackedFloat32Array()
	var c1 := PackedFloat32Array()
	var uv := PackedVector2Array()
	c0.resize(total * 4)
	c1.resize(total * 4)
	uv.resize(total)
	for k in range(total):
		var src := k
		if k >= base:
			src = _edge_index((k - base) / w, (k - base) % w)
		var x := src % w
		var y := src / w
		var a := src
		var b := src
		if x & 1 == 1 and y & 1 == 1:
			a = src - w - 1
			b = src + w + 1
		elif x & 1 == 1:
			a = src - 1
			b = src + 1
		elif y & 1 == 1:
			a = src - w
			b = src + w
		var n := (norms[a] + norms[b]).normalized()
		var m := morphs[src]
		for c in range(3):
			c0[k * 4 + c] = m[c]
			c1[k * 4 + c] = n[c]
		uv[k] = Vector2(x, y) / CELLS
	arrays[Mesh.ARRAY_CUSTOM0] = c0
	arrays[Mesh.ARRAY_CUSTOM1] = c1
	arrays[Mesh.ARRAY_TEX_UV] = uv


## Object-space normals at 2-4x mesh resolution, so craters read from orbit (P-02).
func _bake_relief(chunk: Chunk) -> Image:
	var cells := 128 if chunk.level <= 2 else 64
	var span := CELLS << (PlanetTerrainScript.MAX_LEVEL - chunk.level)
	var patch := terrain.build_patch(
		chunk.face, chunk.x * span, chunk.y * span, cells, span / cells, true
	)
	var w := cells + 1
	var data := PackedByteArray()
	data.resize(w * w * 3)
	for k in range(w * w):
		var n := patch.normals[k] * 127.5 + Vector3.ONE * 127.5
		data[k * 3] = clampi(roundi(n.x), 0, 255)
		data[k * 3 + 1] = clampi(roundi(n.y), 0, 255)
		data[k * 3 + 2] = clampi(roundi(n.z), 0, 255)
	var image := Image.create_from_data(w, w, false, Image.FORMAT_RGB8, data)
	image.generate_mipmaps()
	return image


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
		if polish:
			mesh.add_surface_from_arrays(
				Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
				(Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
				| (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
			)
			mesh.surface_set_material(0, _make_polish_material(entry[3]))
		else:
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(0, _material)
		chunk.center_d = entry[1]
		chunk.local = chunk.center_d.to_local_vector3(_anchor_d)
		chunk.mesh = MeshInstance3D.new()
		chunk.mesh.name = "Chunk_%d_%d_%d_%d" % [chunk.face, chunk.level, chunk.x, chunk.y]
		chunk.mesh.mesh = mesh
		if polish:
			chunk.mesh.set_instance_shader_parameter("has_relief", 1.0 if entry[3] != null else 0.0)
			_set_morph(chunk, chunk.morph)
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


func _make_polish_material(relief: Image) -> ShaderMaterial:
	if relief == null:
		if _shared_polish == null:
			_shared_polish = ShaderMaterial.new()
			_shared_polish.shader = TerrainShader
		return _shared_polish
	var mat := ShaderMaterial.new()
	mat.shader = TerrainShader
	mat.set_shader_parameter("relief", ImageTexture.create_from_image(relief))
	return mat
