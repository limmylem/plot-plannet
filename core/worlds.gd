class_name Worlds
extends RefCounted
## The list of saved worlds.

const SETTINGS_PATH: String = "res://data/saving.json"

## Tests point this somewhere else, so they never touch real saves.
static var root: String = "user://worlds"


static func store_for(folder: String) -> SaveStore:
	return SaveStore.new(root.path_join(folder), DataFile.load_dict(SETTINGS_PATH)["backups"])


## An unused folder name for a new world.
static func new_folder() -> String:
	var number: int = 1
	while DirAccess.dir_exists_absolute(root.path_join("world_%d" % number)):
		number += 1
	return "world_%d" % number


## Every saved world, last played first: {"folder", "name", "seed", "saved_at"}.
## If every save of a world is damaged, its "saved_at" is 0.
static func list() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(root):
		return result
	for folder: String in DirAccess.get_directories_at(root):
		var store: SaveStore = store_for(folder)
		var summary: Dictionary = store.read_summary()
		if summary.is_empty() and store.has_saves():
			summary = {"info": {}, "saved_at": 0}
		if not summary.is_empty():
			result.append({
				"folder": folder,
				"name": folder.capitalize(),
				"seed": summary["info"].get("seed", "?"),
				"saved_at": int(summary["saved_at"]),
			})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["saved_at"] > b["saved_at"])
	return result


## A moment in the player's own time zone, like "2026-05-04 18:30".
static func describe_time(unix_time: int) -> String:
	var zone_seconds: int = int(Time.get_time_zone_from_system()["bias"]) * 60
	return Time.get_datetime_string_from_unix_time(unix_time + zone_seconds, true).left(16)
