class_name Rigs
extends Node3D
## Moves what was set free. The host works out joints, motors and wheels with the
## physics engine. Everyone else is only shown the result.

## Checking the ground under everything takes a while, so it's done in turns.
const CHECK_TICKS: int = 5


## One joint between two pieces, or between a piece and what stands.
class Link:
	var id: int
	var kind: String
	var joint: RID
	## Null if this side stands still.
	var from: LooseBuild
	var to: LooseBuild
	## The joint seen from each side. For something that stands, from the world.
	var from_frame: Transform3D
	var to_frame: Transform3D
	var goal: float = 0.0

	## How far "to" has moved from where it was built, seen from "from".
	func offset() -> Transform3D:
		var a: Transform3D = from_frame if from == null else from.transform * from_frame
		return a.affine_inverse() * (to.transform * to_frame)

	## Turned this far, in radians. Only for joints that turn.
	func angle() -> float:
		var turned: Vector3 = offset().basis.x
		return -atan2(turned.y, turned.x)


class Wheel:
	var id: int
	var body: LooseBuild
	var at: Vector3
	var axle: Vector3
	var radius: float
	var steer: float = 0.0
	var is_touching: bool = false


class Rig:
	var root: int
	var bodies: Array[LooseBuild] = []
	var links: Array[Link] = []
	var wheels: Array[Wheel] = []
	## Seats that steer, because a steering wheel is close by.
	var driver_seats: Array[int] = []
	## Steering wheel to the seat behind it.
	var seat_behind: Dictionary[int, int] = {}
	var mass: float = 0.0
	var is_vehicle: bool = false
	var is_ready: bool = false
	var speeds: Array[Vector3] = []
	## Its own bodies, and the stand it was built on. Wheels don't roll on those.
	var own: Array[RID] = []
	var stand: Array[RID] = []


var rigs: Dictionary[int, Rig] = {}
## How far each wheel is turned, in radians, for drawing it.
var steering: Dictionary[int, float] = {}

var _world: GameWorld
var _state: BuildState
var _data: Dictionary
var _changed: Dictionary[int, bool] = {}
var _tick: int = 0


func setup(world: GameWorld) -> void:
	_world = world
	_state = world.state.builds
	_data = Parts.moving()
	for root: int in _state.rigs:
		_changed[root] = true
	# Before the bodies are made again, so that no joint is left without one.
	_state.loose_changed.connect(_on_loose_changed)


func _exit_tree() -> void:
	for root: int in rigs.keys():
		_forget(root)


func _on_loose_changed(number: int) -> void:
	for root: int in rigs.keys():
		if not _state.rigs.has(root) or number in _state.rigs[root].values():
			_forget(root)
	var section: Dictionary = _state.loose.get(number, {})
	if section.has("rig"):
		_changed[section["rig"]] = true


## Starts again with what's set now, without moving anything.
func set_up_again(root: int) -> void:
	if _state.rigs.has(root):
		_changed[root] = true


func _forget(root: int) -> void:
	for link: Link in rigs[root].links:
		PhysicsServer3D.free_rid(link.joint)
	for wheel: Wheel in rigs[root].wheels:
		steering.erase(wheel.id)
	rigs.erase(root)


func _physics_process(delta: float) -> void:
	if _world == null or _world.host == null or not _world.is_loaded:
		return
	for root: int in _changed.keys():
		_changed.erase(root)
		if rigs.has(root):
			_forget(root)
		if _state.rigs.has(root):
			_build(root)
	_tick += 1
	for root: int in rigs:
		var rig: Rig = rigs[root]
		if (_tick + root) % CHECK_TICKS == 0 or not rig.is_ready:
			_check_ground(rig)
		if not rig.is_ready:
			continue
		for link: Link in rig.links:
			_run_link(link)
		if not rig.wheels.is_empty():
			_run_wheels(rig, delta)
	_push()
	_world.host.rigs.follow_all()


# --- Putting it together ---


func _build(root: int) -> void:
	var rig: Rig = Rig.new()
	rig.root = root
	var loose: LooseBuilds = _world.builds.loose
	var pieces: Dictionary = _state.rigs[root]
	var steering_wheels: Array[Array] = []
	var seats: Array[Array] = []
	rig.is_vehicle = _state.devices.has(root) and _state.devices[root].joint() == "stand"
	for on: int in pieces:
		var body: LooseBuild = loose.body_of(pieces[on])
		rig.bodies.append(body)
		rig.own.append(body.get_rid())
		rig.speeds.append(Vector3.ZERO)
		rig.mass += body.mass
		body.can_sleep = true
		body.linear_damp = 0.0 if rig.is_vehicle else 0.1
		body.angular_damp = 0.3
		if not rig.is_vehicle and not _state.devices[on].joint() in ["rope", "ball", "spring"]:
			# It hangs from something that stands, and often fits it exactly. So it
			# never gets stuck on what stands, only on what's loose.
			body.collision_mask = Builds.LOOSE_LAYER | 2
		for part: Dictionary in body.parts:
			if not Parts.is_device(part) or not _state.devices.has(part["id"]):
				continue
			match _state.devices[part["id"]].kind():
				"wheel":
					var wheel: Wheel = Wheel.new()
					wheel.id = part["id"]
					wheel.body = body
					wheel.at = Vector3(part["pos"]) - body.pivot()
					wheel.axle = Basis(part["rot"]).y
					wheel.radius = maxf(part["size"].x, part["size"].z) * 0.5
					rig.wheels.append(wheel)
				"seat":
					seats.append([part["id"], body, part["pos"]])
				"steering":
					steering_wheels.append([body, part["pos"], part["id"]])
	# Only the seat closest to a steering wheel steers. The others are for passengers.
	for control: Array in steering_wheels:
		var closest: int = 0
		var nearest: float = _data["controls_within_m"]
		for seat: Array in seats:
			var away: float = Vector3(control[1]).distance_to(seat[2])
			if control[0] == seat[1] and away < nearest - 0.001:
				nearest = away
				closest = seat[0]
		if closest > 0:
			rig.seat_behind[control[2]] = closest
			if closest not in rig.driver_seats:
				rig.driver_seats.append(closest)
	for body: LooseBuild in rig.bodies:
		for other: LooseBuild in rig.bodies:
			if body != other:
				body.add_collision_exception_with(other)
	for on: int in pieces:
		if on == root and rig.is_vehicle:
			continue
		var part: Dictionary = _state.part_built(on)
		var from: LooseBuild = loose.body_of(_state.loose_with(on)) if _state.loose_with(on) > 0 else null
		rig.links.append(_make_link(part, from, loose.body_of(pieces[on])))
	rigs[root] = rig


func _make_link(part: Dictionary, from: LooseBuild, to: LooseBuild) -> Link:
	var link: Link = Link.new()
	link.id = part["id"]
	link.kind = _state.devices[link.id].joint()
	link.from = from
	link.to = to
	var size: Vector3 = part["size"]
	# Turning joints turn around the frame's z, and pushing ones along its y or x.
	var turn: Basis = Basis.IDENTITY
	var up: float = 0.0
	match link.kind:
		"hinge":
			turn = Basis(Vector3.UP, Vector3.BACK, Vector3.RIGHT)
		"axle", "motor":
			turn = Basis(Vector3.BACK, Vector3.RIGHT, Vector3.UP)
		"rope":
			# It swings around the end where it's tied.
			up = -size.y * 0.5
		"spring":
			up = size.y * 0.5
	var frame: Transform3D = Parts.place_of(part) * Transform3D(turn, Vector3.UP * up)
	link.from_frame = frame if from == null else Transform3D(Basis.IDENTITY, -from.pivot()) * frame
	link.to_frame = Transform3D(Basis.IDENTITY, -to.pivot()) * frame
	link.joint = PhysicsServer3D.joint_create()
	var other: RID = RID() if from == null else from.get_rid()
	if link.kind in ["hinge", "axle", "motor"]:
		PhysicsServer3D.joint_make_hinge(link.joint, to.get_rid(), link.to_frame, other, link.from_frame)
		if link.kind == "hinge":
			var limit: float = deg_to_rad(float(_state.devices[link.id].setting("limit")))
			PhysicsServer3D.hinge_joint_set_param(link.joint, PhysicsServer3D.HINGE_JOINT_LIMIT_LOWER, -limit)
			PhysicsServer3D.hinge_joint_set_param(link.joint, PhysicsServer3D.HINGE_JOINT_LIMIT_UPPER, limit)
			PhysicsServer3D.hinge_joint_set_flag(link.joint, PhysicsServer3D.HINGE_JOINT_FLAG_USE_LIMIT, true)
	elif link.kind in ["rope", "ball"]:
		PhysicsServer3D.joint_make_pin(
			link.joint, to.get_rid(), link.to_frame.origin, other, link.from_frame.origin
		)
	else:
		PhysicsServer3D.joint_make_generic_6dof(link.joint, to.get_rid(), link.to_frame, other, link.from_frame)
		_set_up_freedom(link, size)
	PhysicsServer3D.joint_disable_collisions_between_bodies(link.joint, true)
	return link


# What a pushing or hanging joint lets go of. The rest stays locked.
func _set_up_freedom(link: Link, size: Vector3) -> void:
	for axis: int in 3:
		var reach: float = 0.0
		if axis == push_axis(link.kind):
			reach = size.y * 0.8 if link.kind == "spring" else float(_state.devices[link.id].setting("distance"))
		_set_axis(link.joint, axis, PhysicsServer3D.G6DOF_JOINT_LINEAR_LOWER_LIMIT, -reach)
		_set_axis(link.joint, axis, PhysicsServer3D.G6DOF_JOINT_LINEAR_UPPER_LIMIT, reach)
		_set_axis(link.joint, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_LOWER_LIMIT, 0.0)
		_set_axis(link.joint, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_UPPER_LIMIT, 0.0)
		PhysicsServer3D.generic_6dof_joint_set_flag(
			link.joint, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_LIMIT, true
		)
		PhysicsServer3D.generic_6dof_joint_set_flag(
			link.joint, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT, true
		)


## 0 for joints that move along x, 1 along y, and -1 for the rest.
static func push_axis(kind: String) -> int:
	return 0 if kind == "slider" else (1 if kind in ["piston", "spring"] else -1)


func _set_axis(joint: RID, axis: int, param: int, value: float) -> void:
	PhysicsServer3D.generic_6dof_joint_set_param(joint, axis, param as PhysicsServer3D.G6DOFJointAxisParam, value)


# --- Moving ---


# Nothing moves before everything it could land on is there. All pieces wait for
# each other, or the joints would be torn apart.
func _check_ground(rig: Rig) -> void:
	var is_ready: bool = true
	for body: LooseBuild in rig.bodies:
		is_ready = is_ready and (
			_world.is_ground_editable(body.position, 8.0) and _world.is_ground_ready(body.position)
			and _world.builds.is_solid_near(body.position)
		)
	if is_ready == rig.is_ready:
		if is_ready:
			_forget_stand(rig)
			if rig.is_vehicle:
				_keep_out_of_ground(rig)
		return
	rig.is_ready = is_ready
	if is_ready:
		_forget_stand(rig)
	for i: int in rig.bodies.size():
		if not is_ready:
			rig.speeds[i] = rig.bodies[i].linear_velocity
		rig.bodies[i].freeze = not is_ready
		if is_ready:
			rig.bodies[i].linear_velocity = rig.speeds[i]
			rig.bodies[i].sleeping = false


# A vehicle falls through its own stand, down onto its wheels. And nothing gets
# stuck on the joint it hangs from.
func _forget_stand(rig: Rig) -> void:
	var stand: Array[RID] = _world.builds.bodies_of(rig.root)
	if stand == rig.stand:
		return
	rig.stand = stand
	for body: LooseBuild in rig.bodies:
		for other: RID in stand:
			PhysicsServer3D.body_add_collision_exception(body.get_rid(), other)


func _keep_out_of_ground(rig: Rig) -> void:
	for body: LooseBuild in rig.bodies:
		if _world.ground_distance(body.position) < -1.0 and _world.is_solid(body.position + Vector3.UP):
			for other: LooseBuild in rig.bodies:
				other.position.y += 1.0
				other.linear_velocity = Vector3.ZERO
			return


func _run_link(link: Link) -> void:
	var device: Device = _state.devices[link.id]
	match link.kind:
		"hinge", "axle":
			# A little friction, so that nothing swings forever.
			_turn(link, 0.0, _data["hold_newton_metres"])
		"motor":
			_run_motor(link, device)
		"piston", "slider":
			_run_piston(link, device)
		"spring":
			_run_spring(link, device)


func _run_motor(link: Link, device: Device) -> void:
	var logic: LogicHost = _world.host.logic
	var amount: float = logic.number(logic.input_of(device.id, "run", 0.0))
	var most: float = float(device.info()["newton_metres"]) * Vector3(_state.part_built(device.id)["size"]).x / 0.4
	var speed: float = 0.0
	if device.setting("mode") == "angle":
		link.goal = deg_to_rad(float(device.setting("angle"))) * clampf(amount, -1.0, 1.0)
		var missing: float = angle_difference(link.angle(), link.goal)
		speed = clampf(missing * float(_data["joint_stiffness"]), -1.0, 1.0) * absf(float(device.setting("speed"))) * TAU / 60.0
		if absf(missing) < 0.01:
			speed = 0.0
	else:
		speed = float(device.setting("speed")) * TAU / 60.0 * clampf(amount, -1.0, 1.0)
	device.wants = device.info()["watts"] if absf(speed) > 0.01 else 0.0
	_turn(link, speed * device.power, most)
	if absf(speed) > 0.01:
		_wake(link)


func _run_piston(link: Link, device: Device) -> void:
	var logic: LogicHost = _world.host.logic
	var axis: int = push_axis(link.kind)
	var out: float = clampf(logic.number(logic.input_of(device.id, "out", 0.0)), 0.0, 1.0)
	link.goal = out * float(device.setting("distance"))
	var missing: float = link.goal - link.offset().origin[axis]
	var most: float = device.setting("speed")
	var speed: float = clampf(missing * float(_data["joint_stiffness"]), -most, most)
	if absf(missing) < 0.004:
		speed = 0.0
	device.wants = device.info()["watts"] if absf(speed) > 0.02 else 0.0
	# Without power it stays where it is.
	speed *= device.power
	_set_axis(link.joint, axis, PhysicsServer3D.G6DOF_JOINT_LINEAR_MOTOR_TARGET_VELOCITY, speed)
	_set_axis(link.joint, axis, PhysicsServer3D.G6DOF_JOINT_LINEAR_MOTOR_FORCE_LIMIT, device.info()["newtons"])
	PhysicsServer3D.generic_6dof_joint_set_flag(
		link.joint, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_MOTOR, true
	)
	if absf(speed) > 0.02:
		_wake(link)


# As stiff as it takes to make what it carries swing this often in a second.
func _run_spring(link: Link, device: Device) -> void:
	var mass: float = link.to.mass if link.from == null else (
		link.to.mass * link.from.mass / (link.to.mass + link.from.mass)
	)
	var rate: float = TAU * float(device.setting("stiff"))
	var way: Vector3 = (link.to.transform * link.to_frame).basis.y
	var speed: float = link.to.linear_velocity.dot(way)
	if link.from != null:
		speed -= link.from.linear_velocity.dot(way)
	var push: float = mass * (-rate * rate * link.offset().origin.y - 0.5 * rate * speed)
	# It carries what's on it when it's at rest.
	push += link.to.mass * 9.8 * way.y
	link.to.apply_force(way * push, link.to.transform.basis * link.to_frame.origin)
	if link.from != null:
		link.from.apply_force(-way * push, link.from.transform.basis * link.from_frame.origin)


func _turn(link: Link, speed: float, torque: float) -> void:
	PhysicsServer3D.hinge_joint_set_param(
		link.joint, PhysicsServer3D.HINGE_JOINT_MOTOR_TARGET_VELOCITY, speed
	)
	PhysicsServer3D.hinge_joint_set_param(
		link.joint, PhysicsServer3D.HINGE_JOINT_MOTOR_MAX_IMPULSE, torque / Engine.physics_ticks_per_second
	)
	PhysicsServer3D.hinge_joint_set_flag(link.joint, PhysicsServer3D.HINGE_JOINT_FLAG_ENABLE_MOTOR, true)


func _wake(link: Link) -> void:
	link.to.sleeping = false
	if link.from != null:
		link.from.sleeping = false


## The joint that a device is, if it runs now.
## The seat that this steering wheel is for, or 0.
func seat_behind(id: int) -> int:
	var root: int = _state.root_of(id)
	return rigs[root].seat_behind.get(id, 0) if rigs.has(root) else 0


func link_of(id: int) -> Link:
	var root: int = _state.root_of(id)
	if rigs.has(root):
		for link: Link in rigs[root].links:
			if link.id == id:
				return link
	return null


# Each wheel stands on the ground through a spring, holds on sideways, and pushes
# along the way it rolls. So power, mass and wheel size decide how fast it goes.
func _run_wheels(rig: Rig, delta: float) -> void:
	var logic: LogicHost = _world.host.logic
	var about: Dictionary = _data["wheel"]
	var driver: RigHost.Rider = null
	var seat: int = rig.driver_seats[0] if not rig.driver_seats.is_empty() else 0
	for rider: RigHost.Rider in _world.host.rigs.riders.values():
		if rider.seat in rig.driver_seats:
			driver = rider
			seat = rider.seat
			break
	var forward: Vector3 = Vector3.FORWARD
	if seat > 0:
		forward = Basis(_state.part_now(seat)["rot"]) * Device.seat_in(_state.part_built(seat)["mat"]).basis * Vector3.FORWARD
	else:
		forward = rig.wheels[0].body.basis * rig.wheels[0].axle.cross(Vector3.UP)
	var middle: float = 0.0
	for wheel: Wheel in rig.wheels:
		middle += (wheel.body.transform * wheel.at).dot(forward) / rig.wheels.size()
	var share: float = rig.mass / rig.wheels.size()
	var speed: float = rig.wheels[0].body.linear_velocity.length()
	var is_busy: bool = driver != null
	for wheel: Wheel in rig.wheels:
		var device: Device = _state.devices[wheel.id]
		var throttle: float = driver.throttle if driver != null else 0.0
		var steer: float = driver.steer if driver != null else 0.0
		var in_front: bool = (wheel.body.transform * wheel.at).dot(forward) - middle > 0.05
		match device.setting("steers"):
			"auto":
				steer *= float(in_front)
			"no":
				steer = 0.0
			"other":
				steer = -steer
		throttle *= float(device.setting("drives") == "yes")
		if logic.has_input(wheel.id, "drive"):
			throttle = clampf(logic.number(logic.input_of(wheel.id, "drive", 0.0)), -1.0, 1.0)
			is_busy = is_busy or throttle != 0.0
		if logic.has_input(wheel.id, "steer"):
			steer = clampf(logic.number(logic.input_of(wheel.id, "steer", 0.0)), -1.0, 1.0)
		device.wants = float(device.info()["watts"]) * absf(throttle)
		# The faster it goes, the less the wheels turn, or it would tip over.
		var most: float = deg_to_rad(about["steer_deg"]) / (1.0 + speed / float(about["steer_slow_m_s"]))
		wheel.steer = move_toward(wheel.steer, steer * most, float(about["steer_per_s"]) * delta * most)
		steering[wheel.id] = wheel.steer
		var brake: float = about["rest_brake_per_s"] if is_busy else 30.0
		if driver != null and driver.is_braking:
			brake = about["brake_per_s"]
			throttle = 0.0
		elif throttle != 0.0:
			brake = about["rolling"]
		_run_wheel(rig, wheel, device, forward, throttle, brake, share)
	for body: LooseBuild in rig.bodies:
		body.apply_central_force(
			-body.linear_velocity * body.linear_velocity.length() * float(about["air"]) * body.mass / rig.mass
		)
		if is_busy:
			body.sleeping = false


func _run_wheel(
	rig: Rig, wheel: Wheel, device: Device, forward: Vector3, throttle: float, brake: float, share: float
) -> void:
	var about: Dictionary = _data["wheel"]
	var body: LooseBuild = wheel.body
	var hub: Vector3 = body.transform * wheel.at
	var axle: Vector3 = body.basis * wheel.axle
	wheel.is_touching = false
	# A wheel is round, so the lowest point of its edge is what touches.
	var down: Vector3 = Vector3.DOWN - axle * Vector3.DOWN.dot(axle)
	if down.length() < 0.4 or body.sleeping:
		return
	down = down.normalized()
	var reach: float = wheel.radius + float(about["travel_m"])
	var hit: Dictionary = _ground_below(rig, hub, down, reach)
	if hit.is_empty():
		return
	wheel.is_touching = true
	var normal: Vector3 = hit["normal"]
	var contact: Vector3 = hit["position"]
	var arm: Vector3 = contact - body.position
	var middle: Vector3 = body.basis * body.center_of_mass
	var slide: Vector3 = body.linear_velocity + body.angular_velocity.cross(arm - middle)
	var rate: float = TAU * float(about["springs_per_second"])
	var squeezed: float = reach - hub.distance_to(contact)
	var load_now: float = clampf(
		share * (rate * rate * squeezed - 2.0 * float(about["spring_damping"]) * rate * slide.dot(normal)),
		0.0, share * 60.0
	)
	body.apply_force(normal * load_now, arm)

	var side: Vector3 = axle.rotated(normal, -wheel.steer).slide(normal).normalized()
	var along: Vector3 = side.cross(normal)
	if along.dot(forward) < 0.0:
		along = -along
	var speed: float = slide.dot(along)
	var push: float = -speed * share * brake
	var fastest: float = float(about["most_turns_per_s"]) * TAU * wheel.radius
	if throttle != 0.0 and speed * signf(throttle) < fastest:
		var power: float = float(device.info()["watts"]) * float(about["watts_to_push"]) * device.power
		push += throttle * minf(power / maxf(absf(speed), 1.0), float(about["most_newtons_per_kg"]) * share)
	var force: Vector3 = along * push - side * slide.dot(side) * share * 20.0
	force = force.limit_length(load_now * float(about["grip"]))
	# Pushing a little higher than the ground keeps it from tipping over easily.
	var lift: float = (body.position + middle - contact).dot(normal) * float(about["roll_help"])
	body.apply_force(force, arm + normal * maxf(lift, 0.0))


func _ground_below(rig: Rig, hub: Vector3, down: Vector3, reach: float) -> Dictionary:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(hub, hub + down * reach, 1)
	query.exclude = rig.own + rig.stand
	return get_world_3d().direct_space_state.intersect_ray(query)


# People push what they walk into. It's the same for friends, whose bodies aren't
# really here.
func _push() -> void:
	if rigs.is_empty() or _tick % 2 != 0:
		return
	var people: Array[Vector3] = []
	if _world.player.seat == 0:
		people.append(_world.player.position)
	for other: RemotePlayer in _world.sync.others():
		if other.seat == 0:
			people.append(other.position)
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	var shape: CapsuleShape3D = CapsuleShape3D.new()
	shape.radius = _world.player.radius() + 0.12
	shape.height = 1.5
	query.shape = shape
	query.collision_mask = Builds.LOOSE_LAYER
	for feet: Vector3 in people:
		query.transform.origin = feet + Vector3.UP * 1.05
		for hit: Dictionary in get_world_3d().direct_space_state.intersect_shape(query, 4):
			var body: LooseBuild = hit["collider"] as LooseBuild
			if body == null or body.freeze:
				continue
			var spot: Vector3 = body.transform * (Vector3(body.part_at(hit["shape"])["pos"]) - body.pivot())
			var way: Vector3 = (spot - query.transform.origin).slide(Vector3.UP).normalized()
			body.sleeping = false
			body.apply_force(way * float(_data["push_newtons"]) * 2.0, spot - body.position)
