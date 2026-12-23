extends GutTest

const TEMP_PATH: String = "user://test_data_file.json"


func after_each() -> void:
	if FileAccess.file_exists(TEMP_PATH):
		DirAccess.remove_absolute(TEMP_PATH)


func _write(text: String) -> void:
	var file: FileAccess = FileAccess.open(TEMP_PATH, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func test_reads_a_valid_file() -> void:
	_write('{"format": 1, "price": 400}')
	assert_eq(DataFile.load_dict(TEMP_PATH).get("price"), 400.0)


func test_missing_file_gives_nothing() -> void:
	assert_eq(DataFile.load_dict("user://no_such_file.json"), {})
	assert_push_error("not found")


func test_broken_json_gives_nothing() -> void:
	_write('{"format": 1, "price": ')
	assert_eq(DataFile.load_dict(TEMP_PATH), {})
	assert_push_error("line")


func test_list_at_top_level_is_refused() -> void:
	_write("[1, 2]")
	assert_eq(DataFile.load_dict(TEMP_PATH), {})
	assert_push_error("JSON object")


func test_missing_and_newer_formats_are_refused() -> void:
	_write('{"price": 400}')
	assert_eq(DataFile.load_dict(TEMP_PATH), {})
	_write('{"format": 2}')
	assert_eq(DataFile.load_dict(TEMP_PATH), {})
	assert_push_error_count(2)


func test_to_vector3() -> void:
	assert_eq(DataFile.to_vector3([1, 2.5, -3]), Vector3(1, 2.5, -3))
