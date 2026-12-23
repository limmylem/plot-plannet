extends GutTest


func test_shows_and_reads_money() -> void:
	assert_eq(Money.text(100000), "$1,000")
	assert_eq(Money.text(1250), "$12.50")
	assert_eq(Money.text(20), "$0.20")
	assert_eq(Money.text(-123456789), "-$1,234,567.89")
	assert_eq(Money.parse("$1,250"), 125000)
	assert_eq(Money.parse(" 12.5 "), 1250)
	for typed: String in ["", "abc", "-5", "nan", "inf", "1e99999999999", "12 34"]:
		assert_eq(Money.parse(typed), -1, typed)


func test_trader_prices_match_the_plan() -> void:
	var market: Market = Market.new(24.0)
	assert_eq(market.offer("wood", 1), 20)
	assert_eq(market.offer("copper", 10), 1000)
	assert_eq(market.asking("wood", 10), 600, "three times what it pays")
	assert_eq(market.asking("claim_flag", 1), 2000)
	assert_eq(market.asking("uranium", 1), -1, "not for sale")


func test_prices_fall_with_supply_and_recover() -> void:
	var market: Market = Market.new(24.0)
	# 100 at $1, 100 at $0.95 and 50 at $0.90.
	assert_eq(market.offer("copper", 250), 10000 + 9500 + 4500)
	market.add_sale("copper", 200)
	assert_almost_eq(market.level("copper"), 0.9, 0.001)
	assert_eq(market.level("iron"), 1.0, "other materials keep their price")
	market.add_sale("copper", 100000)
	assert_almost_eq(market.level("copper"), 0.4, 0.001)
	market.pass_time(24.0)
	assert_almost_eq(market.level("copper"), 0.5, 0.001)
	market.pass_time(24.0 * 6.0)
	assert_almost_eq(market.level("copper"), 1.0, 0.001)


func test_selling_in_parts_never_pays_more() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	for id: String in Items.materials():
		var parts: Market = Market.new(24.0)
		var total: int = 0
		var units: int = 0
		for i: int in 30:
			var count: int = rng.randi_range(1, 90)
			total += parts.offer(id, count)
			parts.add_sale(id, count)
			units += count
		assert_lte(total, Market.new(24.0).offer(id, units), id)


func test_nothing_the_trader_sells_can_be_sold_back_for_more() -> void:
	var market: Market = Market.new(24.0)
	for id: String in market.goods():
		if Items.is_material(id):
			assert_gt(market.asking(id, 1), market.offer(id, 1), id)
