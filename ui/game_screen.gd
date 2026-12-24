class_name GameScreen
extends ColorRect
## A window over the game, like the backpack. Opening one frees the mouse. The
## same key or Esc closes it.

## The action that opens this screen, or "" if something else opens it.
var open_action: String = ""

var _world: GameWorld


func _input(event: InputEvent) -> void:
	if _world == null or not _world.is_loaded or _world.chat.is_open:
		return
	if not visible and not can_open():
		return
	if visible:
		var is_typing: bool = get_viewport().gui_get_focus_owner() is LineEdit
		var is_same_key: bool = not open_action.is_empty() and event.is_action_pressed(open_action)
		if event.is_action_pressed("ui_cancel") or (is_same_key and not is_typing):
			get_viewport().set_input_as_handled()
			set_open(false)
	elif (
		not open_action.is_empty() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		and event.is_action_pressed(open_action)
	):
		get_viewport().set_input_as_handled()
		set_open(true)


## False while this screen's key means something else.
func can_open() -> bool:
	return true


func set_open(is_open: bool) -> void:
	visible = is_open
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if is_open else Input.MOUSE_MODE_CAPTURED
	refresh()


## Shows the newest state. Called when opened and whenever something changes.
func refresh() -> void:
	pass


func _me() -> PlayerState:
	return _world.state.player(GameWorld.LOCAL_PLAYER)


func _add_columns() -> HBoxContainer:
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	center.add_child(row)
	return row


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


## Text that goes on to the next line when it's long.
func _add_text(parent: Control, font_size: int) -> Label:
	var label: Label = _add_label(parent, "", font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func _add_entry(parent: Control, hint: String, length: int) -> LineEdit:
	var entry: LineEdit = LineEdit.new()
	entry.placeholder_text = hint
	entry.max_length = length
	entry.custom_minimum_size = Vector2(0, 44)
	entry.add_theme_font_size_override("font_size", 20)
	parent.add_child(entry)
	return entry


func _add_button(parent: Control, text: String, is_allowed: bool, on_press: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.disabled = not is_allowed
	button.custom_minimum_size = Vector2(84, 44)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(on_press)
	parent.add_child(button)
	return button


## A row with a picture and text. Buttons can be added to what it returns.
func _add_row(list: Control, id: String, text: String) -> HBoxContainer:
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
	return row


func _clear(list: Control) -> void:
	for child: Node in list.get_children():
		list.remove_child(child)
		child.queue_free()
