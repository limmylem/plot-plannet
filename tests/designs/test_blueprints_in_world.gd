extends "res://tests/in_world.gd"
## Saving, placing, selling and sharing blueprints in a real world.

var library: Library


func before_each() -> void:
	super()
	library = world.state.library
	library.owned.clear()
	library.offers.clear()
	for number: int in library.sites.keys():
		library.set_site(number, {})
	world.host.sites._plans.clear()
	world.state.player(ME).money = 100000
	world.state.player(ANA).name = "Ana"
	world.state.player(ANA).money = 50000
	world.state.player(ANA).position = spot + Vector3(3, 0.3, 4)


func _save(ids: Array, is_locked: bool = false) -> String:
	assert_eq(_ask(ME, "save_print", [ids, "Test", "About it", is_locked]), "")
	return library.owned[ME].keys()[-1]


func _wait_for_sites(most: int = 400) -> void:
	for i: int in most:
		if library.sites.is_empty():
			return
		world.host.sites.pass_time(0.25)


# How parts stand to each other, whichever way the whole was turned.
func _shape_of(ids: Array, frame: Transform3D) -> Array:
	var result: Array = []
	for id: int in ids:
		var part: Dictionary = Parts.moved(built.part_now(id), frame.affine_inverse())
		result.append(part)
	return result


func _assert_same(a: Array, b: Array) -> void:
	assert_eq(a.size(), b.size())
	for i: int in mini(a.size(), b.size()):
		for key: String in ["shape", "mat", "color", "finish", "cost"]:
			assert_eq(b[i][key], a[i][key], "%s of %d" % [key, i])
		assert_almost_eq(Vector3(b[i]["size"]), Vector3(a[i]["size"]), Vector3.ONE * 0.0005)
		assert_almost_eq(Vector3(b[i]["pos"]), Vector3(a[i]["pos"]), Vector3.ONE * 0.0005)
		var turn: Quaternion = Quaternion(a[i]["rot"]).inverse() * Quaternion(b[i]["rot"])
		assert_gt(absf(turn.w), 0.99999, "rotation of %d" % i)


func test_a_placed_blueprint_is_identical() -> void:
	# Machines, cables, signal wires, settings, a joint with things on it.
	var ids: Array[int] = _example("secret_door")
	var saved: String = _save(ids)
	var blueprint: Dictionary = library.prints[saved]
	assert_eq(blueprint["parts"].size(), ids.size())
	assert_eq(blueprint["wires"].size(), 4)
	var middle: Vector3 = built.parts[ids[0]]["pos"] - Vector3(blueprint["parts"][0]["pos"])
	var first: Array = _shape_of(ids, Transform3D(Basis.IDENTITY, middle))

	bag.empty()
	bag.load_data({"materials": {}, "slots": []})
	for id: String in Library.needs_of(blueprint):
		assert_true(bag.add(id, Library.needs_of(blueprint)[id]), id)
	var turn: Quaternion = Quaternion(Vector3.UP, PI / 2.0)
	var at: Vector3 = middle + Vector3(0, 0, -7)
	at.y += world.gen.height_at(at.x, at.z) - world.gen.height_at(middle.x, middle.z)
	var before: Array = built.parts.keys()
	assert_eq(_ask(ME, "place_print", [saved, at, turn]), "")
	assert_eq(library.sites.size(), 1)
	_wait_for_sites(8)
	assert_eq(built.parts.size(), before.size(), "nothing is built for free")
	var number: int = library.sites.keys()[0]
	_stand(at - spot + Vector3(4, 1, 0))
	assert_eq(_ask(ME, "supply", [number]), "")
	assert_true(bag.is_empty(), "everything that's needed was put in, and nothing was left")
	_wait_for_sites()
	assert_true(library.sites.is_empty(), "it's finished")

	var new_ids: Array = built.parts.keys().filter(func(id: int) -> bool: return id not in before)
	new_ids.sort()
	# Parts go up in the order that they hold each other, so they're matched by place.
	var second: Array = _shape_of(new_ids, Transform3D(Basis(turn), at))
	var sorted: Array = []
	for part: Dictionary in first:
		for other: Dictionary in second:
			if Parts.is_same_place(part, other):
				sorted.append(other)
				break
	_assert_same(first, sorted)
	assert_eq(built.cables.size(), 8)
	var keypads: Array = new_ids.filter(
		func(id: int) -> bool: return built.devices.has(id) and built.devices[id].kind() == "keypad"
	)
	assert_eq(_device(keypads[0]).setting("seconds"), 8.0)
	assert_false(_device(keypads[0]).kept.has("code"), "a code is never in a blueprint")
	# The same again from the copy.
	var piston: Dictionary = built.parts[new_ids.filter(
		func(id: int) -> bool: return built.parts[id]["mat"] == "piston"
	)[0]]
	var moving: Array = new_ids.filter(func(id: int) -> bool: return built.parts[id].get("on", 0) == piston["id"])
	assert_eq(moving.size(), 2, "the same parts are on the joint")


func test_only_what_was_brought_goes_up() -> void:
	var ids: Array[int] = _build([
		_block(Vector3(2, 1, 2), Vector3(0, 0, 0)), _block(Vector3(1, 1, 1), Vector3(0, 1, 0)),
		_block(Vector3(1, 1, 1), Vector3(0, 2, 0)),
	])
	var saved: String = _save(ids)
	assert_eq(_ask(ME, "build", [ids, []]), "")
	bag.load_data({"materials": {"wood": 100}, "slots": []})
	assert_eq(_ask(ME, "place_print", [saved, spot + Vector3(0, 1, 0), Quaternion.IDENTITY]), "")
	var number: int = library.sites.keys()[0]
	assert_eq(_ask(ME, "supply", [number]), "")
	_wait_for_sites(20)
	assert_eq(built.parts.size(), 2, "80 + 20 units")
	assert_eq(_ask(ME, "supply", [number]), SiteHost.NOTHING_FITS)
	assert_eq(SiteHost.needs_left(library, library.sites[number]), {"wood": 20} as Dictionary[String, int])
	bag.load_data({"materials": {"wood": 500}, "slots": []})
	assert_eq(_ask(ME, "supply", [number]), "")
	assert_eq(bag.count_of("wood"), 480)
	_wait_for_sites(20)
	assert_eq(built.parts.size(), 3)
	assert_true(library.sites.is_empty())


func test_stopping_gives_back_what_was_not_used() -> void:
	var ids: Array[int] = _build([_block(Vector3(2, 1, 2), Vector3.ZERO)])
	var saved: String = _save(ids)
	assert_eq(_ask(ME, "build", [ids, []]), "")
	bag.load_data({"materials": {"wood": 50}, "slots": []})
	assert_eq(_ask(ME, "place_print", [saved, spot, Quaternion.IDENTITY]), "")
	var number: int = library.sites.keys()[0]
	assert_eq(_ask(ME, "supply", [number]), "")
	assert_eq(bag.count_of("wood"), 0)
	_wait_for_sites(5)
	bag.max_units = 10
	assert_eq(_ask(ME, "take_down", [number]), Host.BACKPACK_FULL)
	assert_eq(library.sites.size(), 1)
	bag.max_units = 1000000
	assert_eq(_ask(ME, "take_down", [number]), "")
	assert_eq(bag.count_of("wood"), 50)
	assert_eq(_ask(ME, "take_down", [number]), SiteHost.NOT_FOUND)


func test_sites_are_saved_and_go_on() -> void:
	var saved: String = _save(_build([_block(Vector3(2, 1, 2), Vector3.ZERO)]))
	assert_eq(_ask(ME, "place_print", [saved, spot + Vector3(4, 0, 0), Quaternion.IDENTITY]), "")
	var number: int = library.sites.keys()[0]
	assert_eq(_ask(ME, "supply", [number]), "")
	var loaded: WorldState = WorldState.decode(WorldState.encode(world.state.snapshot(64)))
	assert_eq(loaded.library.sites[number]["store"], {"wood": 80})
	world.host.sites._plans.clear()
	_wait_for_sites(20)
	assert_eq(built.parts.size(), 2)


func test_where_a_blueprint_cant_go() -> void:
	var saved: String = _save(_build([_block(Vector3(2, 1, 2), Vector3.ZERO)]))
	assert_eq(_ask(ME, "place_print", [saved, spot + Vector3(0, 9, 0), Quaternion.IDENTITY]), BuildHost.NOT_HELD)
	assert_eq(_ask(ME, "place_print", [saved, spot, Quaternion.IDENTITY]), "There is already one exactly there")
	assert_eq(_ask(ME, "place_print", [saved, spot + Vector3(NAN, 0, 0), Quaternion.IDENTITY]), Host.NOT_POSSIBLE)
	assert_eq(_ask(ME, "place_print", [saved, spot, Quaternion(0, 0, 0, 5)]), Host.NOT_POSSIBLE)
	assert_eq(_ask(ME, "place_print", ["d_nothing", spot, Quaternion.IDENTITY]), LibraryHost.NOT_YOURS)
	assert_eq(_ask(ANA, "place_print", [saved, spot + Vector3(4, 0, 0), Quaternion.IDENTITY]), LibraryHost.NOT_YOURS)
	assert_true(library.sites.is_empty())


func test_nobody_builds_or_copies_on_land_that_isnt_theirs() -> void:
	var ids: Array[int] = _build([_block(Vector3(2, 1, 2), Vector3.ZERO)])
	var saved: String = _save(ids)
	var at: Vector3 = spot + Vector3(4, 0, 0)
	assert_eq(_ask(ME, "place_print", [saved, at, Quaternion.IDENTITY]), "")
	var number: int = library.sites.keys()[0]
	assert_eq(_ask(ME, "supply", [number]), "")
	for x: int in [-1, 0, 1]:
		for y: int in [-1, 0, 1]:
			world.state.land.take(home + Vector2i(x, y), ANA, 0, 0, true)
	_wait_for_sites(20)
	assert_eq(built.parts.size(), 1, "nothing goes up on land that was taken")
	assert_eq(library.sites[number]["problem"], Host.NOT_ALLOWED)
	assert_eq(_ask(ME, "place_print", [saved, at, Quaternion.IDENTITY]), Host.NOT_ALLOWED)
	assert_eq(_ask(ME, "save_print", [ids, "Stolen", "", false]), Host.NOT_ALLOWED)
	var wood: int = bag.count_of("wood")
	assert_eq(_ask(ME, "take_down", [number]), "")
	assert_eq(bag.count_of("wood"), wood + 80, "the materials come back")


func test_saving_checks_what_is_saved() -> void:
	assert_eq(_ask(ME, "save_print", [[], "x", "", false]), LibraryHost.NOTHING_CHOSEN)
	assert_eq(_ask(ME, "save_print", [[987654], "x", "", false]), Host.NOT_POSSIBLE)
	assert_eq(_ask(ME, "save_print", [["x"], "x", "", false]), Host.NOT_POSSIBLE)
	var ids: Array[int] = _build([_block(Vector3(2, 1, 2), Vector3.ZERO)])
	assert_eq(_ask(ME, "save_print", [[ids[0], ids[0]], "x", "", false]), Host.NOT_POSSIBLE)
	var many: Array = []
	many.resize(1501)
	many.fill(ids[0])
	assert_eq(_ask(ME, "save_print", [many, "x", "", false]), LibraryHost.TOO_LARGE % 1500)
	_save(ids)
	assert_eq(_ask(ME, "save_print", [ids, "Test", "About it", false]), LibraryHost.ALREADY_HAVE)


func test_selling_moves_the_money_once() -> void:
	var saved: String = _save(_build([_block(Vector3(2, 1, 2), Vector3.ZERO)]), true)
	var me: PlayerState = world.state.player(ME)
	var ana: PlayerState = world.state.player(ANA)
	assert_eq(_ask(ANA, "offer_print", [saved, 100]), LibraryHost.NOT_YOURS)
	assert_eq(_ask(ME, "offer_print", [saved, 2500]), "")
	var number: int = library.offers.keys()[0]
	assert_eq(_ask(ME, "buy_print", [number, 2500]), Host.NOT_POSSIBLE, "not your own")
	assert_eq(_ask(ANA, "buy_print", [number, 1]), Host.PRICE_CHANGED)
	ana.money = 2499
	assert_eq(_ask(ANA, "buy_print", [number, 2500]), Host.NO_MONEY)
	assert_false(library.has(ANA, saved))
	ana.money = 50000
	assert_eq(_ask(ANA, "buy_print", [number, 2500]), "")
	assert_eq(ana.money, 47500)
	assert_eq(me.money, 102500)
	assert_true(library.has(ANA, saved))
	assert_eq(library.prints[saved]["author"], ME, "the creator stays the creator")
	assert_eq(_ask(ANA, "buy_print", [number, 2500]), LibraryHost.ALREADY_HAVE)
	assert_eq(me.money, 102500)
	# It's locked, so a buyer can use it and not sell it.
	assert_eq(_ask(ANA, "offer_print", [saved, 1]), LibraryHost.LOCKED)
	assert_false(library.may_share(ANA, saved))
	assert_eq(_ask(ME, "offer_print", [saved, -1]), "")
	assert_true(library.offers.is_empty())
	assert_eq(_ask(ME, "offer_print", [saved, 999999999999]), "That price isn't possible")


func test_an_unlocked_design_can_be_sold_on() -> void:
	var saved: String = _save(_build([_block(Vector3(2, 1, 2), Vector3.ZERO)]))
	assert_eq(_ask(ME, "offer_print", [saved, 0]), "")
	assert_eq(_ask(ANA, "buy_print", [library.offers.keys()[0], 0]), "")
	assert_eq(_ask(ANA, "offer_print", [saved, 700]), "")
	assert_eq(library.offers.size(), 2)
	# Deleting it takes it off the market too.
	assert_eq(_ask(ANA, "forget_print", [saved]), "")
	assert_eq(library.offers.size(), 1)
	assert_true(library.has(ME, saved))


func test_sending_a_file_to_a_friend() -> void:
	var saved: String = _save(_example("lift"))
	var bytes: PackedByteArray = PrintFile.write(library.prints[saved], library.prints)
	assert_eq(_ask(ANA, "import_print", [bytes]), "")
	assert_eq(library.count_of(ANA), 1)
	assert_eq(_ask(ANA, "import_print", [bytes]), LibraryHost.ALREADY_HAVE)
	assert_eq(_ask(ANA, "import_print", ["{\"format\":1}".to_utf8_buffer()]), PrintFile.NOT_ONE)
	var huge: PackedByteArray = []
	huge.resize(int(ItemDesign.rules()["most_bytes"]) + 5)
	assert_ne(_ask(ANA, "import_print", [huge]), "")
	assert_eq(library.count_of(ANA), 1)


func test_creative_blueprints_are_free() -> void:
	var saved: String = _save(_example("lift"))
	world.state.set_creative(true, true)
	bag.load_data({"materials": {}, "slots": []})
	assert_eq(_ask(ME, "place_print", [saved, _beside(saved), Quaternion.IDENTITY]), "")
	_wait_for_sites(30)
	assert_true(library.sites.is_empty())
	assert_eq(built.parts.size(), 10)


func _beside(id: String) -> Vector3:
	var at: Vector3 = built.parts[built.parts.keys()[0]]["pos"] - Vector3(library.prints[id]["parts"][0]["pos"])
	return at + Vector3(4, 0, 0)
