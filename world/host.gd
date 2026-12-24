class_name Host
extends RefCounted
## The one place that changes the world. Players ask, and the host checks every
## request before doing it. Each request returns "" if it worked, or the reason
## it didn't in plain words.
##
## The five checks: near enough (_is_near), allowed on this land (_is_allowed),
## has what it takes (each request), sensible values (handle), and not too fast
## (handle for everything together, is_too_soon for each kind of action).

const TOO_FAR: String = "Too far away"
const TOO_FAST: String = "Too fast"
const NOT_POSSIBLE: String = "That isn't possible"
const BACKPACK_FULL: String = "Your backpack is full"
const NOT_ALLOWED: String = "You can't do that on this land"
const NO_MONEY: String = "You don't have enough money"
const PRICE_CHANGED: String = "The price has changed. Have another look"
const NOT_YOURS: String = "This isn't your plot"
const RENTED_OUT: String = "This is rented out. End the rent first"
const TRADERS_LAND: String = "This is the trader's land"
const NO_DROPPING: String = "You couldn't pick it up again on this land"
const NEEDS_DIGGER: String = "You need a pick or a shovel in your hand"
## Every request a player can make, with the kinds of value it takes. Anything
## else is refused before it gets near the world.
const REQUESTS: Dictionary[String, Array] = {
	"dig": [TYPE_VECTOR3],
	"chop": [TYPE_VECTOR2I, TYPE_INT],
	"pick_plant": [TYPE_VECTOR2I, TYPE_INT],
	"pick_drop": [TYPE_INT],
	"drop_material": [TYPE_STRING, TYPE_INT],
	"drop_slot": [TYPE_INT],
	"swap_slots": [TYPE_INT, TYPE_INT],
	"select": [TYPE_INT],
	"craft": [TYPE_STRING],
	"chat": [TYPE_STRING],
	"claim_free": [TYPE_VECTOR2I],
	"claim": [TYPE_VECTOR2I, TYPE_INT],
	"sell_land": [TYPE_VECTOR2I],
	"list_land": [TYPE_VECTOR2I, TYPE_INT],
	"buy_land": [TYPE_VECTOR2I, TYPE_INT],
	"offer_rent": [TYPE_VECTOR2I, TYPE_INT],
	"rent": [TYPE_VECTOR2I, TYPE_INT],
	"end_rent": [TYPE_VECTOR2I],
	"set_access": [TYPE_VECTOR2I, TYPE_STRING, TYPE_INT],
	"build": [TYPE_ARRAY, TYPE_ARRAY],
	"cable": [TYPE_INT, TYPE_INT],
	"cut_cable": [TYPE_INT],
	"undo": [],
	"redo": [],
	"wire": [TYPE_INT, TYPE_INT, TYPE_STRING],
	"switch": [TYPE_INT],
	"get_up": [],
	"set_up": [TYPE_INT, TYPE_STRING, TYPE_STRING],
	"enter_code": [TYPE_INT, TYPE_STRING],
	"share": [TYPE_INT, TYPE_BOOL],
	"put": [TYPE_INT, TYPE_STRING, TYPE_INT],
	"take": [TYPE_INT, TYPE_STRING, TYPE_INT],
	"make": [TYPE_INT, TYPE_STRING, TYPE_INT],
	"cancel": [TYPE_INT, TYPE_INT],
	"trade_sell": [TYPE_STRING, TYPE_INT],
	"trade_buy": [TYPE_STRING, TYPE_INT],
	"creative": [TYPE_STRING, TYPE_STRING],
	"save_print": [TYPE_ARRAY, TYPE_STRING, TYPE_STRING, TYPE_BOOL],
	"forget_print": [TYPE_STRING],
	"make_item": [TYPE_INT, TYPE_STRING, TYPE_STRING, TYPE_BOOL],
	"copy_item": [TYPE_INT, TYPE_STRING],
	"mend": [TYPE_INT, TYPE_INT],
	"wear": [TYPE_INT],
	"offer_print": [TYPE_STRING, TYPE_INT],
	"buy_print": [TYPE_INT, TYPE_INT],
	"import_print": [TYPE_PACKED_BYTE_ARRAY],
	"picture": [TYPE_PACKED_BYTE_ARRAY],
	"place_print": [TYPE_STRING, TYPE_VECTOR3, TYPE_QUATERNION],
	"supply": [TYPE_INT],
	"take_down": [TYPE_INT],
}

var building: BuildHost
var machines: MachineHost
var rigs: RigHost
var logic: LogicHost
var belts: Belts
var creative: CreativeHost
var library: LibraryHost
var sites: SiteHost

var _world: GameWorld
var _state: WorldState
var _rules: Dictionary
var _net: Dictionary
## When each player may next do each kind of action, in milliseconds.
var _ready_at: Dictionary[String, int] = {}
## How many requests each player has left, and when that was worked out.
var _budgets: Dictionary[String, Vector2] = {}
## Since when each blocked player has been on land they may not enter, in seconds.
var _blocked_since: Dictionary[String, float] = {}
var _patience: float


func _init(world: GameWorld) -> void:
	_world = world
	_state = world.state
	building = BuildHost.new(world, self)
	machines = MachineHost.new(world, self)
	rigs = RigHost.new(world, self)
	logic = LogicHost.new(world)
	belts = Belts.new(world)
	creative = CreativeHost.new(world, self)
	library = LibraryHost.new(world, self)
	sites = SiteHost.new(world, self)
	_rules = _state.gathering
	_net = DataFile.load_dict(Session.DATA_PATH)
	_patience = DataFile.load_dict(Market.DATA_PATH)["blocked_patience_s"]


## The only way in. Takes a request from any player, including the host's own.
func handle(player_id: String, action: String, args: Array) -> String:
	if _is_flooding(player_id):
		return TOO_FAST
	if not REQUESTS.has(action) or args.size() != REQUESTS[action].size():
		return NOT_POSSIBLE
	for i: int in args.size():
		if typeof(args[i]) != REQUESTS[action][i]:
			return NOT_POSSIBLE
	return callv("request_" + action, [player_id] + args)


## Digs one scoop of ground and puts what was in it in the player's backpack.
func request_dig(player_id: String, center: Vector3) -> String:
	if is_too_soon(player_id, "dig"):
		return TOO_FAST
	if not _is_near(player_id, center) or not _world.gen.is_inside(center.x, center.z):
		return TOO_FAR
	var player: PlayerState = _state.player(player_id)
	var kind: String = Items.tool_kind(player.held_item())
	var is_drill: bool = kind == "drill"
	if _state.is_creative or is_drill:
		kind = "pick"
	if not _world.rules.can_dig_with(kind):
		return NEEDS_DIGGER
	var worn_out: String = "" if _state.is_creative else why_not_use(player.held_slot())
	if not worn_out.is_empty():
		return worn_out
	var radius: float = _rules["dig_radius_m"]
	if _world.gen.is_near_post(center.x, center.z):
		return TRADERS_LAND
	# A scoop over a border needs permission on both sides.
	for corner: Vector3 in [Vector3(1, 0, 1), Vector3(1, 0, -1), Vector3(-1, 0, 1), Vector3(-1, 0, -1)]:
		if not is_allowed(player_id, center + corner * (radius + 1.0)):
			return NOT_ALLOWED
	if center.y - radius <= _world.gen.bedrock + 1.0:
		return "Bedrock can't be dug"
	if not _world.is_ground_editable(center, radius + 4.0):
		return TOO_FAR

	var found: Dictionary[String, float] = _measure_scoop(center, radius)
	for id: String in found:
		if Items.tier_of(id) > 0:
			if kind != "pick":
				return "You need a pick for %s" % Items.name_of(id).to_lower()
			if not _state.is_creative and Items.tier_of(player.held_item()) < Items.tier_of(id) - 1:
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
		if not _state.is_creative:
			return BACKPACK_FULL
		units.clear()
	var seconds: float = _world.rules.dig_interval(player.held_item(), center)
	start_wait(player_id, "dig", seconds)
	_use(player, seconds)

	for id: String in found:
		if not units.has(id):
			continue
		player.leftovers[id] = found[id] + player.leftovers.get(id, 0.0) - units[id]
		if units[id] > 0:
			player.inventory.add(id, units[id])
	_world.remove_scoop(center, radius)
	_topple_plants(center, radius)
	building.check_ground(center, radius)
	return ""


## Hits a tree once. The last hit fells it.
func request_chop(player_id: String, chunk: Vector2i, plant_id: int) -> String:
	if not _is_chunk_near(player_id, chunk):
		return TOO_FAR
	var tree: WorldGen.Plant = _world.plants.find(chunk, plant_id)
	if tree == null or not tree.is_tree:
		return NOT_POSSIBLE
	var trunk: Vector3 = tree.transform.origin
	trunk.y = clampf(_world.eye_of(player_id).y, trunk.y, trunk.y + 6.0)
	if not _is_near(player_id, trunk):
		return TOO_FAR
	if not is_allowed(player_id, trunk):
		return NOT_ALLOWED
	var player: PlayerState = _state.player(player_id)
	var gives: Dictionary[String, int] = {"wood": _rules["tree_wood"]}
	var extra: Dictionary = _world.gen.trees["types"][tree.type].get("also_gives", {})
	for id: String in extra:
		gives[id] = extra[id]
	if not player.inventory.copy().change(gives):
		return BACKPACK_FULL
	if is_too_soon(player_id, "chop"):
		return TOO_FAST
	var has_axe: bool = Items.tool_kind(player.held_item()) == "axe"
	if has_axe and not _state.is_creative and not why_not_use(player.held_slot()).is_empty():
		return why_not_use(player.held_slot())
	start_wait(player_id, "chop", Items.swing_of(player.held_item(), _rules["chop_interval_s"]))
	if has_axe:
		_use(player, 0.0)

	var key: Vector3i = Vector3i(chunk.x, chunk.y, plant_id)
	var hits: float = _state.chops.get(key, 0.0) + (Items.speed_of(player.held_item()) if has_axe else float(_rules["hands_speed"]))
	if hits < _rules["tree_hits_with_axe"]:
		_state.set_chops(key, hits)
		return ""
	_state.set_chops(key, 0.0)
	_state.mark_gathered(chunk, plant_id, _state.minutes)
	player.inventory.change(gives)
	_world.plants.refresh(chunk)
	return ""


## Picks up a loose stick, rock or plant.
func request_pick_plant(player_id: String, chunk: Vector2i, plant_id: int) -> String:
	if not _is_chunk_near(player_id, chunk):
		return TOO_FAR
	var plant: WorldGen.Plant = _world.plants.find(chunk, plant_id)
	if plant == null or plant.is_tree:
		return NOT_POSSIBLE
	if not _is_near(player_id, plant.transform.origin):
		return TOO_FAR
	if not is_allowed(player_id, plant.transform.origin):
		return NOT_ALLOWED
	if is_too_soon(player_id, "pick up"):
		return TOO_FAST
	start_wait(player_id, "pick up", _rules["pick_up_interval_s"])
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
	if not is_allowed(player_id, drop["position"]):
		return NOT_ALLOWED
	if is_too_soon(player_id, "pick up"):
		return TOO_FAST
	start_wait(player_id, "pick up", _rules["pick_up_interval_s"])
	var inventory: Inventory = _state.player(player_id).inventory
	var taken: int = mini(drop["count"], inventory.room_for(drop["id"]))
	if taken <= 0 or not inventory.add(drop["id"], taken, drop.get("state", {})):
		return BACKPACK_FULL
	_state.set_drop_count(number, drop["count"] - taken)
	return ""


## Drops some of a material in front of the player.
func request_drop_material(player_id: String, id: String, count: int) -> String:
	if not Items.is_material(id):
		return NOT_POSSIBLE
	var at: Vector3 = _world.drop_point(player_id)
	if not is_allowed(player_id, at):
		return NO_DROPPING
	if not _state.player(player_id).inventory.remove(id, count):
		return NOT_POSSIBLE
	_state.add_drop(id, count, at)
	return ""


## Drops everything in one slot in front of the player.
func request_drop_slot(player_id: String, slot: int) -> String:
	var at: Vector3 = _world.drop_point(player_id)
	if not is_allowed(player_id, at):
		return NO_DROPPING
	var taken: Dictionary = _state.player(player_id).inventory.take_slot(slot)
	if taken.is_empty():
		return NOT_POSSIBLE
	_state.add_drop(taken["id"], taken["count"], at, Inventory.state_in(taken))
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
	if not _world.rules.recipes.has(recipe_id) or _world.rules.recipes[recipe_id]["station"] != Rules.HANDS:
		return NOT_POSSIBLE
	var inventory: Inventory = _state.player(player_id).inventory
	if not inventory.can_afford(_world.rules.recipes[recipe_id]["needs"]):
		return "You don't have the materials"
	return "" if inventory.craft(_world.rules.recipes[recipe_id]) else BACKPACK_FULL


## Why something can't be used right now: it's worn out or its energy is used up.
static func why_not_use(slot: Dictionary) -> String:
	if slot.is_empty():
		return ""
	if Items.joules_of(slot["id"]) > 0.0 and Items.energy_in(slot) <= 0.0:
		return "Its energy cells are empty. Charge it at a design bench"
	if Items.uses_left(slot) <= 0.0:
		return "It's worn out. Mend it at a design bench"
	return ""


# Wears down what's in hand a little, and for something with energy cells, uses
# as much as its motors need for this long.
func _use(player: PlayerState, seconds: float) -> void:
	if _state.is_creative or player.held_slot().is_empty():
		return
	var info: Dictionary = Items.items()[player.held_item()]
	if info.has("joules"):
		player.inventory.use_up(player.selected_slot, "used", float(info["watts"]) * seconds)
	if info.has("durability"):
		player.inventory.use_up(player.selected_slot, "wear", 1.0)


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
	var soil: String = _world.rules.soil_at(center)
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
			_state.set_chops(Vector3i(chunk.x, chunk.y, plant.id), 0.0)
			is_changed = is_changed or was_standing
		if is_changed:
			_world.plants.refresh(chunk)


## Says something to everyone.
func request_chat(player_id: String, text: String) -> String:
	if is_too_soon(player_id, "chat"):
		return TOO_FAST
	text = Profile.clean_text(text, _net["chat_length"])
	if text.is_empty():
		return NOT_POSSIBLE
	start_wait(player_id, "chat", _net["chat_interval_s"])
	_world.chat_said.emit(_state.player(player_id).name, text)
	return ""


## Takes a player's one free plot: a wild meadow chunk near the start.
func request_claim_free(player_id: String, chunk: Vector2i) -> String:
	var problem: String = _why_not_claim(player_id, chunk)
	if not problem.is_empty():
		return problem
	var player: PlayerState = _state.player(player_id)
	if player.has_used_free_plot:
		return "You already had your free plot"
	problem = _world.rules.land_prices.why_not_free(chunk)
	if not problem.is_empty():
		return problem
	player.has_used_free_plot = true
	_state.land.take(chunk, player_id, 0, 0, true)
	player.inventory.changed.emit()
	_announce(player_id, "claimed a plot")
	return ""


## Buys a wild chunk from the bank with a claim flag. "price" is what the player
## was shown, so nobody pays more than they agreed to.
func request_claim(player_id: String, chunk: Vector2i, price: int) -> String:
	var problem: String = _why_not_claim(player_id, chunk)
	if not problem.is_empty():
		return problem
	var player: PlayerState = _state.player(player_id)
	if player.inventory.count_of("claim_flag") < 1:
		return "You need a claim flag from the trading post"
	if price != _world.rules.land_prices.price(chunk, _state.land.paid_chunks(player_id)):
		return PRICE_CHANGED
	if player.money < price:
		return NO_MONEY
	_world.save_before_purchase()
	player.change_money(-price)
	player.inventory.remove("claim_flag", 1)
	_state.land.take(chunk, player_id, price, price, false)
	_announce(player_id, "bought a plot")
	return ""


## Sells a chunk back to the bank. It becomes wild land again.
func request_sell_land(player_id: String, chunk: Vector2i) -> String:
	if not _is_owner_here(player_id, chunk):
		return NOT_YOURS
	if not _state.land.chunks[chunk]["tenant"].is_empty():
		return RENTED_OUT
	_state.land.end_rent(chunk)
	var refund: int = _world.rules.land_prices.refund(_state.land.chunks[chunk])
	_state.land.release(chunk)
	_state.player(player_id).change_money(refund)
	return ""


## Offers a chunk to other players, or stops offering it.
func request_list_land(player_id: String, chunk: Vector2i, price: int) -> String:
	if not _is_owner_here(player_id, chunk):
		return NOT_YOURS
	if price < Land.NOT_FOR_SALE or price > _world.rules.land_prices.highest_price():
		return "That price isn't possible"
	if not _state.land.chunks[chunk]["tenant"].is_empty():
		return RENTED_OUT
	_state.land.set_asking(chunk, price)
	return ""


## Buys a chunk that another player offers.
func request_buy_land(player_id: String, chunk: Vector2i, price: int) -> String:
	if not _is_standing_in(player_id, chunk):
		return TOO_FAR
	var seller: String = _state.land.owner_of(chunk)
	if seller.is_empty() or seller == player_id:
		return NOT_POSSIBLE
	var entry: Dictionary = _state.land.chunks[chunk]
	if entry["asking"] < 0:
		return "This plot isn't for sale"
	if price != entry["asking"]:
		return PRICE_CHANGED
	if _state.player(player_id).money < price:
		return NO_MONEY
	if not entry["tenant"].is_empty():
		return RENTED_OUT
	_world.save_before_purchase()
	_state.land.end_rent(chunk)
	_state.player(player_id).change_money(-price)
	_state.player(seller).change_money(price)
	_state.land.take(chunk, player_id, price, entry["bank_paid"], false)
	_announce(player_id, "bought a plot from %s" % _state.player(seller).name)
	return ""


## Offers a whole plot for rent, or takes the offer back.
func request_offer_rent(player_id: String, chunk: Vector2i, price: int) -> String:
	if not _is_owner_here(player_id, chunk):
		return NOT_YOURS
	if price == 0 or price < Land.NOT_FOR_SALE or price > _world.rules.land_prices.highest_price():
		return "That price isn't possible"
	if not _state.land.chunks[chunk]["tenant"].is_empty():
		return RENTED_OUT
	_state.land.end_rent(chunk)
	if price > 0:
		_state.land.offer_rent(chunk, price)
	return ""


## Rents a plot. The first day is paid right away.
func request_rent(player_id: String, chunk: Vector2i, price: int) -> String:
	if not _is_standing_in(player_id, chunk):
		return TOO_FAR
	var landlord: String = _state.land.owner_of(chunk)
	if landlord.is_empty() or landlord == player_id:
		return NOT_POSSIBLE
	var entry: Dictionary = _state.land.chunks[chunk]
	if entry["rental"] == 0 or not entry["tenant"].is_empty():
		return "This plot isn't for rent"
	if price != entry["rent"]:
		return PRICE_CHANGED
	if not _state.player(player_id).change_money(-price):
		return NO_MONEY
	_state.player(landlord).change_money(price)
	_state.land.start_rent(chunk, player_id, _state.minutes + _state.day_minutes)
	_announce(player_id, "rented a plot from %s" % _state.player(landlord).name)
	return ""


## Ends a rental. The tenant may stop at any time. An owner who sends a tenant
## away pays back the day that was already paid for.
func request_end_rent(player_id: String, chunk: Vector2i) -> String:
	if not _is_standing_in(player_id, chunk) or not _state.land.chunks.has(chunk):
		return NOT_YOURS
	var entry: Dictionary = _state.land.chunks[chunk]
	var tenant: String = entry["tenant"]
	if tenant.is_empty():
		return NOT_POSSIBLE
	if player_id == entry["owner"]:
		if not _state.player(player_id).change_money(-entry["rent"]):
			return "You can't afford to pay back today's rent"
		_state.player(tenant).change_money(entry["rent"])
	elif player_id != tenant:
		return NOT_YOURS
	_state.land.end_rent(chunk)
	_world.chat_said.emit("", "%s no longer rents a plot" % _state.player(tenant).name)
	return ""


## Moves the rent of every in-game day that passed, also for players who are
## away. Whoever can't pay loses the rental.
func collect_rents() -> void:
	for chunk: Vector2i in _state.land.rents_due(_state.minutes):
		var entry: Dictionary = _state.land.chunks[chunk]
		var tenant: PlayerState = _state.player(entry["tenant"])
		if tenant.change_money(-entry["rent"]):
			_state.player(entry["owner"]).change_money(entry["rent"])
			_state.land.start_rent(chunk, entry["tenant"], entry["rent_due"] + _state.day_minutes)
		else:
			_state.land.end_rent(chunk)
			_world.chat_said.emit("", "%s couldn't pay the rent any more" % tenant.name)


## Where a player who has been stuck on a plot they're blocked from should be put,
## or Vector3.INF if they aren't stuck. Being pushed isn't always enough, because
## there can be a hill or a wall in the way.
func way_out_when_stuck(player_id: String, now: float) -> Vector3:
	var at: Vector3 = _state.player(player_id).position
	if player_id == GameWorld.LOCAL_PLAYER:
		at = _world.player.position
	var way: Vector3 = _state.land.way_out(player_id, at, _world.gen.chunk_size)
	if way.length() < 0.1:
		_blocked_since.erase(player_id)
		return Vector3.INF
	if not _blocked_since.has(player_id):
		_blocked_since[player_id] = now
	if now - _blocked_since[player_id] < _patience:
		return Vector3.INF
	_blocked_since.erase(player_id)
	var goal: Vector3 = at + way
	goal.y = maxf(_world.gen.height_at(goal.x, goal.z), _world.gen.sea_level) + 1.0
	return goal


## Sets what someone, or everyone, may do on a plot. A co-owner may do this too,
## but can't sell the plot or lock out its owner.
func request_set_access(player_id: String, chunk: Vector2i, person: String, level: int) -> String:
	if not _is_standing_in(player_id, chunk):
		return TOO_FAR
	if not _state.land.chunks.has(chunk):
		return NOT_YOURS
	if _state.land.level_of(player_id, chunk) < Land.Level.CO_OWNER:
		return NOT_YOURS
	if person == _state.land.owner_of(chunk) or person == player_id:
		return NOT_POSSIBLE
	if person != Land.EVERYONE and not _state.players.has(person):
		return NOT_POSSIBLE
	if level < -1 or level > Land.Level.CO_OWNER:
		return NOT_POSSIBLE
	_state.land.set_access(chunk, person, level)
	return ""


## Takes parts away and puts new ones in. Everything in build mode is this.
func request_build(player_id: String, remove: Array, add: Array) -> String:
	return building.build(player_id, remove, add)


func request_cable(player_id: String, a: int, b: int) -> String:
	return building.lay_cable(player_id, a, b)


func request_cut_cable(player_id: String, number: int) -> String:
	return building.cut_cable(player_id, number)


func request_wire(player_id: String, from: int, to: int, port: String) -> String:
	return building.lay_wire(player_id, from, to, port)


func request_creative(player_id: String, what: String, which: String) -> String:
	return creative.handle(player_id, what, which)


func request_save_print(
	player_id: String, ids: Array, name: String, about: String, locked: bool
) -> String:
	return library.save(player_id, ids, name, about, locked)


func request_forget_print(player_id: String, id: String) -> String:
	return library.forget(player_id, id)


func request_make_item(
	player_id: String, bench: int, name: String, about: String, locked: bool
) -> String:
	return library.make_item(player_id, bench, name, about, locked)


func request_copy_item(player_id: String, bench: int, id: String) -> String:
	return library.copy_item(player_id, bench, id)


func request_mend(player_id: String, bench: int, slot: int) -> String:
	return library.mend(player_id, bench, slot)


func request_wear(player_id: String, slot: int) -> String:
	return library.wear(player_id, slot)


func request_offer_print(player_id: String, id: String, price: int) -> String:
	return library.offer(player_id, id, price)


func request_buy_print(player_id: String, number: int, price: int) -> String:
	return library.buy(player_id, number, price)


func request_import_print(player_id: String, bytes: PackedByteArray) -> String:
	return library.bring_in(player_id, bytes)


func request_picture(player_id: String, bytes: PackedByteArray) -> String:
	return library.bring_picture(player_id, bytes)


func request_place_print(player_id: String, id: String, pos: Vector3, rot: Quaternion) -> String:
	return sites.place(player_id, id, pos, rot)


func request_supply(player_id: String, number: int) -> String:
	return sites.supply(player_id, number)


func request_take_down(player_id: String, number: int) -> String:
	return sites.take_down(player_id, number)


func request_get_up(player_id: String) -> String:
	return rigs.leave(player_id)


func request_set_up(player_id: String, id: int, key: String, text: String) -> String:
	return machines.set_up(player_id, id, key, text)


func request_enter_code(player_id: String, id: int, code: String) -> String:
	return machines.enter_code(player_id, id, code)


func request_switch(player_id: String, id: int) -> String:
	return machines.switch(player_id, id)


func request_share(player_id: String, id: int, is_shared: bool) -> String:
	return machines.share(player_id, id, is_shared)


func request_put(player_id: String, id: int, what: String, count: int) -> String:
	return machines.put(player_id, id, what, count)


func request_take(player_id: String, id: int, what: String, count: int) -> String:
	return machines.take(player_id, id, what, count)


func request_make(player_id: String, id: int, recipe: String, count: int) -> String:
	return machines.make(player_id, id, recipe, count)


func request_cancel(player_id: String, id: int, index: int) -> String:
	return machines.cancel(player_id, id, index)


func request_undo(player_id: String) -> String:
	return building.undo(player_id)


func request_redo(player_id: String) -> String:
	return building.redo(player_id)


## Sells materials to the trader.
func request_trade_sell(player_id: String, id: String, count: int) -> String:
	if not _is_at_post(player_id):
		return TOO_FAR
	var player: PlayerState = _state.player(player_id)
	if not Items.is_material(id) or count <= 0 or player.inventory.count_of(id) < count:
		return NOT_POSSIBLE
	_state.market.pass_time(_state.minutes)
	var offer: int = _state.market.offer(id, count)
	if offer <= 0:
		return "That's too little to sell"
	player.inventory.remove(id, count)
	player.change_money(offer)
	_state.market.add_sale(id, count)
	return ""


## Buys something from the trader.
func request_trade_buy(player_id: String, id: String, count: int) -> String:
	if not _is_at_post(player_id):
		return TOO_FAR
	if not Items.exists(id) or count <= 0 or count > _state.market.largest_trade():
		return NOT_POSSIBLE
	var price: int = _state.market.asking(id, count)
	if price < 0:
		return NOT_POSSIBLE
	var player: PlayerState = _state.player(player_id)
	if player.money < price:
		return NO_MONEY
	if not player.inventory.add(id, count):
		return BACKPACK_FULL
	player.change_money(-price)
	return ""


func _why_not_claim(player_id: String, chunk: Vector2i) -> String:
	if not _is_standing_in(player_id, chunk):
		return TOO_FAR
	if _world.gen.is_landmark(chunk):
		return TRADERS_LAND
	if _state.land.chunks.has(chunk):
		return "Someone already owns this plot"
	return ""


func _is_standing_in(player_id: String, chunk: Vector2i) -> bool:
	return _world.gen.chunk_at(_world.eye_of(player_id)) == chunk


func _is_owner_here(player_id: String, chunk: Vector2i) -> bool:
	return _is_standing_in(player_id, chunk) and _state.land.owner_of(chunk) == player_id


func _is_at_post(player_id: String) -> bool:
	var eye: Vector3 = _world.eye_of(player_id)
	var reach: float = _world.gen.landmarks["trading_post"]["trade_within_m"]
	for post: Transform3D in _world.gen.posts:
		if post.origin.distance_to(eye) <= reach:
			return true
	return false


func _announce(player_id: String, what: String) -> void:
	_world.chat_said.emit("", "%s %s" % [_state.player(player_id).name, what])


## Digging, taking and building need the Builder level on someone's plot.
## Wild land is open to everyone.
func is_allowed(player_id: String, position: Vector3) -> bool:
	return _state.land.level_of(player_id, _world.gen.chunk_at(position)) >= Land.Level.BUILDER


func _is_chunk_near(player_id: String, chunk: Vector2i) -> bool:
	var offset: Vector2i = chunk - _world.gen.chunk_at(_world.eye_of(player_id))
	return absi(offset.x) <= 1 and absi(offset.y) <= 1


func _is_near(player_id: String, target: Vector3) -> bool:
	# A little extra allows for movement since the player clicked.
	var eye: Vector3 = _world.eye_of(player_id)
	return target.is_finite() and eye.distance_to(target) <= float(_rules["reach_m"]) + 0.5


# Requests don't arrive evenly over a network, so one may come a little early.
# The wait still adds up in full, so nobody can go faster for long.
func is_too_soon(player_id: String, action: String) -> bool:
	var early: float = _net["lag_allowance_s"]
	return Time.get_ticks_msec() < _ready_at.get(player_id + " " + action, 0) - int(early * 1000.0)


func start_wait(player_id: String, action: String, seconds: float) -> void:
	var key: String = player_id + " " + action
	_ready_at[key] = maxi(_ready_at.get(key, 0), Time.get_ticks_msec()) + int(seconds * 1000.0)


## Forgets a wait, for things the host does in one go.
func end_wait(player_id: String, action: String) -> void:
	_ready_at.erase(player_id + " " + action)


# Everyone gets a steady allowance of requests, with some saved up for a burst.
func _is_flooding(player_id: String) -> bool:
	var burst: float = _net["request_burst"]
	var now: float = Time.get_ticks_msec() / 1000.0
	var budget: Vector2 = _budgets.get(player_id, Vector2(burst, now))
	var left: float = minf(budget.x + (now - budget.y) * float(_net["requests_per_second"]), burst)
	_budgets[player_id] = Vector2(maxf(left - 1.0, 0.0), now)
	return left < 1.0
