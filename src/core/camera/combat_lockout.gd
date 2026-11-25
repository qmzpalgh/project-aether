class_name CombatLockout
extends RefCounted
## Pure headless combat lockout state gate for Vanity Camera, Docked Safe Zone, and Unseated states.
##
## Tracks active lockout reason bitflags and gates target locks, weapon firing,
## and combat reticle visibility.

enum LockoutReason { NONE = 0, VANITY_CAMERA_ACTIVE = 1, DOCKED_SAFE_ZONE = 2, NOT_SEATED = 4 }

var active_reasons: int = LockoutReason.NONE
var target_lock_id: String = ""
var last_blocked_action: String = ""


func set_reason_active(reason: int, active: bool) -> void:
	if active:
		active_reasons |= reason
	else:
		active_reasons &= ~reason
	if is_locked_out():
		target_lock_id = ""


func set_vanity_camera_active(active: bool) -> void:
	set_reason_active(LockoutReason.VANITY_CAMERA_ACTIVE, active)


func set_docked_safe_zone(docked: bool) -> void:
	set_reason_active(LockoutReason.DOCKED_SAFE_ZONE, docked)


func set_pilot_seated(seated: bool) -> void:
	set_reason_active(LockoutReason.NOT_SEATED, not seated)


func is_locked_out() -> bool:
	return active_reasons != LockoutReason.NONE


func is_vanity_lockout_active() -> bool:
	return (active_reasons & LockoutReason.VANITY_CAMERA_ACTIVE) != 0


func is_combat_reticle_visible() -> bool:
	return not is_locked_out()


func can_lock_targets() -> bool:
	return not is_locked_out()


func can_fire_weapons() -> bool:
	return not is_locked_out()


func try_acquire_target_lock(target_id: String) -> bool:
	if is_locked_out():
		last_blocked_action = "TARGET_LOCK"
		target_lock_id = ""
		return false
	last_blocked_action = ""
	target_lock_id = target_id
	return true


func try_fire_weapon() -> bool:
	if is_locked_out():
		last_blocked_action = "FIRE_PRIMARY"
		return false
	last_blocked_action = ""
	return true


func get_lockout_status_text() -> String:
	if not is_locked_out():
		return "COMBAT: ARMED"
	var tags := PackedStringArray()
	if (active_reasons & LockoutReason.VANITY_CAMERA_ACTIVE) != 0:
		tags.append("VANITY_CAM")
	if (active_reasons & LockoutReason.DOCKED_SAFE_ZONE) != 0:
		tags.append("DOCKED_SAFE")
	if (active_reasons & LockoutReason.NOT_SEATED) != 0:
		tags.append("UNSEATED")
	if tags.is_empty():
		tags.append("LOCKED")
	return "COMBAT LOCKOUT (%s)" % ", ".join(tags)
