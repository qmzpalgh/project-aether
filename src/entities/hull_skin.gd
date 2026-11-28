class_name HullSkin
extends Node3D
## Runtime dressing for an authored hull exterior: shadow settings, navigation lights with anti-collision
## strobes, nose floodlights, and combustion-chamber glow that follows main-engine thrust.

const GLOW_IDLE := 0.25
const GLOW_FULL := 9.0
const GLOW_EASE := 8.0
const STROBE_PERIOD_S := 1.4
const STROBE_ON_S := 0.07

## [name, position (ShuttleGrid / ShuttleHull space), colour, energy, range, strobe]
const LIGHTS := [
	["NavPort", Vector3(-5.45, 0.32, -1.4), Color(1.0, 0.08, 0.05), 0.9, 3.5, false],
	["NavStbd", Vector3(5.45, 0.32, -1.4), Color(0.1, 1.0, 0.3), 0.9, 3.5, false],
	["StrobePort", Vector3(-5.3, 0.6, 7.3), Color(1.0, 0.97, 0.92), 3.0, 6.0, true],
	["StrobeStbd", Vector3(5.3, 0.6, 7.3), Color(1.0, 0.97, 0.92), 3.0, 6.0, true],
	["StrobeMast", Vector3(0.0, 3.3, 6.3), Color(1.0, 0.97, 0.92), 3.0, 6.0, true],
	["TailLight", Vector3(0.0, 2.0, 10.25), Color(1.0, 0.95, 0.85), 0.6, 3.0, false],
]

var model: Node3D = null
var glow_meshes: Array[MeshInstance3D] = []
var strobes: Array[OmniLight3D] = []
var burn: float = 0.0
var _glow_mat: StandardMaterial3D = null
var _glow_level: float = GLOW_IDLE
var _clock: float = 0.0


func setup(p_model: Node3D) -> void:
	model = p_model
	model.name = "Model"
	add_child(model)
	for mesh_inst in model.find_children("*", "MeshInstance3D", true, false):
		_configure_mesh(mesh_inst as MeshInstance3D)
	for spec in LIGHTS:
		var light := OmniLight3D.new()
		light.name = spec[0]
		light.position = spec[1]
		light.light_color = spec[2]
		light.light_energy = spec[3]
		light.omni_range = spec[4]
		light.shadow_enabled = false
		add_child(light)
		if spec[5]:
			strobes.append(light)
	for side in [-1.0, 1.0]:
		var flood := SpotLight3D.new()
		flood.name = "NoseFlood%s" % ("Port" if side < 0.0 else "Stbd")
		flood.position = Vector3(side * 1.18, -1.4, -11.3)
		flood.rotation = Vector3(-0.12, 0.0, 0.0)  # Spot lights shine down -Z: forward and slightly low.
		flood.light_color = Color(1.0, 0.94, 0.84)
		flood.light_energy = 2.5
		flood.spot_range = 45.0
		flood.spot_angle = 22.0
		flood.shadow_enabled = false
		add_child(flood)
	_apply_glow(GLOW_IDLE)


func get_model_mesh(mesh_name: String) -> MeshInstance3D:
	return model.find_child(mesh_name, true, false) as MeshInstance3D if model != null else null


## 0..1 main-engine burn, set every frame by PolishEffects.
func set_burn(value: float) -> void:
	burn = clampf(value, 0.0, 1.0)


func get_glow_energy() -> float:
	return _glow_mat.emission_energy_multiplier if _glow_mat != null else 0.0


func _process(delta: float) -> void:
	_clock = fmod(_clock + delta, STROBE_PERIOD_S)
	var on := _clock < STROBE_ON_S
	for strobe in strobes:
		strobe.visible = on
	var target := lerpf(GLOW_IDLE, GLOW_FULL, burn)
	_glow_level = lerpf(_glow_level, target, 1.0 - exp(-GLOW_EASE * delta))
	_apply_glow(_glow_level)


func _configure_mesh(mesh_inst: MeshInstance3D) -> void:
	var mesh_name := String(mesh_inst.name)
	if mesh_name.begins_with("WrenCanopyGlass"):
		# Let the sun into the cockpit; the greybox panes inside already carry the interior look.
		mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif mesh_name.begins_with("WrenThrusterGlow"):
		mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if _glow_mat == null:
			var src := mesh_inst.get_active_material(0) as StandardMaterial3D
			_glow_mat = (src.duplicate() if src != null else StandardMaterial3D.new()) as StandardMaterial3D
			_glow_mat.emission_enabled = true
			_glow_mat.emission = Color(0.45, 0.68, 1.0)
			_glow_mat.albedo_color = Color(0.04, 0.04, 0.05)
			_glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mesh_inst.material_override = _glow_mat
		glow_meshes.append(mesh_inst)
	else:
		mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _apply_glow(level: float) -> void:
	if _glow_mat == null:
		return
	_glow_mat.emission_energy_multiplier = level
	# Hotter burns read whiter, idle reads as a dim blue pilot glow.
	_glow_mat.emission = Color(0.45, 0.68, 1.0).lerp(Color(0.86, 0.93, 1.0), clampf(level / GLOW_FULL, 0.0, 1.0))
