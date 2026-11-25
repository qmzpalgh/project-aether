class_name PlanetCollision
extends Node3D
## Deterministic CPU trimesh tiles around a focus point, cut from the same lattice `PlanetTerrain.sample` uses.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const PlanetTerrainScript := preload("res://src/core/astro/planet_terrain.gd")

const LAYER_PLANET_SURFACE := 256
const TILE_CELLS := 16
const KEEP_RADIUS := 2

var terrain: PlanetTerrainScript = null
var site_d: Vector3dScript = null
var site_basis: Basis = Basis.IDENTITY

var _tiles: Dictionary = {}
var _indices: PackedInt32Array


func setup(p_terrain: PlanetTerrainScript) -> void:
	terrain = p_terrain
	_indices = PlanetTerrainScript.grid_indices(TILE_CELLS)


## Moves the local site frame; existing tiles are rebuilt on demand.
func set_site(p_site: Vector3dScript, p_basis: Basis) -> void:
	site_d = p_site
	site_basis = p_basis
	clear()


func set_terrain(p_terrain: PlanetTerrainScript) -> void:
	clear()
	terrain = p_terrain


func clear() -> void:
	for key in _tiles:
		_tiles[key].queue_free()
	_tiles.clear()


func get_tile_count() -> int:
	return _tiles.size()


## Ensures the tile under `focus` exists now and at most one missing neighbour per call.
func update_focus(focus: Vector3dScript) -> void:
	var dir := focus.normalized()
	var loc := PlanetTerrainScript.locate(dir)
	var face: int = loc[0]
	var ci := floori(float(loc[1]) / TILE_CELLS)
	var cj := floori(float(loc[2]) / TILE_CELLS)
	var wanted: Dictionary = {}
	var built_neighbour := false
	for ring in range(KEEP_RADIUS):
		for dj in range(-ring, ring + 1):
			for di in range(-ring, ring + 1):
				if maxi(absi(di), absi(dj)) != ring:
					continue
				var key := _resolve_tile(face, ci + di, cj + dj)
				wanted[key] = true
				if _tiles.has(key) or (ring > 0 and built_neighbour):
					continue
				_build_tile(key)
				built_neighbour = built_neighbour or ring > 0
	for key in _tiles.keys():
		if not wanted.has(key):
			_tiles[key].queue_free()
			_tiles.erase(key)


## Tile key, following the surface across cube-face seams.
func _resolve_tile(face: int, ti: int, tj: int) -> Vector3i:
	var count := PlanetTerrainScript.GRID_CELLS / TILE_CELLS
	if ti >= 0 and tj >= 0 and ti < count and tj < count:
		return Vector3i(face, ti, tj)
	var d := PlanetTerrainScript.face_direction(
		face, 2.0 * (ti + 0.5) / count - 1.0, 2.0 * (tj + 0.5) / count - 1.0
	)
	var loc := PlanetTerrainScript.locate(d)
	return Vector3i(
		loc[0],
		clampi(floori(float(loc[1]) / TILE_CELLS), 0, count - 1),
		clampi(floori(float(loc[2]) / TILE_CELLS), 0, count - 1)
	)


func _build_tile(key: Vector3i) -> void:
	var patch := terrain.build_patch(
		key.x, key.y * TILE_CELLS, key.z * TILE_CELLS, TILE_CELLS, 1, false
	)
	var inv := site_basis.inverse()
	var faces := PackedVector3Array()
	faces.resize(_indices.size())
	for k in range(_indices.size()):
		faces[k] = inv * patch.vertices[_indices[k]]
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var body := StaticBody3D.new()
	body.name = "Tile_%d_%d_%d" % [key.x, key.y, key.z]
	body.collision_layer = LAYER_PLANET_SURFACE
	body.collision_mask = 0
	body.position = inv * patch.center_d.to_local_vector3(site_d)
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)
	_tiles[key] = body
