class_name SrvTurretModel
extends RefCounted
## Roof turret traverse, gunner-monitor gating, and firing. External views may slew it but never fire it.

const CombatLockoutScript := preload("res://src/core/camera/combat_lockout.gd")

const MIN_PITCH_RAD := -PI / 18.0
const MAX_PITCH_RAD := PI / 3.0
const SLEW_RATE_RAD_S := 1.4
const COOLDOWN_S := 0.2

var yaw_rad: float = 0.0
var pitch_rad: float = 0.0
var gunner_active: bool = false
var shots_fired: int = 0
var lockout: CombatLockoutScript = null

var _cooldown_s: float = 0.0


func _init(p_lockout: CombatLockoutScript = null) -> void:
	lockout = p_lockout if p_lockout != null else CombatLockoutScript.new()


func toggle_gunner() -> bool:
	gunner_active = not gunner_active
	return gunner_active


func step(dt: float) -> void:
	_cooldown_s = maxf(_cooldown_s - dt, 0.0)


## Positive yaw turns left, positive pitch raises the barrel.
func slew(yaw_delta_rad: float, pitch_delta_rad: float) -> void:
	yaw_rad = wrapf(yaw_rad + yaw_delta_rad, -PI, PI)
	pitch_rad = clampf(pitch_rad + pitch_delta_rad, MIN_PITCH_RAD, MAX_PITCH_RAD)


func get_basis() -> Basis:
	return Basis(Vector3.UP, yaw_rad) * Basis(Vector3.RIGHT, pitch_rad)


## Aim reticle on the gunner monitor.
func is_reticle_visible() -> bool:
	return gunner_active and lockout.is_combat_reticle_visible()


func try_fire() -> bool:
	if not lockout.try_fire_weapon():
		return false
	if not gunner_active or _cooldown_s > 0.0:
		return false
	_cooldown_s = COOLDOWN_S
	shots_fired += 1
	return true
