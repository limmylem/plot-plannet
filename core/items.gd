class_name Items
extends RefCounted
## Looks up materials (counted in units) and items (kept in slots) by id.

const MATERIALS_PATH: String = "res://data/materials.json"
const ITEMS_PATH: String = "res://data/items.json"

static var _materials: Dictionary = {}
static var _items: Dictionary = {}


static func materials() -> Dictionary:
	if _materials.is_empty():
		_materials = DataFile.load_dict(MATERIALS_PATH)["materials"]
	return _materials


static func items() -> Dictionary:
	if _items.is_empty():
		_items = DataFile.load_dict(ITEMS_PATH)["items"]
	return _items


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


## What one unit of a material normally sells for, in cents.
static func price_of(id: String) -> float:
	return float(materials()[id]["price"]) * 100.0
