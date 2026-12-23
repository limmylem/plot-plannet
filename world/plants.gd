class_name Plants
extends Node3D
## Shows the trees and loose things around the player, chunk by chunk, and makes
## the nearest trees solid. Positions are worked out on background threads.

## How often to look for plants that have grown back.
const REGROW_CHECK_SECONDS: float = 5.0

var _gen: WorldGen
var _state: WorldState
var _regrow_minutes: float
var _near_meshes: Dictionary[String, ArrayMesh] = {}
var _far_meshes: Dictionary[String, ArrayMesh] = {}
var _trunk_shapes: Dictionary[String, CylinderShape3D] = {}
var _near_distance: float
var _far_distance: float
var _loose_distance: float
var _solid_chunks: int
var _shown_per_frame: int
var _load_radius: int

var _since_regrow: float = 0.0
var _center: Vector2i = Vector2i.MAX
var _wanted: Array[Vector2i] = []
var _tasks: Dictionary[Vector2i, int] = {}
var _finished: Dictionary[Vector2i, Array] = {}
var _lock: Mutex = Mutex.new()
var _plants: Dictionary[Vector2i, Array] = {}
var _far_plants: Dictionary[Vector2i, Array] = {}
var _shown: Dictionary[Vector2i, Node3D] = {}
var _solid: Dictionary[Vector2i, StaticBody3D] = {}


func setup(gen: WorldGen, state: WorldState, settings: Dictionary) -> void:
	_gen = gen
	_state = state
	_regrow_minutes = state.gathering["regrow_days"] * state.day_minutes
	_near_distance = settings["near_m"]
	_far_distance = settings["far_m"]
	_loose_distance = settings["loose_m"]
	_solid_chunks = settings["solid_chunks"]
	_shown_per_frame = settings["chunks_shown_per_frame"]
	_load_radius = ceili(_far_distance / gen.chunk_size)
	for type: String in gen.trees["types"]:
		var tree: Dictionary = gen.trees["types"][type]
		_near_meshes[type] = ShapeMeshes.build_tree(tree, true)
		_far_meshes[type] = ShapeMeshes.build_tree(tree, false)
		var shape: CylinderShape3D = CylinderShape3D.new()
		shape.radius = tree["trunk"]["radius"]
		shape.height = tree["trunk"]["height"]
		_trunk_shapes[type] = shape
	for type: String in gen.loose["types"]:
		_near_meshes[type] = ShapeMeshes.build(gen.loose["types"][type]["model"])


func _exit_tree() -> void:
	for task: int in _tasks.values():
		WorkerThreadPool.wait_for_task_completion(task)
	_tasks.clear()


func _process(delta: float) -> void:
	_since_regrow += delta
	if _state != null and _since_regrow > REGROW_CHECK_SECONDS:
		_since_regrow = 0.0
		for chunk: Vector2i in _state.regrow(_regrow_minutes, _is_covered):
			refresh(chunk)


## Loads and unloads plants for a player at this position. Call every frame.
func update_around(position_now: Vector3) -> void:
	var center: Vector2i = _gen.chunk_at(position_now)
	if center != _center:
		_center = center
		_plan()
	_start_tasks()
	_show_finished()
	_update_solid()


func is_loaded_near(position_now: Vector3) -> bool:
	return _solid.has(_gen.chunk_at(position_now))


## The plant with this id if it's standing there now, or null.
func find(chunk: Vector2i, id: int) -> WorldGen.Plant:
	for plant: WorldGen.Plant in standing_in(chunk):
		if plant.id == id:
			return plant
	return null


# Nothing grows back through someone's floor.
func _is_covered(chunk: Vector2i, id: int) -> bool:
	for plant: WorldGen.Plant in all_in(chunk):
		if plant.id == id:
			var room: AABB = AABB(plant.transform.origin - Vector3(0.5, 0.2, 0.5), Vector3(1.0, 2.7, 1.0))
			return not _state.builds.parts_in(room).is_empty()
	return false


## Everything standing in a chunk now, leaving out what has been gathered.
func standing_in(chunk: Vector2i) -> Array[WorldGen.Plant]:
	var result: Array[WorldGen.Plant] = []
	for plant: WorldGen.Plant in all_in(chunk):
		if not _state.gathered.get(chunk, {}).has(plant.id):
			result.append(plant)
	return result


## Everything that belongs in a chunk, gathered or not.
func all_in(chunk: Vector2i) -> Array:
	if _plants.has(chunk):
		return _plants[chunk]
	# Friends may be far from the player here, so keep the chunks they ask about.
	if not _far_plants.has(chunk):
		if _far_plants.size() > 100:
			_far_plants.clear()
		_far_plants[chunk] = _gen.plants_in_chunk(chunk)
	return _far_plants[chunk]


## Draws a chunk again after something was gathered or grew back.
func refresh(chunk: Vector2i) -> void:
	if _shown.has(chunk):
		_shown[chunk].free()
		_show_chunk(chunk)
	if _solid.has(chunk):
		_solid[chunk].free()
		_solid[chunk] = _make_solid(chunk)


## Which tree a physics ray hit: {"chunk", "id"}, or {} if it wasn't a tree.
static func tree_from_hit(hit: Dictionary) -> Dictionary:
	var body: StaticBody3D = hit["collider"] as StaticBody3D
	if body == null or not body.has_meta("chunk"):
		return {}
	var collider: Node = body.shape_owner_get_owner(body.shape_find_owner(hit["shape"]))
	return {"chunk": body.get_meta("chunk"), "id": collider.get_meta("id")}


func _plan() -> void:
	_wanted.clear()
	for dx: int in range(-_load_radius, _load_radius + 1):
		for dz: int in range(-_load_radius, _load_radius + 1):
			var offset: Vector2i = Vector2i(dx, dz)
			var chunk: Vector2i = _center + offset
			if offset.length() <= _load_radius and not _shown.has(chunk) and not _tasks.has(chunk):
				_wanted.append(chunk)
	# Nearest last, because chunks are taken from the end.
	_wanted.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool:
			return (a - _center).length_squared() > (b - _center).length_squared()
	)
	for chunk: Vector2i in _shown.keys():
		if (chunk - _center).length() > _load_radius + 1:
			_shown[chunk].queue_free()
			_shown.erase(chunk)
			_plants.erase(chunk)


func _start_tasks() -> void:
	while _tasks.size() < OS.get_processor_count() and not _wanted.is_empty():
		var chunk: Vector2i = _wanted.pop_back()
		_tasks[chunk] = WorkerThreadPool.add_task(_find_plants.bind(chunk))


func _find_plants(chunk: Vector2i) -> void:
	var found: Array[WorldGen.Plant] = _gen.plants_in_chunk(chunk)
	_lock.lock()
	_finished[chunk] = found
	_lock.unlock()


func _show_finished() -> void:
	_lock.lock()
	var ready_chunks: Array[Vector2i] = _finished.keys()
	_lock.unlock()
	for chunk: Vector2i in ready_chunks.slice(0, _shown_per_frame):
		_lock.lock()
		var found: Array[WorldGen.Plant] = _finished[chunk]
		_finished.erase(chunk)
		_lock.unlock()
		WorkerThreadPool.wait_for_task_completion(_tasks[chunk])
		_tasks.erase(chunk)
		if (chunk - _center).length() <= _load_radius + 1:
			_plants[chunk] = found
			_show_chunk(chunk)


func _show_chunk(chunk: Vector2i) -> void:
	var spots: Dictionary[String, Array] = {}
	for plant: WorldGen.Plant in standing_in(chunk):
		if not spots.has(plant.type):
			spots[plant.type] = []
		spots[plant.type].append(plant.transform)
	var holder: Node3D = Node3D.new()
	add_child(holder)
	for type: String in spots:
		var near: MultiMeshInstance3D = _make_instances(_near_meshes[type], spots[type])
		holder.add_child(near)
		if not _far_meshes.has(type):
			near.visibility_range_end = _loose_distance
			near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		near.visibility_range_end = _near_distance
		var far: MultiMeshInstance3D = _make_instances(_far_meshes[type], spots[type])
		far.visibility_range_begin = _near_distance
		far.visibility_range_end = _far_distance
		far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(far)
	_shown[chunk] = holder


func _make_instances(mesh: ArrayMesh, spots: Array) -> MultiMeshInstance3D:
	var multimesh: MultiMesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = spots.size()
	for i: int in spots.size():
		multimesh.set_instance_transform(i, spots[i])
	var instance: MultiMeshInstance3D = MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	return instance


func _update_solid() -> void:
	for chunk: Vector2i in _solid.keys():
		var offset: Vector2i = (chunk - _center).abs()
		if maxi(offset.x, offset.y) > _solid_chunks:
			_solid[chunk].queue_free()
			_solid.erase(chunk)
	for dx: int in range(-_solid_chunks, _solid_chunks + 1):
		for dz: int in range(-_solid_chunks, _solid_chunks + 1):
			var chunk: Vector2i = _center + Vector2i(dx, dz)
			if _plants.has(chunk) and not _solid.has(chunk):
				_solid[chunk] = _make_solid(chunk)
				return  # One chunk per frame is plenty.


func _make_solid(chunk: Vector2i) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.set_meta("chunk", chunk)
	for plant: WorldGen.Plant in standing_in(chunk):
		if not plant.is_tree:
			continue
		var collider: CollisionShape3D = CollisionShape3D.new()
		var shape: CylinderShape3D = _trunk_shapes[plant.type]
		collider.shape = shape
		collider.set_meta("id", plant.id)
		# Physics shapes can't be scaled, so only the position is used.
		collider.position = plant.transform.origin + Vector3.UP * shape.height / 2.0
		body.add_child(collider)
	add_child(body)
	return body
