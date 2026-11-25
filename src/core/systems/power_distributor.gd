class_name PowerDistributor
extends RefCounted
## Pure headless 8-pip SYS / ENG / WEP scalar power distributor.
##
## Pips are conserved (always sum to TOTAL_PIPS). `capacity_factor` scales pool output and is
## driven by reactor / conduit health via ShipSystemsModel.

enum Pool { SYS = 0, ENG = 1, WEP = 2 }

const TOTAL_PIPS := 8
const MAX_PIPS_PER_POOL := 4
const DEFAULT_PIPS := [3, 3, 2]
const POOL_NAMES := ["SYS", "ENG", "WEP"]
const POOL_COUNT := 3

const PIP_HEAT_W := 30000.0
const MIN_THRUST_CAPACITY := 0.25

var pips: Array[int] = [3, 3, 2]
var capacity_factor: float = 1.0:
	set(value):
		capacity_factor = clampf(value, 0.0, 1.0)


func reset_balanced() -> void:
	pips = [3, 3, 2]


## Moves one pip into `pool` from the fullest other pool (ties: (pool+1)%3 donates first).
func add_pip(pool: int) -> bool:
	if not _is_valid_pool(pool) or pips[pool] >= MAX_PIPS_PER_POOL:
		return false
	var first := (pool + 1) % POOL_COUNT
	var second := (pool + 2) % POOL_COUNT
	var donor := first if pips[first] >= pips[second] else second
	if pips[donor] <= 0:
		return false
	pips[donor] -= 1
	pips[pool] += 1
	return true


func get_pips(pool: int) -> int:
	return pips[pool] if _is_valid_pool(pool) else 0


func get_pool_fraction(pool: int) -> float:
	return get_pips(pool) / float(MAX_PIPS_PER_POOL) * capacity_factor


## ENG pips scale thrust and FA speed caps (3 pips at full capacity == exactly 1.0).
func get_thrust_multiplier() -> float:
	return (0.7 + 0.1 * pips[Pool.ENG]) * maxf(capacity_factor, MIN_THRUST_CAPACITY)


## SYS pips shield modules from thermal-overload damage.
func get_overheat_damage_multiplier() -> float:
	return 1.0 - 0.15 * pips[Pool.SYS]


## WEP coolant pumps boost radiator conductance.
func get_radiator_boost() -> float:
	return 1.0 + 0.1 * pips[Pool.WEP]


## Handheld tool recharge rate in battery percent per second.
func get_tool_recharge_rate() -> float:
	return 0.5 + 2.0 * pips[Pool.WEP] * capacity_factor


func get_pip_heat_w() -> float:
	return TOTAL_PIPS * PIP_HEAT_W * capacity_factor


func format_pips() -> String:
	var parts := PackedStringArray()
	for pool in range(POOL_COUNT):
		parts.append("%s %s%s" % [
			POOL_NAMES[pool],
			"█".repeat(pips[pool]),
			"░".repeat(MAX_PIPS_PER_POOL - pips[pool]),
		])
	return " ".join(parts)


func _is_valid_pool(pool: int) -> bool:
	return pool >= 0 and pool < POOL_COUNT
