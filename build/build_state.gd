class_name BuildState
extends RefCounted
## Every part that was built in the world, and what holds it up. Only the Host
## changes this, through BuildHost.

## Parts were taken away and added. Both are lists of parts.
signal changed(removed: Array, added: Array)
## A loose section appeared, lost parts, or is gone.
signal loose_changed(number: int)

var parts: Dictionary[int, Dictionary] = {}
## Part id to the ids of the parts it's welded to.
var welds: Dictionary[int, PackedInt32Array] = {}
## Ids of the parts that touch the ground.
var grounded: Dictionary[int, bool] = {}
## Sections that fell: number to {"parts": Array, "move": Transform3D}. The parts
## are where they were built, and "move" says how they've moved since.
var loose: Dictionary[int, Dictionary] = {}
var next_id: int = 1
## Section and chunk to the ids of the parts whose middle is in it.
var sections: Dictionary[Vector3i, Dictionary] = {}
var chunks: Dictionary[Vector2i, Dictionary] = {}

var _chunk_m: float
var _section_m: float


func _init(chunk_m: float) -> void:
	_chunk_m = chunk_m
	_section_m = Parts.rules()["section_m"]


func new_id() -> int:
	next_id += 1
	return next_id - 1


func section_of(at: Vector3) -> Vector3i:
	return Vector3i((at / _section_m).floor())


func chunk_of(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x / _chunk_m), floori(at.z / _chunk_m))


func count_in(chunk: Vector2i) -> int:
	return chunks[chunk].size() if chunks.has(chunk) else 0


## Ids of the parts whose upright box overlaps this one.
func parts_in(area: AABB) -> Array[int]:
	var result: Array[int] = []
	# A part reaches at most half its longest diagonal from its middle.
	var reach: float = float(Parts.rules()["largest_m"]) * 0.87
	var first: Vector3i = section_of(area.position - Vector3.ONE * reach)
	var last: Vector3i = section_of(area.end + Vector3.ONE * reach)
	for x: int in range(first.x, last.x + 1):
		for y: int in range(first.y, last.y + 1):
			for z: int in range(first.z, last.z + 1):
				for id: int in sections.get(Vector3i(x, y, z), {}):
					var part: Dictionary = parts[id]
					# Quick no before working out the exact box.
					var half: float = Vector3(part["size"]).length() * 0.5
					if not area.grow(half + 0.001).has_point(part["pos"]):
						continue
					if Parts.bounds(part).grow(0.001).intersects(area):
						result.append(id)
	return result


func change(removed_ids: Array, added: Array) -> void:
	var removed: Array = []
	for id: int in removed_ids:
		if parts.has(id):
			removed.append(parts[id])
			_forget(id)
	for part: Dictionary in added:
		_remember(part)
	changed.emit(removed, added)


func set_welds(id: int, others: PackedInt32Array, is_grounded: bool) -> void:
	welds[id] = others
	for other: int in others:
		if not id in welds[other]:
			# A new list, because a save may still be reading the old one.
			var more: PackedInt32Array = welds[other].duplicate()
			more.append(id)
			welds[other] = more
	if is_grounded:
		grounded[id] = true


## The parts among these that nothing holds up, in groups that hang together.
func find_loose(seeds: Array) -> Array[Array]:
	var groups: Array[Array] = []
	var safe: Dictionary[int, bool] = {}
	var done: Dictionary[int, bool] = {}
	for seed_id: int in seeds:
		if not parts.has(seed_id) or done.has(seed_id) or safe.has(seed_id):
			continue
		var group: Array = [seed_id]
		var seen: Dictionary[int, bool] = {seed_id: true}
		var is_held: bool = false
		var next: int = 0
		while next < group.size():
			if grounded.has(group[next]) or safe.has(group[next]):
				is_held = true
				break
			for other: int in welds[group[next]]:
				if not seen.has(other):
					seen[other] = true
					group.append(other)
			next += 1
		if is_held:
			safe.merge(seen)
		else:
			done.merge(seen)
			groups.append(group)
	return groups


## Adds, changes or (with no parts) removes a loose section.
func set_loose(number: int, section: Dictionary) -> void:
	if section.is_empty() or section["parts"].is_empty():
		loose.erase(number)
	else:
		loose[number] = section
	loose_changed.emit(number)


## The number of the loose section that has this part, or 0.
func loose_with(id: int) -> int:
	for number: int in loose:
		for part: Dictionary in loose[number]["parts"]:
			if part["id"] == id:
				return number
	return 0


## Everything to save, split over areas of this many metres. Parts never change,
## so only the lists have to be copied.
func to_regions(region_m: float) -> Dictionary[Vector2i, Dictionary]:
	var result: Dictionary[Vector2i, Dictionary] = {}
	for chunk: Vector2i in chunks:
		var into: Dictionary = _region(result, (Vector2(chunk) + Vector2.ONE * 0.5) * _chunk_m, region_m)
		for id: int in chunks[chunk]:
			into["parts"].append(parts[id])
			into["welds"][id] = welds.get(id, PackedInt32Array())
			if grounded.has(id):
				into["grounded"].append(id)
	for number: int in loose:
		var at: Vector3 = loose[number]["move"] * Vector3(loose[number]["parts"][0]["pos"])
		_region(result, Vector2(at.x, at.z), region_m)["loose"][number] = loose[number].duplicate()
	return result


func load_region(data: Dictionary) -> void:
	for part: Dictionary in data["parts"]:
		_remember(part)
	for id: int in data["welds"]:
		welds[id] = data["welds"][id]
	for id: int in data["grounded"]:
		grounded[id] = true
	for number: int in data["loose"]:
		loose[number] = data["loose"][number]


func _region(
	regions: Dictionary[Vector2i, Dictionary], at: Vector2, region_m: float
) -> Dictionary:
	var region: Vector2i = Vector2i((at / region_m).floor())
	if not regions.has(region):
		regions[region] = {"parts": [], "welds": {}, "grounded": PackedInt32Array(), "loose": {}}
	return regions[region]


func _remember(part: Dictionary) -> void:
	var id: int = part["id"]
	parts[id] = part
	welds[id] = PackedInt32Array()
	var section: Vector3i = section_of(part["pos"])
	if not sections.has(section):
		sections[section] = {}
	sections[section][id] = true
	var chunk: Vector2i = chunk_of(part["pos"])
	if not chunks.has(chunk):
		chunks[chunk] = {}
	chunks[chunk][id] = true


func _forget(id: int) -> void:
	var part: Dictionary = parts[id]
	parts.erase(id)
	for other: int in welds.get(id, PackedInt32Array()):
		if welds.has(other):
			var left: PackedInt32Array = welds[other].duplicate()
			left.remove_at(left.find(id))
			welds[other] = left
	welds.erase(id)
	grounded.erase(id)
	var section: Vector3i = section_of(part["pos"])
	sections[section].erase(id)
	if sections[section].is_empty():
		sections.erase(section)
	var chunk: Vector2i = chunk_of(part["pos"])
	chunks[chunk].erase(id)
	if chunks[chunk].is_empty():
		chunks.erase(chunk)
