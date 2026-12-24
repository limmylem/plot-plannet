class_name PrintFile
extends RefCounted
## Blueprints as .plotbp files, to send to a friend. A file can come from anywhere,
## so nothing in it is believed: its size, every number and every id are checked,
## and costs and holes are worked out again.

const FORMAT: int = 1
const ENDING: String = "plotbp"
const NOT_ONE: String = "That isn't a blueprint file"
const TOO_LARGE: String = "That file is too large for a blueprint"
const TOO_NEW: String = "That blueprint is from a newer version of the game"
const TOO_MANY: String = "That blueprint has too many parts: %d is the most"
const BAD_PART: String = "Part %d of that blueprint isn't possible, so it can't be used"
const BAD_WIRE: String = "A wire in that blueprint isn't possible, so it can't be used"


## A whole blueprint as text, with the pictures and designed items in it.
static func write(blueprint: Dictionary, designs: Dictionary[String, Dictionary]) -> PackedByteArray:
	var file: Dictionary = _to_json(blueprint)
	file["format"] = FORMAT
	var items: Array = []
	var pictures: Dictionary = {}
	_note_pictures(blueprint["parts"], pictures)
	for part: Dictionary in blueprint["parts"]:
		if Items.is_design(part["mat"]) and items.all(
			func(item: Dictionary) -> bool: return item["id"] != part["mat"]
		):
			var item: Dictionary = _to_json(designs[part["mat"]])
			item["id"] = part["mat"]
			items.append(item)
			_note_pictures(designs[part["mat"]]["parts"], pictures)
	if not items.is_empty():
		file["items"] = items
	if not pictures.is_empty():
		file["pictures"] = pictures
	return JSON.stringify(file, " ", false, true).to_utf8_buffer()


## Reads a file: {"print", "items", "pictures"}, or {"problem"} in plain words.
static func read(bytes: PackedByteArray, scene: Node) -> Dictionary:
	var rules: Dictionary = ItemDesign.rules()
	if bytes.size() > int(rules["most_bytes"]):
		return {"problem": TOO_LARGE}
	# Looked at first, because damaged bytes that aren't text would print errors.
	if bytes.is_empty() or bytes.has(0) or not _is_text(bytes):
		return {"problem": NOT_ONE}
	var json: JSON = JSON.new()
	if json.parse(bytes.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {"problem": NOT_ONE}
	var file: Dictionary = json.data
	var format: Variant = file.get("format")
	if not format is float or not file.get("parts") is Array:
		return {"problem": NOT_ONE}
	if format != FORMAT:
		return {"problem": TOO_NEW if format > FORMAT else NOT_ONE}

	# Pictures and items get ids from what's in them, so the names in the file only
	# say which is which.
	var names: Dictionary[String, String] = {}
	var pictures: Array[PackedByteArray] = []
	var listed: Variant = file.get("pictures", {})
	if not listed is Dictionary or listed.size() > int(rules["most_parts"]):
		return {"problem": NOT_ONE}
	for name: String in listed:
		var picture: PackedByteArray = _from_base64(listed[name])
		var id: String = Pictures.add(picture)
		if id.is_empty():
			return {"problem": "A picture in that blueprint is damaged"}
		names[name] = id
		pictures.append(picture)
	var items: Array[Dictionary] = []
	var designs: Variant = file.get("items", [])
	if not designs is Array or designs.size() > 100:
		return {"problem": NOT_ONE}
	for raw: Variant in designs:
		if not raw is Dictionary or not raw.get("id") is String or raw.get("kind") != Library.ITEM:
			return {"problem": NOT_ONE}
		var item: Dictionary = _from_json(raw, names, scene)
		if item.has("problem"):
			return item
		names[raw["id"]] = item["id"]
		items.append(item)
	var blueprint: Dictionary = _from_json(file, names, scene)
	if blueprint.has("problem"):
		return blueprint
	return {"print": blueprint, "items": items, "pictures": pictures}


static func _to_json(blueprint: Dictionary) -> Dictionary:
	var parts: Array = []
	var joints: Array = []
	for i: int in blueprint["parts"].size():
		var part: Dictionary = blueprint["parts"][i]
		var line: Dictionary = {"id": i + 1}
		if Parts.is_device(part):
			line["part"] = part["mat"]
		else:
			line.merge({
				"shape": part["shape"], "mat": part["mat"], "color": "#%06X" % part["color"],
				"finish": part["finish"],
			})
		line.merge(_place_to_json(part))
		if part.has("points"):
			line["points"] = _points_to_json(part["points"])
		if part.has("cuts"):
			line["cuts"] = part["cuts"].map(func(cut: Dictionary) -> Dictionary:
				var hole: Dictionary = {"shape": cut["shape"]}
				hole.merge(_place_to_json(cut))
				if cut.has("points"):
					hole["points"] = _points_to_json(cut["points"])
				return hole)
		if part.has("paints"):
			line["paints"] = part["paints"].map(func(paint: Dictionary) -> Dictionary:
				return {
					"face": _numbers(paint["face"]), "up": _numbers(paint["up"]), "depth": paint["depth"],
					"pic": paint["pic"],
				})
		if blueprint["settings"].has(i):
			line["settings"] = blueprint["settings"][i]
		if part.has("on"):
			joints.append({"type": "on", "a": i + 1, "b": -int(part["on"])})
		parts.append(line)
	return {
		"kind": blueprint["kind"], "name": blueprint["name"], "about": blueprint["about"],
		"author": blueprint["author_name"], "locked": blueprint["locked"], "parts": parts, "joints": joints,
		"wires": blueprint["wires"].map(func(wire: Array) -> Dictionary:
			return {"a": wire[0] + 1, "b": wire[1] + 1, "port": wire[2]}),
		"scripts": [],
	}


static func _from_json(file: Dictionary, names: Dictionary[String, String], scene: Node) -> Dictionary:
	var rules: Dictionary = ItemDesign.rules()
	var kind: Variant = file.get("kind", Library.BUILD)
	var listed: Variant = file.get("parts")
	if not kind in [Library.BUILD, Library.ITEM] or not listed is Array or listed.is_empty():
		return {"problem": NOT_ONE}
	var most: int = rules["most_parts" if kind == Library.BUILD else "most_item_parts"]
	if listed.size() > most:
		return {"problem": TOO_MANY % most}
	var blueprint: Dictionary = {
		"kind": kind, "name": _text(file.get("name"), rules["name_length"]),
		"about": _text(file.get("about"), rules["about_length"]), "author": "",
		"author_name": _text(file.get("author"), rules["name_length"]),
		"locked": file.get("locked") == true, "parts": [], "wires": [], "settings": {},
	}
	if blueprint["name"].is_empty():
		blueprint["name"] = "Unnamed"
	# The numbers that parts go by in the file, to their place in the list.
	var places: Dictionary[int, int] = {}
	var cuts: int = 0
	for i: int in listed.size():
		var raw: Dictionary = _raw_part(listed[i], names)
		cuts += raw.get("cuts", []).size()
		if raw.is_empty() or cuts > int(rules["most_cuts"]):
			return {"problem": BAD_PART % (i + 1)}
		var part: Dictionary = Parts.clean(raw, scene)
		if part.is_empty() or Vector3(part["pos"]).length() > 200.0:
			return {"problem": BAD_PART % (i + 1)}
		if places.has(_whole(listed[i].get("id", i + 1))):
			return {"problem": BAD_PART % (i + 1)}
		places[_whole(listed[i].get("id", i + 1))] = i
		blueprint["parts"].append(part)
		var settings: Variant = listed[i].get("settings", {})
		if not settings is Dictionary:
			return {"problem": BAD_PART % (i + 1)}
		if not settings.is_empty():
			if not Parts.is_device(part):
				return {"problem": BAD_PART % (i + 1)}
			var device: Device = Device.new(0, part["mat"])
			for key: String in settings:
				if not device.set_setting(key, str(settings[key])):
					return {"problem": BAD_PART % (i + 1)}
			blueprint["settings"][i] = device.settings
	var problem: String = _read_links(file, blueprint, places)
	if problem.is_empty() and kind == Library.ITEM:
		problem = ItemDesign.why_not(blueprint["parts"])
	if not problem.is_empty():
		return {"problem": problem}
	var middle: Vector3 = ItemDesign.box_of(blueprint["parts"]).get_center()
	if middle.length() > 0.0001:
		for part: Dictionary in blueprint["parts"]:
			part["pos"] -= middle
	blueprint = Library.seal(blueprint)
	if kind == Library.ITEM:
		Items.add_design(
			blueprint["id"], ItemDesign.info_of(blueprint["id"], blueprint["name"], blueprint["parts"])
		)
	return blueprint


# What's on which joint, and the wires.
static func _read_links(file: Dictionary, blueprint: Dictionary, places: Dictionary[int, int]) -> String:
	var parts: Array = blueprint["parts"]
	var joints: Variant = file.get("joints", [])
	var wires: Variant = file.get("wires", [])
	if not joints is Array or not wires is Array or wires.size() > parts.size() * 8:
		return NOT_ONE
	for joint: Variant in joints:
		if not joint is Dictionary:
			return NOT_ONE
		# What touches is welded anyway, so only the moving sides matter.
		if not joint.get("type") is String or joint["type"] != "on":
			continue
		var a: int = _whole(joint.get("a"))
		var b: int = _whole(joint.get("b"))
		if not places.has(a) or not places.has(b) or a == b or not Parts.is_joint(parts[places[b]]):
			return NOT_ONE
		parts[places[a]]["on"] = -places[b] - 1
	for part: Dictionary in parts:
		# A joint on a joint is fine, but not in a ring.
		var steps: int = 0
		var on: int = part.get("on", 0)
		while on != 0:
			steps += 1
			if steps > int(Parts.moving()["most_deep"]):
				return NOT_ONE
			on = parts[-on - 1].get("on", 0)
	var seen: Dictionary[Array, bool] = {}
	var counts: Dictionary[Array, int] = {}
	for wire: Variant in wires:
		if not wire is Dictionary or not wire.get("port") is String:
			return BAD_WIRE
		var a: int = places.get(_whole(wire.get("a")), -1)
		var b: int = places.get(_whole(wire.get("b")), -1)
		var port: String = wire["port"]
		if a < 0 or b < 0 or a == b or not Parts.is_device(parts[a]) or not Parts.is_device(parts[b]):
			return BAD_WIRE
		var from: Device = Device.new(0, parts[a]["mat"])
		var to: Device = Device.new(0, parts[b]["mat"])
		if port.is_empty() and not (from.has_plug() and to.has_plug()):
			return BAD_WIRE
		if not port.is_empty() and not (from.has_output() and to.inputs().has(port)):
			return BAD_WIRE
		if Vector3(parts[a]["pos"]).distance_to(parts[b]["pos"]) > float(Device.rules()["longest_cable_m"]):
			return BAD_WIRE
		# One cable between two machines, and one wire into each input.
		var key: Array = [mini(a, b), maxi(a, b)] if port.is_empty() else [b, port]
		if seen.has(key):
			return BAD_WIRE
		seen[key] = true
		for end: int in [a, b]:
			var plug: Array = [end, port.is_empty()]
			counts[plug] = counts.get(plug, 0) + 1
			if counts[plug] > int(Device.rules()["cables_per_machine" if port.is_empty() else "wires_per_machine"]):
				return BAD_WIRE
		blueprint["wires"].append([a, b, port])
	return ""


# A part from the file as a request that a player could make. {} if it's nonsense.
static func _raw_part(line: Variant, names: Dictionary[String, String]) -> Dictionary:
	if not line is Dictionary:
		return {}
	var raw: Dictionary = _raw_place(line)
	if raw.is_empty():
		return {}
	if line.has("part"):
		if not line["part"] is String:
			return {}
		var item: String = names.get(line["part"], line["part"])
		if not Device.is_device(item) or (Items.is_design(item) and not names.has(line["part"])):
			return {}
		raw.merge({"shape": Parts.DEVICE, "mat": item, "color": 0xFFFFFF, "finish": "matte"}, true)
		return raw
	var color: Variant = line.get("color")
	if not color is String or not color.is_valid_html_color():
		return {}
	raw.merge({"mat": line.get("mat"), "finish": line.get("finish"), "color": Color.html(color).to_rgba32() >> 8})
	if line.has("cuts"):
		if not line["cuts"] is Array or line["cuts"].size() > int(Parts.rules()["most_cuts"]):
			return {}
		var cuts: Array = []
		for cut: Variant in line["cuts"]:
			if not cut is Dictionary or _raw_place(cut).is_empty():
				return {}
			cuts.append(_raw_place(cut))
		raw["cuts"] = cuts
	if line.has("paints"):
		if not line["paints"] is Array:
			return {}
		var paints: Array = []
		for paint: Variant in line["paints"]:
			if not paint is Dictionary or not paint.get("pic") is String or not paint.get("depth") is float:
				return {}
			var face: Variant = _vector(paint.get("face"))
			var up: Variant = _vector(paint.get("up"))
			if face == null or up == null or not names.has(paint["pic"]):
				return {}
			paints.append({"face": face, "up": up, "depth": paint["depth"], "pic": names[paint["pic"]]})
		raw["paints"] = paints
	return raw


static func _raw_place(line: Dictionary) -> Dictionary:
	var size: Variant = _vector(line.get("size"))
	var pos: Variant = _vector(line.get("pos"))
	var turns: Variant = _vector(line.get("rot"))
	if size == null and line.get("part") is String and Device.is_device(line["part"]):
		size = DataFile.to_vector3(Device.info_of(line["part"])["size"])
	if size == null or pos == null or turns == null:
		return {}
	var angles: Vector3 = Vector3(deg_to_rad(turns.x), deg_to_rad(turns.y), deg_to_rad(turns.z))
	var raw: Dictionary = {
		"shape": line.get("shape"), "size": size, "pos": pos,
		"rot": Basis.from_euler(angles).get_rotation_quaternion(),
	}
	if line.has("points"):
		if not line["points"] is Array or line["points"].size() > int(Parts.rules()["most_points"]):
			return {}
		var points: PackedVector2Array = []
		for point: Variant in line["points"]:
			if not point is Array or point.size() != 2 or not point[0] is float or not point[1] is float:
				return {}
			points.append(Vector2(point[0], point[1]))
		raw["points"] = points
	return raw


static func _place_to_json(part: Dictionary) -> Dictionary:
	var turns: Vector3 = Basis(part["rot"]).get_euler()
	return {
		"size": _numbers(part["size"]), "pos": _numbers(part["pos"]),
		"rot": _numbers(Vector3(rad_to_deg(turns.x), rad_to_deg(turns.y), rad_to_deg(turns.z))),
	}


# Rounded to a hundredth of a millimetre, so that the file is easy to read.
static func _numbers(value: Vector3) -> Array:
	return [snappedf(value.x, 0.00001), snappedf(value.y, 0.00001), snappedf(value.z, 0.00001)]


static func _points_to_json(points: PackedVector2Array) -> Array:
	return Array(points).map(func(at: Vector2) -> Array: return [at.x, at.y])


# Three sensible numbers, or null.
static func _vector(value: Variant) -> Variant:
	if not value is Array or value.size() != 3:
		return null
	for number: Variant in value:
		if not number is float or not is_finite(number) or absf(number) > 100000.0:
			return null
	return Vector3(value[0], value[1], value[2])


static func _whole(value: Variant) -> int:
	return int(value) if value is float and is_finite(value) and absf(value) < 1000000.0 else -1


static func _text(value: Variant, length: int) -> String:
	return Profile.clean_text(value, length) if value is String else ""


static func _from_base64(value: Variant) -> PackedByteArray:
	if not value is String or value.length() > Pictures.MOST_PACKED * 2:
		return PackedByteArray()
	var allowed: RegEx = RegEx.create_from_string("^[A-Za-z0-9+/]*={0,2}$")
	if value.length() % 4 != 0 or allowed.search(value) == null:
		return PackedByteArray()
	return Marshalls.base64_to_raw(value)


# True if these bytes are proper UTF-8.
static func _is_text(bytes: PackedByteArray) -> bool:
	var i: int = 0
	while i < bytes.size():
		var first: int = bytes[i]
		var more: int = 0
		if first >= 0xF0 and first < 0xF5:
			more = 3
		elif first >= 0xE0 and first < 0xF0:
			more = 2
		elif first >= 0xC2 and first < 0xE0:
			more = 1
		elif first >= 0x80:
			return false
		for k: int in range(1, more + 1):
			if i + k >= bytes.size() or bytes[i + k] < 0x80 or bytes[i + k] > 0xBF:
				return false
		i += more + 1
	return true


static func _note_pictures(parts: Array, found: Dictionary) -> void:
	for part: Dictionary in parts:
		for paint: Dictionary in part.get("paints", []):
			found[paint["pic"]] = Marshalls.raw_to_base64(Pictures.packed(paint["pic"]))
