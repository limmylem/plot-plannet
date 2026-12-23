extends GutTest
## Runs the real world and its host: gathering, dropping, and saving at any
## moment without gaining or losing anything.

const ME: String = GameWorld.LOCAL_PLAYER
const LOAD_TIMEOUT_S: float = 60.0
const CHUNK_M: int = 32

var world: GameWorld
var player: Player
var bag: Inventory
var spot: Vector3


func before_all() -> void:
	Worlds.root = "user://test_gathering"
	SaveStore.remove_folder(Worlds.root)
	App.world_state = WorldState.new(App.SMOKE_SEED)
	App.world_folder = "world_1"
	await _open()
	spot = player.position


func after_all() -> void:
	await _close()
	App.world_folder = ""
	SaveStore.remove_folder(Worlds.root)


func before_each() -> void:
	bag.load_data({"materials": {}, "slots": []})
	world.state.player(ME).selected_slot = 0
	world.state.player(ME).leftovers.clear()
	world.state.drops.clear()
	player.position = spot
	player.velocity = Vector3.ZERO


func _open() -> void:
	world = load(App.GAME_WORLD).instantiate()
	add_child(world)
	await wait_until(func() -> bool: return world.is_loaded, LOAD_TIMEOUT_S)
	player = world.player
	bag = world.state.player(ME).inventory
	await wait_until(player.is_on_floor, 10.0)


func _close() -> void:
	world.close()
	await wait_process_frames(2)
	world.queue_free()
	await wait_process_frames(2)


# Skips the wait between two actions.
func _rest() -> void:
	world.host._ready_at.clear()


func _dig(at: Vector3) -> String:
	_rest()
	return world.host.request_dig(ME, at)


# Moves next to the nearest standing plant and returns {"chunk", "plant"}.
func _go_to_plant(is_tree: bool) -> Dictionary:
	var home: Vector2i = world.gen.chunk_at(spot)
	var best: Dictionary = {}
	var nearest: float = INF
	for x: int in range(-1, 2):
		for z: int in range(-1, 2):
			for plant: WorldGen.Plant in world.plants.standing_in(home + Vector2i(x, z)):
				var distance: float = plant.transform.origin.distance_to(spot)
				if plant.is_tree == is_tree and distance < nearest:
					nearest = distance
					best = {"chunk": home + Vector2i(x, z), "plant": plant}
	player.position = best["plant"].transform.origin + Vector3(0, 0.6, 1.2)
	return best


# Everything of one kind in the whole world, carried or lying about.
func _total(state: WorldState, id: String) -> int:
	var total: int = 0
	for someone: PlayerState in state.players.values():
		total += someone.inventory.count_of(id)
	for drop: Dictionary in state.drops.values():
		total += drop["count"] if drop["id"] == id else 0
	return total


func test_host_refuses_bad_digs() -> void:
	var ground: Vector3 = spot + Vector3(-2, -0.4, 0)
	assert_ne(_dig(ground), "", "bare hands")
	bag.add("stone_axe", 1)
	assert_ne(_dig(ground), "", "an axe")
	bag.take_slot(0)
	bag.add("stone_pick", 1)
	assert_eq(_dig(spot + Vector3(20, -0.5, 0)), Host.TOO_FAR)
	assert_eq(_dig(Vector3(NAN, 0, 0)), Host.TOO_FAR)
	assert_eq(_dig(Vector3(INF, 0, 0)), Host.TOO_FAR)
	assert_ne(_dig(spot + Vector3(0, 3.5, 0)), "", "nothing but air")
	player.position.y = world.gen.bedrock + 1.5
	assert_string_contains(_dig(player.position), "Bedrock")
	player.position = spot
	bag.add("wood", 400)
	assert_eq(_dig(ground), Host.BACKPACK_FULL)
	assert_true(world.is_solid(ground), "a refused dig changes nothing")
	bag.remove("wood", 400)
	assert_eq(_dig(ground), "", "a fair dig")
	assert_eq(world.host.request_dig(ME, ground + Vector3.DOWN * 0.4), Host.TOO_FAST)


func test_digging_gives_20_units_per_cubic_metre_and_never_more() -> void:
	bag.add("stone_shovel", 1)
	var before: VoxelBuffer = world.copy_ground(Vector3i(spot.floor()) + Vector3i(-8, -8, -8), 16)
	for i: int in 12:
		# The same few places again and again.
		_dig(spot + Vector3(2 + (i % 3) * 0.5, -0.5 - (i / 3) * 0.5, 1))
	var after: VoxelBuffer = world.copy_ground(Vector3i(spot.floor()) + Vector3i(-8, -8, -8), 16)
	var volume: float = 0.0
	for i: int in 4096:
		var at: Vector3i = Vector3i(i % 16, (i / 16) % 16, i / 256)
		var was: float = before.get_voxel_f(at.x, at.y, at.z, VoxelBuffer.CHANNEL_SDF)
		var now: float = after.get_voxel_f(at.x, at.y, at.z, VoxelBuffer.CHANNEL_SDF)
		volume += clampf(0.5 - was, 0, 1) - clampf(0.5 - now, 0, 1)
	gut.p("%.2f m³ gave %d units" % [volume, bag.units_used()])
	assert_gt(volume, 2.0)
	assert_almost_eq(float(bag.units_used()), volume * 20.0, 1.5)


func test_ore_needs_a_good_enough_pick() -> void:
	# Look for real veins the player can be put next to.
	var tried: Dictionary[String, bool] = {}
	for vein: WorldGen.Vein in _veins_near_spot():
		if tried.has(vein.material) or vein.radius < 1.4:
			continue
		if not world.is_ground_editable(vein.center, 4.0) or not world.is_solid(vein.center):
			continue
		tried[vein.material] = true
		player.position = vein.center + Vector3.DOWN * 1.6
		before_each_bag("stone_shovel")
		assert_ne(_dig(vein.center), "", "a shovel can't take %s" % vein.material)
		before_each_bag("stone_pick")
		var reason: String = _dig(vein.center)
		if Items.tier_of(vein.material) == 1:
			assert_eq(reason, "", vein.material)
			assert_between(bag.count_of(vein.material), 5, 30)
		else:
			assert_string_contains(reason, "better pick")
			assert_eq(bag.units_used(), 0)
	gut.p("tried %s" % [tried.keys()])
	assert_gt(tried.size(), 1)


func before_each_bag(tool_id: String) -> void:
	bag.load_data({"materials": {}, "slots": [{"id": tool_id, "count": 1}]})


func _veins_near_spot() -> Array[WorldGen.Vein]:
	var result: Array[WorldGen.Vein] = []
	var home: Vector2i = world.gen.chunk_at(spot)
	for x: int in range(-3, 4):
		for z: int in range(-3, 4):
			result.append_array(world.gen.veins_in_chunk(home + Vector2i(x, z)))
	return result


func test_a_tree_takes_6_hits_with_an_axe_or_24_by_hand() -> void:
	for tool_id: String in ["stone_axe", ""]:
		bag.load_data({"materials": {}, "slots": [{"id": tool_id, "count": 1}] if tool_id else []})
		var found: Dictionary = _go_to_plant(true)
		var id: int = found["plant"].id
		var hits: int = 0
		while world.plants.find(found["chunk"], id) != null and hits < 50:
			_rest()
			assert_eq(world.host.request_chop(ME, found["chunk"], id), "")
			hits += 1
		assert_eq(hits, 24 if tool_id.is_empty() else 6)
		assert_eq(bag.count_of("wood"), 20)
		_rest()
		assert_eq(world.host.request_chop(ME, found["chunk"], id), Host.NOT_POSSIBLE, "it's gone")
		assert_eq(bag.count_of("wood"), 20)


func test_loose_things_are_picked_up_once_and_grow_back_after_3_days() -> void:
	var found: Dictionary = _go_to_plant(false)
	var plant: WorldGen.Plant = found["plant"]
	_rest()
	assert_eq(world.host.request_pick_plant(ME, found["chunk"], plant.id), "")
	assert_eq(bag.units_used(), plant.amount)
	_rest()
	assert_eq(world.host.request_pick_plant(ME, found["chunk"], plant.id), Host.NOT_POSSIBLE)
	assert_eq(bag.units_used(), plant.amount)

	var now: float = world.state.minutes
	world.state.minutes = now + 3 * 24 - 0.1
	assert_null(world.plants.find(found["chunk"], plant.id), "not quite 3 days")
	world.state.minutes = now + 3 * 24 + 0.1
	assert_true(found["chunk"] in world.state.regrow(3 * 24, world.plants._is_covered))
	assert_not_null(world.plants.find(found["chunk"], plant.id))
	world.state.minutes = now


func test_plants_too_far_away_are_refused() -> void:
	var found: Dictionary = _go_to_plant(true)
	player.position += Vector3(8, 0, 0)
	_rest()
	assert_eq(world.host.request_chop(ME, found["chunk"], found["plant"].id), Host.TOO_FAR)


func test_a_tree_falls_when_its_ground_is_dug_away() -> void:
	bag.add("stone_shovel", 1)
	var found: Dictionary = _go_to_plant(true)
	var id: int = found["plant"].id
	var base: Vector3 = found["plant"].transform.origin
	for i: int in 6:
		if world.plants.find(found["chunk"], id) != null:
			_dig(base + Vector3.DOWN * 0.3 * i)
	assert_null(world.plants.find(found["chunk"], id))
	assert_eq(_total(world.state, "wood"), 20, "its wood is on the ground")
	world.state.minutes += 1000.0
	assert_null(world.plants.find(found["chunk"], id), "nothing grows back in a hole")
	world.state.minutes -= 1000.0


func test_dropped_things_land_and_can_be_picked_up_once() -> void:
	bag.add("stone", 30)
	player.look_toward(player.eye_position() + Vector3(1, -0.4, 0))
	assert_eq(world.host.request_drop_material(ME, "stone", 31), Host.NOT_POSSIBLE)
	assert_eq(world.host.request_drop_material(ME, "stone", -5), Host.NOT_POSSIBLE)
	assert_eq(world.host.request_drop_material(ME, "stone", 30), "")
	var number: int = world.state.drops.keys()[0]
	await wait_seconds(1.5)
	var at: Vector3 = world.state.drops[number]["position"]
	assert_almost_eq(at.y, world.gen.height_at(at.x, at.z), 0.6, "lying on the ground")
	player.look_toward(at)
	await wait_physics_frames(2)
	assert_eq(player.tools.pick_up_target().get("drop", -1), number, "found by looking at it")
	bag.add("wood", 380)
	_rest()
	assert_eq(world.host.request_pick_drop(ME, number), "", "takes what fits")
	assert_eq(bag.count_of("stone"), 20)
	assert_eq(_total(world.state, "stone"), 30)
	bag.remove("wood", 380)
	_rest()
	assert_eq(world.host.request_pick_drop(ME, number), "")
	_rest()
	assert_eq(world.host.request_pick_drop(ME, number), Host.NOT_POSSIBLE)
	assert_eq(bag.count_of("stone"), 30)


func test_things_dropped_together_land_apart() -> void:
	bag.add("stone", 60)
	player.look_toward(player.eye_position() + Vector3(1, -0.4, 0))
	for i: int in 3:
		assert_eq(world.host.request_drop_material(ME, "stone", 20), "")
	await wait_seconds(1.5)
	var at: Array = world.state.drops.values().map(
		func(drop: Dictionary) -> Vector3: return drop["position"]
	)
	for pair: Array in [[0, 1], [0, 2], [1, 2]]:
		assert_gt(at[pair[0]].distance_to(at[pair[1]]), 0.2)


func test_random_play_with_saves_and_crashes_never_changes_the_totals() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	bag.add("stone", 200)
	bag.add("wood", 100)
	bag.add("fibre", 60)
	bag.add("torch", 31)
	var recipes: Array[Dictionary] = world.rules.recipes.values()
	var host: Host = world.host
	var wanted: Dictionary[String, int] = {}
	for id: String in ["stone", "wood", "fibre", "torch", "stone_axe", "stone_pick"]:
		wanted[id] = _total(world.state, id)
	var worked: int = 0
	var store: SaveStore = Worlds.store_for("random")
	for i: int in 600:
		_rest()
		var reason: String = "none"
		match rng.randi_range(0, 5):
			0:
				var id: String = ["stone", "wood", "fibre"][rng.randi_range(0, 2)]
				reason = host.request_drop_material(ME, id, rng.randi_range(-5, 60))
			1:
				reason = host.request_drop_slot(ME, rng.randi_range(-2, 26))
			2, 3:
				if not world.state.drops.is_empty():
					var numbers: Array[int] = world.state.drops.keys()
					reason = host.request_pick_drop(ME, numbers[rng.randi() % numbers.size()])
			4:
				reason = host.request_swap_slots(ME, rng.randi_range(-1, 25), rng.randi_range(-1, 25))
			5:
				var recipe: Dictionary = recipes[rng.randi() % recipes.size()]
				reason = host.request_craft(ME, recipe["id"])
				if reason.is_empty():
					for id: String in recipe["needs"]:
						wanted[id] = wanted.get(id, 0) - int(recipe["needs"][id])
					wanted[recipe["id"]] = wanted.get(recipe["id"], 0) + int(recipe["makes"])
		worked += int(reason.is_empty())
		for id: String in wanted:
			if _total(world.state, id) != wanted[id]:
				fail_test("%s changed at step %d" % [id, i])
				return
		if i % 40 == 0:
			# Save, then load it as if the game had just been killed.
			store.write(WorldState.encode(world.state.snapshot(CHUNK_M)), {})
			var loaded: WorldState = WorldState.decode(store.read()["parts"])
			for id: String in wanted:
				assert_eq(_total(loaded, id), wanted[id], id)
	gut.p("%d of 600 requests worked" % worked)
	assert_gt(worked, 200)


func test_save_quit_and_load_gives_back_the_same_world() -> void:
	bag.add("stone_pick", 1)
	bag.add("torch", 3)
	var hole: Vector3 = spot + Vector3(0, -0.4, -2.5)
	assert_eq(_dig(hole), "")
	assert_eq(world.host.request_drop_slot(ME, 1), "")
	var found: Dictionary = _go_to_plant(false)
	_rest()
	assert_eq(world.host.request_pick_plant(ME, found["chunk"], found["plant"].id), "")
	player.rotation.y = 1.25
	player.pitch = -0.3
	# Let the player and the torches come to rest.
	await wait_seconds(2.0)

	assert_true(world.save_before_leaving())
	var before: Dictionary[String, PackedByteArray] = WorldState.encode(
		world.state.snapshot(CHUNK_M)
	)
	var corner: Vector3i = Vector3i(hole.floor()) - Vector3i.ONE * 8
	var ground: VoxelBuffer = world.copy_ground(corner, 16)
	var at: Vector3 = player.position
	var minutes: float = world.state.minutes
	await _close()

	var saved: Dictionary = Worlds.store_for("world_1").read()
	assert_eq(saved["skipped"], 0)
	var loaded: WorldState = WorldState.decode(saved["parts"])
	var again: Dictionary[String, PackedByteArray] = WorldState.encode(loaded.snapshot(CHUNK_M))
	for part: String in before:
		# The rough far-away ground may still have been on its way.
		if part in [WorldState.WORLD_PART, WorldState.PLAYERS_PART]:
			assert_true(again[part] == before[part], part)
	assert_eq(loaded.drops, world_drops(before))
	App.world_state = loaded
	await _open()

	assert_almost_eq(world.state.minutes, minutes, 0.2)
	assert_almost_eq(player.position, at, Vector3.ONE * 0.05)
	assert_almost_eq(player.rotation.y, 1.25, 0.001)
	assert_almost_eq(player.pitch, -0.3, 0.001)
	assert_eq(bag.count_of("stone_pick"), 1)
	assert_eq(_total(world.state, "torch"), 3)
	assert_null(world.plants.find(found["chunk"], found["plant"].id), "still picked")
	await wait_until(func() -> bool: return world.is_ground_editable(hole, 9.0), LOAD_TIMEOUT_S)
	var ground_now: VoxelBuffer = world.copy_ground(corner, 16)
	var different: int = 0
	for i: int in 4096:
		var cell: Vector3i = Vector3i(i % 16, (i / 16) % 16, i / 256)
		if (
			ground.get_voxel(cell.x, cell.y, cell.z, VoxelBuffer.CHANNEL_SDF)
			!= ground_now.get_voxel(cell.x, cell.y, cell.z, VoxelBuffer.CHANNEL_SDF)
		):
			different += 1
	assert_eq(different, 0, "every piece of ground is identical")


func world_drops(parts: Dictionary[String, PackedByteArray]) -> Dictionary[int, Dictionary]:
	return WorldState.decode(parts).drops


func test_saves_from_a_newer_version_are_not_opened() -> void:
	var parts: Dictionary[String, Dictionary] = WorldState.new(1).snapshot(CHUNK_M)
	parts[WorldState.WORLD_PART]["format"] = WorldState.FORMAT + 1
	assert_null(WorldState.decode(WorldState.encode(parts)))
