extends "res://tests/test_case.gd"
## Stage 7: JSON save round trip and corruption handling.

const SaveGameScript := preload("res://src/core/save/save_game.gd")
const PATH := "user://test_aether_save.json"


func after_each() -> void:
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


func test_round_trip() -> void:
	assert_true(SaveGameScript.write({"credits": 123, "name": "x", "time": 1.0e6 + 1.0 / 3.0}, PATH))
	var d := SaveGameScript.read(PATH)
	assert_eq(int(d["credits"]), 123)
	assert_eq(float(d["time"]), 1.0e6 + 1.0 / 3.0, "f64 survives")


func test_missing_corrupt_and_foreign_files() -> void:
	assert_eq(SaveGameScript.read("user://does_not_exist.json").size(), 0)
	for text in ["{not json", "[1,2]", "{\"version\": 99}"]:
		var f := FileAccess.open(PATH, FileAccess.WRITE)
		f.store_string(text)
		f.close()
		assert_eq(SaveGameScript.read(PATH).size(), 0, text)
