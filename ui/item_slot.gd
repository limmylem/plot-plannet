class_name ItemSlot
extends Button
## One square that shows an item, how many there are, and an optional key number.

const SIDE: float = 76.0

var _picture: TextureRect = TextureRect.new()
var _count: Label = Label.new()
var _key: Label = Label.new()


func _init() -> void:
	custom_minimum_size = Vector2(SIDE, SIDE)
	focus_mode = Control.FOCUS_NONE
	_picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_picture)
	for label: Label in [_count, _key]:
		label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
		label.add_theme_font_size_override("font_size", 20)
		label.add_theme_constant_override("outline_size", 6)
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(label)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_count.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM


func set_key(text_shown: String) -> void:
	_key.text = text_shown


func show_item(slot: Dictionary, icons: ItemIcons, is_marked: bool) -> void:
	_picture.texture = null if slot.is_empty() else icons.icon_for(slot["id"])
	_count.text = str(slot["count"]) if slot.get("count", 0) > 1 else ""
	tooltip_text = "" if slot.is_empty() else Items.name_of(slot["id"])
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.09, 0.15, 0.7)
	style.set_corner_radius_all(8)
	style.set_border_width_all(3 if is_marked else 1)
	style.border_color = Color("#F2C94C") if is_marked else Color(1, 1, 1, 0.25)
	for state_name: String in ["normal", "hover", "pressed"]:
		add_theme_stylebox_override(state_name, style)
