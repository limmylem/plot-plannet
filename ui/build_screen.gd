class_name BuildScreen
extends GameScreen
## Choosing what to build with: tool, shape, material, colour and finish. Opens
## with P in build mode.

var _tools: BuildTools
var _choices: VBoxContainer
var _look: VBoxContainer
var _page_box: VBoxContainer
var _page: DrawPage = DrawPage.new()
var _page_note: Label
var _page_button: Button


func setup(world: GameWorld) -> void:
	open_action = "build_menu"
	_world = world
	_tools = world.build_tools
	var row: HBoxContainer = _add_columns()
	_choices = _add_panel(row, 470)
	_look = _add_panel(row, 470)
	_page_box = _add_panel(row, 370)
	_add_label(_page_box, "Draw your own", 26)
	_page_box.add_child(_page)
	_page_note = _add_label(_page_box, "", 18)
	_page_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var buttons: HBoxContainer = HBoxContainer.new()
	_page_box.add_child(buttons)
	_page_button = _add_button(buttons, "Use this shape", true, _use_page)
	_add_button(buttons, "Clear", true, _page.clear)
	_page.drawn.connect(_show_page_note)
	_me().inventory.changed.connect(refresh)


func can_open() -> bool:
	return _tools.is_on


func refresh() -> void:
	if not visible:
		return
	var draft: Dictionary = _tools.draft
	_clear(_choices)
	_add_label(_choices, "Tool", 24)
	var tools: Control = _add_grid(_choices, 4)
	for tool: int in [
		BuildTools.Tool.PLACE, BuildTools.Tool.PAINT, BuildTools.Tool.CUT, BuildTools.Tool.SELECT,
		BuildTools.Tool.CABLE, BuildTools.Tool.WIRE, BuildTools.Tool.PICTURE,
	]:
		_add_choice(
			tools, BuildTools.TOOL_NAMES[tool], _tools.tool == tool,
			func() -> void: _tools.set_tool(tool as BuildTools.Tool)
		)
	_add_label(_choices, "Shape", 24)
	var shapes: Control = _add_grid(_choices, 3)
	for id: String in Parts.shapes():
		if not Parts.shapes()[id].has("part"):
			_add_choice(shapes, Parts.shapes()[id]["name"], draft["shape"] == id, _choose_shape.bind(id))
	_add_label(_choices, "Parts of items, for the design bench", 24)
	var working: Control = _add_grid(_choices, 3)
	for id: String in Parts.shapes():
		if Parts.shapes()[id].has("part"):
			_add_choice(working, Parts.shapes()[id]["name"], draft["shape"] == id, _choose_shape.bind(id))
	var owned: Array[String] = []
	var is_free: bool = _world.state.is_creative
	if is_free:
		owned.assign(Items.items().keys().filter(
			func(id: String) -> bool: return Device.is_device(id) and not Items.is_design(id)
		))
	for slot: Dictionary in _me().inventory.slots:
		if not slot.is_empty() and Device.is_device(slot["id"]) and slot["id"] not in owned:
			owned.append(slot["id"])
	if not owned.is_empty():
		_add_label(_choices, "Machines" if is_free else "Machines you have", 24)
		var machines: Control = _add_grid(_choices, 3 if is_free else 2)
		for id: String in owned:
			_add_choice(
				machines, Items.name_of(id) if is_free else "%s  %d" % [
					Items.name_of(id), _me().inventory.count_of(id),
				],
				draft["shape"] == Parts.DEVICE and draft["mat"] == id, _tools.choose_machine.bind(id)
			)
	_add_label(_choices, "Turn step", 24)
	var turns: Control = _add_grid(_choices, 3)
	for step: float in Parts.rules()["turns_deg"]:
		_add_choice(
			turns, "%d°" % step if step > 0.0 else "Free", _tools.turn_step == step,
			_tools.set_turn_step.bind(step)
		)

	_clear(_look)
	_add_label(_look, "Material", 24)
	var materials: Control = _add_grid(_look, 3)
	for id: String in Items.materials():
		if Items.materials()[id].get("is_liquid", false):
			continue
		var count: int = _me().inventory.count_of(id)
		if count > 0 or is_free or id == draft["mat"] or id in ["wood", "stone"]:
			_add_choice(
				materials, "%s  %d" % [Items.name_of(id), count], draft["mat"] == id,
				_tools.choose_material.bind(id)
			)
	_add_label(_look, "Finish", 24)
	var finishes: Control = _add_grid(_look, 5)
	for id: String in Parts.rules()["finishes"]:
		_add_choice(
			finishes, Parts.rules()["finishes"][id], draft["finish"] == id,
			_tools.choose_look.bind(draft["color"], id)
		)
	_add_label(_look, "Colour", 24)
	var colors: GridContainer = _add_grid(_look, 16)
	colors.add_theme_constant_override("h_separation", 2)
	colors.add_theme_constant_override("v_separation", 2)
	for html: String in Parts.rules()["palette"]:
		var color: int = Color.html(html).to_rgba32() >> 8
		var swatch: Button = Button.new()
		swatch.focus_mode = Control.FOCUS_NONE
		swatch.custom_minimum_size = Vector2(25, 25)
		for state: String in ["normal", "hover", "pressed"]:
			var style: StyleBoxFlat = StyleBoxFlat.new()
			style.bg_color = Color.html(html)
			style.set_border_width_all(3 if color == draft["color"] or state == "hover" else 0)
			style.border_color = Color.WHITE
			swatch.add_theme_stylebox_override(state, style)
		swatch.pressed.connect(_pick.bind(_tools.choose_look.bind(color, draft["finish"])))
		colors.add_child(swatch)
	_add_label(_look, "Any other colour", 18)
	var own: ColorPickerButton = ColorPickerButton.new()
	own.color = Color.hex((int(draft["color"]) << 8) | 0xFF)
	own.edit_alpha = false
	own.custom_minimum_size = Vector2(0, 40)
	own.color_changed.connect(
		func(color: Color) -> void: _tools.choose_look(color.to_rgba32() >> 8, draft["finish"])
	)
	own.popup_closed.connect(refresh)
	_look.add_child(own)
	_page_box.get_parent().visible = Parts.is_drawn(draft["shape"])


func _choose_shape(id: String) -> void:
	_tools.choose_shape(id)
	if Parts.is_drawn(id):
		_page.start(id, _tools.outline_of(id))
		_show_page_note()


func _use_page() -> void:
	_tools.use_outline(_page.shape, _page.points)
	set_open(false)


func _show_page_note() -> void:
	var problem: String = ShapeSolids.problem_with(_page.shape, _page.points)
	_page_button.disabled = not problem.is_empty()
	_page_note.text = "%s\nClick to add a point, right-click to take one back. %s" % [
		problem if not problem.is_empty() else "Looks good.",
		"The outline is spun around the red line." if _page.shape == "spin"
			else "The outline is pulled into a solid.",
	]


func _add_grid(parent: Control, columns: int) -> GridContainer:
	var grid: GridContainer = GridContainer.new()
	grid.columns = columns
	parent.add_child(grid)
	return grid


func _add_choice(parent: Control, text: String, is_chosen: bool, on_press: Callable) -> void:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.toggle_mode = true
	button.button_pressed = is_chosen
	button.custom_minimum_size.y = 36
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if is_chosen:
		var style: StyleBoxFlat = StyleBoxFlat.new()
		style.bg_color = Color("#D9773D")
		style.set_corner_radius_all(4)
		style.set_content_margin_all(6)
		for state: String in ["normal", "pressed", "hover", "hover_pressed"]:
			button.add_theme_stylebox_override(state, style)
	button.pressed.connect(_pick.bind(on_press))
	parent.add_child(button)


func _pick(on_press: Callable) -> void:
	on_press.call()
	refresh.call_deferred()
