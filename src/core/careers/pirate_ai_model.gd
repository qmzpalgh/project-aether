class_name PirateAiModel
extends RefCounted
## Pirate pilot: flies a ShuttleFlightModel in site coordinates against the player's ship.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")
const ShuttleFlightModelScript := preload("res://src/core/flight/shuttle_flight_model.gd")
const ShipCombatModelScript := preload("res://src/core/careers/ship_combat_model.gd")

enum Mode { LURK, ATTACK, FLEE, DISABLED, GONE }

const DETECT_M := 1200.0
const STANDOFF_M := 300.0
const FIRE_RANGE_M := 900.0
const FIRE_CONE_RAD := 0.0873
const FIRE_INTERVAL_S := 0.5
const SHOT_DAMAGE := 4.0
const FLEE_HULL := 0.35
const ESCAPE_M := 6000.0
const REST_TIME_S := 4.0
const HULL_RADIUS_M := 9.0

var mode: int = Mode.LURK
var flight: ShuttleFlightModelScript = null
var combat: ShipCombatModelScript = null
var shots_fired: int = 0
var broke_off: bool = false
var _fire_s: float = 0.0


func _init() -> void:
	flight = ShuttleFlightModelScript.new()
	combat = ShipCombatModelScript.create_pirate()


func get_mode_name() -> String:
	return ["LURKING", "ATTACKING", "FLEEING", "DISABLED", "GONE"][mode]


func break_off() -> void:
	broke_off = true
	if mode == Mode.ATTACK:
		mode = Mode.FLEE


## Advances one step; returns damage fired at the player.
func step(dt: float, player_pos: Vector3dScript, player_hostile: bool) -> float:
	if mode == Mode.GONE:
		return 0.0
	combat.step(dt, 2, mode != Mode.DISABLED)
	if combat.is_disabled():
		mode = Mode.DISABLED
	var to_player := player_pos.to_local_vector3(flight.position_d)
	var dist := to_player.length()
	match mode:
		Mode.LURK:
			if (dist < DETECT_M or player_hostile) and not broke_off:
				mode = Mode.ATTACK
			_fly(dt, Vector3.ZERO, Vector3.ZERO)
		Mode.ATTACK:
			if combat.hull < combat.hull_max * FLEE_HULL:
				mode = Mode.FLEE
			_fly_toward(dt, to_player, clampf((dist - STANDOFF_M) / 200.0, -0.6, 1.0))
			return _try_fire(dt, to_player)
		Mode.FLEE:
			_fly_toward(dt, -to_player, 1.0)
			if dist > ESCAPE_M:
				mode = Mode.GONE
		Mode.DISABLED:
			_coast_to_rest(dt)
	return 0.0


func _try_fire(dt: float, to_player: Vector3) -> float:
	_fire_s = maxf(_fire_s - dt, 0.0)
	var fwd := -flight.orientation.z
	if _fire_s > 0.0 or to_player.length() > FIRE_RANGE_M or fwd.angle_to(to_player) > FIRE_CONE_RAD:
		return 0.0
	_fire_s = FIRE_INTERVAL_S
	shots_fired += 1
	return SHOT_DAMAGE


func _fly_toward(dt: float, direction: Vector3, throttle: float) -> void:
	var d := flight.orientation.inverse() * direction.normalized()
	var ang := Vector3(clampf(d.y * 4.0, -1.0, 1.0), clampf(-d.x * 4.0, -1.0, 1.0), 0.0)
	if d.z > 0.0:
		ang.y = -1.0 if d.x >= 0.0 else 1.0
	_fly(dt, Vector3(0.0, 0.0, -throttle) if d.z < -0.5 else Vector3.ZERO, ang)


func _fly(dt: float, linear: Vector3, angular: Vector3) -> void:
	var c := ShuttleFlightModelScript.FlightControlInput.new()
	c.linear_cmd_body = linear
	c.angular_cmd_body = angular
	flight.step(c, dt)


## A dead ship bleeds its drift through emergency RCS until it is boardable.
func _coast_to_rest(dt: float) -> void:
	var keep := exp(-dt * 8.0 / REST_TIME_S)
	flight.linear_velocity_sys *= keep
	flight.angular_velocity_body *= keep
	if flight.linear_velocity_sys.length() < 0.02:
		flight.linear_velocity_sys = Vector3.ZERO
	if flight.angular_velocity_body.length() < 0.002:
		flight.angular_velocity_body = Vector3.ZERO
	flight.position_d = flight.position_d.add(Vector3dScript.from_vector3(flight.linear_velocity_sys * dt))
	var w := flight.orientation * flight.angular_velocity_body
	if w.length() > 1e-8:
		flight.orientation = (Basis(w.normalized(), w.length() * dt) * flight.orientation).orthonormalized()


func is_boardable() -> bool:
	return (
		mode == Mode.DISABLED
		and flight.linear_velocity_sys == Vector3.ZERO
		and flight.angular_velocity_body == Vector3.ZERO
	)
