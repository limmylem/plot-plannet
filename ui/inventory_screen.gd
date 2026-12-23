class_name InventoryScreen
extends ColorRect
## The backpack and hand crafting. Every button only asks the Host.

const COLUMNS: int = 6
## Materials are dropped this many at a time. Shift drops all of them.
const DROP_COUNT: int = 20

var _world: GameWorld
var _slots: Array[ItemSlot] = []
var _held: int = -1
var _units: Label
var _materials: VBoxContainer
var _recipes: VBoxContainer


func setup(world: GameWorld) -> void:
	_world = world
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	center.add_child(row)

	var left: VBoxContainer = _add_panel(row, 420)
	_units = _add_label(left, "", 28)
	_materials = _add_list(left)
	_add_label(left, "Drop leaves %d on the ground. Hold Shift to drop all." % DROP_COUNT, 18)

	var middle: VBoxContainer = _add_panel(row, 500)
	_add_label(middle, "Items", 28)
	var grid: GridContainer = GridContainer.new()
	grid.columns = COLUMNS
	middle.add_child(grid)
	for i: int in _inventory().slots.size():
		var slot: ItemSlot = ItemSlot.new()
		slot.set_key(str(i + 1) if i < int(world.state.gathering["quick_slots"]) else "")
		slot.gui_input.connect(_on_slot_input.bind(i))
		grid.add_child(slot)
		_slots.append(slot)
	_add_label(middle, "Click two slots to swap them. Right-click to drop.", 18)

	var right: VBoxContainer = _add_panel(row, 440)
	_add_label(right, "Make by hand", 28)
	_recipes = _add_list(right)
	_inventory().changed.connect(refresh)


func _input(event: InputEvent) -> void:
	if _world == null or not _world.is_loaded:
		return
	var is_closing: bool = visible and event.is_action_pressed("ui_cancel")
	if is_closing or event.is_action_pressed("inventory"):
		get_viewport().set_input_as_handled()
		set_open(not visible)


func set_open(is_open: bool) -> void:
	visible = is_open
	_held = -1
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if is_open else Input.MOUSE_MODE_CAPTURED
	refresh()


func refresh() -> void:
	if not visible:
		return
	var inventory: Inventory = _inventory()
	_units.text = "Materials  %d / %d" % [inventory.units_used(), inventory.max_units]
	for i: int in _slots.size():
		_slots[i].show_item(inventory.slots[i], _world.hud.icons, i == _held)

	_clear(_materials)
	for id: String in Items.materials():
		if inventory.count_of(id) > 0:
			_add_row(
				_materials, id, "%s  %d" % [Items.name_of(id), inventory.count_of(id)], "Drop", true,
				_drop_material.bind(id)
			)
	_clear(_recipes)
	for recipe: Dictionary in _world.host.recipes():
		var needs: PackedStringArray = []
		for id: String in recipe["needs"]:
			needs.append("%d %s" % [recipe["needs"][id], Items.name_of(id).to_lower()])
		var title: String = Items.name_of(recipe["id"])
		if recipe["makes"] > 1:
			title += " × %d" % recipe["makes"]
		_add_row(
			_recipes, recipe["id"], "%s\n%s" % [title, ", ".join(needs)], "Make",
			inventory.can_afford(recipe["needs"]), _craft.bind(recipe["id"])
		)


func _on_slot_input(event: InputEvent, index: int) -> void:
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click == null or not click.pressed:
		return
	if click.button_index == MOUSE_BUTTON_RIGHT:
		_report(_world.host.request_drop_slot(GameWorld.LOCAL_PLAYER, index))
	elif click.button_index == MOUSE_BUTTON_LEFT:
		if _held < 0:
			_held = index if not _inventory().slots[index].is_empty() else -1
			refresh()
		else:
			var from: int = _held
			_held = -1
			_report(_world.host.request_swap_slots(GameWorld.LOCAL_PLAYER, from, index))


func _drop_material(id: String) -> void:
	var count: int = _inventory().count_of(id)
	if not Input.is_key_pressed(KEY_SHIFT):
		count = mini(count, DROP_COUNT)
	_report(_world.host.request_drop_material(GameWorld.LOCAL_PLAYER, id, count))


func _craft(id: String) -> void:
	_report(_world.host.request_craft(GameWorld.LOCAL_PLAYER, id))


func _report(reason: String) -> void:
	if not reason.is_empty() and reason != Host.NOT_POSSIBLE:
		_world.hud.show_message(reason)


func _inventory() -> Inventory:
	return _world.state.player(GameWorld.LOCAL_PLAYER).inventory


func _add_panel(parent: Control, width: float) -> VBoxContainer:
	var panel: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color("#1D3557")
	style.set_corner_radius_all(12)
	style.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", style)
	panel.custom_minimum_size = Vector2(width, 520)
	parent.add_child(panel)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)
	return column


func _add_list(parent: Control) -> VBoxContainer:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)
	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	return list


func _add_label(parent: Control, text: String, font_size: int) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label


func _add_row(
	list: Control, id: String, text: String, action: String, is_allowed: bool, on_press: Callable
) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	list.add_child(row)
	var picture: TextureRect = TextureRect.new()
	picture.texture = _world.hud.icons.icon_for(id)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.custom_minimum_size = Vector2(48, 48)
	row.add_child(picture)
	var label: Label = _add_label(row, text, 20)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var button: Button = Button.new()
	button.text = action
	button.focus_mode = Control.FOCUS_NONE
	button.disabled = not is_allowed
	button.custom_minimum_size = Vector2(84, 44)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(on_press)
	row.add_child(button)


func _clear(list: Control) -> void:
	for child: Node in list.get_children():
		list.remove_child(child)
		child.queue_free()
