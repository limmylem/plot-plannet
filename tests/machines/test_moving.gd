extends GutTest
## Karts, lifts, doors and everything else that moves, in a real world and through
## the real Host.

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


# Lets a joint move, from close enough.
func _set_free(id: int) -> void:
	var was: Vector3 = world.player.position
	world.player.position = built.part_now(id)["pos"] + Vector3(1.5, 0, 1.5)
	assert_eq(_ask(ME, "switch", [id]), "")
	world.player.position = was


func _place(id: int) -> Vector3:
	return built.part_now(id)["pos"]


func test_a_kart_drives() -> void:
	spot.y = world.gen.height_at(spot.x, spot.z) - 0.1
	var ids: Array[int] = _example("kart")
	_set_free(ids[0])
	assert_eq(built.rigs[ids[0]].size(), 1, "all of it is one body")
	await wait_physics_frames(90)
	var start: Vector3 = _place(ids[1])
	gut.p("at rest: %s, tilt %s" % [start - spot, Basis(built.part_now(ids[1])["rot"]).y])
	assert_between(world.ground_distance(start), 0.05, 0.9, "it stands on its wheels")
	assert_gt(Basis(built.part_now(ids[1])["rot"]).y.y, 0.9, "upright")
	await wait_physics_frames(60)
	assert_lt(_place(ids[1]).distance_to(start), 0.1, "and stays there")

	_stand(start - spot + Vector3(1.5, 0.5, 0.5))
	assert_eq(_ask(ME, "switch", [ids[6]]), "")
	assert_eq(world.player.seat, ids[6])
	world.player.auto_move = Vector2(0, -1)
	var fastest: float = 0.0
	for i: int in 24:
		await wait_physics_frames(10)
		fastest = maxf(fastest, world.builds.loose.body_of(built.loose_with(ids[1])).linear_velocity.length())
	gut.p("after 4 s: %s, fastest %.1f m/s, up %s" % [
		_place(ids[1]) - start, fastest, Basis(built.part_now(ids[1])["rot"]).y])
	assert_gt((start - _place(ids[1])).z, 10.0, "forward is where the seat faces")
	assert_gt(fastest, 6.0)
	assert_lt(world.player.position.distance_to(_place(ids[6])), 1.5, "the driver comes along")
	assert_lt(built.devices[ids[9]].charge, 200000.0, "it uses the battery")

	var ahead: Vector3 = Basis(built.part_now(ids[1])["rot"]) * Vector3.FORWARD
	world.player.auto_move = Vector2(1, -0.5)
	await wait_physics_frames(60)
	var turned: float = ahead.signed_angle_to(Basis(built.part_now(ids[1])["rot"]) * Vector3.FORWARD, Vector3.UP)
	gut.p("turned %.2f" % turned)
	assert_lt(turned, -0.3, "right is clockwise")
	assert_gt(Basis(built.part_now(ids[1])["rot"]).y.y, 0.7, "still upright")

	world.player.auto_move = Vector2.ZERO
	assert_eq(_ask(ME, "get_up"), "")
	assert_eq(world.player.seat, 0)
	await wait_physics_frames(200)
	var body: LooseBuild = world.builds.loose.body_of(built.loose_with(ids[1]))
	assert_lt(body.linear_velocity.length(), 0.3, "nobody drives, so it stops")
	_set_free(ids[0])
	assert_true(built.rigs.is_empty())
	assert_almost_eq(_place(ids[1]), spot + Vector3(0, 0.7, 0), Vector3.ONE * 0.001, "back on its stand")


func test_a_lift_goes_up_and_down() -> void:
	var ids: Array[int] = _example("lift")
	_set_free(ids[1])
	_stand(Vector3(0, 1.3, 0))
	await wait_physics_frames(60)
	assert_almost_eq(_place(ids[2]).y, spot.y + 1.1, 0.05, "it stays down until it's told")
	assert_eq(_ask(ME, "switch", [ids[4]]), "")
	await wait_physics_frames(260)
	gut.p("up: %s, player %s" % [_place(ids[2]) - spot, world.player.position - spot])
	assert_almost_eq(_place(ids[2]).y, spot.y + 4.1, 0.05)
	assert_almost_eq(world.player.position.y, spot.y + 4.2, 0.1, "with the player on it")
	built.devices[ids[4]].is_on = false
	await wait_physics_frames(260)
	assert_almost_eq(_place(ids[2]).y, spot.y + 1.1, 0.05)


func test_a_secret_door_opens_for_the_code() -> void:
	var ids: Array[int] = _example("secret_door")
	_set_free(ids[1])
	_stand(Vector3(0.6, 0.55, -1.5))
	await wait_physics_frames(60)
	var shut: Vector3 = _place(ids[3])
	assert_almost_eq(shut, spot + Vector3(0, 1.5, 0), Vector3.ONE * 0.03)
	assert_eq(_ask(ME, "enter_code", [ids[10], "9999"]), MachineHost.WRONG_CODE)
	assert_eq(_ask(ME, "enter_code", [ids[10], ExampleBuilds.CODE]), "")
	await wait_physics_frames(120)
	gut.p("open: %s" % (_place(ids[3]) - shut))
	assert_almost_eq(_place(ids[3]).x, shut.x - 1.0, 0.05, "it slides away")
	_stand(Vector3(0, 0.55, -1.2))
	world.player.auto_move = Vector2(0, 1)
	world.player.rotation.y = 0.0
	await wait_physics_frames(40)
	world.player.auto_move = Vector2.ZERO
	assert_gt(world.player.position.z, spot.z + 0.4, "and lets the player through")
	built.devices[ids[10]].wound = 0.0
	await wait_physics_frames(120)
	assert_almost_eq(_place(ids[3]).x, shut.x, 0.05)
