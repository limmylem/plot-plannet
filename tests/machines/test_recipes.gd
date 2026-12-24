extends GutTest
## Recipes and power sharing, without a world.

var rules: Rules


func before_all() -> void:
	var gen: WorldGen = WorldGen.new(App.SMOKE_SEED)
	rules = Rules.new(gen, WorldState.new(App.SMOKE_SEED).gathering)


func test_everything_can_be_made_starting_with_nothing() -> void:
	var gathering: Dictionary = rules.gathering
	var have: Dictionary[String, bool] = {}
	var made: Dictionary[String, bool] = {}
	for kind: Dictionary in DataFile.load_dict(WorldGen.LOOSE_PATH)["types"].values():
		have[kind["gives"]] = true
	have["wood"] = true
	for tree: Dictionary in DataFile.load_dict(WorldGen.TREES_PATH)["types"].values():
		for id: String in tree.get("also_gives", {}):
			have[id] = true
	var is_growing: bool = true
	while is_growing:
		var before: int = have.size()
		var pick_tier: int = -1
		var can_scoop: bool = false
		for id: String in have.keys():
			if Items.tool_kind(id) == "pick":
				pick_tier = maxi(pick_tier, Items.tier_of(id))
			can_scoop = can_scoop or gathering["dig_interval_s"].has(Items.tool_kind(id))
		if can_scoop:
			have[gathering["rock"]] = true
			for id: String in gathering["soil_by_biome"].values():
				have[id] = true
		if pick_tier >= 0:
			for vein: Dictionary in DataFile.load_dict(WorldGen.ORES_PATH)["veins"]:
				if Items.tier_of(vein["material"]) <= pick_tier + 1:
					have[vein["material"]] = true
		if have.has("pump") and _has_power(have):
			have["oil"] = true
		for recipe: Dictionary in rules.recipes.values():
			var station: String = recipe["station"]
			if station != Rules.HANDS:
				if not have.has(station):
					continue
				if Device.info_of(station)["watts"] > 0 and not _has_power(have):
					continue
			if recipe["needs"].keys().all(func(id: String) -> bool: return have.has(id)):
				have[recipe["id"]] = true
				made[recipe["id"]] = true
		is_growing = have.size() > before
	for id: String in rules.recipes:
		assert_true(made.has(id), "%s can be made" % id)
	for id: String in Items.materials():
		assert_true(have.has(id), "%s can be found or made" % id)
	for id: String in Items.items():
		if id != "claim_flag" and not Items.is_design(id):
			assert_true(have.has(id), "%s can be made" % id)


func _has_power(have: Dictionary[String, bool]) -> bool:
	if not have.has("copper_wire"):
		return false
	return have.keys().any(func(id: String) -> bool:
		return Device.is_device(id) and Device.info_of(id).has("makes"))


func test_recipes_fit_in_a_backpack_and_their_station() -> void:
	var count: int = 0
	for station: String in DataFile.load_dict("res://data/recipes.json"):
		if station == "format":
			continue
		for recipe: Dictionary in rules.recipes_for(station):
			count += 1
			var bag: Inventory = Inventory.new(400, 24)
			for id: String in recipe["needs"]:
				assert_true(Items.exists(id), "%s needs %s" % [recipe["id"], id])
				assert_true(bag.add(id, recipe["needs"][id]), "%s fits" % recipe["id"])
			if station != Rules.HANDS:
				assert_eq(Device.info_of(station)["kind"], "station")
				assert_gt(float(recipe["seconds"]), 0.0)
				var store: Inventory = Device.new(1, station).store
				assert_true(store.add(recipe["id"], recipe["makes"]))
	assert_eq(count, rules.recipes.size(), "no two recipes make the same thing")


func test_power_is_never_lost_or_made_from_nothing() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 6
	for i: int in 5000:
		var given: Array[float] = []
		for k: int in 5:
			given.append(0.0 if rng.randf() < 0.3 else rng.randf() * 1000.0)
		var flow: Dictionary[String, float] = PowerGrid.settle(
			given[0], given[1], given[2], given[3], given[4]
		)
		assert_almost_eq(flow["made"] + flow["given"], flow["used"] + flow["stored"] + flow["wasted"], 0.001)
		var is_possible: bool = (
			flow["used"] <= given[2] + 0.001 and flow["given"] <= given[3] + 0.001
			and flow["stored"] <= given[4] + 0.001 and flow["burned"] <= given[1] + 0.001
			and flow.values().all(func(watts: float) -> bool: return watts >= 0.0)
		)
		if not is_possible:
			fail_test("%s gave %s" % [given, flow])
			return
		if given[0] + given[1] + given[3] >= given[2]:
			assert_almost_eq(flow["used"], given[2], 0.001, "enough for everyone")


func test_coal_only_burns_when_it_is_needed() -> void:
	assert_eq(PowerGrid.settle(500, 1000, 400, 0, 1000)["burned"], 0.0)
	assert_eq(PowerGrid.settle(100, 1000, 400, 200, 0)["burned"], 100.0)
	assert_eq(PowerGrid.settle(100, 1000, 400, 200, 0)["given"], 200.0)


func test_cables_join_groups() -> void:
	var cables: Dictionary[int, Dictionary] = {
		10: {"a": 1, "b": 2}, 11: {"a": 2, "b": 3}, 12: {"a": 4, "b": 5}, 13: {"a": 5, "b": 99},
		14: {"a": 3, "b": 1},
	}
	var groups: Array[Array] = PowerGrid.groups([1, 2, 3, 4, 5, 6], cables)
	assert_eq(groups.size(), 3)
	assert_eq(groups[0], [1, 2, 3])
	assert_eq(groups[1], [4, 5])
	assert_eq(groups[2], [6])


func test_wind_stays_in_its_limits() -> void:
	for i: int in 2000:
		var low: float = MachineHost.wind(i * 0.37, 2.0)
		var high: float = MachineHost.wind(i * 0.37, 80.0)
		if low < 0.0 or high > 1.0 or low > high:
			fail_test("wind is %f low down and %f high up" % [low, high])
			return
	pass_test("always between 0 and 1, and stronger higher up")


func test_a_changed_bag_is_all_or_nothing() -> void:
	var bag: Inventory = Inventory.new(100, 1)
	bag.add("wood", 100)
	var before: Dictionary = bag.to_data()
	assert_false(bag.change({"stone": 10}))
	assert_false(bag.change({"wood": -10, "stone": 11}))
	assert_false(bag.change({"wood": -10, "torch": 1, "door": 1}), "only one slot")
	assert_eq(bag.to_data(), before)
	assert_true(bag.change({"stone": 10, "wood": -10}), "what goes out makes room")
	assert_eq(bag.count_of("stone"), 10)
