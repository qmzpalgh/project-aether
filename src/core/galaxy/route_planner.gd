class_name RoutePlanner
extends RefCounted
## Fewest-jump route (ties broken by total distance) through a star cluster.

const StarRecordScript := preload("res://src/core/galaxy/star_record.gd")

const HOP_COST := 1000.0


## Star indices from `from_index` to `to_index` inclusive; empty when unreachable.
static func plan(
	cluster: Array[StarRecordScript], from_index: int, to_index: int, range_ly: float
) -> Array[int]:
	var route: Array[int] = []
	var n := cluster.size()
	if from_index < 0 or to_index < 0 or from_index >= n or to_index >= n:
		return route
	var cost := PackedFloat64Array()
	var prev := PackedInt32Array()
	var done := PackedByteArray()
	cost.resize(n)
	cost.fill(INF)
	prev.resize(n)
	prev.fill(-1)
	done.resize(n)
	cost[from_index] = 0.0
	for _i in range(n):
		var u := -1
		for k in range(n):
			if done[k] == 0 and cost[k] < INF and (u < 0 or cost[k] < cost[u]):
				u = k
		if u < 0 or u == to_index:
			break
		done[u] = 1
		for k in range(n):
			if done[k] == 1:
				continue
			var d := cluster[u].position.distance_ly(cluster[k].position)
			if d > range_ly:
				continue
			var next_cost := cost[u] + HOP_COST + d
			if next_cost < cost[k]:
				cost[k] = next_cost
				prev[k] = u
	if cost[to_index] == INF:
		return route
	var cursor := to_index
	while cursor >= 0:
		route.push_front(cursor)
		cursor = prev[cursor]
	return route
