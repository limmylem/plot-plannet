class_name Hud
extends Control
## What's always on screen: the crosshair, quick slots, what can be picked up,
## and short messages.

const REFRESH_SECONDS: float = 0.1
const SHOW_SECONDS: float = 5.0

var icons: ItemIcons = ItemIcons.new()

var _world: GameWorld
var _slots: Array[ItemSlot] = []
var _hint: Label = Label.new()
var _message: Label = Label.new()
var _progress: ProgressBar = ProgressBar.new()
var _slot_row: HBoxContainer = HBoxContainer.new()
var _build_hud: BuildHud = BuildHud.new()
var _message_seconds: float = 0.0
var _money: Label = Label.new()
var _place_name: Label = Label.new()
var _money_seconds: float = 0.0
var _place_seconds: float = 0.0
var _last_money: int = -1
var _last_place: String = ""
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
	_place(_money, Vector2(1.0, 0.0), Vector2(500, 50), Vector2(-280, 50))
	_place(_place_name, Vector2(0.5, 0.0), Vector2(900, 50), Vector2(0, 50))
	for label: Label in [_hint, _message, _money, _place_name]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 26)
		label.add_theme_constant_override("outline_size", 8)
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))


func setup(world: GameWorld) -> void:
	_world = world
	var row: HBoxContainer = _slot_row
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
	add_child(_build_hud)
	_build_hud.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_build_hud.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_build_hud.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_build_hud.offset_bottom = -20.0
	_build_hud.setup(world)
	show()


# Money shows for a few seconds when it changes.
func _show_money() -> void:
	var money: int = _world.state.player(GameWorld.LOCAL_PLAYER).money
	if money == _last_money:
		return
	var change: int = money - _last_money
	_money.text = Money.text(money)
	if _last_money >= 0:
		_money.text += "  (%s%s)" % ["+" if change > 0 else "", Money.text(change)]
	_money.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_last_money = money
	_money_seconds = SHOW_SECONDS


func _show_place() -> void:
	var chunk: Vector2i = _world.gen.chunk_at(_world.player.position)
	var place: String = _world.describe_plot(chunk)
	if place != _last_place:
		_last_place = place
		_place_name.text = place
		_place_seconds = SHOW_SECONDS


func show_message(text: String, seconds: float = 2.5) -> void:
	_message.text = text
	_message_seconds = seconds


func _process(delta: float) -> void:
	_message_seconds -= delta
	_message.visible = _message_seconds > 0.0
	_money_seconds -= delta
	_money.visible = _money_seconds > 0.0
	_place_seconds -= delta
	_place_name.visible = _place_seconds > 0.0
	if _world != null:
		_slot_row.visible = not _world.build_tools.is_on
	_since_refresh += delta
	if _world != null and _world.is_loaded and _since_refresh >= REFRESH_SECONDS:
		_since_refresh = 0.0
		_show_target()
		_show_money()
		_show_place()


func _show_target() -> void:
	var tools: PlayerTools = _world.player.tools
	_hint.text = ""
	_progress.hide()
	if _world.build_tools.is_on:
		return
	if _world.player.seat > 0:
		_hint.text = _describe_ride()
		return
	var target: Dictionary = tools.pick_up_target()
	if not target.is_empty():
		_hint.text = "E: Pick up %s" % target["name"]
		return
	if tools.is_holding_flag():
		_hint.text = "Left mouse: Look at this plot"
		return
	var machine: int = tools.looked_at_machine()
	if machine > 0:
		_hint.text = _describe_machine(machine)
		return
	var site: int = tools.site_in_view()
	if site > 0:
		_hint.text = _describe_site(site)
		return
	if Device.is_device(_world.state.player(GameWorld.LOCAL_PLAYER).held_item()):
		_hint.text = "Left mouse: Place it"
		return
	if tools.is_looking_at_post():
		_hint.text = "E: Trade"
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


func _describe_ride() -> String:
	var device: Device = _world.state.builds.devices.get(_world.player.tools.looked_at_machine())
	if device != null and device.kind() in ["lever", "button", "door", "lamp"]:
		return "%s\nE: %s" % [Items.name_of(device.item), _world.machines.action_for(device.id)]
	var root: int = _world.state.builds.root_of(_world.player.seat)
	if not _world.state.builds.rigs.has(root):
		return "E: Get up"
	return "W A S D: Drive     Space: Brake     E: Get out"


func _describe_site(number: int) -> String:
	var site: Dictionary = _world.state.library.sites[number]
	var left: int = Array(site["ids"]).count(0)
	var lines: PackedStringArray = ["%s: %d of %d parts up" % [
		_world.state.library.prints[site["print"]]["name"], site["ids"].size() - left, site["ids"].size(),
	]]
	if site["problem"] != "":
		lines.append(site["problem"])
	var needs: PackedStringArray = []
	if not _world.state.is_creative:
		var missing: Dictionary[String, int] = SiteHost.needs_left(_world.state.library, site)
		for id: String in missing:
			needs.append("%d %s" % [missing[id], Items.name_of(id).to_lower()])
	if not needs.is_empty():
		lines.append("Needs %s" % ", ".join(needs.slice(0, 6)) + (" and more" if needs.size() > 6 else ""))
		lines.append("E: Put in what you have     Shift + E: Stop building it")
	else:
		lines.append("Shift + E: Stop building it")
	return "\n".join(lines)


func _describe_machine(id: int) -> String:
	var device: Device = _world.state.builds.devices.get(id)
	if device == null:
		return ""
	var lines: PackedStringArray = [Items.name_of(device.item)]
	var status: String = _world.machines.status_of(id)
	if not status.is_empty():
		lines.append(status)
	var action: String = _world.machines.action_for(id)
	if not action.is_empty():
		var key_line: String = "E: %s" % action
		if device.kind() in MachineScreen.QUICK:
			key_line += "     Shift + E: More"
		lines.append(key_line)
	return "\n".join(lines)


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
