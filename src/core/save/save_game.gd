class_name SaveGame
extends RefCounted
## Versioned JSON save files.

const VERSION := 1
const DEFAULT_PATH := "user://aether_save.json"


static func write(data: Dictionary, path: String = DEFAULT_PATH) -> bool:
	var payload := data.duplicate(true)
	payload["version"] = VERSION
	# Write beside and rename, so an interrupted save never destroys the previous one.
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload, "\t", true, true))
	file.close()
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(temp), ProjectSettings.globalize_path(path)) == OK


## Parsed save, or {} when missing, corrupt, or from another version.
static func read(path: String = DEFAULT_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return {}
	var data: Dictionary = json.data
	return data if int(data.get("version", 0)) == VERSION else {}
