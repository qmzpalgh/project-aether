class_name PolishEffects
extends Node
## Stage 7 presentation: environment, thruster plumes, eased airlock hatch, and weapon flash.

const ShuttleFleetControllerScript := preload("res://src/entities/shuttle_fleet_controller.gd")
const HullSkinBuilderScript := preload("res://src/physics/hull_skin_builder.gd")
const HullSkinScript := preload("res://src/entities/hull_skin.gd")

const HATCH_EASE := 6.0
const FLASH_DECAY := 10.0

var ship: ShuttleFleetControllerScript = null
var _plumes: Array[MeshInstance3D] = []
var _plume_mat: StandardMaterial3D = null
var _hatch: Node3D = null
var _hatch_last: Vector3 = Vector3.ZERO
var _hatch_offset: Vector3 = Vector3.ZERO
var _flash: OmniLight3D = null
var hull_skin: HullSkinScript = null


func setup(p_ship: ShuttleFleetControllerScript, environment: WorldEnvironment, sun: DirectionalLight3D) -> void:
	ship = p_ship
	_apply_environment(environment, sun)
	_plume_mat = StandardMaterial3D.new()
	_plume_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_plume_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_plume_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_plume_mat.albedo_color = Color(0.45, 0.7, 1.0, 0.55)
	_plume_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_hatch = ship.shuttle_grid.get_node("ShuttleHull/Room_Airlock/AftAirlockHatch") as Node3D
	_hatch_last = _hatch.position
	_flash = OmniLight3D.new()
	_flash.name = "WeaponFlash"
	_flash.position = Vector3(0.0, -1.4, -10.6)
	_flash.omni_range = 14.0
	_flash.light_color = Color(0.5, 0.9, 1.0)
	_flash.light_energy = 0.0
	ship.shuttle_grid.add_child(_flash)
	ship.weapon_fired.connect(func() -> void: _flash.light_energy = 4.0)
	ship.hull_changed.connect(func(id: String) -> void:
		apply_hull_skin(id)
		rebuild_plumes()
	)
	apply_hull_skin(String(ship.roster.active_id))
	rebuild_plumes()


## Authored PBR exterior for hulls that have one (Wren); the others keep the restyled greybox.
func apply_hull_skin(hull_id: String) -> void:
	hull_skin = HullSkinBuilderScript.apply(ship.shuttle_grid, hull_id)


func get_plume_count() -> int:
	return _plumes.size()


## One plume per visible engine bell.
func rebuild_plumes() -> void:
	for p in _plumes:
		if is_instance_valid(p):
			p.queue_free()
	_plumes.clear()
	var hull := ship.shuttle_grid.get_node("ShuttleHull") as Node3D
	var root := hull.get_node_or_null("HullExtension")
	if root == null:
		root = hull.get_node("ExteriorVisualPods")
	for bell in root.find_children("MainThrusterBell*", "MeshInstance3D", true, false):
		var cone := CylinderMesh.new()
		cone.top_radius = 0.05
		cone.bottom_radius = 0.5
		cone.height = 4.0
		cone.radial_segments = 16
		cone.material = _plume_mat
		var plume := MeshInstance3D.new()
		plume.name = "Plume"
		plume.mesh = cone
		plume.position = Vector3(0.0, 2.6, 0.0)
		plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bell.add_child(plume)
		_plumes.append(plume)


func _process(delta: float) -> void:
	if ship == null:
		return
	var burn := 0.0
	if ship.is_supercruising():
		burn = 1.0
	elif ship.docking_controller.is_free_flying():
		burn = ship.flight_model.get_thrust_utilization()
	for p in _plumes:
		p.visible = burn > 0.02
		p.scale = Vector3(1.0, 0.25 + burn, 1.0)
	if hull_skin != null:
		hull_skin.set_burn(burn)
	_flash.light_energy *= exp(-FLASH_DECAY * delta)
	_ease_hatch(delta)


## The collider moves instantly; the visible leaf slides after it.
func _ease_hatch(delta: float) -> void:
	if _hatch.position != _hatch_last:
		_hatch_offset += _hatch_last - _hatch.position
		_hatch_last = _hatch.position
	_hatch_offset *= exp(-HATCH_EASE * delta)
	(_hatch.get_node("HatchMesh") as Node3D).position = _hatch_offset


func _apply_environment(environment: WorldEnvironment, sun: DirectionalLight3D) -> void:
	var env := environment.environment.duplicate() as Environment
	environment.environment = env
	env.background_color = Color(0.003, 0.004, 0.008)
	env.ambient_light_color = Color(0.4, 0.44, 0.52)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.ssao_enabled = true
	if sun != null:
		sun.light_energy = 1.8
		sun.shadow_enabled = true
		sun.directional_shadow_max_distance = 300.0
