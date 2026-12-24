class_name Device
extends RefCounted
## What a placed machine is doing: a door that's open, a chest and what's in it, a
## furnace and its jobs. The machine itself is a part like any other, with the
## same id. Only the Host changes this, through MachineHost.

const RULES_PATH: String = "res://data/power.json"

static var _rules: Dictionary = {}

var id: int
## Which machine this is, like "furnace".
var item: String
var is_on: bool = true
var is_open: bool = false
## Lets visitors use a door, and helpers use anything else.
var is_shared: bool = false
## What's inside, or null for machines that hold nothing.
var store: Inventory
## What a station has been told to make: {"recipe": String, "left": int}.
var jobs: Array[Dictionary] = []
## Seconds of work done on the first job.
var progress: float = 0.0
## How much faster a station works because of its room.
var speed: float = 1.0
## Energy in a battery, and left in burning coal, in joules.
var charge: float = 0.0
var fuel: float = 0.0
## Seconds a hand crank keeps turning.
var wound: float = 0.0
## Part of a unit of oil that a pump has brought up.
var drops: float = 0.0
## What the player set, by name. What's missing is as the data says.
var settings: Dictionary = {}
## What it sends down its signal wires: a number, yes or no, or text.
var value: Variant = 0.0
## What a logic part has to remember between moments.
var kept: Dictionary = {}
## The watts that something that moves could use right now. Not saved.
var wants: float = 0.0
## For a machine that uses power, how much of what it needs it gets, from 0 to 1.
## For one that makes power, how many watts it makes.
var power: float = 0.0
## Its power network, in watts: made, used, into batteries and wasted.
var network: PackedFloat32Array = [0.0, 0.0, 0.0, 0.0]


func _init(p_id: int, p_item: String) -> void:
	id = p_id
	item = p_item
	var info: Dictionary = info_of(item)
	is_on = info["kind"] != "lever"
	if info["kind"] == "station":
		store = Inventory.new(rules()["station_units"], rules()["station_slots"])
	elif info.has("units"):
		store = Inventory.new(info["units"], info["slots"])


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = DataFile.load_dict(RULES_PATH)
	return _rules


static func is_device(item_id: String) -> bool:
	return Items.items().get(item_id, {}).has("device")


## What the data says about a machine.
static func info_of(item_id: String) -> Dictionary:
	return Items.items()[item_id]["device"]


func info() -> Dictionary:
	return info_of(item)


func kind() -> String:
	return info()["kind"]


## True if something is inside that would be lost with the machine.
func is_holding() -> bool:
	if not jobs.is_empty():
		return true
	return store != null and not store.is_empty()


## True if a cable can be joined to it.
func has_plug() -> bool:
	if info().get("joint", "") == "stand":
		return true
	return info().get("watts", 0) > 0 or info().has("makes") or kind() == "battery"


## The places a signal wire can go into: name to what it's called.
func inputs() -> Dictionary:
	return info().get("inputs", {})


## True if a signal wire can start from it.
func has_output() -> bool:
	return info().has("gives")


func joint() -> String:
	return info().get("joint", "")


## What a setting is now.
func setting(key: String) -> Variant:
	if settings.has(key):
		return settings[key]
	for about: Dictionary in info().get("settings", []):
		if about["key"] == key:
			return about["first"]
	return null


## Changes a setting from text. Returns false if that isn't possible.
func set_setting(key: String, text: String) -> bool:
	for about: Dictionary in info().get("settings", []):
		if about["key"] != key:
			continue
		if about.has("choices"):
			if not about["choices"].has(text):
				return false
			settings[key] = text
			return true
		if not text.is_valid_float() or not is_finite(text.to_float()):
			return false
		settings[key] = clampf(text.to_float(), about["lowest"], about["highest"])
		return true
	return false


## The same as to_data, without what friends shouldn't find out.
func to_friends() -> Dictionary:
	var data: Dictionary = to_data()
	hide_secrets(data)
	return data


static func hide_secrets(data: Dictionary) -> void:
	data["kept"].erase("code")


func to_data() -> Dictionary:
	return {
		"settings": settings.duplicate(), "value": value, "kept": kept.duplicate(),
		"item": item, "is_on": is_on, "is_open": is_open, "is_shared": is_shared,
		"store": store.to_data() if store != null else {}, "jobs": jobs.duplicate(true),
		"progress": progress, "speed": speed, "charge": charge, "fuel": fuel, "wound": wound,
		"drops": drops, "power": power, "network": network.duplicate(),
	}


func load_data(data: Dictionary) -> void:
	for key: String in [
		"is_on", "is_open", "is_shared", "progress", "speed", "charge", "fuel", "wound", "drops", "power",
		"network", "value",
	]:
		set(key, data[key])
	settings = data["settings"].duplicate()
	kept = data["kept"].duplicate()
	jobs.assign(data["jobs"])
	if store != null:
		store.load_data(data["store"])
