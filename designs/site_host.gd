class_name SiteHost
extends RefCounted
## Builds blueprints that were placed, part by part, as fast as the materials come
## in. Each part goes up under the same rules as one that's placed by hand.

const NOT_FOUND: String = "That's finished or gone"
const NOTHING_FITS: String = "You have nothing that it needs"
const TOO_MANY: String = "You're building %d blueprints already. Finish one first"


## How the parts of one site hang together. Worked out again when the world opens.
class Plan:
	## For each part, the places of the parts it touches.
	var near: Array[PackedInt32Array] = []
	## True for a part that something outside the blueprint, or the ground, holds up.
	var is_base: Array[bool] = []
	var wait: float = 0.0


var _world: GameWorld
var _host: Host
var _library: Library
var _builds: BuildState
var _rules: Dictionary
var _plans: Dictionary[int, Plan] = {}
var _since: float = 0.0


func _init(world: GameWorld, host: Host) -> void:
	_world = world
	_host = host
	_library = world.state.library
	_builds = world.state.builds
	_rules = ItemDesign.rules()["sites"]


## Starts building a blueprint here. Nothing is paid until it's brought.
func place(player_id: String, id: String, pos: Vector3, rot: Quaternion) -> String:
	if _host.is_too_soon(player_id, "blueprint"):
		return Host.TOO_FAST
	if not _library.has(player_id, id):
		return LibraryHost.NOT_YOURS
	if not pos.is_finite() or not rot.is_finite() or absf(rot.length() - 1.0) > 0.01:
		return Host.NOT_POSSIBLE
	if pos.length() > Parts.FARTHEST_M:
		return Host.TOO_FAR
	var mine: int = 0
	for site: Dictionary in _library.sites.values():
		mine += int(site["owner"] == player_id)
	if mine >= int(_rules["most_per_player"]):
		return TOO_MANY % _rules["most_per_player"]
	var blueprint: Dictionary = _library.prints[id]
	var parts: Array[Dictionary] = Library.placed(blueprint, pos, rot.normalized())
	var reason: String = _host.building.why_not_site(player_id, parts)
	if not reason.is_empty():
		return reason
	var ids: PackedInt32Array = []
	ids.resize(parts.size())
	var site: Dictionary = {
		"print": id, "pos": pos, "rot": rot.normalized(), "owner": player_id, "ids": ids, "store": {},
		"problem": "",
	}
	_world.builds.make_solid_near(pos)
	var plan: Plan = _plan_for(site)
	if not _is_all_held(plan):
		return BuildHost.NOT_HELD
	_host.start_wait(player_id, "blueprint", ItemDesign.rules()["save_interval_s"])
	var number: int = _builds.new_id()
	_plans[number] = plan
	_library.set_site(number, site)
	return ""


## Puts everything a player has that's still needed into a site.
func supply(player_id: String, number: int) -> String:
	var reason: String = _why_not_reach(player_id, number)
	if not reason.is_empty():
		return reason
	var site: Dictionary = _library.sites[number]
	var needs: Dictionary[String, int] = needs_left(_library, site)
	var bag: Inventory = _world.state.player(player_id).inventory
	var store: Dictionary = site["store"].duplicate()
	var is_any: bool = false
	for id: String in needs:
		var count: int = mini(needs[id], bag.count_of(id))
		if count > 0:
			bag.remove(id, count)
			store[id] = store.get(id, 0) + count
			is_any = true
	if not is_any:
		return NOTHING_FITS
	_change(number, {"store": store})
	return ""


## Stops building. What was brought and not used goes back to whoever stops it.
func take_down(player_id: String, number: int) -> String:
	var reason: String = _why_not_reach(player_id, number)
	if not reason.is_empty():
		return reason
	var site: Dictionary = _library.sites[number]
	if site["owner"] != player_id and not _host.is_allowed(player_id, site["pos"]):
		return Host.NOT_ALLOWED
	var back: Dictionary[String, int] = {}
	back.assign(site["store"])
	if not _world.state.player(player_id).inventory.change(back):
		return Host.BACKPACK_FULL
	_library.set_site(number, {})
	_plans.erase(number)
	return ""


## What a site still needs, after what was brought.
static func needs_left(library: Library, site: Dictionary) -> Dictionary[String, int]:
	var blueprint: Dictionary = library.prints[site["print"]]
	var missing: Array = []
	for i: int in blueprint["parts"].size():
		if site["ids"][i] == 0:
			missing.append(blueprint["parts"][i])
	var result: Dictionary[String, int] = Parts.costs(missing)
	for wire: Array in blueprint["wires"]:
		result[BuildHost.WIRE] = result.get(BuildHost.WIRE, 0) + Library.wire_for(blueprint, wire)
	for id: String in site["store"]:
		result[id] = result.get(id, 0) - int(site["store"][id])
	for id: String in result.keys():
		if result[id] <= 0:
			result.erase(id)
	return result


func pass_time(delta: float) -> void:
	_since += delta
	if _since < float(_rules["tick_s"]):
		return
	var seconds: float = _since
	_since = 0.0
	for number: int in _library.sites.keys():
		if _plans.has(number) and _plans[number].wait > 0.0:
			_plans[number].wait -= seconds
			continue
		_build_on(number)


func _build_on(number: int) -> void:
	var site: Dictionary = _library.sites[number]
	var blueprint: Dictionary = _library.prints[site["print"]]
	if not _world.is_ground_editable(site["pos"], 8.0):
		return
	if not _plans.has(number):
		_world.builds.make_solid_near(site["pos"])
		_plans[number] = _plan_for(site)
	var ids: PackedInt32Array = site["ids"].duplicate()
	var store: Dictionary = site["store"].duplicate()
	var ready: Array[int] = _ready_parts(blueprint, _plans[number], ids, store)
	if ready.is_empty():
		if 0 not in ids:
			_finish(number, blueprint, ids, store)
			return
		if site["problem"] != "" and _is_short(blueprint, _plans[number], ids):
			_change(number, {"problem": ""})
		return
	var problem: String = _put_up(site, blueprint, ready, ids, store)
	if not problem.is_empty() and ready.size() > 1:
		# One of them can't go up. The others needn't wait for it.
		for i: int in ready:
			var reason: String = _put_up(site, blueprint, [i], ids, store)
			if reason.is_empty():
				problem = ""
			elif problem.is_empty():
				problem = reason
	if problem == Host.TOO_FAR:
		problem = ""
	if not problem.is_empty():
		_plans[number].wait = _rules["wait_s"]
	if ids != site["ids"] or problem != site["problem"]:
		_change(number, {"ids": ids, "store": store, "problem": problem})


# The next few parts that something holds up and that there's material for.
func _ready_parts(
	blueprint: Dictionary, plan: Plan, ids: PackedInt32Array, store: Dictionary
) -> Array[int]:
	var is_up: Dictionary[int, bool] = {}
	var left: Dictionary = store.duplicate()
	var result: Array[int] = []
	var is_growing: bool = true
	while is_growing and result.size() < int(_rules["parts_per_tick"]):
		is_growing = false
		for i: int in ids.size():
			if ids[i] != 0 or is_up.has(i) or not _is_reached(blueprint, plan, ids, is_up, i):
				continue
			var part: Dictionary = blueprint["parts"][i]
			if not _world.state.is_creative:
				if int(left.get(part["mat"], 0)) < int(part["cost"]):
					continue
				left[part["mat"]] -= int(part["cost"])
			is_up[i] = true
			result.append(i)
			is_growing = true
			if result.size() >= int(_rules["parts_per_tick"]):
				break
	return result


func _is_reached(
	blueprint: Dictionary, plan: Plan, ids: PackedInt32Array, is_up: Dictionary[int, bool], i: int
) -> bool:
	var joint: int = -int(blueprint["parts"][i].get("on", 0)) - 1
	if joint >= 0 and ids[joint] == 0 and not is_up.has(joint):
		return false
	if plan.is_base[i]:
		return true
	for other: int in plan.near[i]:
		if ids[other] != 0 or is_up.has(other):
			return true
	return false


# True if parts could go up if there were material for them.
func _is_short(blueprint: Dictionary, plan: Plan, ids: PackedInt32Array) -> bool:
	for i: int in ids.size():
		if ids[i] == 0 and _is_reached(blueprint, plan, ids, {}, i):
			return true
	return false


func _put_up(
	site: Dictionary, blueprint: Dictionary, which: Array[int], ids: PackedInt32Array, store: Dictionary
) -> String:
	var move: Transform3D = Transform3D(Basis(site["rot"]), site["pos"])
	var new_ids: PackedInt32Array = ids.duplicate()
	var parts: Array = []
	for i: int in which:
		new_ids[i] = _builds.new_id()
	for i: int in which:
		var part: Dictionary = Parts.moved(blueprint["parts"][i], move)
		part["id"] = new_ids[i]
		if part.has("on"):
			part["on"] = new_ids[-int(part["on"]) - 1]
		parts.append(part)
	var reason: String = _host.building.put_up(site["owner"], parts)
	if not reason.is_empty():
		return reason
	for i: int in which:
		ids[i] = new_ids[i]
		if not _world.state.is_creative:
			var part: Dictionary = blueprint["parts"][i]
			store[part["mat"]] = int(store[part["mat"]]) - int(part["cost"])
	return ""


# The last things: its wires, and how its machines were set.
func _finish(number: int, blueprint: Dictionary, ids: PackedInt32Array, store: Dictionary) -> void:
	var wire: int = 0
	for line: Array in blueprint["wires"]:
		wire += Library.wire_for(blueprint, line)
	if not _world.state.is_creative:
		if int(store.get(BuildHost.WIRE, 0)) < wire:
			if _library.sites[number]["ids"] != ids:
				_change(number, {"ids": ids, "store": store, "problem": ""})
			return
		if wire > 0:
			store[BuildHost.WIRE] -= wire
	for line: Array in blueprint["wires"]:
		var cable: Dictionary = {
			"a": ids[line[0]], "b": ids[line[1]], "wire": Library.wire_for(blueprint, line),
		}
		# Someone may have taken a machine away in the meantime.
		if _builds.devices.has(cable["a"]) and _builds.devices.has(cable["b"]):
			if line[2] != "":
				cable["port"] = line[2]
			_builds.set_cable(_builds.new_id(), cable)
	for i: int in blueprint["settings"]:
		if _builds.devices.has(ids[i]):
			_builds.devices[ids[i]].settings = blueprint["settings"][i].duplicate()
			_builds.device_changed.emit(ids[i])
	for id: String in store:
		if int(store[id]) > 0:
			_world.state.add_drop(id, store[id], Vector3(_library.sites[number]["pos"]) + Vector3.UP)
	_library.set_site(number, {})
	_plans.erase(number)


func _plan_for(site: Dictionary) -> Plan:
	var blueprint: Dictionary = _library.prints[site["print"]]
	var parts: Array[Dictionary] = Library.placed(blueprint, site["pos"], site["rot"])
	var trial: Dictionary[int, int] = {}
	for i: int in parts.size():
		parts[i]["id"] = Builds.TRIAL_ID - i
		trial[parts[i]["id"]] = i
		if int(parts[i].get("on", 0)) < 0:
			parts[i]["on"] = Builds.TRIAL_ID + 1 + int(parts[i]["on"])
	# What's up already isn't in its own way.
	var gone: Dictionary[int, bool] = {}
	for id: int in site["ids"]:
		if id != 0:
			gone[id] = true
	var links: Dictionary = _world.builds.link(parts, gone)
	var plan: Plan = Plan.new()
	for i: int in parts.size():
		var near: PackedInt32Array = []
		var is_base: bool = links["grounded"][i]
		for id: int in links["welds"][i]:
			if trial.has(id):
				near.append(trial[id])
			else:
				is_base = true
		plan.near.append(near)
		plan.is_base.append(is_base)
	return plan


func _is_all_held(plan: Plan) -> bool:
	var found: Array[int] = []
	var seen: Dictionary[int, bool] = {}
	for i: int in plan.is_base.size():
		if plan.is_base[i]:
			found.append(i)
			seen[i] = true
	var next: int = 0
	while next < found.size():
		for other: int in plan.near[found[next]]:
			if not seen.has(other):
				seen[other] = true
				found.append(other)
		next += 1
	return found.size() == plan.is_base.size()


## The upright box around a site, in the world.
static func box_of(library: Library, site: Dictionary) -> AABB:
	var box: AABB = ItemDesign.box_of(library.prints[site["print"]]["parts"])
	return Transform3D(Basis(site["rot"]), site["pos"]) * box


func _why_not_reach(player_id: String, number: int) -> String:
	if not _library.sites.has(number):
		return NOT_FOUND
	var box: AABB = box_of(_library, _library.sites[number])
	var eye: Vector3 = _world.eye_of(player_id)
	if eye.distance_to(eye.clamp(box.position, box.end)) > float(_rules["reach_m"]) + 0.5:
		return Host.TOO_FAR
	return ""


func _change(number: int, what: Dictionary) -> void:
	_library.set_site(number, _library.sites[number].merged(what, true))
