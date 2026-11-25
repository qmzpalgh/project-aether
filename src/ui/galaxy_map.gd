class_name GalaxyMap
extends CanvasLayer
## 3D Galaxy Map: an orbitable SubViewport of the star cluster with selection and route plotting.
## The simulation keeps running underneath; opening it never unloads or fades the world.

signal route_requested(index: int)

const GalaxyModelScript := preload("res://src/core/galaxy/galaxy_model.gd")
const GalacticBoxelScript := preload("res://src/core/galaxy/galactic_boxel.gd")
const StarRecordScript := preload("res://src/core/galaxy/star_record.gd")
const StellarForgeScript := preload("res://src/core/galaxy/stellar_forge.gd")

const PICK_RADIUS_PX := 22.0
const MIN_ZOOM_LY := 6.0
const MAX_ZOOM_LY := 90.0

var galaxy: GalaxyModelScript = null
var selected_index: int = -1
## Set by the owner so the details pane can show reachability.
var max_range_ly: float = 0.0

var _viewport: SubViewport = null
var _container: SubViewportContainer = null
var _camera: Camera3D = null
var _stars_root: Node3D = null
var _star_nodes: Array[MeshInstance3D] = []
var _route_mesh: MeshInstance3D = null
var _selection_ring: MeshInstance3D = null
var _info: Label = null
var _yaw: float = 0.6
var _pitch: float = 0.5
var _zoom_ly: float = 30.0
var _focus: Vector3 = Vector3.ZERO


func _init() -> void:
	# Below the Debug HUD (layer 10), which must stay readable.
	layer = 5
	visible = false


func setup(p_galaxy: GalaxyModelScript) -> void:
	galaxy = p_galaxy
	_build_ui()
	_build_stars()
	_refresh()


func is_open() -> bool:
	return visible


func toggle(p_max_range_ly: float) -> bool:
	max_range_ly = p_max_range_ly
	visible = not visible
	_viewport.render_target_update_mode = (
		SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
	)
	if visible:
		if selected_index < 0:
			selected_index = galaxy.current_index
		_focus = get_star_position(galaxy.current_index)
		_refresh()
	return visible


## Cluster-local map coordinates (1 unit = 1 ly, centred on the home star).
func get_star_position(index: int) -> Vector3:
	return galaxy.cluster[index].position.delta_ly(galaxy.cluster[0].position).to_vector3()


func get_star_count() -> int:
	return _star_nodes.size()


func get_info_text() -> String:
	return _info.text


func select(index: int) -> void:
	selected_index = posmod(index, galaxy.cluster.size())
	_focus = get_star_position(selected_index)
	_refresh()


func cycle_selection(direction: int) -> void:
	select(selected_index + direction)


## Requests a route to the selection.
func plot_selected() -> void:
	if selected_index >= 0:
		route_requested.emit(selected_index)
		_refresh()


func orbit(yaw_delta: float, pitch_delta: float, zoom_factor: float) -> void:
	_yaw += yaw_delta
	_pitch = clampf(_pitch + pitch_delta, -1.4, 1.4)
	_zoom_ly = clampf(_zoom_ly * zoom_factor, MIN_ZOOM_LY, MAX_ZOOM_LY)
	_update_camera()


func _process(_delta: float) -> void:
	if visible:
		_update_camera()


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventMouseButton:
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
		orbit(0.0, 0.0, 0.9)
	elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		orbit(0.0, 0.0, 1.1)
	elif mb.button_index == MOUSE_BUTTON_LEFT:
		var hit := pick(mb.position)
		if hit >= 0:
			select(hit)
	get_viewport().set_input_as_handled()


## Star nearest to a screen point, or -1.
func pick(screen_pos: Vector2) -> int:
	var best := -1
	var best_d := PICK_RADIUS_PX
	for i in range(_star_nodes.size()):
		var p := get_star_position(i)
		if _camera.is_position_behind(p):
			continue
		var d := _camera.unproject_position(p).distance_to(screen_pos - _container.position)
		if d < best_d:
			best = i
			best_d = d
	return best


func refresh() -> void:
	_refresh()


func _refresh() -> void:
	if galaxy == null or _info == null:
		return
	for i in range(_star_nodes.size()):
		var boost := 1.6 if i == galaxy.current_index else 1.0
		_star_nodes[i].scale = Vector3.ONE * boost
	_selection_ring.visible = selected_index >= 0
	if selected_index >= 0:
		_selection_ring.position = get_star_position(selected_index)
	_rebuild_route()
	_info.text = _describe()


func _describe() -> String:
	var here := galaxy.get_current()
	var lines := PackedStringArray([
		"GALAXY MAP — %d systems charted of ~400 billion" % galaxy.cluster.size(),
		"CURRENT: %s (%s)" % [here.display_name, here.get_class_label()],
	])
	if selected_index >= 0:
		var r := galaxy.cluster[selected_index]
		var boxel := GalacticBoxelScript.containing(r.position)
		lines.append("")
		lines.append("SELECTED: %s%s" % [r.display_name, "" if not galaxy.visited.has(r.index) else " (visited)"])
		lines.append("%s | %.0f K | %.2f Msun | %s" % [
			r.get_class_label(), r.temperature_k, r.mass_solar,
			"SCOOPABLE" if r.is_scoopable() else "NO FUEL",
		])
		lines.append("Distance %.2f ly | Bodies %d%s%s" % [
			galaxy.get_distance_ly(r.index), r.bodies.size(),
			" | STATION" if r.has_station else "", " | LANDABLE" if r.get_moon() != null else "",
		])
		lines.append("Boxel %d/%d-%d-%d | %d systems in this 10 ly cube\nid64 %d" % [
			boxel.level, boxel.coords.x, boxel.coords.y, boxel.coords.z,
			maxi(boxel.get_system_count(StellarForgeScript.DEFAULT_SEED), 1), r.id64,
		])
		lines.append("Jump range %.1f ly" % max_range_ly)
	if galaxy.route.size() >= 2:
		var names := PackedStringArray()
		for index in galaxy.route:
			names.append(galaxy.cluster[index].display_name)
		lines.append("")
		lines.append("ROUTE (%d jumps): %s" % [galaxy.route.size() - 1, " > ".join(names)])
	lines.append("")
	lines.append("[Arrows] Orbit  [W/S] Zoom  [N]/[[] Select  [Click] Pick  [Enter] Plot  [U] Close")
	return "\n".join(lines)


func _update_camera() -> void:
	var dir := Vector3(
		cos(_pitch) * sin(_yaw), sin(_pitch), cos(_pitch) * cos(_yaw)
	)
	_camera.transform = Transform3D(
		Basis.looking_at(-dir, Vector3.UP), _focus + dir * _zoom_ly
	)


func _rebuild_route() -> void:
	var mesh := _route_mesh.mesh as ImmediateMesh
	mesh.clear_surfaces()
	if galaxy.route.size() < 2:
		return
	mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, _route_mesh.material_override)
	for index in galaxy.route:
		mesh.surface_add_vertex(get_star_position(index))
	mesh.surface_end()


func _build_ui() -> void:
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = Color(0.01, 0.02, 0.05, 0.94)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)

	_container = SubViewportContainer.new()
	_container.name = "MapContainer"
	_container.stretch = true
	_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_container)
	_viewport = SubViewport.new()
	_viewport.name = "MapViewport"
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_container.add_child(_viewport)
	_stars_root = Node3D.new()
	_stars_root.name = "Stars"
	_viewport.add_child(_stars_root)
	_camera = Camera3D.new()
	_camera.name = "MapCamera"
	_camera.far = 400.0
	_stars_root.add_child(_camera)
	_camera.current = true

	_info = Label.new()
	_info.name = "MapInfo"
	_info.anchor_left = 1.0
	_info.anchor_right = 1.0
	_info.offset_left = -600.0
	_info.offset_right = -20.0
	_info.offset_top = 24.0
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.add_theme_font_size_override("font_size", 17)
	_info.add_theme_color_override("font_color", Color(0.75, 0.95, 1.0))
	add_child(_info)


func _build_stars() -> void:
	for r in galaxy.cluster:
		var sphere := SphereMesh.new()
		var size := clampf(0.14 + 0.08 * log(1.0 + r.radius_solar), 0.14, 0.4)
		sphere.radius = size
		sphere.height = size * 2.0
		sphere.radial_segments = 12
		sphere.rings = 6
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = r.get_color() if r.spectral_class != "BH" else Color(0.5, 0.2, 0.7)
		sphere.material = mat
		var node := MeshInstance3D.new()
		node.name = "Star_%02d" % r.index
		node.mesh = sphere
		node.position = get_star_position(r.index)
		_stars_root.add_child(node)
		_star_nodes.append(node)

		var label := Label3D.new()
		label.text = r.display_name
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.fixed_size = true
		label.pixel_size = 0.0012
		label.font_size = 18
		label.shaded = false
		label.position = node.position + Vector3(0.0, 0.5, 0.0)
		label.modulate = Color(0.7, 0.8, 0.9, 0.8)
		_stars_root.add_child(label)

	_route_mesh = MeshInstance3D.new()
	_route_mesh.name = "RouteLine"
	_route_mesh.mesh = ImmediateMesh.new()
	var line_mat := StandardMaterial3D.new()
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mat.albedo_color = Color(0.3, 1.0, 0.9)
	_route_mesh.material_override = line_mat
	_stars_root.add_child(_route_mesh)

	var torus := TorusMesh.new()
	torus.inner_radius = 0.65
	torus.outer_radius = 0.8
	torus.material = line_mat
	_selection_ring = MeshInstance3D.new()
	_selection_ring.name = "SelectionRing"
	_selection_ring.mesh = torus
	_stars_root.add_child(_selection_ring)
