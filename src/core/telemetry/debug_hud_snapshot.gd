class_name DebugHudSnapshot
extends RefCounted
## Immutable-style telemetry snapshot and line formatter for the Debug HUD.

const LIGHT_SPEED_MPS := 299792458.0

var grid_id: String = "StationGrid"
var local_gravity_g: Vector3 = Vector3.ZERO
var local_velocity_mps: Vector3 = Vector3.ZERO
var ship_heat_percent: float = -1.0
var locomotion_mode: String = "WALK"
var mag_boots_latched: bool = false
var flight_status: String = ""
var combat_lockout_text: String = ""
var systems_status: String = ""
var tool_status: String = ""
var thermal_warning_text: String = ""
var system_frame_text: String = ""
var nav_text: String = ""
var supercruise_text: String = ""
var surface_text: String = ""
var srv_text: String = ""
## Additional Stage 5+ rows, in display order.
var extra_rows: PackedStringArray = PackedStringArray()
## Positive while cruising; 64-bit because cruise speeds exceed Vector3 display precision.
var cruise_speed_mps: float = 0.0


func format_grid_id() -> String:
	return "Grid ID: %s" % grid_id


func format_gravity() -> String:
	var g := _clean_vec3(local_gravity_g)
	return "Local Gravity: %.2fg (%.2f, %.2f, %.2f)" % [g.length(), g.x, g.y, g.z]


func format_velocity() -> String:
	if cruise_speed_mps > 0.0:
		return "Local Velocity: %.2f m/s | %.2f km/s | %.5f c" % [
			cruise_speed_mps, cruise_speed_mps / 1000.0, cruise_speed_mps / LIGHT_SPEED_MPS
		]
	var v := _clean_vec3(local_velocity_mps)
	return "Local Velocity: %.2f m/s (%.2f, %.2f, %.2f)" % [v.length(), v.x, v.y, v.z]


func format_ship_heat() -> String:
	if ship_heat_percent < 0.0:
		return "Ship Heat: N/A"
	return "Ship Heat: %.1f%%" % ship_heat_percent


func format_full_overlay() -> String:
	var mag_status := "LATCHED" if mag_boots_latched else "OFF"
	var lines := PackedStringArray([
		format_grid_id(),
		format_gravity(),
		format_velocity(),
		format_ship_heat(),
		"Mode: %s | Mag-Boots: %s" % [locomotion_mode, mag_status],
	])
	if not flight_status.is_empty():
		lines.append(flight_status)
	if not combat_lockout_text.is_empty():
		lines.append(combat_lockout_text)
	for extra in [
		systems_status,
		thermal_warning_text,
		tool_status,
		system_frame_text,
		nav_text,
		supercruise_text,
		surface_text,
		srv_text,
	]:
		if not extra.is_empty():
			lines.append(extra)
	for row in extra_rows:
		lines.append(row)
	return "\n".join(lines)


func _clean_vec3(v: Vector3) -> Vector3:
	return Vector3(
		0.0 if absf(v.x) < 0.005 else v.x,
		0.0 if absf(v.y) < 0.005 else v.y,
		0.0 if absf(v.z) < 0.005 else v.z
	)
