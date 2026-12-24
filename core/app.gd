extends Node
## Moves between the game's screens and closes it. Autoloaded as "App".

const MAIN_MENU: String = "res://ui/main_menu.tscn"
const GAME_WORLD: String = "res://world/game_world.tscn"
const SMOKE_TEST_ARG: String = "--smoke-test"
const WALK_TEST_ARG: String = "--walk-test"
const BUILD_TEST_ARG: String = "--build-test"
const COOP_TEST_ARG: String = "--coop-test"
const COOP_BOT_ARG: String = "--coop-bot="
const RIDE_TEST_ARG: String = "--ride-test"
const RIDE_BOT_ARG: String = "--ride-bot"
const SMOKE_FRAMES: int = 30
const SMOKE_SECONDS: float = 60.0
const SMOKE_SEED: int = 42
const SMOKE_ROOT: String = "user://smoke_test"

## The world being played.
var world_state: WorldState
## Where it's saved, or "" if it isn't.
var world_folder: String = ""
## Something to tell the player once the world opens.
var world_notice: String = ""
## True if friends may join the next world that opens.
var is_open_to_friends: bool = false
## Something to tell the player when the menu opens.
var menu_notice: String = ""

var _is_changing: bool = false


func _ready() -> void:
	Controls.register()
	get_tree().auto_accept_quit = false
	Net.world_received.connect(_open_joined_world)
	Net.closed.connect(_on_connection_closed)
	if SMOKE_TEST_ARG in OS.get_cmdline_user_args():
		_run_smoke_test()
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(WALK_TEST_ARG):
			var walk: WalkTest = WalkTest.new()
			if "=" in argument:
				walk.minutes = argument.get_slice("=", 1).to_float()
			add_child.call_deferred(walk)
		elif argument == BUILD_TEST_ARG:
			add_child.call_deferred(BuildTest.new())
		elif argument == COOP_TEST_ARG:
			add_child.call_deferred(CoopTest.new())
		elif argument in [RIDE_TEST_ARG, RIDE_BOT_ARG]:
			var ride: RideTest = RideTest.new()
			ride.is_bot = argument == RIDE_BOT_ARG
			add_child.call_deferred(ride)
		elif argument.begins_with(COOP_BOT_ARG):
			var bot: CoopBot = CoopBot.new()
			bot.visit = argument.trim_prefix(COOP_BOT_ARG).to_int()
			add_child.call_deferred(bot)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit()


func open_main_menu() -> void:
	await _change_scene(MAIN_MENU)


## Makes a new world. Without a folder it's never saved, which suits tests.
func open_world(new_seed: int, folder: String = "", is_creative: bool = false) -> void:
	world_state = WorldState.new(new_seed)
	world_state.is_creative = is_creative
	world_folder = folder
	world_notice = ""
	await _change_scene(GAME_WORLD)


## Opens a saved world. Returns what went wrong, or "" if it worked.
func load_world(folder: String) -> String:
	var save: Dictionary = Worlds.store_for(folder).read()
	if save.is_empty():
		return "This world's files are damaged, and so are its backups."
	var state: WorldState = WorldState.decode(save["parts"])
	if state == null:
		return "This world was saved by a newer version of the game."
	world_state = state
	world_folder = folder
	world_notice = ""
	if save["skipped"] > 0:
		world_notice = "The newest save was damaged, so this is the backup from %s." % (
			Worlds.describe_time(save["saved_at"])
		)
	_change_scene(GAME_WORLD)
	return ""


# A friend's world is never saved here. Only the host keeps it.
func _open_joined_world(state: WorldState) -> void:
	world_state = state
	world_folder = ""
	world_notice = ""
	_change_scene(GAME_WORLD)


# The menu shows its own connection problems. This is for losing it while playing.
func _on_connection_closed(reason: String) -> void:
	if get_tree().current_scene is GameWorld:
		menu_notice = reason
		open_main_menu()


## Saves the world if one is open, then closes the game.
func quit(exit_code: int = 0) -> void:
	var world: GameWorld = get_tree().current_scene as GameWorld
	if world == null or world.save_before_leaving():
		Net.stop()
		get_tree().quit(exit_code)


func _change_scene(path: String) -> void:
	if _is_changing:
		return
	var world: GameWorld = get_tree().current_scene as GameWorld
	if world != null:
		if not world.save_before_leaving():
			return
		_is_changing = true
		Net.stop()
		world.close()
		await get_tree().process_frame
		_is_changing = false
	var error: Error = get_tree().change_scene_to_file(path)
	if error != OK:
		push_error("Could not open %s: %s" % [path, error_string(error)])


## Opens every screen, makes a world, digs a hole, builds a block, saves and loads it, then quits.
## Lets a script prove that an exported build works: "Plot Planet" -- --smoke-test
func _run_smoke_test() -> void:
	Worlds.root = SMOKE_ROOT
	SaveStore.remove_folder(SMOKE_ROOT)
	await _wait_frames()
	var passed: bool = _is_showing(MAIN_MENU)
	open_world(SMOKE_SEED, Worlds.new_folder())
	await _wait_frames()
	passed = _is_showing(GAME_WORLD) and await _is_world_ready() and passed
	var hole: Vector3 = Vector3.ZERO
	var before: Dictionary = {}
	if passed:
		var world: GameWorld = get_tree().current_scene
		var bag: Inventory = world_state.player(GameWorld.LOCAL_PLAYER).inventory
		bag.add("stone_pick", 1)
		world.player.look_toward(world.player.position + Vector3(1.5, 0, 0))
		hole = world.player.tools.look_hit().get("position", hole)
		passed = world.player.tools.use().is_empty() and bag.units_used() > 0
		bag.add("wood", 60)
		world.build_tools.set_on(true)
		world.player.look_toward(world.player.position + Vector3(-2.0, 0, 0))
		passed = world.build_tools.click().is_empty() and passed
		world.build_tools.set_on(false)
		before = bag.to_data()
		world.inventory_screen.set_open(true)
	await _wait_frames()
	open_main_menu()
	await _wait_frames()
	passed = _is_showing(MAIN_MENU) and passed
	passed = load_world("world_1").is_empty() and passed
	await _wait_frames()
	passed = _is_showing(GAME_WORLD) and await _is_world_ready() and passed
	if passed:
		var world: GameWorld = get_tree().current_scene
		passed = not world.is_solid(hole + Vector3.DOWN * 0.3)
		passed = passed and world_state.player(GameWorld.LOCAL_PLAYER).inventory.to_data() == before
		passed = passed and world_state.builds.parts.size() == 1
		world_folder = ""
	SaveStore.remove_folder(SMOKE_ROOT)
	print("SMOKE TEST %s" % ("PASSED" if passed else "FAILED"))
	quit(0 if passed else 1)


func _is_world_ready() -> bool:
	var world: GameWorld = get_tree().current_scene
	var deadline: int = Time.get_ticks_msec() + int(SMOKE_SECONDS * 1000.0)
	while not (world.is_loaded and world.player.is_on_floor()):
		if Time.get_ticks_msec() > deadline:
			return false
		await get_tree().process_frame
	return true


func _wait_frames() -> void:
	for i: int in SMOKE_FRAMES:
		await get_tree().process_frame


func _is_showing(path: String) -> bool:
	var scene: Node = get_tree().current_scene
	return scene != null and scene.scene_file_path == path
