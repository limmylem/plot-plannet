class_name BuildHost
extends RefCounted
## The host's side of building. Placing, removing, painting, cutting and pasting
## are all the same thing: some parts go away and others appear, and either all
## of it happens or nothing does.

const WIRE: String = "copper_wire"
const NOT_HELD: String = "Not connected: it has to touch the ground or another part"
const NO_MATERIALS: String = "You need %d more %s"
const TOO_MANY: String = "This plot is full: %d parts is the most"
const IN_THE_WAY: String = "Someone is standing there"
const CHANGED: String = "That was changed since, so it can't be undone"
const NOT_EMPTY: String = "Empty the %s first"
const NO_PLUG: String = "Cables join machines that make, use or store power"
const RUNNING: String = "It's running. Put it back first, with E on what it's on"
const NO_SIGNAL: String = "That can't be joined with a signal wire"
const NOTHING_LEFT: String = "Nothing to %s"


## One thing a player did, and how to turn it back.
class Step:
	var removed: Array = []
	var added: Array = []
	## Cables that were taken away and laid, by number.
	var cut: Dictionary[int, Dictionary] = {}
	var laid: Dictionary[int, Dictionary] = {}
	## Loose sections that this made, with the ids of their parts.
	var fallen: Dictionary[int, Array] = {}


var _world: GameWorld
var _state: BuildState
var _host: Host
var _rules: Dictionary
var _undo: Dictionary[String, Array] = {}
var _redo: Dictionary[String, Array] = {}


func _init(world: GameWorld, host: Host) -> void:
	_world = world
	_host = host
	_state = world.state.builds
	_rules = Parts.rules()


## Takes these parts away and puts new ones in, as one step.
func build(player_id: String, remove: Array, add: Array) -> String:
	if remove.is_empty() and add.is_empty():
		return Host.NOT_POSSIBLE
	if remove.size() + add.size() > int(_rules["parts_per_request"]):
		return "That's too much at once: %d parts is the most" % _rules["parts_per_request"]
	var ids: Dictionary[int, bool] = {}
	for id: Variant in remove:
		if not id is int or ids.has(id):
			return Host.NOT_POSSIBLE
		ids[id] = true
	if add.is_empty() and not _state.parts.has(remove[0]):
		return _remove_loose(player_id, ids)
	var added: Array = []
	for raw: Variant in add:
		var part: Dictionary = Parts.clean(raw, _world)
		if part.is_empty():
			return Host.NOT_POSSIBLE
		added.append(part)
	for part: Dictionary in added:
		part["id"] = _state.new_id()
	if not _join(added, ids):
		return Host.NOT_POSSIBLE
	var step: Step = Step.new()
	return _finish(player_id, _do(player_id, ids, added, [], step), step)


# Finds the joint that each new part is on. Below zero means one that's new too:
# -1 is the first part in the list.
func _join(added: Array, gone: Dictionary[int, bool]) -> bool:
	var new_parts: Dictionary[int, Dictionary] = {}
	for part: Dictionary in added:
		new_parts[part["id"]] = part
	for part: Dictionary in added:
		var on: int = part.get("on", 0)
		if on < 0:
			if -on > added.size():
				return false
			part["on"] = added[-on - 1]["id"]
	for part: Dictionary in added:
		var on: int = part.get("on", 0)
		var steps: int = 0
		while on != 0:
			var joint: Dictionary = new_parts.get(on, {})
			if joint.is_empty() and not gone.has(on):
				joint = _state.parts.get(on, {})
			steps += 1
			if not Parts.is_joint(joint) or steps > int(Parts.moving()["most_deep"]):
				return false
			on = joint.get("on", 0)
	return true


func _finish(player_id: String, reason: String, step: Step) -> String:
	if reason.is_empty():
		_push(_undo, player_id, step)
		_redo.erase(player_id)
	return reason


## Joins two machines with a power cable, as one step.
func lay_cable(player_id: String, a: int, b: int) -> String:
	var ends: Array[Dictionary] = [_state.part_now(a), _state.part_now(b)]
	if a == b or ends[0].is_empty() or ends[1].is_empty():
		return Host.NOT_POSSIBLE
	for id: int in [a, b]:
		if not _state.devices.has(id) or not _state.devices[id].has_plug():
			return NO_PLUG
		if _state.cables_at(id).size() >= int(Device.rules()["cables_per_machine"]):
			return "No more cables fit on that"
		for number: int in _state.cables_at(id):
			var other: Dictionary = _state.cables[number]
			if not other.has("port") and [other["a"], other["b"]] in [[a, b], [b, a]]:
				return "Those are joined already"
	var wire: int = cable_wire(ends[0], ends[1])
	if wire > int(Device.rules()["longest_cable_m"]) * int(Device.rules()["wire_per_m"]):
		return "Too far apart: %d m is the longest cable" % Device.rules()["longest_cable_m"]
	var step: Step = Step.new()
	step.laid[_state.new_id()] = {"a": a, "b": b, "wire": wire}
	return _finish(player_id, _do(player_id, {}, [], [], step), step)


## Leads what one machine senses or says into another, as one step.
func lay_wire(player_id: String, from: int, to: int, port: String) -> String:
	var ends: Array[Dictionary] = [_state.part_now(from), _state.part_now(to)]
	if from == to or ends[0].is_empty() or ends[1].is_empty():
		return Host.NOT_POSSIBLE
	if not _state.devices.has(from) or not _state.devices.has(to):
		return NO_SIGNAL
	if not _state.devices[from].has_output() or not _state.devices[to].inputs().has(port):
		return NO_SIGNAL
	for number: int in _state.cables_at(to):
		if _state.cables[number]["b"] == to and _state.cables[number].get("port", "") == port:
			return "There is a wire in %s already" % _state.devices[to].inputs()[port]
	for id: int in [from, to]:
		if _state.cables_at(id).size() >= int(Device.rules()["wires_per_machine"]):
			return "No more wires fit on that"
	var length: float = Vector3(ends[0]["pos"]).distance_to(ends[1]["pos"])
	if length > float(Device.rules()["longest_cable_m"]):
		return "Too far apart: %d m is the longest cable" % Device.rules()["longest_cable_m"]
	var step: Step = Step.new()
	step.laid[_state.new_id()] = {
		"a": from, "b": to, "wire": signal_wire(ends[0], ends[1]), "port": port,
	}
	return _finish(player_id, _do(player_id, {}, [], [], step), step)


## Copper wire needed for a signal wire.
static func signal_wire(a: Dictionary, b: Dictionary) -> int:
	var length: float = MachineView.plug_of(a).distance_to(MachineView.plug_of(b))
	return maxi(1, ceili(length * float(Device.rules()["signal_wire_per_m"])))


func cut_cable(player_id: String, number: int) -> String:
	if not _state.cables.has(number):
		return Host.NOT_POSSIBLE
	var step: Step = Step.new()
	step.cut[number] = _state.cables[number]
	return _finish(player_id, _do(player_id, {}, [], [], step), step)


## Copper wire needed between two machines.
static func cable_wire(a: Dictionary, b: Dictionary) -> int:
	var length: float = MachineView.plug_of(a).distance_to(MachineView.plug_of(b))
	return maxi(1, ceili(length * float(Device.rules()["wire_per_m"])))


func undo(player_id: String) -> String:
	return _turn_back(player_id, _undo, _redo, "undo")


func redo(player_id: String) -> String:
	return _turn_back(player_id, _redo, _undo, "redo")


## Lets go of parts whose ground was dug away.
func check_ground(center: Vector3, radius: float) -> void:
	var hanging: Array[int] = []
	var reach: float = radius + float(_rules["ground_touch_m"]) + 0.5
	for id: int in _state.parts_in(AABB(center, Vector3.ZERO).grow(reach)):
		if _state.grounded.has(id) and not _world.builds.is_on_ground(_state.parts[id]):
			_state.grounded.erase(id)
			hanging.append(id)
	_let_fall(hanging)


## Why a blueprint can't be built here, or "". Its cost comes later.
func why_not_site(player_id: String, parts: Array) -> String:
	var reason: String = _why_not_here(player_id, parts)
	return reason if not reason.is_empty() else _why_not_fit(player_id, {}, parts)


## Puts up parts of a blueprint, which are paid for already. They need ids. The
## owner doesn't have to be near, but they must still be allowed to build there.
func put_up(player_id: String, parts: Array) -> String:
	var reason: String = _why_not_here(player_id, parts, false)
	if reason.is_empty():
		reason = _why_not_fit(player_id, {}, parts)
	if not reason.is_empty():
		return reason
	_world.builds.make_solid_near(parts[0]["pos"])
	var links: Dictionary = _world.builds.link(parts, {})
	if not links["is_held"]:
		return NOT_HELD
	_raise([], parts, links)
	return ""


## Takes parts away for good, because something was made from them.
func use_up(ids: Array[int]) -> void:
	var neighbours: Dictionary[int, bool] = {}
	for id: int in ids:
		for number: int in _state.cables_at(id):
			_state.set_cable(number, {})
		for other: int in _state.welds[id]:
			neighbours[other] = true
	_state.change(ids, [])
	for id: int in ids:
		if _state.devices.has(id):
			_state.set_device(id, null)
	_let_fall(neighbours.keys())


# Changes the parts, what holds them, and the machines among them.
func _raise(gone: Array, new_parts: Array, links: Dictionary) -> void:
	_state.change(gone, new_parts)
	for i: int in new_parts.size():
		_state.set_welds(new_parts[i]["id"], links["welds"][i], links["grounded"][i])
	for id: int in gone:
		if _state.devices.has(id):
			_state.set_device(id, null)
	for part: Dictionary in new_parts:
		# What's only lifted back up still has its machines.
		if Parts.is_device(part) and not _state.devices.has(part["id"]):
			_state.set_device(part["id"], Device.new(part["id"], part["mat"]))


func _turn_back(
	player_id: String, from: Dictionary[String, Array], to: Dictionary[String, Array], what: String
) -> String:
	if not from.has(player_id) or from[player_id].is_empty():
		return NOTHING_LEFT % what
	var old: Step = from[player_id][-1]
	var ids: Dictionary[int, bool] = {}
	for part: Dictionary in old.added:
		# A part that fell or was painted by someone else isn't the same any more.
		if _state.loose.get(_state.loose_with(part["id"]), {}).has("rig"):
			return RUNNING
		if not _state.parts.has(part["id"]):
			from[player_id].pop_back()
			return CHANGED
		ids[part["id"]] = true
	var step: Step = Step.new()
	for number: int in old.laid:
		if _state.cables.has(number):
			step.cut[number] = _state.cables[number]
	for number: int in old.cut:
		# Only if both machines are there, or come back in this same step.
		if [old.cut[number]["a"], old.cut[number]["b"]].all(
			func(id: int) -> bool: return _state.devices.has(id) or old.removed.any(
				func(part: Dictionary) -> bool: return part["id"] == id
			)
		):
			step.laid[number] = old.cut[number]
	var reason: String = _do(player_id, ids, old.removed, _still_fallen(old), step)
	if reason.is_empty():
		from[player_id].pop_back()
		_push(to, player_id, step)
	return reason


# The loose sections of a step that are still complete, so they can go back up.
func _still_fallen(step: Step) -> Array[int]:
	var result: Array[int] = []
	for number: int in step.fallen:
		if not _state.loose.has(number):
			continue
		var ids: Array = _state.loose[number]["parts"].map(
			func(part: Dictionary) -> int: return part["id"]
		)
		if ids == step.fallen[number]:
			result.append(number)
	return result


func _push(stack: Dictionary[String, Array], player_id: String, step: Step) -> void:
	if not stack.has(player_id):
		stack[player_id] = []
	stack[player_id].append(step)
	if stack[player_id].size() > int(_rules["undo_steps"]):
		stack[player_id].pop_front()


func _do(
	player_id: String, ids: Dictionary[int, bool], added: Array, lifted: Array[int], step: Step
) -> String:
	if _host.is_too_soon(player_id, "build"):
		return Host.TOO_FAST
	var removed: Array = []
	for id: int in ids:
		if not _state.parts.has(id):
			return Host.NOT_POSSIBLE
		if _state.rigs.has(id):
			return RUNNING
		removed.append(_state.parts[id])
	for id: int in ids:
		for number: int in _state.cables_at(id):
			step.cut[number] = _state.cables[number]
	var back: Array = []
	for number: int in lifted:
		back.append_array(_state.loose[number]["parts"])
	var reason: String = _why_not_here(player_id, removed + added + back)
	if reason.is_empty():
		reason = _why_not_wire(player_id, step)
	if reason.is_empty():
		reason = _why_not_empty(ids)
	if reason.is_empty():
		reason = _why_not_fit(player_id, ids, added + back)
	if reason.is_empty():
		reason = _why_not_pay(player_id, removed, added, step)
	if not reason.is_empty():
		return reason
	var all_new: Array = added + back
	_world.builds.make_solid_near(_world.eye_of(player_id))
	var links: Dictionary = _world.builds.link(all_new, ids)
	if not links["is_held"]:
		return NOT_HELD

	# Nothing can go wrong from here on.
	var neighbours: Dictionary[int, bool] = {}
	for id: int in ids:
		for other: int in _state.welds[id]:
			neighbours[other] = true
	for part: Dictionary in all_new:
		neighbours[part["id"]] = true
	_pay(player_id, removed, added, step)
	for number: int in step.cut:
		_state.set_cable(number, {})
	for number: int in lifted:
		_state.set_loose(number, {})
	_raise(ids.keys(), all_new, links)
	for number: int in step.laid:
		_state.set_cable(number, step.laid[number])
	step.removed = removed
	step.added = added
	step.fallen = _let_fall(neighbours.keys())
	_host.start_wait(
		player_id, "build", float(_rules["interval_s"])
		+ (removed.size() + all_new.size()) * float(_rules["interval_per_part_s"])
	)
	return ""


# Cuts off whatever isn't held up any more. Returns the new loose sections.
func _let_fall(seeds: Array) -> Dictionary[int, Array]:
	var fallen: Dictionary[int, Array] = {}
	var most: int = _rules["parts_per_moving_build"]
	for group: Array in _state.find_loose(seeds):
		for id: int in group:
			if _state.rigs.has(id):
				_break_up(id)
		for from: int in range(0, group.size(), most):
			var ids: Array = group.slice(from, from + most)
			var parts: Array = ids.map(func(id: int) -> Dictionary: return _state.parts[id])
			_state.change(ids, [])
			var number: int = _state.new_id()
			_state.set_loose(number, {"parts": parts, "move": Transform3D.IDENTITY})
			fallen[number] = ids
	return fallen


# What a running thing hangs from fell down, so its pieces are only debris now.
func _break_up(root: int) -> void:
	for number: int in _state.rigs[root].values().duplicate():
		var section: Dictionary = _state.loose[number].duplicate()
		for key: String in ["rig", "body", "owner"]:
			section.erase(key)
		_state.set_loose(number, section)


# Removes parts from sections that fell. This can't be undone, because the rest
# has moved on by then.
func _remove_loose(player_id: String, ids: Dictionary[int, bool]) -> String:
	if _host.is_too_soon(player_id, "build"):
		return Host.TOO_FAST
	var number: int = _state.loose_with(ids.keys()[0])
	if number == 0:
		return Host.NOT_POSSIBLE
	if _state.loose[number].has("rig"):
		return RUNNING
	var move: Transform3D = _state.loose[number]["move"]
	var gone: Array = []
	var left: Array = []
	var places: Array = []
	for part: Dictionary in _state.loose[number]["parts"]:
		if ids.has(part["id"]):
			gone.append(part)
			places.append(Parts.moved(part, move))
		else:
			left.append(part)
	if gone.size() != ids.size():
		return Host.NOT_POSSIBLE
	var reason: String = _why_not_here(player_id, places)
	if reason.is_empty():
		reason = _why_not_empty(ids)
	var step: Step = Step.new()
	for id: int in ids:
		for cable: int in _state.cables_at(id):
			step.cut[cable] = _state.cables[cable]
	if reason.is_empty():
		reason = _why_not_pay(player_id, gone, [], step)
	if not reason.is_empty():
		return reason
	_pay(player_id, gone, [], step)
	for cable: int in step.cut:
		_state.set_cable(cable, {})
	for id: int in ids:
		if _state.devices.has(id):
			_state.set_device(id, null)
	_host.start_wait(player_id, "build", _rules["interval_s"])
	# What's left may hang together in more than one piece.
	var pieces: Array[Array] = _pieces(left)
	_state.set_loose(number, {"parts": pieces[0], "move": move} if not pieces.is_empty() else {})
	for i: int in range(1, pieces.size()):
		_state.set_loose(_state.new_id(), {"parts": pieces[i], "move": move})
	return ""


func _pieces(parts: Array) -> Array[Array]:
	var result: Array[Array] = []
	if parts.is_empty():
		return result
	var by_id: Dictionary[int, Dictionary] = {}
	for part: Dictionary in parts:
		by_id[part["id"]] = part
	var others: Array[PackedInt32Array] = _world.builds.welds_between(parts)
	var welds: Dictionary[int, PackedInt32Array] = {}
	for i: int in parts.size():
		welds[parts[i]["id"]] = others[i]
	while not by_id.is_empty():
		var piece: Array = [by_id[by_id.keys()[0]]]
		by_id.erase(piece[0]["id"])
		var next: int = 0
		while next < piece.size():
			for other: int in welds[piece[next]["id"]]:
				if by_id.has(other):
					piece.append(by_id[other])
					by_id.erase(other)
			next += 1
		result.append(piece)
	return result


# Near enough, on land where this player may build, and not on the trader's.
func _why_not_here(player_id: String, parts: Array, has_to_be_near: bool = true) -> String:
	var eye: Vector3 = _world.eye_of(player_id)
	for part: Dictionary in parts:
		var box: AABB = Parts.bounds(part)
		var nearest: Vector3 = eye.clamp(box.position, box.end)
		if has_to_be_near and nearest.distance_to(eye) > float(_rules["host_reach_m"]):
			return Host.TOO_FAR
		if not _world.is_ground_editable(part["pos"], 8.0):
			return Host.TOO_FAR
		if box.position.y < _world.gen.bedrock or box.end.y > float(_world.gen.planet["sky_limit_m"]):
			return Host.TOO_FAR
		for corner: Vector3 in [
			box.position, box.end, Vector3(box.position.x, 0, box.end.z),
			Vector3(box.end.x, 0, box.position.z), part["pos"],
		]:
			if not _world.gen.is_inside(corner.x, corner.z):
				return Host.TOO_FAR
			if _world.gen.is_near_post(corner.x, corner.z):
				return Host.TRADERS_LAND
			if not _host.is_allowed(player_id, corner):
				return Host.NOT_ALLOWED
	return ""


# Both ends of every cable near enough and on land where this player may build.
func _why_not_wire(player_id: String, step: Step) -> String:
	var eye: Vector3 = _world.eye_of(player_id)
	for cables: Dictionary in [step.cut, step.laid]:
		for cable: Dictionary in cables.values():
			for id: int in [cable["a"], cable["b"]]:
				var part: Dictionary = _state.part_now(id)
				if part.is_empty():
					continue
				if eye.distance_to(part["pos"]) > float(_rules["host_reach_m"]):
					return Host.TOO_FAR
				if not _host.is_allowed(player_id, part["pos"]):
					return Host.NOT_ALLOWED
	return ""


# Taking a machine away must never lose what's in it.
func _why_not_empty(ids: Dictionary[int, bool]) -> String:
	for id: int in ids:
		if _state.devices.has(id) and _state.devices[id].is_holding():
			return NOT_EMPTY % Items.name_of(_state.devices[id].item).to_lower()
	return ""


func _why_not_fit(player_id: String, ids: Dictionary[int, bool], new_parts: Array) -> String:
	var counts: Dictionary[Vector2i, int] = {}
	for part: Dictionary in new_parts:
		var chunk: Vector2i = _state.chunk_of(part["pos"])
		counts[chunk] = counts.get(chunk, 0) + 1
	for id: int in ids:
		var chunk: Vector2i = _state.chunk_of(_state.parts[id]["pos"])
		counts[chunk] = counts.get(chunk, 0) - 1
	for chunk: Vector2i in counts:
		if counts[chunk] > 0 and _state.count_in(chunk) + counts[chunk] > int(_rules["parts_per_chunk"]):
			return TOO_MANY % _rules["parts_per_chunk"]
	for part: Dictionary in new_parts:
		for id: int in _state.parts_in(AABB(part["pos"], Vector3.ZERO)):
			if not ids.has(id) and Parts.is_same_place(part, _state.parts[id]):
				return "There is already one exactly there"
	# Changing a part where it is never traps anyone.
	if ids.is_empty():
		if _world.is_someone_in(new_parts):
			return IN_THE_WAY
	return ""


func _why_not_pay(player_id: String, removed: Array, added: Array, step: Step) -> String:
	var bag: Inventory = _world.state.player(player_id).inventory
	var change: Dictionary[String, int] = _change(removed, added, step)
	for id: String in change:
		if bag.count_of(id) + change[id] < 0:
			return NO_MATERIALS % [-change[id] - bag.count_of(id), Items.name_of(id).to_lower()]
	return "" if bag.copy().change(change) else Host.BACKPACK_FULL


func _pay(player_id: String, removed: Array, added: Array, step: Step) -> void:
	_world.state.player(player_id).inventory.change(_change(removed, added, step))


# What a player's bag gains, and with numbers below zero, loses.
func _change(removed: Array, added: Array, step: Step) -> Dictionary[String, int]:
	if _world.state.is_creative:
		return {}
	var change: Dictionary[String, int] = Parts.costs(removed)
	var costs: Dictionary[String, int] = Parts.costs(added)
	for id: String in costs:
		change[id] = change.get(id, 0) - costs[id]
	for cable: Dictionary in step.cut.values():
		change[WIRE] = change.get(WIRE, 0) + int(cable["wire"])
	for cable: Dictionary in step.laid.values():
		change[WIRE] = change.get(WIRE, 0) - int(cable["wire"])
	return change
