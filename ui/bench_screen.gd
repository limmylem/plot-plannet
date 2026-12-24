class_name BenchScreen
extends GameScreen
## The window of a design bench: what the parts on it would become, designs to make
## again, and tools to charge or mend.

const REFRESH_SECONDS: float = 0.25

var _bench: int = 0
var _closed_at: int = -100
var _since_refresh: float = 0.0
var _hint: Label
var _stats: Label
var _name: LineEdit
var _about: LineEdit
var _lock: CheckBox
var _make: Button
var _designs: VBoxContainer
var _tools: VBoxContainer
var _status: Label
## What's on the bench and what the lists show, so that they're only made again
## when that changes.
var _shown_parts: Array = [-1]
var _shown_designs: Array = [-1]
var _shown_tools: Array = [-1]


func setup(world: GameWorld) -> void:
	_world = world
	open_action = "interact"
	var rules: Dictionary = ItemDesign.rules()
	var row: HBoxContainer = _add_columns()
	var left: VBoxContainer = _add_panel(row, 520)
	_add_label(left, "On the bench", 28)
	_hint = _add_text(left, 20)
	_stats = _add_text(left, 20)
	_stats.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_name = _add_entry(left, "Its name", rules["name_length"])
	_about = _add_entry(left, "What it's for (if you like)", rules["about_length"])
	_lock = CheckBox.new()
	_lock.text = "Others may not sell my design on"
	_lock.focus_mode = Control.FOCUS_NONE
	_lock.add_theme_font_size_override("font_size", 18)
	left.add_child(_lock)
	_make = _add_button(left, "Make this item", false, _on_make)

	var middle: VBoxContainer = _add_panel(row, 520)
	_add_label(middle, "Make one of my designs", 28)
	_designs = _add_list(middle)

	var right: VBoxContainer = _add_panel(row, 480)
	_add_label(right, "Charge and mend", 28)
	_status = _add_text(right, 18)
	_tools = _add_list(right)


## The window opens from looking at a bench, never from the key alone.
func can_open() -> bool:
	return false


func use(bench: int) -> void:
	if Engine.get_physics_frames() - _closed_at < 3:
		return
	_bench = bench
	set_open(true)


func set_open(is_open: bool) -> void:
	if not is_open:
		_closed_at = Engine.get_physics_frames()
	_shown_parts = [-1]
	_shown_designs = [-1]
	_shown_tools = [-1]
	super(is_open)


func _process(delta: float) -> void:
	_since_refresh += delta
	if visible and _since_refresh >= REFRESH_SECONDS:
		_since_refresh = 0.0
		refresh()


func refresh() -> void:
	if not visible:
		return
	var device: Device = _world.state.builds.devices.get(_bench)
	if device == null or not _world.state.builds.parts.has(_bench):
		set_open(false)
		return
	_show_parts()
	_show_designs()
	_show_tools(device)


func _show_parts() -> void:
	var ids: Array[int] = Library.on_bench(_world.state.builds, _bench)
	var now: Array = []
	for id: int in ids:
		now.append(_world.state.builds.parts[id])
	if now == _shown_parts:
		return
	_shown_parts = now
	if ids.is_empty():
		_hint.text = (
			"Nothing yet. Close this, press B and build on top of the bench. Grips, blades, straps and "
			+ "more are in the building menu (P), under \"Parts of items\"."
		)
		_stats.text = ""
		_make.disabled = true
		return
	var place: Transform3D = Parts.place_of(_world.state.builds.parts[_bench])
	var parts: Array[Dictionary] = Library.parts_from(_world.state.builds, ids, place)
	var reason: String = ItemDesign.why_not(parts)
	_make.disabled = not reason.is_empty()
	_hint.text = reason if not reason.is_empty() else ItemDesign.hint_for(parts)
	_stats.text = "" if not reason.is_empty() else "\n".join(
		ItemDesign.describe(ItemDesign.info_of("", "", parts))
	)


func _show_designs() -> void:
	var library: Library = _world.state.library
	var mine: Array[String] = []
	for id: String in library.owned.get(_world.state.my_id, {}):
		if library.prints.has(id) and library.prints[id]["kind"] == Library.ITEM:
			mine.append(id)
	var bag: Inventory = _me().inventory
	var now: Array = [mine, bag.to_data(), _world.state.is_creative]
	if now == _shown_designs:
		return
	_shown_designs = now
	_clear(_designs)
	for id: String in mine:
		var needs: Dictionary[String, int] = Library.needs_of(library.prints[id])
		_add_button(
			_add_row(_designs, id, "%s\n%s" % [Items.name_of(id), needs_text(needs, bag)]), "Make",
			_world.state.is_creative or bag.can_afford(needs), _ask.bind("copy_item", [_bench, id])
		)
	if mine.is_empty():
		var text: Label = _add_text(_designs, 20)
		text.text = "Every item you make here is saved, so that you can make more of it."


func _show_tools(device: Device) -> void:
	_status.text = _world.machines.status_of(_bench)
	var bag: Inventory = _me().inventory
	var now: Array = [device.store.to_data(), bag.to_data()]
	if now == _shown_tools:
		return
	_shown_tools = now
	_clear(_tools)
	for slot: Dictionary in device.store.slots:
		if not slot.is_empty():
			_add_button(
				_add_row(_tools, slot["id"], "%s\nOn the charger, %d%% full" % [
					Items.name_of(slot["id"]), floori(100.0 * Items.energy_in(slot) / Items.joules_of(slot["id"])),
				]), "Take", true, _ask.bind("take", [_bench, slot["id"], 1])
			)
	for i: int in bag.slots.size():
		var slot: Dictionary = bag.slots[i]
		if slot.is_empty():
			continue
		var needs: Dictionary[String, int] = LibraryHost.mending(slot)
		var joules: float = Items.joules_of(slot["id"])
		if needs.is_empty() and joules <= 0.0:
			continue
		var line: String = Items.name_of(slot["id"])
		if joules > 0.0:
			line += "\n%d%% energy" % floori(100.0 * Items.energy_in(slot) / joules)
		if not needs.is_empty():
			line += "\n%d uses left. Mending: %s" % [floori(Items.uses_left(slot)), needs_text(needs, bag)]
		var row: HBoxContainer = _add_row(_tools, slot["id"], line)
		if joules > 0.0:
			_add_button(row, "Charge", true, _ask.bind("put", [_bench, slot["id"], 1]))
		if not needs.is_empty():
			_add_button(
				row, "Mend", _world.state.is_creative or bag.can_afford(needs), _ask.bind("mend", [_bench, i])
			)
	if _tools.get_child_count() == 0:
		_add_text(_tools, 20).text = "You have no tools that need charging or mending."


## Materials in plain words, with what's there of each if that's too little.
static func needs_text(needs: Dictionary, bag: Inventory) -> String:
	var words: PackedStringArray = []
	for id: String in needs:
		var line: String = "%d %s" % [needs[id], Items.name_of(id).to_lower()]
		if bag.count_of(id) < int(needs[id]):
			line += " (you have %d)" % bag.count_of(id)
		words.append(line)
	return ", ".join(words)


func _on_make() -> void:
	var reason: String = _world.ask("make_item", [_bench, _name.text, _about.text, _lock.button_pressed])
	_world.answer(reason)
	if reason.is_empty():
		_name.text = ""
		_about.text = ""
		if _world.host != null:
			_world.hud.show_message("It's in your backpack, and saved as a design")


func _ask(action: String, args: Array) -> void:
	_world.answer(_world.ask(action, args))
	refresh()
