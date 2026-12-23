class_name Rules
extends RefCounted
## Answers questions about the game's rules. Every player's copy has one, but
## only the Host changes anything.

var gathering: Dictionary
var land_prices: LandPrices
var recipes: Dictionary[String, Dictionary] = {}

var _gen: WorldGen


func _init(gen: WorldGen, p_gathering: Dictionary) -> void:
	_gen = gen
	gathering = p_gathering
	land_prices = LandPrices.new(gen)
	for recipe: Dictionary in DataFile.load_dict("res://data/recipes.json")["hands"]:
		recipes[recipe["id"]] = recipe


func can_dig_with(tool_kind: String) -> bool:
	return gathering["dig_interval_s"].has(tool_kind)


## Seconds between scoops, which depends on the tool and the ground.
func dig_interval(tool_kind: String, center: Vector3) -> float:
	var is_soil: bool = depth_of(center) < gathering["soil_depth_m"]
	return gathering["dig_interval_s"][tool_kind]["soil" if is_soil else "rock"]


func depth_of(position: Vector3) -> float:
	return _gen.height_at(position.x, position.z) - position.y


## What the top few metres of ground give here.
func soil_at(position: Vector3) -> String:
	var biome: int = _gen.column_at(position.x, position.z).biome
	return gathering["soil_by_biome"].get(_gen.biome_id(biome), gathering["rock"])
