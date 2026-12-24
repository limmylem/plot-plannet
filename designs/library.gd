class_name Library
extends RefCounted
## Every blueprint and designed item in a world: who has which, what's for sale,
## and what's being built from one. Only the Host changes this, through LibraryHost
## and SiteHost.
##
## A blueprint is never changed after it's made, so that every copy is the same:
## {"id", "kind": "build" or "item", "name", "about", "author": player id or "",
## "author_name", "locked": buyers can't sell it on, "parts", "wires": [[from, to,
## port]], "settings": {part: {key: text}}}. Its parts stand around their middle
## and are counted from 0. In a part, "on" is -1 for the first part.

## Something changed: what kind of thing, which one, and what it is now.
signal changed(kind: String, key: Variant, value: Variant)

const BUILD: String = "build"
const ITEM: String = "item"

## All that anyone could still need, by id.
var prints: Dictionary[String, Dictionary] = {}
## Player to the ids of the blueprints they have, oldest first.
var owned: Dictionary[String, Dictionary] = {}
## What's for sale: number to {"print", "seller", "price"}.
var offers: Dictionary[int, Dictionary] = {}
## What's being built from a blueprint: number to {"print", "pos", "rot", "owner",
## "ids": the part that each part became, or 0, "store": units that were brought,
## "problem"}. Never changed, only replaced.
var sites: Dictionary[int, Dictionary] = {}


## Gives a blueprint its id, which comes from everything in it.
static func seal(content: Dictionary) -> Dictionary:
	var result: Dictionary = content.duplicate()
	result.erase("id")
	var sum: HashingContext = HashingContext.new()
	sum.start(HashingContext.HASH_SHA256)
	sum.update(var_to_bytes(result))
	result["id"] = "d_" + sum.finish().hex_encode().left(24)
	return result


## Makes a blueprint known. Designed items can be used from then on.
func add(blueprint: Dictionary) -> void:
	if prints.has(blueprint["id"]):
		return
	if blueprint["kind"] == ITEM:
		Items.add_design(blueprint["id"], ItemDesign.info_of(blueprint["id"], blueprint["name"], blueprint["parts"]))
	prints[blueprint["id"]] = blueprint
	changed.emit("print", blueprint["id"], blueprint)


func has(player_id: String, id: String) -> bool:
	return owned.has(player_id) and owned[player_id].has(id)


func count_of(player_id: String) -> int:
	return owned[player_id].size() if owned.has(player_id) else 0


func set_owned(player_id: String, id: String, is_theirs: bool) -> void:
	if not owned.has(player_id):
		owned[player_id] = {}
	if is_theirs:
		owned[player_id][id] = true
	else:
		owned[player_id].erase(id)
	changed.emit("owned", player_id, [id, is_theirs])


## Puts something up for sale, or with {} takes it back.
func set_offer(number: int, offer: Dictionary) -> void:
	if offer.is_empty():
		offers.erase(number)
	else:
		offers[number] = offer
	changed.emit("offer", number, offer)


func set_site(number: int, site: Dictionary) -> void:
	if site.is_empty():
		sites.erase(number)
	else:
		sites[number] = site
	changed.emit("site", number, site)


func add_picture(bytes: PackedByteArray) -> String:
	var id: String = Pictures.add(bytes)
	if not id.is_empty():
		changed.emit("picture", id, Pictures.packed(id))
	return id


## Makes a change that the host reported.
func apply(kind: String, key: Variant, value: Variant) -> void:
	match kind:
		"print":
			add(value)
		"owned":
			set_owned(key, value[0], value[1])
		"offer":
			set_offer(key, value)
		"site":
			set_site(key, value)
		"picture":
			add_picture(value)


## True if this player may sell a blueprint or send it off as a file: it and every
## designed item in it is their own, or its creator lets others do that.
func may_share(player_id: String, id: String) -> bool:
	return has(player_id, id) and (items_in(id) + [id]).all(func(what: String) -> bool:
		return prints[what]["author"] == player_id or not prints[what]["locked"])


## The designed items that a blueprint needs.
func items_in(id: String) -> Array[String]:
	var result: Array[String] = []
	for part: Dictionary in prints[id]["parts"]:
		if prints.has(part["mat"]) and part["mat"] not in result:
			result.append(part["mat"])
	return result


## Gives a player a blueprint, with the designs of the items in it, or they could
## never finish it.
func give(player_id: String, id: String) -> void:
	for what: String in items_in(id) + [id]:
		if not has(player_id, what):
			set_owned(player_id, what, true)


## The offer that a player has for a blueprint, or 0.
func offer_of(player_id: String, id: String) -> int:
	for number: int in offers:
		if offers[number]["seller"] == player_id and offers[number]["print"] == id:
			return number
	return 0


## Everything it takes to build a blueprint, with the wire for its cables.
static func needs_of(blueprint: Dictionary) -> Dictionary[String, int]:
	var result: Dictionary[String, int] = Parts.costs(blueprint["parts"])
	for wire: Array in blueprint["wires"]:
		result[BuildHost.WIRE] = result.get(BuildHost.WIRE, 0) + wire_for(blueprint, wire)
	return result


static func wire_for(blueprint: Dictionary, wire: Array) -> int:
	var a: Dictionary = blueprint["parts"][wire[0]]
	var b: Dictionary = blueprint["parts"][wire[1]]
	return BuildHost.cable_wire(a, b) if wire[2] == "" else BuildHost.signal_wire(a, b)


## The parts of a blueprint where they'd stand. One that's on a joint still says
## which by its place in the list.
static func placed(blueprint: Dictionary, pos: Vector3, rot: Quaternion) -> Array[Dictionary]:
	var move: Transform3D = Transform3D(Basis(rot), pos)
	var result: Array[Dictionary] = []
	for part: Dictionary in blueprint["parts"]:
		result.append(Parts.moved(part, move))
	return result


## The parts that stand on a design bench: everything whose middle is above it.
static func on_bench(builds: BuildState, bench: int) -> Array[int]:
	var result: Array[int] = []
	var part: Dictionary = builds.parts.get(bench, {})
	if part.is_empty():
		return result
	var size: Vector3 = part["size"]
	var high: float = ItemDesign.rules()["bench_height_m"]
	var area: AABB = AABB(
		Vector3(-size.x * 0.5, size.y * 0.5, -size.z * 0.5), Vector3(size.x, high, size.z)
	)
	var back: Transform3D = Parts.place_of(part).affine_inverse()
	for id: int in builds.parts_in(Parts.place_of(part) * area):
		if id != bench and area.has_point(back * Vector3(builds.parts[id]["pos"])):
			result.append(id)
	return result


## Parts as they are in a blueprint: seen from "frame", around their middle, and
## with nothing that only counts in the world.
static func parts_from(builds: BuildState, ids: Array[int], frame: Transform3D) -> Array[Dictionary]:
	var places: Dictionary[int, int] = {}
	for i: int in ids.size():
		places[ids[i]] = -i - 1
	var back: Transform3D = frame.affine_inverse()
	var result: Array[Dictionary] = []
	for id: int in ids:
		var part: Dictionary = Parts.moved(builds.parts[id], back)
		part.erase("id")
		part.erase("on")
		var on: int = builds.parts[id].get("on", 0)
		if places.has(on):
			part["on"] = places[on]
		result.append(part)
	var middle: Vector3 = ItemDesign.box_of(result).get_center()
	for part: Dictionary in result:
		part["pos"] -= middle
	return result


func to_data(builds: BuildState) -> Dictionary:
	var used: Dictionary[String, bool] = {}
	for player_id: String in owned:
		used.merge(owned[player_id])
	for thing: Dictionary in offers.values() + sites.values():
		used[thing["print"]] = true
	var kept: Dictionary = {}
	var pictures: Dictionary = {}
	for id: String in prints:
		# An item can be in anyone's bag or on the ground, so those all stay.
		if used.has(id) or prints[id]["kind"] == ITEM:
			kept[id] = prints[id]
			_note_pictures(prints[id]["parts"], pictures)
	_note_pictures(builds.parts.values(), pictures)
	for section: Dictionary in builds.loose.values():
		_note_pictures(section["parts"], pictures)
	return {
		"prints": kept, "owned": owned.duplicate(true), "offers": offers.duplicate(),
		"sites": sites.duplicate(), "pictures": pictures,
	}


## A copy without what others have.
static func hide_others(data: Dictionary, player_id: String) -> void:
	data["owned"] = {player_id: data["owned"].get(player_id, {})}


func load_data(data: Dictionary) -> void:
	for id: String in data["pictures"]:
		Pictures.add(data["pictures"][id])
	for id: String in data["prints"]:
		add(data["prints"][id])
	for player_id: String in data["owned"]:
		owned[player_id] = data["owned"][player_id].duplicate()
	offers.assign(data["offers"])
	sites.assign(data["sites"])


static func empty_data() -> Dictionary:
	return {"prints": {}, "owned": {}, "offers": {}, "sites": {}, "pictures": {}}


func _note_pictures(parts: Array, found: Dictionary) -> void:
	for part: Dictionary in parts:
		for paint: Dictionary in part.get("paints", []):
			found[paint["pic"]] = Pictures.packed(paint["pic"])
