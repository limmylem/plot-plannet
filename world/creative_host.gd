class_name CreativeHost
extends RefCounted
## The host's side of creative mode, for trying things out: free building, any
## item, any time of day, and going anywhere. Only the host turns it on, and then
## it's for everyone in the world.

const OFF: String = "Creative mode is off"
const NOT_HOST: String = "Only the host can turn creative mode on or off"
const NOT_FOUND: String = "There is nothing like that on this planet"
## How far to look for a kind of land, in steps of this many metres.
const LOOK_STEP_M: float = 64.0
const EXAMPLE_AHEAD_M: float = 7.0
const MONEY_CENTS: int = 1000000
## Times of day: how much of the day has passed, with 1 for sunset.
const TIMES: Dictionary[String, float] = {"morning": 0.12, "noon": 0.5, "evening": 0.93, "night": 1.5}

var _world: GameWorld
var _host: Host
var _state: WorldState


func _init(world: GameWorld, host: Host) -> void:
	_world = world
	_host = host
	_state = world.state


func handle(player_id: String, what: String, which: String) -> String:
	if what == "switch":
		if player_id != GameWorld.LOCAL_PLAYER:
			return NOT_HOST
		_state.set_creative(which == "on", _state.has_free_power)
		return ""
	if not _state.is_creative:
		return OFF
	match what:
		"power":
			_state.set_creative(true, which == "on")
		"give":
			return _give(player_id, which)
		"empty":
			_state.player(player_id).inventory.empty()
		"money":
			_state.player(player_id).change_money(MONEY_CENTS)
		"time":
			return _set_time(which)
		"go":
			return _go(player_id, which)
		"design":
			return _give_design(player_id, which)
		"example":
			return _build_example(player_id, which)
		_:
			return Host.NOT_POSSIBLE
	return ""


func _give(player_id: String, id: String) -> String:
	if not Items.exists(id):
		return Host.NOT_POSSIBLE
	var bag: Inventory = _state.player(player_id).inventory
	var count: int = mini(bag.room_for(id), 500 if Items.is_material(id) else Items.stack_size(id))
	return "" if count > 0 and bag.add(id, count) else Host.BACKPACK_FULL


# A ready-made item, with its blueprint so that it can be made again.
func _give_design(player_id: String, which: String) -> String:
	if not ExampleItems.NAMES.has(which):
		return Host.NOT_POSSIBLE
	var design: Dictionary = ExampleItems.print_of(which)
	_state.library.add(design)
	if not _state.library.has(player_id, design["id"]):
		_state.library.set_owned(player_id, design["id"], true)
	return "" if _state.player(player_id).inventory.add(design["id"], 1) else Host.BACKPACK_FULL


# Always forward to the next time it's that late, so that nothing runs backwards.
func _set_time(which: String) -> String:
	if not TIMES.has(which):
		return Host.NOT_POSSIBLE
	var clock: DayClock = _world.sky.clock
	var goal: float = clock.daylight_minutes * minf(TIMES[which], 1.0)
	if TIMES[which] > 1.0:
		goal += clock.night_minutes * (TIMES[which] - 1.0)
	_state.minutes += fposmod(goal - _state.minutes, _state.day_minutes)
	_world.sync.tell_time()
	return ""


func _go(player_id: String, where: String) -> String:
	var at: Vector3 = _place(player_id, where)
	if at == Vector3.INF:
		return NOT_FOUND
	at.y = maxf(_world.gen.height_at(at.x, at.z), _world.gen.sea_level) + 1.5
	_host.rigs.leave(player_id)
	_world.put_player(player_id, at)
	return ""


func _place(player_id: String, where: String) -> Vector3:
	var gen: WorldGen = _world.gen
	var from: Vector3 = _state.player(player_id).position
	if player_id == GameWorld.LOCAL_PLAYER:
		from = _world.player.position
	match where:
		"start":
			return gen.find_start()
		"post":
			var best: Vector3 = Vector3.INF
			for post: Transform3D in gen.posts:
				var front: Vector3 = post.origin + post.basis.z * 9.0
				if front.distance_to(from) < best.distance_to(from):
					best = front
			return best
		"plot":
			for chunk: Vector2i in _state.land.chunks:
				if _state.land.owner_of(chunk) == player_id:
					return Vector3(chunk.x + 0.5, 0.0, chunk.y + 0.5) * gen.chunk_size
			return Vector3.INF
		"oil":
			return _look_around(from, func(at: Vector3) -> Vector3:
				var spots: Array[Vector3] = gen.oil_in_chunk(gen.chunk_at(at))
				return spots[0] + Vector3(4, 0, 0) if not spots.is_empty() else Vector3.INF)
	return _look_around(from, func(at: Vector3) -> Vector3:
		var is_right: bool = gen.biome_id(gen.column_at(at.x, at.z).biome) == where
		return at if is_right and gen.height_at(at.x, at.z) > gen.sea_level + 1.0 else Vector3.INF)


# Looks in wider and wider rings, and takes the first place that fits.
func _look_around(from: Vector3, look: Callable) -> Vector3:
	var middle: Vector3 = Vector3(from.x, 0.0, from.z)
	for ring: int in ceili(_world.gen.half_size * 2.0 / LOOK_STEP_M):
		for i: int in range(-ring, ring + 1):
			for side: Vector2 in [Vector2(i, -ring), Vector2(i, ring), Vector2(-ring, i), Vector2(ring, i)]:
				var at: Vector3 = middle + Vector3(side.x, 0.0, side.y) * LOOK_STEP_M
				if not _world.gen.is_inside(at.x, at.z):
					continue
				var found: Vector3 = look.call(at)
				if found != Vector3.INF:
					return found
	return Vector3.INF


# Builds a finished example in front of the player, charged and ready to use.
func _build_example(player_id: String, id: String) -> String:
	var parts: Array[Dictionary] = ExampleBuilds.parts_of(id)
	if parts.is_empty():
		return Host.NOT_POSSIBLE
	var saved: PlayerState = _state.player(player_id)
	var yaw: float = _world.player.rotation.y if player_id == GameWorld.LOCAL_PLAYER else saved.yaw
	yaw = snappedf(yaw, PI / 2.0)
	var middle: Vector3 = _world.eye_of(player_id) + Vector3.FORWARD.rotated(Vector3.UP, yaw) * EXAMPLE_AHEAD_M
	middle = middle.snapped(Vector3.ONE * 0.5)
	middle.y = INF
	for corner: Vector3 in [Vector3(1, 0, 1), Vector3(-1, 0, 1), Vector3(1, 0, -1), Vector3(-1, 0, -1)]:
		middle.y = minf(middle.y, _world.gen.height_at(middle.x + corner.x * 0.6, middle.z + corner.z * 0.6))
	if id != "kart":
		# The player should see the front.
		yaw += PI
		middle.y += 0.1
	var move: Transform3D = Transform3D(Basis(Vector3.UP, yaw), middle)
	for i: int in parts.size():
		parts[i] = Parts.moved(parts[i], move)
	var before: int = _state.builds.new_id()
	var reason: String = _host.building.build(player_id, [], parts)
	if not reason.is_empty():
		return reason
	var first: int = before + 1
	for wire: Array in ExampleBuilds.wires_of(id):
		_host.end_wait(player_id, "build")
		if wire[2] == "":
			_host.building.lay_cable(player_id, first + wire[0], first + wire[1])
		else:
			_host.building.lay_wire(player_id, first + wire[0], first + wire[1], wire[2])
	for setting: Array in ExampleBuilds.settings_of(id):
		_state.builds.devices[first + setting[0]].set_up(setting[1], setting[2])
	for i: int in parts.size():
		var device: Device = _state.builds.devices.get(first + i)
		if device != null and device.kind() == "battery":
			device.charge = device.info()["joules"]
	return _host.rigs.set_free(player_id, first + ExampleBuilds.root_of(id))
