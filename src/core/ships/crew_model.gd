class_name CrewModel
extends RefCounted
## Hirable NPC crewmates: candidates, slots, wages, and role effects.

const PlayerLedgerScript := preload("res://src/core/careers/player_ledger.gd")

const ROLES := ["co_pilot", "gunner", "engineer"]
const ROLE_NAMES := {"co_pilot": "Co-Pilot", "gunner": "Turret Operator", "engineer": "Engineer"}
const FIRST := ["Ari", "Bex", "Cato", "Dunya", "Emre", "Fen", "Ilse", "Joro", "Kesh", "Lio"]
const LAST := ["Vance", "Okoro", "Sato", "Marek", "Duarte", "Holt", "Iyer", "Nakano"]
const CANDIDATES := 4
const WAGE_FRACTION := 0.02
const SPOOL_FACTOR := 0.6
const TURRET_DAMAGE := 5.0
const TURRET_INTERVAL_S := 0.8
const TURRET_RANGE_M := 800.0
const REPAIR_PER_S := 0.03

## Each: {"name", "role", "fee", "id"}.
var hired: Array[Dictionary] = []
var last_message: String = ""
var _turret_s: float = 0.0


static func get_candidates(station_key: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k in range(CANDIDATES):
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([station_key, k, "crew"])
		out.append({
			"id": "%d-%d" % [station_key, k],
			"name": "%s %s" % [FIRST[rng.randi() % FIRST.size()], LAST[rng.randi() % LAST.size()]],
			# The first three candidates always cover every role.
			"role": ROLES[k] if k < 3 else ROLES[rng.randi() % 3],
			"fee": rng.randi_range(20, 60) * 100,
		})
	return out


func has_role(role: String) -> bool:
	for c in hired:
		if c["role"] == role:
			return true
	return false


func is_hired(id: String) -> bool:
	for c in hired:
		if c["id"] == id:
			return true
	return false


func hire(candidate: Dictionary, slots: int, ledger: PlayerLedgerScript) -> bool:
	if is_hired(candidate["id"]):
		last_message = "ALREADY HIRED"
		return false
	if hired.size() >= slots:
		last_message = "NO CREW BERTH"
		return false
	if not ledger.spend(int(candidate["fee"]), "crew"):
		last_message = "INSUFFICIENT CREDITS"
		return false
	hired.append(candidate.duplicate())
	last_message = "%s HIRED" % String(candidate["name"]).to_upper()
	return true


func dismiss(id: String) -> bool:
	for k in range(hired.size()):
		if hired[k]["id"] == id:
			hired.remove_at(k)
			return true
	return false


## Keeps the earliest hires that fit a smaller ship.
func trim(slots: int) -> void:
	while hired.size() > slots:
		hired.pop_back()


func get_wage(candidate: Dictionary) -> int:
	return ceili(int(candidate["fee"]) * WAGE_FRACTION)


## Pays one wage period; unpaid crew leave. Returns how many left.
func pay_wages(ledger: PlayerLedgerScript) -> int:
	var left := 0
	for c in hired.duplicate():
		if not ledger.spend(get_wage(c), "wages"):
			hired.erase(c)
			left += 1
	return left


## Gunner fire this step.
func step_turret(dt: float, target_attacking: bool, distance_m: float, weapons_free: bool) -> float:
	_turret_s = maxf(_turret_s - dt, 0.0)
	if not has_role("gunner") or not target_attacking or not weapons_free or distance_m > TURRET_RANGE_M or _turret_s > 0.0:
		return 0.0
	_turret_s = TURRET_INTERVAL_S
	return TURRET_DAMAGE


func get_spool_factor() -> float:
	return SPOOL_FACTOR if has_role("co_pilot") else 1.0


func to_array() -> Array:
	return hired.duplicate(true)


func from_array(rows: Array) -> void:
	hired = []
	for r in rows:
		if r is Dictionary and ROLES.has(r.get("role", "")):
			hired.append({"id": String(r["id"]), "name": String(r["name"]), "role": String(r["role"]), "fee": int(r["fee"])})
