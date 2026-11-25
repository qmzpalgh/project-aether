class_name DebugMaterials
extends RefCounted
## Color-coded StandardMaterial3D palette for Stage 1–6 greybox scenes.
##
## Convention:
##   Blue   = Centrifugal / gravity-active surfaces
##   Orange = Zero-G walkways, EVA plates, and shuttle interior/hull
##   Green  = Interactive consoles and hatches
##   Glass  = Translucent cockpit canopy panes

static var _blue_mat: StandardMaterial3D = null
static var _orange_mat: StandardMaterial3D = null
static var _green_mat: StandardMaterial3D = null
static var _canopy_mat: StandardMaterial3D = null
static var _pbr: bool = false
static var _panel_albedo: NoiseTexture2D = null
static var _panel_normal: NoiseTexture2D = null


## Returns shared Blue debug material for centrifugal gravity-active surfaces.
static func blue_gravity() -> StandardMaterial3D:
	if _blue_mat == null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.18, 0.46, 0.88)
		mat.roughness = 0.78
		_blue_mat = mat
	return _blue_mat


## Returns shared Orange debug material for zero-G decks, plates, and shuttle hulls.
static func orange_zero_g() -> StandardMaterial3D:
	if _orange_mat == null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.92, 0.48, 0.12)
		mat.roughness = 0.76
		_orange_mat = mat
	return _orange_mat


## Returns shared Green debug material for interactive consoles and hatches.
static func green_interactive() -> StandardMaterial3D:
	if _green_mat == null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.18, 0.84, 0.34)
		mat.roughness = 0.55
		mat.emission_enabled = true
		mat.emission = Color(0.08, 0.42, 0.16)
		mat.emission_energy_multiplier = 0.35
		_green_mat = mat
	return _green_mat


## Returns shared translucent canopy glass material for cockpit panes.
static func canopy_glass() -> StandardMaterial3D:
	if _canopy_mat == null:
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.55, 0.82, 0.96, 0.25)
		mat.roughness = 0.12
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_canopy_mat = mat
	return _canopy_mat


static func is_pbr_style() -> bool:
	return _pbr


## Stage 7: restyles the shared palette in place, so all existing geometry becomes PBR (or greybox again).
static func set_pbr_style(on: bool) -> void:
	if on == _pbr:
		return
	_pbr = on
	if not on:
		_panel_albedo = null
		_panel_normal = null
	_style(blue_gravity(), on, Color(0.18, 0.46, 0.88), Color(0.5, 0.55, 0.62), 0.78, 0.5, 0.35)
	_style(orange_zero_g(), on, Color(0.92, 0.48, 0.12), Color(0.66, 0.62, 0.56), 0.76, 0.45, 0.25)
	_style(green_interactive(), on, Color(0.18, 0.84, 0.34), Color(0.12, 0.3, 0.2), 0.55, 0.35, 0.4)
	var green := green_interactive()
	green.emission = Color(0.1, 0.75, 0.35) if on else Color(0.08, 0.42, 0.16)
	green.emission_energy_multiplier = 0.22 if on else 0.35
	var glass := canopy_glass()
	glass.albedo_color = Color(0.1, 0.14, 0.16, 0.04) if on else Color(0.55, 0.82, 0.96, 0.25)
	glass.roughness = 0.03 if on else 0.12


static func _style(
	mat: StandardMaterial3D, on: bool, grey: Color, pbr: Color, grey_rough: float, pbr_rough: float, metal: float
) -> void:
	mat.albedo_color = pbr if on else grey
	mat.roughness = pbr_rough if on else grey_rough
	mat.metallic = metal if on else 0.0
	mat.uv1_triplanar = on
	mat.uv1_world_triplanar = false
	mat.uv1_scale = Vector3.ONE * (0.5 if on else 1.0)
	mat.normal_enabled = on
	mat.albedo_texture = _get_panel_albedo() if on else null
	mat.normal_texture = _get_panel_normal() if on else null
	mat.normal_scale = 0.35 if on else 1.0


static func _make_noise() -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = 70
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	n.cellular_distance_function = FastNoiseLite.DISTANCE_MANHATTAN
	n.cellular_jitter = 0.35
	n.frequency = 0.012
	return n


static func _get_panel_albedo() -> NoiseTexture2D:
	if _panel_albedo == null:
		_panel_albedo = NoiseTexture2D.new()
		_panel_albedo.seamless = true
		_panel_albedo.noise = _make_noise()
		var ramp := Gradient.new()
		ramp.set_color(0, Color(0.88, 0.88, 0.88))
		ramp.set_color(1, Color(1.0, 1.0, 1.0))
		_panel_albedo.color_ramp = ramp
	return _panel_albedo


static func _get_panel_normal() -> NoiseTexture2D:
	if _panel_normal == null:
		_panel_normal = NoiseTexture2D.new()
		_panel_normal.seamless = true
		_panel_normal.as_normal_map = true
		_panel_normal.bump_strength = 1.0
		_panel_normal.noise = _make_noise()
	return _panel_normal
