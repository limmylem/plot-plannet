class_name CoopBot
extends Node
## The second player in the co-op test. It joins like anyone else, checks what it
## sees, tries to cheat, and reports to the host through the text chat.

const JOIN_SECONDS: float = 60.0

## 1 for the first time it joins, 2 for when it comes back.
var visit: int = 1

var _world: GameWorld
var _failures: PackedStringArray = []


func _ready() -> void:
	Net.port = Net.data["test_port"]
	Net.profile.name = "Bot"
	Net.closed.connect(func(_reason: String) -> void: App.quit(2))
	Net.join("127.0.0.1")
	if not await _until(_is_in_world, JOIN_SECONDS):
		App.quit(3)
		return
	_world = get_tree().current_scene
	# Whatever happened while the world was loading arrives in the first moment.
	await get_tree().create_timer(1.0).timeout
	if visit == 1:
		await _first_visit()
	else:
		await _second_visit()
	await _say("RESULT %s" % ("ok" if _failures.is_empty() else ", ".join(_failures)))
	await get_tree().create_timer(1.0).timeout
	App.quit(0)


func _first_visit() -> void:
	var bag: Inventory = _bag()
	_check(bag.units_used() == 0, "started with things")
	_check(_world.sync.others().size() == 1, "can't see the host")
	# What the host did before this player arrived.
	await _say("GROUND %s" % CoopTest.ground_fingerprint(_world))
	await _say("PLANTS %s" % CoopTest.plants_fingerprint(_world))
	await _say("BUILDS %s" % CoopTest.builds_fingerprint(_world))
	_check(_world.state.drops.size() == 2, "sees %d drops" % _world.state.drops.size())

	# A fair request.
	for number: int in _world.state.drops.keys():
		_go_near(_world.state.drops[number]["position"])
		await get_tree().create_timer(0.6).timeout
		_world.ask("pick_drop", [number])
		await get_tree().create_timer(0.4).timeout
	_check(bag.count_of("stone") == 40, "has %d stone" % bag.count_of("stone"))
	_check(bag.count_of("stone_pick") == 1, "has no pick")
	_check(_world.state.drops.is_empty(), "drops still there")
	_world.ask("select", [0])
	var spot: Vector3 = _world.player.position + Vector3(-1.5, 0.0, 0.0)
	spot.y = _world.gen.height_at(spot.x, spot.z) - 0.3
	await _until(func() -> bool: return _world.is_ground_editable(spot, 5.0), 20.0)
	_world.ask("dig", [spot])
	await get_tree().create_timer(1.0).timeout
	_check(bag.units_used() > 40, "digging gave nothing")
	_check(not _world.is_solid(spot), "the hole isn't here")
	await _say("DUG %s" % var_to_str(spot))

	await _use_machines()
	await _build_things()
	await _visit_plot()
	await _use_designs()
	await _cheat()
	await _say("AFTER %s" % CoopTest.builds_fingerprint(_world, false))
	await _say("BAG %s" % JSON.stringify(bag.materials))


# Winds the crank until the lamp shines, uses the chest, and makes something.
func _use_machines() -> void:
	var devices: Dictionary[int, Device] = _world.state.builds.devices
	var crank: int = CoopTest.machine_in(_world, "hand_crank")
	var lamp: int = CoopTest.machine_in(_world, "lamp")
	var chest: int = CoopTest.machine_in(_world, "chest")
	var bench: int = CoopTest.machine_in(_world, "workbench")
	_check(crank > 0 and lamp > 0 and chest > 0 and bench > 0, "can't see the machines")
	if crank == 0 or lamp == 0 or chest == 0 or bench == 0:
		return
	var home: Vector3 = _world.player.position
	var middle: Vector3 = _world.state.builds.parts[lamp]["pos"]
	var beside: Vector3 = (home - middle) * Vector3(1, 0, 1)
	_world.player.is_flying = true
	await _walk_to(middle + beside.normalized() * 1.2)
	_check(devices[lamp].power < 0.01, "the lamp shines without power")
	_check(_world.machines.problem_with(lamp).begins_with("No power"), "doesn't say there's no power")
	_world.ask("switch", [crank])
	await get_tree().create_timer(1.0).timeout
	_check(devices[lamp].power > 0.99, "the lamp stays dark")
	var stone: int = _bag().count_of("stone")
	_world.ask("put", [chest, "stone", 10])
	await get_tree().create_timer(0.5).timeout
	_check(devices[chest].store.count_of("stone") == 10, "nothing in the chest")
	_world.ask("take", [chest, "stone", 3])
	await get_tree().create_timer(0.5).timeout
	_check(_bag().count_of("stone") == stone - 7, "the chest gave the wrong amount")
	_world.ask("make", [bench, "battery", 1])
	_world.ask("make", [bench, "hinge", 1])
	await get_tree().create_timer(0.5).timeout
	_check(devices[bench].jobs.is_empty(), "made something out of nothing")
	_world.player.is_flying = false
	await _walk_to(home)


# Builds, undoes, redoes and removes a block, then cuts the leg off the host's
# platform, which anyone may do on wild land.
func _build_things() -> void:
	var builds: BuildState = _world.state.builds
	var stone: int = _bag().count_of("stone")
	var count: int = builds.parts.size()
	var at: Vector3 = _on_ground(_world.player.position + Vector3(0, 0, 3)) + Vector3.UP * 0.4
	for step: Array in [
		["build", [[], [_block(at, "stone")]], 1], ["undo", [], 0], ["redo", [], 1],
	]:
		_world.ask(step[0], step[1])
		await get_tree().create_timer(0.6).timeout
		_check(builds.parts.size() == count + int(step[2]), "%s didn't work" % step[0])
		_check(_bag().count_of("stone") == stone - 20 * int(step[2]), "%s cost the wrong amount" % step[0])
	_world.ask("build", [[builds.parts.keys()[-1]], []])
	await get_tree().create_timer(0.6).timeout
	_check(_bag().count_of("stone") == stone, "didn't get everything back")
	var wood: int = _bag().count_of("wood")
	for id: int in builds.parts.keys():
		if builds.grounded.has(id) and Vector3(builds.parts[id]["size"]).x < 0.5:
			_world.ask("build", [[id], []])
	await get_tree().create_timer(2.5).timeout
	_check(_bag().count_of("wood") == wood + 4, "the leg gave %d wood" % (_bag().count_of("wood") - wood))
	_check(builds.parts.size() == count - 2 and builds.loose.size() == 1, "the platform didn't come loose")
	if builds.loose.size() == 1:
		var fallen: Transform3D = builds.loose.values()[0]["move"]
		var part: Dictionary = builds.loose.values()[0]["parts"][0]
		var drop: float = Vector3(part["pos"]).y - (fallen * Vector3(part["pos"])).y
		_check(drop > 1.0, "the platform fell only %.1f m" % drop)


func _block(at: Vector3, material: String, size: Vector3 = Vector3.ONE) -> Dictionary:
	return {
		"shape": "block", "mat": material, "size": size, "pos": at, "rot": Quaternion.IDENTITY,
		"color": 0x808080, "finish": "matte",
	}


# Trades, walks onto the host's plot next door, and learns what a visitor and a
# blocked player can and can't do there.
func _visit_plot() -> void:
	var home: Vector3 = _world.player.position
	var refusals: Array[String] = []
	var note: Callable = func(reason: String) -> void: refusals.append(reason)
	Net.refused.connect(note)
	var me: PlayerState = _world.state.player(GameWorld.LOCAL_PLAYER)
	_check(me.money == 100000, "starts with %d cents" % me.money)
	var post: Transform3D = _world.gen.posts[0]
	await _walk_to(post.origin + post.basis * Vector3(0, 0, -7.5))
	_world.ask("trade_buy", ["claim_flag", 1])
	await get_tree().create_timer(0.5).timeout
	_check(me.money == 98000 and _bag().count_of("claim_flag") == 1, "couldn't buy a flag")
	await _walk_to(home)

	var chunk: Vector2i = _world.state.land.chunks.keys()[0]
	_check(_world.describe_plot(chunk) == "Tester's plot", "sees %s" % _world.describe_plot(chunk))
	var start: Vector3 = _world.gen.find_start()
	var side: Vector2i = chunk - _world.gen.chunk_at(start)
	var inside: Vector3 = start + Vector3(side.x, 0.0, side.y) * 38.0
	await _walk_to(inside)
	refusals.clear()
	_world.ask("dig", [_on_ground(inside)])
	_world.ask("claim", [chunk, 0])
	_world.ask("build", [[], [_block(_on_ground(inside + Vector3(2, 0, 0)), "stone")]])
	await get_tree().create_timer(0.5).timeout
	_check(refusals.has(Host.NOT_ALLOWED), "could dig on the host's plot: %s" % str(refusals))
	_check(refusals.size() == 3, "could claim or build on the host's plot: %s" % str(refusals))

	# The host now blocks everyone, and this player is pushed back out.
	await _say("BLOCK me")
	var is_out: Callable = func() -> bool:
		return _world.gen.chunk_at(_world.player.position) != chunk
	_check(await _until(is_out, 20.0), "wasn't pushed off the plot")
	await get_tree().create_timer(0.5).timeout
	_world.player.position = _on_ground(inside) + Vector3.UP
	await get_tree().create_timer(3.0).timeout
	_check(is_out.call(), "walked back onto the plot")
	Net.refused.disconnect(note)
	await _walk_to(home)


func _walk_to(target: Vector3) -> void:
	while Vector2(_world.player.position.x - target.x, _world.player.position.z - target.z).length() > 0.5:
		var next: Vector3 = _world.player.position.move_toward(
			Vector3(target.x, _world.player.position.y, target.z), 1.0
		)
		_world.player.position = _on_ground(next) + Vector3.UP * 0.6
		_world.player.velocity = Vector3.ZERO
		await get_tree().create_timer(0.25).timeout


func _on_ground(at: Vector3) -> Vector3:
	return Vector3(at.x, _world.gen.height_at(at.x, at.z), at.z)


# Sees what the host designed, buys a blueprint, brings one from a file, builds it,
# and paints on it.
func _use_designs() -> void:
	var library: Library = _world.state.library
	var worn: String = ExampleItems.print_of("backpack")["id"]
	_check(_world.sync.others()[0].worn_id == worn, "can't see the bag on the host's back")
	_check(CoopTest.machine_in(_world, ExampleItems.print_of("chair")["id"]) > 0, "can't see the chair")
	_check(library.count_of(_world.state.my_id) == 0, "has blueprints already")
	_check(library.offers.size() == 1, "sees %d offers" % library.offers.size())
	if library.offers.is_empty():
		return
	_world.ask("buy_print", [library.offers.keys()[0], 500])
	await get_tree().create_timer(0.5).timeout
	_check(library.has(_world.state.my_id, worn), "didn't get the blueprint")

	var parts: Array = [_block(Vector3.ZERO, "stone"), _block(Vector3(0, 0.6, 0), "stone", Vector3(0.5, 0.2, 0.5))]
	for part: Dictionary in parts:
		part["cost"] = Parts.cost_of(part)
	var tower: Dictionary = Library.seal({
		"kind": Library.BUILD, "name": "Block", "about": "", "author": "", "author_name": "Friend",
		"locked": false, "parts": parts, "wires": [], "settings": {},
	})
	_world.ask("import_print", [PrintFile.write(tower, library.prints)])
	await get_tree().create_timer(0.6).timeout
	_check(library.count_of(_world.state.my_id) == 2, "couldn't bring in a file")
	var id: String = library.owned.get(_world.state.my_id, {"": true}).keys()[-1]
	var count: int = _world.state.builds.parts.size()
	var at: Vector3 = _on_ground(_world.player.position + Vector3(0, 0, 3)) + Vector3.UP * 0.5
	_world.ask("place_print", [id, at, Quaternion.IDENTITY])
	await get_tree().create_timer(1.0).timeout
	_check(library.sites.size() == 1, "can't see what's being built")
	if library.sites.is_empty():
		return
	_check(_world.state.builds.parts.size() == count, "built something out of nothing")
	var stone: int = _bag().count_of("stone")
	_world.ask("supply", [library.sites.keys()[0]])
	await get_tree().create_timer(2.0).timeout
	_check(_world.state.builds.parts.size() == count + 2, "the blueprint wasn't built")
	_check(_bag().count_of("stone") == stone - 21, "it took %d stone" % (stone - _bag().count_of("stone")))

	var pixels: PackedByteArray = []
	pixels.resize(Pictures.PIXELS)
	pixels.fill(9)
	var part: Dictionary = _world.state.builds.parts[_world.state.builds.parts.keys()[-2]]
	var painted: Dictionary = part.duplicate()
	painted["paints"] = [
		{"face": Vector3.BACK, "up": Vector3.UP, "depth": Vector3(part["size"]).z * 0.5, "pic": Pictures.id_of(pixels)},
	]
	_world.ask("picture", [Pictures.pack(pixels)])
	_world.ask("build", [[part["id"]], [painted]])
	await get_tree().create_timer(0.8).timeout
	_check(
		_world.state.builds.parts.values().any(func(other: Dictionary) -> bool:
			return other.has("paints") and other["paints"][0]["pic"] == Pictures.id_of(pixels)),
		"the picture isn't there"
	)


# Everything here must be refused and change nothing.
func _cheat() -> void:
	var before: Dictionary = _bag().to_data()
	var far: Vector3 = _world.player.position + Vector3(300, 0, 0)
	var near: Vector3 = _on_ground(_world.player.position + Vector3(2, 0, 0))
	var fakes: Array[Array] = [
		["give", ["gold", 400]], ["add", ["gold", 400]], ["craft", ["gold"]], ["craft", ["torch"]],
		["drop_material", ["gold", 50]], ["drop_material", ["stone", -50]],
		["drop_material", ["stone", 100000]], ["drop_material", ["stone", "all"]],
		["drop_slot", [500]], ["drop_slot", [-1]], ["swap_slots", [0, 99]], ["select", [-4]],
		["dig", [far]], ["dig", [Vector3(NAN, 0, 0)]], ["dig", []], ["dig", ["here"]],
		["pick_drop", [1]], ["pick_drop", [999999]], ["chop", [Vector2i(90, 90), 3]],
		["pick_plant", [Vector2i(1 << 30, 5), 10001]], ["", []],
		["trade_sell", ["gold", 5]], ["trade_buy", ["gold", 5]], ["trade_buy", ["wood", -20]],
		["claim", [Vector2i(9, 9), 0]], ["claim_free", [Vector2i(9, 9)]], ["sell_land", [Vector2i(9, 9)]],
		["buy_land", [Vector2i(9, 9), 0]], ["set_access", [Vector2i(9, 9), "*", 4]],
		["build", [[], [_block(far, "stone")]]], ["build", [[], [_block(near, "gold")]]],
		["build", [[], [_block(near, "stone", Vector3.ONE * 80.0)]]], ["build", [[424242], []]],
		["build", [[], [_block(near, "stone", Vector3(-1, 1, 1))]]], ["build", ["all", {}]],
		["build", [[], [{"shape": "pull"}]]], ["redo", [5]],
		["put", [1, "gold", 5]], ["take", [CoopTest.machine_in(_world, "chest"), "gold", 5]], ["switch", [-1]],
		["cable", [1, 2]], ["cut_cable", [424242]], ["make", [CoopTest.machine_in(_world, "workbench"), "chest", 50]],
		["save_print", [[424242], "x", "", false]], ["forget_print", ["d_nothing"]],
		["make_item", [1, "x", "", false]], ["copy_item", [1, "d_nothing"]], ["mend", [1, -5]],
		["wear", [77]], ["offer_print", [ExampleItems.print_of("chair")["id"], 5]], ["buy_print", [424242, 0]],
		["place_print", ["d_nothing", near, Quaternion.IDENTITY]], ["supply", [424242]], ["take_down", [-1]],
		["rent", [Vector2i(9, 9), -5]], ["change_money", [100000]],
	]
	var refusals: Array[int] = [0]
	var count: Callable = func(_reason: String) -> void: refusals[0] += 1
	Net.refused.connect(count)
	for fake: Array in fakes:
		Net.ask(fake[0], fake[1])
		await get_tree().create_timer(0.05).timeout
	await get_tree().create_timer(0.5).timeout
	Net.refused.disconnect(count)
	_check(refusals[0] == fakes.size(), "%d of %d fakes refused" % [refusals[0], fakes.size()])
	_check(_bag().to_data() == before, "a fake changed the bag")
	var money: int = _world.state.player(GameWorld.LOCAL_PLAYER).money
	_check(money == 97500, "a fake changed the money")

	# Jump somewhere impossible. The host has to put this player back.
	var home: Vector3 = _world.player.position
	_world.player.position = far + Vector3.UP * 50.0
	await get_tree().create_timer(1.5).timeout
	var moved: float = Vector2(
		_world.player.position.x - home.x, _world.player.position.z - home.z
	).length()
	_check(moved < 5.0, "teleported %d m" % moved)


func _second_visit() -> void:
	await _say("BAG %s" % JSON.stringify(_bag().materials))
	_check(_bag().count_of("stone_pick") == 1, "lost the pick")
	_check(_world.state.player(GameWorld.LOCAL_PLAYER).money == 97500, "lost money")
	_check(_world.state.land.chunks.size() == 1, "the plot is gone")
	await _say("AT %s" % var_to_str(_world.player.position))
	await _say("GROUND %s" % CoopTest.ground_fingerprint(_world))
	await _say("BUILDS %s" % CoopTest.builds_fingerprint(_world))


# Walks at a fair speed, straight there.
func _go_near(target: Vector3) -> void:
	_world.player.position = _world.player.position.move_toward(target + Vector3.UP * 0.5, 6.0)
	_world.player.velocity = Vector3.ZERO


func _bag() -> Inventory:
	return _world.state.player(GameWorld.LOCAL_PLAYER).inventory


func _say(text: String) -> void:
	_world.ask("chat", [text])
	await get_tree().create_timer(float(Net.data["chat_interval_s"]) + 0.1).timeout


func _check(is_right: bool, problem: String) -> void:
	if not is_right:
		_failures.append(problem)


func _is_in_world() -> bool:
	var scene: Node = get_tree().current_scene
	return scene is GameWorld and (scene as GameWorld).is_loaded


func _until(is_done: Callable, seconds: float) -> bool:
	var deadline: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while not is_done.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await get_tree().process_frame
	return true
