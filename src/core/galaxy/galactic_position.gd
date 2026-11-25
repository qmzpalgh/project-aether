class_name GalacticPosition
extends RefCounted
## Galactic position as an integer 10 ly leaf cell plus a 64-bit offset inside it.
##
## Differences subtract the integers first, so precision stays at tens of metres across the whole galaxy.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const LEAF_LY := 10.0
## Leaf cells along one edge of the root cube (galactic centre at HALF_CELLS).
const CELLS := 16384
const HALF_CELLS := 8192

var cell: Vector3i = Vector3i.ZERO
var offset_ly: Vector3dScript = null


func _init(p_cell: Vector3i = Vector3i.ZERO, p_offset: Vector3dScript = null) -> void:
	cell = p_cell
	offset_ly = p_offset if p_offset != null else Vector3dScript.zero()
	_normalize()


## Builds a position from galactocentric light years.
static func from_ly(x: float, y: float, z: float) -> GalacticPosition:
	return new(
		Vector3i(HALF_CELLS, HALF_CELLS, HALF_CELLS), Vector3dScript.new(x, y, z)
	)


func translated(delta_ly: Vector3dScript) -> GalacticPosition:
	return new(cell, offset_ly.add(delta_ly))


## Vector from `origin` to this position, in light years.
func delta_ly(origin: GalacticPosition) -> Vector3dScript:
	return Vector3dScript.new(
		(cell.x - origin.cell.x) * LEAF_LY + (offset_ly.x - origin.offset_ly.x),
		(cell.y - origin.cell.y) * LEAF_LY + (offset_ly.y - origin.offset_ly.y),
		(cell.z - origin.cell.z) * LEAF_LY + (offset_ly.z - origin.offset_ly.z)
	)


func distance_ly(other: GalacticPosition) -> float:
	return delta_ly(other).length()


## Galactocentric light years (display only; never difference two of these).
func to_galactocentric_ly() -> Vector3dScript:
	return Vector3dScript.new(
		(cell.x - HALF_CELLS) * LEAF_LY + offset_ly.x,
		(cell.y - HALF_CELLS) * LEAF_LY + offset_ly.y,
		(cell.z - HALF_CELLS) * LEAF_LY + offset_ly.z
	)


func is_inside_galaxy() -> bool:
	return (
		cell.x >= 0 and cell.y >= 0 and cell.z >= 0
		and cell.x < CELLS and cell.y < CELLS and cell.z < CELLS
	)


func _normalize() -> void:
	var sx := floori(offset_ly.x / LEAF_LY)
	var sy := floori(offset_ly.y / LEAF_LY)
	var sz := floori(offset_ly.z / LEAF_LY)
	if sx == 0 and sy == 0 and sz == 0:
		return
	cell += Vector3i(sx, sy, sz)
	offset_ly = Vector3dScript.new(
		offset_ly.x - sx * LEAF_LY, offset_ly.y - sy * LEAF_LY, offset_ly.z - sz * LEAF_LY
	)
