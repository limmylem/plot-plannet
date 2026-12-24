class_name Drops
extends Node3D
## Shows dropped things and lets them fall. The host's WorldState owns them;
## this only moves them and keeps their saved position up to date.

const SIZE_M: float = 0.28
const MACHINE_M: float = 0.45

static var _meshes: Dictionary[String, ArrayMesh] = {}

var _world: GameWorld
var _bodies: Dictionary[int, RigidBody3D] = {}
var _moved: Dictionary[int, Vector3] = {}


func setup(world: GameWorld) -> void:
	_world = world


func _physics_process(_delta: float) -> void:
	if _world == null or _world.state == null:
		return
	var drops: Dictionary[int, Dictionary] = _world.state.drops
	for number: int in _bodies.keys():
		if not drops.has(number):
			_bodies[number].queue_free()
			_bodies.erase(number)
	for number: int in drops:
		if not _bodies.has(number):
			_bodies[number] = _make_body(drops[number])
		var body: RigidBody3D = _bodies[number]
		if _world.host == null:
			# The host works out where things fall. This only follows.
			body.position = body.position.lerp(drops[number]["position"], 0.25)
			continue
		# Things only fall where the ground is loaded, or they'd fall through it.
		if body.sleeping and not body.freeze:
			continue
		body.freeze = not _world.is_ground_ready(body.position)
		if not body.freeze:
			_keep_out_of_ground(body)
			if body.position.distance_to(drops[number]["position"]) > 0.005:
				_moved[number] = body.position
				drops[number]["position"] = body.position


## The drops that moved since the last time this was asked.
func take_moved() -> Dictionary[int, Vector3]:
	var moved: Dictionary[int, Vector3] = _moved.duplicate()
	_moved.clear()
	return moved


func wake_near(at: Vector3, distance: float) -> void:
	for body: RigidBody3D in _bodies.values():
		if body.position.distance_to(at) < distance:
			body.sleeping = false


# Ground is only a thin skin to the physics, so anything that gets under it would
# fall forever. This lifts it back out.
func _keep_out_of_ground(body: RigidBody3D) -> void:
	if body.position.y < _world.gen.bedrock:
		body.position.y = _world.gen.height_at(body.position.x, body.position.z) + 1.0
		body.linear_velocity = Vector3.ZERO
	elif _world.is_solid(body.position) and _world.is_solid(body.position + Vector3.UP * SIZE_M):
		body.position.y += SIZE_M
		body.linear_velocity = Vector3.ZERO


func _make_body(drop: Dictionary) -> RigidBody3D:
	var body: RigidBody3D = RigidBody3D.new()
	body.position = drop["position"]
	body.freeze = true
	body.linear_damp = 0.5
	body.angular_damp = 4.0
	# On their own layer: they land on the ground and each other, but never block
	# a player.
	body.collision_layer = 2
	body.collision_mask = 1 | 2 | Player.LAYER
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3.ONE * SIZE_M
	var collider: CollisionShape3D = CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	var model: MeshInstance3D = MeshInstance3D.new()
	model.mesh = mesh_for(drop["id"])
	if not Items.is_material(drop["id"]):
		model.rotation.z = PI / 2.0
	body.add_child(model)
	add_child(body)
	return body


# Machines are carried as small models of themselves.
static func _small(parts: Array, size: Vector3) -> Array:
	var shrink: float = MACHINE_M / size[size.max_axis_index()]
	var result: Array = []
	for part: Dictionary in parts:
		var copy: Dictionary = part.duplicate()
		copy["size"] = part["size"].map(func(side: float) -> float: return side * shrink)
		copy["at"] = part["at"].map(func(side: float) -> float: return side * shrink)
		result.append(copy)
	return result


## A tool looks like itself. A material is a small block of its colour.
static func mesh_for(id: String) -> ArrayMesh:
	if Items.is_design(id):
		return DesignLook.held_mesh(id)
	if not _meshes.has(id):
		var parts: Array = [{
			"shape": "box", "size": [SIZE_M, SIZE_M, SIZE_M], "at": [0, 0, 0],
			"color": Items.materials()[id]["color"],
		}] if Items.is_material(id) else Items.items()[id]["model"]
		if Device.is_device(id):
			parts = _small(parts, DataFile.to_vector3(Device.info_of(id)["size"]))
		_meshes[id] = ShapeMeshes.build(parts)
	return _meshes[id]
