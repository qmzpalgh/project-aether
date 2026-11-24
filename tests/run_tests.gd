extends SceneTree
## Lightweight headless SceneTree test runner for Project Aether.
##
## Usage:
##   godot --headless --path . -s res://tests/run_tests.gd
##   godot --headless --path . -s res://tests/run_tests.gd -- --filter=vector3d

const TESTS_ROOT := "res://tests"
const EXCLUDED_FILES := ["run_tests.gd", "test_case.gd"]


class _ErrorCaptureLogger extends Logger:
	var errors: PackedStringArray = PackedStringArray()

	func _log_error(
		function: String,
		file: String,
		line: int,
		code: String,
		rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type == Logger.ERROR_TYPE_WARNING:
			return
		var msg := rationale if not rationale.is_empty() else code
		errors.append("%s (%s:%d in %s)" % [msg, file, line, function])


func _init() -> void:
	var error_logger := _ErrorCaptureLogger.new()
	OS.add_logger(error_logger)

	var filter := _parse_filter(OS.get_cmdline_user_args())
	var test_files := _collect_test_files(TESTS_ROOT)

	var passed := 0
	var failed := 0
	var total := 0
	var load_errors := 0

	for path in test_files:
		error_logger.errors.clear()
		var loaded := load(path)
		if not error_logger.errors.is_empty() or loaded == null or not (loaded is GDScript):
			load_errors += 1
			printerr("[ERROR] Failed to load test script: %s" % path)
			for err_msg in error_logger.errors:
				printerr("  - %s" % err_msg)
			continue

		var script := loaded as GDScript
		if not script.can_instantiate():
			load_errors += 1
			printerr("[ERROR] Cannot instantiate test script: %s" % path)
			continue

		var instance: Object = script.new()
		if not (instance.has_method("reset_failures") and instance.has_method("get_failures")):
			load_errors += 1
			printerr("[ERROR] Test script must extend AetherTestCase: %s" % path)
			continue

		var method_names := _collect_test_methods(instance)
		for method_name in method_names:
			var full_id := "%s::%s" % [path, method_name]
			if not filter.is_empty() and not full_id.contains(filter):
				continue

			total += 1
			error_logger.errors.clear()
			if instance.has_method("before_each"):
				instance.call("before_each")
			instance.call("reset_failures")
			instance.call(method_name)
			if instance.has_method("after_each"):
				instance.call("after_each")

			var failures: PackedStringArray = instance.call("get_failures")
			var combined_failures := PackedStringArray()
			for failure_msg in failures:
				combined_failures.append(failure_msg)
			for captured_err in error_logger.errors:
				combined_failures.append("Engine/Script error: %s" % captured_err)
			if (
				combined_failures.is_empty()
				and instance.has_method("get_assertion_count")
				and int(instance.call("get_assertion_count")) == 0
			):
				combined_failures.append("Test executed 0 assertions (or aborted before asserting)")

			if combined_failures.is_empty():
				passed += 1
				print("[PASS] %s" % full_id)
			else:
				failed += 1
				print("[FAIL] %s" % full_id)
				for failure_msg in combined_failures:
					print("  - %s" % failure_msg)

	print("Tests finished: %d passed, %d failed, %d total" % [passed, failed, total])

	var exit_code := 0
	if load_errors > 0 or failed > 0 or total == 0:
		if total == 0 and load_errors == 0:
			printerr("[ERROR] No tests executed (filter='%s')." % filter)
		exit_code = 1

	OS.remove_logger(error_logger)
	quit(exit_code)


func _parse_filter(user_args: PackedStringArray) -> String:
	for i in range(user_args.size()):
		var arg := user_args[i]
		if arg.begins_with("--filter="):
			return arg.substr("--filter=".length())
		if arg == "--filter" and i + 1 < user_args.size():
			return user_args[i + 1]
	return ""


func _collect_test_files(dir_path: String) -> PackedStringArray:
	var results := PackedStringArray()
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return results

	var subdirs: Array[String] = []
	var files: Array[String] = []

	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		if not entry.begins_with("."):
			if dir.current_is_dir():
				subdirs.append(entry)
			elif entry.begins_with("test_") and entry.ends_with(".gd") and not EXCLUDED_FILES.has(entry):
				files.append(entry)
		entry = dir.get_next()
	dir.list_dir_end()

	files.sort()
	subdirs.sort()

	for file_name in files:
		results.append("%s/%s" % [dir_path, file_name])

	for subdir_name in subdirs:
		var child_results := _collect_test_files("%s/%s" % [dir_path, subdir_name])
		for child_path in child_results:
			results.append(child_path)

	return results


func _collect_test_methods(instance: Object) -> Array[String]:
	var methods: Array[String] = []
	for method_info in instance.get_method_list():
		var mname := String(method_info["name"])
		if mname.begins_with("test_"):
			methods.append(mname)
	methods.sort()
	return methods
