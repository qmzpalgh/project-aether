class_name AsteroidField
extends Node3D
## Greybox asteroid bodies for a belt site, posed every step from 64-bit site coordinates.

const AsteroidModelScript := preload("res://src/core/careers/asteroid_model.gd")
const SiteSpaceScript := preload("res://src/entities/site_space.gd")
const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const LAYER_SITE_OBJECT := 1024
const COUNT := 24

var asteroids: Array[AsteroidModelScript] = []
var active: bool = false
var _nodes: Array[StaticBody3D] = []
var _rock: StandardMaterial3D = null
var _core: StandardMaterial3D = null


func _init() -> void:
	_rock = StandardMaterial3D.new()
	# Orange = Zero-G, darkened for depth perception.
	_rock.albedo_color = Color(0.55, 0.34, 0.16)
	_rock.roughness = 0.95
	_core = StandardMaterial3D.new()
	_core.albedo_color = Color(0.7, 0.4, 0.14)
	_core.roughness = 0.9
	visible = false


func set_field(p_asteroids: Array[AsteroidModelScript]) -> void:
	for node in _nodes:
		node.queue_free()
	_nodes.clear()
	asteroids = p_asteroids
	for a in asteroids:
		_nodes.append(_build(a))
	set_active(false)


func set_active(on: bool) -> void:
	active = on
	visible = on
	for node in _nodes:
		(node.get_node("Collider") as CollisionShape3D).disabled = not on


func get_rock_node(index: int) -> StaticBody3D:
	return _nodes[index]


func update_pose(space: SiteSpaceScript) -> void:
	if not active:
		return
	for a in asteroids:
		var node := _nodes[a.index]
		node.global_transform = Transform3D(
			space.basis_to_world(Basis(Vector3(0.3, 1.0, 0.2).normalized(), a.index * 1.7)),
			space.to_world(a.position_d)
		)
		node.get_node("CoreSeam").visible = a.prospected and a.has_core and not a.cracked
		node.get_node("Mesh").visible = not a.cracked


## Nearest rock hit by a ray in site coordinates, or null.
func raycast(origin: Vector3dScript, dir: Vector3dScript, range_m: float) -> AsteroidModelScript:
	var best: AsteroidModelScript = null
	var best_t := range_m
	for a in asteroids:
		if a.cracked:
			continue
		var rel := a.position_d.sub(origin)
		var along := rel.dot(dir)
		var miss_sq := rel.length_squared() - along * along
		var r_sq := a.radius_m * a.radius_m
		if miss_sq > r_sq:
			continue
		var t := along - sqrt(r_sq - miss_sq)
		if t >= 0.0 and t < best_t:
			best = a
			best_t = t
	return best


## Push-out normal and depth for a sphere, or null when clear.
func find_overlap(pos: Vector3dScript, radius_m: float) -> Dictionary:
	for a in asteroids:
		if a.cracked:
			continue
		var rel := pos.sub(a.position_d)
		var d := rel.length()
		if d < a.radius_m + radius_m and d > 1e-3:
			return {"normal": rel.mul_scalar(1.0 / d), "depth": a.radius_m + radius_m - d}
	return {}


func _build(a: AsteroidModelScript) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Asteroid_%02d" % a.index
	body.collision_layer = LAYER_SITE_OBJECT
	body.collision_mask = 0
	add_child(body)
	var sphere := SphereMesh.new()
	sphere.radius = a.radius_m
	sphere.height = a.radius_m * 2.0
	sphere.radial_segments = 14
	sphere.rings = 7
	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	mesh.mesh = sphere
	mesh.material_override = _core if a.has_core else _rock
	mesh.scale = Vector3(1.0, 0.85 + 0.1 * (a.index % 3), 0.95)
	body.add_child(mesh)
	var seam := MeshInstance3D.new()
	seam.name = "CoreSeam"
	var torus := TorusMesh.new()
	torus.inner_radius = a.radius_m * 0.97
	torus.outer_radius = a.radius_m * 1.03
	seam.mesh = torus
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.2, 0.9, 0.4)
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	seam.material_override = glow
	seam.visible = false
	body.add_child(seam)
	var col := CollisionShape3D.new()
	col.name = "Collider"
	var shape := SphereShape3D.new()
	shape.radius = a.radius_m
	col.shape = shape
	body.add_child(col)
	return body
