extends GutTest
## Building through the real Host: what holds, what falls, what it costs, undo,
## permissions, and a small house built with the player's own tools.

const ME: String = GameWorld.LOCAL_PLAYER
const ANA: String = "p_ana"

var world: GameWorld
var built: BuildState
var tools: BuildTools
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
	tools = world.build_tools
	bag = world.state.player(ME).inventory
	bag.max_units = 1000000
	# Next to the start, on the side away from the trading post.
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
	for number: int in built.loose.keys():
		built.set_loose(number, {})
	built.change(built.parts.keys(), [])
	world.host.building._undo.clear()
	world.host.building._redo.clear()
	world.state.land.chunks.clear()
	bag.load_data({"materials": {"wood": 5000, "stone": 5000}, "slots": []})
	tools.set_on(false)
	tools._turn = Quaternion.IDENTITY
	tools.choose_shape("block")
	world.player.position = spot + Vector3(0, 0.3, 9)
	world.player.velocity = Vector3.ZERO


func _part(size: Vector3, at: Vector3, shape: String = "block", mat: String = "wood") -> Dictionary:
	return {
		"shape": shape, "mat": mat, "size": size, "pos": spot + at, "rot": Quaternion.IDENTITY,
		"color": 0xA8794B, "finish": "matte",
	}


func _ask(who: String, action: String, args: Array = []) -> String:
	world.host._budgets.clear()
	world.host._ready_at.clear()
	return world.host.handle(who, action, args)


func _build(add: Array, remove: Array = []) -> String:
	return _ask(ME, "build", [remove, add])


func _at(offset: Vector3) -> int:
	for id: int in built.parts:
		if Vector3(built.parts[id]["pos"]).distance_to(spot + offset) < 0.01:
			return id
	return 0


# What was built, without the order it was built in.
func _picture() -> String:
	var ids: Array = built.parts.keys()
	ids.sort()
	var lines: PackedStringArray = []
	for id: int in ids:
		var welds: Array = Array(built.welds[id])
		welds.sort()
		lines.append("%s %s %s" % [var_to_str(built.parts[id]), welds, built.grounded.has(id)])
	return "\n".join(lines)


func _worth() -> Dictionary[String, int]:
	var total: Dictionary[String, int] = Parts.costs(built.parts.values())
	for section: Dictionary in built.loose.values():
		var more: Dictionary[String, int] = Parts.costs(section["parts"])
		for id: String in more:
			total[id] = total.get(id, 0) + more[id]
	for id: String in ["wood", "stone"]:
		total[id] = total.get(id, 0) + bag.count_of(id)
	return total


func test_placing_needs_something_to_hold_on_to() -> void:
	assert_eq(_build([_part(Vector3.ONE, Vector3(0, 5, 0))]), BuildHost.NOT_HELD)
	assert_eq(bag.count_of("wood"), 5000, "a refusal costs nothing")
	assert_eq(_build([_part(Vector3.ONE, Vector3(0, 0.4, 0))]), "")
	assert_eq(bag.count_of("wood"), 4980)
	assert_eq(_build([_part(Vector3.ONE, Vector3(0, 1.4, 0))]), "", "on top of the other")
	assert_eq(_build([_part(Vector3.ONE, Vector3(1.05, 1.4, 0))]), BuildHost.NOT_HELD, "5 cm away")
	assert_eq(_build([_part(Vector3.ONE, Vector3(1.0, 1.4, 0))]), "", "side by side")
	assert_eq(_build([_part(Vector3.ONE, Vector3(1.0, 1.4, 0))]), "There is already one exactly there")


func test_costs_are_taken_and_given_back() -> void:
	bag.load_data({"materials": {"wood": 23}, "slots": []})
	var wall: Dictionary = _part(Vector3(4, 3, 0.1), Vector3(0, 1.4, 0), "plate")
	assert_eq(_build([wall]), "You need 1 more wood")
	bag.add("wood", 1)
	assert_eq(_build([wall]), "")
	assert_eq(bag.count_of("wood"), 0)
	assert_eq(_build([], [built.parts.keys()[0]]), "")
	assert_eq(bag.count_of("wood"), 24)
	assert_true(built.parts.is_empty())
	bag.max_units = 30
	_build([wall])
	bag.add("stone", 20)
	assert_eq(_build([], [built.parts.keys()[0]]), Host.BACKPACK_FULL)
	assert_eq(built.parts.size(), 1, "and the wall stays")
	bag.max_units = 1000000


func test_painting_and_cutting_replace_the_part() -> void:
	_build([_part(Vector3(4, 3, 0.1), Vector3(0, 1.4, 0), "plate")])
	var wall: Dictionary = built.parts.values()[0].duplicate()
	wall["mat"] = "stone"
	assert_eq(_build([wall], [wall["id"]]), "")
	assert_eq([bag.count_of("wood"), bag.count_of("stone")], [5000, 4976])
	wall = built.parts.values()[0].duplicate()
	wall["cuts"] = [{
		"shape": "block", "size": Vector3(1, 2, 0.2), "pos": Vector3(0, -0.5, 0), "rot": Quaternion.IDENTITY,
	}]
	assert_eq(_build([wall], [wall["id"]]), "")
	assert_eq(bag.count_of("stone"), 4980, "4 back for the doorway")
	await wait_physics_frames(2)
	var from: Vector3 = spot + Vector3(0, 1.0, 1)
	assert_true(world.player.tools.ray(from, Vector3.FORWARD, 2.0).is_empty(), "the doorway is open")
	assert_false(world.player.tools.ray(from + Vector3(1, 0, 0), Vector3.FORWARD, 2.0).is_empty())
	assert_eq(built.parts.size(), 1)


func test_things_in_a_hole_only_hold_if_they_touch() -> void:
	var wall: Dictionary = _part(Vector3(4, 3, 0.1), Vector3(0, 1.4, 0), "plate")
	wall["cuts"] = [{
		"shape": "block", "size": Vector3(1, 1, 0.2), "pos": Vector3(0, 0.5, 0), "rot": Quaternion.IDENTITY,
	}]
	_build([wall])
	assert_eq(_build([_part(Vector3.ONE * 0.2, Vector3(0, 1.9, 0))]), BuildHost.NOT_HELD)
	assert_eq(_build([_part(Vector3.ONE * 0.2, Vector3(0, 1.5, 0))]), "")


func test_every_shape_welds_to_a_neighbour() -> void:
	_build([_part(Vector3(8, 1, 1), Vector3(0, 0.4, 0))])
	for shape: String in Parts.shapes():
		var part: Dictionary = _part(Vector3.ONE, Vector3(0, 1.4, 0), shape)
		if Parts.is_drawn(shape):
			part["points"] = PackedVector2Array([Vector2(0, -0.5), Vector2(0.5, -0.5), Vector2(0.3, 0.5)])
		assert_eq(_build([part]), "", shape)
		part["pos"] += Vector3.UP * 0.1
		assert_eq(_build([part]), BuildHost.NOT_HELD if _at(Vector3(0, 1.4, 0)) == 0 else "", shape)
		_ask(ME, "undo")
		_ask(ME, "undo")


func test_what_is_cut_loose_falls_and_can_be_undone() -> void:
	_build([_part(Vector3(0.25, 3, 0.25), Vector3(0, 1.4, 0), "beam")])
	_build([_part(Vector3(3, 0.2, 3), Vector3(0, 3.0, 0), "block", "stone")])
	_build([_part(Vector3.ONE, Vector3(1, 3.6, 0))])
	var before: String = _picture()
	var worth: Dictionary[String, int] = _worth()
	assert_eq(_build([], [_at(Vector3(0, 1.4, 0))]), "")
	assert_eq(built.parts.size(), 0)
	assert_eq(built.loose.size(), 1, "the rest is one loose section")
	assert_eq(_worth(), worth)
	var number: int = built.loose.keys()[0]
	var has_landed: Callable = func() -> bool:
		return Transform3D(built.loose[number]["move"]).origin.y < -2.0 or (
			Transform3D(built.loose[number]["move"]) * (spot + Vector3(0, 3, 0))
		).y < spot.y + 1.5
	assert_true(await wait_until(has_landed, 10.0), "it falls down")
	await wait_seconds(1.5)
	var middle: Vector3 = Transform3D(built.loose[number]["move"]) * (spot + Vector3(0, 3, 0))
	assert_gt(world.ground_distance(middle), -0.5, "and lands on the ground")
	assert_eq(_ask(ME, "undo"), "")
	assert_eq(_picture(), before, "undo puts all of it back")
	assert_true(built.loose.is_empty())
	assert_eq(_worth(), worth)
	assert_eq(_ask(ME, "redo"), "")
	assert_eq(built.loose.size(), 1, "and redo lets it fall again")


func test_fallen_parts_can_be_taken_apart() -> void:
	_build([_part(Vector3(0.25, 3, 0.25), Vector3(0, 1.4, 0), "beam")])
	_build([_part(Vector3(1, 0.2, 1), Vector3(0, 3.0, 0))])
	_build([_part(Vector3(1, 0.2, 1), Vector3(1, 3.0, 0))])
	_build([_part(Vector3(1, 0.2, 1), Vector3(2, 3.0, 0))])
	var worth: Dictionary[String, int] = _worth()
	var middle: int = _at(Vector3(1, 3.0, 0))
	_build([], [_at(Vector3(0, 1.4, 0))])
	assert_eq(_build([], [middle]), "")
	assert_eq(built.loose.size(), 2, "the middle held the two ends together")
	assert_eq(_worth(), worth)
	assert_eq(_build([], [middle]), Host.NOT_POSSIBLE, "only once")


func test_digging_away_the_ground_lets_a_build_fall() -> void:
	# Away from the other tests, because the pit stays.
	var pit: Vector3 = spot + (spot - world.gen.posts[0].origin).normalized() * 9.0
	pit.y = world.gen.height_at(pit.x, pit.z)
	world.player.position = pit + Vector3(1.5, 0.3, 1.5)
	_build([_part(Vector3(0.3, 1, 0.3), pit - spot + Vector3(0, 0.4, 0))])
	assert_eq(built.grounded.size(), 1)
	bag.add("stone_pick", 1)
	world.state.player(ME).selected_slot = 0
	for depth: float in [0.0, 0.6, 1.2]:
		for way: Vector3 in [Vector3.ZERO, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
			_ask(ME, "dig", [pit + way * 0.6 + Vector3.DOWN * depth])
	assert_eq(built.loose.size(), 1)
	assert_true(built.parts.is_empty())


func test_a_hundred_undos_and_redos_change_nothing() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 3
	var start_worth: Dictionary[String, int] = _worth()
	_build([_part(Vector3(8, 0.5, 8), Vector3(0, 0.1, 0))])
	world.host.building._undo.clear()
	var empty: String = _picture()
	var steps: int = 0
	var shapes: Array = Parts.shapes().keys().filter(func(id: String) -> bool: return not Parts.is_drawn(id))
	while steps < 100:
		var ids: Array = built.parts.keys()
		var id: int = ids[rng.randi() % ids.size()]
		var choice: int = rng.randi() % 10
		var reason: String = "-"
		if choice < 6:
			var part: Dictionary = _part(
				Vector3(rng.randf_range(0.2, 1.5), rng.randf_range(0.2, 1.5), rng.randf_range(0.2, 1.5)),
				Vector3(rng.randf_range(-3, 3), rng.randf_range(0.5, 3), rng.randf_range(-3, 3)),
				shapes[rng.randi() % shapes.size()], ["wood", "stone"][rng.randi() % 2]
			)
			part["rot"] = Quaternion.from_euler(Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU)
			reason = _build([part])
		elif choice < 8:
			var painted: Dictionary = built.parts[id].duplicate()
			painted["mat"] = ["wood", "stone"][rng.randi() % 2]
			painted["color"] = rng.randi() & 0xFFFFFF
			reason = _build([painted], [id])
		elif built.parts.size() > 3 and Vector3(built.parts[id]["size"]).x < 8.0:
			reason = _build([], [id])
		steps += int(reason.is_empty())
	assert_eq(_worth(), start_worth, "nothing was lost or made")
	var after: String = _picture()
	assert_ne(after, empty)
	for i: int in 100:
		assert_eq(_ask(ME, "undo"), "", "undo %d" % (i + 1))
	assert_eq(_picture(), empty)
	assert_eq(_ask(ME, "undo"), BuildHost.NOTHING_LEFT % "undo")
	for i: int in 100:
		assert_eq(_ask(ME, "redo"), "", "redo %d" % (i + 1))
	assert_eq(_picture(), after)
	assert_eq(_worth(), start_worth)


func test_a_full_chunk_stays_quick() -> void:
	# 4,000 parts of ten sizes and shapes, as floors and walls 16 parts high.
	var shapes: Array[String] = ["block", "plate", "wedge", "cylinder", "beam"]
	var parts: Array = []
	for i: int in 4000:
		var part: Dictionary = _part(
			Vector3(1, 1, 1), Vector3(i % 16 - 8, i / 256 + 0.4, (i / 16) % 16 - 8), shapes[i % 5],
			["wood", "stone"][i % 2]
		)
		part["cost"] = Parts.cost_of(part)
		part["id"] = built.new_id()
		parts.append(part)
	built.change([], parts)
	for i: int in parts.size():
		built.set_welds(parts[i]["id"], PackedInt32Array([parts[maxi(i - 256, 0)]["id"]]) if i > 255 else PackedInt32Array(), i < 256)
	assert_true(await wait_until(world.builds.is_shown, 20.0))
	bag.load_data({"materials": {"wood": 5000}, "slots": []})
	assert_eq(_build([_part(Vector3.ONE, Vector3(20, 0.4, 0))]), BuildHost.TOO_MANY % 4000)
	var times: Array[int] = []
	for i: int in 10:
		var top: int = parts[3999 - i]["id"]
		var start: int = Time.get_ticks_usec()
		assert_eq(_build([], [top]), "")
		times.append(Time.get_ticks_usec() - start)
		start = Time.get_ticks_usec()
		assert_eq(_ask(ME, "undo"), "")
		times.append(Time.get_ticks_usec() - start)
		await wait_process_frames(3)
	# The middle one, because other programs can make a single one slow.
	times.sort()
	gut.p("A change in a full chunk: %.1f ms, slowest %.1f ms" % [times[10] / 1000.0, times[-1] / 1000.0])
	assert_lt(times[10], 16000, "less than one frame")
	var start: int = Time.get_ticks_usec()
	var saved: Dictionary[String, Dictionary] = world.state.snapshot(64)
	gut.p("Copying it for a save: %.1f ms" % ((Time.get_ticks_usec() - start) / 1000.0))
	assert_lt(Time.get_ticks_usec() - start, 50000)
	gut.p("Its size in a save: %d KB" % (var_to_bytes(saved).size() / 1024))


func test_visitors_cannot_build_remove_or_undo_on_a_plot() -> void:
	world.state.player(ANA).position = spot + Vector3(2, 0.3, 4)
	world.state.player(ANA).inventory.add("wood", 200)
	assert_eq(_ask(ANA, "build", [[], [_part(Vector3.ONE, Vector3(3, 0.4, 0))]]), "", "wild land")
	world.state.land.take(home, ME, 0, 0, true)
	_build([_part(Vector3.ONE, Vector3(0, 0.4, 0))])
	var mine: int = _at(Vector3(0, 0.4, 0))
	assert_eq(_ask(ANA, "build", [[], [_part(Vector3.ONE, Vector3(1, 0.4, 0))]]), Host.NOT_ALLOWED)
	assert_eq(_ask(ANA, "build", [[mine], []]), Host.NOT_ALLOWED)
	assert_eq(_ask(ANA, "undo"), Host.NOT_ALLOWED)
	assert_eq(built.parts.size(), 2)
	world.state.land.set_access(home, ANA, Land.Level.BUILDER)
	assert_eq(_ask(ANA, "undo"), "")
	assert_eq(_ask(ANA, "build", [[mine], []]), "")
	assert_eq(_ask(ME, "undo"), BuildHost.CHANGED, "someone else removed it")


func test_impossible_requests_are_refused() -> void:
	_build([_part(Vector3.ONE, Vector3(0, 0.4, 0))])
	var id: int = built.parts.keys()[0]
	var before: String = _picture()
	for fake: Array in [
		[[], []], [[id, id], []], [[999999], []], [["x"], []], [[id, 999999], []], [[], [5]], [[], [{}]],
		[[], [_part(Vector3.ONE, Vector3(300, 0, 0))]], [[], [_part(Vector3.ONE * 50.0, Vector3.ZERO)]],
	]:
		assert_ne(_ask(ME, "build", fake), "", str(fake).left(60))
	var many: Array = []
	for i: int in 501:
		many.append(_part(Vector3.ONE * 0.1, Vector3(0, 0, 0)))
	assert_ne(_build(many), "")
	var post: Vector3 = world.gen.posts[0].origin
	world.player.position = post + Vector3(0, 1, 9)
	assert_eq(_build([_part(Vector3.ONE, post - spot)]), Host.TRADERS_LAND)
	world.player.position = spot + Vector3(2, 0.3, 0)
	assert_eq(_build([_part(Vector3(2, 2, 2), Vector3(2, 1, 0))]), BuildHost.IN_THE_WAY)
	assert_eq(_picture(), before)


func test_builds_survive_saving() -> void:
	_build([_part(Vector3(0.25, 3, 0.25), Vector3(0, 1.4, 0), "beam")])
	var top: Dictionary = _part(Vector3(3, 0.2, 3), Vector3(0, 3.0, 0))
	top["cuts"] = [{
		"shape": "cylinder", "size": Vector3(1, 1, 1), "pos": Vector3(1, 0, 1), "rot": Quaternion.IDENTITY,
	}]
	_build([top])
	_build([_part(Vector3.ONE, Vector3(4, 0.4, 0))])
	_build([_part(Vector3.ONE, Vector3(4, 1.4, 0))])
	_build([], [_at(Vector3(4, 0.4, 0))])
	var copy: WorldState = WorldState.decode(WorldState.encode(world.state.snapshot(64)))
	assert_eq(copy.builds.parts, built.parts)
	assert_eq(copy.builds.welds, built.welds)
	assert_eq(copy.builds.grounded, built.grounded)
	assert_eq(copy.builds.loose, built.loose)
	assert_eq(copy.builds.next_id, built.next_id)


func test_plants_do_not_grow_back_through_a_floor() -> void:
	var plant: WorldGen.Plant = null
	for found: WorldGen.Plant in world.plants.standing_in(home):
		if not found.is_tree and found.transform.origin.distance_to(spot) < 25.0:
			if not world.gen.is_near_post(found.transform.origin.x - 3, found.transform.origin.z - 3):
				plant = found
				break
	assert_not_null(plant)
	world.player.position = plant.transform.origin + Vector3(3, 0.5, 0)
	var floor_part: Dictionary = _part(Vector3(2, 0.2, 2), plant.transform.origin - spot)
	assert_eq(_build([floor_part]), "")
	var minute: float = world.state.minutes
	world.state.mark_gathered(home, plant.id, minute)
	world.state.minutes += 24.0 * 4.0
	world.state.regrow(72.0, world.plants._is_covered)
	assert_null(world.plants.find(home, plant.id), "still under the floor")
	_build([], built.parts.keys())
	world.state.regrow(72.0, world.plants._is_covered)
	assert_not_null(world.plants.find(home, plant.id), "free again")
	world.state.minutes = minute


# --- With the player's own tools ---


func _look(at: Vector3) -> void:
	world.player.velocity = Vector3.ZERO
	world.player.look_toward(at)
	world.player.force_update_transform()
	tools.aim()


func _click(at: Vector3) -> String:
	world.host._budgets.clear()
	world.host._ready_at.clear()
	_look(at)
	return tools.click()


func test_a_small_house_with_the_real_tools() -> void:
	world.player.is_active = false
	world.player.position = spot + Vector3(0, 1.0, 8)
	tools.set_on(true)
	tools.choose_shape("block")
	tools.draft["size"] = Vector3(4, 0.25, 4)
	assert_eq(_click(spot), "", "floor")
	var ground: Dictionary = built.parts.values()[0]
	var top: float = ground["pos"].y + 0.125
	var middle: Vector3 = ground["pos"]

	tools.choose_shape("plate")
	assert_eq(_click(Vector3(middle.x, top, middle.z + 1.9)), "", "front wall")
	var front: Dictionary = built.parts[built.parts.keys()[-1]]
	assert_almost_eq(float(front["pos"].y), top + 1.5, 0.002, "stands on the floor")

	tools.set_tool(BuildTools.Tool.CUT)
	tools.choose_shape("block")
	tools.draft["size"] = Vector3(1, 2, 0.25)
	assert_eq(_click(front["pos"] + Vector3(0, -0.5, 0.05)), "", "doorway")
	front = built.parts[built.parts.keys()[-1]]
	assert_between(int(front["cost"]), 19, 21)

	tools.set_tool(BuildTools.Tool.PLACE)
	tools.choose_shape("plate")
	world.player.position = middle + Vector3(0, 7, 1.0)
	assert_eq(_click(Vector3(middle.x, top, middle.z - 1.9)), "", "back wall")
	tools.turn(Vector3.UP, 90.0)
	assert_eq(_click(Vector3(middle.x - 1.9, top, middle.z)), "", "left wall")
	assert_eq(_click(Vector3(middle.x + 1.9, top, middle.z)), "", "right wall")
	assert_eq(built.parts.size(), 5)
	tools.turn(Vector3.UP, -90.0)

	tools.choose_shape("block")
	tools.draft["size"] = Vector3(4.5, 0.25, 4.5)
	assert_eq(_click(Vector3(middle.x, top + 3.0, front["pos"].z)), "", "roof")
	assert_eq(built.parts.size(), 6)
	assert_true(built.loose.is_empty())
	assert_eq(built.find_loose(built.parts.keys()).size(), 0, "everything holds")
	world.player.is_active = true


# How far the outside of these parts reaches, together.
func _outside(ids: Array) -> AABB:
	var box: AABB = Parts.bounds(built.parts[ids[0]])
	for id: int in ids:
		box = box.merge(Parts.bounds(built.parts[id]))
	return box


# Four walls around a place on the open ground, aimed at a bit carelessly.
func _click_room(middle: Vector3, turned: float, rng: RandomNumberGenerator) -> Array:
	var before: Array = built.parts.keys()
	for i: int in 4:
		var way: Vector3 = Vector3.BACK.rotated(Vector3.UP, turned + i * PI / 2.0)
		var at: Vector3 = middle + way * 1.95
		if i > 0:
			# Around the middle of where the first wall ended up.
			var first: Vector3 = _outside([built.parts.keys()[before.size()]]).get_center()
			at = first * Vector3(1, 0, 1) - Vector3(0, 0, 1.95) + way * 1.95
		at += Vector3(rng.randf_range(-0.15, 0.15), 0, rng.randf_range(-0.15, 0.15))
		at.y = world.gen.height_at(at.x, at.z)
		assert_eq(_click(at), "", "wall %d" % i)
		tools.turn(Vector3.UP, 90.0)
	return built.parts.keys().filter(func(id: int) -> bool: return not before.has(id))


func test_four_walls_always_make_a_perfect_box() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4
	for attempt: int in 12:
		before_each()
		tools.set_on(true)
		tools.choose_shape("plate")
		var middle: Vector3 = spot + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2))
		world.player.position = middle + Vector3(0, 6, 0.5)
		var walls: Array = _click_room(middle, 0.0, rng)
		assert_eq(walls.size(), 4)
		var box: AABB = _outside(walls)
		assert_almost_eq(box.size, Vector3(4, 3, 4), Vector3.ONE * 0.002, "attempt %d" % attempt)
		for id: int in walls:
			var wall: AABB = Parts.bounds(built.parts[id])
			assert_almost_eq(wall.position.y, box.position.y, 0.001, "all stand level")
			assert_eq(built.welds[id].size(), 2, "each holds on to the two beside it")
			var turned: Basis = Basis(built.parts[id]["rot"])
			assert_almost_eq(absf(turned.x[turned.x.abs().max_axis_index()]), 1.0, 0.000001)


func test_a_room_at_an_angle_lines_up_too() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	tools.set_on(true)
	tools.choose_shape("plate")
	world.player.position = spot + Vector3(0, 6, 0.5)
	# The first wall at 30 degrees. The rest should follow it by themselves.
	tools.set_turn_step(15.0)
	tools.turn(Vector3.UP, 30.0)
	var way: Vector3 = Vector3.BACK.rotated(Vector3.UP, PI / 6.0)
	assert_eq(_click(spot + way * 1.95), "")
	tools.set_turn_step(90.0)
	assert_eq(tools._turn, Quaternion.IDENTITY, "straight again")
	for i: int in [1, 2, 3]:
		tools.turn(Vector3.UP, 90.0)
		assert_eq(_click(spot + way.rotated(Vector3.UP, i * PI / 2.0) * 1.95), "")
	var frame: Basis = Basis(built.parts[built.parts.keys()[0]]["rot"])
	var box: AABB = tools._box_in(frame, built.parts[built.parts.keys()[0]])
	for id: int in built.parts:
		assert_true(tools._is_lined_up(frame, Basis(built.parts[id]["rot"])))
		box = box.merge(tools._box_in(frame, built.parts[id]))
	assert_almost_eq(box.size, Vector3(4, 3, 4), Vector3.ONE * 0.002)


func test_walls_on_a_floor_and_a_roof_line_up() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 8
	tools.set_on(true)
	tools.draft["size"] = Vector3(4, 0.25, 4)
	world.player.position = spot + Vector3(0, 6, 0.5)
	assert_eq(_click(spot), "")
	var slab: AABB = Parts.bounds(built.parts.values()[0])
	tools.choose_shape("plate")
	for i: int in 4:
		var way: Vector3 = Vector3.BACK.rotated(Vector3.UP, i * PI / 2.0)
		var at: Vector3 = slab.get_center() + way * rng.randf_range(1.75, 1.95) + Vector3.UP * 0.125
		assert_eq(_click(at), "", "wall %d" % i)
		tools.turn(Vector3.UP, 90.0)
	var box: AABB = _outside(built.parts.keys())
	assert_almost_eq(box.position, slab.position, Vector3.ONE * 0.002)
	assert_almost_eq(box.size, Vector3(4, 3.25, 4), Vector3.ONE * 0.002, "no wall sticks out or in")
	tools.choose_shape("block")
	tools.draft["size"] = Vector3(4, 0.25, 4)
	assert_eq(_click(Vector3(slab.get_center().x + 0.1, box.end.y, box.position.z + 0.05)), "", "roof")
	assert_eq(built.parts.size(), 6)


func test_a_second_room_shares_the_corner_lines() -> void:
	tools.set_on(true)
	tools.choose_shape("plate")
	world.player.position = spot + Vector3(2, 6, 1)
	assert_eq(_click(spot), "")
	var first: AABB = Parts.bounds(built.parts.values()[0])
	assert_eq(_click(first.get_center() * Vector3(1, 0, 1) + Vector3(4.15, world.gen.height_at(spot.x + 4.15, spot.z), 0.13)), "")
	var box: AABB = _outside(built.parts.keys())
	assert_almost_eq(box.size, Vector3(8, 3, first.size.z), Vector3.ONE * 0.002, "one long straight wall")


func test_snapping_lines_up_with_the_neighbour() -> void:
	world.player.position = spot + Vector3(0, 1.0, 5)
	tools.set_on(true)
	assert_eq(_click(spot), "")
	var first: Dictionary = built.parts.values()[0]
	assert_eq(_click(first["pos"] + Vector3(0.1, 0.5, 0.07)), "")
	var second: Dictionary = built.parts.values()[1]
	assert_almost_eq(Vector3(second["pos"] - first["pos"]), Vector3(0, 1, 0), Vector3.ONE * 0.001)
	tools.resize(1)
	assert_almost_eq(float(tools.draft["size"].x), 1.0 + tools.grid, 0.0001, "one grid step")
	for i: int in 100:
		tools.resize(-1)
	assert_almost_eq(float(tools.draft["size"].x), 0.05, 0.0001, "never smaller")
	for i: int in 100:
		tools.resize(1)
	assert_almost_eq(float(tools.draft["size"].x), 8.0, 0.0001, "never bigger")


func test_what_a_joint_moves_is_centred_on_it() -> void:
	bag.add("vehicle_stand", 1)
	bag.add("wheel", 4)
	bag.add("seat", 1)
	tools.set_on(true)
	tools.choose_machine("vehicle_stand")
	assert_eq(_click(spot), "")
	var stand: int = built.parts.keys()[0]
	var middle: Vector3 = built.parts[stand]["pos"]
	var top: Vector3 = middle + Vector3.UP * Vector3(built.parts[stand]["size"]).y * 0.5
	tools.choose_shape("block")
	tools.choose_material("wood")
	tools.draft["size"] = Vector3(1, 0.25, 2)
	assert_eq(_click(top + Vector3(0.1, 0, 0.12)), "")
	var floor_id: int = built.parts.keys()[-1]
	var floor_at: Vector3 = built.parts[floor_id]["pos"]
	assert_eq(int(built.parts[floor_id]["on"]), stand)
	assert_almost_eq(Vector2(floor_at.x, floor_at.z), Vector2(middle.x, middle.z), Vector2.ONE * 0.001)
	tools.choose_machine("seat")
	assert_eq(_click(floor_at + Vector3(0.06, 0.125, 0.3)), "")
	assert_almost_eq(Vector3(built.parts[built.parts.keys()[-1]]["pos"]).x, floor_at.x, 0.001, "a seat in the middle")


func test_mirror_select_copy_and_paste() -> void:
	world.player.position = spot + Vector3(0, 1.5, 6)
	tools.set_on(true)
	_look(spot + Vector3(0, 0, 0))
	tools._toggle_mirror()
	assert_true(tools.is_mirrored())
	assert_eq(_click(spot + Vector3(1.6, 0, 0)), "")
	assert_eq(built.parts.size(), 2, "one on each side")
	var parts: Array = built.parts.values()
	assert_almost_eq(
		(parts[0]["pos"].x + parts[1]["pos"].x) / 2.0, float(tools._mirror["at"]), 0.001
	)
	tools._toggle_mirror()
	tools.select_between(spot + Vector3(-3, -1, -2), spot + Vector3(3, -1, 2))
	assert_eq(tools.selected.size(), 2)
	tools.copy()
	assert_eq(tools.tool, BuildTools.Tool.PASTE)
	assert_eq(_click(spot + Vector3(0, 0, 3)), "")
	assert_eq(built.parts.size(), 4)
	var copied: Array = built.parts.values().slice(2)
	assert_almost_eq(
		absf(copied[0]["pos"].x - copied[1]["pos"].x), absf(parts[0]["pos"].x - parts[1]["pos"].x), 0.001
	)
	tools.set_tool(BuildTools.Tool.SELECT)
	tools.select_between(spot + Vector3(-3, -1, -2), spot + Vector3(3, -1, 4))
	world.host._ready_at.clear()
	assert_eq(tools.remove(), "")
	assert_true(built.parts.is_empty())
	assert_eq(bag.count_of("wood"), 5000)


func test_flying_only_on_a_plot_where_you_may_build() -> void:
	tools.set_on(true)
	assert_ne(tools._toggle_fly(), "")
	world.state.land.take(world.gen.chunk_at(world.player.position), ME, 0, 0, true)
	assert_eq(tools._toggle_fly(), "")
	assert_true(world.player.is_flying)
	tools.set_on(false)
	assert_false(world.player.is_flying)


# The game asked about the last thing looked at after it was gone. That only
# printed an error in the editor, but it closed the exported game.
func test_a_fallen_part_can_vanish_while_it_is_looked_at() -> void:
	var fallen: Dictionary = _part(Vector3.ONE, Vector3(0, 1, 0))
	fallen["id"] = 999
	fallen["cost"] = 1
	built.set_loose(77, {"parts": [fallen], "move": Transform3D.IDENTITY})
	world.player.position = spot + Vector3(0, 0.3, 4)
	await wait_physics_frames(3)
	tools.set_on(true)
	world.player.look_toward(world.builds.loose.body_of(77).position)
	await wait_physics_frames(2)
	tools.aim()
	assert_eq(tools.aimed_part().get("id"), 999)
	built.set_loose(77, {})
	assert_eq(tools.aimed_part(), {}, "gone while looking at it")

	built.set_loose(77, {"parts": [fallen], "move": Transform3D.IDENTITY})
	await wait_physics_frames(2)
	world.player.look_toward(world.builds.loose.body_of(77).position)
	await wait_physics_frames(2)
	tools.aim()
	assert_false(tools.aimed_part().is_empty())
	tools.set_on(false)
	tools.set_on(true)
	assert_eq(tools.aimed_part(), {}, "build mode starts by looking again")
	assert_eq(tools.plan, [])


func test_the_size_changes_with_wheel_trackpad_and_arrows() -> void:
	tools.set_on(true)
	tools.choose_shape("block")
	var width: Callable = func() -> float: return tools.draft["size"][tools.side]
	var first: float = width.call()
	for way: int in [1, -1]:
		var pan: InputEventPanGesture = InputEventPanGesture.new()
		pan.delta = Vector2(0, -0.25 * way)
		for i: int in 3:
			assert_true(tools._use_key(pan))
		assert_almost_eq(float(width.call()), first if way > 0 else first + tools.grid, 0.0001, "not yet a full step")
		tools._use_key(pan)
		assert_almost_eq(float(width.call()), first + tools.grid if way > 0 else first, 0.0001, "one step")
	for button: int in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var wheel: InputEventMouseButton = InputEventMouseButton.new()
		wheel.button_index = button as MouseButton
		wheel.pressed = true
		tools._use_key(wheel)
		assert_almost_eq(float(width.call()), first + (tools.grid if button == MOUSE_BUTTON_WHEEL_UP else 0.0), 0.0001)
	for code: Key in [KEY_UP, KEY_DOWN]:
		var key: InputEventKey = InputEventKey.new()
		key.physical_keycode = code
		key.pressed = true
		tools._use_key(key)
		assert_almost_eq(float(width.call()), first + (tools.grid if code == KEY_UP else 0.0), 0.0001)
