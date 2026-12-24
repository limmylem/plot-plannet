extends "res://tests/in_world.gd"
## Signals, logic parts, sensors, conveyors and creative mode.

var _next_x: float = 0.0


func before_each() -> void:
	super()
	_next_x = -3.5
	_build([_block(Vector3(8, 1, 8), Vector3.ZERO)])
	_stand(Vector3(0, 0.6, -1.2))


func _put(item: String, z: float = -3.0) -> int:
	_next_x += 0.4
	if _next_x > 3.7:
		_next_x = -3.4
	return _build([_machine(item, Vector3(_next_x, 0.5 + float(Device.info_of(item)["size"][1]) / 2.0, z))])[0]


func _tick(times: int = 1) -> void:
	for i: int in times:
		world.host.logic.tick(0.05)


func _logic(does: String, z: float = -2.0) -> int:
	var id: int = _put("logic_part", z)
	_choose(id, "does", does)
	return id


func _give(id: int, value: Variant) -> void:
	# A chest says a number, and it's worked out from what's inside.
	_device(id).store.empty()
	if int(value) > 0:
		_device(id).store.add("stone", int(value))


func test_every_logic_part() -> void:
	var a: int = _put("chest")
	_next_x += 0.8
	var b: int = _put("chest")
	var parts: Dictionary[String, int] = {}
	for does: String in ["and", "or", "not", "compare", "add", "multiply", "switch", "memory"]:
		parts[does] = _logic(does)
		_wire(a, parts[does], "a")
		if does != "not":
			_wire(b, parts[does], "b")
	var expected: Array[Array] = [
		[0, 0, {"and": false, "or": false, "not": true, "compare": false, "add": 0.0, "multiply": 0.0}],
		[3, 0, {"and": false, "or": true, "not": false, "compare": true, "add": 3.0, "multiply": 0.0, "switch": 0.0}],
		[3, 5, {"and": true, "or": true, "compare": false, "add": 8.0, "multiply": 15.0, "switch": 3, "memory": 3}],
		[7, 0, {"and": false, "memory": 3, "switch": 0.0, "compare": true}],
	]
	for line: Array in expected:
		_give(a, line[0])
		_give(b, line[1])
		_tick()
		for does: String in line[2]:
			assert_eq(_device(parts[does]).value, line[2][does], "%s of %d and %d" % [does, line[0], line[1]])


func test_counter_timer_and_random() -> void:
	var lever: int = _put("lever")
	var reset: int = _put("lever")
	var counter: int = _logic("counter")
	var timer: int = _logic("timer")
	var random: int = _logic("random")
	_wire(lever, counter, "a")
	_wire(reset, counter, "b")
	_wire(lever, timer, "a")
	_wire(lever, random, "a")
	_choose(random, "number", "6")
	_tick()
	assert_eq(_device(counter).value, 0.0, "a new lever is off")
	for i: int in 5:
		_device(lever).is_on = true
		_tick(3)
		assert_between(float(_device(random).value), 1.0, 6.0)
		assert_false(_device(timer).value)
		_device(lever).is_on = false
		_tick(3)
	assert_eq(_device(counter).value, 5.0)
	_device(reset).is_on = true
	_tick()
	assert_eq(_device(counter).value, 0.0)
	_device(lever).is_on = true
	_tick(19)
	assert_false(_device(timer).value, "not yet a second")
	_tick(3)
	assert_true(_device(timer).value)


func test_a_loop_runs_one_step_at_a_time() -> void:
	var first: int = _logic("not")
	var second: int = _logic("add")
	_choose(second, "number", "1")
	var third: int = _logic("add")
	_choose(third, "number", "0")
	_wire(second, third, "a")
	_wire(third, second, "a")
	assert_eq(_ask(ME, "wire", [first, first, "a"]), Host.NOT_POSSIBLE, "not into itself")
	_tick(10)
	var count: float = _device(second).value
	_tick(1)
	assert_eq(_device(second).value, count + 1.0, "one step per update")
	# One that flips back and forth forever.
	var flip: int = _logic("or", -1.0)
	_wire(first, flip, "a")
	_wire(flip, first, "a")
	var seen: Dictionary[bool, bool] = {}
	for i: int in 6:
		_tick()
		seen[_device(first).value] = true
	assert_eq(seen.size(), 2)
	# Doubling forever never becomes endless.
	var double: int = _logic("multiply", -1.0)
	_choose(double, "number", "10")
	var back: int = _logic("add", -1.0)
	_choose(back, "number", "1")
	_wire(double, back, "a")
	_wire(back, double, "a")
	_tick(400)
	assert_true(is_finite(_device(double).value))


func test_a_thousand_parts_in_one_loop_are_quick() -> void:
	for i: int in 1000:
		var device: Device = Device.new(100000 + i, "logic_part")
		device.set_setting("does", "add")
		built.devices[device.id] = device
		built.parts[device.id] = _machine("logic_part", Vector3.ZERO)
	for i: int in 1000:
		built.cables[200000 + i] = {"a": 100000 + i, "b": 100000 + (i + 1) % 1000, "wire": 1, "port": "a"}
	world.host.logic._is_changed = true
	_tick()
	# The quickest one counts, because other programs can only make it slower.
	var each: float = INF
	for i: int in 20:
		var from: int = Time.get_ticks_usec()
		_tick()
		each = minf(each, (Time.get_ticks_usec() - from) / 1000.0)
	gut.p("%.1f ms per update" % each)
	assert_eq(world.host.logic._order.size(), 1000)
	assert_lt(each, 25.0)
	for i: int in 1000:
		built.devices.erase(100000 + i)
		built.parts.erase(100000 + i)
		built.cables.erase(200000 + i)
	world.host.logic._is_changed = true


func test_signals_run_machines() -> void:
	var lever: int = _put("lever")
	var lamp: int = _put("lamp")
	var door: int = _build([_machine("door", Vector3(0, 0.5 + float(Device.info_of("door")["size"][1]) / 2.0, 2))])[0]
	_wire(lever, lamp, "on")
	_wire(lever, door, "open")
	_tick()
	assert_false(_device(lamp).is_on)
	assert_false(_device(door).is_open)
	assert_eq(_ask(ME, "switch", [lever]), "")
	_tick()
	assert_true(_device(lamp).is_on)
	assert_true(_device(door).is_open)
	var button: int = _put("button")
	assert_eq(_ask(ME, "wire", [button, lamp, "on"]), "There is a wire in on already")
	assert_eq(_ask(ME, "wire", [button, lamp, "nonsense"]), BuildHost.NO_SIGNAL)
	assert_eq(_ask(ME, "wire", [lamp, button, "a"]), BuildHost.NO_SIGNAL)
	assert_eq(_ask(ME, "switch", [button]), "")
	_tick()
	assert_true(_device(button).value)
	_tick(21)
	assert_false(_device(button).value, "it comes back up after a second")
	var wire: int = bag.count_of("copper_wire")
	var number: int = built.cables_at(lamp)[0]
	var cost: int = built.cables[number]["wire"]
	assert_eq(_ask(ME, "cut_cable", [number]), "")
	assert_eq(bag.count_of("copper_wire"), wire + cost)
	assert_eq(_ask(ME, "set_up", [lamp, "speed", "3"]), Host.NOT_POSSIBLE)
	var logic: int = _logic("timer")
	assert_eq(_ask(ME, "set_up", [logic, "does", "explode"]), Host.NOT_POSSIBLE)
	assert_eq(_ask(ME, "set_up", [logic, "seconds", "nan"]), Host.NOT_POSSIBLE)
	_choose(logic, "seconds", "99999")
	assert_eq(_device(logic).setting("seconds"), 600.0)


func test_a_code_stays_secret() -> void:
	var keypad: int = _put("keypad")
	assert_eq(_ask(ME, "enter_code", [keypad, "1"]), MachineHost.NO_CODE)
	_choose(keypad, "code", "42")
	assert_eq(_ask(ME, "enter_code", [keypad, "41"]), MachineHost.WRONG_CODE)
	assert_eq(_ask(ME, "enter_code", [keypad, "42"]), "")
	_tick()
	assert_true(_device(keypad).value)
	assert_false(_device(keypad).to_friends()["kept"].has("code"))
	world.state.player(ANA)
	var sent: String = str(world.state.snapshot_for(ANA, world.gen.chunk_size))
	assert_true(sent.contains("has_code"))
	assert_false(sent.contains('"code"'), "it isn't in what a friend gets")
	assert_eq(_device(keypad).kept["code"], "42", "and is still there")


func test_sensors() -> void:
	var ids: Dictionary[String, int] = {}
	for senses: String in ["player", "distance", "touch", "weight", "item", "height", "timer", "light", "speed"]:
		ids[senses] = _put("sensor", 0.0)
		_choose(ids[senses], "senses", senses)
	_stand(Vector3(0, 0.6, 30))
	_tick(2)
	assert_false(_device(ids["player"]).value)
	assert_eq(_device(ids["distance"]).value, 4.0, "nothing ahead")
	assert_eq(_device(ids["speed"]).value, 0.0)
	assert_gt(float(_device(ids["light"]).value), 0.0)
	assert_false(_device(ids["touch"]).value)
	assert_almost_eq(float(_device(ids["height"]).value), _place(ids["height"]).y - world.gen.sea_level, 0.1)
	world.player.position = _place(ids["weight"]) + Vector3(0, 0.12, 0)
	_tick(2)
	assert_true(_device(ids["player"]).value)
	assert_eq(_device(ids["weight"]).value, 80.0)
	world.player.position = _place(ids["distance"]) + Vector3(0, 1.0, 0)
	_tick(2)
	assert_lt(float(_device(ids["distance"]).value), 1.2)
	world.state.add_drop("wood", 7, _place(ids["item"]) + Vector3.UP)
	_tick(2)
	assert_eq(_device(ids["item"]).value, 7)
	var seen: Dictionary[bool, bool] = {}
	for i: int in 50:
		_tick()
		seen[_device(ids["timer"]).value] = true
	assert_eq(seen.size(), 2, "it blinks")


func test_conveyors_move_things_between_chests() -> void:
	world.state.set_creative(true, true)
	var chest_size: float = Device.info_of("chest")["size"][2]
	var ids: Array[int] = _build([
		_machine("conveyor", Vector3(0, 0.65, 1)), _machine("conveyor", Vector3(0, 0.65, -1)),
		_machine("chest", Vector3(0, 0.5 + float(Device.info_of("chest")["size"][1]) / 2.0, 2.0 + chest_size / 2.0)),
		_machine("chest", Vector3(0, 0.5 + float(Device.info_of("chest")["size"][1]) / 2.0, -2.0 - chest_size / 2.0)),
	])
	_device(ids[2]).store.add("wood", 50)
	_device(ids[2]).store.add("stone_axe", 1)
	_stand(Vector3(3, 0.6, 0))
	await wait_physics_frames(600)
	gut.p("arrived: %s %s, drops %s" % [_device(ids[3]).store.materials, _device(ids[3]).store.count_of("stone_axe"), world.state.drops])
	assert_eq(_device(ids[3]).store.count_of("wood"), 50)
	assert_eq(_device(ids[3]).store.count_of("stone_axe"), 1)
	assert_true(_device(ids[2]).store.is_empty())
	_stand(Vector3(0, 0.85, 1.7))
	await wait_physics_frames(60)
	assert_lt(world.player.position.z, spot.z + 0.8, "players ride along")


func test_creative_mode() -> void:
	bag.empty()
	assert_eq(_ask(ME, "creative", ["give", "wood"]), CreativeHost.OFF)
	assert_eq(_ask(ANA, "creative", ["switch", "on"]), CreativeHost.NOT_HOST)
	assert_eq(_ask(ME, "creative", ["switch", "on"]), "")
	assert_eq(_ask(ME, "build", [[], [_block(Vector3.ONE, Vector3(3, 1, 3))]]), "", "for free")
	assert_eq(_ask(ME, "build", [[], [_machine("furnace", Vector3(0, 0.5 + float(Device.info_of("furnace")["size"][1]) / 2.0, 0))]]), "")
	var id: int = built.devices.keys().max()
	assert_eq(_ask(ME, "build", [[id], []]), "")
	assert_true(bag.is_empty(), "and nothing comes back")
	for item: String in Items.items().keys() + Items.materials().keys():
		bag.empty()
		assert_eq(_ask(ME, "creative", ["give", item]), "", item)
	assert_eq(_ask(ME, "creative", ["give", "moon"]), Host.NOT_POSSIBLE)
	var money: int = world.state.player(ME).money
	assert_eq(_ask(ME, "creative", ["money", ""]), "")
	assert_gt(world.state.player(ME).money, money)
	var before: float = world.state.minutes
	assert_eq(_ask(ME, "creative", ["time", "night"]), "")
	assert_gte(world.state.minutes, before)
	world.sky.clock.set_total(world.state.minutes)
	assert_false(world.sky.clock.is_day())
	assert_eq(_ask(ME, "creative", ["time", "noon"]), "")
	world.sky.clock.set_total(world.state.minutes)
	assert_almost_eq(world.sky.clock.sun_height(), 1.0, 0.01)
	var was: Vector3 = world.player.position
	for where: String in ["snow", "oil", "post", "start"]:
		assert_eq(_ask(ME, "creative", ["go", where]), "", where)
		assert_gt(world.player.position.distance_to(was), 5.0, where)
		was = world.player.position
	var loaded: WorldState = WorldState.decode(WorldState.encode(world.state.snapshot(world.gen.chunk_size)))
	assert_true(loaded.is_creative)
	assert_eq(_ask(ME, "creative", ["switch", "off"]), "")
	bag.empty()
	assert_ne(_ask(ME, "build", [[], [_block(Vector3.ONE, Vector3(3, 1, 3))]]), "")


func test_creative_examples_work_right_away() -> void:
	world.state.set_creative(true, true)
	for id: String in ExampleBuilds.NAMES:
		built.change(built.parts.keys(), [])
		_stand(Vector3(0, 0.6, 0))
		assert_eq(_ask(ME, "creative", ["example", id]), "", id)
		assert_eq(built.rigs.size(), 1, id)
		for number: int in built.loose.keys():
			built.set_loose(number, {})
