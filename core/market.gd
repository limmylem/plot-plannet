class_name Market
extends RefCounted
## What traders pay and ask. Selling a lot of one material lowers its price for
## a few days.

const DATA_PATH: String = "res://data/economy.json"

signal changed

## Units sold lately, for each material. It shrinks as prices recover.
var _sold: Dictionary[String, float] = {}
var _minute: float = 0.0
var _day_minutes: float
var _rules: Dictionary


func _init(day_minutes: float) -> void:
	_day_minutes = day_minutes
	_rules = DataFile.load_dict(DATA_PATH)["traders"]


## The share of the normal price traders pay right now, from 0.4 to 1.
func level(id: String) -> float:
	return _level_at(_sold.get(id, 0.0))


## What traders would pay for this many units, in cents. Every hundred units is
## paid at its own price, so selling bit by bit never earns more.
func offer(id: String, count: int) -> int:
	var normal: float = Items.price_of(id)
	var sold: float = _sold.get(id, 0.0)
	var total: float = 0.0
	while count > 0:
		var part: int = mini(count, maxi(1, floori((_step_at(sold) + 1) * 100.0 - sold + 0.001)))
		total += part * normal * _level_at(sold)
		sold += part
		count -= part
	return floori(total + 0.0001)


## What traders ask for this many, in cents. Returns -1 if they don't sell it.
func asking(id: String, count: int) -> int:
	if id in _rules["sells_materials"]:
		return ceili(Items.price_of(id) * float(_rules["sell_markup"]) * count - 0.0001)
	if _rules["sells_items"].has(id):
		return Money.cents(_rules["sells_items"][id]) * count
	return -1


## Everything traders sell.
func goods() -> Array[String]:
	var result: Array[String] = []
	result.assign(_rules["sells_items"].keys() + _rules["sells_materials"])
	return result


func largest_trade() -> int:
	return _rules["largest_trade"]


func add_sale(id: String, count: int) -> void:
	# Past the lowest price, selling more doesn't make the recovery any longer.
	_sold[id] = minf(_sold.get(id, 0.0) + count, _units_for(1.0 - float(_rules["lowest"])))
	changed.emit()


## Lets prices recover up to this minute of the world's time.
func pass_time(minute: float) -> void:
	var days: float = maxf(minute - _minute, 0.0) / _day_minutes
	_minute = minute
	var recovered: float = _units_for(float(_rules["recovery_per_day"]) * days)
	for id: String in _sold.keys():
		_sold[id] -= recovered
		if _sold[id] <= 0.0:
			_sold.erase(id)


func to_data() -> Dictionary:
	return {"sold": _sold.duplicate(), "minute": _minute}


func load_data(data: Dictionary) -> void:
	_sold.assign(data["sold"])
	_minute = data["minute"]
	changed.emit()


func _level_at(sold: float) -> float:
	var drop: float = _step_at(sold) * float(_rules["drop_per_100_units"])
	return maxf(1.0 - drop, _rules["lowest"])


# How many times the price has dropped. The tiny extra makes up for rounding in
# the computer's arithmetic, so 1,200 units never count as 1,199.9999.
func _step_at(sold: float) -> int:
	return floori(sold / 100.0 + 0.00001)


# How many units sold lower the price by this share.
func _units_for(share: float) -> float:
	return share / float(_rules["drop_per_100_units"]) * 100.0
