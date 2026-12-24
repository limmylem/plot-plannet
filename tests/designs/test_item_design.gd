extends GutTest
## What a design becomes, worked out from its parts.


func _info(id: String) -> Dictionary:
	var design: Dictionary = ExampleItems.print_of(id)
	return ItemDesign.info_of(design["id"], design["name"], design["parts"])


func test_each_example_is_what_it_should_be() -> void:
	var expected: Dictionary[String, String] = {
		"sword": "cutter", "drill": "drill", "chair": "seat", "backpack": "bag",
	}
	for id: String in expected:
		var design: Dictionary = ExampleItems.print_of(id)
		assert_eq(ItemDesign.why_not(design["parts"]), "", id)
		assert_eq(_info(id)["does"], expected[id], id)
		assert_gt(ItemDesign.describe(_info(id)).size(), 1, id)


func test_a_swords_numbers_follow_the_plan() -> void:
	var info: Dictionary = _info("sword")
	# Steel's edge is 22, and the edge is 0.8 m long.
	assert_almost_eq(float(info["damage"]), 22.0 * (0.7 + 0.8), 0.001)
	assert_almost_eq(float(info["swing_s"]), 0.35 + float(info["mass"]) * 0.05, 0.001)
	var durability: float = 0.0
	for part: Dictionary in info["parts"]:
		durability += float(Items.materials()[part["mat"]]["strength"]) * PartShape.of(part).volume * 1000.0 * 10.0
	assert_almost_eq(float(info["durability"]), durability, 1.0)


func test_an_edge_counts_up_to_a_limit() -> void:
	var parts: Array[Dictionary] = ExampleItems.parts_of("sword")
	parts[2]["size"] = Vector3(0.08, 1.7, 0.02)
	assert_almost_eq(float(ItemDesign.info_of("x", "x", parts)["damage"]), 22.0 * 2.0, 0.001)


func test_battery_life_is_energy_over_watts() -> void:
	var info: Dictionary = _info("drill")
	assert_almost_eq(float(info["joules"]) / float(info["watts"]), 60000.0 / 150.0, 0.001)
	assert_eq(info["tool"], "drill")
	assert_eq(info["tier"], 2)


func test_what_cant_be_an_item() -> void:
	assert_eq(ItemDesign.why_not([]), ItemDesign.EMPTY)
	var chair: Array[Dictionary] = ExampleItems.parts_of("chair")
	chair[0]["pos"] = Vector3(3, 0, 0)
	assert_eq(ItemDesign.why_not(chair), ItemDesign.TOO_LARGE % 2.0)
	var chest: Array[Dictionary] = [ExampleItems._device("chest", 1.0, Vector3.ZERO, Vector3.UP)]
	assert_ne(ItemDesign.why_not(chest), "")
	var many: Array[Dictionary] = []
	for i: int in 101:
		many.append(chair[1])
	assert_eq(ItemDesign.why_not(many), ItemDesign.TOO_MANY % 100)


func test_hints_say_what_is_missing() -> void:
	var drill: Array[Dictionary] = ExampleItems.parts_of("drill")
	assert_eq(ItemDesign.hint_for(drill), "")
	drill.remove_at(3)
	assert_string_contains(ItemDesign.hint_for(drill), "energy cell")
	assert_string_contains(ItemDesign.hint_for([ExampleItems.parts_of("sword")[2]]), "grip")


func test_the_same_design_has_the_same_id() -> void:
	assert_eq(ExampleItems.print_of("sword")["id"], ExampleItems.print_of("sword")["id"])
	assert_ne(ExampleItems.print_of("sword")["id"], ExampleItems.print_of("drill")["id"])


func test_held_things_point_the_right_way() -> void:
	# Up in the hand is +y, ahead is -z.
	var sword: Dictionary = _info("sword")
	var tip: Vector3 = sword["hold"] * (Vector3(sword["parts"][2]["pos"]) + Vector3.UP * 0.4)
	assert_gt(tip.y, 0.8)
	assert_almost_eq(tip.x, 0.0, 0.001)
	var drill: Dictionary = _info("drill")
	var bit: Vector3 = drill["hold"] * Vector3(drill["parts"][1]["pos"])
	assert_lt(bit.z, -0.2)
	assert_gt(bit.y, 0.1)
	var bag: Dictionary = _info("backpack")
	var strap: Vector3 = bag["hold"] * Vector3(bag["parts"][3]["pos"])
	var body: Vector3 = bag["hold"] * Vector3(bag["parts"][0]["pos"])
	assert_lt(strap.z, body.z, "the straps are on the side of the person")


func test_a_seat_faces_away_from_its_back() -> void:
	var seat: Transform3D = _info("chair")["device"]["seat_at"]
	assert_almost_eq(-seat.basis.z, Vector3.FORWARD, Vector3.ONE * 0.001)


func test_used_things_keep_their_state() -> void:
	var design: Dictionary = ExampleItems.print_of("drill")
	Items.add_design(design["id"], ItemDesign.info_of(design["id"], "Drill", design["parts"]))
	var bag: Inventory = Inventory.new(100, 3)
	assert_true(bag.add(design["id"], 1))
	bag.use_up(0, "used", 500.0)
	bag.use_up(0, "wear", 2.0)
	assert_eq(bag.state_of(design["id"]), {"used": 500.0, "wear": 2.0})
	var other: Inventory = Inventory.new(100, 3)
	assert_true(other.add(design["id"], 1, bag.state_of(design["id"])))
	assert_almost_eq(Items.energy_in(other.slots[0]), 59500.0, 0.001)
	assert_true(other.add(design["id"], 1))
	assert_eq(other.count_of(design["id"]), 2)
	assert_eq(other.slots.filter(func(slot: Dictionary) -> bool: return slot.has("used")).size(), 1)
	bag.use_up(0, "used", -INF)
	bag.use_up(0, "wear", -INF)
	assert_eq(bag.slots[0], {"id": design["id"], "count": 1})
