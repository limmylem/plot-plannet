extends GutTest
## Guards the setup choices the plan fixes in section 2.

const FOLDERS: Array[String] = [
	"data", "core", "net", "world", "plots", "build", "script", "player",
	"life", "business", "skills", "space", "ui", "assets", "tests",
]


func test_every_planned_folder_exists() -> void:
	for folder: String in FOLDERS:
		assert_true(DirAccess.dir_exists_absolute("res://" + folder), folder)


func test_every_data_file_loads() -> void:
	for file: String in DirAccess.get_files_at("res://data"):
		if file.ends_with(".json"):
			assert_false(DataFile.load_dict("res://data/" + file).is_empty(), file)


func test_physics_engine_is_jolt() -> void:
	assert_eq(ProjectSettings.get_setting("physics/3d/physics_engine"), "Jolt Physics")


func test_untyped_code_is_an_error() -> void:
	assert_eq(ProjectSettings.get_setting("debug/gdscript/warnings/untyped_declaration"), 2)
