class_name AetherTestCase
extends RefCounted
## Base class for headless Godot unit tests in Project Aether.

var _failures: PackedStringArray = PackedStringArray()
var _assertion_count: int = 0


func before_each() -> void:
	pass


func after_each() -> void:
	pass


func reset_failures() -> void:
	_failures.clear()
	_assertion_count = 0


func get_failures() -> PackedStringArray:
	return _failures


func get_assertion_count() -> int:
	return _assertion_count


func has_failures() -> bool:
	return _failures.size() > 0


func pass_test() -> void:
	_assertion_count += 1


func fail(message: String) -> void:
	_failures.append(message)


func assert_true(condition: bool, message: String = "") -> void:
	_assertion_count += 1
	if not condition:
		var detail := "Expected condition to be true"
		if not message.is_empty():
			detail += ": " + message
		fail(detail)


func assert_false(condition: bool, message: String = "") -> void:
	_assertion_count += 1
	if condition:
		var detail := "Expected condition to be false"
		if not message.is_empty():
			detail += ": " + message
		fail(detail)


func assert_eq(actual: Variant, expected: Variant, message: String = "") -> void:
	_assertion_count += 1
	if actual != expected:
		var detail := "Expected <%s> but got <%s>" % [str(expected), str(actual)]
		if not message.is_empty():
			detail += " (" + message + ")"
		fail(detail)


func assert_ne(actual: Variant, unexpected: Variant, message: String = "") -> void:
	_assertion_count += 1
	if actual == unexpected:
		var detail := "Expected value not equal to <%s>" % [str(unexpected)]
		if not message.is_empty():
			detail += " (" + message + ")"
		fail(detail)


func assert_almost_eq(
	actual: float,
	expected: float,
	epsilon: float = 1e-6,
	message: String = ""
) -> void:
	_assertion_count += 1
	var diff := absf(actual - expected)
	if is_nan(diff) or diff > epsilon:
		var detail := "Expected %.12f +/- %.3e, got %.12f (diff=%.3e)" % [
			expected,
			epsilon,
			actual,
			diff
		]
		if not message.is_empty():
			detail += " (" + message + ")"
		fail(detail)


func assert_gt(a: float, b: float, message: String = "") -> void:
	_assertion_count += 1
	if not (a > b):
		var detail := "Expected %s > %s" % [str(a), str(b)]
		if not message.is_empty():
			detail += " (" + message + ")"
		fail(detail)


func assert_lt(a: float, b: float, message: String = "") -> void:
	_assertion_count += 1
	if not (a < b):
		var detail := "Expected %s < %s" % [str(a), str(b)]
		if not message.is_empty():
			detail += " (" + message + ")"
		fail(detail)
