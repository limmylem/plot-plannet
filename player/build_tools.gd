class_name BuildTools
extends Node3D
## Build mode: works out what the player is about to build and shows it as a
## ghost. It only plans. The Host checks and does everything.

signal changed

enum Tool { PLACE, PAINT, CUT, SELECT, PASTE, CABLE, WIRE, PRINT, PICTURE }

const TOOL_NAMES: Array[String] = ["Place", "Paint", "Cut a hole", "Select", "Paste", "Power cable", "Signal wire", "Blueprint", "Picture"]
const GOOD: Color = Color(0.45, 0.95, 0.6, 0.45)
const BAD: Color = Color(1.0, 0.35, 0.3, 0.45)
const HOLE: Color = Color(1.0, 0.75, 0.2, 0.4)
const CHOSEN: Color = Color(0.4, 0.75, 1.0, 0.35)
const OWN_LOOK: String = "Machines keep their own look"
const CHECK_SECONDS: float = 0.12
## A select box is at least this high, so that it takes whole walls.
const SELECT_HEIGHT_M: float = 4.0

var is_on: bool = false
var tool: Tool = Tool.PLACE
## What gets placed next: a part without a place.
var draft: Dictionary = {}
var grid: float
var turn_step: float
var side: int = 0
var selected: Array[int] = []
## Why the ghost can't be built, or "".
var problem: String = ""
## The parts the next click would add, and the ids it would take away.
var plan: Array[Dictionary] = []
var plan_gone: Array[int] = []
## True while looking at a design bench, where everything is smaller.
var is_at_bench: bool = false

var _world: GameWorld
var _rules: Dictionary
var _turn: Quaternion = Quaternion.IDENTITY
var _copied: Array[Dictionary] = []
## The blueprint being placed, where it would stand, and a block of its size.
var _print: Dictionary = {}
var _print_pos: Vector3
var _print_rot: Quaternion = Quaternion.IDENTITY
var _print_box: Dictionary = {}
var _shown_print: String = ""
var _outlines: Dictionary[String, PackedVector2Array] = {}
## The mirror: {"axis", "at"}, or {} if it's off.
var _mirror: Dictionary = {}
## What was being built with before a machine was chosen.
var _before_machine: Dictionary = {}
## The machine a new cable starts from, or 0.
var _cable_from: int = 0
## The cable that right mouse would take away, or 0.
var _aimed_cable: int = 0
## Which of the inputs of a machine a signal wire goes into.
var _port: int = 0
var _select_from: Vector3 = Vector3.INF
var _select_height: float = SELECT_HEIGHT_M
var _aim: Dictionary = {}
var _ghost: MeshInstance3D = MeshInstance3D.new()
var _side_mark: MeshInstance3D = MeshInstance3D.new()
var _mirror_mark: MeshInstance3D = MeshInstance3D.new()
var _box_mark: MeshInstance3D = MeshInstance3D.new()
var _chosen_mark: MeshInstance3D = MeshInstance3D.new()
var _cable_mark: MeshInstance3D = MeshInstance3D.new()
## Lines that show the grid where the player looks, and where they go.
var _grid_mark: MeshInstance3D = MeshInstance3D.new()
var _grid_shown: float = -1.0
var _grid_frame: Basis = Basis.IDENTITY
var _grid_axis: int = Vector3.AXIS_Y
var _grid_at: Vector3 = Vector3.ZERO
var _shown: Array = []
var _shown_hole: Dictionary = {}
var _since_check: float = 0.0
## How far a trackpad was scrolled since the last step, and seconds since then.
var _scrolled: float = 0.0
var _since_scroll: float = 0.0
var _hold_seconds: float = 0.0
## The turning key being held. A key pressed together with Ctrl never counts.
var _turning: String = ""


func setup(world: GameWorld) -> void:
	_world = world
	_rules = Parts.rules()
	grid = _rules["grids_m"][int(_rules["first_grid"])]
	turn_step = _rules["turns_deg"][0]
	draft = {"mat": "wood", "color": _color_of("wood"), "finish": "matte"}
	choose_shape("block")
	for mark: MeshInstance3D in _marks():
		mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mark.hide()
		add_child(mark)
	_ghost.material_override = _see_through(GOOD)
	_side_mark.material_override = _see_through(Color(1.0, 0.9, 0.3, 0.8))
	_mirror_mark.material_override = _see_through(Color(0.6, 0.5, 1.0, 0.22))
	_box_mark.material_override = _see_through(CHOSEN)
	_chosen_mark.material_override = _see_through(CHOSEN)
	_cable_mark.material_override = _see_through(GOOD)
	var lines: StandardMaterial3D = _see_through(Color(1, 1, 1, 0.8))
	lines.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lines.vertex_color_use_as_albedo = true
	lines.grow = false
	_grid_mark.material_override = lines
	_side_mark.mesh = BoxMesh.new()
	_mirror_mark.mesh = BoxMesh.new()
	_box_mark.mesh = BoxMesh.new()
	world.state.builds.changed.connect(_on_built)


func set_on(turn_on: bool) -> void:
	is_on = turn_on
	# What was looked at the last time is old news.
	_aim = {}
	plan = []
	plan_gone = []
	tool = Tool.PLACE
	_forget_selection()
	_mirror = {}
	if not is_on:
		_world.player.is_flying = _world.player.is_flying and _world.state.is_creative
		for mark: MeshInstance3D in _marks():
			mark.hide()
	changed.emit()


func set_tool(new_tool: Tool) -> void:
	if new_tool == Tool.PAINT or new_tool == Tool.CUT:
		_leave_machine()
	tool = new_tool
	_select_from = Vector3.INF
	_cable_from = 0
	changed.emit()


## Starts build mode with a machine from the backpack.
func place_machine(item: String) -> void:
	if not is_on:
		set_on(true)
	choose_machine(item)


## Makes this machine the next thing to place.
func choose_machine(item: String) -> void:
	if not Parts.is_device(draft):
		_before_machine = draft
	draft = {
		"shape": Parts.DEVICE, "mat": item, "size": DataFile.to_vector3(Device.info_of(item)["size"]),
		"color": 0xFFFFFF, "finish": "matte",
	}
	tool = Tool.PLACE
	side = 0
	changed.emit()


func _leave_machine() -> void:
	if Parts.is_device(draft):
		draft = _before_machine


## Starts placing a blueprint.
func start_print(id: String) -> void:
	if not is_on:
		set_on(true)
	_print = _world.state.library.prints[id]
	_print_box = {
		"shape": "block", "size": ItemDesign.box_of(_print["parts"]).size, "pos": Vector3.ZERO,
		"rot": Quaternion.IDENTITY,
	}
	_turn = Quaternion.IDENTITY
	set_tool(Tool.PRINT)


## Grid steps where the player looks. On a design bench they're smaller.
func step_now() -> float:
	return minf(grid, _rules["bench_grid_m"]) if is_at_bench else grid


func _is_near_bench() -> bool:
	for id: int in _world.state.builds.devices:
		if _world.state.builds.devices[id].kind() == "bench":
			var part: Dictionary = _world.state.builds.parts.get(id, {})
			if not part.is_empty() and Vector3(part["pos"]).distance_to(_world.player.position) < 4.0:
				return true
	return false


# True if there's a design bench under what the player looks at.
func _is_above_bench(target: Dictionary) -> bool:
	if target.is_empty():
		return false
	var high: float = ItemDesign.rules()["bench_height_m"]
	var under: AABB = AABB(Vector3(_aim["position"]) + Vector3.DOWN * high, Vector3(0.01, high, 0.01))
	for id: int in _world.state.builds.parts_in(under):
		var device: Device = _world.state.builds.devices.get(id)
		if device != null and device.kind() == "bench":
			return true
	return false


## Starts with the size this shape usually has.
func choose_shape(shape: String) -> void:
	_leave_machine()
	draft["shape"] = shape
	draft["size"] = DataFile.to_vector3(Parts.shapes()[shape]["size"])
	if _is_near_bench() and not Parts.shapes()[shape].has("part"):
		draft["size"] = (Vector3(draft["size"]) * float(_rules["bench_share"])).snappedf(0.05).max(Vector3.ONE * 0.05)
	draft.erase("paints")
	draft.erase("cuts")
	draft.erase("mesh")
	draft.erase("points")
	if Parts.is_drawn(shape):
		draft["points"] = _outlines.get(shape, _first_outline(shape))
	if tool != Tool.CUT:
		tool = Tool.PLACE
	side = 0
	changed.emit()


func choose_material(id: String) -> void:
	_leave_machine()
	draft["mat"] = id
	draft["color"] = _color_of(id)
	changed.emit()


func choose_look(color: int, finish: String) -> void:
	_leave_machine()
	draft["color"] = color
	draft["finish"] = finish
	changed.emit()


func use_outline(shape: String, points: PackedVector2Array) -> void:
	_outlines[shape] = points
	choose_shape(shape)


func outline_of(shape: String) -> PackedVector2Array:
	return _outlines.get(shape, PackedVector2Array())


func is_mirrored() -> bool:
	return not _mirror.is_empty()


## Units of each material the next click needs, after what it gives back.
func plan_costs() -> Dictionary[String, int]:
	var gone: Array = plan_gone.map(
		func(id: int) -> Dictionary: return _world.state.builds.parts.get(id, {})
	).filter(func(part: Dictionary) -> bool: return not part.is_empty())
	var result: Dictionary[String, int] = Parts.costs(plan)
	var back: Dictionary[String, int] = Parts.costs(gone)
	for id: String in back:
		result[id] = result.get(id, 0) - back[id]
	return result


func plan_mass() -> float:
	var total: float = 0.0
	for part: Dictionary in plan:
		total += Parts.mass_of(part)
	return total


## The part the player looks at, or {}.
func aimed_part() -> Dictionary:
	return _world.builds.part_from_hit(_aim)


func _unhandled_input(event: InputEvent) -> void:
	if _world == null or not _world.is_loaded or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event.is_action_pressed("build"):
		set_on(not is_on)
	elif event.is_action_pressed("fly") and _world.state.is_creative and _world.player.seat == 0:
		_world.answer(_toggle_fly())
	elif event.is_action_pressed("cable") and not (event as InputEventWithModifiers).ctrl_pressed:
		if not is_on:
			set_on(true)
		set_tool(Tool.WIRE if tool == Tool.CABLE else (Tool.PLACE if tool == Tool.WIRE else Tool.CABLE))
	elif not is_on:
		return
	elif event.is_action_pressed("ui_cancel"):
		if tool != Tool.PLACE or not selected.is_empty():
			_forget_selection()
			set_tool(Tool.PLACE)
		else:
			set_on(false)
	elif event is InputEventKey and (event.ctrl_pressed or event.meta_pressed):
		if event.is_action_pressed("copy"):
			copy()
		elif event.is_action_pressed("paste"):
			if not _copied.is_empty():
				set_tool(Tool.PASTE)
		elif event.is_action_pressed("redo", true) or event.shift_pressed and event.is_action_pressed("undo", true):
			_world.answer(_world.ask("redo", []))
		elif event.is_action_pressed("undo", true):
			_world.answer(_world.ask("undo", []))
		else:
			return
	elif not _use_key(event):
		return
	get_viewport().set_input_as_handled()


func _use_key(event: InputEvent) -> bool:
	for i: int in 9:
		if event.is_action_pressed("slot_%d" % (i + 1)):
			choose_shape(Parts.shapes().keys()[i])
			return true
	if event is InputEventPanGesture:
		_scroll((event as InputEventPanGesture).delta.y)
	elif event.is_action_pressed("use"):
		_world.answer(click())
	elif event.is_action_pressed("remove"):
		_world.answer(remove())
	elif event.is_action_pressed("bigger", false) or event.is_action_pressed("size_up", true):
		resize(1)
	elif event.is_action_pressed("smaller", false) or event.is_action_pressed("size_down", true):
		resize(-1)
	elif event.is_action_pressed("next_side") and tool == Tool.WIRE:
		_port += 1
	elif event.is_action_pressed("next_side"):
		side = (side + 1) % 3
		changed.emit()
	elif event.is_action_pressed("grid"):
		var grids: Array = _rules["grids_m"]
		grid = grids[(grids.find(grid) + 1) % grids.size()]
		changed.emit()
	elif event.is_action_pressed("mirror"):
		_toggle_mirror()
	elif event.is_action_pressed("box_select"):
		set_tool(Tool.PLACE if tool == Tool.SELECT else Tool.SELECT)
	elif event.is_action_pressed("cut"):
		set_tool(Tool.PLACE if tool == Tool.CUT else Tool.CUT)
	elif event.is_action_pressed("fly"):
		_world.answer(_toggle_fly())
	else:
		return event.is_action("turn_y") or event.is_action("turn_x") or event.is_action("turn_z")
	return true


# A Mac's trackpad and Magic Mouse have no wheel. They send many small movements,
# so a few of them together count as one notch. Up is below zero.
func _scroll(amount: float) -> void:
	if _since_scroll > float(_rules["scroll_pause_s"]) or amount * _scrolled < 0.0:
		_scrolled = 0.0
	_since_scroll = 0.0
	_scrolled += amount
	if absf(_scrolled) >= float(_rules["scroll_per_step"]):
		resize(-1 if _scrolled > 0.0 else 1)
		_scrolled = 0.0


func _process(delta: float) -> void:
	_since_scroll += delta
	if not is_on or not _world.is_loaded:
		return
	if _world.player.is_flying and not _may_fly():
		_world.player.is_flying = false
	_turn_with_keys(delta)
	_since_check += delta
	aim()
	_show_plan()


## Looks where the player looks and plans what a click would do there.
func aim() -> void:
	var player: Player = _world.player
	_aim = player.tools.ray(player.eye_position(), -player.tools.global_basis.z, _rules["reach_m"])
	plan = []
	plan_gone = []
	if tool in [Tool.CABLE, Tool.WIRE]:
		_aim_cable()
		return
	if _aim.is_empty():
		problem = "Look at the ground or a part"
		return
	var target: Dictionary = aimed_part()
	is_at_bench = _is_above_bench(target)
	match tool:
		Tool.PRINT:
			_plan_print(target)
			return
		Tool.PICTURE:
			problem = why_not_picture(target)
			return
		Tool.PLACE:
			var part: Dictionary = draft.duplicate()
			part["rot"] = _turn
			part["pos"] = Vector3.ZERO
			var guide: Dictionary = _guide_for([part], target)
			part["rot"] = _turn_along(guide)
			if Parts.is_device(part) and Device.info_of(part["mat"]).get("mount", false):
				part["rot"] = _mounted(part["rot"], target)
			part["pos"] = _spot_for([part], target, guide)
			var on: int = _joint_under(target)
			if on > 0:
				part["on"] = on
			_plan_with_mirror([part])
		Tool.PASTE:
			var parts: Array[Dictionary] = []
			var guide: Dictionary = _guide_for(_copied, target)
			for part: Dictionary in _copied:
				parts.append(Parts.moved(part, Transform3D(Basis(_turn_along(guide)), Vector3.ZERO)))
			var move: Transform3D = Transform3D(Basis.IDENTITY, _spot_for(parts, target, guide))
			for i: int in parts.size():
				parts[i] = Parts.moved(parts[i], move)
				var on: int = _joint_under(target)
				if not parts[i].has("on") and on > 0:
					parts[i]["on"] = on
			_plan_with_mirror(parts)
		Tool.PAINT:
			if Parts.is_device(target):
				problem = OWN_LOOK
				return
			if not target.is_empty() and not _is_loose(target):
				var painted: Dictionary = target.duplicate()
				painted.erase("id")
				for key: String in ["mat", "color", "finish"]:
					painted[key] = draft[key]
				painted["cost"] = target["cost"]
				plan = [painted]
				plan_gone = [target["id"]]
		Tool.CUT:
			if Parts.is_device(target):
				problem = "Machines can't be cut"
				return
			if not target.is_empty() and not _is_loose(target):
				_plan_cut(target)
	_check_plan()


## Does what the ghost shows. Returns "" if it worked.
func click() -> String:
	aim()
	if tool == Tool.SELECT:
		return _click_select()
	if tool in [Tool.CABLE, Tool.WIRE]:
		return _click_cable()
	if _aim.is_empty():
		return problem
	if tool == Tool.PRINT:
		var answer: String = _world.ask("place_print", [_print["id"], _print_pos, _print_rot])
		if answer.is_empty():
			set_on(false)
			_world.hud.show_message(
				"It builds itself" if _world.state.is_creative else "Look at it and press E to put in materials"
			)
		return answer
	if tool == Tool.PICTURE:
		if problem.is_empty():
			_open_picture()
		return problem
	if plan.is_empty():
		return "Look at a part first"
	if not aimed_part().is_empty() and _world.state.builds.rigs.has(_world.state.builds.root_of(aimed_part()["id"])):
		if _is_loose(aimed_part()):
			return BuildHost.RUNNING
	if tool == Tool.PASTE and _is_loose(aimed_part()):
		return "That part is loose"
	return _world.ask("build", [plan_gone, plan])


## Removes the part the player looks at, or everything that's selected.
func remove() -> String:
	if tool in [Tool.CABLE, Tool.WIRE]:
		aim()
		if _cable_from > 0:
			_cable_from = 0
			return ""
		if _aimed_cable == 0:
			return "Look at a cable first"
		return _world.ask("cut_cable", [_aimed_cable])
	if not selected.is_empty():
		var ids: Array[int] = selected.duplicate()
		var reason: String = _world.ask("build", [ids, []])
		if reason.is_empty():
			_forget_selection()
		return reason
	aim()
	var target: Dictionary = aimed_part()
	if target.is_empty():
		return "Look at a part first"
	var gone: Array[int] = [target["id"]]
	if is_mirrored() and not _is_loose(target):
		var twin: Dictionary = Parts.mirrored(target, _mirror["axis"], _mirror["at"])
		for id: int in _world.state.builds.parts_in(AABB(twin["pos"], Vector3.ZERO)):
			if id != target["id"] and Parts.is_same_place(twin, _world.state.builds.parts[id]):
				gone.append(id)
				break
	return _world.ask("build", [gone, []])


func resize(steps: int) -> void:
	if tool == Tool.SELECT:
		_select_height = maxf(_select_height + steps, 1.0)
		return
	if tool != Tool.PLACE and tool != Tool.CUT:
		return
	var step: float = step_now() if grid > 0.0 else 0.05
	var size: Vector3 = draft["size"]
	# To the next full step, so sizes stay round. The nudge is for steps that
	# aren't exact on a computer.
	var next: float = (
		floorf(size[side] / step + 0.001) + 1.0 if steps > 0 else ceilf(size[side] / step - 0.001) - 1.0
	) * step
	# One step at least, but what starts thinner, like a blade, can stay so.
	var smallest: float = minf(clampf(step, _rules["smallest_m"], 0.05), size[side])
	var largest: float = _rules["largest_m"]
	if Parts.is_device(draft):
		var limits: Array[Vector3] = Parts.device_limits(draft["mat"])
		smallest = limits[0][side]
		largest = limits[1][side]
	size[side] = snappedf(clampf(next, smallest, largest), 0.001)
	draft["size"] = size
	draft.erase("cuts")
	draft.erase("mesh")
	changed.emit()


## Turns the ghost around one of the world's axes.
func turn(axis: Vector3, degrees: float) -> void:
	_turn = (Quaternion(axis, deg_to_rad(degrees)) * _turn).normalized()
	if turn_step == 90.0 and is_equal_approx(fmod(absf(degrees), 90.0), 0.0) and _is_lined_up(Basis.IDENTITY, Basis(_turn)):
		_turn = _to_quarters(_turn)
	changed.emit()


## How far each press of a turning key turns. Going back to quarter turns also
## puts the ghost straight again.
func set_turn_step(degrees: float) -> void:
	turn_step = degrees
	if degrees == 90.0:
		_turn = _to_quarters(_turn)
	changed.emit()


# The nearest rotation made of only quarter turns, without any rounding left.
func _to_quarters(turned: Quaternion) -> Quaternion:
	var basis: Basis = Basis(turned)
	var x: Vector3 = Vector3.ZERO
	var long: int = basis.x.abs().max_axis_index()
	x[long] = signf(basis.x[long])
	var y: Vector3 = Vector3.ZERO
	var rest: Vector3 = basis.y.abs()
	rest[long] = -1.0
	y[rest.max_axis_index()] = signf(basis.y[rest.max_axis_index()])
	return Basis(x, y, x.cross(y)).get_rotation_quaternion()


## Copies the selected parts, or the one the player looks at.
func copy() -> void:
	var parts: Array[Dictionary] = []
	for id: int in selected:
		if _world.state.builds.parts.has(id):
			parts.append(_world.state.builds.parts[id])
	if parts.is_empty():
		aim()
		var target: Dictionary = aimed_part()
		if target.is_empty():
			_world.hud.show_message("Look at a part, or select some first")
			return
		# One part becomes the next thing to place, ready to be changed.
		tool = Tool.PLACE
		if Parts.is_device(target) and not Parts.is_device(draft):
			_before_machine = draft
		draft = target.duplicate()
		for key: String in ["id", "pos", "rot", "cost", "on"]:
			draft.erase(key)
		_turn = target["rot"]
		_world.hud.show_message("Copied")
		changed.emit()
		return
	var box: AABB = _box_around(parts)
	var middle: Vector3 = box.get_center()
	_copied = []
	# What's on a joint that comes along stays on it: -1 is the first part.
	var places: Dictionary[int, int] = {}
	for i: int in parts.size():
		places[parts[i]["id"]] = -i - 1
	for part: Dictionary in parts:
		var copied: Dictionary = part.duplicate()
		copied.erase("id")
		copied["pos"] = part["pos"] - middle
		copied.erase("on")
		if places.has(part.get("on", 0)):
			copied["on"] = places[part["on"]]
		_copied.append(copied)
	_turn = Quaternion.IDENTITY
	_world.hud.show_message("Copied %d parts" % parts.size())
	_forget_selection()
	set_tool(Tool.PASTE)


## Parts nearest to a click, the way a box select would take them.
func select_between(from: Vector3, to: Vector3) -> void:
	var box: AABB = _select_box(from, to)
	selected = []
	for id: int in _world.state.builds.parts_in(box):
		if box.has_point(_world.state.builds.parts[id]["pos"]):
			selected.append(id)
	_show_selected()
	changed.emit()


# --- Working out the place ---


# Where the middle of these parts goes, so that they sit against what the player
# looks at and lock in with the grid and the parts beside them. The parts are
# placed around zero.
func _spot_for(parts: Array[Dictionary], target: Dictionary, guide: Dictionary) -> Vector3:
	var at: Vector3 = _aim["position"]
	var normal: Vector3 = _aim["normal"]
	var frame: Basis = Basis.IDENTITY if guide.is_empty() else Basis(guide["rot"])
	if target.is_empty():
		# The ground is never quite flat, so build as if it were.
		var side_of: Vector3 = frame.inverse() * normal
		var facing: int = Vector3.AXIS_Y if normal.y > 0.5 else side_of.abs().max_axis_index()
		normal = Vector3.UP if normal.y > 0.5 else frame[facing] * signf(side_of[facing])
	var local_normal: Vector3 = frame.inverse() * normal
	var axis: int = local_normal.abs().max_axis_index()
	var is_flat: bool = absf(local_normal[axis]) > 0.999
	if is_flat:
		normal = frame[axis] * signf(local_normal[axis])

	var low: Vector3 = Vector3.INF
	var high: Vector3 = -Vector3.INF
	var depth: float = INF
	for part: Dictionary in parts:
		var place: Transform3D = Transform3D(Basis(part["rot"]), part.get("pos", Vector3.ZERO))
		for corner: Vector3 in place * PartShape.of(part).corners():
			depth = minf(depth, corner.dot(normal))
			var seen: Vector3 = frame.inverse() * corner
			low = low.min(seen)
			high = high.max(seen)
	var spot: Vector3 = at - normal * depth
	_grid_frame = frame
	_grid_axis = axis
	_grid_at = at
	if step_now() <= 0.0:
		return spot

	# From here on everything is seen from what it's built against.
	var from: Vector3 = frame.inverse() * spot + low
	var wanted: Vector3 = from
	var size: Vector3 = high - low
	var origin: Vector3 = Vector3.ZERO if guide.is_empty() else _box_in(frame, guide).position
	var near: Array[AABB] = []
	if tool != Tool.CUT:
		near = _boxes_beside(frame, AABB(from, size), guide)
	# What a joint moves is lined up with the middle of the joint, so that karts and
	# doors are never lopsided. Machines also like the middle of what they're on.
	var middle: Vector3 = Vector3.INF
	if not guide.is_empty() and tool != Tool.CUT:
		if Parts.is_joint(guide):
			origin = _box_in(frame, guide).get_center() - size * 0.5
			near.erase(_box_in(frame, guide))
		elif parts.size() == 1 and (
			Parts.is_device(parts[0]) or (is_at_bench and guide.get("mat", "") != "design_bench")
		):
			middle = _box_in(frame, guide).get_center() - size * 0.5
	for i: int in 3:
		if i == axis:
			continue
		# On something as thin as a grip, only the middle makes sense.
		var is_thin: bool = is_at_bench and middle != Vector3.INF and (
			_box_in(frame, guide).size[i] <= step_now() * 2.0 + 0.001
		)
		if is_thin and absf(middle[i] - from[i]) <= 0.1:
			from[i] = middle[i]
		else:
			from[i] = _lock(from[i], size, i, origin[i], near, middle[i])
	if not is_flat:
		# On a slope, follow the surface to the new place.
		from[axis] -= (from - wanted).dot(local_normal) / local_normal[axis]
	elif target.is_empty():
		from[axis] = _lock_to_ground(from, size, axis, local_normal[axis], origin[axis], near)
	_grid_at = frame * from
	return frame * (from - low)


# The best place for one side of something this long: on a grid line, or level
# with an edge of a part beside it, whichever is nearest. Edges count for more.
func _lock(
	from: float, whole: Vector3, axis: int, origin: float, near: Array[AABB], middle: float = INF
) -> float:
	var size: float = whole[axis]
	var magnet: float = minf(_rules["magnet_m"], maxf(step_now(), 0.1))
	var best: float = snappedf(from - origin, step_now()) + origin
	var best_cost: float = absf(best - from) + _notch(best, whole, axis, near)
	if absf(middle - from) <= magnet and absf(middle - from) * float(_rules["edge_pull"]) < best_cost:
		best = middle
		best_cost = absf(middle - from) * float(_rules["edge_pull"])
	for box: AABB in near:
		for spot: float in [
			box.position[axis], box.end[axis] - size, box.end[axis], box.position[axis] - size,
		]:
			var cost: float = absf(spot - from) * float(_rules["edge_pull"]) + _notch(spot, whole, axis, near)
			if absf(spot - from) <= magnet and cost < best_cost - 0.0001:
				best = spot
				best_cost = cost
	return best


# Where two walls meet, both should reach the outside of the corner. If one only
# touches the other's side, that leaves a notch, or a room that's a wall's
# thickness too long. So touching like that counts as further away.
func _notch(from: float, whole: Vector3, axis: int, near: Array[AABB]) -> float:
	for box: AABB in near:
		if (
			(_is_wall(whole, axis) or _is_wall(box.size, axis))
			and (absf(from - box.end[axis]) < 0.001 or absf(from + whole[axis] - box.position[axis]) < 0.001)
		):
			return _rules["magnet_m"]
	return 0.0


# True for something flat that's thin this way, but not for a post.
func _is_wall(size: Vector3, axis: int) -> bool:
	var others: Vector3 = size
	others[axis] = INF
	return size[axis] < float(_rules["thin_m"]) and others[others.min_axis_index()] >= 0.5


# On the ground, stand level with the part beside it. If there is none, go down
# to the next grid step, which surely touches the ground.
func _lock_to_ground(
	from: Vector3, size: Vector3, axis: int, facing: float, origin: float, near: Array[AABB]
) -> float:
	var best: float = INF
	if facing > 0.0:
		var here: AABB = AABB(from, size).grow(0.01)
		here.position[axis] -= float(_rules["level_m"])
		here.size[axis] += 2.0 * float(_rules["level_m"])
		for box: AABB in near:
			if here.intersects(box) and absf(box.position[axis] - from[axis]) < absf(best - from[axis]):
				best = box.position[axis]
	if absf(best - from[axis]) <= float(_rules["level_m"]):
		return best
	if facing > 0.0:
		return floorf((from[axis] - origin) / step_now() + 0.01) * step_now() + origin
	return ceilf((from[axis] + size[axis] - origin) / step_now() - 0.01) * step_now() - size[axis] + origin


# The parts beside this box that are turned the same way, seen from the frame.
func _boxes_beside(frame: Basis, area: AABB, guide: Dictionary) -> Array[AABB]:
	var result: Array[AABB] = []
	if guide.is_empty():
		return result
	area = area.grow(_rules["magnet_m"])
	area.position.y -= _rules["level_m"]
	area.size.y += 2.0 * float(_rules["level_m"])
	for id: int in _world.state.builds.parts_in(Transform3D(frame, Vector3.ZERO) * area):
		var part: Dictionary = _world.state.builds.parts[id]
		# A kart lines up with itself, not with the stand it's on.
		if id == int(guide.get("on", 0)) or not _is_lined_up(frame, Basis(part["rot"])):
			continue
		var box: AABB = _box_in(frame, part)
		if box.get_longest_axis_size() >= (0.04 if is_at_bench else 0.5) and box.intersects(area):
			result.append(box)
	return result


func _box_in(frame: Basis, part: Dictionary) -> AABB:
	return Transform3D(frame.inverse() * Basis(part["rot"]), frame.inverse() * Vector3(part["pos"])) * PartShape.of(part).box


# True if two things only differ by quarter turns.
func _is_lined_up(a: Basis, b: Basis) -> bool:
	var turned: Basis = a.inverse() * b
	for i: int in 3:
		if absf(turned[i][turned[i].abs().max_axis_index()]) < 0.9999:
			return false
	return true


# The part that sets the grid: the one looked at, or else the nearest beside
# where these parts would stand. {} on open ground.
func _guide_for(parts: Array[Dictionary], target: Dictionary) -> Dictionary:
	if not target.is_empty():
		return target
	var at: Vector3 = _aim["position"]
	var area: AABB = Parts.bounds(parts[0])
	for part: Dictionary in parts:
		area = area.merge(Parts.bounds(part))
	area.position = at - area.size * 0.5
	var best: Dictionary = {}
	var least: float = INF
	for id: int in _world.state.builds.parts_in(area.grow(_rules["magnet_m"])):
		var part: Dictionary = _world.state.builds.parts[id]
		var box: AABB = Parts.bounds(part)
		var distance: float = at.distance_to(at.clamp(box.position, box.end))
		# Only something that stands straight, and isn't just a small ornament.
		if box.get_longest_axis_size() >= 0.5 and _is_upright(Basis(part["rot"])) and distance < least:
			least = distance
			best = part
	return best


func _is_upright(turned: Basis) -> bool:
	for i: int in 3:
		if absf(turned[i].y) > 0.9999:
			return true
	return false


# With turns locked to quarters, things also turn along with what they're built
# against. A copied part that has its own angle keeps it.
func _turn_along(guide: Dictionary) -> Quaternion:
	if turn_step != 90.0 or guide.is_empty() or not _is_lined_up(Basis.IDENTITY, Basis(_turn)):
		return _turn
	var turned: Basis = Basis(guide["rot"])
	if not _is_upright(turned):
		return _turn
	for i: int in 3:
		if absf(turned[i].y) < 0.01:
			var angle: float = atan2(-turned[i].z, turned[i].x)
			return (Quaternion(Vector3.UP, angle - snappedf(angle, PI / 2.0)) * _turn).normalized()
	return _turn


# A hole goes right through if it's deep enough. If not, it starts at the surface.
func _plan_cut(target: Dictionary) -> void:
	var hole: Dictionary = draft.duplicate()
	var turned: Quaternion = _turn_along(target)
	hole["rot"] = turned
	hole["pos"] = Vector3.ZERO
	var frame: Basis = Basis(target["rot"])
	var normal: Vector3 = _aim["normal"]
	var spot: Vector3 = _spot_for([hole], target, target)
	var half: float = 0.0
	var thick: float = 0.0
	for corner: Vector3 in Transform3D(Basis(turned), Vector3.ZERO) * PartShape.of(hole).corners():
		half = maxf(half, absf(corner.dot(normal)))
	for corner: Vector3 in Transform3D(frame, Vector3.ZERO) * PartShape.of(target).corners():
		thick = maxf(thick, absf(corner.dot(normal)))
	if half >= thick - 0.001:
		hole["pos"] = spot - normal * (spot - Vector3(target["pos"])).dot(normal)
	else:
		hole["pos"] = spot - normal * (half * 2.0 - 0.002)
	var back: Transform3D = Parts.place_of(target).affine_inverse()
	var cut: Dictionary = {
		"shape": hole["shape"], "size": hole["size"], "pos": back * Vector3(hole["pos"]),
		"rot": (Quaternion(target["rot"]).inverse() * turned).normalized(),
	}
	if half >= thick - 0.001:
		# A little longer, so that no thin skin is left on either side.
		var size: Vector3 = cut["size"]
		var long: int = (Basis(turned).inverse() * normal).abs().max_axis_index()
		size[long] = minf(size[long] + 0.02, _rules["largest_m"])
		cut["size"] = size
	if hole.has("points"):
		cut["points"] = hole["points"]
	var carved: Dictionary = target.duplicate()
	carved.erase("id")
	carved["cuts"] = target.get("cuts", []) + [cut]
	plan = [carved]
	plan_gone = [target["id"]]
	hole["cost"] = 0
	_shown_hole = hole


# Where the blueprint would stand. Its outer box locks in like one big block.
func _plan_print(target: Dictionary) -> void:
	var guide: Dictionary = _guide_for([_print_box], target)
	_print_rot = _turn_along(guide)
	var box: Dictionary = _print_box.duplicate()
	box["rot"] = _print_rot
	_print_pos = _spot_for([box], target, guide)
	if _since_check < CHECK_SECONDS * 2.0:
		return
	_since_check = 0.0
	problem = _world.why_not_build_at(Transform3D(Basis(_print_rot), _print_pos) * PartShape.of(_print_box).box)
	# Checking what touches what takes too long for something large. The Host does
	# it when it's placed.
	if problem.is_empty() and _print["parts"].size() <= 150:
		var tried: Array[Dictionary] = Library.placed(_print, _print_pos, _print_rot)
		for i: int in tried.size():
			tried[i]["id"] = Builds.TRIAL_ID - i
			if int(tried[i].get("on", 0)) < 0:
				tried[i]["on"] = Builds.TRIAL_ID + 1 + int(tried[i]["on"])
		if not _world.builds.link(tried, {})["is_held"]:
			problem = BuildHost.NOT_HELD


## Why a picture can't go where the player looks, or "".
func why_not_picture(target: Dictionary) -> String:
	if target.is_empty():
		return "Look at a flat side of a part"
	if Parts.is_device(target):
		return OWN_LOOK
	if _is_loose(target):
		return "That part is loose"
	if not picture_side(target)["is_large"]:
		return "That side is too small for a picture"
	return _world.why_not_build_at(Parts.bounds(target))


## The flat side that the player looks at: {"face", "depth", "up", "size",
## "is_large"}, seen from the part.
func picture_side(target: Dictionary) -> Dictionary:
	var place: Transform3D = Parts.place_of(target)
	var face: Vector3 = (place.basis.inverse() * Vector3(_aim["normal"])).normalized()
	var depth: float = (place.affine_inverse() * Vector3(_aim["position"])).dot(face)
	# The top of the picture points up, or on a floor, away from the player.
	var wanted: Vector3 = Vector3.UP
	if absf(_aim["normal"].y) > 0.9:
		wanted = -_world.player.global_basis.z * signf(_aim["normal"].y)
	var local: Vector3 = place.basis.inverse() * wanted
	var up: Vector3 = Vector3.ZERO
	for axis: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
		var flat: Vector3 = axis.slide(face)
		if flat.length() > 0.3 and flat.normalized().dot(local) > up.dot(local) + 0.001:
			up = flat.normalized()
	var tris: PackedVector3Array = Pictures.face_tris(target, face, depth)
	if up == Vector3.ZERO or tris.is_empty():
		return {"is_large": false}
	var size: Vector2 = Pictures.frame_of(tris, face, up)["size"]
	return {
		"face": face, "depth": depth, "up": up, "size": size,
		"is_large": minf(size.x, size.y) >= float(ItemDesign.rules()["pictures"]["smallest_face_m"]) - 0.001,
	}


func _open_picture() -> void:
	var target: Dictionary = aimed_part()
	_world.paint_screen.start(target, picture_side(target))


func _plan_with_mirror(parts: Array[Dictionary]) -> void:
	# Where each part and its twin end up in the plan.
	var own: Array[int] = []
	var twins: Array[int] = []
	for part: Dictionary in parts:
		part["cost"] = Parts.cost_of(part)
		plan.append(part)
		own.append(plan.size())
		twins.append(plan.size())
		if is_mirrored():
			var twin: Dictionary = Parts.mirrored(part, _mirror["axis"], _mirror["at"])
			if not Parts.is_same_place(twin, part):
				plan.append(twin)
				twins[-1] = plan.size()
	for i: int in parts.size():
		var on: int = parts[i].get("on", 0)
		if on < 0:
			if twins[i] != own[i]:
				plan[twins[i] - 1]["on"] = -twins[-on - 1]
			parts[i]["on"] = -own[-on - 1]


# Hinges, buttons and the like stand on whatever they're put on, also sideways.
func _mounted(turned: Quaternion, target: Dictionary) -> Quaternion:
	var normal: Vector3 = _aim["normal"]
	if target.is_empty() and normal.y > 0.5:
		return turned
	if absf(normal.y) > 0.01:
		return Parts.mounted(normal, turned)
	# The wall itself says which way to turn, and a hinge is upright there, as for
	# a door.
	var spin: float = PI / 2.0 if draft["mat"] == "hinge" else 0.0
	return Parts.mounted(normal, (Quaternion(Vector3.UP, spin) * _turn).normalized())


# The joint that something put here would be on, or 0. A joint's orange side
# moves, and the rest of it belongs to what it stands on.
func _joint_under(target: Dictionary) -> int:
	if target.is_empty():
		return 0
	if Parts.is_joint(target):
		var spot: Vector3 = Parts.place_of(target).affine_inverse() * Vector3(_aim["position"])
		if spot.y > 0.0:
			return target["id"]
	return target.get("on", 0)


# Finding out what touches what takes a moment, so it runs a few times a second.
func _check_plan() -> void:
	if _since_check < CHECK_SECONDS:
		return
	_since_check = 0.0
	problem = ""
	if plan.is_empty():
		return
	for part: Dictionary in plan:
		problem = _world.why_not_build_at(Parts.bounds(part))
		if not problem.is_empty():
			return
	var bag: Inventory = _world.state.player(GameWorld.LOCAL_PLAYER).inventory
	var costs: Dictionary[String, int] = plan_costs()
	for id: String in costs:
		if tool != Tool.CUT and not _world.state.is_creative and bag.count_of(id) < costs[id]:
			problem = BuildHost.NO_MATERIALS % [costs[id] - bag.count_of(id), Items.name_of(id).to_lower()]
			return
	if tool == Tool.PLACE or tool == Tool.PASTE:
		var tried: Array = []
		for i: int in plan.size():
			tried.append(plan[i].duplicate())
			tried[i]["id"] = Builds.TRIAL_ID - i
			if int(tried[i].get("on", 0)) < 0:
				tried[i]["on"] = Builds.TRIAL_ID + 1 + int(tried[i]["on"])
		if not _world.builds.link(tried, {})["is_held"]:
			problem = BuildHost.NOT_HELD


# --- Keys ---


func _turn_with_keys(delta: float) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META):
		_turning = ""
		return
	_hold_seconds -= delta
	var way: float = -1.0 if Input.is_action_pressed("sprint") else 1.0
	var axes: Dictionary[String, Vector3] = {
		"turn_y": Vector3.UP, "turn_x": Vector3.RIGHT, "turn_z": Vector3.BACK,
	}
	for action: String in axes:
		if Input.is_action_just_pressed(action):
			_turning = action
		elif _turning != action:
			continue
		if not Input.is_action_pressed(action):
			_turning = ""
			continue
		if turn_step <= 0.0:
			turn(axes[action], way * float(_rules["free_turn_deg_per_s"]) * delta)
		elif Input.is_action_just_pressed(action):
			turn(axes[action], way * turn_step)
			_hold_seconds = 0.4
		elif _hold_seconds <= 0.0:
			turn(axes[action], way * turn_step)
			_hold_seconds = _rules["turn_repeat_s"]


func _toggle_fly() -> String:
	if _world.player.is_flying:
		_world.player.is_flying = false
	elif _may_fly():
		_world.player.is_flying = true
	else:
		return "You can only fly on a plot where you may build"
	return ""


func _may_fly() -> bool:
	if _world.state.is_creative:
		return true
	var chunk: Vector2i = _world.gen.chunk_at(_world.player.position)
	var land: Land = _world.state.land
	return land.chunks.has(chunk) and land.level_of(_world.state.my_id, chunk) >= Land.Level.BUILDER


# The mirror stands where the player looks, straight across their view.
func _toggle_mirror() -> void:
	if is_mirrored():
		_mirror = {}
	elif not _aim.is_empty():
		var way: Vector3 = _world.player.global_basis.x.abs()
		var axis: int = 0 if way.x > way.z else 2
		var at: float = _aim["position"][axis]
		_mirror = {"axis": axis, "at": snappedf(at, maxf(grid, 0.05) / 2.0)}
	changed.emit()


func _click_select() -> String:
	if _aim.is_empty():
		return problem
	var target: Dictionary = aimed_part()
	if _select_from == Vector3.INF:
		_select_from = _aim["position"]
		return ""
	var from: Vector3 = _select_from
	_select_from = Vector3.INF
	if from.distance_to(_aim["position"]) < 0.3 and not target.is_empty():
		selected = [target["id"]]
		_show_selected()
		changed.emit()
	else:
		select_between(from, _aim["position"])
	if selected.is_empty():
		return "There are no parts in there"
	return ""


func _marks() -> Array[MeshInstance3D]:
	return [_ghost, _side_mark, _mirror_mark, _box_mark, _chosen_mark, _cable_mark, _grid_mark]


# Which machine a cable would go to, or which cable is in view.
func _aim_cable() -> void:
	var player: Player = _world.player
	var builds_now: BuildState = _world.state.builds
	var way: Vector3 = -player.tools.global_basis.z
	var target: Dictionary = aimed_part()
	problem = ""
	_aimed_cable = 0
	if _cable_from == 0:
		var reach: float = _rules["reach_m"]
		if not _aim.is_empty():
			reach = player.eye_position().distance_to(_aim["position"])
		_aimed_cable = _world.machines.cable_in_view(player.eye_position(), way, reach)
	if not builds_now.devices.has(_cable_from):
		_cable_from = 0
	if _cable_from == 0 or not Parts.is_device(target) or target["id"] == _cable_from:
		return
	if not builds_now.devices.has(target["id"]):
		return
	if tool == Tool.WIRE and builds_now.devices[target["id"]].inputs().is_empty():
		problem = "Nothing can be led into that"
		return
	if tool == Tool.CABLE and not builds_now.devices[target["id"]].has_plug():
		problem = BuildHost.NO_PLUG
		return
	var wire: int = cable_wire()
	var have: int = _world.state.player(GameWorld.LOCAL_PLAYER).inventory.count_of(BuildHost.WIRE)
	if wire > have and not _world.state.is_creative:
		problem = BuildHost.NO_MATERIALS % [wire - have, Items.name_of(BuildHost.WIRE).to_lower()]


## The copper wire that the cable being laid needs, or 0.
func cable_wire() -> int:
	var from: Dictionary = _world.state.builds.part_now(_cable_from)
	var target: Dictionary = aimed_part()
	if tool not in [Tool.CABLE, Tool.WIRE] or from.is_empty() or not Parts.is_device(target) or target["id"] == _cable_from:
		return 0
	return BuildHost.signal_wire(from, target) if tool == Tool.WIRE else BuildHost.cable_wire(from, target)


## The input that a signal wire would go into, or "". Free ones come first.
func aimed_port() -> String:
	var target: Dictionary = aimed_part()
	var devices: Dictionary[int, Device] = _world.state.builds.devices
	if tool != Tool.WIRE or target.is_empty() or not devices.has(target["id"]):
		return ""
	var free: Array = []
	var taken: Array = []
	for port: String in devices[target["id"]].inputs():
		var is_taken: bool = _world.state.builds.cables_at(target["id"]).any(func(number: int) -> bool:
			var cable: Dictionary = _world.state.builds.cables[number]
			return cable["b"] == target["id"] and cable.get("port", "") == port
		)
		(taken if is_taken else free).append(port)
	var ports: Array = free if not free.is_empty() else taken
	return ports[_port % ports.size()] if not ports.is_empty() else ""


## True while the first end of a cable is chosen.
func is_laying_cable() -> bool:
	return _cable_from > 0


func _click_cable() -> String:
	var target: Dictionary = aimed_part()
	if not Parts.is_device(target) or not _world.state.builds.devices.has(target["id"]):
		return "Look at a machine first"
	var device: Device = _world.state.builds.devices[target["id"]]
	if tool == Tool.CABLE and not device.has_plug():
		return BuildHost.NO_PLUG
	if tool == Tool.WIRE and _cable_from == 0 and not device.has_output():
		return "That gives no signal. Start at a lever, a sensor or a logic part"
	if _cable_from == 0:
		_cable_from = target["id"]
		return ""
	if _cable_from == target["id"]:
		_cable_from = 0
		return ""
	if tool == Tool.WIRE and aimed_port().is_empty():
		return "Nothing can be led into that"
	var reason: String = _world.ask("wire", [_cable_from, target["id"], aimed_port()]) if tool == Tool.WIRE else (
		_world.ask("cable", [_cable_from, target["id"]])
	)
	if reason.is_empty():
		_cable_from = 0
	return reason


func _show_cable() -> void:
	var from: Dictionary = _world.state.builds.part_now(_cable_from)
	_cable_mark.visible = tool == Tool.CABLE and (not from.is_empty() or _aimed_cable > 0)
	if not _cable_mark.visible:
		return
	var points: PackedVector3Array
	if from.is_empty():
		points = _world.machines.path_of(_aimed_cable)
	else:
		var target: Dictionary = aimed_part()
		var end: Vector3 = _world.player.eye_position() - _world.player.tools.global_basis.z * 3.0
		if Parts.is_device(target):
			end = MachineView.plug_of(target)
		elif not _aim.is_empty():
			end = _aim["position"]
		points = MachineView.cable_path(MachineView.plug_of(from), end)
	if points.is_empty() or points[0].distance_to(points[-1]) < 0.05:
		_cable_mark.hide()
		return
	_cable_mark.position = points[0]
	_cable_mark.mesh = MachineView.cable_mesh(points)
	(_cable_mark.material_override as StandardMaterial3D).albedo_color = (
		BAD if not problem.is_empty() else (HOLE if from.is_empty() else GOOD)
	)


func _select_box(from: Vector3, to: Vector3) -> AABB:
	var box: AABB = AABB(from, Vector3.ZERO).expand(to).grow(0.05)
	box.size.y = maxf(box.size.y, _select_height)
	return box


func _forget_selection() -> void:
	selected = []
	_select_from = Vector3.INF
	_show_selected()
	changed.emit()


func _on_built(removed: Array, _added: Array) -> void:
	var count: int = selected.size()
	for part: Dictionary in removed:
		selected.erase(part["id"])
	if selected.size() != count:
		_show_selected()


# --- What it looks like ---


func _show_print() -> void:
	for mark: MeshInstance3D in [_side_mark, _mirror_mark, _box_mark]:
		mark.hide()
	_ghost.visible = not _aim.is_empty()
	if _shown_print != _print["id"]:
		_shown_print = _print["id"]
		_shown = []
		_ghost.mesh = PartMeshes.to_mesh(PartMeshes.join(_print["parts"], Vector3.ZERO))
	_ghost.transform = Transform3D(Basis(_print_rot), _print_pos)
	(_ghost.material_override as StandardMaterial3D).albedo_color = BAD if not problem.is_empty() else GOOD


# A patch of grid lines around the ghost, lying on what the player looks at.
func _show_grid() -> void:
	_grid_mark.visible = grid > 0.0 and not plan.is_empty() and tool in [Tool.PLACE, Tool.PASTE, Tool.CUT]
	if not _grid_mark.visible:
		return
	# Finer lines than this would only be a blur.
	var step: float = maxf(grid, 0.25)
	if _grid_shown != step:
		_grid_shown = step
		var surface: SurfaceTool = SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_LINES)
		var reach: float = _rules["grid_shown_m"]
		var count: int = roundi(reach / step)
		for i: int in range(-count, count + 1):
			for k: int in range(-count, count):
				for ends: Array in [
					[Vector2(i, k), Vector2(i, k + 1)], [Vector2(k, i), Vector2(k + 1, i)],
				]:
					for end: Vector2 in ends:
						var fade: float = clampf(1.0 - end.length() / count, 0.0, 1.0)
						surface.set_color(Color(1, 1, 1, fade))
						surface.add_vertex(Vector3(end.x, 0.0, end.y) * step)
		_grid_mark.mesh = surface.commit()
	var up: Vector3 = _grid_frame[_grid_axis]
	var side_way: Vector3 = _grid_frame[(_grid_axis + 1) % 3]
	_grid_mark.basis = Basis(side_way, up, side_way.cross(up))
	var surface_at: Vector3 = _aim["position"]
	var toward: Vector3 = up * signf(up.dot(_aim["normal"]))
	_grid_mark.position = _grid_at + up * (surface_at - _grid_at).dot(up) + toward * 0.03


func _show_plan() -> void:
	_show_grid()
	_show_cable()
	_ghost.basis = Basis.IDENTITY
	if tool == Tool.PRINT:
		_show_print()
		return
	_shown_print = ""
	var is_cut: bool = tool == Tool.CUT and not plan.is_empty()
	var ghosts: Array = [_shown_hole] if is_cut else plan
	_ghost.visible = not ghosts.is_empty() and tool != Tool.PAINT
	_side_mark.visible = _ghost.visible and tool != Tool.PASTE
	if _ghost.visible:
		var origin: Vector3 = ghosts[0]["pos"]
		_ghost.position = origin
		# Only a new mesh if more than the place changed.
		var look: Array = []
		for part: Dictionary in ghosts:
			look.append([
				part["shape"], part["mat"], part["size"], part["rot"], part["pos"] - origin, part.get("points"),
				part.get("mesh", PackedVector3Array()).size(),
			])
		if look != _shown:
			_shown = look
			_ghost.mesh = PartMeshes.to_mesh(PartMeshes.join(ghosts, origin))
		(_ghost.material_override as StandardMaterial3D).albedo_color = (
			BAD if not problem.is_empty() else (HOLE if is_cut else GOOD)
		)
	if _side_mark.visible:
		var size: Vector3 = draft["size"]
		var mark: Vector3 = size * 0.5 + Vector3.ONE * 0.02
		mark[side] = 0.03
		(_side_mark.mesh as BoxMesh).size = mark
		var offset: Vector3 = Vector3.ZERO
		offset[side] = size[side] / 2.0 + 0.03
		_side_mark.basis = Basis(ghosts[0]["rot"])
		_side_mark.position = ghosts[0]["pos"] + _side_mark.basis * offset
	_mirror_mark.visible = is_mirrored()
	if is_mirrored():
		var axis: int = _mirror["axis"]
		var sheet: Vector3 = Vector3(16, 10, 16)
		sheet[axis] = 0.02
		(_mirror_mark.mesh as BoxMesh).size = sheet
		_mirror_mark.position = _world.player.position
		_mirror_mark.position[axis] = _mirror["at"]
	_box_mark.visible = tool == Tool.SELECT and _select_from != Vector3.INF and not _aim.is_empty()
	if _box_mark.visible:
		var box: AABB = _select_box(_select_from, _aim["position"])
		(_box_mark.mesh as BoxMesh).size = box.size
		_box_mark.position = box.get_center()


func _show_selected() -> void:
	var parts: Array = []
	for id: int in selected:
		if _world.state.builds.parts.has(id):
			parts.append(_world.state.builds.parts[id])
	_chosen_mark.visible = not parts.is_empty()
	if not parts.is_empty():
		var origin: Vector3 = parts[0]["pos"]
		_chosen_mark.position = origin
		_chosen_mark.mesh = PartMeshes.to_mesh(PartMeshes.join(parts, origin))


func _box_around(parts: Array[Dictionary]) -> AABB:
	var box: AABB = Parts.bounds(parts[0])
	for part: Dictionary in parts:
		box = box.merge(Parts.bounds(part))
	return box


func _is_loose(part: Dictionary) -> bool:
	return not part.is_empty() and not _world.state.builds.parts.has(part["id"])


func _first_outline(shape: String) -> PackedVector2Array:
	if shape == "pull":
		return [Vector2(-0.5, -0.2), Vector2(0, -0.5), Vector2(0.5, -0.2), Vector2(0.3, 0.5), Vector2(-0.3, 0.5)]
	return [
		Vector2(0, -0.5), Vector2(0.3, -0.5), Vector2(0.5, 0.1), Vector2(0.35, 0.5), Vector2(0.28, 0.5),
		Vector2(0.4, 0.1), Vector2(0.24, -0.4), Vector2(0, -0.4),
	]


func _color_of(material: String) -> int:
	return Color.html(Items.materials()[material]["color"]).to_rgba32() >> 8


func _see_through(color: Color) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	material.emission_enabled = true
	material.emission = Color(color, 1.0) * 0.35
	material.grow = true
	material.grow_amount = 0.004
	return material
