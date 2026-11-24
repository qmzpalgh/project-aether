class_name Vector3d
extends RefCounted
## 64-bit floating-point 3D vector for astronomical and world-space coordinates.
##
## Standard Godot builds use 32-bit floats for Vector3 and Node3D transforms.
## GDScript `float` scalars are IEEE-754 64-bit doubles, allowing exact
## hierarchical astronomical positioning prior to converting to local Vector3.

var x: float
var y: float
var z: float


func _init(px: float = 0.0, py: float = 0.0, pz: float = 0.0) -> void:
	x = px
	y = py
	z = pz


## Returns a zero Vector3d (0, 0, 0).
static func zero() -> Vector3d:
	return new(0.0, 0.0, 0.0)


## Returns a unit-components Vector3d (1, 1, 1).
static func one() -> Vector3d:
	return new(1.0, 1.0, 1.0)


## Constructs a Vector3d from a 32-bit Godot Vector3.
static func from_vector3(v: Vector3) -> Vector3d:
	return new(float(v.x), float(v.y), float(v.z))


## Returns the component-wise sum of this vector and `other`.
func add(other: Vector3d) -> Vector3d:
	return new(x + other.x, y + other.y, z + other.z)


## Returns the component-wise difference (self - other).
func sub(other: Vector3d) -> Vector3d:
	return new(x - other.x, y - other.y, z - other.z)


## Returns this vector scaled by scalar `s`.
func mul_scalar(s: float) -> Vector3d:
	return new(x * s, y * s, z * s)


## Returns this vector divided by scalar `s`. Guards against zero division.
func div_scalar(s: float) -> Vector3d:
	if is_zero_approx(s):
		push_error("Vector3d.div_scalar: division by zero")
		return zero()
	return new(x / s, y / s, z / s)


## Returns the negated vector (-x, -y, -z).
func negated() -> Vector3d:
	return new(-x, -y, -z)


## Returns the dot product with `other` in 64-bit precision.
func dot(other: Vector3d) -> float:
	return x * other.x + y * other.y + z * other.z


## Returns the cross product (self x other) in 64-bit precision.
func cross(other: Vector3d) -> Vector3d:
	return new(
		y * other.z - z * other.y,
		z * other.x - x * other.z,
		x * other.y - y * other.x
	)


## Returns the squared Euclidean length in 64-bit precision.
func length_squared() -> float:
	return x * x + y * y + z * z


## Returns the Euclidean length in 64-bit precision.
func length() -> float:
	return sqrt(length_squared())


## Returns a unit-length Vector3d in the same direction, or zero if degenerate.
func normalized() -> Vector3d:
	var len_sq := length_squared()
	if len_sq == 0.0:
		return zero()
	var inv_len := 1.0 / sqrt(len_sq)
	return new(x * inv_len, y * inv_len, z * inv_len)


## Returns the squared distance to `other` in 64-bit precision.
func distance_squared_to(other: Vector3d) -> float:
	var dx := x - other.x
	var dy := y - other.y
	var dz := z - other.z
	return dx * dx + dy * dy + dz * dz


## Returns the distance to `other` in 64-bit precision.
func distance_to(other: Vector3d) -> float:
	return sqrt(distance_squared_to(other))


## Linearly interpolates between `self` and `other` by `weight`.
func lerp(other: Vector3d, weight: float) -> Vector3d:
	return new(
		x + (other.x - x) * weight,
		y + (other.y - y) * weight,
		z + (other.z - z) * weight
	)


## Returns an independent copy of this Vector3d.
func duplicate() -> Vector3d:
	return new(x, y, z)


## Returns true if all components are within `epsilon` of `other`.
func is_equal_approx(other: Vector3d, epsilon: float = 1e-9) -> bool:
	return (
		absf(x - other.x) <= epsilon
		and absf(y - other.y) <= epsilon
		and absf(z - other.z) <= epsilon
	)


## Converts directly to a 32-bit Godot Vector3. Only safe for local-scale magnitudes.
func to_vector3() -> Vector3:
	return Vector3(x, y, z)


## Subtracts `origin` in 64-bit precision before narrowing to a 32-bit local Vector3.
func to_local_vector3(origin: Vector3d) -> Vector3:
	return Vector3(x - origin.x, y - origin.y, z - origin.z)


func _to_string() -> String:
	return "Vector3d(%.6f, %.6f, %.6f)" % [x, y, z]
