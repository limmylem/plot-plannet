class_name InventoryScreen
extends GameScreen
## The backpack and hand crafting. Every button only asks the Host.

const COLUMNS: int = 6
## Materials are dropped this many at a time. Shift drops all of them.
const DROP_COUNT: int = 20

var _slots: Array[ItemSlot] = []
var _held: int = -1
var _units: Label
var _materials: VBoxContainer
var _recipes: VBoxContainer


func setup(world: GameWorld) -> void:
	_world = world
	open_action = "inventory"
	var row: HBoxContainer = _add_columns()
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


func set_open(is_open: bool) -> void:
	_held = -1
	super(is_open)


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
			_add_button(
				_add_row(_materials, id, "%s  %d" % [Items.name_of(id), inventory.count_of(id)]),
				"Drop", true, _drop_material.bind(id)
			)
	_clear(_recipes)
	for recipe: Dictionary in _world.rules.recipes.values():
		var needs: PackedStringArray = []
		for id: String in recipe["needs"]:
			needs.append("%d %s" % [recipe["needs"][id], Items.name_of(id).to_lower()])
		var title: String = Items.name_of(recipe["id"])
		if recipe["makes"] > 1:
			title += " × %d" % recipe["makes"]
		_add_button(
			_add_row(_recipes, recipe["id"], "%s\n%s" % [title, ", ".join(needs)]), "Make",
			inventory.can_afford(recipe["needs"]), _craft.bind(recipe["id"])
		)


func _on_slot_input(event: InputEvent, index: int) -> void:
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click == null or not click.pressed:
		return
	if click.button_index == MOUSE_BUTTON_RIGHT:
		_world.answer(_world.ask("drop_slot", [index]))
	elif click.button_index == MOUSE_BUTTON_LEFT:
		if _held < 0:
			_held = index if not _inventory().slots[index].is_empty() else -1
			refresh()
		else:
			var from: int = _held
			_held = -1
			_world.answer(_world.ask("swap_slots", [from, index]))


func _drop_material(id: String) -> void:
	var count: int = _inventory().count_of(id)
	if not Input.is_key_pressed(KEY_SHIFT):
		count = mini(count, DROP_COUNT)
	_world.answer(_world.ask("drop_material", [id, count]))


func _craft(id: String) -> void:
	_world.answer(_world.ask("craft", [id]))


func _inventory() -> Inventory:
	return _me().inventory
