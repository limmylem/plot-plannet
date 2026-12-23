class_name Forest
extends Node3D
## Shows the trees around the player, chunk by chunk, and makes the nearest
## ones solid. Tree positions are worked out on background threads.

var _gen: WorldGen
var _near_meshes: Dictionary[String, ArrayMesh] = {}
var _far_meshes: Dictionary[String, ArrayMesh] = {}
var _trunk_shapes: Dictionary[String, CylinderShape3D] = {}
var _near_distance: float
var _far_distance: float
var _solid_chunks: int
var _shown_per_frame: int
var _load_radius: int

var _center: Vector2i = Vector2i.MAX
var _wanted: Array[Vector2i] = []
var _tasks: Dictionary[Vector2i, int] = {}
var _finished: Dictionary[Vector2i, Dictionary] = {}
var _lock: Mutex = Mutex.new()
var _trees: Dictionary[Vector2i, Dictionary] = {}
var _shown: Dictionary[Vector2i, Node3D] = {}
var _solid: Dictionary[Vector2i, StaticBody3D] = {}


func setup(gen: WorldGen, settings: Dictionary) -> void:
	_gen = gen
	_near_distance = settings["near_m"]
	_far_distance = settings["far_m"]
	_solid_chunks = settings["solid_chunks"]
	_shown_per_frame = settings["chunks_shown_per_frame"]
	_load_radius = ceili(_far_distance / gen.chunk_size)
	for type: String in gen.trees["types"]:
		var tree: Dictionary = gen.trees["types"][type]
		_near_meshes[type] = TreeMeshes.build(tree, true)
		_far_meshes[type] = TreeMeshes.build(tree, false)
		var shape: CylinderShape3D = CylinderShape3D.new()
		shape.radius = tree["trunk"]["radius"]
		shape.height = tree["trunk"]["height"]
		_trunk_shapes[type] = shape


func _exit_tree() -> void:
	for task: int in _tasks.values():
		WorkerThreadPool.wait_for_task_completion(task)
	_tasks.clear()


## Loads and unloads trees for a player at this position. Call every frame.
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
			_trees.erase(chunk)


func _start_tasks() -> void:
	while _tasks.size() < OS.get_processor_count() and not _wanted.is_empty():
		var chunk: Vector2i = _wanted.pop_back()
		_tasks[chunk] = WorkerThreadPool.add_task(_find_trees.bind(chunk))


func _find_trees(chunk: Vector2i) -> void:
	var found: Dictionary[String, Array] = _gen.trees_in_chunk(chunk)
	_lock.lock()
	_finished[chunk] = found
	_lock.unlock()


func _show_finished() -> void:
	_lock.lock()
	var ready_chunks: Array[Vector2i] = _finished.keys()
	_lock.unlock()
	for chunk: Vector2i in ready_chunks.slice(0, _shown_per_frame):
		_lock.lock()
		var found: Dictionary[String, Array] = _finished[chunk]
		_finished.erase(chunk)
		_lock.unlock()
		WorkerThreadPool.wait_for_task_completion(_tasks[chunk])
		_tasks.erase(chunk)
		if (chunk - _center).length() <= _load_radius + 1:
			_show_chunk(chunk, found)


func _show_chunk(chunk: Vector2i, found: Dictionary[String, Array]) -> void:
	var holder: Node3D = Node3D.new()
	add_child(holder)
	for type: String in found:
		var near: MultiMeshInstance3D = _make_instances(_near_meshes[type], found[type])
		near.visibility_range_end = _near_distance
		holder.add_child(near)
		var far: MultiMeshInstance3D = _make_instances(_far_meshes[type], found[type])
		far.visibility_range_begin = _near_distance
		far.visibility_range_end = _far_distance
		far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(far)
	_shown[chunk] = holder
	_trees[chunk] = found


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
			if _trees.has(chunk) and not _solid.has(chunk):
				_solid[chunk] = _make_solid(_trees[chunk])
				return  # One chunk per frame is plenty.


func _make_solid(found: Dictionary) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	for type: String in found:
		var shape: CylinderShape3D = _trunk_shapes[type]
		for spot: Transform3D in found[type]:
			var collider: CollisionShape3D = CollisionShape3D.new()
			collider.shape = shape
			# Physics shapes can't be scaled, so only the position is used.
			collider.position = spot.origin + Vector3.UP * shape.height / 2.0
			body.add_child(collider)
	add_child(body)
	return body
