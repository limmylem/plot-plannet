class_name Belts
extends RefCounted
## The host's side of conveyors: things that ride to the end go into a chest or a
## machine that stands there, and a chest at the start is emptied onto the belt.
## The riding itself is done by the physics engine.

var _world: GameWorld
var _builds: BuildState
var _data: Dictionary
var _since: float = 0.0


func _init(world: GameWorld) -> void:
	_world = world
	_builds = world.state.builds
	_data = Parts.moving()["belt"]


## How fast things on a conveyor move, in the world. Zero if it stands still.
static func speed_of(device: Device, part: Dictionary) -> Vector3:
	if device == null or device.kind() != "conveyor" or not device.is_on or device.power < 0.05:
		return Vector3.ZERO
	return Basis(part["rot"]) * Vector3.FORWARD * float(device.setting("speed")) * snappedf(device.power, 0.25)


func pass_time(delta: float) -> void:
	_since += delta
	if _since < float(_data["tick_s"]):
		return
	for id: int in _builds.devices:
		var device: Device = _builds.devices[id]
		if device.kind() == "conveyor" and _builds.parts.has(id):
			if speed_of(device, _builds.parts[id]) != Vector3.ZERO:
				_run(device, _builds.parts[id], _since)
	_since = 0.0


func _run(device: Device, part: Dictionary, seconds: float) -> void:
	var size: Vector3 = part["size"]
	var place: Transform3D = Parts.place_of(part)
	var end: Vector3 = place * Vector3(0.0, size.y * 0.5 + 0.15, -size.z * 0.5)
	var into: Device = _machine_at(place * Vector3(0.0, 0.1, -size.z * 0.5 - 0.15), device.id)
	if into == null:
		into = _machine_at(place * Vector3(0.0, size.y * 0.5 + 0.2, -size.z * 0.5 - 0.15), device.id)
	if into != null:
		for number: int in _world.state.drops.keys():
			var drop: Dictionary = _world.state.drops[number]
			if Vector3(drop["position"]).distance_to(end) < float(_data["reach_m"]) and MachineHost.accepts(into, drop["id"]):
				var count: int = mini(drop["count"], into.store.room_for(drop["id"]))
				if count > 0 and into.store.add(drop["id"], count, drop.get("state", {})):
					_world.state.set_drop_count(number, int(drop["count"]) - count)
					_builds.device_changed.emit(into.id)

	device.progress += seconds
	if device.progress < float(_data["take_every_s"]) or device.setting("takes") != "yes":
		return
	device.progress = 0.0
	var from: Device = _machine_at(place * Vector3(0.0, 0.1, size.z * 0.5 + 0.15), device.id)
	if from == null:
		from = _machine_at(place * Vector3(0.0, size.y * 0.5 + 0.2, size.z * 0.5 + 0.15), device.id)
	if from == null:
		return
	var start: Vector3 = place * Vector3(0.0, size.y * 0.5 + 0.2, size.z * 0.5 - 0.2)
	for drop: Dictionary in _world.state.drops.values():
		# Wait until the last thing is out of the way.
		if Vector3(drop["position"]).distance_to(start) < float(_data["reach_m"]):
			return
	var what: String = _first_in(from.store)
	if not what.is_empty():
		var count: int = mini(from.store.count_of(what), int(_data["bunch"]) if Items.is_material(what) else 1)
		var state: Dictionary = from.store.state_of(what)
		if from.store.remove(what, count):
			_world.state.add_drop(what, count, start, state)
			_builds.device_changed.emit(from.id)


# The chest or machine that holds things at this point, or null.
func _machine_at(at: Vector3, but_not: int) -> Device:
	for id: int in _builds.parts_in(AABB(at, Vector3.ZERO)):
		var device: Device = _builds.devices.get(id)
		if id == but_not or device == null or device.store == null:
			continue
		if PartShape.of(_builds.parts[id]).box.grow(0.05).has_point(Parts.place_of(_builds.parts[id]).affine_inverse() * at):
			return device
	return null


func _first_in(store: Inventory) -> String:
	for id: String in store.materials:
		if store.count_of(id) > 0:
			return id
	for slot: Dictionary in store.slots:
		if not slot.is_empty():
			return slot["id"]
	return ""
