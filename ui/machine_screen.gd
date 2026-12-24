class_name MachineScreen
extends GameScreen
## The window of a machine: what it's doing, what's inside, and what it can make.
## Every button only asks the Host.

const REFRESH_SECONDS: float = 0.1
## Materials move this many at a time. Shift moves all of them.
const BUNCH: int = 20
const MANY: int = 5
## Kinds that E uses right away, so that their window needs Shift.
const QUICK: Array[String] = ["door", "lamp", "crank", "lever", "button", "joint", "seat"]

var _id: int = 0
var _title: Label
var _status: Label
var _progress: ProgressBar
var _share: CheckBox
var _left: VBoxContainer
var _left_title: Label
var _inside: VBoxContainer
var _inside_title: Label
var _jobs: VBoxContainer
var _note: Label
var _settings: VBoxContainer
var _shown_settings: Array = []
## Seconds until settings from elsewhere are shown again, after one was changed.
var _settling: float = 0.0
var _since_refresh: float = 0.0
var _closed_at: int = -100
## What the lists show now, so that they're only made again when that changes.
var _shown_left: Array = []
var _shown_inside: Array = []
var _shown_jobs: Array = []


func setup(world: GameWorld) -> void:
	_world = world
	open_action = "interact"
	var row: HBoxContainer = _add_columns()
	var left: VBoxContainer = _add_panel(row, 620)
	_left_title = _add_label(left, "", 28)
	_left = _add_list(left)
	_note = _add_label(left, "", 18)
	var right: VBoxContainer = _add_panel(row, 560)
	_title = _add_label(right, "", 28)
	_status = _add_label(right, "", 20)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_progress = ProgressBar.new()
	_progress.show_percentage = false
	_progress.max_value = 1.0
	_progress.step = 0.001
	_progress.custom_minimum_size = Vector2(0, 14)
	right.add_child(_progress)
	_jobs = VBoxContainer.new()
	right.add_child(_jobs)
	_settings = VBoxContainer.new()
	_settings.add_theme_constant_override("separation", 8)
	right.add_child(_settings)
	_inside_title = _add_label(right, "", 22)
	_inside = _add_list(right)
	_share = CheckBox.new()
	_share.focus_mode = Control.FOCUS_NONE
	_share.add_theme_font_size_override("font_size", 18)
	_share.toggled.connect(
		func(is_shared: bool) -> void: _ask("share", [_id, is_shared])
	)
	right.add_child(_share)


## The window opens from looking at a machine, never from the key alone.
func can_open() -> bool:
	return false


## Does what E does to a machine. With Shift, its window opens instead.
func use(id: int, wants_window: bool = false) -> void:
	if Engine.get_physics_frames() - _closed_at < 3:
		return
	var device: Device = _world.state.builds.devices.get(id)
	if device == null:
		return
	if not wants_window:
		match device.kind():
			"door", "lamp", "lever", "button", "joint", "seat":
				_world.answer(_world.ask("switch", [id]))
				return
			"crank", "fire", "steering":
				return
	_id = id
	set_open(true)


func set_open(is_open: bool) -> void:
	if not is_open:
		_closed_at = Engine.get_physics_frames()
	_shown_left = []
	_shown_inside = []
	_shown_jobs = []
	_shown_settings = []
	_settling = 0.0
	super(is_open)


func _process(delta: float) -> void:
	_since_refresh += delta
	_settling -= delta
	if visible and _since_refresh >= REFRESH_SECONDS:
		_since_refresh = 0.0
		refresh()


func refresh() -> void:
	if not visible:
		return
	var device: Device = _world.state.builds.devices.get(_id)
	if device == null:
		set_open(false)
		return
	_title.text = Items.name_of(device.item)
	_status.text = _describe(device)
	_share.text = (
		"Everyone may use this" if device.kind() in ["door", "lever", "button"] else "My helpers may use this"
	)
	_share.visible = device.kind() not in ["keypad", "logic", "sensor"]
	_share.set_pressed_no_signal(device.is_shared)
	var chunk: Vector2i = _world.gen.chunk_at(_world.state.builds.part_now(_id).get("pos", Vector3.ZERO))
	_share.disabled = _world.state.land.level_of(_world.state.my_id, chunk) < Land.Level.BUILDER
	_show_jobs(device)
	_show_settings(device)
	_show_inside(device)
	_show_left(device)


func _describe(device: Device) -> String:
	var lines: PackedStringArray = []
	var status: String = _world.machines.status_of(_id)
	if not status.is_empty():
		lines.append(status)
	if device.speed > 1.005:
		lines.append("%d%% faster in this room" % roundi((device.speed - 1.0) * 100.0))
	if device.has_plug():
		var net: PackedFloat32Array = device.network
		lines.append("Its cables: %d W made, %d W used, %s, %d W wasted" % [
			roundi(net[0]), roundi(net[1]),
			("%d W into batteries" if net[2] >= 0.0 else "%d W from batteries") % absi(roundi(net[2])),
			roundi(net[3]),
		])
	return "\n".join(lines)


# Everything that can be set, what's led into it, and for a keypad the code.
func _show_settings(device: Device) -> void:
	var into: Dictionary[String, String] = {}
	for number: int in _world.state.builds.cables_at(_id):
		var cable: Dictionary = _world.state.builds.cables[number]
		if cable.has("port") and cable["b"] == _id and _world.state.builds.devices.has(cable["a"]):
			into[cable["port"]] = Items.name_of(_world.state.builds.devices[cable["a"]].item)
	var now: Array = [device.item, device.settings.duplicate(), into, _share.disabled]
	if now == _shown_settings or _settling > 0.0:
		return
	_shown_settings = now
	_clear(_settings)
	if device.kind() == "keypad":
		_add_code_row("Type the code", func(text: String) -> void:
			var reason: String = _world.ask("enter_code", [_id, text])
			_world.answer(reason)
			if reason.is_empty():
				set_open(false)
		).grab_focus()
		if not _share.disabled:
			_add_code_row("Set a new code", func(text: String) -> void:
				_ask("set_up", [_id, "code", text])
				_shown_settings = []
			)
	for about: Dictionary in device.info().get("settings", []):
		_add_setting(device, about)
	for port: String in device.inputs():
		_add_label(_settings, "%s: %s" % [
			device.inputs()[port].capitalize() if port.length() > 1 else port.to_upper(),
			into.get(port, "no signal wire"),
		], 18)


func _add_code_row(text: String, on_enter: Callable) -> LineEdit:
	var row: HBoxContainer = _add_setting_row(text)
	var entry: LineEdit = LineEdit.new()
	entry.max_length = 12
	entry.custom_minimum_size = Vector2(220, 44)
	entry.text_submitted.connect(on_enter)
	row.add_child(entry)
	_add_button(row, "OK", true, func() -> void: on_enter.call(entry.text))
	return entry


func _add_setting(device: Device, about: Dictionary) -> void:
	var row: HBoxContainer = _add_setting_row(about["name"])
	var key: String = about["key"]
	if about.has("choices"):
		var choice: OptionButton = OptionButton.new()
		choice.focus_mode = Control.FOCUS_NONE
		choice.custom_minimum_size = Vector2(260, 44)
		for id: String in about["choices"]:
			choice.add_item(about["choices"][id])
			if id == device.setting(key):
				choice.select(choice.item_count - 1)
		choice.disabled = _share.disabled
		choice.item_selected.connect(func(index: int) -> void: _set_up(key, about["choices"].keys()[index]))
		row.add_child(choice)
		return
	var number: SpinBox = SpinBox.new()
	number.min_value = about["lowest"]
	number.max_value = about["highest"]
	number.step = about["step"]
	number.value = device.setting(key)
	number.suffix = about["unit"]
	number.editable = not _share.disabled
	number.custom_minimum_size = Vector2(260, 44)
	number.value_changed.connect(func(value: float) -> void: _set_up(key, str(value)))
	row.add_child(number)


func _add_setting_row(text: String) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	_settings.add_child(row)
	_add_label(row, text, 20).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return row


func _set_up(key: String, text: String) -> void:
	# The control shows it already. Making it again now would take it out of the
	# player's hand.
	_settling = 1.0
	_world.answer(_world.ask("set_up", [_id, key, text]))


func _show_jobs(device: Device) -> void:
	var is_station: bool = device.kind() == "station"
	_progress.visible = is_station and not device.jobs.is_empty()
	if _progress.visible:
		var first: Dictionary = _world.rules.recipes[device.jobs[0]["recipe"]]
		_progress.value = device.progress / float(first["seconds"])
	var now: Array = [is_station, device.jobs.duplicate(true)]
	if now == _shown_jobs:
		return
	_shown_jobs = now
	_clear(_jobs)
	for i: int in device.jobs.size():
		var job: Dictionary = device.jobs[i]
		_button(
			_add_row(_jobs, job["recipe"], "%s, %d to go" % [Items.name_of(job["recipe"]), job["left"]]),
			"Stop", true, _ask.bind("cancel", [_id, i])
		)


func _show_inside(device: Device) -> void:
	_inside_title.visible = device.store != null
	if device.store == null:
		_clear(_inside)
		return
	var counts: Dictionary[String, int] = _counts(device.store)
	var now: Array = [counts]
	if now == _shown_inside:
		return
	_shown_inside = now
	_inside_title.text = "Inside   %d / %d units" % [device.store.units_used(), device.store.max_units]
	_clear(_inside)
	for id: String in counts:
		_button(
			_add_row(_inside, id, "%s  %d" % [Items.name_of(id), counts[id]]), "Take", true,
			_move.bind("take", id)
		)
	if counts.is_empty():
		_add_label(_inside, "Nothing", 20)


# Recipes for a station. For anything else, what the player could put in.
func _show_left(device: Device) -> void:
	var is_station: bool = device.kind() == "station"
	var mine: Dictionary[String, int] = _counts(_me().inventory)
	_left.get_parent().get_parent().get_parent().visible = is_station or device.store != null
	var now: Array = [device.item, mine]
	if now == _shown_left:
		return
	_shown_left = now
	_clear(_left)
	_left_title.text = "Make" if is_station else "Your backpack"
	_note.text = (
		"Shift makes %d. The materials come from your backpack." % MANY if is_station
		else "Moves %d at a time. Hold Shift to move all." % BUNCH
	)
	if is_station:
		for recipe: Dictionary in _world.rules.recipes_for(device.item):
			_button(
				_add_row(_left, recipe["id"], recipe_text(recipe, _me().inventory)), "Make",
				_me().inventory.can_afford(recipe["needs"]), _make.bind(recipe["id"])
			)
		return
	for id: String in mine:
		if MachineHost.accepts(device, id):
			_button(
				_add_row(_left, id, "%s  %d" % [Items.name_of(id), mine[id]]), "Put in", true,
				_move.bind("put", id)
			)
	if _left.get_child_count() == 0:
		var takes: Array = device.info().get("takes", [])
		_add_label(
			_left, "Your backpack is empty." if device.kind() == "chest" else (
				"Nothing goes in here by hand." if takes.is_empty()
				else "You have no %s." % Items.name_of(takes[0]).to_lower()
			), 20
		)


## The name of what a recipe makes, with what it needs and what's there of it.
static func recipe_text(recipe: Dictionary, bag: Inventory) -> String:
	var needs: PackedStringArray = []
	for id: String in recipe["needs"]:
		var needed: int = recipe["needs"][id]
		var line: String = "%d %s" % [needed, Items.name_of(id).to_lower()]
		if bag.count_of(id) < needed:
			line += " (you have %d)" % bag.count_of(id)
		needs.append(line)
	var title: String = Items.name_of(recipe["id"])
	if recipe["makes"] > 1:
		title += " × %d" % recipe["makes"]
	return "%s\n%s" % [title, ", ".join(needs)]


# Buttons work as soon as they're pressed, because the lists can change while a
# machine works.
func _button(row: Control, text: String, is_allowed: bool, on_press: Callable) -> void:
	_add_button(row, text, is_allowed, on_press).action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS


func _counts(bag: Inventory) -> Dictionary[String, int]:
	var result: Dictionary[String, int] = {}
	for id: String in Items.materials():
		if bag.count_of(id) > 0:
			result[id] = bag.count_of(id)
	for slot: Dictionary in bag.slots:
		if not slot.is_empty():
			result[slot["id"]] = bag.count_of(slot["id"])
	return result


func _make(recipe: String) -> void:
	var count: int = 1
	if Input.is_key_pressed(KEY_SHIFT):
		# As many as there are materials for, up to five.
		var needs: Dictionary = _world.rules.recipes[recipe]["needs"]
		count = MANY
		for id: String in needs:
			count = mini(count, _me().inventory.count_of(id) / int(needs[id]))
	_ask("make", [_id, recipe, count])


func _move(action: String, id: String) -> void:
	var device: Device = _world.state.builds.devices.get(_id)
	if device == null:
		return
	var from: Inventory = _me().inventory if action == "put" else device.store
	var to: Inventory = device.store if action == "put" else _me().inventory
	var count: int = from.count_of(id)
	if not Input.is_key_pressed(KEY_SHIFT):
		count = mini(count, BUNCH if Items.is_material(id) else 1)
	# As much as fits, if anything does.
	_ask(action, [_id, id, clampi(to.room_for(id), 1, count)])


func _ask(action: String, args: Array) -> void:
	_world.answer(_world.ask(action, args))
	refresh()
