class_name PlayerLedger
extends RefCounted
## Credits, unredeemed vouchers, and fines.

const START_CREDITS := 25000
const VOUCHER_KINDS := ["bounty", "exploration", "exobiology"]

var credits: int = START_CREDITS
var vouchers: Dictionary = {"bounty": 0, "exploration": 0, "exobiology": 0}
var fines: int = 0
var history: PackedStringArray = PackedStringArray()


func earn(amount: int, note: String = "") -> void:
	if amount <= 0:
		return
	credits += amount
	_log("+%d %s" % [amount, note])


func spend(amount: int, note: String = "") -> bool:
	if amount < 0 or amount > credits:
		return false
	credits -= amount
	_log("-%d %s" % [amount, note])
	return true


func add_voucher(kind: String, amount: int) -> void:
	if vouchers.has(kind) and amount > 0:
		vouchers[kind] += amount


func get_voucher_total() -> int:
	var total := 0
	for kind in vouchers:
		total += int(vouchers[kind])
	return total


## Cashes one voucher kind at a station contact and returns the payout.
func redeem(kind: String) -> int:
	var amount := int(vouchers.get(kind, 0))
	if amount > 0:
		vouchers[kind] = 0
		earn(amount, "%s voucher" % kind)
	return amount


func add_fine(amount: int) -> void:
	fines += maxi(amount, 0)


## Pays as much of the outstanding fine as credits allow.
func pay_fines() -> int:
	var paid := mini(fines, credits)
	if paid > 0:
		spend(paid, "fines")
		fines -= paid
	return paid


func _log(text: String) -> void:
	history.append(text)
	if history.size() > 20:
		history.remove_at(0)
