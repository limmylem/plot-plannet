class_name PlayerState
extends RefCounted
## Everything the host remembers about one player.

var name: String = ""
var inventory: Inventory
## In cents.
var money: int = 0
var has_used_free_plot: bool = false
var position: Vector3
var yaw: float = 0.0
var pitch: float = 0.0
var selected_slot: int = 0
## False for a brand new player, who still has to be put at the start.
var has_position: bool = false
## Parts of a unit left over from digging, for each material.
var leftovers: Dictionary[String, float] = {}
## The bag on their back, like a slot in the inventory. {} for none.
var worn: Dictionary = {}

var _own_units: int


func _init(settings: Dictionary) -> void:
	inventory = Inventory.new(settings["backpack_units"], settings["backpack_slots"])
	_own_units = settings["backpack_units"]
	money = Money.cents(DataFile.load_dict(Market.DATA_PATH)["start_money"])


## The id of the item in hand, or "" for bare hands.
func held_item() -> String:
	return inventory.slots[selected_slot].get("id", "")


## What's in hand, with how worn it is.
func held_slot() -> Dictionary:
	return inventory.slots[selected_slot]


## Units that fit when this is on their back.
func units_with(bag: Dictionary) -> int:
	return _own_units + (0 if bag.is_empty() else Items.room_of(bag["id"]))


func put_on(bag: Dictionary) -> void:
	worn = bag
	inventory.max_units = units_with(bag)
	inventory.changed.emit()


## Pays money in, or takes it out if the amount is below zero. Does nothing and
## returns false if there isn't enough.
func change_money(amount: int) -> bool:
	if money + amount < 0:
		return false
	money += amount
	inventory.changed.emit()
	return true


func to_data() -> Dictionary:
	return {
		"name": name,
		"inventory": inventory.to_data(),
		"has_used_free_plot": has_used_free_plot,
		"position": position,
		"yaw": yaw,
		"pitch": pitch,
		"selected_slot": selected_slot,
		"has_position": has_position,
		"leftovers": leftovers.duplicate(),
		"worn": worn.duplicate(),
	}


func load_data(data: Dictionary) -> void:
	name = data["name"]
	inventory.load_data(data["inventory"])
	has_used_free_plot = data["has_used_free_plot"]
	position = data["position"]
	yaw = data["yaw"]
	pitch = data["pitch"]
	selected_slot = data["selected_slot"]
	has_position = data["has_position"]
	leftovers.assign(data["leftovers"])
	put_on(data["worn"].duplicate())
