class_name CreativeScreen
extends GameScreen
## The window of creative mode: every item, ready-made examples, the time of day
## and places to go. Opens with N.

const COLUMNS: int = 9
const TIMES: Dictionary[String, String] = {
	"morning": "Morning", "noon": "Noon", "evening": "Evening", "night": "Night",
}
const PLACES: Dictionary[String, String] = {
	"start": "Start", "post": "Trading post", "plot": "My plot", "oil": "Oil spot",
}

var _items: VBoxContainer
var _controls: VBoxContainer
var _is_shown_on: int = -1


func setup(world: GameWorld) -> void:
	open_action = "creative"
	_world = world
	var row: HBoxContainer = _add_columns()
	var left: VBoxContainer = _add_panel(row, 760)
	_add_label(left, "Take anything", 28)
	_items = _add_list(left)
	_controls = _add_panel(row, 480)
	world.state.creative_changed.connect(refresh)


func refresh() -> void:
	if not visible:
		return
	var now: int = int(_world.state.is_creative) + 2 * int(_world.state.has_free_power)
	if now == _is_shown_on:
		return
	_is_shown_on = now
	var is_on: bool = _world.state.is_creative
	_items.get_parent().get_parent().get_parent().visible = is_on
	_show_controls(is_on)
	if is_on and _items.get_child_count() == 0:
		_show_items()


func _show_controls(is_on: bool) -> void:
	_clear(_controls)
	_add_label(_controls, "Creative mode", 28)
	if not is_on:
		var text: Label = _add_label(
			_controls,
			"For trying things out. Building is free, you can take any item, fly anywhere, dig with your "
			+ "hands, choose the time of day and jump to places.\n\nIt's for everyone in this world. "
			+ "You can turn it off again, but what you took stays.", 20
		)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_add_button(_controls, "Turn on", _world.host != null, _do.bind("switch", "on"))
		if _world.host == null:
			_add_label(_controls, CreativeHost.NOT_HOST + ".", 18)
		return
	_add_label(_controls, "F: Fly     Shift: Faster     Space / Ctrl: Up / down", 18)
	_add_group("Build it here, ready to use", ExampleBuilds.NAMES, "example")
	_add_group("Take a ready-made item", ExampleItems.NAMES, "design")
	_add_group("Time of day", TIMES, "time")
	var places: Dictionary[String, String] = PLACES.duplicate()
	for biome: Dictionary in _world.gen.biomes:
		places[biome["id"]] = biome["name"]
	_add_group("Go to", places, "go")
	var power: CheckBox = CheckBox.new()
	power.text = "Free power for every machine"
	power.focus_mode = Control.FOCUS_NONE
	power.add_theme_font_size_override("font_size", 20)
	power.button_pressed = _world.state.has_free_power
	power.toggled.connect(func(wanted: bool) -> void: _do("power", "on" if wanted else "off"))
	_controls.add_child(power)
	var row: HBoxContainer = HBoxContainer.new()
	_controls.add_child(row)
	_add_button(row, "+%s" % Money.text(CreativeHost.MONEY_CENTS), true, _do.bind("money", ""))
	_add_button(row, "Empty backpack", true, _do.bind("empty", ""))
	_add_button(row, "Turn off", _world.host != null, _do.bind("switch", "off"))


func _add_group(title: String, names: Dictionary[String, String], what: String) -> void:
	_add_label(_controls, title, 22)
	var flow: HFlowContainer = HFlowContainer.new()
	_controls.add_child(flow)
	for id: String in names:
		_add_button(flow, names[id], true, func() -> void:
			if _do(what, id) and what != "time":
				set_open(false)
		)


func _show_items() -> void:
	for group: Array in [["Materials", Items.materials().keys()], ["Machines", _machines(true)], ["Tools and other things", _machines(false)]]:
		_add_label(_items, group[0], 20)
		var grid: GridContainer = GridContainer.new()
		grid.columns = COLUMNS
		_items.add_child(grid)
		for id: String in group[1]:
			var button: Button = Button.new()
			button.focus_mode = Control.FOCUS_NONE
			button.icon = _world.hud.icons.icon_for(id)
			button.expand_icon = true
			button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			button.tooltip_text = Items.name_of(id)
			button.custom_minimum_size = Vector2(76, 76)
			button.pressed.connect(func() -> void:
				if _do("give", id):
					_world.hud.show_message("You now have %d %s" % [
						_me().inventory.count_of(id), Items.name_of(id).to_lower(),
					] if _world.host != null else "Took %s" % Items.name_of(id).to_lower())
			)
			grid.add_child(button)


func _machines(is_device: bool) -> Array:
	return Items.items().keys().filter(func(id: String) -> bool: return Device.is_device(id) == is_device and not Items.is_design(id))


# Returns true if it worked, as far as this computer can tell.
func _do(what: String, which: String) -> bool:
	var reason: String = _world.ask("creative", [what, which])
	_world.answer(reason)
	return reason.is_empty()
