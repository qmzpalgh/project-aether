extends "res://tests/test_case.gd"

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const RotatingFrameScript := preload("res://src/core/physics/rotating_frame.gd")
const PhysicsGridFrameScript := preload("res://src/core/physics/physics_grid_frame.gd")
const GridHandoffScript := preload("res://src/core/physics/grid_handoff.gd")


func _build_stage1_grid_hierarchy() -> Dictionary:
	var system_frame := PhysicsGridFrameScript.new(PhysicsGridFrameScript.GRID_SYSTEM_FRAME, null)
	system_frame.priority = 0

	var station := PhysicsGridFrameScript.new(PhysicsGridFrameScript.GRID_STATION, system_frame)
	station.rotating_frame = RotatingFrameScript.from_target_gravity(9.81, 500.0)
	station.priority = 10

	var shuttle := PhysicsGridFrameScript.new(PhysicsGridFrameScript.GRID_SHUTTLE, station)
	shuttle.local_transform_in_parent = Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, 24.0))
	shuttle.rotating_frame = RotatingFrameScript.new(Vector3(0.0, 0.0, 1.0), 0.0)
	shuttle.is_locked_to_parent = true
	shuttle.bounds_center = Vector3(0.0, 0.0, 0.2)
	shuttle.bounds_extents = Vector3(3.7, 1.7, 10.5)
	shuttle.priority = 20

	return {
		"system": system_frame,
		"station": station,
		"shuttle": shuttle,
	}


func test_station_shuttle_handoff_position_basis_velocity() -> void:
	var grids := _build_stage1_grid_hierarchy()
	var system_frame: PhysicsGridFrameScript = grids["system"]
	var station: PhysicsGridFrameScript = grids["station"]
	var shuttle: PhysicsGridFrameScript = grids["shuttle"]

	assert_eq(GridHandoffScript.find_common_ancestor(station, shuttle), station)
	assert_eq(shuttle.get_depth(), 2)

	var station_pos := Vector3(0.5, -0.25, 22.0)
	var station_vel := Vector3(1.2, -0.5, 3.4)
	var station_basis := Basis.IDENTITY

	var into_shuttle := GridHandoffScript.transform_state(
		station,
		shuttle,
		station_pos,
		station_vel,
		station_basis
	)
	assert_eq(into_shuttle.grid_id, PhysicsGridFrameScript.GRID_SHUTTLE)
	assert_almost_eq(into_shuttle.position.distance_to(Vector3(-0.5, -0.25, 2.0)), 0.0, 1e-5)
	assert_almost_eq(into_shuttle.velocity.distance_to(Vector3(-1.2, -0.5, -3.4)), 0.0, 1e-5)
	assert_true(into_shuttle.basis.is_equal_approx(Basis(Vector3.UP, PI)))

	var back_to_station := GridHandoffScript.transform_state(
		shuttle,
		station,
		into_shuttle.position,
		into_shuttle.velocity,
		into_shuttle.basis
	)
	assert_eq(back_to_station.grid_id, PhysicsGridFrameScript.GRID_STATION)
	assert_almost_eq(back_to_station.position.distance_to(station_pos), 0.0, 1e-5)
	assert_almost_eq(back_to_station.velocity.distance_to(station_vel), 0.0, 1e-5)
	assert_true(back_to_station.basis.is_equal_approx(station_basis))

	# Verify rotating-to-inertial velocity handoff: v_world = v_local + omega x r
	var ring_pos := Vector3(0.0, -500.0, 0.0)
	var to_sys := GridHandoffScript.transform_state(
		station,
		system_frame,
		ring_pos,
		Vector3.ZERO,
		Basis.IDENTITY
	)
	var expected_tangential := station.rotating_frame.compute_tangential_velocity(ring_pos)
	assert_almost_eq(to_sys.velocity.distance_to(expected_tangential), 0.0, 1e-4)

	var back_to_ring := GridHandoffScript.transform_state(
		system_frame,
		station,
		to_sys.position,
		to_sys.velocity,
		to_sys.basis
	)
	assert_almost_eq(back_to_ring.velocity.length(), 0.0, 1e-4)


func test_resolve_active_grid_priority_and_hysteresis() -> void:
	var grids := _build_stage1_grid_hierarchy()
	var system_frame: PhysicsGridFrameScript = grids["system"]
	var station: PhysicsGridFrameScript = grids["station"]
	var shuttle: PhysicsGridFrameScript = grids["shuttle"]
	var candidates := [system_frame, station, shuttle]

	# Outside shuttle at aft walkway -> stays in StationGrid
	var active_walkway := GridHandoffScript.resolve_active_grid(
		station,
		Vector3(0.0, 0.0, 12.0),
		candidates,
		0.35
	)
	assert_eq(active_walkway, station, "Walkway outside shuttle stays in StationGrid")

	# Step inside shuttle airlock (station z=16 -> shuttle z=8, within 0.2 +/- 10.5)
	var active_entered := GridHandoffScript.resolve_active_grid(
		station,
		Vector3(0.0, 0.0, 16.0),
		candidates,
		0.35
	)
	assert_eq(active_entered, shuttle, "Entering shuttle bounds transitions to ShuttleGrid")

	# Exit shuttle boundary by 0.20 m (shuttle z=10.9 vs max 10.7) -> held by 0.35 m hysteresis
	var active_hysteresis := GridHandoffScript.resolve_active_grid(
		shuttle,
		Vector3(0.0, 0.0, 10.9),
		candidates,
		0.35
	)
	assert_eq(active_hysteresis, shuttle, "Within 0.35m hysteresis stays in ShuttleGrid")

	# Exit beyond 0.35 m hysteresis (shuttle z=11.15 vs max 10.7) -> drops to StationGrid
	var active_exited := GridHandoffScript.resolve_active_grid(
		shuttle,
		Vector3(0.0, 0.0, 11.15),
		candidates,
		0.35
	)
	assert_eq(active_exited, station, "Beyond 0.35m hysteresis falls back to StationGrid")


func test_1au_nested_shuttle_local_precision() -> void:
	var grids := _build_stage1_grid_hierarchy()
	var station: PhysicsGridFrameScript = grids["station"]
	var shuttle: PhysicsGridFrameScript = grids["shuttle"]

	var one_au_origin := Vector3dScript.new(1.496e11, -2.5e9, 7.5e8)
	station.set_parent_offset_d(one_au_origin)

	var shuttle_local := Vector3(1.234, -1.5, 2.0)
	var sys_pos_d := shuttle.local_to_system_position_d(shuttle_local)
	var recovered_in_station := sys_pos_d.to_local_vector3(one_au_origin)

	# Shuttle has PI yaw at station (0, 0, 24), so (1.234, -1.5, 2.0) -> (-1.234, -1.5, 22.0)
	var expected_station := Vector3(-1.234, -1.5, 22.0)
	assert_almost_eq(
		recovered_in_station.distance_to(expected_station),
		0.0,
		1e-4,
		"1 AU nested local transform keeps <= 0.1 mm precision"
	)
