class_name ItemSlot
extends Button
## One square that shows an item, how many there are, and an optional key number.

const SIDE: float = 76.0

var _picture: TextureRect = TextureRect.new()
var _count: Label = Label.new()
var _key: Label = Label.new()
var _left: ProgressBar = ProgressBar.new()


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
	_left.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 6)
	_left.offset_top = -10
	_left.max_value = 1.0
	_left.step = 0.01
	_left.show_percentage = false
	_left.add_theme_font_size_override("font_size", 1)
	_left.custom_minimum_size = Vector2(0, 5)
	_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left.hide()
	add_child(_left)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_count.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM


func set_key(text_shown: String) -> void:
	_key.text = text_shown


func show_item(slot: Dictionary, icons: ItemIcons, is_marked: bool) -> void:
	_picture.texture = null if slot.is_empty() else icons.icon_for(slot["id"])
	_count.text = str(slot["count"]) if slot.get("count", 0) > 1 else ""
	tooltip_text = "" if slot.is_empty() else describe(slot)
	_left.visible = not slot.is_empty() and share_left(slot) < 1.0
	if _left.visible:
		_left.value = share_left(slot)
		_left.modulate = Color("#E63946") if _left.value < 0.15 else Color("#80ED99")
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.09, 0.15, 0.7)
	style.set_corner_radius_all(8)
	style.set_border_width_all(3 if is_marked else 1)
	style.border_color = Color("#F2C94C") if is_marked else Color(1, 1, 1, 0.25)
	for state_name: String in ["normal", "hover", "pressed"]:
		add_theme_stylebox_override(state_name, style)


## How much is left before something is empty or worn out, from 0 to 1.
static func share_left(slot: Dictionary) -> float:
	var info: Dictionary = Items.items().get(slot["id"], {})
	var share: float = 1.0
	if info.has("joules"):
		share = Items.energy_in(slot) / float(info["joules"])
	if info.has("durability"):
		share = minf(share, Items.uses_left(slot) / float(info["durability"]))
	return share


## The name of what's in a slot, with everything worth knowing about it.
static func describe(slot: Dictionary) -> String:
	var lines: PackedStringArray = [Items.name_of(slot["id"])]
	var info: Dictionary = Items.items().get(slot["id"], {})
	if info.has("design"):
		lines.append_array(ItemDesign.describe(info))
	if info.has("joules"):
		lines.append("%d%% energy left" % roundi(100.0 * Items.energy_in(slot) / float(info["joules"])))
	if slot.has("wear"):
		lines.append("%d uses left" % floori(Items.uses_left(slot)))
	return "\n".join(lines)
