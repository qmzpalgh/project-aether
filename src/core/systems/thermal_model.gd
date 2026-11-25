class_name ThermalModel
extends RefCounted
## Pure headless lumped hull thermal sink with linear radiator conductance.
##
## Integrates the exact exponential solution each step (unconditionally stable for any dt).

const T_SINK_K := 250.0
const T_NOMINAL_MAX_K := 500.0  # 100% heat
const HEAT_CAPACITY_J_PER_K := 1.0e5
const RADIATOR_CONDUCTANCE_W_PER_K := 4000.0
const SILENT_LEAK_CONDUCTANCE_W_PER_K := 200.0
const MIN_CONDUCTANCE_W_PER_K := 1.0
const WARNING_PERCENT := 100.0
const CRITICAL_PERCENT := 150.0
const MAX_TEMPERATURE_K := 750.0  # 200% clamp

var temperature_k: float = T_SINK_K
var vents_open: bool = true
var last_heat_in_w: float = 0.0
var last_heat_out_w: float = 0.0


func effective_conductance(radiator_factor: float, radiator_boost: float) -> float:
	if vents_open:
		return RADIATOR_CONDUCTANCE_W_PER_K * radiator_factor * radiator_boost
	return SILENT_LEAK_CONDUCTANCE_W_PER_K


func step(
	dt: float,
	heat_in_w: float,
	radiator_factor: float = 1.0,
	radiator_boost: float = 1.0
) -> void:
	if dt <= 0.0:
		return
	var g := maxf(effective_conductance(radiator_factor, radiator_boost), MIN_CONDUCTANCE_W_PER_K)
	var t_eq := T_SINK_K + heat_in_w / g
	temperature_k = t_eq + (temperature_k - t_eq) * exp(-g * dt / HEAT_CAPACITY_J_PER_K)
	temperature_k = clampf(temperature_k, T_SINK_K, MAX_TEMPERATURE_K)
	last_heat_in_w = heat_in_w
	last_heat_out_w = g * (temperature_k - T_SINK_K)


static func equilibrium_percent(heat_in_w: float, conductance: float) -> float:
	return (
		heat_in_w
		/ maxf(conductance, MIN_CONDUCTANCE_W_PER_K)
		/ (T_NOMINAL_MAX_K - T_SINK_K)
		* 100.0
	)


func get_heat_percent() -> float:
	return (temperature_k - T_SINK_K) / (T_NOMINAL_MAX_K - T_SINK_K) * 100.0


## Test / debug helper pinning hull temperature to a heat percentage.
func set_heat_percent(p: float) -> void:
	temperature_k = clampf(
		T_SINK_K + p / 100.0 * (T_NOMINAL_MAX_K - T_SINK_K),
		T_SINK_K,
		MAX_TEMPERATURE_K
	)


func is_warning() -> bool:
	return get_heat_percent() >= WARNING_PERCENT


func is_critical() -> bool:
	return get_heat_percent() >= CRITICAL_PERCENT
