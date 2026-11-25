class_name SiteSpace
extends RefCounted
## 64-bit site-relative <-> World3D mapping for objects sharing the ship's co-moving instance frame.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")

## Ship position relative to the site body, its attitude, and the pinned World3D offset.
var ship_rel_d: Vector3dScript = Vector3dScript.zero()
var ship_orientation: Basis = Basis.IDENTITY
var world_offset: Vector3 = Vector3.ZERO


func to_world(rel: Vector3dScript) -> Vector3:
	return world_offset + ship_orientation.inverse() * rel.to_local_vector3(ship_rel_d)


func basis_to_world(basis: Basis) -> Basis:
	return (ship_orientation.inverse() * basis).orthonormalized()


func to_site(world: Vector3) -> Vector3dScript:
	return ship_rel_d.add(Vector3dScript.from_vector3(ship_orientation * (world - world_offset)))
