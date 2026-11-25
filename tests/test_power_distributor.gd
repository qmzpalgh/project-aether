extends "res://tests/test_case.gd"

const PowerDistributorScript := preload("res://src/core/systems/power_distributor.gd")

const SYS := PowerDistributorScript.Pool.SYS
const ENG := PowerDistributorScript.Pool.ENG
const WEP := PowerDistributorScript.Pool.WEP


func _sum(p: PowerDistributorScript) -> int:
	return p.get_pips(SYS) + p.get_pips(ENG) + p.get_pips(WEP)


func test_default_pips_and_total_invariant() -> void:
	var p := PowerDistributorScript.new()
	assert_eq(p.pips, [3, 3, 2] as Array[int])
	assert_eq(_sum(p), PowerDistributorScript.TOTAL_PIPS)
	assert_eq(p.get_thrust_multiplier(), 1.0, "Default thrust multiplier is exactly 1.0")
	assert_almost_eq(p.get_pool_fraction(SYS), 0.75)
	assert_almost_eq(p.get_pool_fraction(WEP), 0.5)
	assert_almost_eq(p.get_pip_heat_w(), 240000.0)
	p.add_pip(WEP)
	p.reset_balanced()
	assert_eq(p.pips, [3, 3, 2] as Array[int])


func test_add_pip_donor_rules_and_cap() -> void:
	var p := PowerDistributorScript.new()
	# Largest other pool donates: SYS (3) beats WEP (2).
	assert_true(p.add_pip(ENG))
	assert_eq(p.pips, [2, 4, 2] as Array[int])
	assert_false(p.add_pip(ENG), "Pool cap of 4 rejects further pips")
	assert_eq(p.pips, [2, 4, 2] as Array[int], "Rejected add leaves pips untouched")

	# Tie between SYS and ENG for WEP: (WEP + 1) % 3 == SYS donates first.
	p.reset_balanced()
	assert_true(p.add_pip(WEP))
	assert_eq(p.pips, [2, 3, 3] as Array[int])

	# Tie between ENG and WEP for SYS: (SYS + 1) % 3 == ENG donates first.
	assert_true(p.add_pip(SYS))
	assert_eq(p.pips, [3, 2, 3] as Array[int])

	assert_false(p.add_pip(-1), "Invalid pool rejected")
	assert_false(p.add_pip(3), "Invalid pool rejected")

	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	for _i in range(50):
		p.add_pip(rng.randi_range(0, 2))
		assert_eq(_sum(p), PowerDistributorScript.TOTAL_PIPS)
		for pool in range(3):
			assert_true(p.get_pips(pool) >= 0 and p.get_pips(pool) <= 4)


func test_pool_effects_scale_with_capacity() -> void:
	var p := PowerDistributorScript.new()
	p.pips = [2, 4, 2]
	assert_almost_eq(p.get_thrust_multiplier(), 1.1, 1e-9)
	p.pips = [4, 0, 4]
	assert_almost_eq(p.get_thrust_multiplier(), 0.7, 1e-9)
	assert_almost_eq(p.get_overheat_damage_multiplier(), 0.4, 1e-9, "SYS 4")
	assert_almost_eq(p.get_radiator_boost(), 1.4, 1e-9, "WEP 4")

	p.reset_balanced()
	assert_almost_eq(p.get_overheat_damage_multiplier(), 0.55, 1e-9, "SYS 3")
	assert_almost_eq(p.get_radiator_boost(), 1.2, 1e-9, "WEP 2")
	assert_almost_eq(p.get_tool_recharge_rate(), 4.5, 1e-9)

	p.capacity_factor = 0.5
	assert_almost_eq(p.get_thrust_multiplier(), 0.5, 1e-9)
	assert_almost_eq(p.get_pool_fraction(ENG), 0.375, 1e-9)
	assert_almost_eq(p.get_tool_recharge_rate(), 2.5, 1e-9)

	p.capacity_factor = 0.0
	assert_almost_eq(p.get_thrust_multiplier(), 0.25, 1e-9, "Thrust floor at zero capacity")
	assert_almost_eq(p.get_pip_heat_w(), 0.0)
	assert_almost_eq(p.get_tool_recharge_rate(), 0.5, 1e-9)

	p.capacity_factor = 7.0
	assert_almost_eq(p.capacity_factor, 1.0, 1e-9, "Capacity factor clamps to [0, 1]")


func test_format_pips_string() -> void:
	var p := PowerDistributorScript.new()
	assert_eq(p.format_pips(), "SYS ███░ ENG ███░ WEP ██░░")
	p.pips = [4, 0, 4]
	assert_eq(p.format_pips(), "SYS ████ ENG ░░░░ WEP ████")
