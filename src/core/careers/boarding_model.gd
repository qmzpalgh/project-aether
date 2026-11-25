class_name BoardingModel
extends RefCounted
## Boarding state: airlock cutting, guard firefight, player suit, physical loot, and commandeering.

enum Door { SEALED, CUTTING, OPEN }

const CUT_TIME_S := 6.0
const GUARD_HP := 30.0
const GUARD_INTERVAL_S := 1.5
const GUARD_DAMAGE := 12.0
const SIDEARM_DAMAGE := 10.0
const SIDEARM_INTERVAL_S := 0.35
const SIDEARM_RANGE_M := 40.0
const SUIT_MAX := 100.0
const SUIT_REGEN_PER_S := 2.0
const SUIT_DELAY_S := 6.0
const INCAPACITATED_S := 3.0
const CORE_BOUNTY := 8000

var door: int = Door.SEALED
var cut_progress: float = 0.0
var guard_hp: float = GUARD_HP
var core_taken: bool = false
var canisters_taken: int = 0
var suit: float = SUIT_MAX
var incapacitated_s: float = 0.0

var _guard_s: float = GUARD_INTERVAL_S
var _since_hit_s: float = INF
var _sidearm_s: float = 0.0
var _cutting: bool = false


func get_door_name() -> String:
	return ["SEALED", "CUTTING", "OPEN"][door]


func is_guard_down() -> bool:
	return guard_hp <= 0.0


func is_incapacitated() -> bool:
	return incapacitated_s > 0.0


func is_commandeered() -> bool:
	return door == Door.OPEN and is_guard_down() and core_taken


## Holds the cutter on the door; progress survives interruptions. Returns true when it opens.
func cut(dt: float) -> bool:
	if door == Door.OPEN or dt <= 0.0:
		return false
	_cutting = true
	door = Door.CUTTING
	cut_progress = minf(cut_progress + dt / CUT_TIME_S, 1.0)
	if cut_progress >= 1.0 - 1e-9:
		door = Door.OPEN
		return true
	return false


## Advances suit, guard, and timers. Returns suit damage dealt this step.
func step(dt: float, guard_sees_player: bool) -> float:
	_sidearm_s = maxf(_sidearm_s - dt, 0.0)
	_since_hit_s += dt
	if not _cutting and door == Door.CUTTING:
		door = Door.SEALED
	_cutting = false
	if incapacitated_s > 0.0:
		incapacitated_s = maxf(incapacitated_s - dt, 0.0)
		if incapacitated_s <= 0.0:
			suit = SUIT_MAX * 0.5
		return 0.0
	if _since_hit_s >= SUIT_DELAY_S:
		suit = minf(suit + SUIT_REGEN_PER_S * dt, SUIT_MAX)
	if is_guard_down() or not guard_sees_player:
		_guard_s = GUARD_INTERVAL_S
		return 0.0
	_guard_s -= dt
	if _guard_s > 0.0:
		return 0.0
	_guard_s = GUARD_INTERVAL_S
	_since_hit_s = 0.0
	suit = maxf(suit - GUARD_DAMAGE, 0.0)
	if suit <= 0.0:
		incapacitated_s = INCAPACITATED_S
	return GUARD_DAMAGE


## Fires the sidearm; `hits_guard` is the ray result. Returns true when a shot left the barrel.
func fire_sidearm(hits_guard: bool) -> bool:
	if _sidearm_s > 0.0 or is_incapacitated():
		return false
	_sidearm_s = SIDEARM_INTERVAL_S
	if hits_guard:
		guard_hp = maxf(guard_hp - SIDEARM_DAMAGE, 0.0)
	return true
