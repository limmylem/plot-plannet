extends Node
## Moves between the game's screens and closes it. Autoloaded as "App".

const MAIN_MENU: String = "res://ui/main_menu.tscn"
const GAME_WORLD: String = "res://world/game_world.tscn"
const SMOKE_TEST_ARG: String = "--smoke-test"
const WALK_TEST_ARG: String = "--walk-test"
const SMOKE_FRAMES: int = 30
const SMOKE_SECONDS: float = 60.0
const SMOKE_SEED: int = 42

## The seed of the world being played.
var world_seed: int = 0


func _ready() -> void:
	Controls.register()
	if SMOKE_TEST_ARG in OS.get_cmdline_user_args():
		_run_smoke_test()
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(WALK_TEST_ARG):
			var walk: WalkTest = WalkTest.new()
			if "=" in argument:
				walk.minutes = argument.get_slice("=", 1).to_float()
			add_child.call_deferred(walk)


func open_main_menu() -> void:
	_change_scene(MAIN_MENU)


func open_world(new_seed: int) -> void:
	world_seed = new_seed
	_change_scene(GAME_WORLD)


func quit(exit_code: int = 0) -> void:
	get_tree().quit(exit_code)


func _change_scene(path: String) -> void:
	var world: GameWorld = get_tree().current_scene as GameWorld
	if world != null:
		world.close()
		await get_tree().process_frame
	var error: Error = get_tree().change_scene_to_file(path)
	if error != OK:
		push_error("Could not open %s: %s" % [path, error_string(error)])


## Opens every screen, makes a world, digs a hole, then quits. Lets a script
## prove that an exported build works: "Plot Planet" -- --smoke-test
func _run_smoke_test() -> void:
	await _wait_frames()
	var passed: bool = _is_showing(MAIN_MENU)
	open_world(SMOKE_SEED)
	await _wait_frames()
	passed = _is_showing(GAME_WORLD) and await _can_dig() and passed
	open_main_menu()
	await _wait_frames()
	passed = _is_showing(MAIN_MENU) and passed
	print("SMOKE TEST %s" % ("PASSED" if passed else "FAILED"))
	quit(0 if passed else 1)


func _can_dig() -> bool:
	var world: GameWorld = get_tree().current_scene
	var deadline: int = Time.get_ticks_msec() + int(SMOKE_SECONDS * 1000.0)
	while not (world.is_loaded and world.player.is_on_floor()):
		if Time.get_ticks_msec() > deadline:
			return false
		await get_tree().process_frame
	world.player.look_toward(world.player.position + Vector3(1.5, 0, 0))
	return world.player.dig()


func _wait_frames() -> void:
	for i: int in SMOKE_FRAMES:
		await get_tree().process_frame


func _is_showing(path: String) -> bool:
	var scene: Node = get_tree().current_scene
	return scene != null and scene.scene_file_path == path
