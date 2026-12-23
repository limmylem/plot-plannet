class_name Land
extends RefCounted
## Who owns which chunk, and what everyone else may do there. Side-by-side chunks
## with the same owner are one plot. Only the Host changes this.

signal changed(chunk: Vector2i)

enum Level { BLOCKED, VISITOR, HELPER, BUILDER, CO_OWNER, OWNER }

const EVERYONE: String = "*"
const NOT_FOR_SALE: int = -1
const LEVEL_NAMES: Array[String] = ["Blocked", "Visitor", "Helper", "Builder", "Co-owner", "Owner"]
const SIDES: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

## Chunk to {"owner", "paid", "bank_paid", "is_free", "asking", "access"}. All
## money is in cents. A chunk can also be part of a rental: "rental" is its number
## (0 for none), "rent" the price per day for all its chunks together, "tenant"
## who rents it ("" while it's only offered), and "rent_due" the minute the next
## day has to be paid. "bank_paid" is what the bank last got for the chunk, which
## stays the same when players sell it to each other. "access" is a person's id,
## or EVERYONE, to a Level.
var chunks: Dictionary[Vector2i, Dictionary] = {}


## The owner's id, or "" for wild land.
func owner_of(chunk: Vector2i) -> String:
	return chunks[chunk]["owner"] if chunks.has(chunk) else ""


## What this person may do here. Wild land is open to everyone.
func level_of(person: String, chunk: Vector2i) -> Level:
	if not chunks.has(chunk):
		return Level.BUILDER
	if chunks[chunk]["owner"] == person:
		return Level.OWNER
	var level: Level = _level_in(chunks[chunk]["access"], person)
	if chunks[chunk]["tenant"] == person:
		return maxi(level, Level.BUILDER) as Level
	return level


## How many chunks count towards a person's next price. The free one doesn't.
func paid_chunks(person: String) -> int:
	var count: int = 0
	for entry: Dictionary in chunks.values():
		count += int(entry["owner"] == person and not entry["is_free"])
	return count


## Every chunk of the plot this one belongs to.
func plot_of(chunk: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not chunks.has(chunk):
		return result
	var seen: Dictionary[Vector2i, bool] = {chunk: true}
	result.append(chunk)
	var next: int = 0
	while next < result.size():
		for side: Vector2i in SIDES:
			var near: Vector2i = result[next] + side
			if not seen.has(near) and owner_of(near) == owner_of(chunk):
				seen[near] = true
				result.append(near)
		next += 1
	return result


## Gives a chunk to someone. If it joins plots with different permissions, the
## stricter ones win, so nobody gets more freedom than the owner gave them.
func take(chunk: Vector2i, person: String, paid: int, bank_paid: int, is_free: bool) -> void:
	chunks.erase(chunk)
	var merged: Array[Dictionary] = []
	for side: Vector2i in SIDES:
		if owner_of(chunk + side) == person:
			merged.append(chunks[chunk + side]["access"])
	chunks[chunk] = {
		"owner": person, "paid": paid, "bank_paid": bank_paid, "is_free": is_free,
		"asking": NOT_FOR_SALE, "access": {},
		"rental": 0, "rent": NOT_FOR_SALE, "tenant": "", "rent_due": 0.0,
	}
	_give_access(chunk, _strictest(merged))


## Turns a chunk back into wild land.
func release(chunk: Vector2i) -> void:
	chunks.erase(chunk)
	changed.emit(chunk)


func set_asking(chunk: Vector2i, price: int) -> void:
	chunks[chunk]["asking"] = price
	changed.emit(chunk)


## Offers the plot around this chunk for rent, except parts that are rented out
## already. The price is per day for the whole of it.
func offer_rent(chunk: Vector2i, price: int) -> void:
	var number: int = 1
	for entry: Dictionary in chunks.values():
		number = maxi(number, entry["rental"] + 1)
	for part: Vector2i in plot_of(chunk):
		if chunks[part]["tenant"].is_empty():
			_set_rental(part, number, price, "", 0.0)


## Every chunk rented or offered together with this one.
func rental_of(chunk: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not chunks.has(chunk) or chunks[chunk]["rental"] == 0:
		return result
	for other: Vector2i in chunks:
		if chunks[other]["rental"] == chunks[chunk]["rental"]:
			result.append(other)
	return result


func start_rent(chunk: Vector2i, tenant: String, due: float) -> void:
	for part: Vector2i in rental_of(chunk):
		_set_rental(part, chunks[part]["rental"], chunks[part]["rent"], tenant, due)


## Ends a rental, or takes back an offer.
func end_rent(chunk: Vector2i) -> void:
	for part: Vector2i in rental_of(chunk):
		_set_rental(part, 0, NOT_FOR_SALE, "", 0.0)


## One chunk of each rental that has to be paid by now.
func rents_due(minute: float) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var seen: Dictionary[int, bool] = {}
	for chunk: Vector2i in chunks:
		var entry: Dictionary = chunks[chunk]
		if not entry["tenant"].is_empty() and entry["rent_due"] <= minute and not seen.has(entry["rental"]):
			seen[entry["rental"]] = true
			result.append(chunk)
	return result


## Sets what someone may do on this whole plot. A level of -1 means the same as
## everyone else.
func set_access(chunk: Vector2i, person: String, level: int) -> void:
	var access: Dictionary = chunks[chunk]["access"].duplicate()
	if level < 0:
		access.erase(person)
	else:
		access[person] = level
	_give_access(chunk, access)


## For someone who is blocked here: the way to the nearest place they may be, in
## metres. Zero if they may stay.
func way_out(person: String, at: Vector3, chunk_m: float) -> Vector3:
	var home: Vector2i = Vector2i(floori(at.x / chunk_m), floori(at.z / chunk_m))
	if level_of(person, home) != Level.BLOCKED:
		return Vector3.ZERO
	var best: Vector3 = Vector3.INF
	var seen: Dictionary[Vector2i, bool] = {home: true}
	var next: Array[Vector2i] = [home]
	while not next.is_empty():
		for side: Vector2i in SIDES:
			var near: Vector2i = next[0] + side
			if seen.has(near):
				continue
			seen[near] = true
			if level_of(person, near) == Level.BLOCKED:
				next.append(near)
				continue
			# A little inside the free chunk, so that arriving there is enough.
			var low: Vector2 = Vector2(near) * chunk_m + Vector2.ONE * 0.05
			var high: Vector2 = low + Vector2.ONE * (chunk_m - 0.1)
			var goal: Vector2 = Vector2(at.x, at.z).clamp(low, high)
			var way: Vector3 = Vector3(goal.x - at.x, 0.0, goal.y - at.z)
			if best == Vector3.INF or way.length() < best.length():
				best = way
		next.pop_front()
	return best


func to_data() -> Dictionary:
	return chunks.duplicate(true)


func load_data(data: Dictionary) -> void:
	chunks.clear()
	for chunk: Vector2i in data:
		chunks[chunk] = data[chunk]


## Copies one chunk's entry from the host. An empty one means wild land.
func apply(chunk: Vector2i, entry: Dictionary) -> void:
	if entry.is_empty():
		chunks.erase(chunk)
	else:
		chunks[chunk] = entry
	changed.emit(chunk)


func _set_rental(chunk: Vector2i, number: int, price: int, tenant: String, due: float) -> void:
	chunks[chunk].merge({"rental": number, "rent": price, "tenant": tenant, "rent_due": due}, true)
	changed.emit(chunk)


func _give_access(chunk: Vector2i, access: Dictionary) -> void:
	for part: Vector2i in plot_of(chunk):
		chunks[part]["access"] = access.duplicate()
		changed.emit(part)


static func _level_in(access: Dictionary, person: String) -> Level:
	return access.get(person, access.get(EVERYONE, Level.VISITOR))


static func _strictest(options: Array[Dictionary]) -> Dictionary:
	var result: Dictionary = {}
	for option: Dictionary in options:
		for person: String in option:
			var lowest: int = Level.CO_OWNER
			for other: Dictionary in options:
				lowest = mini(lowest, _level_in(other, person))
			result[person] = lowest
	return result
