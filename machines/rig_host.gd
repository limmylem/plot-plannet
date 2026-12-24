class_name RigHost
extends RefCounted
## The host's side of things that move: setting them free, putting them back
## where they were built, and who sits where. How they move is up to Rigs.

const NOTHING_ON_IT: String = "Build something on the orange side first"
const SOMEONE_SITS: String = "Someone is sitting in it"
const TAKEN: String = "Someone sits there already"
const TOO_MANY: String = "This world has %d things running, and that's the most"
const TOO_BIG: String = "That's too big to move: %d parts is the most"
const STILL_WIRED: String = "Take off the cable or wire between the vehicle and the rest first"
const NOT_FREE: String = "There's no room to put it back"


class Rider:
	var seat: int
	## Forward is above 0, and so is right.
	var throttle: float = 0.0
	var steer: float = 0.0
	var is_braking: bool = false


## Everyone who is sitting, by player.
var riders: Dictionary[String, Rider] = {}

var _world: GameWorld
var _host: Host
var _builds: BuildState


func _init(world: GameWorld, host: Host) -> void:
	_world = world
	_host = host
	_builds = world.state.builds


## Sets everything on a joint free, or puts it back where it was built.
func switch(player_id: String, id: int) -> String:
	var root: int = _builds.root_of(id)
	if root == 0:
		return Host.NOT_POSSIBLE
	if _host.is_too_soon(player_id, "rig"):
		return Host.TOO_FAST
	_host.start_wait(player_id, "rig", 0.5)
	return put_back(player_id, root) if _builds.rigs.has(root) else set_free(player_id, root)


func set_free(player_id: String, root: int) -> String:
	var pieces: Dictionary[int, Array] = _builds.parts_on(root)
	if pieces.is_empty():
		return NOTHING_ON_IT
	if _builds.rigs.size() >= int(Parts.moving()["most_moving_builds"]):
		return TOO_MANY % Parts.moving()["most_moving_builds"]
	var ids: Dictionary[int, bool] = {}
	for on: int in pieces:
		for part: Dictionary in pieces[on]:
			ids[part["id"]] = true
	if ids.size() > int(Parts.rules()["parts_per_moving_build"]):
		return TOO_BIG % Parts.rules()["parts_per_moving_build"]
	if _builds.devices[root].joint() == "stand":
		for cable: Dictionary in _builds.cables.values():
			if ids.has(cable["a"]) != ids.has(cable["b"]):
				return STILL_WIRED
	_builds.change(ids.keys(), [])
	for on: int in pieces:
		_builds.set_loose(_builds.new_id(), {
			"parts": pieces[on], "move": Transform3D.IDENTITY, "rig": root, "body": on, "owner": player_id,
		})
	_builds.device_changed.emit(root)
	return ""


func put_back(player_id: String, root: int) -> String:
	if not may_use(player_id, root):
		return MachineHost.NOT_SHARED
	var parts: Array = []
	for number: int in _builds.rigs[root].values():
		parts.append_array(_builds.loose[number]["parts"])
	for rider: Rider in riders.values():
		if _builds.root_of(rider.seat) == root:
			return SOMEONE_SITS
	if _world.is_someone_in(parts):
		return BuildHost.IN_THE_WAY
	_world.builds.make_solid_near(_builds.parts[root]["pos"])
	var links: Dictionary = _world.builds.link(parts, {})
	if not links["is_held"]:
		return NOT_FREE
	for number: int in _builds.rigs[root].values().duplicate():
		_builds.set_loose(number, {})
	_builds.change([], parts)
	for i: int in parts.size():
		_builds.set_welds(parts[i]["id"], links["welds"][i], links["grounded"][i])
	_builds.device_changed.emit(root)
	return ""


## Who set it free may use what's running, and so may those who may build on the
## plot it stands on.
func may_use(player_id: String, root: int) -> bool:
	var numbers: Array = _builds.rigs[root].values()
	if _builds.loose[numbers[0]]["owner"] == player_id:
		return true
	return _is_builder_at(player_id, _builds.part_now(root).get("pos", Vector3.INF))


func _is_builder_at(player_id: String, at: Vector3) -> bool:
	var chunk: Vector2i = _world.gen.chunk_at(at)
	return (
		at.is_finite() and _world.state.land.chunks.has(chunk)
		and _world.state.land.level_of(player_id, chunk) >= Land.Level.BUILDER
	)


# --- Seats ---


## Sits down. The machine checks are already done.
func sit(player_id: String, id: int) -> String:
	for other: String in riders:
		if riders[other].seat == id:
			return "" if other == player_id else TAKEN
	leave(player_id)
	var rider: Rider = Rider.new()
	rider.seat = id
	riders[player_id] = rider
	_world.sync.tell_seat(player_id, id, Vector3.ZERO)
	follow(player_id)
	return ""


## Gets up, next to the seat where there's room.
func leave(player_id: String) -> String:
	if not riders.has(player_id):
		return Host.NOT_POSSIBLE
	var id: int = riders[player_id].seat
	riders.erase(player_id)
	var at: Vector3 = _world.state.player(player_id).position + Vector3.UP * 0.5
	var place: Transform3D = _world.builds.loose.place_of(id)
	if place != Transform3D.IDENTITY:
		at = _way_out(place)
	_world.sync.tell_seat(player_id, 0, at)
	return ""


## Steers what the player sits in. Values from -1 to 1.
func drive(player_id: String, throttle: float, steer: float, is_braking: bool) -> String:
	if not riders.has(player_id) or not is_finite(throttle) or not is_finite(steer):
		return Host.NOT_POSSIBLE
	var rider: Rider = riders[player_id]
	rider.throttle = clampf(throttle, -1.0, 1.0)
	rider.steer = clampf(steer, -1.0, 1.0)
	rider.is_braking = is_braking
	return ""


## The seat a player is in, or 0.
func seat_of(player_id: String) -> int:
	return riders[player_id].seat if riders.has(player_id) else 0


## Keeps everyone in their seat as it moves, and lets them out if it's gone.
func follow_all() -> void:
	for player_id: String in riders.keys():
		if not _builds.devices.has(riders[player_id].seat) or not _builds.is_working(riders[player_id].seat):
			leave(player_id)
		else:
			follow(player_id)


func follow(player_id: String) -> void:
	var at: Vector3 = Player.feet_in(_world.builds.loose.place_of(riders[player_id].seat))
	_world.state.player(player_id).position = at
	Net.seat_at(player_id, at)


# Beside the seat, or else behind, in front of or above it: the first place where
# nothing is in the way.
func _way_out(place: Transform3D) -> Vector3:
	var out: float = Parts.moving()["get_out_m"]
	var side: Vector3 = Vector3(place.basis.x.x, 0.0, place.basis.x.z).normalized()
	if side == Vector3.ZERO:
		side = Vector3.RIGHT
	var back: Vector3 = side.cross(Vector3.UP)
	var body: CapsuleShape3D = CapsuleShape3D.new()
	body.radius = _world.player.radius()
	body.height = 1.8
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = body
	query.collision_mask = 1
	query.exclude = [_world.player.get_rid()]
	for far: float in [1.0, 1.6, 2.4]:
		for way: Vector3 in [side, -side, back, -back]:
			var at: Vector3 = place.origin + way * out * far
			for up: float in [0.0, 0.5, 1.0]:
				query.transform.origin = at + Vector3.UP * (up + 0.6)
				if _world.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty() and (
					not _world.is_inside_ground(at + Vector3.UP * (up - 0.3))
				):
					return at + Vector3.UP * (up - 0.25)
	return place.origin + Vector3.UP * 1.5
