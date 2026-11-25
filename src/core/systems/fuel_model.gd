class_name FuelModel
extends RefCounted
## Hydrogen tank: jump cost / range curve, cruise burn, normal-space reserve, refuel, and scoop intake.

const BASE_JUMP_T := 0.2
const JUMP_COEFF := 0.0145
const REFERENCE_MASS_T := 58.0
const CRUISE_BURN_T_PER_S := 4.0e-4
const RESERVE_T := 2.25
const RESERVE_RATE_T_PER_S := 0.02
const REFUEL_RATE_T_PER_S := 1.0

var capacity_t: float = 16.0
var fuel_t: float = 16.0
var dry_mass_t: float = 42.0
var reference_mass_t: float = REFERENCE_MASS_T
var cargo_mass_t: float = 0.0
var max_jump_fuel_t: float = 4.0
## Outfitting multiplier on range; 1.0 is the stock drive.
var drive_efficiency: float = 1.0


func get_total_mass_t() -> float:
	return dry_mass_t + cargo_mass_t + fuel_t


func get_jump_fuel(distance_ly: float) -> float:
	var scaled := distance_ly / drive_efficiency
	return BASE_JUMP_T + JUMP_COEFF * scaled * scaled * get_total_mass_t() / reference_mass_t


func get_range_with_fuel(fuel: float) -> float:
	var usable := minf(fuel, max_jump_fuel_t) - BASE_JUMP_T
	if usable <= 0.0:
		return 0.0
	return drive_efficiency * sqrt(usable / (JUMP_COEFF * get_total_mass_t() / reference_mass_t))


## Range right now.
func get_jump_range() -> float:
	return get_range_with_fuel(fuel_t)


## Single-jump range used for routing (assumes refuelling between hops).
func get_max_range() -> float:
	return get_range_with_fuel(capacity_t)


func get_jump_block_reason(distance_ly: float) -> String:
	var cost := get_jump_fuel(distance_ly)
	if cost > max_jump_fuel_t + 1e-9:
		return "OUT OF RANGE"
	if cost > fuel_t + 1e-9:
		return "INSUFFICIENT FUEL"
	return ""


func consume_jump(distance_ly: float) -> bool:
	if not get_jump_block_reason(distance_ly).is_empty():
		return false
	fuel_t = maxf(fuel_t - get_jump_fuel(distance_ly), 0.0)
	return true


func step_cruise(dt: float) -> void:
	fuel_t = maxf(fuel_t - CRUISE_BURN_T_PER_S * dt, 0.0)


func step_normal_space(dt: float) -> void:
	if fuel_t < RESERVE_T:
		fuel_t = minf(fuel_t + RESERVE_RATE_T_PER_S * dt, RESERVE_T)


func step_refuel(dt: float) -> void:
	add(REFUEL_RATE_T_PER_S * dt)


## Adds fuel and returns the amount accepted.
func add(amount_t: float) -> float:
	var before := fuel_t
	fuel_t = clampf(fuel_t + amount_t, 0.0, capacity_t)
	return fuel_t - before


func is_empty() -> bool:
	return fuel_t <= 1e-9


func is_full() -> bool:
	return fuel_t >= capacity_t - 1e-6


func get_percent() -> float:
	return fuel_t / capacity_t * 100.0
