class_name CelestialBody
extends RefCounted
## One rail-bound object of a StarSystemModel (star, planet, moon, or station).

const KeplerOrbitScript := preload("res://src/core/astro/kepler_orbit.gd")

var body_id: String = ""
var display_name: String = ""
var parent_id: String = ""
var gm: float = 0.0
var radius_m: float = 0.0
var soi_radius_m: float = INF
var exclusion_altitude_m: float = 0.0
## Dropping within this range glides the ship to the body's docking approach; zero disables it.
var drop_assist_range_m: float = 0.0
## Ring extents in body radii; zero means no ring.
var ring_inner_radii: float = 0.0
var ring_outer_radii: float = 0.0
var orbit: KeplerOrbitScript = null


func get_exclusion_radius() -> float:
	return radius_m + exclusion_altitude_m


func get_mass_lock_radius() -> float:
	return radius_m + 0.6 * exclusion_altitude_m


## Lowest normal-space radius allowed before Stage 4b adds real terrain.
func get_floor_radius() -> float:
	return radius_m + exclusion_altitude_m / 3.0


func get_surface_gravity_mps2() -> float:
	return gm / (radius_m * radius_m) if radius_m > 0.0 else 0.0
