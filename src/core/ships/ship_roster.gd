class_name ShipRoster
extends RefCounted
## Owned ships, each with its own outfit grades and fuel, and the active selection.

const HullCatalogScript := preload("res://src/core/ships/hull_catalog.gd")
const PlayerLedgerScript := preload("res://src/core/careers/player_ledger.gd")

const RESALE := 0.8

## hull id -> {"grades": Dictionary, "fuel": float}
var owned: Dictionary = {}
var active_id: String = "wren"
var last_message: String = ""


func _init() -> void:
	owned["wren"] = {"grades": {}, "fuel": 16.0}


func owns(id: String) -> bool:
	return owned.has(id)


func get_active() -> Dictionary:
	return HullCatalogScript.get_hull(active_id)


func buy(id: String, ledger: PlayerLedgerScript) -> bool:
	last_message = ""
	if not HullCatalogScript.has_hull(id) or owns(id):
		last_message = "ALREADY OWNED" if owns(id) else "UNKNOWN HULL"
		return false
	var hull := HullCatalogScript.get_hull(id)
	if not ledger.spend(int(hull["price"]), String(hull["name"])):
		last_message = "INSUFFICIENT CREDITS"
		return false
	owned[id] = {"grades": {}, "fuel": float(hull["tank"])}
	last_message = "%s PURCHASED" % String(hull["name"]).to_upper()
	return true


func sell(id: String, ledger: PlayerLedgerScript) -> bool:
	last_message = ""
	if not owns(id) or id == active_id:
		last_message = "CANNOT SELL ACTIVE SHIP" if id == active_id else "NOT OWNED"
		return false
	ledger.earn(floori(int(HullCatalogScript.get_hull(id)["price"]) * RESALE), id)
	owned.erase(id)
	return true


## Stores the current ship's state and activates another. "" block reason means allowed.
func switch_to(id: String, current_grades: Dictionary, current_fuel: float, block_reason: String = "") -> bool:
	last_message = block_reason
	if not block_reason.is_empty():
		return false
	if not owns(id) or id == active_id:
		last_message = "NOT AVAILABLE"
		return false
	owned[active_id] = {"grades": current_grades.duplicate(), "fuel": current_fuel}
	active_id = id
	last_message = "%s ACTIVE" % String(get_active()["name"]).to_upper()
	return true


func to_dict() -> Dictionary:
	return {"owned": owned.duplicate(true), "active": active_id}


func from_dict(data: Dictionary) -> void:
	owned = {}
	for id in data.get("owned", {}):
		if not HullCatalogScript.has_hull(id):
			continue
		var grades := {}
		for slot in data["owned"][id]["grades"]:
			grades[slot] = int(data["owned"][id]["grades"][slot])
		owned[id] = {"grades": grades, "fuel": float(data["owned"][id]["fuel"])}
	if owned.is_empty():
		owned["wren"] = {"grades": {}, "fuel": 16.0}
	active_id = String(data.get("active", "wren"))
	if not owns(active_id):
		active_id = owned.keys()[0]
