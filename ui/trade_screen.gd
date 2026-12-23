class_name TradeScreen
extends GameScreen
## The trading post's window. Every button only asks the Host.

## How many units of a material each button trades.
const BUNCH: int = 20

var _money: Label
var _mine: VBoxContainer
var _goods: VBoxContainer


func setup(world: GameWorld) -> void:
	_world = world
	var row: HBoxContainer = _add_columns()
	var left: VBoxContainer = _add_panel(row, 660)
	_money = _add_label(left, "", 28)
	_mine = _add_list(left)
	_add_label(left, "Selling a lot of one thing lowers its price for a few days.", 18)
	var right: VBoxContainer = _add_panel(row, 560)
	_add_label(right, "Buy", 28)
	_goods = _add_list(right)
	_me().inventory.changed.connect(refresh)
	world.state.market.changed.connect(refresh)


func refresh() -> void:
	if not visible:
		return
	var market: Market = _world.state.market
	var bag: Inventory = _me().inventory
	_money.text = "Sell      You have %s" % Money.text(_me().money)
	_clear(_mine)
	for id: String in Items.materials():
		var count: int = bag.count_of(id)
		if count == 0:
			continue
		var some: int = mini(count, BUNCH)
		var line: String = "%s  %d" % [Items.name_of(id), count]
		if market.level(id) < 1.0:
			line += "   (price at %d%%)" % roundi(market.level(id) * 100.0)
		var row: HBoxContainer = _add_row(_mine, id, line)
		_add_button(
			row, "%d for %s" % [some, Money.text(market.offer(id, some))], true,
			_ask.bind("trade_sell", id, some)
		)
		if count > some:
			_add_button(
				row, "All for %s" % Money.text(market.offer(id, count)), true,
				_ask.bind("trade_sell", id, count)
			)
	if _mine.get_child_count() == 0:
		_add_label(_mine, "You have no materials to sell.", 20)
	_clear(_goods)
	for id: String in market.goods():
		var count: int = BUNCH if Items.is_material(id) else 1
		var price: int = market.asking(id, count)
		var row: HBoxContainer = _add_row(_goods, id, "%s × %d" % [Items.name_of(id), count])
		_add_button(
			row, Money.text(price), _me().money >= price and bag.room_for(id) >= count,
			_ask.bind("trade_buy", id, count)
		)


func _ask(action: String, id: String, count: int) -> void:
	_world.answer(_world.ask(action, [id, count]))
