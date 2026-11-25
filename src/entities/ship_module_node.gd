class_name ShipModuleNode
extends StaticBody3D
## Physical Engineering Bay module casing: state-colored greybox body, spark emitter,
## shock HazardZone, and status label. State is pushed in from ShipSystemsModel via apply_state().

signal hazard_shock(actor: Node, module_id: String)

const ShipModuleScript := preload("res://src/core/systems/ship_module.gd")
const DebugMaterialsScript := preload("res://src/physics/debug_materials.gd")

const LAYER_SHIP_MODULE := 128
const LAYER_MODULE_BODY := 146  # ShuttleStatic (2) | Interactive (16) | ShipModule (128)
const MASK_PLAYER := 4
const HAZARD_MARGIN_M := 0.9
const SHOCK_INTERVAL_S := 0.6
const SHOCK_SPEED_MPS := 2.5
const SPARK_LIGHT_ENERGY := 2.2

static var _fault_mat: StandardMaterial3D = null
static var _repair_mat: StandardMaterial3D = null
static var _spark_mat: StandardMaterial3D = null

var _module_id: String = ""
var _healthy_material: Material = null
var _mesh_instance: MeshInstance3D = null
var _spark_emitter: CPUParticles3D = null
var _spark_light: OmniLight3D = null
var _hazard_zone: Area3D = null
var _status_label: Label3D = null

var _sparking: bool = false
var _operational: bool = true
var _status_text: String = ""
var _shock_count: int = 0
var _shock_cooldown_s: float = 0.0
var _flicker_time_s: float = 0.0


## Builds the casing collider, mesh, spark emitter, hazard zone, and status label.
func setup(p_module_id: String, size: Vector3, material: Material) -> void:
	_module_id = p_module_id
	_healthy_material = material if material != null else DebugMaterialsScript.green_interactive()
	collision_layer = LAYER_MODULE_BODY
	collision_mask = 0

	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "Mesh"
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	_mesh_instance.mesh = box_mesh
	_mesh_instance.material_override = _healthy_material
	add_child(_mesh_instance)

	var col := CollisionShape3D.new()
	col.name = "Collider"
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	col.shape = box_shape
	add_child(col)

	_build_spark_emitter(size)
	_build_hazard_zone(size)

	_status_label = Label3D.new()
	_status_label.name = "StatusLabel"
	_status_label.position = Vector3(0.0, size.y * 0.5 + 0.1, 0.0)
	_status_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_status_label.pixel_size = 0.003
	_status_label.font_size = 26
	_status_label.outline_size = 6
	_status_label.text = p_module_id
	add_child(_status_label)


## Moves the status label to a module-local position with a clear line of sight.
func set_status_label_position(local_pos: Vector3) -> void:
	if _status_label != null:
		_status_label.position = local_pos


## Mirrors a headless ShipModule state into materials, sparks, hazard, and label.
func apply_state(module: ShipModuleScript) -> void:
	if module == null:
		return
	_sparking = module.is_sparking()
	_operational = not module.is_faulted()
	_status_text = module.format_status()

	var mat: Material = _healthy_material
	var label_color := Color(0.62, 1.0, 0.7)
	if _sparking:
		mat = _get_fault_material()
		label_color = Color(1.0, 0.42, 0.32)
	elif not _operational:
		mat = _get_repair_material()
		label_color = Color(1.0, 0.9, 0.35)

	if _mesh_instance != null and _mesh_instance.material_override != mat:
		_mesh_instance.material_override = mat
	if _spark_emitter != null and _spark_emitter.emitting != _sparking:
		_spark_emitter.emitting = _sparking
	if _spark_light != null:
		_spark_light.visible = _sparking
	if _status_label != null and _status_label.text != _status_text:
		_status_label.text = _status_text
		_status_label.modulate = label_color


func is_sparking() -> bool:
	return _sparking


func get_module_id() -> String:
	return _module_id


func get_status_text() -> String:
	return _status_text


func get_shock_count() -> int:
	return _shock_count


## Interaction-ray prompt pointing the player at the Arc Welder while faulted.
func get_prompt() -> String:
	if _operational:
		return ""
	return "%s | [G] Arc Welder, hold [R] to weld" % _status_text


## Casings are repaired with the Arc Welder; [F] has no effect.
func trigger(_actor: Node = null) -> void:
	pass


func _process(delta: float) -> void:
	if not _sparking or _spark_light == null:
		return
	_flicker_time_s += delta
	var flicker := absf(sin(_flicker_time_s * 37.0) * sin(_flicker_time_s * 23.0 + 1.3))
	_spark_light.light_energy = SPARK_LIGHT_ENERGY * (0.15 + 0.85 * flicker)


func _physics_process(delta: float) -> void:
	_shock_cooldown_s = maxf(_shock_cooldown_s - delta, 0.0)
	if not _sparking or _hazard_zone == null or _shock_cooldown_s > 0.0:
		return
	for body in _hazard_zone.get_overlapping_bodies():
		if body is CharacterBody3D:
			_shock_actor(body as CharacterBody3D)
			_shock_cooldown_s = SHOCK_INTERVAL_S


func _shock_actor(actor: CharacterBody3D) -> void:
	var up := global_basis.y.normalized()
	var away := actor.global_position - global_position
	away -= up * away.dot(up)
	if away.length_squared() < 1e-6:
		away = global_basis.z
	var impulse := away.normalized() * SHOCK_SPEED_MPS
	if actor.has_method("apply_hazard_impulse"):
		actor.call("apply_hazard_impulse", impulse)
	else:
		actor.velocity += impulse
	_shock_count += 1
	hazard_shock.emit(actor, _module_id)


func _build_spark_emitter(size: Vector3) -> void:
	_spark_emitter = CPUParticles3D.new()
	_spark_emitter.name = "SparkEmitter"
	_spark_emitter.emitting = false
	_spark_emitter.amount = 28
	_spark_emitter.lifetime = 0.55
	_spark_emitter.explosiveness = 0.35
	_spark_emitter.randomness = 0.6
	_spark_emitter.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_spark_emitter.emission_box_extents = size * 0.5
	_spark_emitter.direction = Vector3.UP
	_spark_emitter.spread = 180.0
	_spark_emitter.gravity = Vector3.ZERO
	_spark_emitter.initial_velocity_min = 1.2
	_spark_emitter.initial_velocity_max = 3.2
	var spark_mesh := BoxMesh.new()
	spark_mesh.size = Vector3(0.025, 0.025, 0.025)
	spark_mesh.material = _get_spark_material()
	_spark_emitter.mesh = spark_mesh
	add_child(_spark_emitter)

	_spark_light = OmniLight3D.new()
	_spark_light.name = "SparkLight"
	_spark_light.light_color = Color(1.0, 0.62, 0.25)
	_spark_light.omni_range = 4.5
	_spark_light.light_energy = SPARK_LIGHT_ENERGY
	_spark_light.visible = false
	_spark_emitter.add_child(_spark_light)


func _build_hazard_zone(size: Vector3) -> void:
	_hazard_zone = Area3D.new()
	_hazard_zone.name = "HazardZone"
	_hazard_zone.collision_layer = 0
	_hazard_zone.collision_mask = MASK_PLAYER
	_hazard_zone.monitoring = true
	_hazard_zone.monitorable = false
	var shape_node := CollisionShape3D.new()
	shape_node.name = "HazardShape"
	var box := BoxShape3D.new()
	box.size = size + Vector3.ONE * HAZARD_MARGIN_M * 2.0
	shape_node.shape = box
	_hazard_zone.add_child(shape_node)
	add_child(_hazard_zone)


static func _get_fault_material() -> StandardMaterial3D:
	if _fault_mat == null:
		_fault_mat = _make_emissive(Color(0.85, 0.12, 0.08))
	return _fault_mat


static func _get_repair_material() -> StandardMaterial3D:
	if _repair_mat == null:
		_repair_mat = _make_emissive(Color(0.95, 0.8, 0.1))
	return _repair_mat


static func _get_spark_material() -> StandardMaterial3D:
	if _spark_mat == null:
		_spark_mat = _make_emissive(Color(1.0, 0.82, 0.5))
		_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _spark_mat


static func _make_emissive(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.6
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.45
	return mat
