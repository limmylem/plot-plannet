extends GutTest
## Blueprint files: the same after writing and reading, and nothing broken gets in.


var _designs: Dictionary[String, Dictionary] = {}


func _build() -> Dictionary:
	var chair: Dictionary = ExampleItems.print_of("chair")
	Items.add_design(chair["id"], ItemDesign.info_of(chair["id"], "Chair", chair["parts"]))
	_designs[chair["id"]] = chair
	var parts: Array[Dictionary] = ExampleBuilds.parts_of("secret_door")
	var at: Dictionary = ExampleItems._device(chair["id"], 1.0, Vector3(0, 1, 1.4), Vector3.UP)
	parts.append(at)
	parts[4]["rot"] = Quaternion(Vector3(1, 2, 3).normalized(), 0.7)
	parts[5]["cuts"] = [{
		"shape": "block", "size": Vector3(0.5, 0.5, 1), "pos": Vector3(0.2, 0, 0), "rot": Quaternion.IDENTITY,
	}]
	var pixels: PackedByteArray = []
	pixels.resize(Pictures.PIXELS)
	Pictures.draw_dot(pixels, Vector2i(100, 90), 40, 23)
	parts[6]["paints"] = [{
		"face": Vector3.BACK, "up": Vector3.UP, "depth": 0.1, "pic": Pictures.add(Pictures.pack(pixels)),
	}]
	var clean: Array = []
	for part: Dictionary in parts:
		var done: Dictionary = Parts.clean(part, self)
		assert_false(done.is_empty())
		if part.has("on"):
			done["on"] = part["on"]
		clean.append(done)
	var middle: Vector3 = ItemDesign.box_of(clean).get_center()
	for part: Dictionary in clean:
		part["pos"] -= middle
	return Library.seal({
		"kind": Library.BUILD, "name": "Secret \"door\"", "about": "Näh", "author": "p_ana",
		"author_name": "Ana", "locked": true, "parts": clean, "wires": ExampleBuilds.wires_of("secret_door"),
		"settings": {10: {"seconds": 8.0}},
	})


func _file() -> Dictionary:
	return JSON.parse_string(PrintFile.write(_build(), _designs).get_string_from_utf8())


func _read(file: Variant) -> Dictionary:
	return PrintFile.read(JSON.stringify(file).to_utf8_buffer(), self)


func test_writing_and_reading_gives_the_same() -> void:
	var first: Dictionary = _build()
	var read: Dictionary = PrintFile.read(PrintFile.write(first, _designs), self)
	assert_false(read.has("problem"), read.get("problem", ""))
	if read.has("problem"):
		return
	var second: Dictionary = read["print"]
	assert_eq(second["name"], first["name"])
	assert_eq(second["about"], first["about"])
	assert_eq(second["author_name"], "Ana")
	assert_eq(second["author"], "", "nobody can claim to be someone else")
	assert_true(second["locked"])
	assert_eq(second["parts"].size(), first["parts"].size())
	for i: int in first["parts"].size():
		var a: Dictionary = first["parts"][i]
		var b: Dictionary = second["parts"][i]
		for key: String in ["shape", "mat", "color", "finish", "cost"]:
			if key != "mat" or not Items.is_design(a["mat"]):
				assert_eq(b[key], a[key], "%s of %d" % [key, i])
		assert_eq(b.get("on", 0), a.get("on", 0))
		assert_eq(b.has("cuts"), a.has("cuts"))
		assert_almost_eq(Vector3(b["pos"]), Vector3(a["pos"]), Vector3.ONE * 0.0002)
		assert_almost_eq(Vector3(b["size"]), Vector3(a["size"]), Vector3.ONE * 0.0002)
		assert_lt(Quaternion(a["rot"]).angle_to(b["rot"]), 0.002)
	assert_eq(second["parts"][6]["paints"][0]["pic"], first["parts"][6]["paints"][0]["pic"])
	assert_eq(second["wires"], first["wires"])
	assert_eq(second["settings"][10]["seconds"], 8.0)
	assert_eq(read["items"].size(), 1)
	assert_eq(second["parts"][12]["mat"], read["items"][0]["id"])
	assert_eq(Items.name_of(second["parts"][12]["mat"]), "Chair")
	assert_eq(Library.needs_of(second)["stone"], Library.needs_of(first)["stone"])


func test_the_example_from_the_plan_can_be_read() -> void:
	var file: Dictionary = {
		"format": 1, "name": "Corner Shop", "author": "ana",
		"parts": [
			{"id": 1, "shape": "block", "mat": "wood", "size": [4, 0.2, 4], "pos": [0, 0, 0], "rot": [0, 0, 0],
			"color": "#F2C94C", "finish": "matte"},
			{"id": 2, "part": "lamp", "pos": [0, 0.5, 0], "rot": [0, 90, 0]},
		],
		"joints": [{"type": "weld", "a": 1, "b": 2}], "wires": [], "scripts": [],
	}
	var read: Dictionary = _read(file)
	assert_false(read.has("problem"), read.get("problem", ""))
	assert_eq(read["print"]["parts"].size(), 2)


func test_files_that_are_no_blueprint() -> void:
	for bytes: PackedByteArray in [
		PackedByteArray(), PackedByteArray([0, 1, 2]), PackedByteArray([0xFF, 0xFE, 0x41]), "hello".to_utf8_buffer(),
		"[]".to_utf8_buffer(), "{}".to_utf8_buffer(), "{\"format\":1}".to_utf8_buffer(),
		"{\"format\":\"1\",\"parts\":[]}".to_utf8_buffer(), "{\"format\":1,\"parts\":[]}".to_utf8_buffer(),
		"{\"format\":1,\"parts\":[1,null,\"x\"]}".to_utf8_buffer(),
	]:
		assert_true(PrintFile.read(bytes, self).has("problem"), bytes.get_string_from_ascii())
	assert_engine_error_count(0)


func test_too_large_files() -> void:
	var bytes: PackedByteArray = []
	bytes.resize(int(ItemDesign.rules()["most_bytes"]) + 1)
	bytes.fill(0x20)
	assert_eq(PrintFile.read(bytes, self), {"problem": PrintFile.TOO_LARGE})
	var file: Dictionary = _file()
	var line: Dictionary = file["parts"][0]
	file["parts"] = []
	for i: int in 1501:
		file["parts"].append(line)
	assert_eq(_read(file), {"problem": PrintFile.TOO_MANY % 1500})


func test_deeply_nested_files() -> void:
	var text: String = "{\"format\":1,\"parts\":" + "[".repeat(200000) + "]".repeat(200000) + "}"
	assert_true(PrintFile.read(text.to_utf8_buffer(), self).has("problem"))


func test_a_newer_file_says_so() -> void:
	var file: Dictionary = _file()
	file["format"] = 2
	assert_eq(_read(file), {"problem": PrintFile.TOO_NEW})


func test_bad_numbers_and_unknown_things_are_refused() -> void:
	var changes: Array[Callable] = [
		func(file: Dictionary) -> void: file["parts"][0]["mat"] = "moon",
		func(file: Dictionary) -> void: file["parts"][0]["mat"] = 7,
		func(file: Dictionary) -> void: file["parts"][0]["shape"] = "device",
		func(file: Dictionary) -> void: file["parts"][0]["shape"] = "ball_of_doom",
		func(file: Dictionary) -> void: file["parts"][0]["size"] = [1e30, 1, 1],
		func(file: Dictionary) -> void: file["parts"][0]["size"] = [100, 1, 1],
		func(file: Dictionary) -> void: file["parts"][0]["size"] = [-1, 1, 1],
		func(file: Dictionary) -> void: file["parts"][0]["size"] = [1, 1],
		func(file: Dictionary) -> void: file["parts"][0]["size"] = "big",
		func(file: Dictionary) -> void: file["parts"][0]["pos"] = [1e9, 0, 0],
		func(file: Dictionary) -> void: file["parts"][0]["pos"] = [900, 0, 0],
		func(file: Dictionary) -> void: file["parts"][0]["rot"] = [0, null, 0],
		func(file: Dictionary) -> void: file["parts"][0]["color"] = "red paint",
		func(file: Dictionary) -> void: file["parts"][0]["color"] = 12,
		func(file: Dictionary) -> void: file["parts"][0]["finish"] = "invisible",
		func(file: Dictionary) -> void: file["parts"][1]["part"] = "moon",
		func(file: Dictionary) -> void: file["parts"][1]["part"] = {},
		func(file: Dictionary) -> void: file["parts"][1]["size"] = [9, 9, 9],
		func(file: Dictionary) -> void: file["parts"][1]["id"] = 1,
		func(file: Dictionary) -> void: file["parts"][5]["cuts"] = "all",
		func(file: Dictionary) -> void: file["parts"][5]["cuts"][0]["size"] = [0, 0, 0],
		func(file: Dictionary) -> void: file["parts"][6]["paints"][0]["pic"] = "p_unknown",
		func(file: Dictionary) -> void: file["parts"][6]["paints"][0]["face"] = [0, 0, 7],
		func(file: Dictionary) -> void: file["parts"][10]["settings"] = {"code": []},
		func(file: Dictionary) -> void: file["parts"][10]["settings"] = {"hack": 1},
		func(file: Dictionary) -> void: file["joints"][0]["b"] = 999,
		func(file: Dictionary) -> void: file["joints"][0]["b"] = 1,
		func(file: Dictionary) -> void: file["joints"] = {},
		func(file: Dictionary) -> void: file["wires"][0]["a"] = 1,
		func(file: Dictionary) -> void: file["wires"][0]["port"] = "z",
		func(file: Dictionary) -> void: file["wires"].append(file["wires"][0]),
		func(file: Dictionary) -> void: file["pictures"][file["pictures"].keys()[0]] = "AAAA",
		func(file: Dictionary) -> void: file["pictures"][file["pictures"].keys()[0]] = "%%%",
		func(file: Dictionary) -> void: file["items"][0]["parts"][0]["mat"] = "moon",
		func(file: Dictionary) -> void: file["items"][0]["kind"] = "build",
		func(file: Dictionary) -> void: file["items"] = [],
	]
	assert_false(_read(_file()).has("problem"))
	for i: int in changes.size():
		var file: Dictionary = _file()
		changes[i].call(file)
		assert_true(_read(file).has("problem"), "change %d" % i)
	# The damaged picture.
	assert_engine_error_count(1)


func test_random_damage_never_crashes() -> void:
	var bytes: PackedByteArray = PrintFile.write(ExampleItems.print_of("chair"), {})
	seed(5)
	for i: int in 300:
		var broken: PackedByteArray = bytes.duplicate()
		for k: int in randi_range(1, 6):
			broken[randi() % broken.size()] = randi_range(1, 255)
		if i % 3 == 0:
			broken = broken.slice(0, randi() % broken.size())
		var read: Dictionary = PrintFile.read(broken, self)
		assert_true(read.has("problem") or read.has("print"))
