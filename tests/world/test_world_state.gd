extends GutTest


# The layout Milestone 2 saved.
func _format_1() -> Dictionary[String, Dictionary]:
	var state: WorldState = WorldState.new(77)
	state.player("owner").inventory.add("stone", 12)
	state.add_drop("wood", 5, Vector3(1, 2, 3))
	state.mark_gathered(Vector2i(2, 3), 4, 1.5)
	var parts: Dictionary[String, Dictionary] = state.snapshot(32)
	for part: String in parts:
		parts[part]["format"] = 1
	parts[WorldState.WORLD_PART].erase("id")
	parts[WorldState.PLAYERS_PART]["players"]["owner"].erase("name")
	return parts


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
	assert_false(var_to_str(parts).contains("p_bob"), "no other ids")
	var copy: WorldState = WorldState.decode(WorldState.encode(parts))
	assert_eq(copy.player("owner").inventory.materials, {"wood": 3} as Dictionary[String, int])
	assert_eq(state.players.size(), 3, "the host's world is untouched")
