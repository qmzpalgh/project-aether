class_name LimpetModel
extends RefCounted
## One autonomous utility drone in site-local coordinates (metres, f64 origin handled by the caller).

const Vector3dScript := preload("res://src/core/math/vector3d.gd")

enum Kind { PROSPECTOR, COLLECTOR, HATCH_BREAKER }
enum State { OUTBOUND, ATTACHED, RETURNING, IDLE, EXPIRED }
enum LimpetEvent { NONE, REACHED_TARGET, DELIVERED, FINISHED }

const SPEEDS := [100.0, 60.0, 50.0]
const LIFETIME_S := 300.0
const HATCH_TIME_S := 5.0
const REACH_M := 3.0

var kind: int = Kind.PROSPECTOR
var state: int = State.OUTBOUND
var position_d: Vector3dScript = null
## Caller-managed id of the asteroid / fragment / ship being serviced.
var target_id: int = -1
var carrying: int = -1
var age_s: float = 0.0
var work_s: float = 0.0


func _init(p_kind: int = Kind.PROSPECTOR, p_pos: Vector3dScript = null) -> void:
	kind = p_kind
	position_d = p_pos if p_pos != null else Vector3dScript.zero()


func get_kind_name() -> String:
	return ["PROSPECTOR", "COLLECTOR", "HATCH BREAKER"][kind]


func is_active() -> bool:
	return state != State.EXPIRED


func expire() -> void:
	state = State.EXPIRED
	carrying = -1


## Advances toward `goal` (target or ship). `reach_m` is the goal's contact radius.
func step(dt: float, goal: Vector3dScript, reach_m: float = REACH_M) -> int:
	if state == State.EXPIRED or dt <= 0.0:
		return LimpetEvent.NONE
	age_s += dt
	if age_s >= LIFETIME_S:
		expire()
		return LimpetEvent.FINISHED
	if state == State.IDLE or goal == null:
		return LimpetEvent.NONE
	if state == State.ATTACHED:
		work_s += dt
		if kind == Kind.HATCH_BREAKER and work_s >= HATCH_TIME_S:
			expire()
			return LimpetEvent.FINISHED
		return LimpetEvent.NONE
	var to_goal := goal.sub(position_d)
	var dist := to_goal.length()
	var travel := float(SPEEDS[kind]) * dt
	if dist > reach_m + travel:
		position_d = position_d.add(to_goal.mul_scalar(travel / dist))
		return LimpetEvent.NONE
	if dist > reach_m:
		position_d = position_d.add(to_goal.mul_scalar((dist - reach_m) / dist))
	if state == State.OUTBOUND:
		if kind == Kind.COLLECTOR:
			state = State.RETURNING
			carrying = target_id
		elif kind == Kind.PROSPECTOR:
			expire()
		else:
			state = State.ATTACHED
			work_s = 0.0
		return LimpetEvent.REACHED_TARGET
	state = State.IDLE
	return LimpetEvent.DELIVERED


## Collector: assigns the next fragment.
func assign(p_target: int) -> void:
	target_id = p_target
	carrying = -1
	state = State.OUTBOUND
