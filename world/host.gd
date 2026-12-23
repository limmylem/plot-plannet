class_name Host
extends RefCounted
## The one place that changes the world. Players ask, and the host checks every
## request before doing it. Each request returns "" if it worked, or the reason
## it didn't in plain words.

const TOO_FAR: String = "Too far away"
const TOO_FAST: String = "Too fast"
const NOT_POSSIBLE: String = "That isn't possible"
const BACKPACK_FULL: String = "Your backpack is full"

var _world: GameWorld
var _state: WorldState
var _rules: Dictionary
var _recipes: Dictionary[String, Dictionary] = {}
## When each player may next do each kind of action, in milliseconds.
var _ready_at: Dictionary[String, int] = {}
## Chops so far on trees that are still standing.
var _chops: Dictionary[Vector3i, float] = {}


func _init(world: GameWorld) -> void:
	_world = world
	_state = world.state
	_rules = _state.gathering
	for recipe: Dictionary in DataFile.load_dict("res://data/recipes.json")["hands"]:
		_recipes[recipe["id"]] = recipe


func recipes() -> Array[Dictionary]:
	return _recipes.values()


## Digs one scoop of ground and puts what was in it in the player's backpack.
func request_dig(player_id: String, center: Vector3) -> String:
	if _is_too_soon(player_id, "dig"):
		return TOO_FAST
	if not _is_near(player_id, center) or not _world.gen.is_inside(center.x, center.z):
		return TOO_FAR
	var player: PlayerState = _state.player(player_id)
	var kind: String = Items.tool_kind(player.held_item())
	if not _rules["dig_interval_s"].has(kind):
		return "You need a pick or a shovel in your hand"
	var radius: float = _rules["dig_radius_m"]
	if center.y - radius <= _world.gen.bedrock + 1.0:
		return "Bedrock can't be dug"
	if not _world.is_ground_editable(center, radius + 4.0):
		return TOO_FAR

	var found: Dictionary[String, float] = _measure_scoop(center, radius)
	for id: String in found:
		if Items.tier_of(id) > 0:
			if kind != "pick":
				return "You need a pick for %s" % Items.name_of(id).to_lower()
			if Items.tier_of(player.held_item()) < Items.tier_of(id) - 1:
				return "You need a better pick for %s" % Items.name_of(id).to_lower()
	if found.is_empty():
		return NOT_POSSIBLE

	# Whole units go in the backpack. The rest waits for the next scoop.
	var units: Dictionary[String, int] = {}
	var total: int = 0
	for id: String in found:
		var amount: float = found[id] + player.leftovers.get(id, 0.0)
		units[id] = floori(amount)
		total += units[id]
	if total > player.inventory.max_units - player.inventory.units_used():
		return BACKPACK_FULL
	_start_wait(player_id, "dig", dig_interval(kind, center))

	for id: String in found:
		player.leftovers[id] = found[id] + player.leftovers.get(id, 0.0) - units[id]
		if units[id] > 0:
			player.inventory.add(id, units[id])
	_world.remove_scoop(center, radius)
	_topple_plants(center, radius)
	return ""


## Seconds between scoops, which depends on the tool and the ground.
func dig_interval(tool_kind: String, center: Vector3) -> float:
	var is_soil: bool = _depth(center) < _rules["soil_depth_m"]
	return _rules["dig_interval_s"][tool_kind]["soil" if is_soil else "rock"]


## What plain ground gives at this point.
func ground_at(position: Vector3) -> String:
	return _soil_at(position) if _depth(position) < _rules["soil_depth_m"] else _rules["rock"]


## Hits a tree once. The last hit fells it.
func request_chop(player_id: String, chunk: Vector2i, plant_id: int) -> String:
	var tree: WorldGen.Plant = _world.plants.find(chunk, plant_id)
	if tree == null or not tree.is_tree:
		return NOT_POSSIBLE
	var trunk: Vector3 = tree.transform.origin
	trunk.y = clampf(_world.eye_of(player_id).y, trunk.y, trunk.y + 6.0)
	if not _is_near(player_id, trunk):
		return TOO_FAR
	var player: PlayerState = _state.player(player_id)
	if player.inventory.room_for("wood") < int(_rules["tree_wood"]):
		return BACKPACK_FULL
	if _is_too_soon(player_id, "chop"):
		return TOO_FAST
	_start_wait(player_id, "chop", _rules["chop_interval_s"])

	var key: Vector3i = Vector3i(chunk.x, chunk.y, plant_id)
	var has_axe: bool = Items.tool_kind(player.held_item()) == "axe"
	_chops[key] = _chops.get(key, 0.0) + (1.0 if has_axe else float(_rules["hands_speed"]))
	if _chops[key] < _rules["tree_hits_with_axe"]:
		return ""
	_chops.erase(key)
	_state.mark_gathered(chunk, plant_id, _state.minutes)
	player.inventory.add("wood", _rules["tree_wood"])
	_world.plants.refresh(chunk)
	return ""


## How close a tree is to falling, from 0 to 1.
func chop_progress(chunk: Vector2i, plant_id: int) -> float:
	var chops: float = _chops.get(Vector3i(chunk.x, chunk.y, plant_id), 0.0)
	return chops / float(_rules["tree_hits_with_axe"])


## Picks up a loose stick, rock or plant.
func request_pick_plant(player_id: String, chunk: Vector2i, plant_id: int) -> String:
	var plant: WorldGen.Plant = _world.plants.find(chunk, plant_id)
	if plant == null or plant.is_tree:
		return NOT_POSSIBLE
	if not _is_near(player_id, plant.transform.origin):
		return TOO_FAR
	if _is_too_soon(player_id, "pick up"):
		return TOO_FAST
	_start_wait(player_id, "pick up", _rules["pick_up_interval_s"])
	var gives: String = _world.gen.loose["types"][plant.type]["gives"]
	if not _state.player(player_id).inventory.add(gives, plant.amount):
		return BACKPACK_FULL
	_state.mark_gathered(chunk, plant_id, _state.minutes)
	_world.plants.refresh(chunk)
	return ""


## Picks up something that was dropped, or as much of it as fits.
func request_pick_drop(player_id: String, number: int) -> String:
	if not _state.drops.has(number):
		return NOT_POSSIBLE
	var drop: Dictionary = _state.drops[number]
	if not _is_near(player_id, drop["position"]):
		return TOO_FAR
	if _is_too_soon(player_id, "pick up"):
		return TOO_FAST
	_start_wait(player_id, "pick up", _rules["pick_up_interval_s"])
	var inventory: Inventory = _state.player(player_id).inventory
	var taken: int = mini(drop["count"], inventory.room_for(drop["id"]))
	if taken <= 0 or not inventory.add(drop["id"], taken):
		return BACKPACK_FULL
	drop["count"] -= taken
	if drop["count"] == 0:
		_state.drops.erase(number)
	return ""


## Drops some of a material in front of the player.
func request_drop_material(player_id: String, id: String, count: int) -> String:
	if not Items.is_material(id):
		return NOT_POSSIBLE
	if not _state.player(player_id).inventory.remove(id, count):
		return NOT_POSSIBLE
	_state.add_drop(id, count, _world.drop_point(player_id))
	return ""


## Drops everything in one slot in front of the player.
func request_drop_slot(player_id: String, slot: int) -> String:
	var taken: Dictionary = _state.player(player_id).inventory.take_slot(slot)
	if taken.is_empty():
		return NOT_POSSIBLE
	_state.add_drop(taken["id"], taken["count"], _world.drop_point(player_id))
	return ""


func request_swap_slots(player_id: String, a: int, b: int) -> String:
	return "" if _state.player(player_id).inventory.swap_slots(a, b) else NOT_POSSIBLE


func request_select(player_id: String, slot: int) -> String:
	if slot < 0 or slot >= int(_rules["quick_slots"]):
		return NOT_POSSIBLE
	_state.player(player_id).selected_slot = slot
	_state.player(player_id).inventory.changed.emit()
	return ""


func request_craft(player_id: String, recipe_id: String) -> String:
	if not _recipes.has(recipe_id):
		return NOT_POSSIBLE
	var inventory: Inventory = _state.player(player_id).inventory
	if not inventory.can_afford(_recipes[recipe_id]["needs"]):
		return "You don't have the materials"
	return "" if inventory.craft(_recipes[recipe_id]) else BACKPACK_FULL


# Units of each material in the ground a scoop would take out. Every voxel counts
# as the share of it that is solid now but wouldn't be afterwards, so digging the
# same place twice never gives more than was there.
func _measure_scoop(center: Vector3, radius: float) -> Dictionary[String, float]:
	var first: Vector3i = Vector3i((center - Vector3.ONE * (radius + 2.0)).floor())
	var ground: VoxelBuffer = _world.copy_ground(first, ceili(radius * 2.0 + 5.0))
	# Dig a copy first, with the terrain's own tool, to see exactly what goes.
	var dug: VoxelBuffer = _world.copy_ground(first, ground.get_size().x)
	var tool: VoxelTool = dug.get_voxel_tool()
	tool.channel = VoxelBuffer.CHANNEL_SDF
	tool.mode = VoxelTool.MODE_REMOVE
	tool.do_sphere(center - Vector3(first), radius)
	var surface: float = _world.gen.height_at(center.x, center.z)
	var soil: String = _soil_at(center)
	var veins: Array[WorldGen.Vein] = _world.ores.veins_touching(center, radius + 1.0)
	var found: Dictionary[String, float] = {}
	for x: int in ground.get_size().x:
		for y: int in ground.get_size().y:
			for z: int in ground.get_size().z:
				var at: Vector3 = Vector3(first + Vector3i(x, y, z))
				var now: float = ground.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF)
				var after: float = dug.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF)
				var taken: float = clampf(0.5 - now, 0.0, 1.0) - clampf(0.5 - after, 0.0, 1.0)
				if taken < 0.001:
					continue
				var id: String = soil if surface - at.y < _rules["soil_depth_m"] else _rules["rock"]
				var density: float = _rules["ground_units_per_m3"]
				for vein: WorldGen.Vein in veins:
					if _world.gen.is_in_vein(at, vein):
						id = vein.material
						density = _rules["ore_units_per_m3"]
						break
				found[id] = found.get(id, 0.0) + taken * density
	return found


# Trees fall and loose things are lost when their ground is dug away. They don't
# grow back, because there is nothing left to grow in.
func _topple_plants(center: Vector3, radius: float) -> void:
	var chunks: Dictionary[Vector2i, bool] = {}
	for corner: Vector3 in [Vector3(1, 0, 1), Vector3(1, 0, -1), Vector3(-1, 0, 1), Vector3(-1, 0, -1)]:
		chunks[_world.gen.chunk_at(center + corner * radius)] = true
	for chunk: Vector2i in chunks:
		var is_changed: bool = false
		for plant: WorldGen.Plant in _world.plants.all_in(chunk):
			var base: Vector3 = plant.transform.origin
			if base.distance_to(center) > radius + 1.0:
				continue
			if _world.is_solid(base + Vector3.DOWN * (0.1 if plant.is_tree else 0.3)):
				continue
			var was_standing: bool = _world.plants.find(chunk, plant.id) != null
			if was_standing and plant.is_tree:
				_state.add_drop("wood", _rules["tree_wood"], base + Vector3.UP * 1.5)
			_state.mark_gathered(chunk, plant.id, WorldState.NEVER)
			_chops.erase(Vector3i(chunk.x, chunk.y, plant.id))
			is_changed = is_changed or was_standing
		if is_changed:
			_world.plants.refresh(chunk)


func _depth(position: Vector3) -> float:
	return _world.gen.height_at(position.x, position.z) - position.y


func _soil_at(position: Vector3) -> String:
	var biome: int = _world.gen.column_at(position.x, position.z).biome
	return _rules["soil_by_biome"].get(_world.gen.biome_id(biome), _rules["rock"])


func _is_near(player_id: String, target: Vector3) -> bool:
	# A little extra allows for movement since the player clicked.
	var eye: Vector3 = _world.eye_of(player_id)
	return target.is_finite() and eye.distance_to(target) <= float(_rules["reach_m"]) + 0.5


func _is_too_soon(player_id: String, action: String) -> bool:
	return Time.get_ticks_msec() < _ready_at.get(player_id + " " + action, 0)


# A tenth less than the real wait, so a small delay never refuses a fair request.
func _start_wait(player_id: String, action: String, seconds: float) -> void:
	_ready_at[player_id + " " + action] = Time.get_ticks_msec() + int(seconds * 900.0)
