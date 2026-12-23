class_name SaveStore
extends RefCounted
## Keeps one world's saves on disk. Every save is a complete new folder, written
## under a temporary name and renamed at the very end. So a save either exists
## whole or not at all, and older ones stay as untouched backups.

const FORMAT: int = 1
const MANIFEST: String = "manifest.json"
const SAVE_PREFIX: String = "save_"
const TEMP_PREFIX: String = "unfinished_"

var folder: String
var backups: int


func _init(p_folder: String, p_backups: int) -> void:
	folder = p_folder
	backups = p_backups


## Writes one save. "info" is shown in the list of worlds.
func write(parts: Dictionary[String, PackedByteArray], info: Dictionary) -> bool:
	_clear_unfinished()
	var numbers: Array[int] = _numbers()
	var number: int = 1 if numbers.is_empty() else numbers[-1] + 1
	var temp: String = folder.path_join("%s%06d" % [TEMP_PREFIX, number])
	if DirAccess.make_dir_recursive_absolute(temp) != OK:
		return false

	var files: Dictionary = {}
	for part: String in parts:
		if not _write_file(temp.path_join(part), parts[part]):
			return false
		files[part] = {"sha256": _hash(parts[part]), "size": parts[part].size()}
	var manifest: Dictionary = {
		"format": FORMAT,
		"saved_at": int(Time.get_unix_time_from_system()),
		"info": info,
		"files": files,
	}
	if not _write_file(temp.path_join(MANIFEST), JSON.stringify(manifest, "\t").to_utf8_buffer()):
		return false
	if not _rename(temp, _path_of(number)):
		return false
	_remove_oldest()
	return true


## Finds the newest save that isn't damaged. Returns {} if there is none, or
## {"parts", "info", "saved_at", "skipped"}, where "skipped" counts damaged saves.
func read() -> Dictionary:
	var numbers: Array[int] = _numbers()
	numbers.reverse()
	var skipped: int = 0
	for number: int in numbers:
		var result: Dictionary = _read_save(number)
		if not result.is_empty():
			result["skipped"] = skipped
			return result
		skipped += 1
	return {}


func has_saves() -> bool:
	return not _numbers().is_empty()


## What the list of worlds needs, without reading everything.
func read_summary() -> Dictionary:
	var numbers: Array[int] = _numbers()
	numbers.reverse()
	for number: int in numbers:
		var manifest: Dictionary = _read_manifest(number)
		if not manifest.is_empty():
			return manifest
	return {}


## Deletes a folder and everything in it.
static func remove_folder(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for folder_name: String in DirAccess.get_directories_at(path):
		remove_folder(path.path_join(folder_name))
	for file: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


func _read_save(number: int) -> Dictionary:
	var manifest: Dictionary = _read_manifest(number)
	if manifest.is_empty():
		return {}
	var parts: Dictionary[String, PackedByteArray] = {}
	for part: String in manifest["files"]:
		var path: String = _path_of(number).path_join(part)
		if not part.is_valid_filename() or not FileAccess.file_exists(path):
			return {}
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
		if _hash(bytes) != manifest["files"][part].get("sha256", ""):
			return {}
		parts[part] = bytes
	return {"parts": parts, "info": manifest["info"], "saved_at": manifest["saved_at"]}


func _read_manifest(number: int) -> Dictionary:
	var path: String = _path_of(number).path_join(MANIFEST)
	if not FileAccess.file_exists(path):
		return {}
	var json: JSON = JSON.new()
	# Checked first, because damaged bytes that aren't text would print errors.
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if bytes.has(0) or json.parse(bytes.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {}
	var manifest: Dictionary = json.data
	if (
		manifest.get("format") != FORMAT
		or not manifest.get("files") is Dictionary
		or not manifest.get("info") is Dictionary
		or not manifest.has("saved_at")
	):
		return {}
	return manifest


# Oldest first.
func _numbers() -> Array[int]:
	var numbers: Array[int] = []
	if DirAccess.dir_exists_absolute(folder):
		for name: String in DirAccess.get_directories_at(folder):
			var digits: String = name.trim_prefix(SAVE_PREFIX)
			if name.begins_with(SAVE_PREFIX) and digits.is_valid_int():
				numbers.append(digits.to_int())
	numbers.sort()
	return numbers


func _path_of(number: int) -> String:
	return folder.path_join("%s%06d" % [SAVE_PREFIX, number])


func _remove_oldest() -> void:
	var numbers: Array[int] = _numbers()
	for number: int in numbers.slice(0, maxi(0, numbers.size() - backups - 1)):
		# Renamed first, so a half-deleted save is never mistaken for a real one.
		var temp: String = folder.path_join("%sold_%06d" % [TEMP_PREFIX, number])
		if _rename(_path_of(number), temp):
			remove_folder(temp)


func _clear_unfinished() -> void:
	if not DirAccess.dir_exists_absolute(folder):
		return
	for name: String in DirAccess.get_directories_at(folder):
		if name.begins_with(TEMP_PREFIX):
			remove_folder(folder.path_join(name))


func _write_file(path: String, bytes: PackedByteArray) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var stored: bool = file.store_buffer(bytes)
	file.close()
	return stored


func _rename(from: String, to: String) -> bool:
	return DirAccess.rename_absolute(from, to) == OK


func _hash(bytes: PackedByteArray) -> String:
	var context: HashingContext = HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	if not bytes.is_empty():
		context.update(bytes)
	return context.finish().hex_encode()
