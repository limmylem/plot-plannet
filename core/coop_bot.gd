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

	await _cheat()
	await _say("BAG %s" % JSON.stringify(bag.materials))


# Everything here must be refused and change nothing.
func _cheat() -> void:
	var before: Dictionary = _bag().to_data()
	var far: Vector3 = _world.player.position + Vector3(300, 0, 0)
	var fakes: Array[Array] = [
		["give", ["gold", 400]], ["add", ["gold", 400]], ["craft", ["gold"]], ["craft", ["torch"]],
		["drop_material", ["gold", 50]], ["drop_material", ["stone", -50]],
		["drop_material", ["stone", 100000]], ["drop_material", ["stone", "all"]],
		["drop_slot", [500]], ["drop_slot", [-1]], ["swap_slots", [0, 99]], ["select", [-4]],
		["dig", [far]], ["dig", [Vector3(NAN, 0, 0)]], ["dig", []], ["dig", ["here"]],
		["pick_drop", [1]], ["pick_drop", [999999]], ["chop", [Vector2i(90, 90), 3]],
		["pick_plant", [Vector2i(1 << 30, 5), 10001]], ["", []],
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
	await _say("AT %s" % var_to_str(_world.player.position))
	await _say("GROUND %s" % CoopTest.ground_fingerprint(_world))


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
