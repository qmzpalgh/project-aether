extends "res://tests/test_case.gd"
## Stage 6A: ledger, cargo, markets, smuggling, and outfitting.

const PlayerLedgerScript := preload("res://src/core/careers/player_ledger.gd")
const CargoHoldScript := preload("res://src/core/careers/cargo_hold.gd")
const CommodityMarketScript := preload("res://src/core/careers/commodity_market.gd")
const OutfittingModelScript := preload("res://src/core/careers/outfitting_model.gd")
const SecurityScanModelScript := preload("res://src/core/careers/security_scan_model.gd")


func _black_market(want: bool) -> CommodityMarketScript:
	for k in range(40):
		var m := CommodityMarketScript.create(k)
		if m.has_black_market == want:
			return m
	return null


func test_ledger_bounds_and_vouchers() -> void:
	var l := PlayerLedgerScript.new()
	assert_false(l.spend(l.credits + 1), "cannot overspend")
	assert_false(l.spend(-5), "cannot spend negative")
	l.add_voucher("bounty", 500)
	l.add_voucher("nonsense", 500)
	assert_eq(l.get_voucher_total(), 500)
	var before := l.credits
	assert_eq(l.redeem("bounty"), 500)
	assert_eq(l.redeem("bounty"), 0, "vouchers pay once")
	assert_eq(l.credits, before + 500)
	l.add_fine(l.credits + 100)
	l.pay_fines()
	assert_eq(l.credits, 0)
	assert_eq(l.fines, 100)


func test_cargo_capacity_and_stolen_stacks() -> void:
	var h := CargoHoldScript.new()
	assert_eq(h.add("ferrite", 6), 6)
	assert_eq(h.add("ferrite", 6, true), 2, "only free space is filled")
	assert_eq(h.get_units("ferrite"), 6)
	assert_eq(h.get_units("ferrite", true), 2)
	assert_eq(h.remove("ferrite", 99, true), 2)
	assert_eq(h.get_free(), 2)
	var copy := CargoHoldScript.new()
	copy.set_manifest(h.get_manifest())
	assert_eq(copy.get_units("ferrite"), 6)


func test_prices_are_deterministic_and_vary_by_station() -> void:
	var a := CommodityMarketScript.create(3)
	var b := CommodityMarketScript.create(3)
	var c := CommodityMarketScript.create(4)
	var differs := false
	for id in CommodityMarketScript.COMMODITIES:
		assert_eq(a.get_price(id), b.get_price(id), id)
		differs = differs or a.get_price(id) != c.get_price(id)
		assert_gt(a.get_buy_price(id), a.get_sell_price(id), "spread %s" % id)
	assert_true(differs)


func test_trade_moves_price_and_recovers() -> void:
	var m := CommodityMarketScript.create(3)
	var h := CargoHoldScript.new()
	var l := PlayerLedgerScript.new()
	h.capacity = 32
	var base := m.get_price("machine_tools")
	assert_eq(m.buy("machine_tools", 5, h, l), 5)
	assert_gt(m.get_price("machine_tools"), base, "buying raises the price")
	assert_lt(l.credits, PlayerLedgerScript.START_CREDITS)
	assert_eq(m.sell("machine_tools", 99, h, l), 5)
	assert_almost_eq(m.get_price("machine_tools"), base, 1e-6)
	assert_lt(l.credits, PlayerLedgerScript.START_CREDITS, "a round trip loses the spread")
	m.buy("machine_tools", 5, h, l)
	for _i in range(40):
		m.step(CommodityMarketScript.RECOVERY_S / 4.0)
	assert_almost_eq(m.get_price("machine_tools"), base, base * 1e-3)


func test_arbitrage_between_stations_is_profitable() -> void:
	var best := 0.0
	for id in CommodityMarketScript.COMMODITIES:
		for i in range(12):
			for j in range(12):
				var gain := (
					CommodityMarketScript.create(j).get_sell_price(id)
					- CommodityMarketScript.create(i).get_buy_price(id)
				)
				best = maxf(best, gain)
	assert_gt(best, 200.0, "some route must pay")


func test_category_multiplier_hook() -> void:
	var m := CommodityMarketScript.create(3)
	var base := m.get_price("foodstuffs")
	m.category_multiplier = {"consumer": 1.5}
	assert_almost_eq(m.get_price("foodstuffs"), base * 1.5, 1e-9)


func test_contraband_and_stolen_goods_need_a_black_market() -> void:
	var h := CargoHoldScript.new()
	var l := PlayerLedgerScript.new()
	h.add("neural_spice", 2)
	h.add("ferrite", 2, true)
	var clean := _black_market(false)
	assert_eq(clean.sell("neural_spice", 2, h, l), 0)
	assert_eq(clean.sell("ferrite", 2, h, l, true), 0)
	assert_eq(clean.get_stock("neural_spice"), 0)
	var shady := _black_market(true)
	assert_eq(shady.sell("neural_spice", 2, h, l), 2)
	assert_eq(shady.sell("ferrite", 2, h, l, true), 2)
	assert_eq(h.get_total(), 0)


func test_security_scan_catches_and_silent_running_evades() -> void:
	for silent in [false, true]:
		var scan := SecurityScanModelScript.new()
		var h := CargoHoldScript.new()
		var l := PlayerLedgerScript.new()
		h.add("neural_spice", 3)
		h.add("foodstuffs", 2)
		var result := SecurityScanModelScript.ScanResult.NONE
		for _i in range(60 * 40):
			var r := scan.step(1.0 / 60.0, true, 40.0, silent, h, l)
			if r != SecurityScanModelScript.ScanResult.NONE:
				result = r
		if silent:
			assert_eq(result, SecurityScanModelScript.ScanResult.NONE, "silent running must slip through")
			assert_eq(h.get_units("neural_spice"), 3)
		else:
			assert_eq(result, SecurityScanModelScript.ScanResult.CAUGHT)
			assert_eq(h.get_units("neural_spice"), 0)
			assert_gt(l.fines, 0)
		assert_eq(h.get_units("foodstuffs"), 2, "legal goods stay")


func test_clean_scan_and_zone_reset() -> void:
	var scan := SecurityScanModelScript.new()
	var h := CargoHoldScript.new()
	var l := PlayerLedgerScript.new()
	var result := scan.step(100.0, true, 40.0, false, h, l)
	assert_eq(result, SecurityScanModelScript.ScanResult.CLEAN)
	scan.step(1.0, false, 40.0, false, h, l)
	assert_almost_eq(scan.progress, 0.0, 0.0)


func test_outfitting_buy_sell_and_refusals() -> void:
	var o := OutfittingModelScript.new()
	var l := PlayerLedgerScript.new()
	assert_almost_eq(o.get_value("fsd"), 1.0, 0.0)
	assert_true(o.set_grade("fsd", 2, l))
	assert_almost_eq(o.get_value("fsd"), 1.2, 1e-9)
	assert_eq(l.credits, PlayerLedgerScript.START_CREDITS - 18000)
	assert_false(o.set_grade("shield", 3, l), "cannot afford")
	assert_eq(o.last_message, "INSUFFICIENT CREDITS")
	assert_true(o.set_grade("cargo", 2, l))
	assert_false(o.set_grade("cargo", 1, l, 12), "rack would not hold the cargo")
	var before := l.credits
	assert_true(o.set_grade("fsd", 1, l), "selling back")
	assert_eq(l.credits, before + floori(18000 * 0.9))
	assert_false(o.set_grade("fsd", 1, l), "already fitted")
	assert_false(o.set_grade("warp", 2, l))
