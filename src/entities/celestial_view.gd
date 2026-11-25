class_name CelestialView
extends Node3D
## Draws the 64-bit star system as scaled projections around the active camera.
##
## Each body is scaled by r/d about the camera, which preserves its angular size and mutual occlusion
## while keeping every Node3D coordinate small. Bodies carry no colliders.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")

const FARTHEST_SHELL_M := 200000.0
const SHELL_RATIO := 0.75
## Innermost shell shared by the fourth-nearest and farther bodies.
const FAR_GROUP_M := 155000.0
const MIN_ANGULAR_RADIUS := 0.0012
const SITE_PROXY_MIN_M := 50000.0
const STAR_FIELD_RADIUS_M := 250000.0
const STAR_FIELD_COUNT := 600
## far / near stays near 4e6: beyond that the float32 far frustum plane degenerates.
const CAMERA_FAR_M := 400000.0
const CAMERA_NEAR_M := 0.1
const BODY_COLORS := {
	StarSystemModelScript.STAR: Color(1.0, 0.93, 0.7),
	StarSystemModelScript.GAS_GIANT: Color(0.82, 0.66, 0.46),
	StarSystemModelScript.MOON: Color(0.18, 0.46, 0.88),  # Debug blue: gravity-active.
	StarSystemModelScript.STATION: Color(0.18, 0.46, 0.88),
}

var system: StarSystemModelScript = null
var _proxies: Dictionary = {}
var _markers: Dictionary = {}
var _star_field: MultiMeshInstance3D = null


func setup(p_system: StarSystemModelScript) -> void:
	system = p_system
	if _star_field == null:
		_build_star_field()
	for id in system.body_order:
		_build_proxy(id)


## Redraws another star system in place (hyperspace arrival).
func rebuild(p_system: StarSystemModelScript) -> void:
	for id in _proxies:
		_proxies[id].queue_free()
		_markers[id].queue_free()
	_proxies.clear()
	_markers.clear()
	setup(p_system)


## Draw distance by nearness rank. The nearest bodies keep wide shells (they can be large on screen and
## terrain draws inside them); everything farther shares the remaining depth.
static func get_shell_m(rank: int, count: int) -> float:
	if count <= 4:
		return FARTHEST_SHELL_M * pow(SHELL_RATIO, count - 1 - rank)
	if rank < 3:
		return FARTHEST_SHELL_M * pow(SHELL_RATIO, 3 - rank)
	return lerpf(FAR_GROUP_M, FARTHEST_SHELL_M, float(rank - 2) / float(count - 3))


func get_proxy(body_id: String) -> Node3D:
	return _proxies.get(body_id, null) as Node3D


func get_marker(body_id: String) -> Label3D:
	return _markers.get(body_id, null) as Label3D


## Re-projects everything. `sky_basis` rotates SystemFrame axes into World3D axes.
func update_view(
	camera_world: Vector3,
	camera_system: Vector3dScript,
	sky_basis: Basis,
	show_station_proxy: bool,
	show_markers: bool,
	nav_target_id: String,
	nav_eta_text: String
) -> void:
	_star_field.global_transform = Transform3D(sky_basis, camera_world)

	var order: Array = []
	for id in system.body_order:
		order.append([system.get_distance_to(id, camera_system), id])
	order.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])

	for k in range(order.size()):
		var entry: Array = order[k]
		var shell := get_shell_m(order.size() - 1 - k, order.size())
		var distance: float = maxf(entry[0], 1.0)
		var id: String = entry[1]
		var body := system.get_body(id)
		var rel := system.get_position(id).sub(camera_system)
		var world_dir := sky_basis * rel.normalized().to_vector3()
		var world_pos := camera_world + world_dir * shell

		var visual_radius := body.radius_m if body.radius_m > 0.0 else 500.0
		var drawn := maxf(shell * visual_radius / distance, shell * MIN_ANGULAR_RADIUS)
		var proxy: Node3D = _proxies[id]
		proxy.global_transform = Transform3D(sky_basis.scaled_local(Vector3.ONE * drawn), world_pos)
		proxy.visible = id != StarSystemModelScript.STATION or show_station_proxy
		if body.kind == "site":
			# Real site objects take over once the ship arrives.
			proxy.visible = distance > SITE_PROXY_MIN_M

		var marker: Label3D = _markers[id]
		marker.visible = show_markers
		if show_markers:
			marker.global_position = world_pos
			var tag := ">> %s <<" if id == nav_target_id else "%s"
			marker.text = "+\n%s\n%s" % [
				tag % body.display_name,
				StarSystemModelScript.format_distance(system.get_altitude(id, camera_system)),
			]
			if id == nav_target_id:
				marker.text += "\nETA %s" % nav_eta_text
			marker.modulate = Color(1.0, 0.72, 0.2) if id == nav_target_id else Color(0.6, 0.85, 1.0, 0.7)


func _build_proxy(id: String) -> void:
	var body := system.get_body(id)
	var proxy := Node3D.new()
	proxy.name = "Body_%s" % id
	add_child(proxy)
	_proxies[id] = proxy

	var mat := StandardMaterial3D.new()
	mat.albedo_color = body.color if body.color.a > 0.0 else BODY_COLORS.get(id, Color(0.6, 0.6, 0.65))
	mat.roughness = 0.95
	if id == StarSystemModelScript.STAR or id == StarSystemModelScript.STATION:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	if id == StarSystemModelScript.STATION or body.kind == "site":
		proxy.add_child(_make_ring_mesh(0.9, 1.1, 0.2, mat, true))
	else:
		var sphere := SphereMesh.new()
		sphere.radius = 1.0
		sphere.height = 2.0
		sphere.radial_segments = 256
		sphere.rings = 128
		var mesh := MeshInstance3D.new()
		mesh.name = "Sphere"
		mesh.mesh = sphere
		mesh.material_override = mat
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		proxy.add_child(mesh)

	if body.ring_outer_radii > 0.0:
		var ring_mat := StandardMaterial3D.new()
		ring_mat.albedo_color = Color(0.9, 0.82, 0.66)
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		var ring := _make_ring_mesh(body.ring_inner_radii, body.ring_outer_radii, 0.004, ring_mat, false)
		ring.name = "Ring"
		ring.rotation.x = deg_to_rad(24.0)
		proxy.add_child(ring)

	var marker := Label3D.new()
	marker.name = "Marker_%s" % id
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.fixed_size = true
	marker.no_depth_test = true
	marker.shaded = false
	marker.font_size = 20
	marker.pixel_size = 0.001
	marker.outline_size = 4
	marker.visible = false
	add_child(marker)
	_markers[id] = marker


func _make_ring_mesh(
	inner: float,
	outer: float,
	thickness: float,
	mat: Material,
	about_z: bool
) -> MeshInstance3D:
	var torus := TorusMesh.new()
	torus.inner_radius = inner
	torus.outer_radius = outer
	torus.rings = 128
	torus.ring_segments = 8
	var mesh := MeshInstance3D.new()
	mesh.mesh = torus
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.scale.y = thickness / (outer - inner)
	if about_z:
		mesh.rotation.x = PI * 0.5
	return mesh


func _build_star_field() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4004
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.9, 0.95, 1.0)
	var box := BoxMesh.new()
	box.size = Vector3.ONE * STAR_FIELD_RADIUS_M * 0.00145
	box.material = mat
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = box
	multi.instance_count = STAR_FIELD_COUNT
	for i in range(STAR_FIELD_COUNT):
		var dir := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		var star_scale := rng.randf_range(0.5, 1.5)
		multi.set_instance_transform(
			i,
			Transform3D(Basis.from_scale(Vector3.ONE * star_scale), dir * STAR_FIELD_RADIUS_M)
		)
	_star_field = MultiMeshInstance3D.new()
	_star_field.name = "StarField"
	_star_field.multimesh = multi
	_star_field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_star_field)
