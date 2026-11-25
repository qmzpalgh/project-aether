class_name CommodityMarket
extends RefCounted
## Deterministic per-station commodity prices with supply / demand elasticity and slow recovery.

const CargoHoldScript := preload("res://src/core/careers/cargo_hold.gd")
const PlayerLedgerScript := preload("res://src/core/careers/player_ledger.gd")

## id: [display name, base price, category, illegal]
const COMMODITIES := {
	"water_ice": ["Water Ice", 60, "mineral", false],
	"ferrite": ["Ferrite Ore", 180, "mineral", false],
	"cobaltine": ["Cobaltine", 320, "mineral", false],
	"auralite": ["Auralite", 1150, "mineral", false],
	"lumen_opal": ["Lumen Opal", 4200, "mineral", false],
	"core_diamondoid": ["Core Diamondoid", 9800, "mineral", false],
	"foodstuffs": ["Foodstuffs", 140, "consumer", false],
	"medical_gel": ["Medical Gel", 620, "consumer", false],
	"reactor_parts": ["Reactor Parts", 980, "industrial", false],
	"machine_tools": ["Machine Tools", 430, "industrial", false],
	"survey_drones": ["Survey Drones", 760, "industrial", false],
	"side_arms": ["Side Arms", 1300, "military", false],
	"neural_spice": ["Neural Spice", 2600, "contraband", true],
	"cracked_keys": ["Cracked Access Keys", 3400, "contraband", true],
}
const BUY_SPREAD := 1.06
const ELASTICITY := 0.004
const RECOVERY_S := 3600.0
const BLACK_MARKET_RATE := 0.75
const BASE_STOCK := 120

var station_key: int = 0
var has_black_market: bool = false
## Category multipliers from the local economy (1.0 everywhere without a background simulation).
var category_multiplier: Dictionary = {}
var _factor: Dictionary = {}
var _pressure: Dictionary = {}
var _stock: Dictionary = {}


static func create(p_station_key: int) -> CommodityMarket:
	var m := new()
	m.station_key = p_station_key
	m.has_black_market = hash([p_station_key, "black"]) % 2 == 0
	for id in COMMODITIES:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([p_station_key, id, "price"])
		m._factor[id] = rng.randf_range(0.75, 1.3)
		m._pressure[id] = 0.0
		m._stock[id] = 0 if COMMODITIES[id][3] and not m.has_black_market else rng.randi_range(BASE_STOCK / 3, BASE_STOCK)
	return m


static func is_illegal(id: String) -> bool:
	return COMMODITIES[id][3]


static func get_display_name(id: String) -> String:
	return COMMODITIES[id][0]


func get_stock(id: String) -> int:
	return int(_stock[id])


## Current mid price.
func get_price(id: String) -> float:
	return (
		float(COMMODITIES[id][1]) * float(_factor[id])
		* float(category_multiplier.get(COMMODITIES[id][2], 1.0))
		* exp(float(_pressure[id]))
	)


func get_buy_price(id: String) -> int:
	return ceili(get_price(id) * BUY_SPREAD)


func get_sell_price(id: String, stolen: bool = false) -> int:
	var price := get_price(id)
	if stolen or is_illegal(id):
		return floori(price * BLACK_MARKET_RATE) if has_black_market else 0
	return floori(price)


func can_sell(id: String, stolen: bool = false) -> bool:
	return get_sell_price(id, stolen) > 0


## Buys up to `units` and returns how many were bought.
func buy(id: String, units: int, hold: CargoHoldScript, ledger: PlayerLedgerScript) -> int:
	var bought := 0
	for _i in range(units):
		if get_stock(id) <= 0 or hold.get_free() <= 0 or not ledger.spend(get_buy_price(id), id):
			break
		hold.add(id, 1)
		_stock[id] -= 1
		_pressure[id] += ELASTICITY
		bought += 1
	return bought


func sell(
	id: String, units: int, hold: CargoHoldScript, ledger: PlayerLedgerScript, stolen: bool = false
) -> int:
	var sold := 0
	for _i in range(units):
		var price := get_sell_price(id, stolen)
		if price <= 0 or hold.remove(id, 1, stolen) == 0:
			break
		ledger.earn(price, id)
		_stock[id] += 1
		_pressure[id] -= ELASTICITY
		sold += 1
	return sold


## Prices relax toward their baseline.
func step(dt: float) -> void:
	var keep := exp(-maxf(dt, 0.0) / RECOVERY_S)
	for id in _pressure:
		_pressure[id] *= keep
