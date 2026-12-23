class_name LooseBuilds
extends Node3D
## Lets loose sections fall. The host works out where they go and keeps the
## state up to date; everyone else only follows.

var _world: GameWorld
var _state: BuildState
var _bodies: Dictionary[int, LooseBuild] = {}
var _moved: Dictionary[int, Transform3D] = {}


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
		if body.sleeping and not body.freeze:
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
	if _world == null or _world.host != null:
		return
	for number: int in _bodies:
		var body: LooseBuild = _bodies[number]
		var target: Transform3D = _state.loose[number]["move"]
		var now: Transform3D = body.move_now()
		if not now.is_equal_approx(target):
			body.show_at(now.interpolate_with(target, minf(delta * 12.0, 1.0)))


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
