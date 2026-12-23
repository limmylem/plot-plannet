class_name PlotScreen
extends GameScreen
## About the plot the player is standing on: its price, its owner, and what
## others may do there. Every button only asks the Host.

var _title: Label
var _about: Label
var _actions: VBoxContainer
var _access_panel: Control
var _access: VBoxContainer
var _chunk: Vector2i


func setup(world: GameWorld) -> void:
	open_action = "plot"
	_world = world
	var row: HBoxContainer = _add_columns()
	var left: VBoxContainer = _add_panel(row, 560)
	_title = _add_label(left, "", 30)
	_about = _add_label(left, "", 21)
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_actions = VBoxContainer.new()
	_actions.add_theme_constant_override("separation", 12)
	left.add_child(_actions)
	var right: VBoxContainer = _add_panel(row, 560)
	_access_panel = right.get_parent()
	_add_label(right, "What others may do on this plot", 26)
	_access = _add_list(right)
	_add_label(right, "Visitors can only look. Builders can also dig and take things.", 18)
	_me().inventory.changed.connect(refresh)
	world.state.land.changed.connect(func(_changed: Vector2i) -> void: refresh())


func can_open() -> bool:
	return not _world.build_tools.is_on


func set_open(is_open: bool) -> void:
	_chunk = _world.gen.chunk_at(_world.player.position)
	super(is_open)


func refresh() -> void:
	if not visible:
		return
	var land: Land = _world.state.land
	var level: Land.Level = land.level_of(_world.state.my_id, _chunk)
	var is_owned: bool = land.chunks.has(_chunk)
	_title.text = _world.describe_plot(_chunk)
	_clear(_actions)
	_access_panel.visible = is_owned and level >= Land.Level.CO_OWNER
	if _world.gen.is_landmark(_chunk):
		_about.text = "The trader's land isn't for sale."
	elif not is_owned:
		_show_wild()
	else:
		_show_owned(level)
	if _access_panel.visible:
		_show_access()


func _show_wild() -> void:
	var prices: LandPrices = _world.rules.land_prices
	var price: int = prices.price(_chunk, _world.state.land.paid_chunks(_world.state.my_id))
	_about.text = "Biome: %s\nOre underneath: %s\nPrice: %s\nYou have %s" % [
		prices.biome_of(_chunk).capitalize(), _describe_richness(prices.richness_of(_chunk)),
		Money.text(price), Money.text(_me().money),
	]
	if not _me().has_used_free_plot:
		var problem: String = prices.why_not_free(_chunk)
		_add_button(
			_actions, "Take this as your free plot", problem.is_empty(), _ask.bind("claim_free", [_chunk])
		)
		if not problem.is_empty():
			_add_note(problem + ".")
	var has_flag: bool = _me().inventory.count_of("claim_flag") > 0
	_add_button(
		_actions, "Buy for %s" % Money.text(price), has_flag and _me().money >= price,
		_ask.bind("claim", [_chunk, price])
	)
	if not has_flag:
		_add_note("Buying needs a claim flag from the trading post.")


func _show_owned(level: Land.Level) -> void:
	var land: Land = _world.state.land
	var entry: Dictionary = land.chunks[_chunk]
	_about.text = "Size: %s\nYour role here: %s" % [
		_chunks_text(land.plot_of(_chunk).size()), Land.LEVEL_NAMES[level],
	]
	if entry["asking"] >= 0:
		_about.text += "\nThis chunk is for sale for %s." % Money.text(entry["asking"])
	if entry["rental"] != 0:
		_about.text += "\n%s for %s a day%s." % [
			_chunks_text(land.rental_of(_chunk).size()), Money.text(entry["rent"]),
			"" if entry["tenant"].is_empty() else
				", rented by %s" % _world.state.names.get(entry["tenant"], "someone"),
		]
	if level == Land.Level.OWNER:
		_show_owner_buttons(entry)
	else:
		_show_other_buttons(entry)


func _show_owner_buttons(entry: Dictionary) -> void:
	if not entry["tenant"].is_empty():
		_add_button(_actions, "End the rent", true, _ask.bind("end_rent", [_chunk]))
		_add_note("You pay back the day that was already paid. You can't sell while it's rented out.")
		return
	if entry["asking"] >= 0:
		_add_button(_actions, "Stop selling", true, _ask.bind("list_land", [_chunk, Land.NOT_FOR_SALE]))
	else:
		_add_price_row("Price in dollars", "Offer this chunk for sale", "list_land")
	if entry["rental"] != 0:
		_add_button(_actions, "Stop renting out", true, _ask.bind("offer_rent", [_chunk, Land.NOT_FOR_SALE]))
	else:
		_add_price_row("Dollars per day", "Offer the plot for rent", "offer_rent")
	var sell: Button = Button.new()
	sell.text = "Sell this chunk to the bank for %s" % Money.text(
		_world.rules.land_prices.refund(entry)
	)
	sell.focus_mode = Control.FOCUS_NONE
	sell.custom_minimum_size.y = 44
	sell.pressed.connect(_sell_to_bank.bind(sell))
	_actions.add_child(sell)
	_add_note("A sale includes everything on the chunk.")


func _show_other_buttons(entry: Dictionary) -> void:
	var money: int = _me().money
	if entry["tenant"] == _world.state.my_id:
		_add_button(_actions, "Stop renting", true, _ask.bind("end_rent", [_chunk]))
		return
	if not entry["tenant"].is_empty():
		return
	if entry["asking"] >= 0:
		_add_button(
			_actions, "Buy for %s" % Money.text(entry["asking"]), money >= entry["asking"],
			_ask.bind("buy_land", [_chunk, entry["asking"]])
		)
	if entry["rental"] != 0:
		_add_button(
			_actions, "Rent for %s a day" % Money.text(entry["rent"]), money >= entry["rent"],
			_ask.bind("rent", [_chunk, entry["rent"]])
		)
	if entry["asking"] >= 0 or entry["rental"] != 0:
		_add_note("You have %s." % Money.text(money))


func _add_price_row(hint: String, text: String, action: String) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	_actions.add_child(row)
	var price: LineEdit = LineEdit.new()
	price.placeholder_text = hint
	price.custom_minimum_size = Vector2(190, 44)
	row.add_child(price)
	_add_button(row, text, true, func() -> void: _offer(price.text, action))


func _chunks_text(count: int) -> String:
	return "1 chunk" if count == 1 else "%d chunks" % count


# Selling can't be undone, so the first press only asks.
func _sell_to_bank(button: Button) -> void:
	if button.has_meta("is_sure"):
		_ask("sell_land", [_chunk])
	else:
		button.set_meta("is_sure", true)
		button.text = "Press again to sell it. This can't be undone."


func _show_access() -> void:
	var land: Land = _world.state.land
	var access: Dictionary = land.chunks[_chunk]["access"]
	_clear(_access)
	_add_person(Land.EVERYONE, "Everyone", access)
	for id: String in _world.state.names:
		if id != land.owner_of(_chunk) and id != _world.state.my_id:
			_add_person(id, _world.state.names[id], access)


func _add_person(id: String, shown_name: String, access: Dictionary) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	_access.add_child(row)
	_add_label(row, shown_name, 21).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var choice: OptionButton = OptionButton.new()
	choice.custom_minimum_size = Vector2(240, 44)
	if id != Land.EVERYONE:
		choice.add_item("Same as everyone", 100)
	for level: int in range(Land.Level.BLOCKED, Land.Level.OWNER):
		choice.add_item(Land.LEVEL_NAMES[level], level)
	var now: int = access.get(id, Land.Level.VISITOR if id == Land.EVERYONE else 100)
	choice.select(choice.get_item_index(now))
	choice.item_selected.connect(
		func(index: int) -> void:
			var level: int = choice.get_item_id(index)
			_ask("set_access", [_chunk, id, -1 if level == 100 else level])
	)
	row.add_child(choice)


func _offer(typed: String, action: String) -> void:
	var price: int = Money.parse(typed)
	if price < 0:
		_world.hud.show_message("Type a price, like 500")
	else:
		_ask(action, [_chunk, price])


func _ask(action: String, args: Array) -> void:
	_world.answer(_world.ask(action, args))


func _add_note(text: String) -> void:
	var note: Label = _add_label(_actions, text, 18)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _describe_richness(richness: float) -> String:
	if richness < 0.9:
		return "little"
	return "normal" if richness < 1.12 else ("a lot" if richness < 1.35 else "very rich")
