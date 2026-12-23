extends GutTest
## Prices, plots and permissions, without opening the world.

const A: Vector2i = Vector2i(4, 4)

var prices: LandPrices
var gen: WorldGen
var land: Land


func before_all() -> void:
	gen = WorldGen.new(42)
	prices = LandPrices.new(gen)


func before_each() -> void:
	land = Land.new()


func test_price_matches_hand_worked_examples() -> void:
	# 400 × biome × richness × 1.12 ^ owned, worked out by hand.
	assert_eq(prices.formula(1.0, 1.0, 0), 40000, "average meadow, first purchase")
	assert_eq(prices.formula(1.0, 1.0, 1), 44800, "400 × 1.12")
	assert_eq(prices.formula(1.0, 1.0, 2), 50200, "400 × 1.2544 = 501.76")
	assert_eq(prices.formula(0.8, 0.8, 0), 25600, "cheapest: poor swamp")
	assert_eq(prices.formula(1.5, 2.0, 0), 120000, "dearest first purchase: rich coast")
	assert_eq(prices.formula(1.5, 1.2, 3), 101200, "720 × 1.404928 = 1011.55")
	assert_eq(prices.formula(1.0, 1.0, 10), 124200, "400 × 3.105848 = 1242.34")


func test_every_biome_has_a_price_in_the_plans_range() -> void:
	for biome: Dictionary in gen.biomes:
		assert_between(float(prices.rules["biome"][biome["id"]]), 0.8, 1.5, biome["id"])
	var total: float = 0.0
	var meadows: int = 0
	for x: int in range(-60, 60, 4):
		for z: int in range(-60, 60, 4):
			var chunk: Vector2i = Vector2i(x, z)
			assert_between(prices.richness_of(chunk), 0.8, 2.0)
			if prices.biome_of(chunk) == "meadow" and not gen.is_water(
				Vector3(x + 0.5, 0.0, z + 0.5) * 64.0 + Vector3.DOWN * 0.5
			):
				total += prices.price(chunk, 0) / 100.0
				meadows += 1
	assert_gt(meadows, 5)
	assert_almost_eq(total / meadows, 400.0, 60.0, "an average meadow costs about $400")


func test_the_bank_never_loses_money() -> void:
	# Thousands of random purchases, sales and deals between three players. What
	# they own together can never grow, even if they sell all of it to the bank.
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 11
	var people: Array[String] = ["owner", "p_1", "p_2"]
	var money: Dictionary[String, int] = {"owner": 1000000, "p_1": 1000000, "p_2": 1000000}
	for step: int in 4000:
		var who: String = people[rng.randi() % 3]
		var chunk: Vector2i = Vector2i(rng.randi_range(0, 4), rng.randi_range(0, 4))
		var owner_id: String = land.owner_of(chunk)
		if owner_id.is_empty():
			var price: int = prices.price(chunk, land.paid_chunks(who))
			if money[who] >= price:
				money[who] -= price
				land.take(chunk, who, price, price, false)
		elif owner_id == who:
			money[who] += prices.refund(land.chunks[chunk])
			land.release(chunk)
		else:
			var deal: int = rng.randi_range(0, money[who])
			money[who] -= deal
			money[owner_id] += deal
			land.take(chunk, who, deal, land.chunks[chunk]["bank_paid"], false)
		var worth: int = money["owner"] + money["p_1"] + money["p_2"]
		for entry: Dictionary in land.chunks.values():
			worth += prices.refund(entry)
		if worth > 3000000:
			assert_lte(worth, 3000000, "profit after %d steps" % step)
			return
	pass_test("no profit in 4000 steps")


func test_side_by_side_chunks_become_one_plot() -> void:
	land.take(A, "a", 0, 0, true)
	land.take(A + Vector2i(2, 0), "a", 1, 1, false)
	assert_eq(land.plot_of(A).size(), 1)
	land.take(A + Vector2i(1, 0), "a", 1, 1, false)
	assert_eq(land.plot_of(A).size(), 3)
	land.take(A + Vector2i(0, 1), "b", 1, 1, false)
	assert_eq(land.plot_of(A).size(), 3, "someone else's chunk stays apart")
	assert_eq(land.paid_chunks("a"), 2, "the free chunk doesn't count")
	land.release(A + Vector2i(1, 0))
	assert_eq(land.plot_of(A).size(), 1, "selling the middle splits it")


func test_permissions() -> void:
	assert_eq(land.level_of("b", A), Land.Level.BUILDER, "wild land is open")
	land.take(A, "a", 0, 0, true)
	assert_eq(land.level_of("a", A), Land.Level.OWNER)
	assert_eq(land.level_of("b", A), Land.Level.VISITOR, "visitor by default")
	land.set_access(A, Land.EVERYONE, Land.Level.BLOCKED)
	land.set_access(A, "b", Land.Level.CO_OWNER)
	assert_eq(land.level_of("c", A), Land.Level.BLOCKED)
	assert_eq(land.level_of("b", A), Land.Level.CO_OWNER)
	land.set_access(A, "b", -1)
	assert_eq(land.level_of("b", A), Land.Level.BLOCKED, "back to the same as everyone")


func test_merging_keeps_the_stricter_permissions() -> void:
	var right: Vector2i = A + Vector2i(2, 0)
	land.take(A, "a", 0, 0, true)
	land.take(right, "a", 1, 1, false)
	land.set_access(A, "b", Land.Level.BUILDER)
	land.set_access(right, Land.EVERYONE, Land.Level.BLOCKED)
	land.set_access(right, "c", Land.Level.HELPER)
	land.take(A + Vector2i(1, 0), "a", 1, 1, false)
	for chunk: Vector2i in land.plot_of(A):
		assert_eq(land.level_of("b", chunk), Land.Level.BLOCKED)
		assert_eq(land.level_of("c", chunk), Land.Level.VISITOR)
		assert_eq(land.level_of("d", chunk), Land.Level.BLOCKED)


func test_a_new_owner_starts_with_fresh_permissions() -> void:
	land.take(A, "a", 0, 0, true)
	land.set_access(A, "c", Land.Level.CO_OWNER)
	land.take(A, "b", 5, 0, false)
	assert_eq(land.level_of("c", A), Land.Level.VISITOR)
	assert_eq(land.level_of("a", A), Land.Level.VISITOR)


func test_renting() -> void:
	land.take(A, "a", 0, 0, true)
	land.take(A + Vector2i.RIGHT, "a", 1, 1, false)
	land.offer_rent(A, 500)
	assert_eq(land.level_of("b", A), Land.Level.VISITOR, "only offered")
	land.start_rent(A, "b", 24.0)
	assert_eq(land.level_of("b", A + Vector2i.RIGHT), Land.Level.BUILDER)
	assert_eq(land.rents_due(23.0).size(), 0)
	assert_eq(land.rents_due(24.0).size(), 1, "one payment for the whole plot")
	land.end_rent(A)
	assert_eq(land.level_of("b", A), Land.Level.VISITOR)


func test_way_out_leads_to_the_nearest_free_land() -> void:
	land.take(Vector2i(0, 0), "a", 0, 0, true)
	land.take(Vector2i(1, 0), "a", 1, 1, false)
	var at: Vector3 = Vector3(60.0, 5.0, 10.0)
	assert_eq(land.way_out("b", at, 64.0), Vector3.ZERO, "visitors may stay")
	land.set_access(Vector2i.ZERO, Land.EVERYONE, Land.Level.BLOCKED)
	assert_eq(land.way_out("a", at, 64.0), Vector3.ZERO)
	var way: Vector3 = land.way_out("b", at, 64.0)
	assert_almost_eq(way.z, -10.05, 0.01, "not into the owner's other chunk")
	assert_eq(way.x, 0.0)
	assert_eq(land.way_out("b", at + way, 64.0), Vector3.ZERO)


func test_free_plots_are_meadows_near_the_start() -> void:
	for world_seed: int in [1, 42, 99]:
		var g: WorldGen = WorldGen.new(world_seed)
		var p: LandPrices = LandPrices.new(g)
		var start: Vector2i = g.chunk_at(g.find_start())
		var choices: int = 0
		for x: int in range(-12, 13):
			for z: int in range(-12, 13):
				var chunk: Vector2i = start + Vector2i(x, z)
				choices += int(p.why_not_free(chunk).is_empty() and not g.is_landmark(chunk))
		assert_gte(choices, 8, "enough choice for 8 players in world %d" % world_seed)
		assert_ne(p.why_not_free(start + Vector2i(13, 0)), "")


func test_trading_posts() -> void:
	for world_seed: int in [1, 42, 99]:
		var g: WorldGen = WorldGen.new(world_seed)
		var start: Vector3 = g.find_start()
		assert_gt(g.posts.size(), 5, "others across the map")
		var home: float = Vector2(g.posts[0].origin.x - start.x, g.posts[0].origin.z - start.z).length()
		assert_almost_eq(home, 17.0, 0.1, "one at the start")
		for i: int in range(1, g.posts.size()):
			var offset: Vector2i = (g.chunk_at(g.posts[i].origin) - g.chunk_at(start)).abs()
			assert_gt(maxi(offset.x, offset.y), 5)
			assert_gt(g.posts[i].origin.y, 1.0, "on dry land")
