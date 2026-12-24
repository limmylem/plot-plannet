class_name LooseBuilds
extends Node3D
## Lets loose sections fall. The host works out where they go and keeps the
## state up to date; everyone else only follows.
##
## Things that run are shown a moment late on other computers. That way there are
## always two places to glide between, and nobody sees a stutter.

var _world: GameWorld
var _state: BuildState
var _bodies: Dictionary[int, LooseBuild] = {}
var _moved: Dictionary[int, Transform3D] = {}
var _running: Dictionary[int, Transform3D] = {}
## The running pieces that moved when it was last asked.
var _was_moving: Dictionary[int, bool] = {}
## Where running pieces were, as the host said: number to [time, place], ...
var _seen: Dictionary[int, Array] = {}
## How far this computer's clock is ahead of the host's news, in seconds.
var _behind: float = INF


func setup(world: GameWorld) -> void:
	_world = world
	_state = world.state.builds
	_state.loose_changed.connect(_on_changed)
	for number: int in _state.loose:
		_on_changed(number)


func _physics_process(_delta: float) -> void:
	if _world == null or _world.host == null:
		return
	for number: int in _bodies:
		var body: LooseBuild = _bodies[number]
		body.note_step()
		if body.sleeping and not body.freeze:
			continue
		if body.is_running:
			# Rigs decides when it moves, because all its pieces have to start together.
			if not body.freeze and not body.move_now().is_equal_approx(_state.loose[number]["move"]):
				_state.loose[number]["move"] = body.move_now()
				_running[number] = body.transform
			continue
		# Only where everything it could land on is there.
		body.freeze = not (
			_world.is_ground_editable(body.position, 8.0) and _world.is_ground_ready(body.position)
			and _world.builds.is_solid_near(body.position)
		)
		if body.freeze:
			continue
		_keep_out_of_ground(body)
		var move: Transform3D = body.move_now()
		if not move.is_equal_approx(_state.loose[number]["move"]):
			_state.loose[number]["move"] = move
			_moved[number] = move


func _process(delta: float) -> void:
	if _world == null:
		return
	if _world.host != null:
		for body: LooseBuild in _bodies.values():
			body.show_between(Engine.get_physics_interpolation_fraction())
		return
	var now_ms: float = Time.get_ticks_usec() / 1000000.0
	for number: int in _bodies:
		var body: LooseBuild = _bodies[number]
		if body.is_running:
			if _seen.has(number):
				_glide(body, _seen[number], now_ms - _behind - float(Parts.moving()["show_late_s"]))
			continue
		var target: Transform3D = _state.loose[number]["move"]
		var now: Transform3D = body.move_now()
		if not now.is_equal_approx(target):
			body.show_at(now.interpolate_with(target, minf(delta * 12.0, 1.0)))


# Shows a piece where it was at this moment, between two places the host sent.
func _glide(body: LooseBuild, places: Array, time: float) -> void:
	while places.size() > 1 and float(places[1][0]) <= time:
		places.pop_front()
	var from: Transform3D = places[0][1]
	if places.size() == 1 or time <= float(places[0][0]):
		body.transform = from
		return
	var share: float = (time - float(places[0][0])) / (float(places[1][0]) - float(places[0][0]))
	body.transform = from.interpolate_with(places[1][1], share)


## News from the host about where running pieces are.
func show_running(time: float, places: Dictionary) -> void:
	var here: float = Time.get_ticks_usec() / 1000000.0 - time
	# Follow the fastest news. Slower ones only had a slower trip.
	_behind = here if here < _behind or here > _behind + 1.0 else _behind + (here - _behind) * 0.01
	for number: int in places:
		if not _bodies.has(number) or not _bodies[number].is_running:
			continue
		var place: Transform3D = Transform3D(Basis(places[number][1]), places[number][0])
		_state.loose[number]["move"] = place * Transform3D(Basis.IDENTITY, -_bodies[number].pivot())
		if not _seen.has(number):
			_seen[number] = [[time - 0.05, _bodies[number].transform]]
		if time > float(_seen[number][-1][0]):
			# After a rest, don't glide slowly from where it stood long ago.
			if time - float(_seen[number][-1][0]) > 0.2:
				_seen[number].append([time - 0.05, _seen[number][-1][1]])
			_seen[number].append([time, place])


## The running pieces that moved since the last time this was asked: number to
## place and rotation. The ones that just stopped go in "stopped".
func take_running(stopped: Dictionary) -> Dictionary:
	var moved: Dictionary = {}
	for number: int in _running:
		if _bodies.has(number):
			moved[number] = [_running[number].origin, _running[number].basis.get_rotation_quaternion()]
	for number: int in _was_moving:
		if not moved.has(number) and _bodies.has(number):
			var place: Transform3D = _bodies[number].transform
			stopped[number] = [place.origin, place.basis.get_rotation_quaternion()]
	_was_moving.clear()
	for number: int in moved:
		_was_moving[number] = true
	_running.clear()
	return moved


## Where a part is shown now, also while it moves. Transform3D.IDENTITY if it's gone.
## Where a part is on the screen.
func place_of(id: int) -> Transform3D:
	if _state.parts.has(id):
		return Parts.place_of(_state.parts[id])
	var body: LooseBuild = body_of(_state.loose_with(id))
	return body.shown_now() * Parts.place_of(_state.part_built(id)) if body != null else Transform3D.IDENTITY


## Where someone sits in this seat now. Transform3D.IDENTITY if it's gone.
func seat_of(id: int) -> Transform3D:
	var place: Transform3D = place_of(id)
	if place == Transform3D.IDENTITY:
		return place
	return place * Device.seat_in(_state.part_built(id)["mat"])


func body_of(number: int) -> LooseBuild:
	return _bodies.get(number)


## The sections that moved since the last time this was asked.
func take_moved() -> Dictionary[int, Transform3D]:
	var moved: Dictionary[int, Transform3D] = _moved.duplicate()
	_moved.clear()
	return moved


func wake_near(at: Vector3, distance: float) -> void:
	for body: LooseBuild in _bodies.values():
		if body.position.distance_to(at) < distance + 12.0:
			body.sleeping = false


func _on_changed(number: int) -> void:
	var speed: Vector3 = Vector3.ZERO
	var spin: Vector3 = Vector3.ZERO
	if _bodies.has(number):
		speed = _bodies[number].linear_velocity
		spin = _bodies[number].angular_velocity
		_bodies[number].free()
		_bodies.erase(number)
	_seen.erase(number)
	if not _state.loose.has(number):
		return
	var body: LooseBuild = LooseBuild.new()
	body.setup(_state.loose[number])
	add_child(body)
	body.linear_velocity = speed
	body.angular_velocity = spin
	_bodies[number] = body


# The ground is only a thin skin to the physics. Anything that gets under it is
# lifted back out.
func _keep_out_of_ground(body: LooseBuild) -> void:
	if _world.ground_distance(body.position) < -1.0 and _world.is_solid(body.position + Vector3.UP):
		body.position.y += 1.0
		body.linear_velocity = Vector3.ZERO
