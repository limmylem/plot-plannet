class_name WorldState
extends RefCounted
## Everything about a world that isn't decided by its seed. This is what gets
## saved: time, players, dug ground, gathered plants and dropped items.

## Raise this when the saved layout changes, and add a step to _upgrade.
const FORMAT: int = 1
const SETTINGS_PATH: String = "res://data/saving.json"
const GATHERING_PATH: String = "res://data/gathering.json"
const TIME_PATH: String = "res://data/time.json"
const WORLD_PART: String = "world"
const PLAYERS_PART: String = "players"
const REGION_PREFIX: String = "verda_"
## Marks a plant that never grows back, because its ground is gone.
const NEVER: float = -1.0

var world_seed: int
## Real minutes of play time in the world, which also gives the time of day.
var minutes: float
var players: Dictionary[String, PlayerState] = {}
var terrain: TerrainStore = TerrainStore.new()
## Chunk to plant id to the minute it was gathered.
var gathered: Dictionary[Vector2i, Dictionary] = {}
## Drop number to {"id", "count", "position"}.
var drops: Dictionary[int, Dictionary] = {}
var next_drop: int = 1
var gathering: Dictionary
## Real minutes in one day and night.
var day_minutes: float

var _region_chunks: int


func _init(p_seed: int) -> void:
	world_seed = p_seed
	var time: Dictionary = DataFile.load_dict(TIME_PATH)
	minutes = time["start_minutes_after_sunrise"]
	day_minutes = float(time["daylight_minutes"]) + float(time["night_minutes"])
	gathering = DataFile.load_dict(GATHERING_PATH)
	_region_chunks = DataFile.load_dict(SETTINGS_PATH)["region_chunks"]


func player(id: String) -> PlayerState:
	if not players.has(id):
		players[id] = PlayerState.new(gathering)
	return players[id]


func mark_gathered(chunk: Vector2i, plant: int, minute: float) -> void:
	if not gathered.has(chunk):
		gathered[chunk] = {}
	gathered[chunk][plant] = minute


func is_gathered(chunk: Vector2i, plant: int, regrow_minutes: float) -> bool:
	if not gathered.has(chunk) or not gathered[chunk].has(plant):
		return false
	var minute: float = gathered[chunk][plant]
	return minute == NEVER or minutes - minute < regrow_minutes


## Forgets plants that have grown back, and returns the chunks they are in.
func regrow(regrow_minutes: float) -> Array[Vector2i]:
	var changed: Array[Vector2i] = []
	for chunk: Vector2i in gathered.keys():
		for plant: int in gathered[chunk].keys():
			if not is_gathered(chunk, plant, regrow_minutes):
				gathered[chunk].erase(plant)
				if not chunk in changed:
					changed.append(chunk)
		if gathered[chunk].is_empty():
			gathered.erase(chunk)
	return changed


func add_drop(id: String, count: int, position: Vector3) -> int:
	var number: int = next_drop
	next_drop += 1
	drops[number] = {"id": id, "count": count, "position": position}
	return number


## Copies everything as it is right now. Quick, so it can run between frames.
func snapshot(chunk_m: int) -> Dictionary[String, Dictionary]:
	var parts: Dictionary[String, Dictionary] = {}
	parts[WORLD_PART] = {
		"format": FORMAT, "seed": world_seed, "minutes": minutes, "next_drop": next_drop,
	}
	var player_data: Dictionary = {}
	for id: String in players:
		player_data[id] = players[id].to_data()
	parts[PLAYERS_PART] = {"format": FORMAT, "players": player_data}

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
	for part: String in files:
		# bytes_to_var never creates objects, so a file can't run any code.
		var value: Variant = bytes_to_var(files[part])
		if not value is Dictionary or not _upgrade(value):
			return null
		parts[part] = value
	if not parts.has(WORLD_PART) or not parts.has(PLAYERS_PART):
		return null

	var world: Dictionary = parts[WORLD_PART]
	var state: WorldState = WorldState.new(world["seed"])
	state.minutes = world["minutes"]
	state.next_drop = world["next_drop"]
	for id: String in parts[PLAYERS_PART]["players"]:
		state.player(id).load_data(parts[PLAYERS_PART]["players"][id])
	for part: String in parts:
		if part.begins_with(REGION_PREFIX):
			state.terrain.load_blocks(parts[part]["blocks"])
			for chunk: Vector2i in parts[part]["gathered"]:
				state.gathered[chunk] = parts[part]["gathered"][chunk]
			for number: int in parts[part]["drops"]:
				state.drops[number] = parts[part]["drops"][number]
	return state


# Brings an older save up to today's layout, one format at a time. Format 1 is
# the first, so there is nothing to change yet.
static func _upgrade(part: Dictionary) -> bool:
	var format: Variant = part.get("format")
	return format is int and format >= 1 and format <= FORMAT


func _region_part(regions: Dictionary[Vector2i, Dictionary], region: Vector2i) -> Dictionary:
	if not regions.has(region):
		regions[region] = {"format": FORMAT, "blocks": {}, "gathered": {}, "drops": {}}
	return regions[region]
