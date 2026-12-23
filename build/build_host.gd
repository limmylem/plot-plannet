class_name BuildHost
extends RefCounted
## The host's side of building. Placing, removing, painting, cutting and pasting
## are all the same thing: some parts go away and others appear, and either all
## of it happens or nothing does.

const NOT_HELD: String = "Not connected: it has to touch the ground or another part"
const NO_MATERIALS: String = "You need %d more %s"
const TOO_MANY: String = "This plot is full: %d parts is the most"
const IN_THE_WAY: String = "Someone is standing there"
const CHANGED: String = "That was changed since, so it can't be undone"
const NOTHING_LEFT: String = "Nothing to %s"


## One thing a player did, and how to turn it back.
class Step:
	var removed: Array = []
	var added: Array = []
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
	var step: Step = Step.new()
	var reason: String = _do(player_id, ids, added, [], step)
	if reason.is_empty():
		_push(_undo, player_id, step)
		_redo.erase(player_id)
	return reason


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


func _turn_back(
	player_id: String, from: Dictionary[String, Array], to: Dictionary[String, Array], what: String
) -> String:
	if not from.has(player_id) or from[player_id].is_empty():
		return NOTHING_LEFT % what
	var old: Step = from[player_id][-1]
	var ids: Dictionary[int, bool] = {}
	for part: Dictionary in old.added:
		# A part that fell or was painted by someone else isn't the same any more.
		if not _state.parts.has(part["id"]):
			from[player_id].pop_back()
			return CHANGED
		ids[part["id"]] = true
	var step: Step = Step.new()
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
		removed.append(_state.parts[id])
	var back: Array = []
	for number: int in lifted:
		back.append_array(_state.loose[number]["parts"])
	var reason: String = _why_not_here(player_id, removed + added + back)
	if reason.is_empty():
		reason = _why_not_fit(player_id, ids, added + back)
	if reason.is_empty():
		reason = _why_not_pay(player_id, removed, added)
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
	_pay(player_id, removed, added)
	for number: int in lifted:
		_state.set_loose(number, {})
	_state.change(ids.keys(), all_new)
	for i: int in all_new.size():
		_state.set_welds(all_new[i]["id"], links["welds"][i], links["grounded"][i])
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
		for from: int in range(0, group.size(), most):
			var ids: Array = group.slice(from, from + most)
			var parts: Array = ids.map(func(id: int) -> Dictionary: return _state.parts[id])
			_state.change(ids, [])
			var number: int = _state.new_id()
			_state.set_loose(number, {"parts": parts, "move": Transform3D.IDENTITY})
			fallen[number] = ids
	return fallen


# Removes parts from sections that fell. This can't be undone, because the rest
# has moved on by then.
func _remove_loose(player_id: String, ids: Dictionary[int, bool]) -> String:
	if _host.is_too_soon(player_id, "build"):
		return Host.TOO_FAST
	var number: int = _state.loose_with(ids.keys()[0])
	if number == 0:
		return Host.NOT_POSSIBLE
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
		reason = _why_not_pay(player_id, gone, [])
	if not reason.is_empty():
		return reason
	_pay(player_id, gone, [])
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
func _why_not_here(player_id: String, parts: Array) -> String:
	var eye: Vector3 = _world.eye_of(player_id)
	for part: Dictionary in parts:
		var box: AABB = Parts.bounds(part)
		var nearest: Vector3 = eye.clamp(box.position, box.end)
		if nearest.distance_to(eye) > float(_rules["host_reach_m"]):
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


func _why_not_pay(player_id: String, removed: Array, added: Array) -> String:
	var bag: Inventory = _world.state.player(player_id).inventory
	var change: Dictionary[String, int] = _change(removed, added)
	var total: int = bag.units_used()
	for id: String in change:
		total += change[id]
		if bag.count_of(id) + change[id] < 0:
			return NO_MATERIALS % [-change[id] - bag.count_of(id), Items.name_of(id).to_lower()]
	if total > bag.max_units and total > bag.units_used():
		return Host.BACKPACK_FULL
	return ""


func _pay(player_id: String, removed: Array, added: Array) -> void:
	var bag: Inventory = _world.state.player(player_id).inventory
	var change: Dictionary[String, int] = _change(removed, added)
	# Out first, so that what comes in always fits.
	for id: String in change:
		if change[id] < 0:
			bag.remove(id, -change[id])
	for id: String in change:
		if change[id] > 0:
			bag.add(id, change[id])


# What a player's bag gains, and with numbers below zero, loses.
func _change(removed: Array, added: Array) -> Dictionary[String, int]:
	var change: Dictionary[String, int] = Parts.costs(removed)
	var costs: Dictionary[String, int] = Parts.costs(added)
	for id: String in costs:
		change[id] = change.get(id, 0) - costs[id]
	return change
