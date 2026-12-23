class_name Hud
extends Control
## What's always on screen: the crosshair, quick slots, what can be picked up,
## and short messages.

const REFRESH_SECONDS: float = 0.1

var icons: ItemIcons = ItemIcons.new()

var _world: GameWorld
var _slots: Array[ItemSlot] = []
var _hint: Label = Label.new()
var _message: Label = Label.new()
var _progress: ProgressBar = ProgressBar.new()
var _message_seconds: float = 0.0
var _since_refresh: float = 0.0


func _ready() -> void:
	add_child(icons)
	var crosshair: ColorRect = ColorRect.new()
	crosshair.color = Color(1, 1, 1, 0.8)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(crosshair, Vector2(0.5, 0.5), Vector2(6, 6), Vector2.ZERO)
	_place(_hint, Vector2(0.5, 0.5), Vector2(700, 40), Vector2(0, 60))
	_place(_progress, Vector2(0.5, 0.5), Vector2(160, 10), Vector2(0, 32))
	_place(_message, Vector2(0.5, 0.0), Vector2(1200, 90), Vector2(0, 110))
	_progress.show_percentage = false
	_progress.max_value = 1.0
	_progress.step = 0.01
	_progress.hide()
	for label: Label in [_hint, _message]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 26)
		label.add_theme_constant_override("outline_size", 8)
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))


func setup(world: GameWorld) -> void:
	_world = world
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(row, Vector2(0.5, 1.0), Vector2(900, ItemSlot.SIDE), Vector2(0, -60))
	for i: int in int(world.state.gathering["quick_slots"]):
		var slot: ItemSlot = ItemSlot.new()
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.set_key(str(i + 1))
		row.add_child(slot)
		_slots.append(slot)
	world.state.player(GameWorld.LOCAL_PLAYER).inventory.changed.connect(_show_slots)
	_show_slots()
	show()


func show_message(text: String, seconds: float = 2.5) -> void:
	_message.text = text
	_message_seconds = seconds


func _process(delta: float) -> void:
	_message_seconds -= delta
	_message.visible = _message_seconds > 0.0
	_since_refresh += delta
	if _world != null and _world.is_loaded and _since_refresh >= REFRESH_SECONDS:
		_since_refresh = 0.0
		_show_target()


func _show_target() -> void:
	var tools: PlayerTools = _world.player.tools
	_hint.text = ""
	_progress.hide()
	var target: Dictionary = tools.pick_up_target()
	if not target.is_empty():
		_hint.text = "E: Pick up %s" % target["name"]
		return
	var hit: Dictionary = tools.look_hit()
	if hit.is_empty():
		return
	var tree: Dictionary = Plants.tree_from_hit(hit)
	if not tree.is_empty():
		var chunk: Vector2i = tree["chunk"]
		var hits: float = _world.state.chops.get(Vector3i(chunk.x, chunk.y, tree["id"]), 0.0)
		_progress.value = hits / float(_world.state.gathering["tree_hits_with_axe"])
		_progress.visible = _progress.value > 0.0
	elif hit["collider"] == _world.terrain:
		var ore: String = _world.ores.ore_at(hit["position"])
		if not ore.is_empty():
			_hint.text = Items.name_of(ore)


func _show_slots() -> void:
	var player: PlayerState = _world.state.player(GameWorld.LOCAL_PLAYER)
	for i: int in _slots.size():
		_slots[i].show_item(player.inventory.slots[i], icons, i == player.selected_slot)


func _place(control: Control, anchor: Vector2, control_size: Vector2, offset: Vector2) -> void:
	add_child(control)
	control.anchor_left = anchor.x
	control.anchor_right = anchor.x
	control.anchor_top = anchor.y
	control.anchor_bottom = anchor.y
	control.offset_left = offset.x - control_size.x / 2.0
	control.offset_right = offset.x + control_size.x / 2.0
	control.offset_top = offset.y - control_size.y / 2.0
	control.offset_bottom = offset.y + control_size.y / 2.0
