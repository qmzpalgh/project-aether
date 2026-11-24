class_name InteractableConsole
extends StaticBody3D
## Interactive green greybox console placed on collision layer 5 (Interactive, bit 16).

signal interacted(actor: Node)

const LAYER_INTERACTIVE := 16

@export var console_id: String = ""
@export var prompt_text: String = "[F] Interact"
@export var enabled: bool = true

var _mesh_instance: MeshInstance3D = null
var _collision_shape: CollisionShape3D = null


func _init() -> void:
	collision_layer = LAYER_INTERACTIVE
	collision_mask = 0


func _ready() -> void:
	collision_layer = LAYER_INTERACTIVE
	collision_mask = 0
	if _mesh_instance == null:
		_mesh_instance = get_node_or_null("ConsoleMesh") as MeshInstance3D
	if _collision_shape == null:
		_collision_shape = get_node_or_null("ConsoleCollider") as CollisionShape3D


## Configures the console ID, interaction prompt, visual material, and box collider dimensions.
func setup(
	p_console_id: String,
	p_prompt_text: String,
	p_material: Material = null,
	p_size: Vector3 = Vector3(0.36, 0.32, 0.24)
) -> void:
	console_id = p_console_id
	prompt_text = p_prompt_text
	collision_layer = LAYER_INTERACTIVE
	collision_mask = 0

	if _mesh_instance == null:
		_mesh_instance = MeshInstance3D.new()
		_mesh_instance.name = "ConsoleMesh"
		add_child(_mesh_instance)

	var box_mesh := BoxMesh.new()
	box_mesh.size = p_size
	_mesh_instance.mesh = box_mesh
	if p_material != null:
		_mesh_instance.material_override = p_material

	if _collision_shape == null:
		_collision_shape = CollisionShape3D.new()
		_collision_shape.name = "ConsoleCollider"
		add_child(_collision_shape)

	var box_shape := BoxShape3D.new()
	box_shape.size = p_size
	_collision_shape.shape = box_shape


## Fires the console interaction signal when enabled.
func trigger(actor: Node = null) -> void:
	if not enabled:
		return
	interacted.emit(actor)


## Returns the HUD prompt string when enabled, or empty text when disabled.
func get_prompt() -> String:
	return prompt_text if enabled else ""
