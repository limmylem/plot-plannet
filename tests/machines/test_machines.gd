extends GutTest
## Machines in a real world, through the real Host.

const ME: String = GameWorld.LOCAL_PLAYER
const ANA: String = "p_ana"

var world: GameWorld
var built: BuildState
var machines: MachineHost
var bag: Inventory
var spot: Vector3
var home: Vector2i


func before_all() -> void:
	App.world_state = WorldState.new(App.SMOKE_SEED)
	App.world_folder = ""
	world = load(App.GAME_WORLD).instantiate()
	add_child(world)
	await wait_until(func() -> bool: return world.is_loaded, 90.0)
	built = world.state.builds
	machines = world.host.machines
	bag = world.state.player(ME).inventory
	var start: Vector3 = world.gen.find_start()
	var away: Vector3 = (start - world.gen.posts[0].origin) * Vector3(1, 0, 1)
	spot = start + away.normalized() * 6.0
	spot.y = world.gen.height_at(spot.x, spot.z)
	home = world.gen.chunk_at(spot)


func after_all() -> void:
	world.close()
	await wait_process_frames(2)
	world.queue_free()
	await wait_process_frames(2)


func before_each() -> void:
	for number: int in built.cables.keys():
		built.set_cable(number, {})
	for number: int in built.loose.keys():
		built.set_loose(number, {})
	built.change(built.parts.keys(), [])
	for id: int in built.devices.keys():
		built.set_device(id, null)
	world.host.building._undo.clear()
	world.host.building._redo.clear()
	world.state.land.chunks.clear()
	bag.max_units = 1000000
	bag.load_data({"materials": {"wood": 5000, "stone": 5000}, "slots": []})
	world.build_tools.set_on(false)
	world.player.position = spot + Vector3(0, 0.3, 3)
	world.player.velocity = Vector3.ZERO
	world.sky.clock.set_total(world.sky.clock.daylight_minutes / 2.0)
	machines.total = {"made": 0.0, "used": 0.0, "stored": 0.0, "wasted": 0.0}
	# One wide floor, so that everything stands on something flat.
	assert_eq(_ask(ME, "build", [[], [_block(Vector3(6, 1, 6), Vector3(0, 0.2, 0))]]), "")


func _ask(who: String, action: String, args: Array = []) -> String:
	world.host._budgets.clear()
	world.host._ready_at.clear()
	return world.host.handle(who, action, args)


func _block(size: Vector3, at: Vector3) -> Dictionary:
	return {
		"shape": "block", "mat": "wood", "size": size, "pos": spot + at, "rot": Quaternion.IDENTITY,
		"color": 0xA8794B, "finish": "matte",
	}


func _machine(item: String, at: Vector2) -> Dictionary:
	var size: Vector3 = DataFile.to_vector3(Device.info_of(item)["size"])
	var part: Dictionary = _block(size, Vector3(at.x, 0.7 + size.y / 2.0, at.y))
	part["shape"] = Parts.DEVICE
	part["mat"] = item
	return part


# Gives the player a machine and lets them place it on the floor.
func _place(item: String, at: Vector2) -> int:
	bag.add(item, 1)
	assert_eq(_ask(ME, "build", [[], [_machine(item, at)]]), "", item)
	return built.devices.keys().max()


func _join(a: int, b: int) -> void:
	bag.add("copper_wire", 20)
	assert_eq(_ask(ME, "cable", [a, b]), "")


func _run(seconds: float) -> void:
	for i: int in roundi(seconds / 0.25):
		machines.tick(0.25)


func test_machines_are_placed_and_taken_back() -> void:
	assert_eq(_ask(ME, "build", [[], [_machine("workbench", Vector2.ZERO)]]), "You need 1 more workbench")
	var id: int = _place("workbench", Vector2.ZERO)
	assert_eq(bag.count_of("workbench"), 0)
	assert_eq(built.devices[id].item, "workbench")
	assert_eq(_ask(ME, "build", [[id], []]), "")
	assert_eq(bag.count_of("workbench"), 1)
	assert_true(built.devices.is_empty())
	assert_eq(_ask(ME, "undo"), "")
	assert_eq(built.devices.size(), 1, "undo puts it back")
	var huge: Dictionary = _machine("chest", Vector2(2, 2))
	huge["size"] *= 9.0
	bag.add("chest", 1)
	assert_eq(_ask(ME, "build", [[], [huge]]), Host.NOT_POSSIBLE, "only within its limits")


func test_a_workbench_makes_things_in_its_own_time() -> void:
	var id: int = _place("workbench", Vector2.ZERO)
	bag.add("iron", 100)
	assert_eq(_ask(ME, "make", [id, "steel", 1]), Host.NOT_POSSIBLE, "that's for the furnace")
	assert_eq(_ask(ME, "make", [id, "hinge", 3]), "")
	assert_eq(bag.count_of("iron"), 94, "paid right away")
	_run(1.75)
	assert_eq(built.devices[id].store.count_of("hinge"), 0)
	_run(0.25)
	assert_eq(built.devices[id].store.count_of("hinge"), 1)
	assert_eq(_ask(ME, "build", [[id], []]), "Empty the workbench first")
	assert_eq(_ask(ME, "cancel", [id, 0]), "")
	assert_eq(bag.count_of("iron"), 98, "two were not made yet")
	assert_eq(_ask(ME, "take", [id, "hinge", 1]), "")
	assert_eq(bag.count_of("hinge"), 1)
	assert_eq(_ask(ME, "build", [[id], []]), "")


func test_a_full_station_waits() -> void:
	var id: int = _place("furnace", Vector2.ZERO)
	bag.add("clay", 2000)
	for i: int in 8:
		assert_eq(_ask(ME, "make", [id, "brick", 50]), "")
	assert_eq(_ask(ME, "make", [id, "brick", 50]), MachineHost.FULL_QUEUE)
	built.devices[id].store.max_units = 60
	_run(200.0)
	assert_eq(built.devices[id].store.count_of("brick"), 60)
	assert_eq(world.machines.problem_with(id), "Full. Take something out")
	assert_eq(_ask(ME, "take", [id, "brick", 60]), "")
	_run(3.0)
	assert_eq(built.devices[id].store.count_of("brick"), 2, "and goes on when there's room")


func test_stations_need_power() -> void:
	var shop: int = _place("machine_workshop", Vector2(-1.5, 0))
	var crank: int = _place("hand_crank", Vector2(1.5, 0))
	bag.add("iron", 100)
	bag.add("copper", 100)
	assert_eq(_ask(ME, "make", [shop, "small_motor", 2]), "")
	_run(10.0)
	assert_eq(built.devices[shop].progress, 0.0)
	assert_eq(world.machines.problem_with(shop), "No power. It needs 200 W")
	_join(shop, crank)
	_run(5.0)
	assert_eq(built.devices[shop].progress, 0.0, "nobody turns the crank")
	assert_eq(_ask(ME, "switch", [crank]), "")
	assert_eq(_ask(ME, "switch", [crank]), "")
	_run(6.0)
	assert_eq(built.devices[shop].store.count_of("small_motor"), 1)
	assert_eq(world.machines.problem_with(shop), "")
	_run(10.0)
	assert_eq(built.devices[shop].store.count_of("small_motor"), 1, "the crank stopped after 8 seconds")
	assert_almost_eq(machines.total["made"], 2000.0, 0.1)
	assert_almost_eq(machines.total["used"], 1600.0, 0.1)
	assert_almost_eq(machines.total["wasted"], 400.0, 0.1)


func test_half_the_power_is_half_the_speed() -> void:
	var crank: int = _place("hand_crank", Vector2(2, 2))
	var shops: Array[int] = []
	bag.add("iron", 100)
	bag.add("copper", 100)
	for i: int in 2:
		shops.append(_place("machine_workshop", Vector2(-1.5, -2.0 + i * 2.0)))
		_join(shops[i], crank)
		_ask(ME, "make", [shops[i], "small_motor", 5])
	_ask(ME, "switch", [crank])
	_run(4.0)
	for id: int in shops:
		assert_almost_eq(built.devices[id].progress, 4.0 * 250.0 / 400.0, 0.001)
	assert_eq(world.machines.problem_with(shops[0]), "No power. It needs 200 W" if
		built.devices[shops[0]].power < 0.01 else "Only 62% of the 200 W it needs")


func test_coal_burns_exactly_as_much_as_it_gives() -> void:
	var plant: int = _place("coal_generator", Vector2(-1.5, 0))
	var lamp: int = _place("lamp", Vector2(1.5, 0))
	_join(plant, lamp)
	bag.add("coal", 3)
	bag.add("iron", 5)
	assert_eq(_ask(ME, "put", [plant, "iron", 5]), Host.NOT_POSSIBLE)
	assert_eq(_ask(ME, "put", [plant, "coal", 3]), "")
	_run(600.0)
	var device: Device = built.devices[plant]
	var left: float = device.store.count_of("coal") * 60000.0 + device.fuel
	assert_almost_eq(180000.0 - left, 12000.0, 1.0, "20 W for 600 seconds")
	assert_almost_eq(machines.total["wasted"], 0.0, 0.01)
	_run(9000.0)
	assert_eq(device.store.count_of("coal"), 0)
	assert_almost_eq(machines.total["used"], 180000.0, 1.0)
	assert_eq(world.machines.problem_with(plant), "No coal")
	assert_true(world.machines.problem_with(lamp).begins_with("No power"))


func test_power_adds_up_in_random_networks() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 66
	var kinds: Array[String] = [
		"solar_panel", "battery", "lamp", "hand_crank", "machine_workshop", "battery", "coal_generator",
		"lamp", "wind_turbine", "lamp", "battery", "electronics_lab",
	]
	bag.add("iron", 5000)
	bag.add("copper", 5000)
	bag.add("coal", 100)
	bag.add("circuit_board", 100)
	var ids: Array[int] = []
	for i: int in kinds.size():
		# Set aside from each other, straight into the state, as if placed.
		var part: Dictionary = _machine(kinds[i], Vector2(i % 4, i / 4) * 1.4 - Vector2(2.1, 1.4))
		part["id"] = built.new_id()
		part["cost"] = 1
		built.change([], [part])
		built.set_device(part["id"], Device.new(part["id"], kinds[i]))
		ids.append(part["id"])
	for step: int in 3000:
		var id: int = ids[rng.randi() % ids.size()]
		var other: int = ids[rng.randi() % ids.size()]
		if step % 5 == 0:
			match rng.randi() % 7:
				0:
					if id != other:
						built.set_cable(built.new_id(), {"a": id, "b": other, "wire": 1})
				1:
					if not built.cables.is_empty():
						built.set_cable(built.cables.keys()[rng.randi() % built.cables.size()], {})
				2, 3:
					_ask(ME, "switch", [id])
				4:
					_ask(ME, "put", [id, "coal", 1])
				5:
					_ask(ME, "make", [id, "small_motor" if rng.randf() < 0.5 else "antenna", 2])
				6:
					world.sky.clock.set_total(rng.randf() * 24.0)
		machines.tick(0.25)
		var stored: float = 0.0
		for battery: int in ids:
			stored += built.devices[battery].charge
		var total: Dictionary[String, float] = machines.total
		if (
			absf(total["made"] - total["used"] - total["stored"] - total["wasted"]) > 0.5
			or absf(stored - total["stored"]) > 0.5
		):
			fail_test("step %d: %s, and %f in batteries" % [step, total, stored])
			return
	assert_gt(machines.total["used"], 1000.0, "something really ran")
	assert_gt(machines.total["stored"], 1000.0)


func test_sun_wind_and_water() -> void:
	var panel: int = _place("solar_panel", Vector2(-1.5, 0))
	_run(0.25)
	assert_almost_eq(built.devices[panel].power, 200.0, 0.5, "at noon")
	world.sky.clock.set_total(world.sky.clock.daylight_minutes + 1.0)
	_run(0.25)
	assert_eq(built.devices[panel].power, 0.0)
	assert_eq(world.machines.problem_with(panel), "No sun")
	world.sky.clock.set_total(world.sky.clock.daylight_minutes / 2.0)
	assert_eq(_ask(ME, "build", [[], [
		_block(Vector3(0.5, 3, 0.5), Vector3(-2.75, 2.2, 1.5)), _block(Vector3(4, 0.2, 4), Vector3(-1.5, 3.8, 0)),
	]]), "")
	_run(0.25)
	assert_eq(built.devices[panel].power, 0.0)
	assert_eq(world.machines.problem_with(panel), "Something covers it")
	var wheel: int = _place("water_wheel", Vector2(1.5, 2))
	_run(0.25)
	assert_eq(built.devices[wheel].power, 0.0)
	assert_eq(world.machines.problem_with(wheel), "It has to stand in the sea")
	var turbine: int = _place("wind_turbine", Vector2(2, -2))
	_run(0.25)
	assert_between(built.devices[turbine].power, 1.0, 400.0)


func test_doors_open_and_let_people_through() -> void:
	var id: int = _place("door", Vector2(0, -2))
	var from: Vector3 = spot + Vector3(0.2, 1.7, 0)
	await wait_physics_frames(2)
	assert_false(world.player.tools.ray(from, Vector3.FORWARD, 3.0).is_empty(), "closed")
	world.player.position = spot + Vector3(0, 0.75, 0)
	assert_eq(_ask(ME, "switch", [id]), "")
	await wait_physics_frames(2)
	assert_true(world.player.tools.ray(from, Vector3.FORWARD, 3.0).is_empty(), "open")
	var beside: Vector3 = spot + Vector3(-1.5, 1.7, -2.5)
	assert_false(world.player.tools.ray(beside, Vector3.RIGHT, 1.5).is_empty(), "solid where it swung to")
	world.player.position = spot + Vector3(0, 0.75, -2)
	assert_eq(_ask(ME, "switch", [id]), BuildHost.IN_THE_WAY, "never closes on someone")
	world.player.position = spot + Vector3(0, 0.75, 0)
	assert_eq(_ask(ME, "switch", [id]), "")
	await wait_physics_frames(2)
	assert_false(world.player.tools.ray(from, Vector3.FORWARD, 3.0).is_empty())


func test_who_may_use_what() -> void:
	var door: int = _place("door", Vector2(0, -1))
	var chest: int = _place("chest", Vector2(1, 0))
	bag.add("gold", 10)
	assert_eq(_ask(ME, "put", [chest, "gold", 10]), "")
	var ana: PlayerState = world.state.player(ANA)
	ana.position = spot + Vector3(0, 0.75, 1.5)
	ana.inventory.load_data({"materials": {}, "slots": []})
	world.state.land.take(home, ME, 0, 0, true)
	assert_eq(_ask(ANA, "switch", [door]), MachineHost.NOT_SHARED)
	assert_eq(_ask(ANA, "take", [chest, "gold", 5]), MachineHost.NOT_SHARED)
	assert_ne(_ask(ANA, "share", [chest, true]), "")
	assert_eq(_ask(ME, "share", [door, true]), "")
	assert_eq(_ask(ME, "share", [chest, true]), "")
	assert_eq(_ask(ANA, "switch", [door]), "", "visitors use public doors")
	assert_eq(_ask(ANA, "take", [chest, "gold", 5]), MachineHost.NOT_SHARED, "but not chests")
	world.state.land.set_access(home, ANA, Land.Level.HELPER)
	assert_eq(_ask(ANA, "take", [chest, "gold", 5]), "")
	assert_eq(_ask(ANA, "share", [chest, false]), Host.NOT_ALLOWED)
	assert_eq(_ask(ANA, "cable", [door, chest]), BuildHost.NO_PLUG)
	assert_eq(_ask(ME, "share", [chest, false]), "")
	assert_eq(_ask(ANA, "take", [chest, "gold", 5]), MachineHost.NOT_SHARED)
	var lamps: Array[int] = [_place("lamp", Vector2(-2, 0)), _place("lamp", Vector2(-2, 1))]
	ana.inventory.add("copper_wire", 50)
	assert_eq(_ask(ANA, "cable", lamps), Host.NOT_ALLOWED, "helpers don't build")
	ana.position = spot + Vector3(80, 0, 0)
	assert_eq(_ask(ANA, "switch", [door]), Host.TOO_FAR)


func test_cables_cost_wire_and_come_back() -> void:
	var a: int = _place("lamp", Vector2(-2, 0))
	var b: int = _place("battery", Vector2(2, 0))
	assert_eq(_ask(ME, "cable", [a, b]), "You need 5 more copper wire")
	bag.add("copper_wire", 10)
	assert_eq(_ask(ME, "cable", [a, b]), "")
	assert_eq(bag.count_of("copper_wire"), 5)
	assert_eq(_ask(ME, "cable", [b, a]), "Those are joined already")
	assert_eq(_ask(ME, "cable", [a, a]), Host.NOT_POSSIBLE)
	assert_eq(_ask(ME, "undo"), "")
	assert_eq(bag.count_of("copper_wire"), 10)
	assert_eq(_ask(ME, "redo"), "")
	assert_eq(_ask(ME, "build", [[b], []]), "")
	assert_eq(bag.count_of("copper_wire"), 10, "the cable came along")
	assert_true(built.cables.is_empty())
	assert_eq(_ask(ME, "undo"), "")
	assert_eq(built.cables.size(), 1, "undo puts the cable back too")
	assert_eq(bag.count_of("copper_wire"), 5)
	assert_eq(_ask(ME, "cut_cable", [built.cables.keys()[0]]), "")
	assert_eq(bag.count_of("copper_wire"), 10)


# Everything in the world, counted in raw materials.
func _raw(id: String, count: float, into: Dictionary[String, float]) -> void:
	if not world.rules.recipes.has(id):
		into[id] = into.get(id, 0.0) + count
		return
	var recipe: Dictionary = world.rules.recipes[id]
	for need: String in recipe["needs"]:
		_raw(need, count * float(recipe["needs"][need]) / float(recipe["makes"]), into)


func _worth() -> Dictionary[String, float]:
	var total: Dictionary[String, float] = {}
	var bags: Array[Inventory] = [bag]
	for device: Device in built.devices.values():
		if device.store != null:
			bags.append(device.store)
		for job: Dictionary in device.jobs:
			var recipe: Dictionary = world.rules.recipes[job["recipe"]]
			_raw(recipe["id"], float(recipe["makes"]) * job["left"], total)
	for cable: Dictionary in built.cables.values():
		_raw(BuildHost.WIRE, cable["wire"], total)
	for one: Inventory in bags:
		for id: String in one.materials:
			_raw(id, one.materials[id], total)
		for slot: Dictionary in one.slots:
			if not slot.is_empty():
				_raw(slot["id"], slot["count"], total)
	var parts: Array = built.parts.values()
	for section: Dictionary in built.loose.values():
		parts = parts + section["parts"]
	for part: Dictionary in parts:
		_raw(part["mat"], part["cost"], total)
	return total


func test_nothing_is_ever_copied_or_lost() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	bag.max_units = 3000
	bag.load_data({"materials": {"wood": 600, "stone": 600, "iron": 600, "copper": 300, "glass": 100}, "slots": []})
	bag.slots.resize(24)
	bag.load_data(bag.to_data())
	for id: String in ["workbench", "chest", "lamp", "battery", "furnace", "door"]:
		assert_true(bag.add(id, 2))
	bag.add("copper_wire", 60)
	var before: Dictionary[String, float] = _worth()
	var things: Array[String] = ["wood", "iron", "copper", "hinge", "chest", "copper_wire", "steel", "lamp"]
	var recipes: Array[String] = ["hinge", "chest", "copper_wire", "lamp", "wheel_axle", "iron_pick"]
	var worked: Dictionary[String, int] = {}
	for step: int in 1500:
		var ids: Array[int] = built.devices.keys()
		var id: int = ids[rng.randi() % ids.size()] if not ids.is_empty() else 0
		var other: int = ids[rng.randi() % ids.size()] if not ids.is_empty() else 0
		var thing: String = things[rng.randi() % things.size()]
		var action: String = [
			"build", "build", "remove", "put", "take", "take", "make", "make", "cancel", "cable", "cut_cable",
			"undo", "redo", "switch",
		][rng.randi() % 14]
		var reason: String = ""
		match action:
			"build":
				var kind: String = ["workbench", "chest", "lamp", "battery", "furnace", "door"][rng.randi() % 6]
				var at: Vector2 = Vector2(rng.randi_range(-2, 2), rng.randi_range(-2, 2))
				reason = _ask(ME, "build", [[], [_machine(kind, at)]])
			"remove":
				reason = _ask(ME, "build", [[id], []])
			"put", "take":
				reason = _ask(ME, action, [id, thing, rng.randi_range(1, 40)])
			"make":
				reason = _ask(ME, "make", [id, recipes[rng.randi() % recipes.size()], rng.randi_range(1, 4)])
			"cancel":
				reason = _ask(ME, "cancel", [id, rng.randi_range(0, 2)])
			"cable":
				reason = _ask(ME, "cable", [id, other])
			"cut_cable":
				reason = _ask(ME, "cut_cable", [built.cables.keys()[0] if not built.cables.is_empty() else 0])
			"switch":
				reason = _ask(ME, "switch", [id])
			_:
				reason = _ask(ME, action)
		if reason.is_empty():
			worked[action] = worked.get(action, 0) + 1
		if step % 3 == 0:
			machines.tick(0.25 * rng.randi_range(1, 20))
		var now: Dictionary[String, float] = _worth()
		for raw: String in before:
			if absf(now.get(raw, 0.0) - before[raw]) > 0.001:
				fail_test("step %d, %s (%s): %s became %s" % [step, action, reason, before, now])
				return
	assert_eq(worked.size(), 11, "every kind of change happened: %s" % worked)


func test_machines_survive_saving() -> void:
	var bench: int = _place("workbench", Vector2(-1.5, 0))
	var chest: int = _place("chest", Vector2(1.5, 0))
	var battery: int = _place("battery", Vector2(0, 2))
	var lamp: int = _place("lamp", Vector2(0, -2))
	_join(battery, lamp)
	bag.add("iron", 50)
	_ask(ME, "make", [bench, "hinge", 4])
	_ask(ME, "put", [chest, "wood", 123])
	_ask(ME, "share", [chest, true])
	built.devices[battery].charge = 1234.5
	_run(3.0)
	var copy: WorldState = WorldState.decode(WorldState.encode(world.state.snapshot(64)))
	assert_eq(copy.builds.devices.size(), 4)
	for id: int in built.devices:
		assert_eq(copy.builds.devices[id].to_data(), built.devices[id].to_data())
	assert_eq(copy.builds.cables, built.cables)


func test_a_fallen_machine_stops_but_keeps_its_things() -> void:
	assert_eq(_ask(ME, "build", [[], [
		_block(Vector3(0.5, 2, 0.5), Vector3(0, 1.7, 0)), _block(Vector3(3, 0.2, 3), Vector3(0, 2.8, 0)),
	]]), "")
	var bench: Dictionary = _machine("workbench", Vector2.ZERO)
	bench["pos"] += Vector3(0, 2.2, 0)
	bag.add("workbench", 1)
	bag.add("iron", 10)
	assert_eq(_ask(ME, "build", [[], [bench]]), "")
	var id: int = built.devices.keys()[0]
	_ask(ME, "make", [id, "hinge", 5])
	_run(2.0)
	var leg: int = 0
	for part: int in built.parts:
		if Vector3(built.parts[part]["size"]).is_equal_approx(Vector3(0.5, 2, 0.5)):
			leg = part
	assert_eq(_ask(ME, "build", [[leg], []]), "")
	assert_gt(built.loose_with(id), 0)
	_run(10.0)
	assert_eq(built.devices[id].store.count_of("hinge"), 1)
	assert_eq(world.machines.status_of(id), "It fell down, so it doesn't work")
	await wait_seconds(1.5)
	assert_eq(_ask(ME, "take", [id, "hinge", 1]), "")
	assert_eq(_ask(ME, "cancel", [id, 0]), "")
	assert_eq(bag.count_of("hinge"), 1)


func test_a_bigger_room_works_faster() -> void:
	var bench: int = _place("workbench", Vector2.ZERO)
	bag.add("iron", 100)
	_ask(ME, "make", [bench, "hinge", 1])
	assert_eq(built.devices[bench].speed, 1.0, "outside")
	var room: Array = []
	for side: float in [-1.0, 1.0]:
		room.append(_block(Vector3(0.1, 3, 6), Vector3(side * 2.95, 2.2, 0)))
		room.append(_block(Vector3(5.8, 3, 0.1), Vector3(0, 2.2, side * 2.95)))
	room.append(_block(Vector3(6, 0.1, 6), Vector3(0, 3.75, 0)))
	assert_eq(_ask(ME, "build", [[], room]), "")
	await wait_physics_frames(3)
	_ask(ME, "make", [bench, "hinge", 1])
	assert_between(built.devices[bench].speed, 1.05, 1.15, "a room of about 34 square metres")


func test_an_oil_pump_needs_an_oil_spot() -> void:
	var found: Vector3 = Vector3.INF
	var count: int = 0
	for x: int in range(-50, 50):
		for z: int in range(-50, 50):
			for oil: Vector3 in world.gen.oil_in_chunk(Vector2i(x, z)):
				count += 1
				found = oil
				var biome: String = world.gen.biome_id(world.gen.column_at(oil.x, oil.z).biome)
				if biome not in ["desert", "swamp"]:
					fail_test("oil in the %s" % biome)
	assert_gt(count, 50, "enough oil on the map: %d" % count)
	assert_true(world.gen.is_oil_near(found + Vector3(1, 1, 0)))
	assert_false(world.gen.is_oil_near(found + Vector3(5, 1, 0)))
	var pump: int = _place("pump", Vector2(-1.5, 0))
	assert_eq(world.machines.problem_with(pump), "It has to stand on an oil spot")
	# Moved there, with power from a crank.
	var crank: int = _place("hand_crank", Vector2(1.5, 0))
	_join(pump, crank)
	_ask(ME, "switch", [crank])
	var part: Dictionary = built.parts[pump].duplicate()
	part["pos"] = found + Vector3.UP
	built.change([pump], [part])
	_run(4.0)
	assert_eq(built.devices[pump].store.count_of("oil"), 20, "5 a second")


func test_impossible_requests_are_refused() -> void:
	var chest: int = _place("chest", Vector2.ZERO)
	var before: Dictionary = bag.to_data()
	for request: Array in [
		["switch", [99999]], ["switch", [chest]], ["put", [chest, "gold", 5]], ["put", [chest, "wood", -5]],
		["put", [chest, "nonsense", 1]], ["take", [chest, "wood", 1]], ["take", [chest, "wood", -1]],
		["make", [chest, "hinge", 1]], ["make", [chest, "", 0]], ["cancel", [chest, -1]], ["cancel", [chest, 0]],
		["cable", [chest, 99999]], ["cut_cable", [5]], ["cut_cable", [-5]], ["craft", ["hinge"]],
		["craft", ["battery"]], ["share", [99999, true]],
	]:
		assert_ne(_ask(ME, request[0], request[1]), "", str(request))
	var fake: Dictionary = _machine("chest", Vector2(2, 2))
	for change: Array in [
		["mat", "stone_axe"], ["mat", "nonsense"], ["mat", 5], ["shape", 5], ["size", Vector3.ONE * NAN],
		["pos", "here"], ["mat", ["chest"]],
	]:
		var wrong: Dictionary = fake.duplicate()
		wrong[change[0]] = change[1]
		assert_ne(_ask(ME, "build", [[], [wrong]]), "", str(change))
	assert_eq(bag.to_data(), before)


func test_many_machines_stay_quick() -> void:
	var added: Array = []
	for i: int in 400:
		var part: Dictionary = _machine(["lamp", "battery", "solar_panel", "workbench"][i % 4], Vector2.ZERO)
		part["pos"] += Vector3(i % 20, 0, i / 20) * 2.5
		part["id"] = built.new_id()
		part["cost"] = 1
		added.append(part)
	built.change([], added)
	for i: int in added.size():
		built.set_device(added[i]["id"], Device.new(added[i]["id"], added[i]["mat"]))
		if i >= 4 and i % 4 != 3:
			built.set_cable(built.new_id(), {"a": added[i]["id"], "b": added[i - 4]["id"], "wire": 3})
	machines.tick(0.25)
	var times: Array[float] = []
	for i: int in 41:
		var from: int = Time.get_ticks_usec()
		machines.tick(0.25)
		times.append((Time.get_ticks_usec() - from) / 1000.0)
	times.sort()
	gut.p("400 machines take %.1f ms, four times a second" % times[20])
	assert_lt(times[20], 12.0)


func test_the_window_and_tools_work() -> void:
	var bench: int = _place("workbench", Vector2.ZERO)
	bag.add("iron", 10)
	world.machine_screen.use(bench)
	assert_true(world.machine_screen.visible)
	world.machine_screen._make("hinge")
	assert_eq(built.devices[bench].jobs.size(), 1)
	_run(2.0)
	world.machine_screen.refresh()
	assert_eq(world.machine_screen._inside.get_child_count(), 1)
	world.machine_screen._move("take", "hinge")
	assert_eq(bag.count_of("hinge"), 1)
	assert_eq(_ask(ME, "build", [[bench], []]), "")
	world.machine_screen.refresh()
	assert_false(world.machine_screen.visible, "closes when the machine is gone")
	bag.add("chest", 1)
	var tools: BuildTools = world.build_tools
	tools.place_machine("chest")
	assert_true(tools.is_on)
	assert_eq(tools.draft["mat"], "chest")
	for i: int in 30:
		tools.resize(1)
	assert_almost_eq(tools.draft["size"].x, 2.0, 0.01, "no bigger than its limit")
	tools.choose_shape("wedge")
	assert_eq(tools.draft["mat"], "wood", "back to what it was")
