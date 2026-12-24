class_name CoopTest
extends Node
## Hosts a world, starts a second copy of the game that joins it, and checks that
## both see the same things. Run it with: "Plot Planet" -- --coop-test

const ROOT: String = "user://coop_test"
const STEP_SECONDS: float = 100.0

var _world: GameWorld
var _said: Dictionary[String, String] = {}
var _failures: PackedStringArray = []
var _checks: int = 0
var _bot: int = -1
var _plot: Vector2i


func _ready() -> void:
	Worlds.root = ROOT
	SaveStore.remove_folder(ROOT)
	Net.port = Net.data["test_port"]
	App.is_open_to_friends = true
	App.open_world(App.SMOKE_SEED, "world_1")
	await get_tree().create_timer(0.5).timeout
	_world = get_tree().current_scene
	if not _world.is_loaded:
		await _world.loaded
	_world.chat_said.connect(_hear)
	await _change_the_world()
	_claim_next_door()

	var ground: String = ground_fingerprint(_world)
	var plants: String = plants_fingerprint(_world)
	var builds: String = builds_fingerprint(_world)
	_start_bot(1)
	_check(await _until(_has_result), "the second player finished")
	_check(_said.get("RESULT", "") == "ok", "second player: %s" % _said.get("RESULT", "silent"))
	_check(_said.get("GROUND", "") == ground, "sees ground dug before joining")
	_check(_said.get("PLANTS", "") == plants, "sees plants picked before joining")
	_check(_said.get("BUILDS", "") == builds, "sees what was built before joining")
	_check(_world.state.builds.loose.size() == 1, "their cut let the platform fall")
	_check(_said.get("AFTER", "") == builds_fingerprint(_world, false), "both agree on the builds after it")
	var hole: Vector3 = str_to_var(_said.get("DUG", "Vector3(0, 0, 0)"))
	_check(not _world.is_solid(hole), "the host sees the other player's hole")
	var bag: Inventory = _other_player().inventory
	var kept: String = JSON.stringify(bag.materials)
	_check(_said.get("BAG", "") == kept, "both agree on the bag")
	_check(bag.count_of("gold") == 0, "no free gold")
	var chest: Device = _world.state.builds.devices[machine_in(_world, "chest")]
	_check(chest.store.count_of("stone") == 7, "the chest has what the other player put in")
	_check(_world.host.machines.total["used"] > 1.0, "their cranking gave the lamp power")
	_check(_other_player().money == 97500, "both agree on the money")
	_check(_world.state.player(GameWorld.LOCAL_PLAYER).money == 100500, "the host was paid for the blueprint")
	_check(_world.state.library.sites.is_empty(), "the other player's blueprint was built")
	_check(_world.state.land.owner_of(_plot) == GameWorld.LOCAL_PLAYER, "the plot is still the host's")
	_check(await _until(func() -> bool: return Net.peers.is_empty()), "the host notices them leave")

	# Changes made while they are away, and a save and load in between.
	var at: Vector3 = _other_player().position
	_dig(Vector3(2.5, -0.8, 1.0))
	_check(_build(_away(3.0) + Vector3(0, 0.4, 0), Vector3.ONE).is_empty(), "the host builds while they are away")
	_check(_world.save_before_leaving(), "saves with a friend's things in it")
	var saved: WorldState = WorldState.decode(Worlds.store_for("world_1").read()["parts"])
	_check(saved.players.size() == 2, "both players are in the save")
	_said.clear()
	ground = ground_fingerprint(_world)
	builds = builds_fingerprint(_world)
	_start_bot(2)
	_check(await _until(_has_result), "they came back")
	_check(_said.get("RESULT", "") == "ok", "second visit: %s" % _said.get("RESULT", "silent"))
	_check(_said.get("BAG", "") == kept, "their things were kept")
	var back: Vector3 = str_to_var(_said.get("AT", "Vector3(0, 0, 0)"))
	_check(back.distance_to(at) < 1.0, "they are where they left")
	_check(_said.get("GROUND", "") == ground, "sees what changed while away")
	_check(_said.get("BUILDS", "") == builds, "sees what was built while away")
	_finish()


## Ground around the start, as text that's the same only if every voxel is.
static func ground_fingerprint(world: GameWorld) -> String:
	var corner: Vector3i = Vector3i(world.gen.find_start().floor()) - Vector3i.ONE * 8
	var values: PackedInt32Array = []
	var ground: VoxelBuffer = world.copy_ground(corner, 16)
	for i: int in 4096:
		@warning_ignore("integer_division")
		var cell: Vector3i = Vector3i(i % 16, (i / 16) % 16, i / 256)
		values.append(ground.get_voxel(cell.x, cell.y, cell.z, VoxelBuffer.CHANNEL_SDF))
	return str(hash(values))


## Every part and what has come loose. What it's welded to only counts right after
## joining, because later on just the host keeps track of that.
static func builds_fingerprint(world: GameWorld, has_welds: bool = true) -> String:
	var lines: PackedStringArray = []
	var builds: BuildState = world.state.builds
	for id: int in builds.parts:
		if not has_welds:
			lines.append(var_to_str(builds.parts[id]))
			continue
		var welds: Array = Array(builds.welds[id])
		welds.sort()
		lines.append("%s %s %s" % [var_to_str(builds.parts[id]), welds, builds.grounded.has(id)])
	for number: int in builds.loose:
		for part: Dictionary in builds.loose[number]["parts"]:
			lines.append("%d %s" % [number, var_to_str(part)])
	for id: int in builds.devices:
		# Without what changes all the time.
		var data: Dictionary = builds.devices[id].to_data()
		for key: String in ["power", "network", "wound", "progress", "value"]:
			data.erase(key)
		lines.append("%d %s" % [id, var_to_str(data)])
	for number: int in builds.cables:
		lines.append("%d %s" % [number, var_to_str(builds.cables[number])])
	lines.sort()
	return "%d of them, %d" % [lines.size(), hash("\n".join(lines))]


static func plants_fingerprint(world: GameWorld) -> String:
	var ids: PackedInt32Array = []
	for plant: WorldGen.Plant in world.plants.standing_in(world.gen.chunk_at(world.gen.find_start())):
		ids.append(plant.id)
	return "%d of them, %d" % [ids.size(), hash(ids)]


func _change_the_world() -> void:
	var bag: Inventory = _world.state.player(GameWorld.LOCAL_PLAYER).inventory
	bag.add("stone_pick", 1)
	bag.add("stone", 40)
	_dig(Vector3(2.0, -0.4, 0.0))
	var chunk: Vector2i = _world.gen.chunk_at(_world.player.position)
	var plants: Array[WorldGen.Plant] = _world.plants.standing_in(chunk)
	_world.state.mark_gathered(chunk, plants[0].id, _world.state.minutes)
	_world.state.mark_gathered(chunk, plants[-1].id, _world.state.minutes)
	bag.remove("stone", bag.count_of("stone") - 40)
	_world.ask("drop_material", ["stone", 40])
	_world.ask("drop_slot", [0])
	# A platform on one leg, away from where the others walk.
	bag.add("wood", 200)
	_check(_build(_away(6.0) + Vector3(0, 1.4, 0), Vector3(0.25, 3, 0.25)).is_empty(), "builds a leg")
	await get_tree().create_timer(0.3).timeout
	var refusal: String = _build(_away(6.0) + Vector3(0, 3.0, 0), Vector3(2, 0.2, 2))
	_check(refusal.is_empty(), "builds a platform %s" % refusal)
	await get_tree().create_timer(1.5).timeout
	_set_up_machines()


# A lamp and a crank on a small floor, joined with a cable, a chest and a bench.
func _set_up_machines() -> void:
	var bag: Inventory = _world.state.player(GameWorld.LOCAL_PLAYER).inventory
	bag.add("wood", 200)
	_check(_build(_away(-3.0) + Vector3(0, 0.3, 0), Vector3(3, 1, 3)).is_empty(), "builds a floor")
	var floor_at: Vector3 = _world.state.builds.parts[_world.state.builds.parts.keys()[-1]]["pos"]
	var places: Dictionary[String, Vector3] = {
		"hand_crank": Vector3(-1, 0, -1), "lamp": Vector3(1, 0, -1), "chest": Vector3(-0.8, 0, 1),
		"workbench": Vector3(0.7, 0, 0.6),
	}
	for item: String in places:
		var size: Vector3 = DataFile.to_vector3(Device.info_of(item)["size"])
		_world.host._ready_at.clear()
		bag.add(item, 1)
		var reason: String = _world.host.handle(GameWorld.LOCAL_PLAYER, "build", [[], [{
			"shape": Parts.DEVICE, "mat": item, "size": size, "rot": Quaternion.IDENTITY, "color": 0,
			"pos": floor_at + places[item] + Vector3.UP * (0.5 + size.y / 2.0), "finish": "matte",
		}]])
		_check(reason.is_empty(), "places a %s %s" % [item, reason])
	_share_designs(floor_at)
	bag.add("copper_wire", 10)
	_world.host._ready_at.clear()
	var refusal: String = _world.host.handle(
		GameWorld.LOCAL_PLAYER, "cable", [machine_in(_world, "hand_crank"), machine_in(_world, "lamp")]
	)
	_check(refusal.is_empty(), "joins them with a cable %s" % refusal)


# A chair and a sign with a picture on the floor, a bag on the host's back, and a
# blueprint for sale.
func _share_designs(floor_at: Vector3) -> void:
	var me: String = GameWorld.LOCAL_PLAYER
	var bag: Inventory = _world.state.player(me).inventory
	var pixels: PackedByteArray = []
	pixels.resize(Pictures.PIXELS)
	Pictures.write(pixels, Vector2i(20, 90), "Hello", 60, 23)
	_check(_world.host.handle(me, "picture", [Pictures.pack(pixels)]).is_empty(), "paints a picture")
	for id: String in ["chair", "backpack"]:
		var design: Dictionary = ExampleItems.print_of(id)
		_world.state.library.add(design)
		_world.state.library.set_owned(me, design["id"], true)
		bag.add(design["id"], 1)
	var worn: String = ExampleItems.print_of("backpack")["id"]
	for i: int in bag.slots.size():
		if bag.slots[i].get("id", "") == worn:
			_check(_world.host.handle(me, "wear", [i]).is_empty(), "wears a bag")
	var chair: String = ExampleItems.print_of("chair")["id"]
	var size: Vector3 = DataFile.to_vector3(Device.info_of(chair)["size"])
	_world.host._ready_at.clear()
	var reason: String = _world.host.handle(me, "build", [[], [{
		"shape": Parts.DEVICE, "mat": chair, "size": size, "rot": Quaternion.IDENTITY, "color": 0,
		"pos": floor_at + Vector3(0, 0.5 + size.y / 2.0, -1), "finish": "matte",
	}, {
		"shape": "block", "mat": "wood", "size": Vector3.ONE * 0.4, "rot": Quaternion.IDENTITY,
		"color": 0xFFFFFF, "pos": floor_at + Vector3(0, 0.7, -0.2), "finish": "matte",
		"paints": [{"face": Vector3.BACK, "up": Vector3.UP, "depth": 0.2, "pic": Pictures.id_of(pixels)}],
	}]])
	_check(reason.is_empty(), "places a designed chair and a sign %s" % reason)
	_check(_world.host.handle(me, "offer_print", [worn, 500]).is_empty(), "offers a blueprint")


## The id of the machine made from this item, or 0.
static func machine_in(world: GameWorld, item: String) -> int:
	for id: int in world.state.builds.devices:
		if world.state.builds.devices[id].item == item:
			return id
	return 0


# Takes the plot beside the start, for the other player to visit.
func _claim_next_door() -> void:
	_world.state.player(GameWorld.LOCAL_PLAYER).name = "Tester"
	_world.state.names[GameWorld.LOCAL_PLAYER] = "Tester"
	for side: Vector2i in Land.SIDES:
		_plot = _world.gen.chunk_at(_world.gen.find_start()) + side
		var middle: Vector3 = _world.gen.find_start() + Vector3(side.x, 0.0, side.y) * 38.0
		var is_dry: bool = _world.gen.height_at(middle.x, middle.z) > _world.gen.sea_level + 1.0
		if is_dry and _world.rules.land_prices.why_not_free(_plot).is_empty():
			break
	_world.state.land.take(_plot, GameWorld.LOCAL_PLAYER, 0, 0, true)


# This many metres from the start, away from the trader's land.
func _away(distance: float) -> Vector3:
	var way: Vector3 = _world.gen.find_start() - _world.gen.posts[0].origin
	return (way * Vector3(1, 0, 1)).normalized() * distance


func _build(offset: Vector3, size: Vector3) -> String:
	var at: Vector3 = _world.gen.find_start() + offset
	at.y = _world.gen.height_at(at.x, at.z) + offset.y
	return _world.host.handle(GameWorld.LOCAL_PLAYER, "build", [[], [{
		"shape": "block", "mat": "wood", "size": size, "pos": at, "rot": Quaternion.IDENTITY,
		"color": 0xA8794B, "finish": "matte",
	}]])


func _dig(offset: Vector3) -> void:
	_world.remove_scoop(_world.gen.find_start() + offset, 0.75)


func _has_result() -> bool:
	return _said.has("RESULT")


func _start_bot(visit: int) -> void:
	var args: PackedStringArray = ["--headless"]
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append_array(["--", App.COOP_BOT_ARG + str(visit), Profile.PROFILE_ARG + "coop_bot"])
	_bot = OS.create_process(OS.get_executable_path(), args)


func _other_player() -> PlayerState:
	for id: String in _world.state.players:
		if id != GameWorld.LOCAL_PLAYER:
			return _world.state.player(id)
	return PlayerState.new(_world.state.gathering)


func _hear(speaker: String, text: String) -> void:
	if speaker == "Bot":
		_said[text.get_slice(" ", 0)] = text.substr(text.find(" ") + 1)
		if text == "BLOCK me":
			_world.state.land.set_access(_plot, Land.EVERYONE, Land.Level.BLOCKED)


func _check(is_right: bool, what: String) -> void:
	_checks += 1
	print("COOP TEST %s: %s" % ["ok" if is_right else "WRONG", what])
	if not is_right:
		_failures.append(what)


func _until(is_done: Callable) -> bool:
	var deadline: int = Time.get_ticks_msec() + int(STEP_SECONDS * 1000.0)
	while not is_done.call():
		var has_died: bool = is_done == _has_result and not OS.is_process_running(_bot)
		if Time.get_ticks_msec() > deadline or has_died:
			return false
		await get_tree().process_frame
	return true


func _finish() -> void:
	if OS.is_process_running(_bot):
		OS.kill(_bot)
	App.world_folder = ""
	SaveStore.remove_folder(ROOT)
	var report: String = "COOP TEST PASSED: %d checks" % _checks
	if not _failures.is_empty():
		report = "COOP TEST FAILED: " + "; ".join(_failures)
	print(report)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		OS.alert(report, "Co-op test")
	App.quit(0 if _failures.is_empty() else 1)
