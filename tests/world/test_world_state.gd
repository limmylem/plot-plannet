extends GutTest


# The layout Milestone 2 saved.
func _format_1() -> Dictionary[String, Dictionary]:
	var state: WorldState = WorldState.new(77)
	state.player("owner").inventory.add("stone", 12)
	state.add_drop("wood", 5, Vector3(1, 2, 3))
	state.mark_gathered(Vector2i(2, 3), 4, 1.5)
	var parts: Dictionary[String, Dictionary] = state.snapshot(32)
	_remove_format_3(parts)
	for part: String in parts:
		parts[part]["format"] = 1
	parts[WorldState.WORLD_PART].erase("id")
	parts[WorldState.PLAYERS_PART]["players"]["owner"].erase("name")
	return parts


# Takes out what Milestone 4 added, which leaves the layout Milestone 3 saved.
func _remove_format_3(parts: Dictionary[String, Dictionary]) -> void:
	parts.erase(WorldState.MONEY_PART)
	parts.erase(WorldState.PLOTS_PART)
	for id: String in parts[WorldState.PLAYERS_PART]["players"]:
		parts[WorldState.PLAYERS_PART]["players"][id].erase("has_used_free_plot")
	for part: String in parts:
		parts[part]["format"] = 2


func test_worlds_from_milestone_5_still_open() -> void:
	var old: WorldState = WorldState.new(5)
	old.builds.change([], [{
		"id": old.builds.new_id(), "shape": "block", "mat": "wood", "size": Vector3.ONE, "pos": Vector3(3, 4, 5),
		"rot": Quaternion.IDENTITY, "color": 0xA8794B, "finish": "matte", "cost": 20,
	}])
	var parts: Dictionary[String, Dictionary] = old.snapshot(64)
	for part: String in parts:
		parts[part]["format"] = 4
		if not parts[part].get("builds", {}).is_empty():
			parts[part]["builds"].erase("devices")
			parts[part]["builds"].erase("cables")
	var state: WorldState = WorldState.decode(WorldState.encode(parts))
	assert_not_null(state)
	assert_eq(state.builds.parts, old.builds.parts)
	assert_true(state.builds.devices.is_empty())
	assert_true(state.builds.cables.is_empty())


func test_worlds_from_milestone_4_still_open() -> void:
	var old: WorldState = WorldState.new(5)
	old.player("owner").money = 4321
	old.land.take(Vector2i(2, 3), "owner", 0, 0, true)
	old.mark_gathered(Vector2i(2, 3), 4, 1.5)
	var parts: Dictionary[String, Dictionary] = old.snapshot(64)
	for part: String in parts:
		parts[part]["format"] = 3
		parts[part].erase("builds")
		parts[part].erase("next_part")
	var state: WorldState = WorldState.decode(WorldState.encode(parts))
	assert_not_null(state)
	assert_eq(state.player("owner").money, 4321)
	assert_eq(state.land.owner_of(Vector2i(2, 3)), "owner")
	assert_eq(state.gathered[Vector2i(2, 3)], {4: 1.5})
	assert_true(state.builds.parts.is_empty())
	assert_eq(state.builds.new_id(), 1)


func test_worlds_from_milestone_3_still_open() -> void:
	var old: WorldState = WorldState.new(5)
	old.player("owner").inventory.add("copper", 7)
	old.player("p_anna").name = "Anna"
	var parts: Dictionary[String, Dictionary] = old.snapshot(64)
	_remove_format_3(parts)
	var state: WorldState = WorldState.decode(WorldState.encode(parts))
	assert_not_null(state)
	assert_eq(state.player("owner").inventory.count_of("copper"), 7)
	for id: String in ["owner", "p_anna"]:
		assert_eq(state.player(id).money, 100000, "starts with $1,000")
		assert_false(state.player(id).has_used_free_plot)
	assert_true(state.land.chunks.is_empty())
	assert_eq(state.names["p_anna"], "Anna")


func test_a_new_save_without_its_money_is_not_opened() -> void:
	# Opening it anyway would quietly give everyone their starting money again.
	var parts: Dictionary[String, Dictionary] = WorldState.new(5).snapshot(64)
	parts.erase(WorldState.MONEY_PART)
	assert_null(WorldState.decode(WorldState.encode(parts)))


func test_worlds_from_milestone_2_still_open() -> void:
	var state: WorldState = WorldState.decode(WorldState.encode(_format_1()))
	assert_not_null(state)
	assert_eq(state.world_seed, 77)
	assert_eq(state.player("owner").inventory.count_of("stone"), 12)
	assert_eq(state.drops.size(), 1)
	assert_eq(state.gathered[Vector2i(2, 3)], {4: 1.5})
	assert_eq(state.world_id.length(), 32, "gets an id")
	var again: WorldState = WorldState.decode(WorldState.encode(state.snapshot(32)))
	assert_eq(again.world_id, state.world_id, "and keeps it")


func test_a_joining_player_gets_only_their_own_things() -> void:
	var state: WorldState = WorldState.new(1)
	state.player("owner").inventory.add("stone", 12)
	state.player("p_anna").inventory.add("wood", 3)
	state.player("p_bob").inventory.add("fibre", 9)
	var parts: Dictionary[String, Dictionary] = state.snapshot_for("p_anna", 32)
	assert_eq(parts[WorldState.PLAYERS_PART]["players"].keys(), ["owner"])
	assert_eq(parts[WorldState.MONEY_PART]["players"].keys(), ["owner"])
	assert_false(var_to_str(parts).contains("fibre"), "nobody else's things")
	var copy: WorldState = WorldState.decode(WorldState.encode(parts))
	assert_eq(copy.player("owner").inventory.materials, {"wood": 3} as Dictionary[String, int])
	assert_eq(state.players.size(), 3, "the host's world is untouched")
