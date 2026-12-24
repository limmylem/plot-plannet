extends "res://tests/in_world.gd"
## Designing, making and using items at a bench in a real world.

var library: Library
var bench: int


func before_each() -> void:
	super()
	library = world.state.library
	library.owned.clear()
	library.offers.clear()
	for number: int in library.sites.keys():
		library.set_site(number, {})
	world.host.sites._plans.clear()
	world.state.player(ME).worn = {}
	world.state.player(ME).money = 100000
	bag.add("copper", 500)
	bag.add("steel", 500)
	bag.add("fibre", 500)
	bag.add("rubber", 500)
	var ids: Array[int] = _build([
		_block(Vector3(6, 1, 6), Vector3.ZERO), _machine("design_bench", Vector3(0, 0.95, 0)),
	])
	bench = ids[1]
	_stand(Vector3(0, 0.6, 2))


# Builds an example on the bench and makes it. Returns its id.
func _design(id: String, is_locked: bool = false) -> String:
	var parts: Array[Dictionary] = ExampleItems.parts_of(id)
	var low: float = ItemDesign.box_of(parts).position.y
	for part: Dictionary in parts:
		part["pos"] += spot + Vector3(0, 1.4 - low, 0)
		if Parts.is_device(part):
			bag.add(part["mat"], 1)
	assert_eq(_ask(ME, "build", [[], parts]), "", id)
	assert_eq(_ask(ME, "make_item", [bench, ExampleItems.NAMES[id], "", is_locked]), "", id)
	return library.owned[ME].keys()[-1]


func _hold(id: String) -> void:
	for i: int in bag.slots.size():
		if bag.slots[i].get("id", "") == id:
			world.state.player(ME).selected_slot = i


# A spot in the ground that isn't in the way of anything.
func _dig_spot() -> Vector3:
	world.player.position = spot + Vector3(8, 0, 8)
	world.player.position.y = world.gen.height_at(spot.x + 8, spot.z + 8) + 0.3
	return world.player.position + Vector3(0, -0.6, -1.0)


func test_making_an_item_uses_up_its_parts() -> void:
	var before: Dictionary = bag.to_data()
	var sword: String = _design("sword")
	assert_eq(bag.count_of(sword), 1)
	assert_true(Library.on_bench(built, bench).is_empty())
	assert_eq(built.parts.size(), 2)
	var needs: Dictionary[String, int] = Library.needs_of(library.prints[sword])
	for id: String in needs:
		assert_eq(bag.count_of(id), int(before["materials"][id]) - needs[id], id)
	# Undoing can't bring the parts back as well.
	assert_eq(_ask(ME, "undo"), BuildHost.CHANGED)
	assert_eq(built.parts.size(), 2)


func test_only_real_designs_at_a_real_bench() -> void:
	assert_eq(_ask(ME, "make_item", [bench, "x", "", false]), ItemDesign.EMPTY)
	assert_ne(_ask(ME, "make_item", [bench + 999, "x", "", false]), "")
	_build([_machine("chest", Vector3(0, 1.75, 0))])
	assert_ne(_ask(ME, "make_item", [bench, "x", "", false]), "")
	assert_eq(library.count_of(ME), 0)
	assert_ne(_ask(ANA, "make_item", [bench, "x", "", false]), "", "too far away")


func test_a_full_backpack_changes_nothing() -> void:
	for slot: Dictionary in bag.slots:
		slot.merge({"id": "torch", "count": 1}, true)
	var parts: Array[Dictionary] = ExampleItems.parts_of("sword")
	for part: Dictionary in parts:
		part["pos"] += spot + Vector3(0, 1.4, 0)
	assert_eq(_ask(ME, "build", [[], parts]), "")
	assert_eq(_ask(ME, "make_item", [bench, "Sword", "", false]), Host.BACKPACK_FULL)
	assert_eq(library.count_of(ME), 0)
	assert_eq(built.parts.size(), 5)


func test_making_more_costs_the_same_again() -> void:
	var sword: String = _design("sword")
	var before: Dictionary = bag.to_data()
	assert_eq(_ask(ME, "copy_item", [bench, sword]), "")
	assert_eq(bag.count_of(sword), 2)
	for id: String in Library.needs_of(library.prints[sword]):
		assert_lt(bag.count_of(id), int(before["materials"][id]), id)
	bag.materials.erase("steel")
	assert_eq(_ask(ME, "copy_item", [bench, sword]), LibraryHost.NO_MATERIALS)
	assert_eq(_ask(ME, "copy_item", [bench, "seat"]), LibraryHost.NOT_YOURS)
	assert_eq(bag.count_of(sword), 2)


func test_the_sword_chops_trees_and_wears_out() -> void:
	var sword: String = _design("sword")
	_hold(sword)
	assert_eq(Items.tool_kind(sword), "axe")
	assert_eq(Host.why_not_use(world.state.player(ME).held_slot()), "")
	world.host._use(world.state.player(ME), 0.0)
	assert_eq(world.state.player(ME).held_slot()["wear"], 1.0)
	var slot: int = world.state.player(ME).selected_slot
	bag.use_up(slot, "wear", 1e9)
	assert_ne(Host.why_not_use(bag.slots[slot]), "")
	var steel: int = bag.count_of("steel")
	assert_eq(_ask(ME, "mend", [bench, slot]), "")
	assert_eq(Host.why_not_use(bag.slots[slot]), "")
	assert_lt(bag.count_of("steel"), steel)
	assert_eq(_ask(ME, "mend", [bench, slot]), Host.NOT_POSSIBLE, "nothing left to mend")
	assert_eq(_ask(ME, "mend", [bench, 9999]), Host.NOT_POSSIBLE)


func test_the_drill_digs_until_its_empty_and_charges() -> void:
	var drill: String = _design("drill")
	_hold(drill)
	var slot: int = world.state.player(ME).selected_slot
	var at: Vector3 = _dig_spot()
	assert_eq(_ask(ME, "dig", [at]), "")
	var used: float = bag.slots[slot]["used"]
	assert_almost_eq(used, 150.0 * world.rules.dig_interval(drill, at), 1.0)
	bag.use_up(slot, "used", 1e9)
	assert_string_contains(_ask(ME, "dig", [at]), "empty")
	bag.use_up(slot, "used", -INF)
	bag.use_up(slot, "used", 1000.0)

	_stand(Vector3(0, 0.6, 2))
	assert_eq(_ask(ME, "put", [bench, drill, 1]), "")
	assert_eq(_device(bench).store.slots[0]["used"], 1000.0, "what was used stays used")
	assert_eq(_ask(ME, "put", [bench, "wood", 5]), Host.NOT_POSSIBLE)
	world.state.set_creative(true, true)
	for i: int in 20:
		world.host.machines.pass_time(0.5)
	assert_false(_device(bench).store.slots[0].has("used"), "charged")
	world.state.set_creative(false, true)
	assert_eq(_ask(ME, "take", [bench, drill, 1]), "")
	assert_eq(bag.count_of(drill), 1)


func test_a_dropped_drill_stays_as_empty_as_it_was() -> void:
	var drill: String = _design("drill")
	_hold(drill)
	var slot: int = world.state.player(ME).selected_slot
	bag.use_up(slot, "used", 5000.0)
	assert_eq(_ask(ME, "drop_slot", [slot]), "")
	assert_eq(bag.count_of(drill), 0)
	var number: int = world.state.drops.keys()[-1]
	world.state.drops[number]["position"] = world.player.position + Vector3(0, 0.5, 0)
	assert_eq(_ask(ME, "pick_drop", [number]), "")
	assert_eq(bag.state_of(drill), {"used": 5000.0})


func test_the_chair_can_be_placed_and_sat_on() -> void:
	var chair: String = _design("chair")
	var part: Dictionary = _machine(chair, Vector3(1.5, 0.5 + 0.475, 2))
	var before: int = built.new_id()
	assert_eq(_ask(ME, "build", [[], [part]]), "")
	assert_eq(bag.count_of(chair), 0)
	assert_eq(_ask(ME, "switch", [before + 1]), "")
	assert_eq(world.player.seat, before + 1)
	var seat: Transform3D = world.builds.loose.seat_of(before + 1)
	assert_between(seat.origin.y - spot.y, 0.9, 1.3)
	assert_eq(_ask(ME, "get_up"), "")
	assert_eq(_ask(ME, "build", [[before + 1], []]), "")
	assert_eq(bag.count_of(chair), 1, "it comes back when it's taken away")


func test_the_backpack_gives_room_while_its_worn() -> void:
	var worn: String = _design("backpack")
	var me: PlayerState = world.state.player(ME)
	bag.max_units = me.units_with({})
	bag.load_data({"materials": {"wood": 10}, "slots": [{"id": worn, "count": 1}, {"id": "torch", "count": 1}]})
	var own: int = bag.max_units
	assert_eq(_ask(ME, "wear", [1]), "That can't be worn")
	assert_eq(_ask(ME, "wear", [0]), "")
	assert_eq(bag.count_of(worn), 0)
	assert_eq(bag.max_units, own + Items.room_of(worn))
	assert_gt(Items.room_of(worn), 50)
	bag.add("stone", bag.room_for("stone"))
	assert_eq(_ask(ME, "wear", [-1]), LibraryHost.EMPTY_FIRST)
	bag.remove("stone", bag.count_of("stone"))
	assert_eq(_ask(ME, "wear", [-1]), "")
	assert_eq(bag.max_units, own)
	assert_eq(bag.count_of(worn), 1)
	assert_eq(_ask(ME, "wear", [-1]), Host.NOT_POSSIBLE)
	bag.max_units = 1000000


func test_everything_is_there_after_saving() -> void:
	var chair: String = _design("chair", true)
	var worn: String = _design("backpack")
	bag.materials.clear()
	assert_eq(_ask(ME, "wear", [bag.slots.find_custom(
		func(slot: Dictionary) -> bool: return slot.get("id", "") == worn
	)]), "")
	bag.max_units = 1000000
	_build([_machine(chair, Vector3(1.5, 0.5 + 0.475, 2))])
	library.set_offer(900, {"print": worn, "seller": ME, "price": 500})
	var loaded: WorldState = WorldState.decode(WorldState.encode(world.state.snapshot(64)))
	assert_not_null(loaded)
	if loaded == null:
		return
	assert_eq(loaded.library.prints[chair], library.prints[chair])
	assert_true(loaded.library.has(ME, chair))
	assert_eq(loaded.library.offers, library.offers)
	assert_eq(loaded.player(ME).worn["id"], worn)
	assert_eq(loaded.builds.parts.size(), built.parts.size())
	# A friend isn't told what others have.
	var hidden: Dictionary = world.state.snapshot_for(ANA, 64)[WorldState.BLUEPRINTS_PART]
	assert_false(hidden["owned"].has(ME))


func test_pictures_go_on_parts_and_are_saved() -> void:
	var pixels: PackedByteArray = []
	pixels.resize(Pictures.PIXELS)
	Pictures.draw_dot(pixels, Vector2i(90, 90), 33, 12)
	assert_eq(_ask(ME, "picture", [Pictures.pack(pixels)]), "")
	assert_eq(_ask(ME, "picture", [PackedByteArray([1, 2])]), Host.NOT_POSSIBLE)
	assert_engine_error_count(1)
	var floor_id: int = built.parts.keys()[0]
	var painted: Dictionary = built.parts[floor_id].duplicate()
	var paint: Dictionary = {
		"face": Vector3.BACK, "up": Vector3.UP, "depth": 3.0, "pic": Pictures.id_of(pixels),
	}
	painted["paints"] = [paint]
	var wood: int = bag.count_of("wood")
	assert_eq(_ask(ME, "build", [[floor_id], [painted]]), "")
	assert_eq(bag.count_of("wood"), wood, "painting is free")
	var loaded: WorldState = WorldState.decode(WorldState.encode(world.state.snapshot(64)))
	var found: Array = loaded.builds.parts.values().filter(
		func(part: Dictionary) -> bool: return part.has("paints")
	)
	assert_eq(found.size(), 1)
	assert_eq(found[0]["paints"][0]["pic"], paint["pic"])
	assert_true(world.state.snapshot(64)[WorldState.BLUEPRINTS_PART]["pictures"].has(paint["pic"]))
	assert_eq(_ask(ME, "undo"), "")
	assert_false(world.state.snapshot(64)[WorldState.BLUEPRINTS_PART]["pictures"].has(paint["pic"]))


func test_a_blade_locks_to_the_middle_of_its_grip() -> void:
	var tools: BuildTools = world.build_tools
	tools.set_on(true)
	world.player.position = spot + Vector3(0.1, 1.5, 1.2)
	var grip: Dictionary = ExampleItems.parts_of("sword")[0]
	grip["pos"] += spot + Vector3(0.1, 1.4, 0.1)
	var id: int = _build([grip])[0]
	var checked: int = 0
	for off: Vector3 in [Vector3.ZERO, Vector3(0.012, 0, -0.01), Vector3(-0.012, 0, 0.01)]:
		tools.choose_shape("blade")
		world.player.look_toward(Vector3(built.parts[id]["pos"]) + Vector3(0, 0.125, 0) + off)
		await wait_physics_frames(2)
		tools.aim()
		assert_true(tools.is_at_bench)
		if tools.aimed_part().get("id", 0) == id and tools._aim["normal"].y > 0.9:
			checked += 1
			var gap: Vector3 = Vector3(tools.plan[0]["pos"]) - Vector3(built.parts[id]["pos"])
			assert_almost_eq(gap * Vector3(1, 0, 1), Vector3.ZERO, Vector3.ONE * 0.0005)
	assert_gt(checked, 1, "it really looked at the top of the grip")
