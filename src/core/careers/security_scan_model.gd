class_name SecurityScanModel
extends RefCounted
## Station security: contraband scan progress driven by the ship's thermal signature.

const CargoHoldScript := preload("res://src/core/careers/cargo_hold.gd")
const CommodityMarketScript := preload("res://src/core/careers/commodity_market.gd")
const PlayerLedgerScript := preload("res://src/core/careers/player_ledger.gd")

const ZONE_M := 6000.0
const RATE_PER_S := 0.1
const SILENT_FACTOR := 0.04
const FINE_FACTOR := 1.5

enum ScanResult { NONE, CLEAN, CAUGHT }

var progress: float = 0.0
var rate_multiplier: float = 1.0
var completed: bool = false
var last_message: String = ""


static func get_signature(heat_percent: float, silent: bool) -> float:
	var s := clampf(heat_percent / 40.0, 0.4, 2.0)
	return s * SILENT_FACTOR if silent else s


## Advances the scan; resolves it once per visit.
func step(
	dt: float,
	in_zone: bool,
	heat_percent: float,
	silent: bool,
	hold: CargoHoldScript,
	ledger: PlayerLedgerScript
) -> int:
	if not in_zone:
		progress = 0.0
		completed = false
		return ScanResult.NONE
	if completed:
		return ScanResult.NONE
	progress = minf(progress + RATE_PER_S * rate_multiplier * get_signature(heat_percent, silent) * maxf(dt, 0.0), 1.0)
	if progress < 1.0:
		return ScanResult.NONE
	completed = true
	var fine := 0
	for row in hold.get_manifest():
		if row[2] or CommodityMarketScript.is_illegal(row[0]):
			fine += ceili(float(CommodityMarketScript.COMMODITIES[row[0]][1]) * row[1] * FINE_FACTOR)
			hold.remove(row[0], row[1], row[2])
	if fine == 0:
		last_message = "SCAN CLEAN"
		return ScanResult.CLEAN
	ledger.add_fine(fine)
	last_message = "CONTRABAND SEIZED: FINE %d" % fine
	return ScanResult.CAUGHT


func get_text() -> String:
	if completed:
		return last_message
	return "SECURITY SCAN %d%%" % roundi(progress * 100.0) if progress > 0.0 else ""
