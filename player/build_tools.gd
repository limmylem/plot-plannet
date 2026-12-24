class_name BuildTools
extends Node3D
## Build mode: works out what the player is about to build and shows it as a
## ghost. It only plans. The Host checks and does everything.

signal changed

enum Tool { PLACE, PAINT, CUT, SELECT, PASTE, CABLE }

const TOOL_NAMES: Array[String] = ["Place", "Paint", "Cut a hole", "Select", "Paste", "Power cable"]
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

var _world: GameWorld
var _rules: Dictionary
var _turn: Quaternion = Quaternion.IDENTITY
var _copied: Array[Dictionary] = []
var _outlines: Dictionary[String, PackedVector2Array] = {}
## The mirror: {"axis", "at"}, or {} if it's off.
var _mirror: Dictionary = {}
## What was being built with before a machine was chosen.
var _before_machine: Dictionary = {}
## The machine a new cable starts from, or 0.
var _cable_from: int = 0
## The cable that right mouse would take away, or 0.
var _aimed_cable: int = 0
var _select_from: Vector3 = Vector3.INF
var _select_height: float = SELECT_HEIGHT_M
var _aim: Dictionary = {}
var _ghost: MeshInstance3D = MeshInstance3D.new()
var _side_mark: MeshInstance3D = MeshInstance3D.new()
var _mirror_mark: MeshInstance3D = MeshInstance3D.new()
var _box_mark: MeshInstance3D = MeshInstance3D.new()
var _chosen_mark: MeshInstance3D = MeshInstance3D.new()
var _cable_mark: MeshInstance3D = MeshInstance3D.new()
var _shown: Array = []
var _shown_hole: Dictionary = {}
var _since_check: float = 0.0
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
	_side_mark.mesh = BoxMesh.new()
	_mirror_mark.mesh = BoxMesh.new()
	_box_mark.mesh = BoxMesh.new()
	world.state.builds.changed.connect(_on_built)


func set_on(turn_on: bool) -> void:
	is_on = turn_on
	tool = Tool.PLACE
	_forget_selection()
	_mirror = {}
	if not is_on:
		_world.player.is_flying = false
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


## Starts with the size this shape usually has.
func choose_shape(shape: String) -> void:
	_leave_machine()
	draft["shape"] = shape
	draft["size"] = DataFile.to_vector3(Parts.shapes()[shape]["size"])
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
	elif event.is_action_pressed("cable") and not (event as InputEventWithModifiers).ctrl_pressed:
		if not is_on:
			set_on(true)
		set_tool(Tool.PLACE if tool == Tool.CABLE else Tool.CABLE)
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
	if event.is_action_pressed("use"):
		_world.answer(click())
	elif event.is_action_pressed("remove"):
		_world.answer(remove())
	elif event.is_action_pressed("bigger", false):
		resize(1)
	elif event.is_action_pressed("smaller", false):
		resize(-1)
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


func _process(delta: float) -> void:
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
	if tool == Tool.CABLE:
		_aim_cable()
		return
	if _aim.is_empty():
		problem = "Look at the ground or a part"
		return
	var target: Dictionary = aimed_part()
	match tool:
		Tool.PLACE:
			var part: Dictionary = draft.duplicate()
			part["rot"] = _turn
			part["pos"] = _spot_for([part], target)
			_plan_with_mirror([part])
		Tool.PASTE:
			var parts: Array[Dictionary] = []
			for part: Dictionary in _copied:
				parts.append(Parts.moved(part, Transform3D(Basis(_turn), Vector3.ZERO)))
			var move: Transform3D = Transform3D(Basis.IDENTITY, _spot_for(parts, target))
			for i: int in parts.size():
				parts[i] = Parts.moved(parts[i], move)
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
	if tool == Tool.CABLE:
		return _click_cable()
	if _aim.is_empty():
		return problem
	if plan.is_empty():
		return "Look at a part first"
	if tool == Tool.PASTE and _is_loose(aimed_part()):
		return "That part is loose"
	return _world.ask("build", [plan_gone, plan])


## Removes the part the player looks at, or everything that's selected.
func remove() -> String:
	if tool == Tool.CABLE:
		aim()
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
	var step: float = maxf(grid, _rules["smallest_m"])
	var size: Vector3 = draft["size"]
	# To the next full step, so sizes stay round. The nudge is for steps that
	# aren't exact on a computer.
	var next: float = (
		floorf(size[side] / step + 0.001) + 1.0 if steps > 0 else ceilf(size[side] / step - 0.001) - 1.0
	) * step
	var smallest: float = _rules["smallest_m"]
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
	changed.emit()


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
		for key: String in ["id", "pos", "rot", "cost"]:
			draft.erase(key)
		_turn = target["rot"]
		_world.hud.show_message("Copied")
		changed.emit()
		return
	var box: AABB = _box_around(parts)
	var middle: Vector3 = box.get_center()
	_copied = []
	for part: Dictionary in parts:
		var copied: Dictionary = part.duplicate()
		copied.erase("id")
		copied["pos"] = part["pos"] - middle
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
# looks at and line up with the grid. The parts are placed around zero.
func _spot_for(parts: Array[Dictionary], target: Dictionary) -> Vector3:
	var at: Vector3 = _aim["position"]
	var normal: Vector3 = _aim["normal"]
	var frame: Basis = Basis.IDENTITY
	var origin: Vector3 = Vector3.ZERO
	if not target.is_empty():
		frame = Basis(target["rot"])
		origin = frame.inverse() * Vector3(target["pos"]) + PartShape.of(target).box.position
	elif normal.y > 0.5:
		normal = Vector3.UP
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
	if grid <= 0.0 or not is_flat:
		return spot
	# Line up the lowest corner with the grid, seen from what it's built against.
	var from: Vector3 = frame.inverse() * spot + low
	for i: int in 3:
		if i != axis:
			from[i] = snappedf(from[i] - origin[i], grid) + origin[i]
		elif target.is_empty():
			# On the ground, go down to the next step, so that it surely touches.
			from[i] = (
				floorf(from[i] / grid + 0.01) * grid if local_normal[i] > 0.0
				else ceilf((from[i] + high[i] - low[i]) / grid - 0.01) * grid - high[i] + low[i]
			)
	return frame * (from - low)


# A hole goes right through if it's deep enough. If not, it starts at the surface.
func _plan_cut(target: Dictionary) -> void:
	var hole: Dictionary = draft.duplicate()
	hole["rot"] = _turn
	hole["pos"] = Vector3.ZERO
	var frame: Basis = Basis(target["rot"])
	var normal: Vector3 = _aim["normal"]
	var spot: Vector3 = _spot_for([hole], target)
	var half: float = 0.0
	var thick: float = 0.0
	for corner: Vector3 in Transform3D(Basis(_turn), Vector3.ZERO) * PartShape.of(hole).corners():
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
		"rot": (Quaternion(target["rot"]).inverse() * _turn).normalized(),
	}
	if half >= thick - 0.001:
		# A little longer, so that no thin skin is left on either side.
		var size: Vector3 = cut["size"]
		var long: int = (Basis(_turn).inverse() * normal).abs().max_axis_index()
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


func _plan_with_mirror(parts: Array[Dictionary]) -> void:
	for part: Dictionary in parts:
		part["cost"] = Parts.cost_of(part)
		plan.append(part)
		if is_mirrored():
			var twin: Dictionary = Parts.mirrored(part, _mirror["axis"], _mirror["at"])
			if not Parts.is_same_place(twin, part):
				plan.append(twin)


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
		if tool != Tool.CUT and bag.count_of(id) < costs[id]:
			problem = BuildHost.NO_MATERIALS % [costs[id] - bag.count_of(id), Items.name_of(id).to_lower()]
			return
	if tool == Tool.PLACE or tool == Tool.PASTE:
		var tried: Array = []
		for i: int in plan.size():
			tried.append(plan[i].duplicate())
			tried[i]["id"] = Builds.TRIAL_ID - i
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
	return [_ghost, _side_mark, _mirror_mark, _box_mark, _chosen_mark, _cable_mark]


# Which machine a cable would go to, or which cable is in view.
func _aim_cable() -> void:
	var player: Player = _world.player
	var builds_now: BuildState = _world.state.builds
	var way: Vector3 = -player.tools.global_basis.z
	var target: Dictionary = aimed_part()
	problem = ""
	_aimed_cable = 0
	if not Parts.is_device(target):
		var reach: float = _rules["reach_m"]
		if not _aim.is_empty():
			reach = player.eye_position().distance_to(_aim["position"])
		_aimed_cable = _world.machines.cable_in_view(player.eye_position(), way, reach)
	if not builds_now.devices.has(_cable_from):
		_cable_from = 0
	if _cable_from == 0 or not Parts.is_device(target) or target["id"] == _cable_from:
		return
	if not builds_now.devices.has(target["id"]) or not builds_now.devices[target["id"]].has_plug():
		problem = BuildHost.NO_PLUG
		return
	var wire: int = cable_wire()
	var have: int = _world.state.player(GameWorld.LOCAL_PLAYER).inventory.count_of(BuildHost.WIRE)
	if wire > have:
		problem = BuildHost.NO_MATERIALS % [wire - have, Items.name_of(BuildHost.WIRE).to_lower()]


## The copper wire that the cable being laid needs, or 0.
func cable_wire() -> int:
	var from: Dictionary = _world.state.builds.part_now(_cable_from)
	var target: Dictionary = aimed_part()
	if tool != Tool.CABLE or from.is_empty() or not Parts.is_device(target) or target["id"] == _cable_from:
		return 0
	return BuildHost.cable_wire(from, target)


## True while the first end of a cable is chosen.
func is_laying_cable() -> bool:
	return _cable_from > 0


func _click_cable() -> String:
	var target: Dictionary = aimed_part()
	if not Parts.is_device(target) or not _world.state.builds.devices.has(target["id"]):
		return "Look at a machine first"
	if not _world.state.builds.devices[target["id"]].has_plug():
		return BuildHost.NO_PLUG
	if _cable_from == 0:
		_cable_from = target["id"]
		return ""
	if _cable_from == target["id"]:
		_cable_from = 0
		return ""
	var reason: String = _world.ask("cable", [_cable_from, target["id"]])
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


func _show_plan() -> void:
	_show_cable()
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
		_side_mark.basis = Basis(_turn)
		_side_mark.position = ghosts[0]["pos"] + Basis(_turn) * offset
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
