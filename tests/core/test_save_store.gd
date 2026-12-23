extends GutTest

const FOLDER: String = "user://test_saves/store"


## Stops working after a set number of steps, as if the game had been killed.
class KilledStore:
	extends SaveStore
	var steps_left: int = 1000000

	func _write_file(path: String, bytes: PackedByteArray) -> bool:
		steps_left -= 1
		if steps_left < 0:
			return false
		if steps_left == 0:
			super(path, bytes.slice(0, bytes.size() / 2))
			return false
		return super(path, bytes)

	func _rename(from: String, to: String) -> bool:
		steps_left -= 1
		return steps_left > 0 and super(from, to)


var store: SaveStore


func before_each() -> void:
	_erase(FOLDER)
	store = SaveStore.new(FOLDER, 3)


func after_all() -> void:
	_erase("user://test_saves")


func _erase(path: String) -> void:
	if DirAccess.dir_exists_absolute(path):
		for folder: String in DirAccess.get_directories_at(path):
			_erase(path.path_join(folder))
		for file: String in DirAccess.get_files_at(path):
			DirAccess.remove_absolute(path.path_join(file))
		DirAccess.remove_absolute(path)


func _parts(text: String) -> Dictionary[String, PackedByteArray]:
	return {
		"players": ("players " + text).to_utf8_buffer(), "world": ("world " + text).to_utf8_buffer(),
	}


func _damage(path: String, how: String) -> void:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	match how:
		"deleted":
			DirAccess.remove_absolute(path)
			return
		"cut short":
			bytes = bytes.slice(0, bytes.size() / 2)
		"empty":
			bytes = PackedByteArray()
		"changed":
			bytes[bytes.size() / 2] ^= 0xff
		"zeroed":
			bytes.fill(0)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)


func test_reads_back_what_was_written() -> void:
	assert_eq(store.read(), {})
	assert_true(store.write(_parts("one"), {"seed": "1"}))
	assert_true(store.write(_parts("two"), {"seed": "1"}))
	assert_eq(store.read()["parts"], _parts("two"))
	assert_eq(store.read()["skipped"], 0)


func test_keeps_the_last_three_backups() -> void:
	for i: int in 7:
		store.write(_parts(str(i)), {})
	assert_eq(DirAccess.get_directories_at(FOLDER).size(), 4, "the save and three backups")
	assert_eq(store.read()["parts"], _parts("6"))


func test_any_damage_falls_back_to_the_backup() -> void:
	for file: String in ["players", "world", SaveStore.MANIFEST]:
		for how: String in ["deleted", "cut short", "empty", "changed", "zeroed"]:
			_erase(FOLDER)
			store.write(_parts("good"), {})
			store.write(_parts("newer"), {})
			_damage(FOLDER.path_join("save_000002").path_join(file), how)
			var result: Dictionary = store.read()
			# A changed byte can miss everything that matters in the manifest.
			if result["skipped"] == 0:
				assert_eq(result["parts"], _parts("newer"), "%s %s" % [file, how])
			else:
				assert_eq(result["parts"], _parts("good"), "%s %s" % [file, how])
			if file != SaveStore.MANIFEST:
				assert_eq(result["skipped"], 1, "%s %s" % [file, how])


func test_being_killed_at_any_step_leaves_a_whole_save() -> void:
	for steps: int in range(0, 9):
		_erase(FOLDER)
		for i: int in 4:
			store.write(_parts("old"), {})
		var killed: KilledStore = KilledStore.new(FOLDER, 3)
		killed.steps_left = steps
		var finished: bool = killed.write(_parts("new"), {})
		var found: Dictionary = store.read()
		assert_eq(found["skipped"], 0, "killed at step %d" % steps)
		assert_eq(found["parts"], _parts("new" if finished else "old"), "killed at step %d" % steps)
		assert_true(store.write(_parts("next"), {}), "can save again")
		assert_eq(store.read()["parts"], _parts("next"))
