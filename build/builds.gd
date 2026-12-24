class_name Builds
extends Node3D
## Shows the parts in a world's BuildState, makes them solid near players, and
## finds out what touches what. It never changes the state.

## Physics layers. Fixed parts are also on layer 1, where players walk.
const PART_LAYER: int = 4
const LOOSE_LAYER: int = 8
const TASKS: int = 3
## Ids for parts that are only being tried out count down from here.
const TRIAL_ID: int = -1


class Section:
	var node: MeshInstance3D
	var is_changed: bool = true
	var task: int = -1
	var joined: Array[Array] = []


var state: BuildState
var loose: LooseBuilds = LooseBuilds.new()
var rigs: Rigs = Rigs.new()

var _world: GameWorld
var _rules: Dictionary
var _sections: Dictionary[Vector3i, Section] = {}
var _changed_sections: Dictionary[Vector3i, bool] = {}
## Part id to its physics body and the shape it uses.
var _bodies: Dictionary[int, Array] = {}
var _ids: Dictionary[RID, int] = {}
## Open doors are solid where they swung to: part id to its body.
var _leaves: Dictionary[int, RID] = {}
var _solid_chunks: Dictionary[Vector2i, bool] = {}
var _to_make_solid: Array[int] = []
var _bench_space: RID


func setup(world: GameWorld) -> void:
	_world = world
	state = world.state.builds
	_rules = Parts.rules()
	_bench_space = PhysicsServer3D.space_create()
	state.changed.connect(_on_changed)
	state.device_changed.connect(_on_device_changed)
	for section: Vector3i in state.sections:
		_changed_sections[section] = true
	add_child(rigs)
	rigs.setup(world)
	add_child(loose)
	loose.setup(world)


func _exit_tree() -> void:
	for section: Section in _sections.values():
		if section.task >= 0:
			WorkerThreadPool.wait_for_task_completion(section.task)
	for id: int in _bodies.keys():
		_remove_body(id)
	if _bench_space.is_valid():
		PhysicsServer3D.free_rid(_bench_space)


func _process(_delta: float) -> void:
	if state == null:
		return
	_update_solid()
	_update_meshes()


## The part a ray hit, or {} if it hit something else.
func part_from_hit(hit: Dictionary) -> Dictionary:
	if hit.is_empty():
		return {}
	# What was hit can be gone by now. Parts that stand have no object: id 0.
	if hit["collider_id"] != 0 and not is_instance_id_valid(hit["collider_id"]):
		return {}
	if hit["collider"] is LooseBuild:
		return (hit["collider"] as LooseBuild).part_at(hit["shape"])
	return state.parts.get(_ids.get(hit["rid"], 0), {})


## The physics bodies that a part is in now.
func bodies_of(id: int) -> Array[RID]:
	var result: Array[RID] = []
	var body: LooseBuild = loose.body_of(state.loose_with(id))
	if body != null:
		result.append(body.get_rid())
	if _bodies.has(id):
		result.append(_bodies[id][0])
	if _leaves.has(id):
		result.append(_leaves[id])
	return result


## Makes everything near here solid right now, instead of a bit every frame.
func make_solid_near(at: Vector3) -> void:
	var middle: Vector2i = state.chunk_of(at)
	var reach: int = _rules["solid_chunks"]
	for x: int in range(-reach, reach + 1):
		for z: int in range(-reach, reach + 1):
			var chunk: Vector2i = middle + Vector2i(x, z)
			_solid_chunks[chunk] = true
			for id: int in state.chunks.get(chunk, {}):
				_add_body(id)


## True if all parts this close are solid, so it's safe to walk there.
func is_solid_near(at: Vector3) -> bool:
	return _to_make_solid.is_empty() and _solid_chunks.has(state.chunk_of(at))


## Finds what each of these new parts would be welded to: {"welds": one list of
## ids per part, "grounded": one yes or no per part, "is_held": yes if all of
## them would be held up}. Parts in "gone" don't count. New parts need an id.
func link(parts: Array, gone: Dictionary[int, bool]) -> Dictionary:
	var welds: Array[PackedInt32Array] = []
	var is_grounded: Array[bool] = []
	var held: Array[int] = []
	var between: Array[PackedInt32Array] = welds_between(parts)
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for i: int in parts.size():
		var touching: Dictionary[int, bool] = {}
		for body: RID in _touching(space, parts[i], PART_LAYER):
			var id: int = _ids.get(body, 0)
			if id > 0 and not gone.has(id) and Parts.can_weld(parts[i], state.parts[id]):
				touching[id] = true
		var is_held: bool = not touching.is_empty()
		for id: int in between[i]:
			touching[id] = true
		welds.append(PackedInt32Array(touching.keys()))
		# What's on a joint is held by it, also if it happens to touch the ground.
		is_grounded.append(int(parts[i].get("on", 0)) == 0 and is_on_ground(parts[i]))
		if is_held or is_grounded[i]:
			held.append(i)

	# Parts can also hold each other up, as long as one of them is held.
	var index: Dictionary[int, int] = {}
	for i: int in parts.size():
		index[parts[i]["id"]] = i
	var seen: Dictionary[int, bool] = {}
	for i: int in held:
		seen[i] = true
	var next: int = 0
	while next < held.size():
		for id: int in welds[held[next]]:
			if index.has(id) and not seen.has(index[id]):
				seen[index[id]] = true
				held.append(index[id])
		next += 1
	return {"welds": welds, "grounded": is_grounded, "is_held": held.size() == parts.size()}


## For each of these parts, the ids of the others that it touches.
func welds_between(parts: Array) -> Array[PackedInt32Array]:
	var result: Array[PackedInt32Array] = []
	var bench: Dictionary[RID, int] = {}
	var by_id: Dictionary[int, Dictionary] = {}
	if parts.size() > 1:
		for part: Dictionary in parts:
			by_id[part["id"]] = part
			bench[_make_body(part, _bench_space)] = part["id"]
	var space: PhysicsDirectSpaceState3D = PhysicsServer3D.space_get_direct_state(_bench_space)
	for part: Dictionary in parts:
		var others: PackedInt32Array = []
		if parts.size() > 1:
			for body: RID in _touching(space, part, PART_LAYER):
				if bench[body] != part["id"] and Parts.can_weld(part, by_id[bench[body]]):
					others.append(bench[body])
		result.append(others)
	for body: RID in bench:
		PhysicsServer3D.free_rid(body)
	return result


## True if any of a part's outside is in or on the ground.
func is_on_ground(part: Dictionary) -> bool:
	var place: Transform3D = Parts.place_of(part)
	var close: float = _rules["ground_touch_m"]
	var points: PackedVector3Array = place * PartShape.of(part).samples()
	for point: Vector3 in points:
		if _world.ground_distance(point) < close:
			return true
	return false


## True if one of these parts would be where a player is.
func is_in_the_way(parts: Array, feet: Vector3, height: float, radius: float) -> bool:
	for part: Dictionary in parts:
		var shape: PartShape = PartShape.of(part)
		if not shape.is_convex:
			continue
		var back: Transform3D = Parts.place_of(part).affine_inverse()
		var inner: AABB = shape.box.grow(-minf(0.02, shape.box.get_shortest_axis_size() * 0.25))
		for up: float in [radius, height * 0.5, height - radius]:
			var point: Vector3 = back * (feet + Vector3.UP * up)
			if inner.has_point(point):
				return true
	return false


func _touching(
	space: PhysicsDirectSpaceState3D, part: Dictionary, layer: int
) -> Dictionary[RID, bool]:
	var result: Dictionary[RID, bool] = {}
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.collision_mask = layer
	query.margin = _rules["touch_m"]
	query.transform = Parts.place_of(part)
	for probe: Shape3D in PartShape.of(part).probes():
		query.shape = probe
		for hit: Dictionary in space.intersect_shape(query, 1024):
			result[hit["rid"]] = true
	return result


func _on_changed(removed: Array, added: Array) -> void:
	for part: Dictionary in removed:
		_changed_sections[state.section_of(part["pos"])] = true
		_remove_body(part["id"])
		_world.drops.wake_near(part["pos"], Vector3(part["size"]).length())
		loose.wake_near(part["pos"], Vector3(part["size"]).length())
	for part: Dictionary in added:
		_changed_sections[state.section_of(part["pos"])] = true
		if _solid_chunks.has(state.chunk_of(part["pos"])):
			_add_body(part["id"])


# --- Solid parts ---


func _update_solid() -> void:
	var reach: int = _rules["solid_chunks"]
	var wanted: Dictionary[Vector2i, bool] = {}
	var middles: Array[Vector3] = [_world.player.position]
	if _world.host != null:
		for other: RemotePlayer in _world.sync.others():
			middles.append(other.position)
	for middle: Vector3 in middles:
		var center: Vector2i = state.chunk_of(middle)
		for x: int in range(-reach, reach + 1):
			for z: int in range(-reach, reach + 1):
				wanted[center + Vector2i(x, z)] = true
	for chunk: Vector2i in _solid_chunks.keys():
		if not wanted.has(chunk):
			_solid_chunks.erase(chunk)
			for id: int in state.chunks.get(chunk, {}):
				_remove_body(id)
	for chunk: Vector2i in wanted:
		if not _solid_chunks.has(chunk):
			_solid_chunks[chunk] = true
			_to_make_solid.append_array(state.chunks.get(chunk, {}).keys())
	var until: int = Time.get_ticks_usec() + int(float(_rules["solid_ms_per_frame"]) * 1000.0)
	while not _to_make_solid.is_empty() and Time.get_ticks_usec() < until:
		var id: int = _to_make_solid.pop_back()
		if state.parts.has(id) and _solid_chunks.has(state.chunk_of(state.parts[id]["pos"])):
			_add_body(id)


func _add_body(id: int) -> void:
	if _bodies.has(id):
		return
	var part: Dictionary = state.parts[id]
	var body: RID = _make_body(part, get_world_3d().space)
	_bodies[id] = [body, PartShape.of(part)]
	_ids[body] = id
	if state.devices.has(id) and state.devices[id].is_open:
		# Still there for whatever is welded to it, but free to walk through.
		PhysicsServer3D.body_set_collision_layer(body, PART_LAYER)
		var leaf: RID = _make_body(part, get_world_3d().space)
		PhysicsServer3D.body_set_collision_layer(leaf, 1)
		PhysicsServer3D.body_set_state(
			leaf, PhysicsServer3D.BODY_STATE_TRANSFORM, Parts.place_of(part) * MachineView.swing(part, 1.0)
		)
		_leaves[id] = leaf
		_ids[leaf] = id
	_run_belt(id)


# What lies on a conveyor is carried along by the physics engine.
func _run_belt(id: int) -> void:
	var speed: Vector3 = Belts.speed_of(state.devices.get(id), state.parts[id])
	var body: RID = _bodies[id][0]
	if PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY) != speed:
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, speed)
		_world.drops.wake_near(state.parts[id]["pos"], Vector3(state.parts[id]["size"]).length() + 0.5)
		loose.wake_near(state.parts[id]["pos"], Vector3(state.parts[id]["size"]).length())


# A door that opened or closed is solid somewhere else now.
func _on_device_changed(id: int) -> void:
	var is_open: bool = state.devices.has(id) and state.devices[id].is_open
	if _bodies.has(id) and is_open != _leaves.has(id):
		_remove_body(id)
		_add_body(id)
	elif _bodies.has(id) and state.parts.has(id):
		_run_belt(id)


func _make_body(part: Dictionary, space: RID) -> RID:
	var body: RID = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_add_shape(body, PartShape.of(part).solid().get_rid())
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Parts.place_of(part))
	PhysicsServer3D.body_set_collision_layer(body, 1 | PART_LAYER)
	PhysicsServer3D.body_set_collision_mask(body, 0)
	PhysicsServer3D.body_set_space(body, space)
	return body


func _remove_body(id: int) -> void:
	if _leaves.has(id):
		_ids.erase(_leaves[id])
		PhysicsServer3D.free_rid(_leaves[id])
		_leaves.erase(id)
	if _bodies.has(id):
		var body: RID = _bodies[id][0]
		_ids.erase(body)
		PhysicsServer3D.free_rid(body)
		_bodies.erase(id)


# --- What it looks like ---


func _update_meshes() -> void:
	var busy: int = 0
	for at: Vector3i in _sections.keys():
		var section: Section = _sections[at]
		if section.task < 0:
			continue
		if WorkerThreadPool.is_task_completed(section.task):
			WorkerThreadPool.wait_for_task_completion(section.task)
			section.task = -1
			section.node.mesh = PartMeshes.to_mesh(section.joined)
			section.joined = []
			if not state.sections.has(at) and not _changed_sections.has(at):
				section.node.queue_free()
				_sections.erase(at)
		else:
			busy += 1
	for at: Vector3i in _changed_sections.keys():
		if busy >= TASKS:
			return
		if not _sections.has(at):
			_sections[at] = Section.new()
			_sections[at].node = MeshInstance3D.new()
			_sections[at].node.position = Vector3(at) * float(_rules["section_m"])
			_sections[at].node.visibility_range_end = _rules["shown_m"]
			add_child(_sections[at].node)
		var section: Section = _sections[at]
		if section.task >= 0:
			continue
		_changed_sections.erase(at)
		var parts: Array = []
		for id: int in state.sections.get(at, {}):
			if not Parts.is_live(state.parts[id]):
				parts.append(state.parts[id])
		var origin: Vector3 = section.node.position
		section.task = WorkerThreadPool.add_task(
			func() -> void: section.joined = PartMeshes.join(parts, origin)
		)
		busy += 1


## True once everything that was built also shows.
func is_shown() -> bool:
	for section: Section in _sections.values():
		if section.task >= 0:
			return false
	return _changed_sections.is_empty()
