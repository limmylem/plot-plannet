extends GutTest

var bag: Inventory


func before_each() -> void:
	bag = Inventory.new(400, 24)


func _recipe(id: String) -> Dictionary:
	for recipe: Dictionary in DataFile.load_dict("res://data/recipes.json")["hands"]:
		if recipe["id"] == id:
			return recipe
	return {}


func test_materials_stop_at_the_backpack_limit() -> void:
	assert_true(bag.add("wood", 390))
	assert_false(bag.add("stone", 11), "too much")
	assert_eq(bag.count_of("stone"), 0, "nothing added when it doesn't all fit")
	assert_true(bag.add("stone", 10))
	assert_eq(bag.units_used(), 400)


func test_items_use_slots_and_stack() -> void:
	assert_true(bag.add("torch", 25))
	assert_eq(bag.slots[0], {"id": "torch", "count": 20})
	assert_eq(bag.slots[1], {"id": "torch", "count": 5})
	for i: int in 22:
		assert_true(bag.add("stone_axe", 1))
	assert_false(bag.add("stone_axe", 1), "slots are full")
	assert_eq(bag.room_for("torch"), 15)


func test_bad_requests_change_nothing() -> void:
	assert_true(bag.add("wood", 5))
	assert_false(bag.add("wood", -5))
	assert_false(bag.add("wood", 0))
	assert_false(bag.add("unobtainium", 1))
	assert_false(bag.remove("wood", 6))
	assert_false(bag.remove("wood", -1))
	assert_false(bag.swap_slots(-1, 3))
	assert_false(bag.swap_slots(0, 24))
	assert_eq(bag.take_slot(99), {})
	assert_eq(bag.materials, {"wood": 5} as Dictionary[String, int])


func test_crafting_uses_exactly_the_recipe() -> void:
	bag.add("wood", 6)
	bag.add("stone", 5)
	assert_false(bag.craft(_recipe("stone_axe")), "no fibre")
	assert_eq(bag.count_of("wood"), 6)
	bag.add("fibre", 3)
	assert_true(bag.craft(_recipe("stone_axe")))
	assert_eq(bag.count_of("stone_axe"), 1)
	assert_eq(bag.materials, {"wood": 1} as Dictionary[String, int])


func test_crafting_with_no_free_slot_gives_everything_back() -> void:
	for i: int in 24:
		bag.add("stone_axe", 1)
	bag.add("wood", 5)
	bag.add("stone", 5)
	bag.add("fibre", 3)
	var before: Dictionary = bag.to_data()
	assert_false(bag.craft(_recipe("stone_pick")))
	assert_eq(bag.to_data(), before)


func test_every_recipe_uses_real_things() -> void:
	for recipe: Dictionary in DataFile.load_dict("res://data/recipes.json")["hands"]:
		assert_true(Items.exists(recipe["id"]), recipe["id"])
		for id: String in recipe["needs"]:
			assert_true(Items.exists(id), id)
