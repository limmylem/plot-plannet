class_name Inventory
extends RefCounted
## What one player carries: materials counted in units, and items in slots.
## Every change either happens completely or not at all.

signal changed

var max_units: int
## Material id to number of units.
var materials: Dictionary[String, int] = {}
## Each slot is empty ({}) or {"id": String, "count": int}. Something that has been
## used can also have "used" (joules out of its energy cells) and "wear" (uses).
var slots: Array[Dictionary] = []


func _init(units: int, slot_count: int) -> void:
	max_units = units
	for i: int in slot_count:
		slots.append({})


func units_used() -> int:
	var total: int = 0
	for count: int in materials.values():
		total += count
	return total


## The same things in a bag of the same size, to try something out.
func copy() -> Inventory:
	var twin: Inventory = Inventory.new(max_units, slots.size())
	twin.load_data(to_data())
	return twin


func empty() -> void:
	materials.clear()
	for i: int in slots.size():
		slots[i] = {}
	changed.emit()


func is_empty() -> bool:
	return materials.is_empty() and slots.all(func(slot: Dictionary) -> bool: return slot.is_empty())


func count_of(id: String) -> int:
	if Items.is_material(id):
		return materials.get(id, 0)
	var total: int = 0
	for slot: Dictionary in slots:
		if slot.get("id", "") == id:
			total += slot["count"]
	return total


## How many more of this would fit.
func room_for(id: String) -> int:
	if Items.is_material(id):
		return max_units - units_used()
	var stack: int = Items.stack_size(id)
	var room: int = 0
	for slot: Dictionary in slots:
		if slot.is_empty():
			room += stack
		elif slot["id"] == id:
			room += stack - int(slot["count"])
	return room


## What sets the thing apart that "remove" would take next: how worn it is and
## how much energy it used. {} if it's like new.
func state_of(id: String) -> Dictionary:
	for i: int in range(slots.size() - 1, -1, -1):
		if slots[i].get("id", "") == id:
			return state_in(slots[i])
	return {}


static func state_in(slot: Dictionary) -> Dictionary:
	var state: Dictionary = slot.duplicate()
	state.erase("id")
	state.erase("count")
	return state


## Adds everything, or nothing if it doesn't all fit. Something used, with a state,
## goes in a slot of its own.
func add(id: String, count: int, state: Dictionary = {}) -> bool:
	if not Items.exists(id) or count <= 0 or room_for(id) < count:
		return false
	if not state.is_empty() and count == 1 and not Items.is_material(id):
		for i: int in slots.size():
			if slots[i].is_empty():
				slots[i] = {"id": id, "count": 1}.merged(state)
				changed.emit()
				return true
	if Items.is_material(id):
		materials[id] = materials.get(id, 0) + count
	else:
		_add_to_slots(id, count)
	changed.emit()
	return true


## Removes everything, or nothing if there isn't enough.
func remove(id: String, count: int) -> bool:
	if count <= 0 or count_of(id) < count:
		return false
	if Items.is_material(id):
		materials[id] -= count
		if materials[id] == 0:
			materials.erase(id)
	else:
		for i: int in range(slots.size() - 1, -1, -1):
			if slots[i].get("id", "") == id and count > 0:
				var taken: int = mini(count, slots[i]["count"])
				slots[i]["count"] -= taken
				count -= taken
				if slots[i]["count"] == 0:
					slots[i] = {}
	changed.emit()
	return true


## Empties one slot and returns what was in it.
func take_slot(index: int) -> Dictionary:
	if index < 0 or index >= slots.size():
		return {}
	var taken: Dictionary = slots[index]
	slots[index] = {}
	changed.emit()
	return taken


## Uses up some of what's in a slot: "used" energy or "wear".
func use_up(index: int, what: String, amount: float) -> void:
	var slot: Dictionary = slots[index].duplicate()
	slot[what] = maxf(float(slot.get(what, 0.0)) + amount, 0.0)
	if slot[what] <= 0.0:
		slot.erase(what)
	slots[index] = slot
	changed.emit()


func swap_slots(a: int, b: int) -> bool:
	if mini(a, b) < 0 or maxi(a, b) >= slots.size():
		return false
	var held: Dictionary = slots[a]
	slots[a] = slots[b]
	slots[b] = held
	changed.emit()
	return true


func can_afford(needs: Dictionary) -> bool:
	for id: String in needs:
		if count_of(id) < int(needs[id]):
			return false
	return true


## Makes many changes at once, or none of them. Numbers below zero are taken out,
## which happens first.
func change(changes: Dictionary[String, int]) -> bool:
	var before: Dictionary = to_data()
	set_block_signals(true)
	var worked: bool = true
	for wants_out: bool in [true, false]:
		for id: String in changes:
			if changes[id] < 0 and wants_out:
				worked = worked and remove(id, -changes[id])
			elif changes[id] > 0 and not wants_out:
				worked = worked and add(id, changes[id])
	if not worked:
		load_data(before)
	set_block_signals(false)
	if worked:
		changed.emit()
	return worked


## Swaps the ingredients for the result, or changes nothing.
func craft(recipe: Dictionary) -> bool:
	var needs: Dictionary = recipe["needs"]
	if not can_afford(needs):
		return false
	var before: Dictionary = to_data()
	for id: String in needs:
		remove(id, needs[id])
	if add(recipe["id"], recipe["makes"]):
		return true
	load_data(before)
	return false


func to_data() -> Dictionary:
	return {"materials": materials.duplicate(), "slots": slots.duplicate(true)}


func load_data(data: Dictionary) -> void:
	materials.clear()
	for id: String in data["materials"]:
		materials[id] = data["materials"][id]
	for i: int in slots.size():
		slots[i] = data["slots"][i].duplicate() if i < data["slots"].size() else {}
	changed.emit()


func _add_to_slots(id: String, count: int) -> void:
	var stack: int = Items.stack_size(id)
	# Fill stacks that have been started before using empty slots.
	for wants_empty: bool in [false, true]:
		for i: int in slots.size():
			if count == 0:
				return
			if slots[i].is_empty() != wants_empty or slots[i].get("id", id) != id:
				continue
			var have: int = slots[i].get("count", 0)
			var added: int = mini(count, stack - have)
			if added > 0:
				slots[i] = {"id": id, "count": have + added}
				count -= added
