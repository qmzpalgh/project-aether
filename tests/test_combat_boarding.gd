extends "res://tests/test_case.gd"
## Stage 6C: shields, subsystems, pirate AI, and boarding state.

const ShipCombatModelScript := preload("res://src/core/careers/ship_combat_model.gd")
const PirateAiModelScript := preload("res://src/core/careers/pirate_ai_model.gd")
const BoardingModelScript := preload("res://src/core/careers/boarding_model.gd")
const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const DT := 1.0 / 60.0


func test_shields_absorb_then_hull() -> void:
	var m := ShipCombatModelScript.new()
	assert_almost_eq(m.apply_damage(50.0), 0.0, 1e-9)
	assert_almost_eq(m.shield, 30.0, 1e-9)
	assert_almost_eq(m.apply_damage(40.0), 10.0, 1e-9, "overflow reaches the hull")
	assert_almost_eq(m.hull, 90.0, 1e-9)
	assert_false(m.is_shield_up())


func test_subsystem_fire_disables_without_destroying() -> void:
	var m := ShipCombatModelScript.create_pirate()
	m.shield = 0.0
	var shots := 0
	while not m.is_disabled():
		m.apply_damage(ShipCombatModelScript.PULSE_DAMAGE, "drives")
		shots += 1
	assert_lt(shots, 8)
	assert_false(m.is_destroyed())
	assert_gt(m.get_hull_percent(), 70.0)


func test_shield_regenerates_after_delay_only() -> void:
	var m := ShipCombatModelScript.new()
	m.apply_damage(40.0)
	m.step(ShipCombatModelScript.SHIELD_DELAY_S - 0.1)
	assert_almost_eq(m.shield, 40.0, 1e-9)
	m.step(0.2)
	m.step(10.0)
	assert_gt(m.shield, 50.0)


func test_capacitor_and_fire_rate() -> void:
	var m := ShipCombatModelScript.new()
	assert_true(m.try_shot())
	assert_false(m.try_shot(), "cooldown")
	var shots := 1
	for _i in range(60 * 10):
		m.step(DT, 0)
		if m.try_shot():
			shots += 1
	assert_true(shots >= 37 and shots <= 42, "4 shots/s, got %d in 10 s" % shots)
	m.capacitor = 0.0
	m.step(0.3, 0)
	assert_false(m.try_shot(), "empty capacitor")
	m.step(1.0, 4)
	assert_true(m.try_shot(), "WEP pips recharge")


func test_weapon_arc() -> void:
	assert_true(ShipCombatModelScript.is_in_arc(Vector3.FORWARD, Vector3(0.0, 0.0, -800.0), 9.0))
	assert_false(ShipCombatModelScript.is_in_arc(Vector3.FORWARD, Vector3(0.0, 0.0, -1600.0), 9.0), "range")
	assert_false(ShipCombatModelScript.is_in_arc(Vector3.FORWARD, Vector3(300.0, 0.0, -800.0), 9.0), "angle")


func test_player_hull_floor() -> void:
	var m := ShipCombatModelScript.new()
	m.hull_floor = 5.0
	m.apply_damage(1.0e6)
	assert_almost_eq(m.hull, 5.0, 1e-9)
	assert_false(m.is_destroyed())


func test_pirate_attacks_and_hits_a_stationary_target() -> void:
	var p := PirateAiModelScript.new()
	p.flight.position_d = Vector3dScript.new(0.0, 0.0, -1000.0)
	var damage := 0.0
	for _i in range(60 * 40):
		damage += p.step(DT, Vector3dScript.zero(), false)
	assert_eq(p.get_mode_name(), "ATTACKING")
	assert_gt(damage, 20.0)
	assert_gt(p.flight.position_d.length(), 60.0, "must not ram")


func test_pirate_lurks_until_close() -> void:
	var p := PirateAiModelScript.new()
	p.flight.position_d = Vector3dScript.new(0.0, 0.0, -3000.0)
	p.step(DT, Vector3dScript.zero(), false)
	assert_eq(p.get_mode_name(), "LURKING")
	p.step(DT, Vector3dScript.zero(), true)
	assert_eq(p.get_mode_name(), "ATTACKING", "being shot at provokes it")


func test_pirate_flees_when_hurt() -> void:
	var p := PirateAiModelScript.new()
	p.flight.position_d = Vector3dScript.new(0.0, 0.0, -500.0)
	p.combat.shield = 0.0
	p.combat.hull = 20.0
	for _i in range(60 * 120):
		p.step(DT, Vector3dScript.zero(), true)
	assert_eq(p.get_mode_name(), "GONE")


func test_disabled_pirate_comes_to_rest_and_stops_firing() -> void:
	var p := PirateAiModelScript.new()
	p.flight.position_d = Vector3dScript.new(0.0, 0.0, -400.0)
	p.flight.linear_velocity_sys = Vector3(30.0, 5.0, 0.0)
	p.flight.angular_velocity_body = Vector3(0.4, 0.3, 0.2)
	p.combat.shield = 0.0
	p.combat.apply_damage(200.0 / 3.0, "drives")
	var damage := 0.0
	for _i in range(60 * 12):
		damage += p.step(DT, Vector3dScript.zero(), true)
	assert_true(p.is_boardable())
	assert_almost_eq(damage, 0.0, 0.0)


func test_door_cutting_keeps_progress() -> void:
	var b := BoardingModelScript.new()
	for _i in range(60 * 3):
		b.cut(DT)
		b.step(DT, false)
	assert_eq(b.get_door_name(), "CUTTING")
	b.step(DT, false)
	assert_eq(b.get_door_name(), "SEALED", "interrupted")
	assert_almost_eq(b.cut_progress, 0.5, 0.01)
	var opened := false
	for _i in range(60 * 4):
		opened = b.cut(DT) or opened
	assert_true(opened)
	assert_eq(b.get_door_name(), "OPEN")
	assert_false(b.cut(DT), "already open")


func test_guard_firefight_and_suit() -> void:
	var b := BoardingModelScript.new()
	var hurt := 0.0
	for _i in range(60 * 4):
		hurt += b.step(DT, true)
	assert_almost_eq(hurt, 24.0, 1e-9, "two hits in four seconds")
	var shots := 0
	while not b.is_guard_down() and shots < 10:
		assert_true(b.fire_sidearm(true))
		assert_false(b.fire_sidearm(true), "cooldown")
		b.step(BoardingModelScript.SIDEARM_INTERVAL_S, false)
		shots += 1
	assert_eq(shots, 3)
	assert_almost_eq(b.step(10.0, true), 0.0, 0.0, "a downed guard cannot fire")
	b.step(10.0, false)
	assert_gt(b.suit, 76.0, "suit recovers")


func test_incapacitation_recovers() -> void:
	var b := BoardingModelScript.new()
	b.suit = 5.0
	for _i in range(100):
		b.step(DT, true)
	assert_true(b.is_incapacitated())
	assert_false(b.fire_sidearm(true))
	for _i in range(60 * 4):
		b.step(DT, false)
	assert_false(b.is_incapacitated())
	assert_gt(b.suit, 40.0)


func test_commandeering_needs_everything() -> void:
	var b := BoardingModelScript.new()
	b.core_taken = true
	b.guard_hp = 0.0
	assert_false(b.is_commandeered(), "door still sealed")
	b.cut(100.0)
	assert_true(b.is_commandeered())
