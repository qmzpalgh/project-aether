class_name SrvBuilder
extends RefCounted
## Greybox Surface Recon Vehicle: primitive chassis, glass cab, wheels, roof turret, dashboard, gunner monitor.

const DebugMaterialsScript := preload("res://src/physics/debug_materials.gd")
const InteractableConsoleScript := preload("res://src/physics/interactable_console.gd")
const SrvModelScript := preload("res://src/core/srv/srv_model.gd")

const LAYER_SRV_HULL := 512
const MONITOR_SIZE := Vector2(0.42, 0.25)


static func build(root: Node3D) -> Dictionary:
	var orange := DebugMaterialsScript.orange_zero_g()
	var green := DebugMaterialsScript.green_interactive()
	var glass := DebugMaterialsScript.canopy_glass()
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.1, 0.11, 0.13)
	var refs := {}

	var body := AnimatableBody3D.new()
	body.name = "SrvBody"
	body.sync_to_physics = false
	body.collision_layer = LAYER_SRV_HULL
	body.collision_mask = 0
	root.add_child(body)
	_collider(body, "ChassisCollider", Vector3(0.0, -0.05, 0.0), Vector3(2.2, 0.4, 3.4))
	_collider(body, "CabCollider", Vector3(0.0, 0.5, -0.1), Vector3(1.7, 0.7, 2.5))

	_box(root, "Chassis", Vector3(0.0, -0.05, 0.0), Vector3(2.2, 0.4, 3.4), orange)
	_box(root, "CabSillPort", Vector3(-0.8, 0.22, -0.4), Vector3(0.1, 0.16, 1.7), orange)
	_box(root, "CabSillStbd", Vector3(0.8, 0.22, -0.4), Vector3(0.1, 0.16, 1.7), orange)
	_box(root, "CabRear", Vector3(0.0, 0.48, 0.75), Vector3(1.7, 0.68, 0.7), orange)
	_box(root, "CabRoof", Vector3(0.0, 0.83, 0.0), Vector3(1.7, 0.06, 1.6), orange)
	for x in [-0.82, 0.82]:
		_box(root, "PillarFront", Vector3(x, 0.55, -1.22), Vector3(0.06, 0.6, 0.06), orange)
		_box(root, "PillarRear", Vector3(x, 0.55, -0.25), Vector3(0.06, 0.6, 0.06), orange)
		_box(root, "SideGlass", Vector3(x, 0.55, -0.5), Vector3(0.03, 0.5, 1.45), glass)
	_box(root, "Windshield", Vector3(0.0, 0.55, -1.23), Vector3(1.6, 0.56, 0.03), glass)
	_box(root, "Dash", Vector3(0.0, 0.2, -0.98), Vector3(1.6, 0.16, 0.3), dark)

	var wheels: Array[Node3D] = []
	for k in range(4):
		var wheel := Node3D.new()
		wheel.name = "Wheel%d" % k
		root.add_child(wheel)
		var mesh := MeshInstance3D.new()
		mesh.name = "Mesh"
		var cyl := CylinderMesh.new()
		cyl.top_radius = SrvModelScript.WHEEL_RADIUS_M
		cyl.bottom_radius = SrvModelScript.WHEEL_RADIUS_M
		cyl.height = 0.34
		cyl.radial_segments = 10
		mesh.mesh = cyl
		mesh.material_override = dark
		mesh.rotation.z = PI * 0.5
		wheel.add_child(mesh)
		wheels.append(wheel)
	refs["wheels"] = wheels

	var turret := Node3D.new()
	turret.name = "Turret"
	turret.position = Vector3(0.0, 0.92, 0.45)
	root.add_child(turret)
	_box(turret, "TurretHead", Vector3(0.0, 0.02, 0.0), Vector3(0.42, 0.14, 0.42), green)
	_box(turret, "Barrel", Vector3(0.0, 0.04, -0.55), Vector3(0.07, 0.07, 0.8), dark)
	var muzzle := Node3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0.0, 0.06, -1.0)
	turret.add_child(muzzle)
	refs["turret"] = turret
	refs["muzzle"] = muzzle

	var dash := Label3D.new()
	dash.name = "SrvDashLabel"
	dash.position = Vector3(-0.4, 0.43, -0.98)
	dash.rotation = Vector3(-0.2, 0.25, 0.0)
	dash.pixel_size = 0.00095
	dash.font_size = 24
	dash.outline_size = 4
	dash.modulate = Color(0.62, 1.0, 0.7)
	dash.shaded = false
	root.add_child(dash)
	refs["dash_label"] = dash

	var viewport := SubViewport.new()
	viewport.name = "GunnerViewport"
	viewport.size = Vector2i(400, 240)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(viewport)
	var gun_cam := Camera3D.new()
	gun_cam.name = "GunnerCamera"
	gun_cam.fov = 45.0
	viewport.add_child(gun_cam)
	refs["gunner_viewport"] = viewport
	refs["gunner_camera"] = gun_cam

	var monitor := MeshInstance3D.new()
	monitor.name = "GunnerMonitor"
	var quad := QuadMesh.new()
	quad.size = MONITOR_SIZE
	monitor.mesh = quad
	var screen := StandardMaterial3D.new()
	screen.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	screen.albedo_color = Color(0.03, 0.05, 0.06)
	monitor.material_override = screen
	monitor.position = Vector3(0.38, 0.38, -0.94)
	monitor.rotation = Vector3(-0.2, -0.25, 0.0)
	root.add_child(monitor)
	refs["monitor"] = monitor
	refs["monitor_material"] = screen

	var reticle := Node3D.new()
	reticle.name = "GunnerReticle"
	reticle.position = Vector3(0.0, 0.0, 0.004)
	monitor.add_child(reticle)
	var hud_mat := StandardMaterial3D.new()
	hud_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hud_mat.albedo_color = Color(1.0, 0.45, 0.25)
	for spec in [
		[Vector3(-0.03, 0.0, 0.0), Vector3(0.035, 0.003, 0.001)],
		[Vector3(0.03, 0.0, 0.0), Vector3(0.035, 0.003, 0.001)],
		[Vector3(0.0, 0.025, 0.0), Vector3(0.003, 0.025, 0.001)],
		[Vector3(0.0, -0.025, 0.0), Vector3(0.003, 0.025, 0.001)],
	]:
		_box(reticle, "Tick", spec[0], spec[1], hud_mat)
	reticle.visible = false
	refs["reticle"] = reticle

	var consoles: Array = []
	for side in [-1.0, 1.0]:
		var console := InteractableConsoleScript.new()
		console.name = "SrvBoardPort" if side < 0.0 else "SrvBoardStbd"
		console.position = Vector3(1.1 * side, 0.2, -0.3)
		console.setup("srv_board_outside", "[F] Board SRV", green, Vector3(0.2, 0.3, 0.6))
		root.add_child(console)
		consoles.append(console)
	refs["board_consoles"] = consoles

	var seat := Node3D.new()
	seat.name = "SrvSeatAnchor"
	seat.position = Vector3(0.0, -0.13, -0.2)
	root.add_child(seat)
	refs["seat_anchor"] = seat
	return refs


static func _box(
	parent: Node3D, box_name: String, pos: Vector3, size: Vector3, mat: Material
) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = box_name
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = mat
	mesh.position = pos
	parent.add_child(mesh)
	return mesh


static func _collider(body: Node3D, col_name: String, pos: Vector3, size: Vector3) -> void:
	var col := CollisionShape3D.new()
	col.name = col_name
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = pos
	body.add_child(col)
