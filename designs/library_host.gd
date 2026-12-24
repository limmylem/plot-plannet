class_name LibraryHost
extends RefCounted
## The host's side of the design bench, blueprints and pictures. A blueprint never
## makes anything for free: what's built or made from one costs its materials.

const NOT_YOURS: String = "You don't have that blueprint"
const LOCKED: String = "Its creator doesn't let others sell it or give it away"
const TOO_MANY: String = "You have too many blueprints. Delete one first"
const NOTHING_CHOSEN: String = "Select what you want to save first"
const TOO_LARGE: String = "That's too much for one blueprint: %d parts is the most"
const ALREADY_HAVE: String = "You have that blueprint already"
const NOT_A_BENCH: String = "You need a design bench for that"
const EMPTY_FIRST: String = "Your backpack is too full to take that off"
const NO_MATERIALS: String = "You don't have the materials"

var _world: GameWorld
var _host: Host
var _state: WorldState
var _library: Library
var _rules: Dictionary


func _init(world: GameWorld, host: Host) -> void:
	_world = world
	_host = host
	_state = world.state
	_library = world.state.library
	_rules = ItemDesign.rules()


## Saves parts that stand in the world as a blueprint.
func save(player_id: String, ids: Array, name: String, about: String, locked: bool) -> String:
	if _host.is_too_soon(player_id, "blueprint"):
		return Host.TOO_FAST
	if ids.is_empty():
		return NOTHING_CHOSEN
	if ids.size() > int(_rules["most_parts"]):
		return TOO_LARGE % _rules["most_parts"]
	if not why_no_more(player_id).is_empty():
		return why_no_more(player_id)
	var chosen: Array[int] = []
	var seen: Dictionary[int, bool] = {}
	var eye: Vector3 = _world.eye_of(player_id)
	for id: Variant in ids:
		if not id is int or seen.has(id) or not _state.builds.parts.has(id):
			return Host.NOT_POSSIBLE
		if _state.builds.rigs.has(id):
			return BuildHost.RUNNING
		var at: Vector3 = _state.builds.parts[id]["pos"]
		if eye.distance_to(at) > float(Parts.rules()["host_reach_m"]) + 30.0:
			return Host.TOO_FAR
		# Nobody takes a copy of what someone else built without being let in.
		if not _host.is_allowed(player_id, at):
			return Host.NOT_ALLOWED
		seen[id] = true
		chosen.append(id)
	var blueprint: Dictionary = _content(player_id, Library.BUILD, name, about, locked)
	blueprint["parts"] = Library.parts_from(_state.builds, chosen, Transform3D.IDENTITY)
	for i: int in chosen.size():
		for number: int in _state.builds.cables_at(chosen[i]):
			var cable: Dictionary = _state.builds.cables[number]
			if cable["a"] == chosen[i] and seen.has(cable["b"]):
				blueprint["wires"].append([i, chosen.find(cable["b"]), cable.get("port", "")])
		var device: Device = _state.builds.devices.get(chosen[i])
		if device != null and not device.settings.is_empty():
			blueprint["settings"][i] = device.settings.duplicate()
	blueprint = Library.seal(blueprint)
	if _library.has(player_id, blueprint["id"]):
		return ALREADY_HAVE
	_host.start_wait(player_id, "blueprint", _rules["save_interval_s"])
	_library.add(blueprint)
	_library.set_owned(player_id, blueprint["id"], true)
	return ""


func forget(player_id: String, id: String) -> String:
	if not _library.has(player_id, id):
		return NOT_YOURS
	var offer: int = _library.offer_of(player_id, id)
	if offer > 0:
		_library.set_offer(offer, {})
	_library.set_owned(player_id, id, false)
	return ""


# --- The design bench ---


## Turns what stands on a bench into an item in the player's backpack.
func make_item(player_id: String, bench: int, name: String, about: String, locked: bool) -> String:
	var reason: String = _why_not_bench(player_id, bench)
	if not reason.is_empty():
		return reason
	if _host.is_too_soon(player_id, "blueprint"):
		return Host.TOO_FAST
	if not why_no_more(player_id).is_empty():
		return why_no_more(player_id)
	var ids: Array[int] = Library.on_bench(_state.builds, bench)
	if ids.any(func(id: int) -> bool: return _state.builds.rigs.has(id)):
		return BuildHost.RUNNING
	var place: Transform3D = Parts.place_of(_state.builds.parts[bench])
	var parts: Array[Dictionary] = []
	if not ids.is_empty():
		parts = Library.parts_from(_state.builds, ids, place)
	reason = ItemDesign.why_not(parts)
	if not reason.is_empty():
		return reason
	for part: Dictionary in parts:
		# In an item nothing turns, so it doesn't matter what's on a joint.
		part.erase("on")
	var blueprint: Dictionary = _content(player_id, Library.ITEM, name, about, locked)
	blueprint["parts"] = parts
	blueprint = Library.seal(blueprint)
	var id: String = blueprint["id"]
	Items.add_design(id, ItemDesign.info_of(id, blueprint["name"], parts))
	var bag: Inventory = _state.player(player_id).inventory
	if bag.room_for(id) < 1:
		return Host.BACKPACK_FULL
	_host.start_wait(player_id, "blueprint", _rules["save_interval_s"])
	_library.add(blueprint)
	_library.set_owned(player_id, id, true)
	_host.building.use_up(ids)
	bag.add(id, 1)
	return ""


## Makes another one of an item, from materials in the backpack.
func copy_item(player_id: String, bench: int, id: String) -> String:
	var reason: String = _why_not_bench(player_id, bench)
	if not reason.is_empty():
		return reason
	if not _library.has(player_id, id) or _library.prints[id]["kind"] != Library.ITEM:
		return NOT_YOURS
	var changes: Dictionary[String, int] = {id: 1}
	if not _state.is_creative:
		var needs: Dictionary[String, int] = Library.needs_of(_library.prints[id])
		if not _state.player(player_id).inventory.can_afford(needs):
			return NO_MATERIALS
		for need: String in needs:
			changes[need] = -needs[need]
	return "" if _state.player(player_id).inventory.change(changes) else Host.BACKPACK_FULL


## Makes a worn item like new. It takes a share of the materials it's made of.
func mend(player_id: String, bench: int, slot: int) -> String:
	var reason: String = _why_not_bench(player_id, bench)
	if not reason.is_empty():
		return reason
	var bag: Inventory = _state.player(player_id).inventory
	if slot < 0 or slot >= bag.slots.size() or bag.slots[slot].is_empty():
		return Host.NOT_POSSIBLE
	var needs: Dictionary[String, int] = mending(bag.slots[slot])
	if needs.is_empty():
		return Host.NOT_POSSIBLE
	if not _state.is_creative:
		if not bag.can_afford(needs):
			return NO_MATERIALS
		for id: String in needs:
			bag.remove(id, needs[id])
	bag.use_up(slot, "wear", -INF)
	return ""


## The materials that mending something takes. {} if it isn't worn.
static func mending(slot: Dictionary) -> Dictionary[String, int]:
	var result: Dictionary[String, int] = {}
	if slot.get("wear", 0.0) <= 0.0:
		return result
	var info: Dictionary = Items.items()[slot["id"]]
	var share: float = float(ItemDesign.rules()["items"]["mend_share"]) * minf(
		float(slot["wear"]) / float(info["durability"]), 1.0
	)
	var costs: Dictionary[String, int] = Parts.costs(info["parts"])
	for id: String in costs:
		if Items.is_material(id):
			result[id] = ceili(costs[id] * share)
	return result


## Puts on the bag in this slot, or with -1 takes off the one they wear.
func wear(player_id: String, slot: int) -> String:
	var player: PlayerState = _state.player(player_id)
	var bag: Inventory = player.inventory
	if slot == -1:
		slot = bag.slots.find({})
		if slot < 0:
			return Host.BACKPACK_FULL
		if player.worn.is_empty():
			return Host.NOT_POSSIBLE
	elif slot < 0 or slot >= bag.slots.size() or bag.slots[slot].is_empty():
		return Host.NOT_POSSIBLE
	var wanted: Dictionary = bag.slots[slot]
	if not wanted.is_empty() and Items.room_of(wanted["id"]) == 0:
		return "That can't be worn"
	if bag.units_used() > player.units_with(wanted):
		return EMPTY_FIRST
	bag.slots[slot] = player.worn
	player.put_on(wanted)
	return ""


# --- Selling and sharing ---


## Offers copies of a blueprint for this much, or with a price below 0 stops that.
func offer(player_id: String, id: String, price: int) -> String:
	if not _library.has(player_id, id):
		return NOT_YOURS
	var number: int = _library.offer_of(player_id, id)
	if price < 0:
		if number == 0:
			return Host.NOT_POSSIBLE
		_library.set_offer(number, {})
		return ""
	if not _library.may_share(player_id, id):
		return LOCKED
	if price > int(_rules["highest_price"]):
		return "That price isn't possible"
	if number == 0:
		number = _state.builds.new_id()
	_library.set_offer(number, {"print": id, "seller": player_id, "price": price})
	return ""


## Buys a copy. "price" is what the player was shown.
func buy(player_id: String, number: int, price: int) -> String:
	if not _library.offers.has(number):
		return "That isn't for sale any more"
	var what: Dictionary = _library.offers[number]
	if what["seller"] == player_id:
		return Host.NOT_POSSIBLE
	if _library.has(player_id, what["print"]):
		return ALREADY_HAVE
	if price != what["price"]:
		return Host.PRICE_CHANGED
	if not why_no_more(player_id).is_empty():
		return why_no_more(player_id)
	if not _state.player(player_id).change_money(-price):
		return Host.NO_MONEY
	_state.player(what["seller"]).change_money(price)
	_library.give(player_id, what["print"])
	return ""


## Takes in a blueprint from a file. Everything in it is checked first.
func bring_in(player_id: String, bytes: PackedByteArray) -> String:
	if _host.is_too_soon(player_id, "import"):
		return Host.TOO_FAST
	if not why_no_more(player_id).is_empty():
		return why_no_more(player_id)
	_host.start_wait(player_id, "import", _rules["import_interval_s"])
	var read: Dictionary = PrintFile.read(bytes, _world)
	if read.has("problem"):
		return read["problem"]
	if _library.has(player_id, read["print"]["id"]):
		return ALREADY_HAVE
	for picture: PackedByteArray in read["pictures"]:
		_library.add_picture(picture)
	for design: Dictionary in read["items"]:
		_library.add(design)
	_library.add(read["print"])
	_library.give(player_id, read["print"]["id"])
	return ""


## Makes a picture known, so that a part can have it.
func bring_picture(player_id: String, bytes: PackedByteArray) -> String:
	if _host.is_too_soon(player_id, "picture"):
		return Host.TOO_FAST
	_host.start_wait(player_id, "picture", _rules["pictures"]["interval_s"])
	if Pictures.count() >= int(_rules["pictures"]["most"]):
		return "This world has too many pictures already"
	return Host.NOT_POSSIBLE if _library.add_picture(bytes).is_empty() else ""


## Why a player can't have another blueprint, or "".
func why_no_more(player_id: String) -> String:
	if _library.count_of(player_id) >= int(_rules["most_blueprints"]):
		return TOO_MANY
	if _library.prints.size() >= int(_rules["most_designs"]):
		return "This world has too many designs already"
	return ""


func _content(player_id: String, kind: String, name: String, about: String, locked: bool) -> Dictionary:
	name = Profile.clean_text(name, _rules["name_length"])
	if name.is_empty():
		name = "My item" if kind == Library.ITEM else "My build"
	return {
		"kind": kind, "name": name, "about": Profile.clean_text(about, _rules["about_length"]),
		"author": player_id, "author_name": _state.player(player_id).name, "locked": locked,
		"parts": [], "wires": [], "settings": {},
	}


func _why_not_bench(player_id: String, bench: int) -> String:
	var reason: String = _host.machines.why_not_use(player_id, bench)
	if reason.is_empty() and _state.builds.devices[bench].kind() != "bench":
		return NOT_A_BENCH
	if reason.is_empty() and not _state.builds.parts.has(bench):
		return Host.NOT_POSSIBLE
	return reason
