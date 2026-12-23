class_name Money
extends RefCounted
## Money is always a whole number of cents, so nothing is ever lost or made by
## rounding. Data files give prices in dollars.


static func cents(dollars: float) -> int:
	return roundi(dollars * 100.0)


## Like "$1,000" or "$12.50".
static func text(amount: int) -> String:
	var whole: String = str(absi(amount) / 100)
	for i: int in range(whole.length() - 3, 0, -3):
		whole = whole.insert(i, ",")
	var part: int = absi(amount) % 100
	return "%s$%s%s" % ["-" if amount < 0 else "", whole, ".%02d" % part if part > 0 else ""]


## Reads what someone typed, like "1,250" or "$12.50". Returns -1 if it isn't an
## amount of money.
static func parse(typed: String) -> int:
	var clean: String = typed.strip_edges().trim_prefix("$").replace(",", "")
	if not clean.is_valid_float() or clean.length() > 12 or clean.to_float() < 0.0:
		return -1
	return cents(clean.to_float())
