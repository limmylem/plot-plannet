class_name Rules
extends RefCounted
## Answers questions about the game's rules. Every player's copy has one, but
## only the Host changes anything.

const HANDS: String = "hands"

var gathering: Dictionary
var land_prices: LandPrices
## By what they make: {"id", "makes", "seconds", "needs", "station"}. The station
## is a machine, or HANDS.
var recipes: Dictionary[String, Dictionary] = {}

var _gen: WorldGen


func _init(gen: WorldGen, p_gathering: Dictionary) -> void:
	_gen = gen
	gathering = p_gathering
	land_prices = LandPrices.new(gen)
	var book: Dictionary = DataFile.load_dict("res://data/recipes.json")
	for station: String in book:
		if station != "format":
			for recipe: Dictionary in book[station]:
				recipe["station"] = station
				recipes[recipe["id"]] = recipe


func can_dig_with(tool_kind: String) -> bool:
	return gathering["dig_interval_s"].has(tool_kind)


## The recipes for one station, in the order of the data file.
func recipes_for(station: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for recipe: Dictionary in recipes.values():
		if recipe["station"] == station:
			result.append(recipe)
	return result


## Seconds between scoops, which depends on the tool and the ground.
func dig_interval(tool_id: String, center: Vector3) -> float:
	var is_soil: bool = depth_of(center) < gathering["soil_depth_m"]
	# In creative mode bare hands dig like a stone pick.
	var kind: String = Items.tool_kind(tool_id) if can_dig_with(Items.tool_kind(tool_id)) else "pick"
	var seconds: float = gathering["dig_interval_s"][kind]["soil" if is_soil else "rock"]
	if kind != Items.tool_kind(tool_id):
		return seconds
	return seconds / Items.speed_of(tool_id)


func depth_of(position: Vector3) -> float:
	return _gen.height_at(position.x, position.z) - position.y


## What the top few metres of ground give here.
func soil_at(position: Vector3) -> String:
	var biome: int = _gen.column_at(position.x, position.z).biome
	return gathering["soil_by_biome"].get(_gen.biome_id(biome), gathering["rock"])
