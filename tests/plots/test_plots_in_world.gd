extends GutTest
## Claims, deals and permissions through the real Host, with made-up friends
## standing where the test puts them.

const ME: String = GameWorld.LOCAL_PLAYER
const ANA: String = "p_ana"
const BEN: String = "p_ben"

var world: GameWorld
var land: Land
var spot: Vector3
var here: Vector2i


func before_all() -> void:
	App.world_state = WorldState.new(App.SMOKE_SEED)
	App.world_folder = ""
	world = load(App.GAME_WORLD).instantiate()
	add_child(world)
	await wait_until(func() -> bool: return world.is_loaded, 90.0)
	world.set_process(false)
	land = world.state.land


func after_all() -> void:
	world.close()
	await wait_process_frames(2)
	world.queue_free()
	await wait_process_frames(2)


func before_each() -> void:
	land.chunks.clear()
	world.host._ready_at.clear()
	world.state.drops.clear()
	world.state.market.load_data({"sold": {}, "minute": world.state.minutes})
	for id: String in [ME, ANA, BEN]:
		var player: PlayerState = world.state.player(id)
		player.name = id
		player.money = 100000
		player.has_used_free_plot = false
		player.inventory.load_data({"materials": {}, "slots": []})
		player.leftovers.clear()
	# A free chunk next to the start that the ground is loaded for.
	var start: Vector2i = world.gen.chunk_at(world.gen.find_start())
	for side: Vector2i in Land.SIDES:
		if world.rules.land_prices.why_not_free(start + side).is_empty():
			here = start + side
	var edge: Vector2 = Vector2(world.gen.find_start().x, world.gen.find_start().z) + Vector2(here - start) * 36.0
	spot = Vector3(edge.x, world.gen.height_at(edge.x, edge.y), edge.y)
	_everyone_to(spot)


func _everyone_to(at: Vector3) -> void:
	for id: String in [ANA, BEN]:
		world.state.player(id).position = at
	world.player.position = at


func _ask(who: String, action: String, args: Array) -> String:
	world.host._budgets.clear()
	return world.host.handle(who, action, args)


func _price(who: String) -> int:
	return world.rules.land_prices.price(here, land.paid_chunks(who))


func _give_flag(who: String) -> void:
	world.state.player(who).inventory.add("claim_flag", 1)


func _money(who: String) -> int:
	return world.state.player(who).money


func test_first_plot_is_free_once() -> void:
	assert_eq(_ask(ME, "claim_free", [here]), "")
	assert_eq(land.owner_of(here), ME)
	assert_eq(_money(ME), 100000)
	assert_eq(_ask(ANA, "claim_free", [here]), "Someone already owns this plot")
	assert_eq(_ask(ME, "sell_land", [here]), "")
	assert_eq(_money(ME), 100000, "the free plot sells for nothing")
	assert_eq(_ask(ME, "claim_free", [here]), "You already had your free plot")


func test_claims_need_a_flag_the_money_and_being_there() -> void:
	var price: int = _price(ANA)
	assert_eq(_ask(ANA, "claim", [here, price]), "You need a claim flag from the trading post")
	_give_flag(ANA)
	assert_eq(_ask(ANA, "claim", [here, price - 100]), Host.PRICE_CHANGED)
	assert_eq(_ask(ANA, "claim", [here + Vector2i(3, 0), price]), Host.TOO_FAR)
	world.state.player(ANA).money = price - 1
	assert_eq(_ask(ANA, "claim", [here, price]), Host.NO_MONEY)
	assert_true(land.chunks.is_empty())
	_everyone_to(world.gen.find_start())
	var start: Vector2i = world.gen.chunk_at(world.gen.find_start())
	assert_eq(_ask(ANA, "claim_free", [start]), Host.TRADERS_LAND)


func test_two_buyers_at_once_only_one_gets_it_and_pays() -> void:
	_give_flag(ANA)
	_give_flag(BEN)
	var price: int = _price(ANA)
	var answers: Array[String] = [
		_ask(ANA, "claim", [here, price]), _ask(BEN, "claim", [here, price]),
	]
	assert_eq(answers.count(""), 1)
	assert_eq(land.owner_of(here), ANA)
	assert_eq(_money(ANA), 100000 - price)
	assert_eq(_money(BEN), 100000)
	assert_eq(world.state.player(BEN).inventory.count_of("claim_flag"), 1, "keeps the flag")


func test_buying_and_reselling_to_the_bank_loses_money() -> void:
	for round_number: int in 5:
		_give_flag(ANA)
		var before: int = _money(ANA)
		var price: int = _price(ANA)
		assert_eq(_ask(ANA, "claim", [here, price]), "")
		assert_eq(_ask(ANA, "sell_land", [here]), "")
		assert_eq(_money(ANA), before - price + floori(price * 0.7 + 0.0001))
	assert_eq(_ask(ANA, "sell_land", [here]), Host.NOT_YOURS, "can't sell it twice")


func test_a_visitor_cannot_change_anything() -> void:
	land.take(here, BEN, 0, 0, true)
	world.state.player(ANA).inventory.add("stone_pick", 1)
	world.state.player(ANA).inventory.add("wood", 5)
	world.state.add_drop("gold", 5, spot + Vector3.UP * 0.3)
	var number: int = world.state.drops.keys()[0]
	var plants: Array[WorldGen.Plant] = world.plants.standing_in(here)
	var before: PackedByteArray = var_to_bytes(world.state.player(ANA).inventory.to_data())
	assert_eq(_ask(ANA, "dig", [spot]), Host.NOT_ALLOWED)
	assert_eq(_ask(ANA, "pick_drop", [number]), Host.NOT_ALLOWED)
	assert_eq(_ask(ANA, "drop_material", ["wood", 5]), Host.NO_DROPPING)
	assert_eq(_ask(ANA, "drop_slot", [0]), Host.NO_DROPPING)
	assert_eq(_ask(ANA, "sell_land", [here]), Host.NOT_YOURS)
	assert_eq(_ask(ANA, "list_land", [here, 0]), Host.NOT_YOURS)
	assert_eq(_ask(ANA, "offer_rent", [here, 100]), Host.NOT_YOURS)
	assert_eq(_ask(ANA, "set_access", [here, ANA, 4]), Host.NOT_YOURS)
	var tried: Dictionary[bool, bool] = {}
	for plant: WorldGen.Plant in plants:
		world.state.player(ANA).position = plant.transform.origin + Vector3(0.6, 0.3, 0.0)
		if world.gen.chunk_at(world.state.player(ANA).position) != here:
			continue
		var action: String = "chop" if plant.is_tree else "pick_plant"
		assert_eq(_ask(ANA, action, [here, plant.id]), Host.NOT_ALLOWED)
		tried[plant.is_tree] = true
	assert_true(tried.has(false), "there was something to pick")
	assert_eq(var_to_bytes(world.state.player(ANA).inventory.to_data()), before)
	assert_eq(world.state.drops.size(), 1)


func test_digging_over_a_border_needs_both_sides() -> void:
	var start: Vector2i = world.gen.chunk_at(world.gen.find_start())
	land.take(here, BEN, 0, 0, true)
	world.state.player(ANA).inventory.add("stone_pick", 1)
	var out: Vector3 = Vector3(start.x - here.x, 0, start.y - here.y)
	var middle: Vector3 = Vector3(here.x + 0.5, 0, here.y + 0.5) * 64.0
	for step: Array in [[0.5, Host.NOT_ALLOWED], [3.0, ""]]:
		var at: Vector3 = middle + out * (32.0 + step[0])
		at.y = world.gen.height_at(at.x, at.z)
		world.state.player(ANA).position = at
		assert_eq(_ask(ANA, "dig", [at]), step[1], "%.1f m outside the border" % step[0])


func test_builders_can_dig_and_co_owners_cannot_sell() -> void:
	land.take(here, BEN, 0, 0, true)
	world.state.player(ANA).inventory.add("stone_pick", 1)
	assert_eq(_ask(BEN, "set_access", [here, ANA, Land.Level.HELPER]), "")
	assert_eq(_ask(ANA, "dig", [spot]), Host.NOT_ALLOWED)
	assert_eq(_ask(BEN, "set_access", [here, ANA, Land.Level.BUILDER]), "")
	assert_eq(_ask(ANA, "dig", [spot]), "")
	assert_eq(_ask(ANA, "set_access", [here, ME, Land.Level.BUILDER]), Host.NOT_YOURS)
	assert_eq(_ask(BEN, "set_access", [here, ANA, Land.Level.CO_OWNER]), "")
	assert_eq(_ask(ANA, "set_access", [here, ME, Land.Level.BUILDER]), "")
	assert_eq(_ask(ANA, "set_access", [here, BEN, Land.Level.BLOCKED]), Host.NOT_POSSIBLE)
	assert_eq(_ask(ANA, "sell_land", [here]), Host.NOT_YOURS)
	for level: int in [-2, 5, 99]:
		assert_eq(_ask(BEN, "set_access", [here, ANA, level]), Host.NOT_POSSIBLE)
	assert_eq(_ask(BEN, "set_access", [here, "p_nobody", 1]), Host.NOT_POSSIBLE)


func test_selling_to_another_player() -> void:
	land.take(here, BEN, 30000, 30000, false)
	assert_eq(_ask(ANA, "buy_land", [here, 0]), "This plot isn't for sale")
	assert_eq(_ask(BEN, "list_land", [here, 50000]), "")
	assert_eq(_ask(ANA, "buy_land", [here, 40000]), Host.PRICE_CHANGED)
	assert_eq(_ask(ANA, "buy_land", [here, 50000]), "")
	assert_eq(_ask(ME, "buy_land", [here, 50000]), "This plot isn't for sale")
	assert_eq([_money(ANA), _money(BEN), _money(ME)], [50000, 150000, 100000])
	assert_eq(_ask(ANA, "sell_land", [here]), "")
	assert_eq(_money(ANA), 50000 + 21000, "the bank only returns 70% of what it got")


func test_rent_is_paid_every_day() -> void:
	land.take(here, BEN, 0, 0, true)
	world.state.player(ANA).money = 2500
	assert_eq(_ask(BEN, "offer_rent", [here, 1000]), "")
	assert_eq(_ask(ANA, "rent", [here, 1000]), "")
	assert_eq(land.level_of(ANA, here), Land.Level.BUILDER)
	assert_eq(_ask(BEN, "sell_land", [here]), Host.RENTED_OUT)
	var minute: float = world.state.minutes
	world.state.minutes += world.state.day_minutes
	world.host.collect_rents()
	world.host.collect_rents()
	assert_eq([_money(ANA), _money(BEN)], [500, 102000], "two days, each paid once")
	world.state.minutes += world.state.day_minutes
	world.host.collect_rents()
	assert_eq([_money(ANA), _money(BEN)], [500, 102000], "can't pay, so nothing moves")
	assert_eq(land.level_of(ANA, here), Land.Level.VISITOR, "and the rent ends")
	world.state.minutes = minute


func test_an_owner_who_ends_the_rent_pays_the_day_back() -> void:
	land.take(here, BEN, 0, 0, true)
	_ask(BEN, "offer_rent", [here, 1000])
	_ask(ANA, "rent", [here, 1000])
	assert_eq(_ask(ME, "end_rent", [here]), Host.NOT_YOURS)
	assert_eq(_ask(BEN, "end_rent", [here]), "")
	assert_eq([_money(ANA), _money(BEN)], [100000, 100000])


func test_trading() -> void:
	assert_eq(_ask(ANA, "trade_buy", ["claim_flag", 1]), Host.TOO_FAR)
	_everyone_to(world.gen.posts[0].origin + world.gen.posts[0].basis * Vector3(0, 0, -6))
	assert_eq(_ask(ANA, "trade_buy", ["claim_flag", 1]), "")
	assert_eq(_money(ANA), 98000)
	var bag: Inventory = world.state.player(ANA).inventory
	bag.add("copper", 150)
	assert_eq(_ask(ANA, "trade_sell", ["copper", 150]), "")
	assert_eq(_money(ANA), 98000 + 10000 + 4750)
	assert_eq(bag.count_of("copper"), 0)
	for fake: Array in [["copper", 1], ["copper", -5], ["claim_flag", 1], ["nothing", 1], ["wood", 0]]:
		assert_ne(_ask(ANA, "trade_sell", fake), "", str(fake))
	for fake: Array in [
		["gold", 1], ["claim_flag", -1], ["claim_flag", 0], ["nothing", 1], ["wood", 9223372036854775807],
		["wood", 401],
	]:
		assert_ne(_ask(ANA, "trade_buy", fake), "", str(fake))
	assert_eq(_money(ANA), 112750)


func test_looking_at_the_trader_opens_a_trade_the_host_accepts() -> void:
	var post: Transform3D = world.gen.posts[0]
	var player: Player = world.player
	for from: Vector3 in [Vector3(0, 0.3, -3.2), Vector3(-7, 0.3, -7), Vector3(9, 0.3, 5), Vector3(0, 0.3, 8)]:
		player.position = post * from
		player.velocity = Vector3.ZERO
		player.look_at(Vector3(post.origin.x, player.position.y, post.origin.z))
		player.pitch = 0.0
		await wait_physics_frames(2)
		if player.tools.is_looking_at_post():
			assert_eq(_ask(ME, "trade_buy", ["wood", 1]), "", str(from))
		else:
			assert_ne(from, Vector3(0, 0.3, -3.2), "works in front of the counter")


func test_the_traders_ground_cannot_be_dug() -> void:
	var at: Vector3 = world.gen.posts[0].origin + world.gen.posts[0].basis * Vector3(0, 0, -8)
	at.y = world.gen.height_at(at.x, at.z)
	_everyone_to(at)
	world.state.player(ANA).inventory.add("stone_pick", 1)
	assert_eq(_ask(ANA, "dig", [at]), Host.TRADERS_LAND)


func test_blocked_players_are_pushed_out() -> void:
	land.take(here, BEN, 0, 0, true)
	_ask(BEN, "set_access", [here, ME, Land.Level.BLOCKED])
	world.player.position = spot + Vector3.UP * 0.5
	var pushed: Callable = func() -> bool: return world.gen.chunk_at(world.player.position) != here
	assert_true(await wait_until(pushed, 15.0), "pushed over the border")
	var middle: Vector3 = Vector3(here.x + 0.5, 0, here.y + 0.5) * 64.0
	assert_false(world.may_step(ANA, world.player.position, middle) and land.level_of(ANA, here) == 0)
	_ask(BEN, "set_access", [here, ANA, Land.Level.BLOCKED])
	assert_false(world.may_step(ANA, world.player.position, middle), "can't walk in")
	assert_eq(world.host.way_out_when_stuck(ANA, 0.0), Vector3.INF)
	var out: Vector3 = world.host.way_out_when_stuck(ANA, 60.0)
	assert_ne(world.gen.chunk_at(out), here, "put outside if pushing didn't help")


func test_plots_and_money_survive_saving() -> void:
	land.take(here, ANA, 30000, 30000, false)
	land.set_access(here, BEN, Land.Level.HELPER)
	world.state.player(ANA).money = 12345
	world.state.market.add_sale("iron", 300)
	var parts: Dictionary[String, Dictionary] = world.state.snapshot(64)
	var copy: WorldState = WorldState.decode(WorldState.encode(parts))
	assert_eq(copy.land.chunks[here], land.chunks[here])
	assert_eq(copy.player(ANA).money, 12345)
	assert_almost_eq(copy.market.level("iron"), 0.85, 0.001)
	# What a friend gets when joining: everyone's plots, but only their own money.
	var theirs: WorldState = WorldState.decode(WorldState.encode(world.state.snapshot_for(ANA, 64)))
	assert_eq(theirs.my_id, ANA)
	assert_eq(theirs.player(ME).money, 12345)
	assert_eq(theirs.players.size(), 1)
	assert_eq(theirs.names[BEN], BEN)
