class_name ShipSystemsModel
extends RefCounted
## Pure headless shuttle systems aggregate: power pips, thermal loop, Silent Running, and
## localized Engineering module faults with power / cooling feedback.

const PowerDistributorScript := preload("res://src/core/systems/power_distributor.gd")
const ShipModuleScript := preload("res://src/core/systems/ship_module.gd")
const ThermalModelScript := preload("res://src/core/systems/thermal_model.gd")

const MODULE_REACTOR := "reactor_core"
const MODULE_RADIATOR_PORT := "radiator_port"
const MODULE_RADIATOR_STBD := "radiator_stbd"
const MODULE_POWER_CONDUIT := "power_conduit"
const MODULE_ORDER := [
	MODULE_REACTOR,
	MODULE_RADIATOR_PORT,
	MODULE_RADIATOR_STBD,
	MODULE_POWER_CONDUIT,
]

const REACTOR_BASE_HEAT_W := 160000.0
const THRUSTER_HEAT_W_AT_FULL := 240000.0
const OVERHEAT_DAMAGE_PER_PERCENT_S := 0.0005
const SILENT_AUTO_VENT := true


class SystemsSnapshot extends RefCounted:
	var heat_percent: float = 0.0
	var temperature_k: float = 0.0
	var vents_open: bool = true
	var silent_running: bool = false
	var thermal_warning: bool = false
	var thermal_critical: bool = false
	var pips: Array[int] = []
	var capacity_factor: float = 1.0
	var thrust_multiplier: float = 1.0
	var heat_in_w: float = 0.0
	var heat_out_w: float = 0.0
	var module_states: Dictionary = {}
	var module_integrity: Dictionary = {}
	var sparking_module_ids: Array[String] = []
	var warning_text: String = ""


var power: PowerDistributorScript = null
var thermal: ThermalModelScript = null
var modules: Dictionary = {}
var silent_running: bool = false
## One-frame external heat injection (e.g. welder arc); cleared by each step.
var external_heat_w: float = 0.0
var last_snapshot: SystemsSnapshot = null
var auto_vented_last_step: bool = false


func _init() -> void:
	power = PowerDistributorScript.new()
	thermal = ThermalModelScript.new()
	_add_module(MODULE_REACTOR, "Reactor Core", 120000.0, 1.0)
	_add_module(MODULE_RADIATOR_PORT, "Radiator Port", 40000.0, 0.5)
	_add_module(MODULE_RADIATOR_STBD, "Radiator Stbd", 40000.0, 0.5)
	_add_module(MODULE_POWER_CONDUIT, "Power Conduit", 40000.0, 0.5)
	last_snapshot = build_snapshot()


func set_silent_running(enabled: bool) -> void:
	silent_running = enabled
	thermal.vents_open = not enabled


func toggle_silent_running() -> bool:
	set_silent_running(not silent_running)
	return silent_running


func add_pip(pool: int) -> bool:
	return power.add_pip(pool)


func reset_pips() -> void:
	power.reset_balanced()


func get_module(id: String) -> ShipModuleScript:
	return modules.get(id, null) as ShipModuleScript


func damage_module(id: String, amount: float) -> bool:
	var module := get_module(id)
	if module == null:
		return false
	module.apply_damage(amount)
	return true


func repair_module(id: String, amount: float) -> bool:
	var module := get_module(id)
	if module == null:
		return false
	module.apply_repair(amount)
	return true


func set_module_welding(id: String, active: bool) -> void:
	var module := get_module(id)
	if module != null:
		module.set_being_welded(active)


func compute_capacity_factor() -> float:
	var reactor := get_module(MODULE_REACTOR)
	var conduit := get_module(MODULE_POWER_CONDUIT)
	return reactor.get_output_factor() * (0.5 + 0.5 * conduit.get_output_factor())


func compute_radiator_factor() -> float:
	var port := get_module(MODULE_RADIATOR_PORT)
	var stbd := get_module(MODULE_RADIATOR_STBD)
	return 0.5 * port.get_output_factor() + 0.5 * stbd.get_output_factor()


func compute_heat_in_w(thrust_utilization: float) -> float:
	var total := (
		REACTOR_BASE_HEAT_W
		+ power.get_pip_heat_w()
		+ THRUSTER_HEAT_W_AT_FULL * clampf(thrust_utilization, 0.0, 1.0)
		+ external_heat_w
	)
	for id in MODULE_ORDER:
		total += get_module(id).get_heat_w()
	return total


func step(dt: float, thrust_utilization: float = 0.0) -> SystemsSnapshot:
	if dt <= 0.0:
		return build_snapshot()

	power.capacity_factor = compute_capacity_factor()
	thermal.step(
		dt,
		compute_heat_in_w(thrust_utilization),
		compute_radiator_factor(),
		power.get_radiator_boost()
	)
	external_heat_w = 0.0

	_apply_thermal_overload(dt)

	auto_vented_last_step = false
	if silent_running and SILENT_AUTO_VENT and thermal.is_critical():
		set_silent_running(false)
		auto_vented_last_step = true

	last_snapshot = build_snapshot()
	return last_snapshot


func build_snapshot() -> SystemsSnapshot:
	var snap := SystemsSnapshot.new()
	snap.heat_percent = thermal.get_heat_percent()
	snap.temperature_k = thermal.temperature_k
	snap.vents_open = thermal.vents_open
	snap.silent_running = silent_running
	snap.thermal_warning = thermal.is_warning()
	snap.thermal_critical = thermal.is_critical()
	snap.pips = power.pips.duplicate()
	snap.capacity_factor = power.capacity_factor
	snap.thrust_multiplier = power.get_thrust_multiplier()
	snap.heat_in_w = thermal.last_heat_in_w
	snap.heat_out_w = thermal.last_heat_out_w
	for id in MODULE_ORDER:
		var module := get_module(id)
		snap.module_states[id] = module.get_state_name()
		snap.module_integrity[id] = module.integrity
		if module.is_sparking():
			snap.sparking_module_ids.append(module.module_id)
	snap.warning_text = _build_warning_text()
	return snap


func format_mfd_thermal() -> String:
	var lines := PackedStringArray([
		"THERMAL | HEAT: %.1f%%" % thermal.get_heat_percent(),
		"TEMP: %.1f K" % thermal.temperature_k,
		"VENTS: %s" % ("OPEN" if thermal.vents_open else "CLOSED (SILENT)"),
		"IN: %.0f kW | OUT: %.0f kW" % [
			thermal.last_heat_in_w / 1000.0,
			thermal.last_heat_out_w / 1000.0,
		],
	])
	var warning := _build_warning_text()
	if not warning.is_empty():
		lines.append(warning.replace(" | ", "\n"))
	return "\n".join(lines)


func format_mfd_modules() -> String:
	var lines := PackedStringArray()
	for id in MODULE_ORDER:
		lines.append(get_module(id).format_status())
	return "\n".join(lines)


func _add_module(
	id: String,
	display_name: String,
	damaged_heat_w: float,
	overheat_weight: float
) -> void:
	modules[id] = ShipModuleScript.new(id, display_name, damaged_heat_w, overheat_weight)


func _apply_thermal_overload(dt: float) -> void:
	var over_percent := thermal.get_heat_percent() - ThermalModelScript.WARNING_PERCENT
	if over_percent <= 0.0:
		return
	var base_damage := (
		OVERHEAT_DAMAGE_PER_PERCENT_S
		* over_percent
		* power.get_overheat_damage_multiplier()
		* dt
	)
	for id in MODULE_ORDER:
		var module := get_module(id)
		module.apply_damage(base_damage * module.overheat_weight)


func _build_warning_text() -> String:
	if auto_vented_last_step:
		return "AUTO-VENT: SILENT RUNNING DISENGAGED"
	var parts := PackedStringArray()
	if thermal.is_critical():
		parts.append("THERMAL CRITICAL - MODULE DAMAGE")
	elif thermal.is_warning():
		parts.append("THERMAL WARNING")
	if silent_running:
		parts.append("SILENT RUNNING")
	return " | ".join(parts)
