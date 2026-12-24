class_name PaintScreen
extends GameScreen
## Painting a picture of 256 × 256 pixels on a flat side of a part.

enum Brush { BRUSH, LINE, FILL, TEXT, ERASER }

const BRUSH_NAMES: Array[String] = ["Brush", "Line", "Fill", "Text", "Eraser"]
const SIDE: float = 720.0
const MOST_UNDO: int = 30

var pixels: PackedByteArray = []
var brush: Brush = Brush.BRUSH
var paint_color: int = 1

var _part: int = 0
var _paint: Dictionary = {}
var _canvas: TextureRect = TextureRect.new()
var _texture: ImageTexture
var _brushes: Control
var _colors: GridContainer
var _size: HSlider = HSlider.new()
var _size_text: Label
var _words: LineEdit
var _undo: Array[PackedByteArray] = []
var _from: Vector2i
var _is_drawing: bool = false


func setup(world: GameWorld) -> void:
	_world = world
	var row: HBoxContainer = _add_columns()
	var left: VBoxContainer = _add_panel(row, SIDE + 40)
	var back: ColorRect = ColorRect.new()
	back.color = Color("#5C6B7A")
	back.custom_minimum_size = Vector2(SIDE, SIDE)
	left.add_child(back)
	_canvas.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_canvas.gui_input.connect(_on_canvas)
	back.add_child(_canvas)

	var right: VBoxContainer = _add_panel(row, 440)
	_add_label(right, "Paint a picture", 28)
	_brushes = HFlowContainer.new()
	right.add_child(_brushes)
	_size_text = _add_label(right, "", 20)
	_size.min_value = 1
	_size.max_value = 64
	_size.value = 6
	_size.focus_mode = Control.FOCUS_NONE
	_size.custom_minimum_size = Vector2(0, 32)
	_size.value_changed.connect(func(_value: float) -> void: _show_choices())
	right.add_child(_size)
	_words = _add_entry(right, "Text to write", 60)
	_colors = GridContainer.new()
	_colors.columns = 8
	right.add_child(_colors)
	var edits: HBoxContainer = HBoxContainer.new()
	right.add_child(edits)
	_add_button(edits, "Undo", true, undo)
	_add_button(edits, "Fill all", true, func() -> void:
		_remember()
		pixels.fill(paint_color)
		_show_picture())
	_add_button(edits, "Clear", true, func() -> void:
		_remember()
		pixels.fill(0)
		_show_picture())
	var ends: HBoxContainer = HBoxContainer.new()
	right.add_child(ends)
	_add_button(ends, "Put it up", true, finish)
	_add_button(ends, "Cancel", true, set_open.bind(false))
	_add_text(right, 18).text = "What you leave empty stays see-through."


## The window opens from the Picture tool, never from a key.
func can_open() -> bool:
	return false


## Starts painting on this side of a part, with what's on it already.
func start(part: Dictionary, side: Dictionary) -> void:
	_part = part["id"]
	_paint = {"face": side["face"], "up": side["up"], "depth": side["depth"]}
	pixels = PackedByteArray()
	pixels.resize(Pictures.PIXELS)
	for paint: Dictionary in part.get("paints", []):
		if _is_same_side(paint):
			_paint["up"] = paint["up"]
			pixels = Pictures.pixels_of(paint["pic"])
	_undo.clear()
	var tris: PackedVector3Array = Pictures.face_tris(part, _paint["face"], _paint["depth"])
	var shape: Vector2 = Pictures.frame_of(tris, _paint["face"], _paint["up"])["size"]
	# In the shape of the side, so that a circle on the canvas is a circle there.
	_canvas.size = (shape * SIDE / maxf(shape.x, shape.y)).max(Vector2.ONE * 40.0)
	_canvas.position = (Vector2.ONE * SIDE - _canvas.size) * 0.5
	_show_picture()
	_show_choices()
	set_open(true)


func undo() -> void:
	if not _undo.is_empty():
		pixels = _undo.pop_back()
		_show_picture()


## Puts the picture on the part, or takes an empty one off it.
func finish() -> void:
	var part: Dictionary = _world.state.builds.parts.get(_part, {})
	if part.is_empty():
		_world.answer("That part is gone")
		set_open(false)
		return
	var painted: Dictionary = part.duplicate()
	painted.erase("id")
	var paints: Array[Dictionary] = []
	for paint: Dictionary in part.get("paints", []):
		if not _is_same_side(paint):
			paints.append(paint)
	if pixels.count(0) < Pictures.PIXELS:
		var bytes: PackedByteArray = Pictures.pack(pixels)
		var reason: String = _world.ask("picture", [bytes])
		if not reason.is_empty():
			_world.answer(reason)
			return
		paints.append(_paint.merged({"pic": Pictures.add(bytes)}))
	painted["paints"] = paints
	if paints.is_empty():
		painted.erase("paints")
	set_open(false)
	if painted.get("paints", []) != part.get("paints", []):
		_world.answer(_world.ask("build", [[_part], [painted]]))


## Does what the chosen brush does, from one pixel to another.
func draw_at(from: Vector2i, to: Vector2i) -> void:
	var width: int = int(_size.value)
	match brush:
		Brush.BRUSH, Brush.LINE:
			Pictures.draw_line(pixels, from, to, width, paint_color)
		Brush.ERASER:
			Pictures.draw_line(pixels, from, to, width, 0)
		Brush.FILL:
			Pictures.fill(pixels, to, paint_color)
		Brush.TEXT:
			Pictures.write(pixels, to, _words.text, maxi(width * 2, 8), paint_color)
	_show_picture()


func _on_canvas(event: InputEvent) -> void:
	var click: InputEventMouseButton = event as InputEventMouseButton
	var move: InputEventMouseMotion = event as InputEventMouseMotion
	if click != null and click.button_index == MOUSE_BUTTON_LEFT:
		var at: Vector2i = _pixel_at(click.position)
		if click.pressed:
			if brush == Brush.TEXT and _words.text.strip_edges().is_empty():
				_world.hud.show_message("Type the text first")
				return
			_remember()
			_from = at
			_is_drawing = brush in [Brush.BRUSH, Brush.LINE, Brush.ERASER]
			if brush != Brush.LINE:
				draw_at(at, at)
		elif _is_drawing:
			_is_drawing = false
			if brush == Brush.LINE:
				draw_at(_from, at)
	elif move != null and _is_drawing:
		var at: Vector2i = _pixel_at(move.position)
		if brush == Brush.LINE:
			# Shows the line while it's being pulled.
			pixels = _undo[-1].duplicate()
			draw_at(_from, at)
		else:
			draw_at(_from, at)
			_from = at


func _pixel_at(at: Vector2) -> Vector2i:
	return Vector2i((at / _canvas.size * Pictures.SIZE).floor())


func _is_same_side(paint: Dictionary) -> bool:
	return (
		Vector3(paint["face"]).dot(_paint["face"]) > 0.999
		and absf(float(paint["depth"]) - float(_paint["depth"])) < 0.002
	)


func _remember() -> void:
	_undo.append(pixels.duplicate())
	if _undo.size() > MOST_UNDO:
		_undo.pop_front()


func _show_picture() -> void:
	var image: Image = Pictures.image_of(pixels)
	if _texture == null:
		_texture = ImageTexture.create_from_image(image)
		_canvas.texture = _texture
	else:
		_texture.update(image)


func _show_choices() -> void:
	_size_text.text = "Size %d" % int(_size.value)
	_words.visible = brush == Brush.TEXT
	_clear(_brushes)
	for i: int in BRUSH_NAMES.size():
		var button: Button = _add_button(_brushes, BRUSH_NAMES[i], true, func() -> void:
			brush = i as Brush
			_show_choices())
		button.toggle_mode = true
		button.button_pressed = i == brush
	if _colors.get_child_count() > 0:
		for i: int in _colors.get_child_count():
			_mark_color(_colors.get_child(i), i + 1)
		return
	for i: int in range(1, Pictures.palette().size()):
		var button: Button = Button.new()
		button.custom_minimum_size = Vector2(44, 32)
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void:
			paint_color = i
			_show_choices())
		_colors.add_child(button)
		_mark_color(button, i)


func _mark_color(button: Button, which: int) -> void:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Pictures.palette()[which]
	style.set_border_width_all(4 if which == paint_color else 1)
	style.border_color = Color.WHITE if which == paint_color else Color(0, 0, 0, 0.4)
	for state_name: String in ["normal", "hover", "pressed"]:
		button.add_theme_stylebox_override(state_name, style)
