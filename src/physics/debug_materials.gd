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
