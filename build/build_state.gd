class_name BuildState
extends RefCounted
## Every part that was built in the world, and what holds it up. Only the Host
## changes this, through BuildHost.

## Parts were taken away and added. Both are lists of parts.
signal changed(removed: Array, added: Array)
## A loose section appeared, lost parts, or is gone.
signal loose_changed(number: int)
## A machine appeared, changed what it does, or is gone.
signal device_changed(id: int)
## What a machine says changed, but it still looks and works the same.
signal value_changed(id: int)
signal cable_changed(number: int)

var parts: Dictionary[int, Dictionary] = {}
## Part id to the ids of the parts it's welded to.
var welds: Dictionary[int, PackedInt32Array] = {}
## Ids of the parts that touch the ground.
var grounded: Dictionary[int, bool] = {}
## Sections that fell: number to {"parts": Array, "move": Transform3D}. The parts
## are where they were built, and "move" says how they've moved since. One that
## didn't fall but runs on a joint also has "rig": the joint that everything
## hangs from, "body": the joint this piece is on, and "owner": who set it free.
var loose: Dictionary[int, Dictionary] = {}
## What each machine is doing, by the id of its part.
var devices: Dictionary[int, Device] = {}
## Power cables: number to {"a", "b": the machines it joins, "wire": what it cost}.
## A signal wire is the same, from "a" to "b", with the "port" it goes into.
var cables: Dictionary[int, Dictionary] = {}
var next_id: int = 1
## Section and chunk to the ids of the parts whose middle is in it.
var sections: Dictionary[Vector3i, Dictionary] = {}
var chunks: Dictionary[Vector2i, Dictionary] = {}

## Part id to the loose section it fell with.
var _loose_ids: Dictionary[int, int] = {}
var _loose_parts: Dictionary[int, Dictionary] = {}
## What was set free: the joint it hangs from, to its pieces: the joint each piece
## is on, to the number of its loose section.
var rigs: Dictionary[int, Dictionary] = {}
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
	var before: Dictionary = loose.get(number, {})
	for part: Dictionary in before.get("parts", []):
		_loose_ids.erase(part["id"])
		_loose_parts.erase(part["id"])
	if before.has("rig") and rigs.has(before["rig"]):
		rigs[before["rig"]].erase(before["body"])
		if rigs[before["rig"]].is_empty():
			rigs.erase(before["rig"])
	if section.is_empty() or section["parts"].is_empty():
		loose.erase(number)
	else:
		loose[number] = section
		for part: Dictionary in section["parts"]:
			_loose_ids[part["id"]] = number
			_loose_parts[part["id"]] = part
		if section.has("rig"):
			if not rigs.has(section["rig"]):
				rigs[section["rig"]] = {}
			rigs[section["rig"]][section["body"]] = number
	loose_changed.emit(number)


## The number of the loose section that has this part, or 0.
func loose_with(id: int) -> int:
	return _loose_ids.get(id, 0)


## A part where it is now, also if it fell. {} if it's gone.
func part_now(id: int) -> Dictionary:
	if parts.has(id):
		return parts[id]
	var number: int = loose_with(id)
	return Parts.moved(_loose_parts[id], loose[number]["move"]) if number > 0 else {}


## A part where it was built. {} if it's gone.
func part_built(id: int) -> Dictionary:
	return parts.get(id, _loose_parts.get(id, {}))


## The joint that a part hangs from in the end, or 0 if it stands by itself. A
## joint that stands by itself, with something on it or not, is its own root.
func root_of(id: int) -> int:
	var part: Dictionary = part_built(id)
	for i: int in int(Parts.moving()["most_deep"]) + 2:
		if part.is_empty():
			return 0
		if int(part.get("on", 0)) == 0:
			return part["id"] if Parts.is_joint(part) else 0
		part = part_built(part["on"])
	return 0


## True if a machine can do its work: it stands, or it's on something that was set
## free. What fell down stands still.
func is_working(id: int) -> bool:
	return parts.has(id) or (_loose_ids.has(id) and loose[_loose_ids[id]].has("rig"))


## The parts on a joint, and on the joints on those, by the joint they're on.
func parts_on(root: int) -> Dictionary[int, Array]:
	var by_joint: Dictionary[int, Array] = {}
	for part: Dictionary in parts.values():
		var on: int = part.get("on", 0)
		if on > 0:
			if not by_joint.has(on):
				by_joint[on] = []
			by_joint[on].append(part)
	var result: Dictionary[int, Array] = {}
	var next: Array[int] = [root]
	while not next.is_empty():
		var on: int = next.pop_back()
		if by_joint.has(on) and not result.has(on):
			result[on] = by_joint[on]
			for part: Dictionary in by_joint[on]:
				if Parts.is_joint(part):
					next.append(part["id"])
	return result


## Adds, changes or (with null) removes what a machine is doing.
func set_device(id: int, device: Device) -> void:
	if device == null:
		devices.erase(id)
	else:
		devices[id] = device
	device_changed.emit(id)


func set_cable(number: int, cable: Dictionary) -> void:
	if cable.is_empty():
		cables.erase(number)
	else:
		cables[number] = cable
	cable_changed.emit(number)


## The numbers of the cables joined to a machine.
func cables_at(id: int) -> Array[int]:
	var result: Array[int] = []
	for number: int in cables:
		if cables[number]["a"] == id or cables[number]["b"] == id:
			result.append(number)
	return result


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
	for id: int in devices:
		_region(result, _spot(id), region_m)["devices"][id] = devices[id].to_data()
	for number: int in cables:
		_region(result, _spot(cables[number]["a"]), region_m)["cables"][number] = cables[number]
	return result


func _spot(id: int) -> Vector2:
	var at: Vector3 = part_now(id).get("pos", Vector3.ZERO)
	return Vector2(at.x, at.z)


func load_region(data: Dictionary) -> void:
	for part: Dictionary in data["parts"]:
		_remember(part)
	for id: int in data["welds"]:
		welds[id] = data["welds"][id]
	for id: int in data["grounded"]:
		grounded[id] = true
	for number: int in data["loose"]:
		set_loose(number, data["loose"][number])
	for id: int in data["devices"]:
		devices[id] = Device.new(id, data["devices"][id]["item"])
		devices[id].load_data(data["devices"][id])
	for number: int in data["cables"]:
		cables[number] = data["cables"][number]


func _region(
	regions: Dictionary[Vector2i, Dictionary], at: Vector2, region_m: float
) -> Dictionary:
	var region: Vector2i = Vector2i((at / region_m).floor())
	if not regions.has(region):
		regions[region] = {
			"parts": [], "welds": {}, "grounded": PackedInt32Array(), "loose": {}, "devices": {},
			"cables": {},
		}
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
