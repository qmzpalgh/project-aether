class_name GalaxyModel
extends RefCounted
## The player's galaxy state: cluster, current system, plotted route, and the shared galactic clock.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const StarRecordScript := preload("res://src/core/galaxy/star_record.gd")
const StellarForgeScript := preload("res://src/core/galaxy/stellar_forge.gd")
const SystemBuilderScript := preload("res://src/core/galaxy/system_builder.gd")
const RoutePlannerScript := preload("res://src/core/galaxy/route_planner.gd")
const StarSystemModelScript := preload("res://src/core/astro/star_system_model.gd")

var cluster: Array[StarRecordScript] = []
var current_index: int = 0
## Remaining route, starting at the current system; empty when no route is plotted.
var route: Array[int] = []
var visited: Dictionary = {0: true}


static func create(seed_value: int = StellarForgeScript.DEFAULT_SEED) -> GalaxyModel:
	var g := new()
	g.cluster = StellarForgeScript.generate_cluster(seed_value)
	return g


func get_current() -> StarRecordScript:
	return cluster[current_index]


func get_next_hop() -> StarRecordScript:
	return cluster[route[1]] if route.size() >= 2 else null


func get_distance_ly(index: int) -> float:
	return cluster[index].position.distance_ly(get_current().position)


## Unit direction to another system in SystemFrame axes (parallel to galactic axes).
func get_direction(index: int) -> Vector3dScript:
	return cluster[index].position.delta_ly(get_current().position).normalized()


func plot_route(to_index: int, range_ly: float) -> bool:
	if to_index == current_index:
		route = []
		return false
	route = RoutePlannerScript.plan(cluster, current_index, to_index, range_ly)
	return route.size() >= 2


func clear_route() -> void:
	route = []


## Moves to the next hop and returns its freshly built SystemFrame at the shared clock.
func arrive(index: int, time_s: float) -> StarSystemModelScript:
	current_index = index
	visited[index] = true
	if route.size() >= 2 and route[1] == index:
		route.pop_front()
		if route.size() == 1:
			route = []
	else:
		route = []
	return build_current(time_s)


func build_current(time_s: float) -> StarSystemModelScript:
	var sys := SystemBuilderScript.build(get_current())
	sys.set_time(time_s)
	return sys


func find_by_name(text: String) -> int:
	for r in cluster:
		if r.display_name == text:
			return r.index
	return -1
