class_name PrintScreen
extends GameScreen
## Blueprints: save what's selected, look at your own, place, sell and share them,
## and buy those of others. Opens with K.

const VIEW: int = 256

var _save_text: Label
var _name: LineEdit
var _about: LineEdit
var _lock: CheckBox
var _save: Button
var _mine: VBoxContainer
var _details: VBoxContainer
var _offers: VBoxContainer
var _files: FileDialog = FileDialog.new()
var _chosen: String = ""
var _views: Dictionary[String, SubViewport] = {}


func setup(world: GameWorld) -> void:
	open_action = "blueprints"
	_world = world
	var rules: Dictionary = ItemDesign.rules()
	var row: HBoxContainer = _add_columns()
	var left: VBoxContainer = _add_panel(row, 500)
	_add_label(left, "Save a blueprint", 28)
	_save_text = _add_text(left, 18)
	_name = _add_entry(left, "Its name", rules["name_length"])
	_about = _add_entry(left, "What it is (if you like)", rules["about_length"])
	_lock = CheckBox.new()
	_lock.text = "Others may not sell my design on"
	_lock.focus_mode = Control.FOCUS_NONE
	_lock.add_theme_font_size_override("font_size", 18)
	left.add_child(_lock)
	_save = _add_button(left, "Save", false, _on_save)
	_add_label(left, "My blueprints", 28)
	_mine = _add_list(left)
	_add_button(left, "Open a blueprint file…", true, _choose_file.bind(true))

	left.custom_minimum_size.y = 760
	_details = _add_panel(row, 500)
	var right: VBoxContainer = _add_panel(row, 500)
	_add_label(right, "For sale", 28)
	_offers = _add_list(right)

	_files.access = FileDialog.ACCESS_FILESYSTEM
	_files.use_native_dialog = true
	_files.add_filter("*.%s" % PrintFile.ENDING, "Plot Planet blueprints")
	_files.file_selected.connect(_on_file)
	add_child(_files)
	world.state.library.changed.connect(func(kind: String, _key: Variant, _value: Variant) -> void:
		if kind in ["print", "owned", "offer"]:
			refresh())
	_me().inventory.changed.connect(_show_details)


func set_open(is_open: bool) -> void:
	if is_open:
		_chosen = ""
	super(is_open)


func refresh() -> void:
	if not visible:
		return
	var library: Library = _world.state.library
	var count: int = _world.build_tools.selected.size()
	_save.disabled = count == 0
	_save_text.text = (
		"%d parts are selected." % count if count > 0
		else "In building mode (B), press X or choose Select, and click everything that belongs to it. Then press K."
	)
	_clear(_mine)
	var owned: Array = library.owned.get(_world.state.my_id, {}).keys()
	owned.reverse()
	if _chosen not in owned:
		_chosen = ""
	for id: String in owned:
		if library.prints.has(id):
			var row: HBoxContainer = _add_print_row(_mine, id, "%s\nby %s" % [
				library.prints[id]["name"], _author_of(library.prints[id]),
			])
			_add_button(row, "Look", id != _chosen, _choose.bind(id))
	if _mine.get_child_count() == 0:
		_add_text(_mine, 20).text = "None yet."
	_show_details()
	_clear(_offers)
	for number: int in library.offers:
		var offer: Dictionary = library.offers[number]
		if not library.prints.has(offer["print"]):
			continue
		var row: HBoxContainer = _add_print_row(_offers, offer["print"], "%s\nby %s, sold by %s" % [
			library.prints[offer["print"]]["name"], _author_of(library.prints[offer["print"]]),
			_world.state.names.get(offer["seller"], "someone"),
		])
		var is_mine: bool = offer["seller"] == _world.state.my_id
		_add_button(
			row, Money.text(offer["price"]),
			not is_mine and not library.has(_world.state.my_id, offer["print"]) and _me().money >= int(offer["price"]),
			_ask.bind("buy_print", [number, offer["price"]])
		)
	if _offers.get_child_count() == 0:
		_add_text(_offers, 20).text = "Nobody sells a blueprint now."


func _show_details() -> void:
	if not visible:
		return
	_clear(_details)
	if _chosen.is_empty():
		_add_label(_details, "Blueprint", 28)
		_add_text(_details, 20).text = "Choose one to place it, sell it or send it to a friend."
		return
	var library: Library = _world.state.library
	var blueprint: Dictionary = library.prints[_chosen]
	_add_text(_details, 28).text = blueprint["name"]
	_add_picture(_details, _chosen, 240)
	var about: Label = _add_text(_details, 18)
	about.text = "By %s, %d parts%s" % [
		_author_of(blueprint), blueprint["parts"].size(),
		". Others may not sell it on" if blueprint["locked"] else "",
	]
	if blueprint["about"] != "":
		about.text += "\n" + blueprint["about"]
	_add_text(_details, 18).text = "Takes " + BenchScreen.needs_text(Library.needs_of(blueprint), _me().inventory)
	var row: HFlowContainer = HFlowContainer.new()
	_details.add_child(row)
	if blueprint["kind"] == Library.BUILD:
		_add_button(row, "Place it", true, _on_place)
	else:
		_add_text(_details, 18).text = "Make it at a design bench."
	_add_button(row, "Save as a file…", library.may_share(_world.state.my_id, _chosen), _choose_file.bind(false))
	_add_button(row, "Delete", true, _ask.bind("forget_print", [_chosen]))
	var number: int = library.offer_of(_world.state.my_id, _chosen)
	var selling: HBoxContainer = HBoxContainer.new()
	_details.add_child(selling)
	if number > 0:
		_add_label(selling, "For sale for %s   " % Money.text(library.offers[number]["price"]), 20)
		_add_button(selling, "Stop selling", true, _ask.bind("offer_print", [_chosen, -1]))
	elif library.may_share(_world.state.my_id, _chosen):
		var price: LineEdit = _add_entry(selling, "Price for a copy", 12)
		price.custom_minimum_size.x = 220
		_add_button(selling, "Sell copies", true, func() -> void:
			if Money.parse(price.text) < 0:
				_world.hud.show_message("Type a price first, like 25")
			else:
				_ask("offer_print", [_chosen, Money.parse(price.text)]))
	else:
		_add_text(selling, 18).text = LibraryHost.LOCKED


func _add_print_row(list: Control, id: String, text: String) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	list.add_child(row)
	_add_picture(row, id, 72)
	var label: Label = _add_text(row, 18)
	label.text = text
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return row


func _add_picture(parent: Control, id: String, side: float) -> void:
	if not _views.has(id):
		var parts: Array = _world.state.library.prints[id]["parts"]
		_views[id] = ItemIcons.make_view(
			DesignLook.mesh_of(parts, Transform3D.IDENTITY), Vector3(0.45, 0.6, 0.0), VIEW
		)
		add_child(_views[id])
	var picture: TextureRect = TextureRect.new()
	picture.texture = _views[id].get_texture()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.custom_minimum_size = Vector2(side, side)
	parent.add_child(picture)


func _author_of(blueprint: Dictionary) -> String:
	return "someone" if blueprint["author_name"] == "" else blueprint["author_name"]


func _choose(id: String) -> void:
	_chosen = id
	refresh()


func _on_save() -> void:
	var ids: Array = Array(_world.build_tools.selected)
	var reason: String = _world.ask("save_print", [ids, _name.text, _about.text, _lock.button_pressed])
	_world.answer(reason)
	if reason.is_empty():
		_name.text = ""
		_about.text = ""


func _on_place() -> void:
	var id: String = _chosen
	set_open(false)
	_world.build_tools.start_print(id)


func _choose_file(is_opening: bool) -> void:
	_files.file_mode = FileDialog.FILE_MODE_OPEN_FILE if is_opening else FileDialog.FILE_MODE_SAVE_FILE
	_files.title = "Open a blueprint" if is_opening else "Save a blueprint"
	if not is_opening:
		var name: String = _world.state.library.prints[_chosen]["name"].validate_filename()
		_files.current_file = "%s.%s" % [name, PrintFile.ENDING]
	_files.popup_centered(Vector2i(900, 600))


func _on_file(path: String) -> void:
	if _files.file_mode == FileDialog.FILE_MODE_SAVE_FILE:
		_world.hud.show_message(write_file(path, _chosen))
	else:
		var read: Dictionary = read_file(path)
		_world.answer(
			read["problem"] if read.has("problem") else _world.ask("import_print", [read["bytes"]])
		)


## Writes one of my blueprints to a file. Returns what to tell the player.
func write_file(path: String, id: String) -> String:
	if not _world.state.library.may_share(_world.state.my_id, id):
		return LibraryHost.LOCKED
	if path.get_extension().to_lower() != PrintFile.ENDING:
		path += "." + PrintFile.ENDING
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return "That file couldn't be written"
	file.store_buffer(PrintFile.write(_world.state.library.prints[id], _world.state.library.prints))
	file.close()
	return "Saved as %s" % path.get_file()


## The bytes of a blueprint file, or {"problem"}.
static func read_file(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"problem": "That file couldn't be opened"}
	# Looked at before it's read, because it could be enormous.
	if file.get_length() > int(ItemDesign.rules()["most_bytes"]):
		return {"problem": PrintFile.TOO_LARGE}
	return {"bytes": file.get_buffer(file.get_length())}


func _ask(action: String, args: Array) -> void:
	_world.answer(_world.ask(action, args))
