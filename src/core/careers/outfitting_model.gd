class_name OutfittingModel
extends RefCounted
## Module slots, grades, trade-in, and the ship statistics they grant.

const PlayerLedgerScript := preload("res://src/core/careers/player_ledger.gd")

## slot: [display name, [grade prices], [grade values]]
const SLOTS := {
	"fsd": ["Frame-Shift Drive", [0, 18000, 62000], [1.0, 1.2, 1.4]],
	"scoop": ["Fuel Scoop", [0, 6000, 21000], [1.0, 1.5, 2.2]],
	"shield": ["Shield Generator", [0, 9000, 34000], [80.0, 120.0, 180.0]],
	"cargo": ["Cargo Rack", [0, 4000, 15000], [8.0, 16.0, 32.0]],
	"laser": ["Pulse Laser", [0, 8000, 30000], [1.0, 1.35, 1.8]],
	"mining_laser": ["Mining Laser", [0, 5000, 17000], [1.0, 1.5, 2.2]],
	"refinery": ["Refinery", [0, 5000, 16000], [4.0, 6.0, 10.0]],
	"limpets": ["Limpet Controller", [0, 3000, 12000], [2.0, 3.0, 5.0]],
}
const SLOT_ORDER := ["fsd", "scoop", "shield", "cargo", "laser", "mining_laser", "refinery", "limpets"]
const RESALE := 0.9
const MAX_GRADE := 3
## Refinery seconds per tonne by grade (its value row is the display throughput index).
const REFINE_SECONDS := [10.0, 6.0, 4.0]

signal changed(slot: String, grade: int)

var grades: Dictionary = {}
var last_message: String = ""


func _init() -> void:
	for slot in SLOT_ORDER:
		grades[slot] = 1


func get_grade(slot: String) -> int:
	return int(grades[slot])


func get_value(slot: String) -> float:
	return float(SLOTS[slot][2][get_grade(slot) - 1])


func get_refine_time_s() -> float:
	return REFINE_SECONDS[get_grade("refinery") - 1]


func get_price(slot: String, grade: int) -> int:
	return int(SLOTS[slot][1][grade - 1])


func get_resale(slot: String) -> int:
	return floori(get_price(slot, get_grade(slot)) * RESALE)


## Net cost of moving a slot to a grade (negative = refund).
func get_net_cost(slot: String, grade: int) -> int:
	return get_price(slot, grade) - get_resale(slot)


func describe(slot: String, grade: int = -1) -> String:
	var g := get_grade(slot) if grade < 0 else grade
	return "%s %s" % [SLOTS[slot][0], ["", "I", "II", "III"][g]]


## Swaps a module, trading the old one in. `cargo_used` protects an undersized rack.
func set_grade(slot: String, grade: int, ledger: PlayerLedgerScript, cargo_used: int = 0) -> bool:
	last_message = ""
	if not SLOTS.has(slot) or grade < 1 or grade > MAX_GRADE or grade == get_grade(slot):
		last_message = "NOT AVAILABLE"
		return false
	if slot == "cargo" and cargo_used > int(SLOTS[slot][2][grade - 1]):
		last_message = "UNLOAD CARGO FIRST"
		return false
	var net := get_net_cost(slot, grade)
	if net > 0 and not ledger.spend(net, slot):
		last_message = "INSUFFICIENT CREDITS"
		return false
	if net < 0:
		ledger.earn(-net, slot)
	grades[slot] = grade
	last_message = "%s FITTED" % describe(slot).to_upper()
	changed.emit(slot, grade)
	return true
