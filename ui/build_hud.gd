class_name BuildHud
extends PanelContainer
## What build mode shows on screen: what comes next, its cost and mass, what's
## wrong, how full the plot is, and the keys.

const REFRESH_SECONDS: float = 0.1
const KEYS: String = (
	"Left / right mouse: Place / remove     Scroll or Up / Down: Size     Q: Other side     R T Y: Turn (Shift: back)\n"
	+ "1-9: Shape     P: Shapes, materials, paint     G: Grid     C: Cut a hole     M: Mirror     F: Fly (Space / Ctrl)\n"
	+ "X: Select     Ctrl+C / V: Copy / paste     Ctrl+Z / Y: Undo / redo     L: Cable, signal wire     K: Blueprints     B: Close"
)

var _world: GameWorld
var _text: Label = Label.new()
var _problem: Label = Label.new()
var _meter: ProgressBar = ProgressBar.new()
var _since_refresh: float = 0.0


func setup(world: GameWorld) -> void:
	_world = world
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color("#1D3557CC")
	style.set_corner_radius_all(10)
	style.set_content_margin_all(14)
	add_theme_stylebox_override("panel", style)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	add_child(column)
	_text.add_theme_font_size_override("font_size", 20)
	_problem.add_theme_font_size_override("font_size", 20)
	_problem.add_theme_color_override("font_color", Color("#FFB3A7"))
	_meter.custom_minimum_size = Vector2(0, 8)
	_meter.show_percentage = false
	var keys: Label = Label.new()
	keys.text = KEYS
	keys.add_theme_font_size_override("font_size", 15)
	keys.modulate.a = 0.85
	for control: Control in [_text, _problem, _meter, keys]:
		control.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(control)
	hide()


func _process(delta: float) -> void:
	if _world == null:
		return
	visible = _world.build_tools.is_on
	_since_refresh += delta
	if not visible or _since_refresh < REFRESH_SECONDS:
		return
	_since_refresh = 0.0
	var tools: BuildTools = _world.build_tools
	var lines: PackedStringArray = [_describe(tools)]
	if not tools.plan.is_empty() and tools.tool != BuildTools.Tool.CUT:
		var needs: PackedStringArray = []
		var bag: Inventory = _world.state.player(GameWorld.LOCAL_PLAYER).inventory
		var costs: Dictionary[String, int] = tools.plan_costs()
		for id: String in costs:
			needs.append("%d %s (you have %d)" % [costs[id], Items.name_of(id).to_lower(), bag.count_of(id)])
		lines.append("%s     Mass %s" % ["Free" if _world.state.is_creative else "Costs " + ", ".join(needs), _mass_text(tools.plan_mass())])
	var target: Dictionary = tools.aimed_part()
	if not target.is_empty():
		lines.append("Looking at: %s, %s, worth %d %s" % [
			Parts.name_of(target).to_lower(), _mass_text(Parts.mass_of(target)),
			target["cost"], Items.name_of(target["mat"]).to_lower(),
		])
		var status: String = _world.machines.status_of(target["id"])
		if not status.is_empty():
			lines.append("%s: %s" % [Parts.name_of(target), status])
	var count: int = _world.state.builds.count_in(_world.gen.chunk_at(_world.player.position))
	var most: int = Parts.rules()["parts_per_chunk"]
	lines.append("Parts in this chunk: %d of %d" % [count, most])
	_text.text = "\n".join(lines)
	_problem.text = tools.problem
	_problem.visible = not tools.problem.is_empty()
	_meter.max_value = most
	_meter.value = count


func _describe(tools: BuildTools) -> String:
	var size: Vector3 = tools.draft["size"]
	var sides: PackedStringArray = []
	for i: int in 3:
		sides.append(("[%s]" if i == tools.side else "%s") % String.num(size[i], 2))
	var line: String = BuildTools.TOOL_NAMES[tools.tool]
	match tools.tool:
		BuildTools.Tool.PLACE, BuildTools.Tool.CUT:
			line += ": %s  %s m" % [Parts.name_of(tools.draft), " × ".join(sides)]
		BuildTools.Tool.SELECT:
			line += ": click two corners" if tools.selected.is_empty() else (
				": %d parts. Ctrl+C copies, K saves a blueprint, right mouse removes" % tools.selected.size()
			)
		BuildTools.Tool.CABLE:
			if tools.cable_wire() > 0:
				line += ": %d copper wire" % tools.cable_wire()
			elif tools.is_laying_cable():
				line += ": click the machine to join it to"
			else:
				line += ": click two machines. Right mouse takes a cable away"
		BuildTools.Tool.WIRE:
			if tools.is_laying_cable():
				var target: Dictionary = tools.aimed_part()
				var port: String = tools.aimed_port()
				line += ": click what the signal should go to" if port.is_empty() or tools.cable_wire() == 0 else (
					": into \"%s\" of %s, %d copper wire. Q: Other input" % [
						Device.info_of(target["mat"])["inputs"][port], Parts.name_of(target).to_lower(), tools.cable_wire(),
					]
				)
			else:
				line += ": click where the signal starts, then where it goes. Right mouse takes a wire away"
		BuildTools.Tool.PRINT:
			line += ": click where it should go"
		BuildTools.Tool.PICTURE:
			line += ": click a flat side to paint on it"
		BuildTools.Tool.PAINT:
			line += ": %s, %s" % [
				Items.name_of(tools.draft["mat"]), Parts.rules()["finishes"][tools.draft["finish"]].to_lower(),
			]
	line += "     Grid: %s" % ("off" if tools.grid <= 0.0 else "%s m" % String.num(tools.step_now(), 2))
	line += "     Turn: %s" % ("free" if tools.turn_step <= 0.0 else "%d°" % roundi(tools.turn_step))
	if tools.is_mirrored():
		line += "     Mirror on"
	if _world.player.is_flying:
		line += "     Flying"
	return line


func _mass_text(kilograms: float) -> String:
	if kilograms >= 1000.0:
		return "%.1f t" % (kilograms / 1000.0)
	return "%.1f kg" % kilograms if kilograms < 10.0 else "%d kg" % roundi(kilograms)
