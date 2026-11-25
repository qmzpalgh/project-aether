class_name HyperspaceView
extends Node3D
## Greybox hyperspace tunnel (streak field around the camera) and the jump-target sky marker.

const STREAK_COUNT := 320
const TUNNEL_RADIUS_M := 60.0
const TUNNEL_LENGTH_M := 600.0
const STREAK_SPEED_MPS := 900.0
const MARKER_DISTANCE_M := 150000.0

var _streaks: MultiMeshInstance3D = null
var _offsets: PackedVector3Array = PackedVector3Array()
var _marker: Label3D = null
var _travel_m: float = 0.0


func _init() -> void:
	_build_streaks()
	_marker = Label3D.new()
	_marker.name = "JumpTargetMarker"
	_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_marker.fixed_size = true
	_marker.no_depth_test = true
	_marker.shaded = false
	_marker.font_size = 24
	_marker.pixel_size = 0.001
	_marker.outline_size = 4
	_marker.modulate = Color(0.4, 1.0, 0.95)
	_marker.visible = false
	add_child(_marker)


func is_tunnel_visible() -> bool:
	return _streaks.visible


func get_marker() -> Label3D:
	return _marker


## `forward` is the ship's nose in World3D.
func update_tunnel(active: bool, fraction: float, forward: Vector3, camera_world: Vector3, delta: float) -> void:
	_streaks.visible = active
	if not active:
		return
	_travel_m += STREAK_SPEED_MPS * delta
	var up := Vector3.UP if absf(forward.y) < 0.95 else Vector3.RIGHT
	global_transform = Transform3D(Basis.looking_at(forward, up), camera_world)
	# Streaks lengthen into the jump and shorten again before arrival.
	var stretch := 0.3 + 1.7 * sin(PI * clampf(fraction, 0.0, 1.0))
	var multi := _streaks.multimesh
	for i in range(STREAK_COUNT):
		var o := _offsets[i]
		o.z = fposmod(o.z + _travel_m, TUNNEL_LENGTH_M) - TUNNEL_LENGTH_M * 0.75
		multi.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(1.0, 1.0, stretch)), o))


func update_marker(visible_now: bool, world_dir: Vector3, camera_world: Vector3, text: String) -> void:
	_marker.visible = visible_now
	if visible_now:
		_marker.global_position = camera_world + world_dir * MARKER_DISTANCE_M
		_marker.text = text


func _build_streaks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5501
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.55, 0.8, 1.0)
	var box := BoxMesh.new()
	box.size = Vector3(0.12, 0.12, 24.0)
	box.material = mat
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = box
	multi.instance_count = STREAK_COUNT
	for i in range(STREAK_COUNT):
		var a := rng.randf() * TAU
		# Clear of the hull and its wings.
		var r := rng.randf_range(18.0, TUNNEL_RADIUS_M)
		_offsets.append(Vector3(cos(a) * r, sin(a) * r, rng.randf() * TUNNEL_LENGTH_M))
		multi.set_instance_transform(i, Transform3D(Basis.IDENTITY, _offsets[i]))
	_streaks = MultiMeshInstance3D.new()
	_streaks.name = "TunnelStreaks"
	_streaks.multimesh = multi
	_streaks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_streaks.visible = false
	add_child(_streaks)
