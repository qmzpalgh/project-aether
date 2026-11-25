class_name AsteroidModel
extends RefCounted
## One minable asteroid: surface fragments, sub-surface deposits, and a deep core.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const MINERALS := ["water_ice", "ferrite", "cobaltine", "auralite"]
const CORE_MINERALS := ["lumen_opal", "core_diamondoid"]
const SURFACE_POOL := 12
const LASER_SECONDS := 2.0
const PROSPECT_YIELD := 1.5
const DRILL_SPEED_MPS := 15.0
const DRILL_WINDOW_M := 2.5
const DRILL_GOOD_YIELD := 4
const CORE_YIELD := 8
const CORE_OVER_YIELD := 3
const CHARGE_STRENGTHS := [0.2, 0.3, 0.4]
const BAND_MIN := 0.9
const BAND_MAX := 1.1

enum CrackResult { NO_CHARGES, UNDER, CRACKED, SHATTERED }

var index: int = 0
## Centre relative to the site.
var position_d: Vector3dScript = null
var radius_m: float = 20.0
## mineral id -> fraction, summing to 1.
var composition: Dictionary = {}
var surface_left: int = SURFACE_POOL
var deposits: Array[Dictionary] = []
var has_core: bool = false
var core_mineral: String = ""
## Per-fissure strength multiplier.
var fissures: PackedFloat32Array = PackedFloat32Array()
var charges: Array[Dictionary] = []
var cracked: bool = false
var prospected: bool = false
var drill_depth_m: float = -1.0
var drill_deposit: int = -1

var _laser_progress: float = 0.0
var _yield_accumulator: Dictionary = {}


static func create_field(seed_value: int, count: int) -> Array[AsteroidModel]:
	var out: Array[AsteroidModel] = []
	for i in range(count):
		out.append(_create(seed_value, i))
	return out


static func _create(seed_value: int, i: int) -> AsteroidModel:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, i, "rock"])
	var a := new()
	a.index = i
	a.radius_m = rng.randf_range(12.0, 60.0)
	if i < 3:
		# The arrival trio: one rock of each tier, clear of the glide end point at (0, 0, 1000).
		a.radius_m = 25.0
		a.position_d = Vector3dScript.new((i - 1) * 160.0, 20.0 * i, 620.0)
	else:
		var dir := Vector3(rng.randfn(), rng.randfn() * 0.35, rng.randfn()).normalized()
		var p := dir * rng.randf_range(300.0, 2000.0)
		if Vector2(p.x, p.y).length() < 300.0 and p.z > 400.0:
			p.x += 600.0
		a.position_d = Vector3dScript.from_vector3(p)
	var total := 0.0
	var weights := {}
	for k in range(3):
		var id: String = MINERALS[(i + k) % MINERALS.size()]
		weights[id] = rng.randf_range(0.15, 1.0)
		total += weights[id]
	for id in weights:
		a.composition[id] = weights[id] / total
	if i % 4 == 1 or i == 1:
		for k in range(2):
			a.deposits.append({
				"depth": rng.randf_range(8.0, 20.0), "mineral": MINERALS[rng.randi_range(1, 3)], "used": false
			})
	if i % 6 == 2:
		a.has_core = true
		a.core_mineral = CORE_MINERALS[rng.randi() % CORE_MINERALS.size()]
		for k in range(rng.randi_range(3, 5)):
			a.fissures.append(rng.randf_range(0.8, 1.2))
	return a


## Applies the mining laser; returns mineral ids of fragments broken off this step.
func apply_laser(dt: float, power: float = 1.0) -> Array[String]:
	var out: Array[String] = []
	if surface_left <= 0 or cracked or dt <= 0.0:
		return out
	_laser_progress += dt * power * (PROSPECT_YIELD if prospected else 1.0) / LASER_SECONDS
	while _laser_progress >= 1.0 and surface_left > 0:
		_laser_progress -= 1.0
		surface_left -= 1
		out.append(_next_mineral())
	return out


## Largest-deficit selection reproduces the composition exactly over the pool.
func _next_mineral() -> String:
	var best := ""
	for id in composition:
		_yield_accumulator[id] = float(_yield_accumulator.get(id, 0.0)) + float(composition[id])
		if best.is_empty() or _yield_accumulator[id] > _yield_accumulator[best]:
			best = id
	_yield_accumulator[best] -= 1.0
	return best


## Starts a displacement drill on the next unused deposit.
func begin_drill() -> bool:
	if drill_deposit >= 0 or cracked:
		return false
	for k in range(deposits.size()):
		if not deposits[k]["used"]:
			drill_deposit = k
			drill_depth_m = 0.0
			return true
	return false


func is_drilling() -> bool:
	return drill_deposit >= 0


func step_drill(dt: float) -> void:
	if drill_deposit >= 0:
		drill_depth_m += DRILL_SPEED_MPS * dt


func is_drill_in_window() -> bool:
	return (
		drill_deposit >= 0
		and absf(drill_depth_m - float(deposits[drill_deposit]["depth"])) <= DRILL_WINDOW_M
	)


## Detonates the drill head; a miss wastes most of the deposit.
func detonate_drill() -> Array[String]:
	var out: Array[String] = []
	if drill_deposit < 0:
		return out
	var good := is_drill_in_window()
	var d := deposits[drill_deposit]
	d["used"] = true
	for _k in range(DRILL_GOOD_YIELD if good else 1):
		out.append(d["mineral"])
	drill_deposit = -1
	drill_depth_m = -1.0
	return out


## Places a seismic charge (level 0..2) on the next free fissure.
func place_charge(level: int) -> bool:
	if not has_core or cracked or charges.size() >= fissures.size():
		return false
	charges.append({"fissure": charges.size(), "strength": CHARGE_STRENGTHS[clampi(level, 0, 2)]})
	return true


func get_charge_total() -> float:
	var total := 0.0
	for c in charges:
		total += float(c["strength"]) * fissures[c["fissure"]]
	return total


func detonate_charges() -> int:
	if charges.is_empty():
		return CrackResult.NO_CHARGES
	var total := get_charge_total()
	charges.clear()
	if total < BAND_MIN:
		return CrackResult.UNDER
	cracked = true
	return CrackResult.CRACKED if total <= BAND_MAX else CrackResult.SHATTERED


## Core fragments released by a crack result.
func get_core_fragments(result: int) -> Array[String]:
	var out: Array[String] = []
	var count := 0
	if result == CrackResult.CRACKED:
		count = CORE_YIELD
	elif result == CrackResult.SHATTERED:
		count = CORE_OVER_YIELD
	for _k in range(count):
		out.append(core_mineral)
	return out


func describe() -> String:
	if not prospected:
		return "UNPROSPECTED"
	var parts := PackedStringArray()
	for id in composition:
		parts.append("%s %d%%" % [id, roundi(float(composition[id]) * 100.0)])
	if not deposits.is_empty():
		parts.append("%d deposits" % deposits.size())
	if has_core:
		parts.append("CORE %s" % core_mineral)
	return ", ".join(parts)
