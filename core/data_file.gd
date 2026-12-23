class_name DataFile
extends RefCounted
## Reads the JSON files in data/. Game numbers live there, never in scripts.

## The newest data format this build understands.
const FORMAT: int = 1


## Returns the file's contents, or an empty dictionary if it is missing,
## damaged, or in a format this build can't read.
static func load_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("Data file not found: %s" % path)
		return {}
	var json: JSON = JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		push_error("%s, line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	if not json.data is Dictionary:
		push_error("%s must contain a JSON object" % path)
		return {}
	var result: Dictionary = json.data
	if result.get("format") != FORMAT:
		push_error("%s has format %s, expected %d" % [path, result.get("format"), FORMAT])
		return {}
	return result


## Turns a JSON list of three numbers into a Vector3.
static func to_vector3(value: Array) -> Vector3:
	assert(value.size() == 3, "Expected three numbers")
	return Vector3(value[0], value[1], value[2])
