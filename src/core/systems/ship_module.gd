class_name ShipModule
extends RefCounted
## Pure headless localized ship module damage / repair state machine.
##
## Hysteresis: a faulted module only returns to OPERATIONAL when welded back to full integrity.

enum ModuleState { OPERATIONAL, DAMAGED, OFFLINE, REPAIRING }

const DAMAGED_THRESHOLD := 0.70
const OFFLINE_THRESHOLD := 0.20
const REPAIR_COMPLETE := 1.0
const DAMAGED_OUTPUT := 0.6
const OFFLINE_OUTPUT := 0.0
## Absorbs accumulated per-tick float error so welding cannot stall just short of 100%.
const REPAIR_EPSILON := 1e-6

var module_id: String = ""
var display_name: String = ""
var integrity: float = 1.0:
	set(value):
		integrity = clampf(value, 0.0, 1.0)
var state: int = ModuleState.OPERATIONAL
var damaged_heat_w: float = 0.0
var overheat_weight: float = 0.0

var _being_welded: bool = false


func _init(
	p_id: String,
	p_name: String,
	p_damaged_heat_w: float,
	p_overheat_weight: float
) -> void:
	module_id = p_id
	display_name = p_name
	damaged_heat_w = p_damaged_heat_w
	overheat_weight = p_overheat_weight


func apply_damage(amount: float) -> void:
	if amount <= 0.0:
		return
	integrity -= amount
	_reevaluate()


func apply_repair(amount: float) -> void:
	if amount <= 0.0 or state == ModuleState.OPERATIONAL:
		return
	integrity += amount
	if integrity >= REPAIR_COMPLETE - REPAIR_EPSILON:
		integrity = REPAIR_COMPLETE
		state = ModuleState.OPERATIONAL
		_being_welded = false
	else:
		state = ModuleState.REPAIRING


## Flags an active weld arc. Sparks are suppressed while REPAIRING; breaking the arc early
## drops the module back to DAMAGED / OFFLINE.
func set_being_welded(active: bool) -> void:
	_being_welded = active and is_faulted()
	if _being_welded:
		state = ModuleState.REPAIRING
	elif state == ModuleState.REPAIRING:
		_reevaluate()


func is_being_welded() -> bool:
	return _being_welded


func is_faulted() -> bool:
	return state != ModuleState.OPERATIONAL


func is_sparking() -> bool:
	return state == ModuleState.DAMAGED or state == ModuleState.OFFLINE


func get_output_factor() -> float:
	match state:
		ModuleState.OPERATIONAL:
			return 1.0
		ModuleState.OFFLINE:
			return OFFLINE_OUTPUT
		ModuleState.REPAIRING:
			return OFFLINE_OUTPUT if integrity <= OFFLINE_THRESHOLD else DAMAGED_OUTPUT
	return DAMAGED_OUTPUT


func get_heat_w() -> float:
	return damaged_heat_w if is_faulted() else 0.0


func get_state_name() -> String:
	match state:
		ModuleState.OPERATIONAL:
			return "OPERATIONAL"
		ModuleState.DAMAGED:
			return "DAMAGED"
		ModuleState.OFFLINE:
			return "OFFLINE"
		ModuleState.REPAIRING:
			return "REPAIRING"
	return "OPERATIONAL"


func format_status() -> String:
	return "%s: %s %d%%" % [display_name, get_state_name(), roundi(integrity * 100.0)]


func _reevaluate() -> void:
	if state == ModuleState.OPERATIONAL and integrity >= DAMAGED_THRESHOLD:
		return
	if _being_welded:
		state = ModuleState.REPAIRING
	elif integrity <= OFFLINE_THRESHOLD:
		state = ModuleState.OFFLINE
	else:
		state = ModuleState.DAMAGED
