class_name WorldState
extends RefCounted
## Everything about a world that isn't decided by its seed. This is what gets
## saved: time, players, dug ground, gathered plants and dropped items.

signal creative_changed
signal plant_gathered(chunk: Vector2i, plant: int, minute: float)
signal tree_chopped(tree: Vector3i, hits: float)
## A drop appeared, changed its count or was used up.
signal drop_changed(number: int)

## Raise this when the saved layout changes, and add a step to _upgrade.
const FORMAT: int = 7
const SETTINGS_PATH: String = "res://data/saving.json"
const GATHERING_PATH: String = "res://data/gathering.json"
const TIME_PATH: String = "res://data/time.json"
const WORLD_PART: String = "world"
const PLAYERS_PART: String = "players"
const MONEY_PART: String = "money"
const PLANET_PATH: String = "res://data/planet_verda.json"
const PLOTS_PART: String = "plots"
const BLUEPRINTS_PART: String = "blueprints"
const REGION_PREFIX: String = "verda_"
## Marks a plant that never grows back, because its ground is gone.
const NEVER: float = -1.0

var world_seed: int
## A random name for this world, so that friends can prove who they are in it.
var world_id: String
## Real minutes of play time in the world, which also gives the time of day.
var minutes: float
var players: Dictionary[String, PlayerState] = {}
## Who this computer's player is to the host: "owner", or a longer id for a
## friend. Land uses these ids.
var my_id: String = GameWorld.LOCAL_PLAYER
## The name of everyone who ever played here, by id.
var names: Dictionary[String, String] = {}
var land: Land = Land.new()
var market: Market
## Blueprints, designed items, and what's being built from them.
var library: Library = Library.new()
## Everything that players built.
var builds: BuildState
var terrain: TerrainStore = TerrainStore.new()
## Chunk to plant id to the minute it was gathered.
var gathered: Dictionary[Vector2i, Dictionary] = {}
## Drop number to {"id", "count", "position"}, and "state" for something used.
var drops: Dictionary[int, Dictionary] = {}
var next_drop: int = 1
## Hits so far on trees that are still standing: chunk x, chunk y and plant id.
## Not saved, so a half-chopped tree heals when the world is closed.
var chops: Dictionary[Vector3i, float] = {}
var gathering: Dictionary
## Creative mode, for trying things out. Only CreativeHost changes it.
var is_creative: bool = false
var has_free_power: bool = true
## Real minutes in one day and night.
var day_minutes: float

var _region_chunks: int


func _init(p_seed: int) -> void:
	world_seed = p_seed
	world_id = _new_id()
	var time: Dictionary = DataFile.load_dict(TIME_PATH)
	minutes = time["start_minutes_after_sunrise"]
	day_minutes = float(time["daylight_minutes"]) + float(time["night_minutes"])
	market = Market.new(day_minutes)
	market.pass_time(minutes)
	builds = BuildState.new(DataFile.load_dict(PLANET_PATH)["chunk_m"])
	gathering = DataFile.load_dict(GATHERING_PATH)
	_region_chunks = DataFile.load_dict(SETTINGS_PATH)["region_chunks"]


func set_creative(is_on: bool, free_power: bool) -> void:
	is_creative = is_on
	has_free_power = free_power
	creative_changed.emit()


func player(id: String) -> PlayerState:
	if not players.has(id):
		players[id] = PlayerState.new(gathering)
	return players[id]


## The name of every player the host has met, by id.
func known_names() -> Dictionary[String, String]:
	var result: Dictionary[String, String] = {}
	for id: String in players:
		result[id] = players[id].name
	return result


func mark_gathered(chunk: Vector2i, plant: int, minute: float) -> void:
	if not gathered.has(chunk):
		gathered[chunk] = {}
	gathered[chunk][plant] = minute
	plant_gathered.emit(chunk, plant, minute)


func is_gathered(chunk: Vector2i, plant: int, regrow_minutes: float) -> bool:
	if not gathered.has(chunk) or not gathered[chunk].has(plant):
		return false
	var minute: float = gathered[chunk][plant]
	return minute == NEVER or minutes - minute < regrow_minutes


## Forgets plants that have grown back, except where something covers them, and returns the chunks they are in.
func regrow(regrow_minutes: float, is_covered: Callable) -> Array[Vector2i]:
	var changed: Array[Vector2i] = []
	for chunk: Vector2i in gathered.keys():
		for plant: int in gathered[chunk].keys():
			if not is_gathered(chunk, plant, regrow_minutes) and not is_covered.call(chunk, plant):
				gathered[chunk].erase(plant)
				if not chunk in changed:
					changed.append(chunk)
		if gathered[chunk].is_empty():
			gathered.erase(chunk)
	return changed


func add_drop(id: String, count: int, position: Vector3, state: Dictionary = {}) -> int:
	var number: int = next_drop
	next_drop += 1
	drops[number] = {"id": id, "count": count, "position": position}
	if not state.is_empty():
		drops[number]["state"] = state
	drop_changed.emit(number)
	return number


## Changes how many are left in a drop. None left means it's gone.
func set_drop_count(number: int, count: int) -> void:
	if count > 0:
		drops[number]["count"] = count
	else:
		drops.erase(number)
	drop_changed.emit(number)


## Remembers the hits on a tree. 0 forgets them.
func set_chops(tree: Vector3i, hits: float) -> void:
	if hits > 0.0:
		chops[tree] = hits
	else:
		chops.erase(tree)
	tree_chopped.emit(tree, hits)


## A copy of the world for a player who is joining. It holds nobody else's
## things, and calls them the local player, because on their computer they are.
func snapshot_for(player_id: String, chunk_m: int) -> Dictionary[String, Dictionary]:
	var parts: Dictionary[String, Dictionary] = snapshot(chunk_m)
	for part: String in [PLAYERS_PART, MONEY_PART]:
		parts[part]["players"] = {GameWorld.LOCAL_PLAYER: parts[part]["players"][player_id]}
	Library.hide_others(parts[BLUEPRINTS_PART], player_id)
	parts[PLAYERS_PART]["my_id"] = player_id
	parts[PLAYERS_PART]["names"] = known_names()
	for part: String in parts:
		if part.begins_with(REGION_PREFIX) and not parts[part]["builds"].is_empty():
			for device: Dictionary in parts[part]["builds"]["devices"].values():
				Device.hide_secrets(device)
	return parts


## Copies everything as it is right now. Quick, so it can run between frames.
func snapshot(chunk_m: int) -> Dictionary[String, Dictionary]:
	var parts: Dictionary[String, Dictionary] = {}
	parts[WORLD_PART] = {
		"format": FORMAT, "seed": world_seed, "id": world_id, "minutes": minutes, "next_drop": next_drop,
		"next_part": builds.next_id, "creative": is_creative, "free_power": has_free_power,
	}
	var player_data: Dictionary = {}
	var money: Dictionary = {}
	for id: String in players:
		player_data[id] = players[id].to_data()
		money[id] = players[id].money
	parts[PLAYERS_PART] = {"format": FORMAT, "players": player_data}
	parts[MONEY_PART] = {"format": FORMAT, "players": money, "market": market.to_data()}
	parts[PLOTS_PART] = {"format": FORMAT, "chunks": land.to_data()}
	parts[BLUEPRINTS_PART] = library.to_data(builds)
	parts[BLUEPRINTS_PART]["format"] = FORMAT

	var regions: Dictionary[Vector2i, Dictionary] = {}
	var dug: Dictionary[Vector2i, Dictionary] = terrain.blocks_by_region(chunk_m * _region_chunks)
	for region: Vector2i in dug:
		_region_part(regions, region)["blocks"] = dug[region]
	for chunk: Vector2i in gathered:
		var region: Vector2i = Vector2i((Vector2(chunk) / _region_chunks).floor())
		_region_part(regions, region)["gathered"][chunk] = gathered[chunk].duplicate()
	for number: int in drops:
		var at: Vector3 = drops[number]["position"]
		var region: Vector2i = Vector2i(
			(Vector2(at.x, at.z) / (chunk_m * _region_chunks)).floor()
		)
		_region_part(regions, region)["drops"][number] = drops[number].duplicate()
	var built: Dictionary[Vector2i, Dictionary] = builds.to_regions(chunk_m * _region_chunks)
	for region: Vector2i in built:
		_region_part(regions, region)["builds"] = built[region]
	for region: Vector2i in regions:
		parts["%s%d_%d" % [REGION_PREFIX, region.x, region.y]] = regions[region]
	return parts


static func encode(parts: Dictionary[String, Dictionary]) -> Dictionary[String, PackedByteArray]:
	var result: Dictionary[String, PackedByteArray] = {}
	for part: String in parts:
		result[part] = var_to_bytes(parts[part])
	return result


## Rebuilds a world from saved files. Returns null if this build can't read them.
static func decode(files: Dictionary[String, PackedByteArray]) -> WorldState:
	var parts: Dictionary[String, Dictionary] = {}
	var is_older: bool = false
	for part: String in files:
		# bytes_to_var never creates objects, so a file can't run any code.
		var value: Variant = bytes_to_var(files[part])
		if not value is Dictionary:
			return null
		is_older = is_older or value.get("format") != FORMAT
		if not _upgrade(value, part):
			return null
		parts[part] = value
	if not parts.has(WORLD_PART) or not parts.has(PLAYERS_PART):
		return null
	if is_older:
		_add_new_parts(parts)
	if not [MONEY_PART, PLOTS_PART, BLUEPRINTS_PART].all(func(part: String) -> bool: return parts.has(part)):
		return null

	var world: Dictionary = parts[WORLD_PART]
	var state: WorldState = WorldState.new(world["seed"])
	state.world_id = world["id"]
	state.minutes = world["minutes"]
	state.next_drop = world["next_drop"]
	state.builds.next_id = world["next_part"]
	# Before anything that could be made from a design.
	state.library.load_data(parts[BLUEPRINTS_PART])
	state.is_creative = world["creative"]
	state.has_free_power = world["free_power"]
	for id: String in parts[PLAYERS_PART]["players"]:
		state.player(id).load_data(parts[PLAYERS_PART]["players"][id])
		state.player(id).money = parts[MONEY_PART]["players"][id]
	state.my_id = parts[PLAYERS_PART].get("my_id", GameWorld.LOCAL_PLAYER)
	state.names = state.known_names()
	if parts[PLAYERS_PART].has("names"):
		state.names.assign(parts[PLAYERS_PART]["names"])
	state.market.load_data(parts[MONEY_PART]["market"])
	state.land.load_data(parts[PLOTS_PART]["chunks"])
	for part: String in parts:
		if part.begins_with(REGION_PREFIX):
			state.terrain.load_blocks(parts[part]["blocks"])
			for chunk: Vector2i in parts[part]["gathered"]:
				state.gathered[chunk] = parts[part]["gathered"][chunk]
			if not parts[part]["builds"].is_empty():
				state.builds.load_region(parts[part]["builds"])
			for number: int in parts[part]["drops"]:
				state.drops[number] = parts[part]["drops"][number]
	return state


# Brings an older save up to today's layout, one format at a time.
static func _upgrade(part: Dictionary, part_name: String) -> bool:
	var format: Variant = part.get("format")
	if not format is int or format < 1 or format > FORMAT:
		return false
	if format == 1:
		# Format 2 added co-op: an id for the world and names for players.
		if part_name == WORLD_PART:
			part["id"] = _new_id()
		elif part_name == PLAYERS_PART:
			for id: String in part["players"]:
				part["players"][id]["name"] = ""
	if format <= 2 and part_name == PLAYERS_PART:
		# Format 3 added money and plots.
		for id: String in part["players"]:
			part["players"][id]["has_used_free_plot"] = false
	if format <= 3:
		# Format 4 added building.
		if part_name == WORLD_PART:
			part["next_part"] = 1
		elif part_name.begins_with(REGION_PREFIX):
			part["builds"] = {}
	if format <= 4 and part_name.begins_with(REGION_PREFIX) and not part["builds"].is_empty():
		# Format 5 added machines and power cables.
		part["builds"]["devices"] = {}
		part["builds"]["cables"] = {}
	if format <= 5 and part_name == WORLD_PART:
		part["creative"] = false
		part["free_power"] = true
	if format <= 5 and part_name.begins_with(REGION_PREFIX) and not part["builds"].is_empty():
		# Format 6 added settings and signals.
		for id: int in part["builds"]["devices"]:
			part["builds"]["devices"][id].merge({"settings": {}, "value": 0.0, "kept": {}})
	if format <= 6 and part_name == PLAYERS_PART:
		# Format 7 added designs: bags to wear, blueprints and pictures.
		for id: String in part["players"]:
			part["players"][id]["worn"] = {}
	part["format"] = FORMAT
	return true


# Whole files that older saves didn't have. Everyone gets the normal start.
static func _add_new_parts(parts: Dictionary[String, Dictionary]) -> void:
	if not parts.has(MONEY_PART):
		var fresh: WorldState = WorldState.new(0)
		var money: Dictionary = {}
		for id: String in parts[PLAYERS_PART]["players"]:
			money[id] = PlayerState.new(fresh.gathering).money
		var market_data: Dictionary = {"sold": {}, "minute": parts[WORLD_PART]["minutes"]}
		parts[MONEY_PART] = {"format": FORMAT, "players": money, "market": market_data}
	if not parts.has(PLOTS_PART):
		parts[PLOTS_PART] = {"format": FORMAT, "chunks": {}}
	if not parts.has(BLUEPRINTS_PART):
		parts[BLUEPRINTS_PART] = Library.empty_data()


static func _new_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


func _region_part(regions: Dictionary[Vector2i, Dictionary], region: Vector2i) -> Dictionary:
	if not regions.has(region):
		regions[region] = {"format": FORMAT, "blocks": {}, "gathered": {}, "drops": {}, "builds": {}}
	return regions[region]
