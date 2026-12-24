class_name ItemDesign
extends RefCounted
## Works out what something from the design bench is and how good it is, from the
## parts it's made of. There is no list of stats: everything follows from the design.

const RULES_PATH: String = "res://data/library.json"
const EMPTY: String = "Build something on the bench first"
const NO_MACHINE: String = "A %s can't be part of an item"
const TOO_LARGE: String = "That's too large: %d m is the most"
const TOO_MANY: String = "That's too many parts: %d is the most for an item"
## What someone sits on is this much below the middle of a normal seat.
const SEAT_ABOVE_M: float = 0.09

static var _rules: Dictionary = {}


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = DataFile.load_dict(RULES_PATH)
	return _rules


## What a part does in an item: "grip", "blade", "hammer", "bit", "motor", "cell",
## "straps", "cushion", or "" for the rest.
static func role_of(part: Dictionary) -> String:
	if not Parts.is_device(part):
		return Parts.shapes()[part["shape"]].get("part", "")
	var info: Dictionary = Device.info_of(part["mat"])
	if info["kind"] == "cell":
		return "cell"
	return "motor" if info.get("joint", "") == "motor" else ""


## Why these parts can't become an item, or "".
static func why_not(parts: Array) -> String:
	if parts.is_empty():
		return EMPTY
	if parts.size() > int(rules()["most_item_parts"]):
		return TOO_MANY % rules()["most_item_parts"]
	for part: Dictionary in parts:
		if Parts.is_device(part) and role_of(part).is_empty():
			return NO_MACHINE % Items.name_of(part["mat"]).to_lower()
	if box_of(parts).get_longest_axis_size() > float(rules()["most_item_m"]):
		return TOO_LARGE % rules()["most_item_m"]
	return ""


static func box_of(parts: Array) -> AABB:
	var box: AABB = Parts.bounds(parts[0])
	for part: Dictionary in parts:
		box = box.merge(Parts.bounds(part))
	return box


## Everything the game needs to know about an item made of these parts. The parts
## stand around their middle.
static func info_of(id: String, name: String, parts: Array) -> Dictionary:
	var by_role: Dictionary[String, Array] = {}
	var mass: float = 0.0
	var durability: float = 0.0
	for part: Dictionary in parts:
		var role: String = role_of(part)
		if not by_role.has(role):
			by_role[role] = []
		by_role[role].append(part)
		mass += _mass_of(part)
		if not Parts.is_device(part):
			durability += (
				float(Items.materials()[part["mat"]]["strength"]) * PartShape.of(part).volume * 1000.0
				* float(rules()["items"]["durability_per_litre"])
			)
	var info: Dictionary = {
		"name": name, "design": id, "parts": parts, "mass": mass, "stack": int(rules()["items"]["stack"]),
		"does": "ornament", "tier": 0, "hold": Transform3D.IDENTITY,
	}
	var has: Callable = func(role: String) -> bool: return by_role.has(role)
	if ["grip", "bit", "motor", "cell"].all(has):
		_make_drill(info, by_role)
	elif has.call("grip") and has.call("blade"):
		_make_weapon(info, by_role["blade"], by_role["grip"][0], "cutter")
	elif has.call("grip") and has.call("hammer"):
		_make_weapon(info, by_role["hammer"], by_role["grip"][0], "hammer")
	elif has.call("straps"):
		_make_bag(info, by_role["straps"][0])
	else:
		_make_furniture(info, by_role.get("cushion", []))
	if info["stack"] == 1 and info["does"] != "bag":
		info["durability"] = maxf(roundf(durability), 1.0)
	return info


## What an unfinished design still needs, or "".
static func hint_for(parts: Array) -> String:
	var roles: Array = parts.map(role_of)
	if "bit" in roles:
		var needs: PackedStringArray = []
		for need: Array in [["grip", "a grip"], ["motor", "a small motor"], ["cell", "an energy cell"]]:
			if need[0] not in roles:
				needs.append(need[1])
		if not needs.is_empty():
			return "A drill also needs %s" % " and ".join(needs)
	elif ("blade" in roles or "hammer" in roles) and "grip" not in roles:
		return "Add a grip to hold it"
	elif "grip" in roles and "blade" not in roles and "hammer" not in roles:
		return "Add a blade edge, a hammer face or a drill bit to the grip"
	return ""


## An item's stats in plain words, one line each.
static func describe(info: Dictionary) -> PackedStringArray:
	var lines: PackedStringArray = []
	match info["does"]:
		"drill":
			lines.append("A power drill: digs %.1f times as fast as a stone pick" % info["speed"])
			lines.append("Digs %s" % ("everything" if info["tier"] >= 2 else (
				"everything but titanium and uranium" if info["tier"] == 1 else "soil, stone, copper, coal and iron"
			)))
			lines.append("Runs for %s on full energy cells" % _time_text(info["joules"] / info["watts"]))
		"cutter":
			lines.append("Something to cut with")
			if info.has("tool"):
				lines.append("Chops trees %.1f times as well as a stone axe" % info["speed"])
			else:
				lines.append("Its edge is too soft to cut anything")
		"hammer":
			lines.append("A hammer, for fights that come later")
		"bag":
			lines.append("A bag to wear: room for %d more units" % info["room"])
		"seat":
			lines.append("Something to sit on. Place it anywhere")
		"ornament":
			lines.append("An ornament. Place it anywhere")
	if info.has("damage"):
		lines.append("Damage %d     A swing takes %.2f s" % [roundi(info["damage"]), info["swing_s"]])
	if info.has("durability"):
		lines.append("Lasts for %d uses" % info["durability"])
	lines.append("Mass %.1f kg" % info["mass"])
	return lines


# Energy used up is watts times the time a scoop takes, which Host counts.
static func _make_drill(info: Dictionary, by_role: Dictionary[String, Array]) -> void:
	var bit: Dictionary = by_role["bit"][0]
	for other: Dictionary in by_role["bit"]:
		if _edge_of(other) > _edge_of(bit):
			bit = other
	var joules: float = 0.0
	for cell: Dictionary in by_role["cell"]:
		joules += float(Device.info_of(cell["mat"])["joules"])
	info.merge({
		"does": "drill", "tool": "drill", "stack": 1, "tier": int(Items.materials()[bit["mat"]]["tier"]),
		"speed": 1.0 + _edge_of(bit) * float(rules()["items"]["drill_speed_per_edge"]),
		"joules": joules, "watts": float(rules()["items"]["motor_watts"]) * by_role["motor"].size(),
	}, true)
	# Held by the grip, with the bit pointing ahead.
	var grip: Vector3 = by_role["grip"][0]["pos"]
	var ahead: Vector3 = (Basis(bit["rot"]) * Vector3.UP).normalized()
	var up: Vector3 = (Vector3(bit["pos"]) - grip).slide(ahead)
	if up.length() < 0.01:
		up = ahead.cross(Vector3.RIGHT if absf(ahead.x) < 0.9 else Vector3.UP)
	info["hold"] = _held(grip, Basis(ahead.cross(up.normalized()), up.normalized(), -ahead))


static func _make_weapon(info: Dictionary, edges: Array, grip: Dictionary, does: String) -> void:
	var numbers: Dictionary = rules()["items"]
	var best: Dictionary = edges[0]
	var damage: float = -1.0
	for edge: Dictionary in edges:
		var length: float = Vector3(edge["size"])[Vector3(edge["size"]).max_axis_index()]
		var hurts: float = _edge_of(edge) * (
			float(numbers["edge_base"]) + minf(length, float(numbers["edge_most_m"]))
		)
		if hurts > damage:
			damage = hurts
			best = edge
	info.merge({
		"does": does, "stack": 1, "damage": damage, "tier": int(Items.materials()[best["mat"]]["tier"]),
		"swing_s": float(numbers["swing_base_s"]) + float(info["mass"]) * float(numbers["swing_per_kg"]),
	}, true)
	if does == "cutter" and _edge_of(best) > 0.0:
		info["tool"] = "axe"
		info["speed"] = _edge_of(best) / float(numbers["chop_edge"])
	# Upright in the hand, with the edge or the face ahead.
	var up: Vector3 = (Basis(grip["rot"]) * Vector3.UP).normalized()
	if up.dot(Vector3(best["pos"]) - Vector3(grip["pos"])) < 0.0:
		up = -up
	var turned: Basis = Basis(best["rot"])
	var ahead: Vector3 = (turned.x if does == "cutter" else turned.z).slide(up)
	if ahead.length() < 0.01:
		ahead = up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.BACK)
	ahead = ahead.normalized()
	info["hold"] = _held(grip["pos"], Basis(ahead.cross(up), up, -ahead))


static func _make_bag(info: Dictionary, straps: Dictionary) -> void:
	var numbers: Dictionary = rules()["items"]
	var size: Vector3 = box_of(info["parts"]).size
	var litres: float = size.x * size.y * size.z * 1000.0
	info.merge({
		"does": "bag", "stack": 1,
		"room": mini(roundi(litres * float(numbers["room_per_litre"])), int(numbers["most_room"])),
	}, true)
	# The straps go on the side of the person.
	var ahead: Vector3 = Vector3(straps["pos"]) * Vector3(1, 0, 1)
	if ahead.length() < 0.01:
		ahead = Vector3.FORWARD
	ahead = ahead.normalized()
	var turn: Basis = Basis(ahead.cross(Vector3.UP), Vector3.UP, -ahead).inverse()
	var near: float = INF
	for part: Dictionary in info["parts"]:
		if role_of(part) != "straps":
			near = minf(near, (Transform3D(turn, Vector3.ZERO) * Parts.bounds(part)).position.z)
	info["hold"] = Transform3D(turn, Vector3(0.0, 0.0, -near if near < INF else 0.0))


static func _make_furniture(info: Dictionary, cushions: Array) -> void:
	var size: Vector3 = box_of(info["parts"]).size
	var device: Dictionary = {
		"kind": "ornament", "size": [size.x, size.y, size.z], "mass": info["mass"], "smallest": 1.0,
		"largest": 1.0,
	}
	if not cushions.is_empty():
		info["does"] = "seat"
		device["kind"] = "seat"
		device["gives"] = "forward and back"
		device["seat_at"] = _seat_on(cushions[0], info["parts"])
	info["device"] = device


# Where a person sits on a cushion, as if it were a normal seat. They face away
# from whatever stands up behind them.
static func _seat_on(cushion: Dictionary, parts: Array) -> Transform3D:
	var box: AABB = Parts.bounds(cushion)
	var top: Vector3 = box.get_center() + Vector3.UP * box.size.y * 0.5
	var back: Vector3 = Vector3.ZERO
	for part: Dictionary in parts:
		if Parts.bounds(part).end.y > top.y + 0.15:
			back += ((Vector3(part["pos"]) - top) * Vector3(1, 0, 1)) * _mass_of(part)
	var ahead: Vector3 = Vector3.FORWARD
	if back.length() > 0.001:
		ahead = -back.normalized()
		# Straight along one side, because no chair is built perfectly even.
		var axis: int = ahead.abs().max_axis_index()
		var way: float = signf(ahead[axis])
		ahead = Vector3.ZERO
		ahead[axis] = way
	return Transform3D(
		Basis(ahead.cross(Vector3.UP), Vector3.UP, -ahead), top + Vector3.UP * SEAT_ABOVE_M
	)


# Turns this way into straight up and ahead, around the hand.
static func _held(grip: Vector3, turned: Basis) -> Transform3D:
	var back: Basis = turned.orthonormalized().inverse()
	return Transform3D(back, back * -grip)


static func _edge_of(part: Dictionary) -> float:
	return Items.materials()[part["mat"]]["edge"]


# A machine that's made smaller for an item is lighter too.
static func _mass_of(part: Dictionary) -> float:
	if not Parts.is_device(part):
		return Parts.mass_of(part)
	var usual: Vector3 = DataFile.to_vector3(Device.info_of(part["mat"])["size"])
	var size: Vector3 = part["size"]
	return Parts.mass_of(part) * size.x * size.y * size.z / (usual.x * usual.y * usual.z)


static func _time_text(seconds: float) -> String:
	return "%d s" % roundi(seconds) if seconds < 120.0 else "%d min" % roundi(seconds / 60.0)
