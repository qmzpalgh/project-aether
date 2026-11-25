class_name RefineryModel
extends RefCounted
## Onboard refinery: hopper of raw fragments processed into tonnes of cargo.

const CargoHoldScript := preload("res://src/core/careers/cargo_hold.gd")

const HOPPER_CAPACITY := 12

var refine_time_s: float = 10.0
var hopper: Array[String] = []
var progress_s: float = 0.0
var refined_total: int = 0
var blocked: bool = false


func get_free() -> int:
	return HOPPER_CAPACITY - hopper.size()


func accept(mineral: String) -> bool:
	if get_free() <= 0:
		return false
	hopper.append(mineral)
	return true


## Processes the hopper; returns tonnes delivered this step.
func step(dt: float, hold: CargoHoldScript) -> int:
	var delivered := 0
	blocked = not hopper.is_empty() and hold.get_free() <= 0
	if hopper.is_empty() or blocked:
		progress_s = 0.0 if hopper.is_empty() else progress_s
		return 0
	progress_s += maxf(dt, 0.0)
	while progress_s >= refine_time_s and not hopper.is_empty():
		if hold.add(hopper[0], 1) == 0:
			blocked = true
			progress_s = refine_time_s
			break
		hopper.remove_at(0)
		progress_s -= refine_time_s
		refined_total += 1
		delivered += 1
	return delivered
