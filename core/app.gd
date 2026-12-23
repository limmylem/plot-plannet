extends Node
## Moves between the game's screens and closes it. Autoloaded as "App".

const MAIN_MENU: String = "res://ui/main_menu.tscn"
const TEST_WORLD: String = "res://world/test_world.tscn"
const SMOKE_TEST_ARG: String = "--smoke-test"
const SMOKE_FRAMES: int = 30


func _ready() -> void:
	if SMOKE_TEST_ARG in OS.get_cmdline_user_args():
		_run_smoke_test()


func open_main_menu() -> void:
	_change_scene(MAIN_MENU)


func open_test_world() -> void:
	_change_scene(TEST_WORLD)


func quit(exit_code: int = 0) -> void:
	get_tree().quit(exit_code)


func _change_scene(path: String) -> void:
	var error: Error = get_tree().change_scene_to_file(path)
	if error != OK:
		push_error("Could not open %s: %s" % [path, error_string(error)])


## Opens every screen in turn, then quits. Lets a script prove that an exported
## build works: "Plot Planet.exe" -- --smoke-test
func _run_smoke_test() -> void:
	await _wait_frames()
	var passed: bool = _is_showing(MAIN_MENU)
	open_test_world()
	await _wait_frames()
	passed = _is_showing(TEST_WORLD) and passed
	open_main_menu()
	await _wait_frames()
	passed = _is_showing(MAIN_MENU) and passed
	print("SMOKE TEST %s" % ("PASSED" if passed else "FAILED"))
	quit(0 if passed else 1)


func _wait_frames() -> void:
	for i: int in SMOKE_FRAMES:
		await get_tree().process_frame


func _is_showing(path: String) -> bool:
	var scene: Node = get_tree().current_scene
	return scene != null and scene.scene_file_path == path
