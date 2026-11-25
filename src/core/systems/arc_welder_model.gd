class_name ArcWelderModel
extends RefCounted
## Pure headless handheld Arc Welder battery / repair-rate model.

const MAX_RANGE_M := 2.5
const REPAIR_RATE_PER_S := 0.25
const BATTERY_DRAIN_PER_S := 10.0
const ARC_HEAT_W := 15000.0
const MIN_BATTERY_TO_FIRE := 1.0

var equipped: bool = false
var firing: bool = false
var battery_percent: float = 100.0
var last_repair_amount: float = 0.0
var last_target_id: String = ""


func toggle_equipped() -> bool:
	equipped = not equipped
	if not equipped:
		firing = false
	return equipped


## Advances battery / trigger state and returns the repair amount to apply this step.
func step(
	dt: float,
	trigger_held: bool,
	target_in_range: bool,
	recharge_rate_per_s: float
) -> float:
	if dt <= 0.0:
		return 0.0
	firing = equipped and trigger_held and battery_percent >= MIN_BATTERY_TO_FIRE
	last_repair_amount = 0.0
	if firing:
		battery_percent = maxf(battery_percent - BATTERY_DRAIN_PER_S * dt, 0.0)
		if target_in_range:
			last_repair_amount = REPAIR_RATE_PER_S * dt
	else:
		battery_percent = minf(battery_percent + maxf(recharge_rate_per_s, 0.0) * dt, 100.0)
	return last_repair_amount


func get_arc_heat_w() -> float:
	return ARC_HEAT_W if firing else 0.0


func format_status(target_text: String = "") -> String:
	var state_text := "HOLSTERED"
	if equipped:
		state_text = "WELDING" if firing else "READY"
	var target_suffix := "" if target_text.is_empty() else " | Target: %s" % target_text
	return "ARC WELDER: %s | Battery %d%%%s" % [state_text, roundi(battery_percent), target_suffix]
