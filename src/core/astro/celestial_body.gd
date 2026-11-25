class_name CelestialBody
extends RefCounted
## One rail-bound object of a StarSystemModel (star, planet, moon, or station).

const KeplerOrbitScript := preload("res://src/core/astro/kepler_orbit.gd")

var body_id: String = ""
var display_name: String = ""
var parent_id: String = ""
## "star", "station", "rocky", "ice", "gas_giant", "moon", or "site"; "" for hand-authored bodies.
var kind: String = ""
## Display color; transparent means the view's built-in default for the body id.
var color: Color = Color(0.0, 0.0, 0.0, 0.0)
var gm: float = 0.0
var radius_m: float = 0.0
var soi_radius_m: float = INF
var exclusion_altitude_m: float = 0.0
## Dropping within this range glides the ship to the body's docking approach; zero disables it.
var drop_assist_range_m: float = 0.0
## Overrides the default mass-lock shell when non-negative.
var mass_lock_altitude_m: float = -1.0
## True once real terrain replaces the placeholder normal-space floor.
var has_terrain: bool = false
## Ring extents in body radii; zero means no ring.
var ring_inner_radii: float = 0.0
var ring_outer_radii: float = 0.0
var orbit: KeplerOrbitScript = null


func get_exclusion_radius() -> float:
	return radius_m + exclusion_altitude_m


func get_mass_lock_radius() -> float:
	if mass_lock_altitude_m >= 0.0:
		return radius_m + mass_lock_altitude_m
	return radius_m + 0.6 * exclusion_altitude_m


## Lowest normal-space radius allowed for bodies without terrain.
func get_floor_radius() -> float:
	if has_terrain:
		return 0.0
	return radius_m + exclusion_altitude_m / 3.0


func get_surface_gravity_mps2() -> float:
	return gm / (radius_m * radius_m) if radius_m > 0.0 else 0.0
