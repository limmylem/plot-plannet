class_name Items
extends RefCounted
## Looks up materials (counted in units) and items (kept in slots) by id.

const MATERIALS_PATH: String = "res://data/materials.json"
const ITEMS_PATH: String = "res://data/items.json"

static var _materials: Dictionary = {}
static var _items: Dictionary = {}
## The last few lists, because a thread may still be reading one.
static var _older: Array[Dictionary] = []


static func materials() -> Dictionary:
	if _materials.is_empty():
		_materials = DataFile.load_dict(MATERIALS_PATH)["materials"]
	return _materials


static func items() -> Dictionary:
	if _items.is_empty():
		_items = DataFile.load_dict(ITEMS_PATH)["items"]
	return _items


## Makes an item that players designed known, like any other item. Its id comes
## from what's in it, so it's never a different one. Threads read this list while
## they draw, so it's replaced and never changed.
static func add_design(id: String, info: Dictionary) -> void:
	if items().has(id):
		return
	var more: Dictionary = _items.duplicate()
	more[id] = info
	_older.append(_items)
	if _older.size() > 8:
		_older.pop_front()
	_items = more


static func is_design(id: String) -> bool:
	return items().get(id, {}).has("design")


static func is_material(id: String) -> bool:
	return materials().has(id)


static func exists(id: String) -> bool:
	return is_material(id) or items().has(id)


static func name_of(id: String) -> String:
	return materials()[id]["name"] if is_material(id) else items()[id]["name"]


static func tier_of(id: String) -> int:
	return materials()[id]["tier"] if is_material(id) else items()[id].get("tier", 0)


static func stack_size(id: String) -> int:
	return items()[id]["stack"]


## "axe", "pick", "shovel", or "" for anything that isn't a tool.
static func tool_kind(id: String) -> String:
	return items().get(id, {}).get("tool", "")


## How much faster than a stone tool this one works.
static func speed_of(id: String) -> float:
	return items().get(id, {}).get("speed", 1.0)


## Seconds between two hits, or the usual time if the item doesn't say.
static func swing_of(id: String, usual: float) -> float:
	return items().get(id, {}).get("swing_s", usual)


## The energy that fits in an item, in joules.
static func joules_of(id: String) -> float:
	return items().get(id, {}).get("joules", 0.0)


## Units that a bag has room for when it's worn. 0 for anything that isn't a bag.
static func room_of(id: String) -> int:
	return items().get(id, {}).get("room", 0)


## What's left of the energy in the thing in this slot, in joules.
static func energy_in(slot: Dictionary) -> float:
	return maxf(joules_of(slot["id"]) - float(slot.get("used", 0.0)), 0.0)


## How many more times something can be used before it's worn out. INF for things
## that last forever.
static func uses_left(slot: Dictionary) -> float:
	var durability: float = items().get(slot["id"], {}).get("durability", INF)
	return maxf(durability - float(slot.get("wear", 0.0)), 0.0)


## What one unit of a material normally sells for, in cents.
static func price_of(id: String) -> float:
	return float(materials()[id]["price"]) * 100.0
