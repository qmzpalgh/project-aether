class_name ArcWelderTool
extends Node3D
## Handheld greybox Arc Welder mounted under the first-person camera.
##
## Resolves ShipModuleNode targets with a 2.5 m ray and applies repair / heat to ShipSystemsModel.

const ArcWelderModelScript := preload("res://src/core/systems/arc_welder_model.gd")
const ShipSystemsModelScript := preload("res://src/core/systems/ship_systems_model.gd")
const ShipModuleNodeScript := preload("res://src/entities/ship_module_node.gd")
const DebugMaterialsScript := preload("res://src/physics/debug_materials.gd")

const TOOL_LOCAL_POSITION := Vector3(0.28, -0.22, -0.45)
const NOZZLE_TIP_LOCAL := Vector3(0.0, 0.0, -0.3)
const LAYER_SHIP_MODULE := 128

var model: ArcWelderModelScript = null

var _weld_ray: RayCast3D = null
var _visual_root: Node3D = null
var _arc_flash: OmniLight3D = null
var _arc_particles: CPUParticles3D = null
var _test_target: ShipModuleNodeScript = null
var _current_target: ShipModuleNodeScript = null
var _welding_id: String = ""
var _flash_time_s: float = 0.0


func _init() -> void:
	model = ArcWelderModelScript.new()


## Builds the tool visuals under this node and the WeldRay directly under `camera`.
func setup(camera: Camera3D) -> void:
	position = TOOL_LOCAL_POSITION
	_build_visuals()

	_weld_ray = RayCast3D.new()
	_weld_ray.name = "WeldRay"
	_weld_ray.target_position = Vector3(0.0, 0.0, -ArcWelderModelScript.MAX_RANGE_M)
	_weld_ray.collision_mask = LAYER_SHIP_MODULE
	_weld_ray.enabled = true
	camera.add_child(_weld_ray)
	_update_visuals()


## Advances the welder one physics step and applies repair / arc heat to `ship_systems`.
func step_tool(
	delta: float,
	trigger_held: bool,
	recharge_rate: float,
	ship_systems: ShipSystemsModelScript
) -> void:
	if delta <= 0.0:
		return
	_flash_time_s += delta
	_current_target = _resolve_target() if model.equipped else null
	var target_id := _current_target.get_module_id() if _current_target != null else ""

	var repair := model.step(delta, trigger_held, _current_target != null, recharge_rate)
	model.last_target_id = target_id

	if ship_systems != null:
		var next_welding_id := target_id if model.firing else ""
		if _welding_id != next_welding_id and not _welding_id.is_empty():
			ship_systems.set_module_welding(_welding_id, false)
		_welding_id = next_welding_id
		if not _welding_id.is_empty():
			ship_systems.set_module_welding(_welding_id, true)
			ship_systems.repair_module(_welding_id, repair)
		ship_systems.external_heat_w += model.get_arc_heat_w()

	_update_visuals()


func toggle_equipped() -> bool:
	var equipped := model.toggle_equipped()
	_update_visuals()
	return equipped


## Stows the tool; the next step_tool() call releases any module being welded.
func holster() -> void:
	if model.equipped:
		toggle_equipped()


func is_equipped() -> bool:
	return model.equipped


func is_firing() -> bool:
	return model.firing


func get_battery_percent() -> float:
	return model.battery_percent


func get_target_module_id() -> String:
	return _current_target.get_module_id() if _current_target != null else ""


## Overrides the WeldRay target for deterministic verification (null restores the ray).
func set_test_target(node: ShipModuleNodeScript) -> void:
	_test_target = node


func get_status_text() -> String:
	var target_text := _current_target.get_status_text() if _current_target != null else ""
	return model.format_status(target_text)


func _resolve_target() -> ShipModuleNodeScript:
	if _test_target != null:
		return _test_target
	if _weld_ray == null or not _weld_ray.is_inside_tree():
		return null
	_weld_ray.force_raycast_update()
	if not _weld_ray.is_colliding():
		return null
	return _weld_ray.get_collider() as ShipModuleNodeScript


func _build_visuals() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "ToolVisual"
	add_child(_visual_root)

	var green := DebugMaterialsScript.green_interactive()
	var handle := MeshInstance3D.new()
	handle.name = "Handle"
	var box := BoxMesh.new()
	box.size = Vector3(0.08, 0.10, 0.30)
	handle.mesh = box
	handle.material_override = green
	_visual_root.add_child(handle)

	var nozzle := MeshInstance3D.new()
	nozzle.name = "Nozzle"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.014
	cyl.bottom_radius = 0.026
	cyl.height = 0.15
	cyl.radial_segments = 10
	nozzle.mesh = cyl
	nozzle.material_override = green
	nozzle.position = Vector3(0.0, 0.0, -0.225)
	nozzle.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	_visual_root.add_child(nozzle)

	_arc_flash = OmniLight3D.new()
	_arc_flash.name = "ArcFlash"
	_arc_flash.light_color = Color(0.65, 0.85, 1.0)
	_arc_flash.omni_range = 3.5
	_arc_flash.position = NOZZLE_TIP_LOCAL
	_arc_flash.visible = false
	add_child(_arc_flash)

	_arc_particles = CPUParticles3D.new()
	_arc_particles.name = "ArcParticles"
	_arc_particles.emitting = false
	_arc_particles.visible = false
	_arc_particles.amount = 24
	_arc_particles.lifetime = 0.3
	_arc_particles.spread = 80.0
	_arc_particles.direction = Vector3(0.0, 0.0, 1.0)
	_arc_particles.gravity = Vector3.ZERO
	_arc_particles.initial_velocity_min = 0.8
	_arc_particles.initial_velocity_max = 2.2
	var spark := BoxMesh.new()
	spark.size = Vector3(0.014, 0.014, 0.014)
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.albedo_color = Color(0.8, 0.92, 1.0)
	spark.material = spark_mat
	_arc_particles.mesh = spark
	_arc_particles.position = NOZZLE_TIP_LOCAL
	add_child(_arc_particles)


func _update_visuals() -> void:
	if _visual_root == null:
		return
	_visual_root.visible = model.equipped
	_arc_flash.visible = model.firing
	_arc_particles.visible = model.firing
	if _arc_particles.emitting != model.firing:
		_arc_particles.emitting = model.firing
	if not model.firing:
		return

	_arc_flash.light_energy = 1.2 + 1.4 * absf(sin(_flash_time_s * 61.0))
	var tip := NOZZLE_TIP_LOCAL
	if _test_target == null and _current_target != null and _weld_ray != null and _weld_ray.is_colliding():
		# Pull the arc 4 cm off the casing so the light is not buried in the surface.
		tip = to_local(_weld_ray.get_collision_point() + _weld_ray.get_collision_normal() * 0.04)
	_arc_flash.position = tip
	_arc_particles.position = tip
