class_name MachineHost
extends RefCounted
## The host's side of machines: who may use them, what goes in and out, and what
## they do as time passes. Machines keep working when nobody is near.

const NOT_SHARED: String = "This isn't shared with you"
const DOES_NOT_FIT: String = "That doesn't fit"
const NO_CODE: String = "It has no code yet. Its owner can set one"
const WRONG_CODE: String = "Wrong code"
const FULL_QUEUE: String = "It has enough to do already"

## All the energy since the world was opened, in joules. A test checks that made
## always equals used, plus what's in batteries, plus wasted.
var total: Dictionary[String, float] = {"made": 0.0, "used": 0.0, "stored": 0.0, "wasted": 0.0}

var _world: GameWorld
var _host: Host
var _builds: BuildState
var _rules: Dictionary
var _groups: Array[Array] = []
var _known: Dictionary[int, bool] = {}
var _is_changed: bool = true
var _since_tick: float = 0.0
## Which machines have open sky above them, and until when that's sure.
var _open_sky: Dictionary[int, Vector2] = {}


func _init(world: GameWorld, host: Host) -> void:
	_world = world
	_host = host
	_builds = world.state.builds
	_rules = Device.rules()
	var note: Callable = func(_id: int) -> void: _is_changed = true
	_builds.cable_changed.connect(note)
	_builds.changed.connect(func(_removed: Array, _added: Array) -> void:
		_is_changed = true
		_open_sky.clear())
	_builds.loose_changed.connect(note)
	_builds.device_changed.connect(func(id: int) -> void:
		if not _builds.devices.has(id) or not _known.has(id):
			_is_changed = true)


# --- Requests ---


## Opens or closes a door, turns something on or off, or winds up a crank.
func switch(player_id: String, id: int) -> String:
	var reason: String = why_not_use(player_id, id)
	if not reason.is_empty():
		return reason
	var device: Device = _builds.devices[id]
	match device.kind():
		"door":
			if not _builds.is_working(id):
				return Host.NOT_POSSIBLE
			if device.is_open and _builds.parts.has(id) and _world.is_someone_in([_builds.parts[id]]):
				return BuildHost.IN_THE_WAY
			device.is_open = not device.is_open
		"crank":
			if _host.is_too_soon(player_id, "crank"):
				return Host.TOO_FAST
			_host.start_wait(player_id, "crank", _rules["crank_turn_s"])
			device.wound = minf(
				device.wound + float(_rules["crank_seconds_per_turn"]), _rules["crank_most_seconds"]
			)
		"lamp", "coal", "pump", "lever", "conveyor":
			device.is_on = not device.is_on
		"button":
			device.wound = device.setting("seconds")
		"joint":
			return _host.rigs.switch(player_id, id)
		"seat":
			return _host.rigs.sit(player_id, id)
		_:
			return Host.NOT_POSSIBLE
	_builds.device_changed.emit(id)
	return ""


## Lets visitors through a door, or helpers use another machine.
func share(player_id: String, id: int, is_shared: bool) -> String:
	var reason: String = why_not_use(player_id, id)
	if reason.is_empty() and not _host.is_allowed(player_id, _builds.part_now(id)["pos"]):
		reason = Host.NOT_ALLOWED
	if reason.is_empty():
		_builds.devices[id].is_shared = is_shared
		_builds.device_changed.emit(id)
	return reason


## Changes one setting of a machine, or the code of a keypad.
func set_up(player_id: String, id: int, key: String, text: String) -> String:
	var reason: String = why_not_use(player_id, id)
	if not reason.is_empty():
		return reason
	var root: int = _builds.root_of(id)
	if not _host.is_allowed(player_id, _builds.part_now(id)["pos"]) and not (
		_builds.rigs.has(root) and _host.rigs.may_use(player_id, root)
	):
		return Host.NOT_ALLOWED
	var device: Device = _builds.devices[id]
	if not device.set_up(key, text):
		return "A code has 1 to %d characters" % Device.MOST_CODE if key == "code" else Host.NOT_POSSIBLE
	_builds.device_changed.emit(id)
	if device.kind() == "joint":
		_world.builds.rigs.set_up_again(root)
	return ""


## Types a code on a keypad. Anyone who can get there may try.
func enter_code(player_id: String, id: int, code: String) -> String:
	var reason: String = why_not_use(player_id, id)
	if not reason.is_empty():
		return reason
	var device: Device = _builds.devices[id]
	if device.kind() != "keypad":
		return Host.NOT_POSSIBLE
	if not device.kept.has("code"):
		return NO_CODE
	if _host.is_too_soon(player_id, "code"):
		return Host.TOO_FAST
	_host.start_wait(player_id, "code", 0.5)
	if code.strip_edges() != device.kept["code"]:
		return WRONG_CODE
	device.wound = device.setting("seconds")
	_builds.device_changed.emit(id)
	return ""


## Moves something from the player's backpack into a machine.
func put(player_id: String, id: int, what: String, count: int) -> String:
	var reason: String = why_not_use(player_id, id)
	if not reason.is_empty():
		return reason
	var device: Device = _builds.devices[id]
	if not accepts(device, what):
		return Host.NOT_POSSIBLE
	return _move(id, _world.state.player(player_id).inventory, device.store, what, count, DOES_NOT_FIT)


## Moves something from a machine into the player's backpack.
func take(player_id: String, id: int, what: String, count: int) -> String:
	var reason: String = why_not_use(player_id, id)
	if not reason.is_empty():
		return reason
	var device: Device = _builds.devices[id]
	if device.store == null:
		return Host.NOT_POSSIBLE
	return _move(
		id, device.store, _world.state.player(player_id).inventory, what, count, Host.BACKPACK_FULL
	)


## Tells a station to make something. The materials are taken right away.
func make(player_id: String, id: int, recipe_id: String, count: int) -> String:
	var reason: String = why_not_use(player_id, id)
	if not reason.is_empty():
		return reason
	var device: Device = _builds.devices[id]
	var recipe: Dictionary = _world.rules.recipes.get(recipe_id, {})
	if recipe.is_empty() or recipe["station"] != device.item:
		return Host.NOT_POSSIBLE
	if count < 1 or count > int(_rules["most_per_job"]):
		return Host.NOT_POSSIBLE
	if device.jobs.size() >= int(_rules["most_jobs"]):
		return FULL_QUEUE
	if not _world.state.player(player_id).inventory.change(_needs(recipe, -count)):
		return "You don't have the materials"
	device.jobs.append({"recipe": recipe_id, "left": count})
	device.speed = _room_speed(id)
	_builds.device_changed.emit(id)
	return ""


## Stops a job and gives back the materials for what wasn't made yet.
func cancel(player_id: String, id: int, index: int) -> String:
	var reason: String = why_not_use(player_id, id)
	if not reason.is_empty():
		return reason
	var device: Device = _builds.devices[id]
	if index < 0 or index >= device.jobs.size():
		return Host.NOT_POSSIBLE
	var job: Dictionary = device.jobs[index]
	var back: Dictionary[String, int] = _needs(_world.rules.recipes[job["recipe"]], job["left"])
	if not _world.state.player(player_id).inventory.change(back):
		return Host.BACKPACK_FULL
	device.jobs.remove_at(index)
	if index == 0:
		device.progress = 0.0
	_builds.device_changed.emit(id)
	return ""


## True if this can be put in by hand.
static func accepts(device: Device, what: String) -> bool:
	if device.store == null or not Items.exists(what):
		return false
	if device.kind() == "bench":
		return Items.joules_of(what) > 0.0
	return device.kind() == "chest" or what in device.info().get("takes", [])


## Near enough and allowed. Visitors can use shared doors, and helpers can use
## everything that is shared.
func why_not_use(player_id: String, id: int) -> String:
	if not _builds.devices.has(id):
		return Host.NOT_POSSIBLE
	var part: Dictionary = _builds.part_now(id)
	if part.is_empty():
		return Host.NOT_POSSIBLE
	var eye: Vector3 = _world.eye_of(player_id)
	var box: AABB = Parts.bounds(part)
	if eye.distance_to(eye.clamp(box.position, box.end)) > float(_world.state.gathering["reach_m"]) + 0.5:
		return Host.TOO_FAR
	var device: Device = _builds.devices[id]
	var level: int = _world.state.land.level_of(player_id, _world.gen.chunk_at(part["pos"]))
	if level >= Land.Level.BUILDER:
		return ""
	var root: int = _builds.root_of(id)
	if _builds.rigs.has(root) and _host.rigs.may_use(player_id, root):
		return ""
	if device.kind() == "keypad" and level >= Land.Level.VISITOR:
		return ""
	# What's shared on a vehicle is shared wherever it goes.
	var is_out: bool = _builds.rigs.has(root) and _builds.devices[root].joint() == "stand"
	var needed: int = Land.Level.HELPER
	if is_out or device.kind() in ["door", "lever", "button"]:
		needed = Land.Level.VISITOR
	return "" if device.is_shared and level >= needed else NOT_SHARED


func _move(
	id: int, from: Inventory, to: Inventory, what: String, count: int, no_room: String
) -> String:
	if Items.exists(what) and not Items.is_material(what) and Items.stack_size(what) == 1:
		count = mini(count, 1)
	if not Items.exists(what) or count <= 0 or from.count_of(what) < count:
		return Host.NOT_POSSIBLE
	# Tools with energy cells keep what's left in them. Those go one at a time.
	if not to.add(what, count, from.state_of(what)):
		return no_room
	from.remove(what, count)
	_builds.device_changed.emit(id)
	return ""


func _needs(recipe: Dictionary, times: int) -> Dictionary[String, int]:
	var result: Dictionary[String, int] = {}
	for id: String in recipe["needs"]:
		result[id] = int(recipe["needs"][id]) * times
	return result


# A bigger closed room makes a station up to a quarter faster. The room is
# measured with a look at each wall and the ceiling.
func _room_speed(id: int) -> float:
	if not _builds.parts.has(id):
		return 1.0
	var middle: Vector3 = _builds.parts[id]["pos"]
	var space: PhysicsDirectSpaceState3D = _world.get_world_3d().direct_space_state
	var sides: Array[float] = []
	for way: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK, Vector3.UP]:
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			middle, middle + way * float(_rules["room_reach_m"]), Builds.PART_LAYER
		)
		# Look past machines, which stand in a room but aren't its walls.
		var skipped: Array[RID] = []
		var hit: Dictionary = space.intersect_ray(query)
		while not hit.is_empty() and Parts.is_device(_world.builds.part_from_hit(hit)):
			if Device.info_of(_world.builds.part_from_hit(hit)["mat"])["kind"] == "door":
				break
			skipped.append(hit["rid"])
			query.exclude = skipped
			hit = space.intersect_ray(query)
		if hit.is_empty():
			return 1.0
		sides.append(middle.distance_to(hit["position"]))
	var area: float = (sides[0] + sides[1]) * (sides[2] + sides[3])
	return 1.0 + float(_rules["room_bonus"]) * clampf(
		inverse_lerp(_rules["room_smallest_m2"], _rules["room_largest_m2"], area), 0.0, 1.0
	)


# --- As time passes ---


func pass_time(delta: float) -> void:
	_since_tick += delta
	var step: float = _rules["tick_s"]
	while _since_tick >= step:
		_since_tick -= step
		tick(step)


## Runs every machine for this many seconds.
func tick(seconds: float) -> void:
	if _builds.devices.is_empty():
		return
	if _is_changed:
		_is_changed = false
		var ids: Array[int] = []
		for id: int in _builds.devices:
			# What fell down stands still.
			if _builds.is_working(id):
				ids.append(id)
			else:
				_builds.devices[id].power = 0.0
			_known[id] = true
		for id: int in _known.keys():
			if not _builds.devices.has(id):
				_known.erase(id)
		_groups = PowerGrid.groups(ids, _lines(ids))
	for group: Array in _groups:
		_run_group(group, seconds)


# Everything that carries power: the cables, and whatever moves together. A
# vehicle also gets power from its stand, but only while it's on it.
func _lines(ids: Array[int]) -> Dictionary[int, Dictionary]:
	var lines: Dictionary[int, Dictionary] = {}
	for number: int in _builds.cables:
		if not _builds.cables[number].has("port"):
			lines[number] = _builds.cables[number]
	var first: Dictionary[int, int] = {}
	for id: int in ids:
		var root: int = _builds.root_of(id)
		if root == 0 or root == id:
			continue
		var is_out: bool = _builds.rigs.has(root) and _builds.devices[root].joint() == "stand"
		if is_out and not first.has(root):
			first[root] = id
			continue
		lines[-id] = {"a": id, "b": first[root] if is_out else root}
	return lines


func _run_group(group: Array, seconds: float) -> void:
	var free: Dictionary[Device, float] = {}
	var coal: Dictionary[Device, float] = {}
	var want: Dictionary[Device, float] = {}
	var give: Dictionary[Device, float] = {}
	var room: Dictionary[Device, float] = {}
	var others: Array[Device] = []
	var before: Dictionary[Device, Array] = {}
	for id: int in group:
		var device: Device = _builds.devices[id]
		before[device] = [device.power, device.progress, device.charge, device.drops, device.wound]
		match device.kind():
			"crank", "sun", "wind", "water":
				free[device] = _free_watts(device)
				device.wound = maxf(device.wound - seconds, 0.0)
			"coal":
				coal[device] = _coal_watts(device, seconds)
			"battery":
				var most: float = device.info()["most_watts"]
				give[device] = minf(most, device.charge / seconds)
				room[device] = minf(most, (float(device.info()["joules"]) - device.charge) / seconds)
			_:
				if device.info().get("watts", 0) > 0:
					want[device] = _watts_wanted(device)
				else:
					others.append(device)
	# With free power, everything that's asked for is simply there.
	var gift: float = _sum(want) if _is_gifted() else 0.0
	var flow: Dictionary[String, float] = PowerGrid.settle(
		_sum(free) + gift, _sum(coal), _sum(want), _sum(give), _sum(room)
	)
	for device: Device in free:
		device.power = free[device]
	for device: Device in coal:
		device.power = _share(coal, device, flow["burned"])
		_burn(device, device.power * seconds)
	for device: Device in give:
		var change: float = _share(room, device, flow["stored"]) - _share(give, device, flow["given"])
		device.charge = clampf(device.charge + change * seconds, 0.0, device.info()["joules"])
		device.power = change
	var part_met: float = flow["used"] / _sum(want) if _sum(want) > 0.0 else 0.0
	for device: Device in want:
		device.power = part_met if want[device] > 0.0 else float(_is_gifted() or _has_supply(flow, free, coal, give))
		if want[device] > 0.0:
			_work(device, seconds * part_met)
	for device: Device in others:
		_work(device, seconds)
	total["made"] += flow["made"] * seconds
	total["used"] += flow["used"] * seconds
	total["stored"] += (flow["stored"] - flow["given"]) * seconds
	total["wasted"] += flow["wasted"] * seconds
	var network: PackedFloat32Array = [
		flow["made"], flow["used"], flow["stored"] - flow["given"], flow["wasted"],
	]
	for device: Device in before:
		var is_new: bool = not _is_close(network, device.network)
		device.network = network
		var now: Array = [device.power, device.progress, device.charge, device.drops, device.wound]
		if is_new or now != before[device]:
			_builds.device_changed.emit(device.id)


func _watts_wanted(device: Device) -> float:
	if device.kind() in ["joint", "wheel"]:
		return device.wants if _builds.loose_with(device.id) > 0 or _builds.rigs.has(device.id) else 0.0
	return device.info()["watts"] if has_work(device) else 0.0


## True if a machine has something to do, and so uses power.
func has_work(device: Device) -> bool:
	match device.kind():
		"station":
			return not device.jobs.is_empty() and _has_room_for_next(device)
		"pump":
			return (
				device.is_on and device.store.room_for("oil") > 0
				and _world.gen.is_oil_near(_builds.part_now(device.id)["pos"])
			)
		"lamp", "conveyor":
			return device.is_on
		"bench":
			return _empty_slot(device) >= 0
	return false


func _is_gifted() -> bool:
	return _world.state.is_creative and _world.state.has_free_power


func _has_supply(
	flow: Dictionary[String, float], free: Dictionary[Device, float], coal: Dictionary[Device, float],
	give: Dictionary[Device, float]
) -> bool:
	return _sum(free) + _sum(coal) + _sum(give) > flow["used"]


func _work(device: Device, seconds: float) -> void:
	if device.kind() == "pump":
		device.drops += float(device.info()["oil_per_second"]) * seconds
		var whole: int = mini(floori(device.drops), device.store.room_for("oil"))
		if whole > 0:
			device.store.add("oil", whole)
		device.drops = fposmod(device.drops, 1.0)
		return
	if device.kind() == "bench":
		_charge(device, float(device.info()["watts"]) * seconds)
		return
	if device.kind() != "station":
		return
	seconds *= device.speed
	while seconds > 0.0 and has_work(device):
		var recipe: Dictionary = _world.rules.recipes[device.jobs[0]["recipe"]]
		var missing: float = float(recipe["seconds"]) - device.progress
		if seconds < missing:
			device.progress += seconds
			return
		seconds -= missing
		device.progress = 0.0
		device.store.add(recipe["id"], recipe["makes"])
		device.jobs[0]["left"] -= 1
		if device.jobs[0]["left"] <= 0:
			device.jobs.pop_front()


static func is_charging(bench: Device) -> bool:
	return _empty_slot(bench) >= 0


# The first thing on a design bench whose energy cells aren't full, or -1.
static func _empty_slot(bench: Device) -> int:
	for i: int in bench.store.slots.size():
		if bench.store.slots[i].get("used", 0.0) > 0.0:
			return i
	return -1


func _charge(bench: Device, joules: float) -> void:
	while joules > 0.0 and _empty_slot(bench) >= 0:
		var slot: int = _empty_slot(bench)
		var part: float = minf(joules, bench.store.slots[slot]["used"])
		bench.store.use_up(slot, "used", -part)
		joules -= part
		_builds.device_changed.emit(bench.id)


func _has_room_for_next(device: Device) -> bool:
	var recipe: Dictionary = _world.rules.recipes[device.jobs[0]["recipe"]]
	return device.store.room_for(recipe["id"]) >= int(recipe["makes"])


func _free_watts(device: Device) -> float:
	var part: Dictionary = _builds.part_now(device.id)
	var at: Vector3 = part["pos"]
	var most: float = device.info()["makes"]
	match device.kind():
		"crank":
			return most if device.wound > 0.0 else 0.0
		"water":
			return most if _world.gen.is_water(at) else 0.0
	if not has_open_sky(device.id, part):
		return 0.0
	if device.kind() == "sun":
		var biome: String = _world.gen.biome_id(_world.gen.column_at(at.x, at.z).biome)
		var strength: float = _rules["sun_by_biome"].get(biome, 1.0)
		return most * strength * maxf(_world.sky.clock.sun_height(), 0.0)
	return most * wind(_world.state.minutes, at.y - _world.gen.sea_level)


## How strong the wind is, from 0 to 1. It changes slowly, and higher is better.
static func wind(minutes: float, height: float) -> float:
	var lowest: float = Device.rules()["wind_lowest"]
	var weather: float = 0.5 + 0.3 * sin(minutes * 0.8) + 0.2 * sin(minutes * 0.31 + 1.0)
	var up: float = clampf(inverse_lerp(
		Device.rules()["wind_calm_height_m"], Device.rules()["wind_full_height_m"], height
	), 0.0, 1.0)
	return lerpf(lowest, 1.0, weather) * lerpf(0.4, 1.0, up)


## True if nothing is above a machine.
func has_open_sky(id: int, part: Dictionary) -> bool:
	var now: float = _world.state.minutes
	if _open_sky.has(id) and _open_sky[id].y > now:
		return _open_sky[id].x > 0.0
	var box: AABB = Parts.bounds(part)
	var top: float = box.end.y
	var is_open: bool = _world.gen.height_at(part["pos"].x, part["pos"].z) < top + 0.5
	if is_open:
		var above: AABB = AABB(
			Vector3(part["pos"].x - 0.2, top + 0.05, part["pos"].z - 0.2),
			Vector3(0.4, _rules["open_sky_m"], 0.4)
		)
		for other: int in _builds.parts_in(above):
			if other != id and _builds.parts[other]["finish"] != "glass":
				is_open = false
	_open_sky[id] = Vector2(float(is_open), now + 0.5)
	return is_open


func _coal_watts(device: Device, seconds: float) -> float:
	if not device.is_on:
		return 0.0
	var energy: float = device.fuel + device.store.count_of("coal") * float(_rules["coal_joules"])
	return minf(device.info()["makes"], energy / seconds)


func _burn(device: Device, energy: float) -> void:
	while energy > device.fuel + 0.001 and device.store.remove("coal", 1):
		device.fuel += float(_rules["coal_joules"])
	device.fuel = maxf(device.fuel - energy, 0.0)


func _sum(watts: Dictionary[Device, float]) -> float:
	var result: float = 0.0
	for value: float in watts.values():
		result += value
	return result


func _share(of: Dictionary[Device, float], device: Device, amount: float) -> float:
	var all: float = _sum(of)
	return amount * of[device] / all if all > 0.0 else 0.0


func _is_close(a: PackedFloat32Array, b: PackedFloat32Array) -> bool:
	for i: int in a.size():
		if absf(a[i] - b[i]) > 0.5:
			return false
	return true
