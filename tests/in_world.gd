extends GutTest
## A real world for tests that build machines through the real Host.

const ME: String = GameWorld.LOCAL_PLAYER
const ANA: String = "p_ana"

var world: GameWorld
var built: BuildState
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
	bag = world.state.player(ME).inventory
	var start: Vector3 = world.gen.find_start()
	var away: Vector3 = (start - world.gen.posts[0].origin) * Vector3(1, 0, 1)
	spot = start + away.normalized() * 6.0
	spot.y = world.gen.height_at(spot.x, spot.z) + 0.2
	home = world.gen.chunk_at(spot)


func after_all() -> void:
	world.close()
	await wait_process_frames(2)
	world.queue_free()
	await wait_process_frames(2)


func before_each() -> void:
	spot.y = world.gen.height_at(spot.x, spot.z) + 0.2
	world.host.rigs.leave(ME)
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
	world.state.drops.clear()
	world.state.set_creative(false, true)
	bag.max_units = 1000000
	var slots: Array[Dictionary] = []
	for i: int in 60:
		slots.append({})
	bag.slots = slots
	bag.load_data({"materials": {"wood": 5000, "stone": 5000, "iron": 500}, "slots": []})
	world.build_tools.set_on(false)
	world.player.auto_move = Vector2.ZERO
	_stand(Vector3(0, 0.3, 4))


func _stand(at: Vector3) -> void:
	world.player.position = spot + at
	world.player.velocity = Vector3.ZERO


func _ask(who: String, action: String, args: Array = []) -> String:
	world.host._budgets.clear()
	world.host._ready_at.clear()
	return world.host.handle(who, action, args)


func _block(size: Vector3, at: Vector3, on: int = 0) -> Dictionary:
	var part: Dictionary = {
		"shape": "block", "mat": "wood", "size": size, "pos": spot + at, "rot": Quaternion.IDENTITY,
		"color": 0xA8794B, "finish": "matte",
	}
	if on != 0:
		part["on"] = on
	return part


# Builds one of the examples the way a player would. Returns its ids in order.
func _example(id: String) -> Array[int]:
	var parts: Array[Dictionary] = ExampleBuilds.parts_of(id)
	for part: Dictionary in parts:
		part["pos"] += spot
		if Parts.is_device(part):
			bag.add(part["mat"], 1)
	bag.add("copper_wire", 50)
	var before: int = built.new_id()
	assert_eq(_ask(ME, "build", [[], parts]), "", id)
	var ids: Array[int] = []
	for i: int in parts.size():
		ids.append(before + 1 + i)
	for wire: Array in ExampleBuilds.wires_of(id):
		if wire[2] == "":
			assert_eq(_ask(ME, "cable", [ids[wire[0]], ids[wire[1]]]), "")
		else:
			assert_eq(_ask(ME, "wire", [ids[wire[0]], ids[wire[1]], wire[2]]), "")
	for setting: Array in ExampleBuilds.settings_of(id):
		assert_eq(_ask(ME, "set_up", [ids[setting[0]], setting[1], setting[2]]), "")
	for part_id: int in ids:
		if built.devices.has(part_id) and built.devices[part_id].kind() == "battery":
			built.devices[part_id].charge = built.devices[part_id].info()["joules"]
	return ids


# Asks for something that can only be done from close by.
func _ask_near(id: int, action: String, args: Array) -> void:
	var was: Vector3 = world.player.position
	world.player.position = built.part_now(id)["pos"] + Vector3(1.5, 0, 1.5)
	assert_eq(_ask(ME, action, args), "", action)
	world.player.position = was


# Lets a joint move, or puts it back.
func _set_free(id: int) -> void:
	_ask_near(id, "switch", [id])


func _place(id: int) -> Vector3:
	return built.part_now(id)["pos"]


func _machine(item: String, at: Vector3, up: Vector3 = Vector3.UP, on: int = 0) -> Dictionary:
	var part: Dictionary = _block(DataFile.to_vector3(Device.info_of(item)["size"]), at, on)
	part["shape"] = Parts.DEVICE
	part["mat"] = item
	part["rot"] = Parts.mounted(up, Quaternion.IDENTITY)
	return part


# Builds these as one step. Returns their ids in order.
func _build(parts: Array) -> Array[int]:
	for part: Dictionary in parts:
		if Parts.is_device(part):
			bag.add(part["mat"], 1)
	var before: int = built.new_id()
	assert_eq(_ask(ME, "build", [[], parts]), "")
	var ids: Array[int] = []
	for i: int in parts.size():
		ids.append(before + 1 + i)
	return ids


func _wire(from: int, to: int, port: String) -> void:
	bag.add("copper_wire", 10)
	assert_eq(_ask(ME, "wire", [from, to, port]), "")


func _choose(id: int, key: String, value: String) -> void:
	_ask_near(id, "set_up", [id, key, value])


func _device(id: int) -> Device:
	return built.devices[id]
