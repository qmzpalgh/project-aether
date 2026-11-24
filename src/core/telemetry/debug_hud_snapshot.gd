class_name DebugHudSnapshot
extends RefCounted
## Immutable-style telemetry snapshot and line formatter for the Stage 1 Debug HUD.

var grid_id: String = "StationGrid"
var local_gravity_g: Vector3 = Vector3.ZERO
var local_velocity_mps: Vector3 = Vector3.ZERO
var ship_heat_percent: float = -1.0
var locomotion_mode: String = "WALK"
var mag_boots_latched: bool = false


func format_grid_id() -> String:
	return "Grid ID: %s" % grid_id


func format_gravity() -> String:
	var g := _clean_vec3(local_gravity_g)
	return "Local Gravity: %.2fg (%.2f, %.2f, %.2f)" % [g.length(), g.x, g.y, g.z]


func format_velocity() -> String:
	var v := _clean_vec3(local_velocity_mps)
	return "Local Velocity: %.2f m/s (%.2f, %.2f, %.2f)" % [v.length(), v.x, v.y, v.z]


func format_ship_heat() -> String:
	if ship_heat_percent < 0.0:
		return "Ship Heat: N/A"
	return "Ship Heat: %.1f%%" % ship_heat_percent


func format_full_overlay() -> String:
	var mag_status := "LATCHED" if mag_boots_latched else "OFF"
	return "\n".join([
		format_grid_id(),
		format_gravity(),
		format_velocity(),
		format_ship_heat(),
		"Mode: %s | Mag-Boots: %s" % [locomotion_mode, mag_status],
	])


func _clean_vec3(v: Vector3) -> Vector3:
	return Vector3(
		0.0 if absf(v.x) < 0.005 else v.x,
		0.0 if absf(v.y) < 0.005 else v.y,
		0.0 if absf(v.z) < 0.005 else v.z
	)
