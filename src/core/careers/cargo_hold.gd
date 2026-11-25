class_name CargoHold
extends RefCounted
## Cargo racks: one unit is one tonne. Legal and stolen goods stack separately.

var capacity: int = 8
## Vector-free key "commodity" or "commodity!" (stolen) -> units.
var _stacks: Dictionary = {}


static func key_of(commodity: String, stolen: bool) -> String:
	return commodity + ("!" if stolen else "")


func get_total() -> int:
	var total := 0
	for key in _stacks:
		total += int(_stacks[key])
	return total


func get_free() -> int:
	return maxi(capacity - get_total(), 0)


func get_units(commodity: String, stolen: bool = false) -> int:
	return int(_stacks.get(key_of(commodity, stolen), 0))


## Adds up to the free space and returns the units stored.
func add(commodity: String, units: int, stolen: bool = false) -> int:
	var stored := clampi(units, 0, get_free())
	if stored > 0:
		var key := key_of(commodity, stolen)
		_stacks[key] = int(_stacks.get(key, 0)) + stored
	return stored


func remove(commodity: String, units: int, stolen: bool = false) -> int:
	var key := key_of(commodity, stolen)
	var taken := clampi(units, 0, int(_stacks.get(key, 0)))
	if taken > 0:
		_stacks[key] -= taken
		if _stacks[key] <= 0:
			_stacks.erase(key)
	return taken


## Stacks as [commodity, units, stolen], in insertion order.
func get_manifest() -> Array:
	var out: Array = []
	for key: String in _stacks:
		var stolen := key.ends_with("!")
		out.append([key.trim_suffix("!"), int(_stacks[key]), stolen])
	return out


func set_manifest(rows: Array) -> void:
	_stacks.clear()
	for row in rows:
		_stacks[key_of(row[0], row[2])] = int(row[1])


func clear() -> void:
	_stacks.clear()


func format_summary() -> String:
	return "%d/%d t" % [get_total(), capacity]
