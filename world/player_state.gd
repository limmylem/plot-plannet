class_name PlayerState
extends RefCounted
## Everything the host remembers about one player.

var name: String = ""
var inventory: Inventory
var position: Vector3
var yaw: float = 0.0
var pitch: float = 0.0
var selected_slot: int = 0
## False for a brand new player, who still has to be put at the start.
var has_position: bool = false
## Parts of a unit left over from digging, for each material.
var leftovers: Dictionary[String, float] = {}


func _init(settings: Dictionary) -> void:
	inventory = Inventory.new(settings["backpack_units"], settings["backpack_slots"])


## The id of the item in hand, or "" for bare hands.
func held_item() -> String:
	return inventory.slots[selected_slot].get("id", "")


func to_data() -> Dictionary:
	return {
		"name": name,
		"inventory": inventory.to_data(),
		"position": position,
		"yaw": yaw,
		"pitch": pitch,
		"selected_slot": selected_slot,
		"has_position": has_position,
		"leftovers": leftovers.duplicate(),
	}


func load_data(data: Dictionary) -> void:
	name = data["name"]
	inventory.load_data(data["inventory"])
	position = data["position"]
	yaw = data["yaw"]
	pitch = data["pitch"]
	selected_slot = data["selected_slot"]
	has_position = data["has_position"]
	leftovers.assign(data["leftovers"])
