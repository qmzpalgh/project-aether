class_name ShipCombatModel
extends RefCounted
## Shields, hull, and targetable subsystems of any ship, plus its weapon capacitor.

const SUBSYSTEMS := ["drives", "power", "hatch"]
const SHIELD_REGEN_PER_S := 1.5
const SHIELD_DELAY_S := 5.0
const SUBSYSTEM_SHARE := 0.7
const CAPACITOR_MAX := 40.0
const SHOT_COST := 1.0
const SHOT_INTERVAL_S := 0.25
const SHOT_HEAT_J := 6000.0
const PULSE_DAMAGE := 9.0
const PULSE_RANGE_M := 1500.0
const PULSE_CONE_COS := 0.9993908270190958  # 2 deg

var shield_max: float = 80.0
var shield: float = 80.0
var hull_max: float = 100.0
var hull: float = 100.0
## Hull never falls below this (player ships limp on rather than vanish).
var hull_floor: float = 0.0
var subsystem_max: Dictionary = {"drives": 40.0, "power": 50.0, "hatch": 25.0}
var subsystem: Dictionary = {"drives": 40.0, "power": 50.0, "hatch": 25.0}
var capacitor: float = CAPACITOR_MAX

var _since_hit_s: float = INF
var _cooldown_s: float = 0.0


static func create_pirate() -> ShipCombatModel:
	var m := new()
	m.shield_max = 45.0
	m.shield = 45.0
	m.hull_max = 120.0
	m.hull = 120.0
	m.subsystem_max = {"drives": 35.0, "power": 45.0, "hatch": 25.0}
	m.subsystem = m.subsystem_max.duplicate()
	return m


func step(dt: float, wep_pips: int = 2, shield_allowed: bool = true) -> void:
	_since_hit_s += dt
	_cooldown_s = maxf(_cooldown_s - dt, 0.0)
	capacitor = minf(capacitor + (1.0 + 1.5 * wep_pips) * dt, CAPACITOR_MAX)
	if shield_allowed and not is_disabled() and _since_hit_s >= SHIELD_DELAY_S:
		shield = minf(shield + SHIELD_REGEN_PER_S * dt, shield_max)


func is_shield_up() -> bool:
	return shield > 0.0


func is_disabled() -> bool:
	return is_destroyed() or float(subsystem["drives"]) <= 0.0 or float(subsystem["power"]) <= 0.0


func is_destroyed() -> bool:
	return hull <= 0.0


func is_hatch_open() -> bool:
	return float(subsystem["hatch"]) <= 0.0


## Applies damage and returns the part that reached the hull.
func apply_damage(amount: float, target_subsystem: String = "") -> float:
	if amount <= 0.0:
		return 0.0
	_since_hit_s = 0.0
	var absorbed := minf(shield, amount)
	shield -= absorbed
	var rest := amount - absorbed
	if rest <= 0.0:
		return 0.0
	if subsystem.has(target_subsystem):
		subsystem[target_subsystem] = maxf(float(subsystem[target_subsystem]) - rest * SUBSYSTEM_SHARE, 0.0)
		# Precision fire spares most of the hull.
		rest *= 1.0 - SUBSYSTEM_SHARE
	hull = maxf(hull - rest, hull_floor)
	return rest


## Spends capacitor for one shot when ready.
func try_shot() -> bool:
	if _cooldown_s > 0.0 or capacitor < SHOT_COST:
		return false
	capacitor -= SHOT_COST
	_cooldown_s = SHOT_INTERVAL_S
	return true


## True when a target lies inside the weapon cone and range.
static func is_in_arc(forward: Vector3, to_target: Vector3, target_radius_m: float) -> bool:
	var d := to_target.length()
	if d > PULSE_RANGE_M or d < 1e-3:
		return false
	# The hull's angular size widens the effective cone.
	return forward.angle_to(to_target) <= acos(PULSE_CONE_COS) + atan2(target_radius_m, d)


func repair_full() -> void:
	shield = shield_max
	hull = hull_max
	subsystem = subsystem_max.duplicate()


func get_hull_percent() -> float:
	return hull / hull_max * 100.0
