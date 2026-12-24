class_name PowerGrid
extends RefCounted
## Shares out power in one network for a moment. All numbers are watts.


## What happens when free sources give "free", coal could give "coal", machines
## want "want", and batteries can give or take this much. Sun, wind and water come
## first, then batteries, and coal burns only for what's still missing. What
## nobody needs is wasted. Always: made + given = used + stored + wasted.
static func settle(
	free: float, coal: float, want: float, can_give: float, can_take: float
) -> Dictionary[String, float]:
	var from_free: float = minf(want, free)
	var given: float = minf(want - from_free, can_give)
	var burned: float = minf(want - from_free - given, coal)
	var stored: float = minf(free - from_free, can_take)
	return {
		"made": free + burned, "burned": burned, "given": given, "stored": stored,
		"used": from_free + given + burned, "wasted": free - from_free - stored,
	}


## Groups of machines that cables join together. Machines without a cable are
## a group of their own.
static func groups(ids: Array[int], cables: Dictionary[int, Dictionary]) -> Array[Array]:
	var near: Dictionary[int, PackedInt32Array] = {}
	for id: int in ids:
		near[id] = PackedInt32Array()
	for cable: Dictionary in cables.values():
		if near.has(cable["a"]) and near.has(cable["b"]):
			near[cable["a"]].append(cable["b"])
			near[cable["b"]].append(cable["a"])
	var result: Array[Array] = []
	var seen: Dictionary[int, bool] = {}
	for id: int in ids:
		if seen.has(id):
			continue
		seen[id] = true
		var group: Array = [id]
		var next: int = 0
		while next < group.size():
			for other: int in near[group[next]]:
				if not seen.has(other):
					seen[other] = true
					group.append(other)
			next += 1
		result.append(group)
	return result
