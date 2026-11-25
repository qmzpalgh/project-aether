class_name GalacticBoxel
extends RefCounted
## Hierarchical octree addressing of a real-scale ~400-billion-system galaxy, with a deterministic population.

const GalacticPositionScript := preload("res://src/core/galaxy/galactic_position.gd")
const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const MAX_LEVEL := 14
const ROOT_LY := GalacticPositionScript.LEAF_LY * GalacticPositionScript.CELLS
const TOTAL_SYSTEMS := 4.0e11
const DISC_SCALE_LY := 11000.0
const DISC_HEIGHT_LY := 1000.0
## Integral of exp(-R/Rd) exp(-|y|/h) over all space is 4 pi Rd^2 h.
const CENTRAL_DENSITY := TOTAL_SYSTEMS / (4.0 * PI * DISC_SCALE_LY * DISC_SCALE_LY * DISC_HEIGHT_LY)
const MAX_INDEX := 65535

var level: int = 0
var coords: Vector3i = Vector3i.ZERO


func _init(p_level: int = 0, p_coords: Vector3i = Vector3i.ZERO) -> void:
	level = p_level
	coords = p_coords


## Boxel of the given level containing a position.
static func containing(pos: GalacticPositionScript, p_level: int = MAX_LEVEL) -> GalacticBoxel:
	var shift := MAX_LEVEL - p_level
	return new(p_level, Vector3i(pos.cell.x >> shift, pos.cell.y >> shift, pos.cell.z >> shift))


static func from_id64(id: int) -> GalacticBoxel:
	return new((id >> 58) & 15, Vector3i((id >> 44) & 16383, (id >> 30) & 16383, (id >> 16) & 16383))


func to_id64(index: int = 0) -> int:
	return (level << 58) | (coords.x << 44) | (coords.y << 30) | (coords.z << 16) | (index & MAX_INDEX)


func get_size_ly() -> float:
	return ROOT_LY / (1 << level)


func get_parent() -> GalacticBoxel:
	if level == 0:
		return null
	return GalacticBoxel.new(level - 1, Vector3i(coords.x >> 1, coords.y >> 1, coords.z >> 1))


func get_child(octant: int) -> GalacticBoxel:
	return GalacticBoxel.new(level + 1, Vector3i(
		coords.x * 2 + (octant & 1),
		coords.y * 2 + ((octant >> 1) & 1),
		coords.z * 2 + ((octant >> 2) & 1)
	))


func get_center() -> GalacticPositionScript:
	var shift := MAX_LEVEL - level
	var half := get_size_ly() * 0.5
	return GalacticPositionScript.new(
		Vector3i(coords.x << shift, coords.y << shift, coords.z << shift),
		Vector3dScript.new(half, half, half)
	)


## Systems per cubic light year at galactocentric light years; +Y is the galactic pole.
static func density(p: Vector3dScript) -> float:
	var r := sqrt(p.x * p.x + p.z * p.z)
	return CENTRAL_DENSITY * exp(-r / DISC_SCALE_LY) * exp(-absf(p.y) / DISC_HEIGHT_LY)


## Expected systems using the centre density; exact enough for leaves.
func get_expected_systems() -> float:
	var s := get_size_ly()
	return density(get_center().to_galactocentric_ly()) * s * s * s


## Deterministic Poisson population of a leaf boxel.
func get_system_count(galaxy_seed: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([galaxy_seed, to_id64()])
	var mean := get_expected_systems()
	if mean > 50.0:
		return clampi(roundi(mean + sqrt(mean) * rng.randfn()), 0, MAX_INDEX)
	var limit := exp(-mean)
	var count := 0
	var p := rng.randf()
	while p > limit:
		count += 1
		p *= rng.randf()
	return count
