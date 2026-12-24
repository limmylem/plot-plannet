class_name LogicHost
extends RefCounted
## Works out what everything on a signal wire says, 20 times a second. A signal is
## a number, yes or no, or text.
##
## Each machine is worked out once per update, after the ones that lead into it.
## Where wires form a loop there is no "after", so there it uses what the others
## said in the update before. That way a loop runs one step per update and can
## never freeze the game.

const WATCHERS: Array[String] = ["sensor", "logic", "lever", "button", "keypad", "chest", "battery", "seat", "steering"]

var _world: GameWorld
var _builds: BuildState
var _is_changed: bool = true
var _since: float = 0.0
## Machine to its inputs: port to the machine it comes from.
var _into: Dictionary[int, Dictionary] = {}
var _order: Array[int] = []
var _nearby: SphereShape3D = SphereShape3D.new()


func _init(world: GameWorld) -> void:
	_world = world
	_builds = world.state.builds
	_builds.cable_changed.connect(func(_number: int) -> void: _is_changed = true)
	_builds.device_changed.connect(func(id: int) -> void:
		if not _builds.devices.has(id) or not _into.has(id):
			_is_changed = true)


# --- What a signal means ---


static func truth(value: Variant) -> bool:
	if value is String:
		return not value.is_empty()
	return float(value) > 0.0


static func number(value: Variant) -> float:
	if value is String:
		return value.to_float() if value.is_valid_float() else 0.0
	return float(value)


## What comes into a machine, or this if no wire goes there.
func input_of(id: int, port: String, otherwise: Variant) -> Variant:
	var ports: Dictionary = _into.get(id, {})
	if not ports.has(port):
		return otherwise
	var from: Device = _builds.devices.get(ports[port])
	return from.value if from != null else otherwise


func has_input(id: int, port: String) -> bool:
	return _into.has(id) and _into[id].has(port) and _builds.devices.has(_into[id][port])


# --- As time passes ---


func pass_time(delta: float) -> void:
	var step: float = 1.0 / float(Device.rules()["signal_updates_per_second"])
	# After a hitch, catch up a little, but never more than makes sense.
	_since = minf(_since + delta, step * 4.0)
	while _since >= step:
		_since -= step
		tick(step)


func tick(seconds: float) -> void:
	if _is_changed:
		_sort()
	for id: int in _order:
		var device: Device = _builds.devices.get(id)
		if device == null:
			continue
		if _builds.is_working(id):
			if device.has_output():
				_say(device, _work_out(device, seconds))
			_act(device)


## The order to work things out in, and what leads where.
func _sort() -> void:
	_is_changed = false
	_into.clear()
	for id: int in _builds.devices:
		var device: Device = _builds.devices[id]
		if device.kind() in WATCHERS or not device.inputs().is_empty():
			_into[id] = {}
	for cable: Dictionary in _builds.cables.values():
		if cable.has("port") and _into.has(cable["b"]):
			_into[cable["b"]][cable["port"]] = cable["a"]
	_order = order(_into)


## Everything after what leads into it. In a loop, one of them comes too early.
static func order(into: Dictionary[int, Dictionary]) -> Array[int]:
	var result: Array[int] = []
	var seen: Dictionary[int, bool] = {}
	for start: int in into:
		if seen.has(start):
			continue
		# A list instead of functions calling each other, so that a very long row
		# of logic parts is no problem.
		var stack: Array[int] = [start]
		seen[start] = true
		while not stack.is_empty():
			var id: int = stack[-1]
			var is_waiting: bool = false
			for from: int in into.get(id, {}).values():
				if not seen.has(from):
					seen[from] = true
					stack.append(from)
					is_waiting = true
					break
			if not is_waiting:
				result.append(id)
				stack.pop_back()
	return result


func _say(device: Device, value: Variant) -> void:
	if typeof(value) == typeof(device.value) and value == device.value:
		return
	var is_same_look: bool = truth(value) == truth(device.value)
	device.value = value
	# A number that keeps counting doesn't have to be drawn again each time.
	if is_same_look:
		_builds.value_changed.emit(device.id)
	else:
		_builds.device_changed.emit(device.id)


func _work_out(device: Device, seconds: float) -> Variant:
	match device.kind():
		"lever":
			return device.is_on
		"button", "keypad":
			device.wound = maxf(device.wound - seconds, 0.0)
			return device.wound > 0.0
		"chest":
			var count: int = device.store.units_used()
			for slot: Dictionary in device.store.slots:
				count += int(slot.get("count", 0))
			return count
		"battery":
			return roundf(100.0 * device.charge / float(device.info()["joules"]))
		"seat", "steering":
			return _driven(device)
		"sensor":
			return _sense(device, seconds)
	return _think(device, seconds)


func _driven(device: Device) -> float:
	for rider: RigHost.Rider in _world.host.rigs.riders.values():
		if rider.seat == device.id:
			return rider.throttle
		if device.kind() == "steering" and _world.builds.rigs.seat_behind(device.id) == rider.seat:
			return rider.steer
	return 0.0


# --- Logic parts ---


func _think(device: Device, seconds: float) -> Variant:
	var a: Variant = input_of(device.id, "a", 0.0)
	var b: Variant = input_of(device.id, "b", device.setting("number"))
	var kept: Dictionary = device.kept
	var is_rising: bool = truth(a) and not kept.get("was_on", false)
	kept["was_on"] = truth(a)
	match device.setting("does"):
		"and":
			return truth(a) and truth(b)
		"or":
			# Without a wire in B, only A counts.
			return truth(a) or (has_input(device.id, "b") and truth(b))
		"not":
			return not truth(a)
		"compare":
			match device.setting("compare"):
				"more":
					return number(a) > number(b)
				"less":
					return number(a) < number(b)
			return str(a) == str(b) or (not a is String and not b is String and is_equal_approx(number(a), number(b)))
		"add":
			return _sane(number(a) + number(b))
		"multiply":
			return _sane(number(a) * number(b))
		"random":
			if is_rising:
				kept["held"] = float(randi_range(1, maxi(1, roundi(number(b)))))
			return kept.get("held", 0.0)
		"counter":
			var is_reset: bool = has_input(device.id, "b") and truth(b)
			var count: float = kept.get("held", 0.0)
			kept["held"] = 0.0 if is_reset else _sane(count + float(is_rising))
			return kept["held"]
		"timer":
			kept["held"] = minf(float(kept.get("held", 0.0)) + seconds, 1000.0) if truth(a) else 0.0
			return float(kept["held"]) > float(device.setting("seconds"))
		"memory":
			# Remembers A while B is on. Without a wire in B, the last A that was on.
			if truth(b) if has_input(device.id, "b") else truth(a):
				kept["held"] = a
			return kept.get("held", 0.0)
		"switch":
			return a if truth(b) else 0.0
	return 0.0


# Loops that keep adding or multiplying stop at a very large number.
func _sane(value: float) -> float:
	return clampf(value, -1e9, 1e9) if is_finite(value) else 0.0


# --- Sensors ---


func _sense(device: Device, seconds: float) -> Variant:
	var part: Dictionary = _builds.part_now(device.id)
	var at: Vector3 = part["pos"]
	var ahead: Vector3 = Basis(part["rot"]).y
	var reach: float = device.setting("range")
	match device.setting("senses"):
		"timer":
			var length: float = device.setting("seconds")
			var time: float = fposmod(float(device.kept.get("held", 0.0)) + seconds, length * 2.0)
			device.kept["held"] = time
			return time < length
		"height":
			return snappedf(at.y - _world.gen.sea_level, 0.1)
		"speed":
			var body: LooseBuild = _world.builds.loose.body_of(_builds.loose_with(device.id))
			return snappedf(body.linear_velocity.length(), 0.1) if body != null else 0.0
	# The rest looks around, which takes longer, so it's done every other time.
	device.kept["turn"] = not device.kept.get("turn", false)
	if device.kept["turn"]:
		return device.value
	match device.setting("senses"):
		"player":
			for feet: Vector3 in _people():
				if (feet + Vector3.UP * 0.9).distance_to(at) <= reach:
					return true
			return false
		"item":
			var count: int = 0
			for drop: Dictionary in _world.state.drops.values():
				if Vector3(drop["position"]).distance_to(at) <= reach:
					count += int(drop["count"])
			return count
		"light":
			return _light_at(device.id, part)
		"distance":
			return _distance(device.id, at, ahead, reach)
		"touch", "weight":
			return _on_top(device, part, ahead)
	return 0.0


func _people() -> Array[Vector3]:
	var result: Array[Vector3] = [_world.player.position]
	for other: RemotePlayer in _world.sync.others():
		result.append(other.position)
	return result


# In percent: daylight under open sky, or a lamp or fire close by.
func _light_at(id: int, part: Dictionary) -> float:
	var light: float = 0.0
	if _world.host.machines.has_open_sky(id, part):
		light = clampf(_world.sky.clock.sun_height() * 2.0, 0.0, 1.0)
	for other: int in _builds.devices:
		var lamp: Device = _builds.devices[other]
		if lamp.info().has("light") and MachineView.is_shining(lamp) and _builds.is_working(other):
			var far: float = Vector3(_builds.part_now(other)["pos"]).distance_to(part["pos"])
			light = maxf(light, 1.0 - far / float(lamp.info()["light"]["range_m"]))
	return roundf(light * 100.0)


# Metres to what's ahead, or as far as it reaches if nothing is.
func _distance(id: int, at: Vector3, ahead: Vector3, reach: float) -> float:
	var near: float = reach
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(at, at + ahead * reach, 1 | 2)
	query.exclude = _world.builds.bodies_of(id)
	var hit: Dictionary = _world.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		near = at.distance_to(hit["position"])
	for feet: Vector3 in _people():
		var line: PackedVector3Array = Geometry3D.get_closest_points_between_segments(
			at, at + ahead * reach, feet + Vector3.UP * 0.3, feet + Vector3.UP * 1.5
		)
		if line[0].distance_to(line[1]) < _world.player.radius():
			near = minf(near, maxf(at.distance_to(line[0]) - _world.player.radius(), 0.0))
	return snappedf(near, 0.01)


# Players, dropped things and moving builds right in front of it. In kilograms,
# or only yes or no.
func _on_top(device: Device, part: Dictionary, ahead: Vector3) -> Variant:
	var size: Vector3 = part["size"]
	var at: Vector3 = Vector3(part["pos"]) + ahead * (size.y * 0.5 + 0.15)
	_nearby.radius = maxf(size.x, size.z) * 0.5 + 0.1
	var kilograms: float = 0.0
	for feet: Vector3 in _people():
		if at.distance_to(at.clamp(feet - Vector3(0.35, 0, 0.35), feet + Vector3(0.35, 1.8, 0.35))) < _nearby.radius:
			kilograms += float(Parts.moving()["player_kg"])
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = _nearby
	query.transform.origin = at
	query.collision_mask = Builds.LOOSE_LAYER | 2
	query.exclude = _world.builds.bodies_of(device.id)
	var seen: Dictionary[RID, bool] = {}
	for hit: Dictionary in _world.get_world_3d().direct_space_state.intersect_shape(query, 16):
		if not seen.has(hit["rid"]) and hit["collider"] is RigidBody3D:
			seen[hit["rid"]] = true
			kilograms += (hit["collider"] as RigidBody3D).mass
	return kilograms > 0.0 if device.setting("senses") == "touch" else snappedf(kilograms, 0.1)


# --- What signals do ---


# Joints, motors and wheels read their wires by themselves, in Rigs.
func _act(device: Device) -> void:
	match device.kind():
		"lamp", "coal", "pump", "conveyor":
			if has_input(device.id, "on"):
				var is_on: bool = truth(input_of(device.id, "on", true))
				if is_on != device.is_on:
					device.is_on = is_on
					_builds.device_changed.emit(device.id)
		"door":
			if has_input(device.id, "open") and _builds.parts.has(device.id):
				var is_open: bool = truth(input_of(device.id, "open", false))
				# A door never closes on somebody. It tries again a moment later.
				if is_open != device.is_open and (is_open or not _world.is_someone_in([_builds.parts[device.id]])):
					device.is_open = is_open
					_builds.device_changed.emit(device.id)
