class_name Chat
extends Control
## Text chat. Enter opens it, Enter sends, Esc closes.

const LINES_KEPT: int = 50
const LINES_SHOWN: int = 8
const FADE_SECONDS: float = 12.0

var is_open: bool = false
var lines: PackedStringArray = []

var _world: GameWorld
var _since_line: float = INF
var _log: Label = Label.new()
var _entry: LineEdit = LineEdit.new()


func setup(world: GameWorld) -> void:
	_world = world
	var column: VBoxContainer = VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	column.grow_vertical = Control.GROW_DIRECTION_BEGIN
	column.offset_left = 30
	column.offset_bottom = -130
	column.custom_minimum_size = Vector2(620, 0)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log.add_theme_font_size_override("font_size", 22)
	_log.add_theme_constant_override("outline_size", 8)
	_log.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	column.add_child(_log)
	_entry.max_length = Net.data["chat_length"]
	_entry.add_theme_font_size_override("font_size", 22)
	_entry.hide()
	_entry.text_submitted.connect(_send)
	column.add_child(_entry)
	world.chat_said.connect(add_line)


func add_line(speaker: String, text: String) -> void:
	lines.append(text if speaker.is_empty() else "%s: %s" % [speaker, text])
	lines = lines.slice(-LINES_KEPT)
	_since_line = 0.0
	_log.text = "\n".join(lines.slice(-LINES_SHOWN))


func _process(delta: float) -> void:
	_since_line += delta
	_log.visible = is_open or _since_line < FADE_SECONDS


func _input(event: InputEvent) -> void:
	if _world == null or not _world.is_loaded:
		return
	if is_open and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		set_open(false)
	elif (
		not is_open and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		and event.is_action_pressed("chat")
	):
		get_viewport().set_input_as_handled()
		set_open(true)


func set_open(open: bool) -> void:
	is_open = open
	_entry.visible = open
	_entry.clear()
	# Stops clicks reaching the game while typing.
	mouse_filter = Control.MOUSE_FILTER_STOP if open else Control.MOUSE_FILTER_IGNORE
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED
	if open:
		_entry.grab_focus()


func _send(text: String) -> void:
	set_open(false)
	if not text.strip_edges().is_empty():
		_world.answer(_world.ask("chat", [text]))
