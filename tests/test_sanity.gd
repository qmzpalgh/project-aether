extends "res://tests/test_case.gd"

const Vector3dRef := preload("res://src/core/math/vector3d.gd")


func test_sanity_runner_assertions() -> void:
	assert_eq(1 + 1, 2, "Basic integer addition should match")
	assert_ne(2 + 2, 5, "Inequality assertion should pass")
	assert_true(true, "True assertion should pass")
	assert_false(false, "False assertion should pass")
	assert_almost_eq(0.1 + 0.2, 0.3, 1e-12, "GDScript float is 64-bit IEEE-754")
	assert_gt(10.0, 5.0)
	assert_lt(-3.0, 1.0)


func test_vector3d_64bit_astronomical_precision() -> void:
	# 1 Astronomical Unit in meters (~149.6 million km) where 32-bit Vector3 loses mm precision.
	var origin := Vector3dRef.new(1.496e11, 0.0, 0.0)
	var millimeter_offset := Vector3dRef.new(0.001, -0.002, 0.003)
	var target := origin.add(millimeter_offset)

	var local_pos := target.to_local_vector3(origin)
	assert_almost_eq(local_pos.x, 0.001, 1e-5, "Local X millimeter precision preserved")
	assert_almost_eq(local_pos.y, -0.002, 1e-5, "Local Y millimeter precision preserved")
	assert_almost_eq(local_pos.z, 0.003, 1e-5, "Local Z millimeter precision preserved")


func test_vector3d_basic_operations() -> void:
	var a := Vector3dRef.new(3.0, 4.0, 0.0)
	var b := Vector3dRef.new(1.0, 2.0, -5.0)

	var summed := a.add(b)
	assert_true(summed.is_equal_approx(Vector3dRef.new(4.0, 6.0, -5.0)))

	var diff := a.sub(b)
	assert_true(diff.is_equal_approx(Vector3dRef.new(2.0, 2.0, 5.0)))

	var scaled := a.mul_scalar(2.5)
	assert_true(scaled.is_equal_approx(Vector3dRef.new(7.5, 10.0, 0.0)))

	var divided := scaled.div_scalar(2.5)
	assert_true(divided.is_equal_approx(a))

	assert_almost_eq(a.length(), 5.0, 1e-12)
	assert_almost_eq(a.normalized().length(), 1.0, 1e-12)
	assert_almost_eq(a.dot(b), 11.0, 1e-12)

	var unit_x := Vector3dRef.new(1.0, 0.0, 0.0)
	var unit_y := Vector3dRef.new(0.0, 1.0, 0.0)
	var cross_xy := unit_x.cross(unit_y)
	assert_true(cross_xy.is_equal_approx(Vector3dRef.new(0.0, 0.0, 1.0)))

	assert_almost_eq(unit_x.distance_to(unit_y), sqrt(2.0), 1e-12)

	var mid := Vector3dRef.zero().lerp(Vector3dRef.one(), 0.25)
	assert_true(mid.is_equal_approx(Vector3dRef.new(0.25, 0.25, 0.25)))

	var from_v3 := Vector3dRef.from_vector3(Vector3(1.5, -2.5, 3.5))
	assert_true(from_v3.is_equal_approx(Vector3dRef.new(1.5, -2.5, 3.5), 1e-6))
