extends GutTest
## Shapes, costs, mirrors and checks on parts from other computers.


func _part(shape: String, size: Vector3, pos: Vector3 = Vector3.ZERO) -> Dictionary:
	var part: Dictionary = {
		"shape": shape, "mat": "wood", "size": size, "pos": pos, "rot": Quaternion.IDENTITY,
		"color": 0xA8794B, "finish": "matte",
	}
	if Parts.is_drawn(shape):
		part["points"] = PackedVector2Array(
			[Vector2(0, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(0, 0.5)]
		)
	return part


func _cut(shape: String, size: Vector3, pos: Vector3) -> Dictionary:
	return {"shape": shape, "size": size, "pos": pos, "rot": Quaternion.IDENTITY}


# Every edge of a solid without gaps is used once in each direction.
func _assert_closed(tris: PackedVector3Array, what: String) -> void:
	var edges: Dictionary[Array, int] = {}
	for i: int in range(0, tris.size(), 3):
		for k: int in 3:
			var a: Vector3 = tris[i + k].snappedf(0.0001)
			var b: Vector3 = tris[i + (k + 1) % 3].snappedf(0.0001)
			if a == b:
				continue
			edges[[a, b]] = edges.get([a, b], 0) + 1
	var open: int = 0
	for edge: Array in edges:
		open += absi(edges[edge] - edges.get([edge[1], edge[0]], 0))
	assert_eq(open, 0, "%s has no gaps" % what)


func test_every_shape_is_a_closed_solid_that_fills_its_size() -> void:
	for shape: String in Parts.shapes():
		var found: PartShape = PartShape.of(_part(shape, Vector3(2, 3, 1.5)))
		_assert_closed(found.tris, shape)
		_assert_closed(found.look, shape + " look")
		assert_gt(found.volume, 0.1, "%s faces outwards" % shape)
		assert_almost_eq(ShapeSolids.volume(found.look), found.volume, found.volume * 0.05, shape)
		if not Parts.is_drawn(shape):
			assert_almost_eq(found.box.size, Vector3(2, 3, 1.5), Vector3.ONE * 0.05, shape)
		assert_eq(found.look.size(), found.look_normals.size())


func test_costs_match_the_plan() -> void:
	assert_eq(Parts.cost_of(_part("plate", Vector3(4, 3, 0.1))), 24, "the plan's wooden wall")
	assert_eq(Parts.cost_of(_part("block", Vector3.ONE)), 20)
	assert_eq(Parts.cost_of(_part("wedge", Vector3.ONE)), 10, "half a block")
	assert_eq(Parts.cost_of(_part("corner_wedge", Vector3.ONE)), 7, "a third, rounded up")
	assert_eq(Parts.cost_of(_part("block", Vector3.ONE * 0.05)), 1, "never free")
	assert_eq(Parts.cost_of(_part("pull", Vector3.ONE)), 10, "half the page")
	# Close to the exact round shapes: pi / 4, and pi / 6.
	assert_between(PartShape.of(_part("cylinder", Vector3.ONE)).volume, 0.77, 0.786)
	assert_between(PartShape.of(_part("sphere", Vector3.ONE)).volume, 0.49, 0.524)
	var tube: float = PartShape.of(_part("tube", Vector3.ONE)).volume
	assert_almost_eq(
		tube, PartShape.of(_part("cylinder", Vector3.ONE)).volume * 0.36, 0.001, "hollow costs less"
	)


func test_cutting_a_hole_gives_its_material_back() -> void:
	var wall: Dictionary = _part("plate", Vector3(4, 3, 0.1))
	wall["cuts"] = [_cut("block", Vector3(1, 2, 0.2), Vector3(0, -0.5, 0))]
	var cut: Dictionary = Parts.clean(wall, self)
	assert_almost_eq(PartShape.of(cut).volume, 1.0, 0.0001)
	assert_eq(cut["cost"], 20, "24 for the wall, less 4 for the doorway")
	_assert_closed(cut["mesh"], "wall with a doorway")
	wall["cuts"].append(_cut("cylinder", Vector3(0.5, 0.5, 0.5), Vector3(1.4, 0.5, 0)))
	wall["cuts"][1]["rot"] = Quaternion(Vector3.RIGHT, PI / 2.0)
	assert_eq(Parts.clean(wall, self)["cost"], 20, "19.6 rounded up")
	wall["cuts"] = [_cut("block", Vector3(5, 5, 1), Vector3.ZERO)]
	assert_true(Parts.clean(wall, self).is_empty(), "nothing would be left")


func test_every_shape_can_be_cut_and_cut_with() -> void:
	for shape: String in Parts.shapes():
		var part: Dictionary = _part(shape, Vector3(2, 2, 2))
		var hole: Dictionary = _cut("block", Vector3(1, 1, 1), Vector3(0.9, -0.8, 0.3))
		part["cuts"] = [hole]
		var cut: Dictionary = Parts.clean(part, self)
		assert_false(cut.is_empty(), "%s can be cut" % shape)
		if not cut.is_empty():
			assert_lt(PartShape.of(cut).volume, PartShape.of(_part(shape, Vector3(2, 2, 2))).volume, shape)
			assert_gt(PartShape.of(cut).volume, 0.0, shape)
		var block: Dictionary = _part("block", Vector3(2, 2, 2))
		hole = _cut(shape, Vector3(1, 1, 1), Vector3(0.7, 0.7, 0.1))
		if Parts.is_drawn(shape):
			hole["points"] = _part(shape, Vector3.ONE)["points"]
		block["cuts"] = [hole]
		var left: Dictionary = Parts.clean(block, self)
		assert_false(left.is_empty(), shape)
		assert_between(PartShape.of(left).volume, 6.9, 7.9999, "%s cuts a hole" % shape)


func test_mirrored_parts_are_true_mirror_images() -> void:
	var turn: Quaternion = Quaternion(Vector3(1, 2, 3).normalized(), 0.9)
	for shape: String in Parts.shapes():
		var part: Dictionary = _part(shape, Vector3(1.0, 2.0, 0.6), Vector3(3, 1, -2))
		part["rot"] = turn
		if shape in ["block", "corner_wedge", "arch"]:
			part["cuts"] = [_cut("wedge", Vector3(0.5, 0.5, 0.5), Vector3(-0.4, -0.8, 0.1))]
			part = Parts.clean(part, self)
		for axis: int in [0, 2]:
			var twin: Dictionary = Parts.mirrored(part, axis, 1.5)
			# Every corner has to land on a corner of the twin.
			var there: PackedVector3Array = Parts.place_of(twin) * PartShape.of(twin).corners()
			var worst: float = 0.0
			for corner: Vector3 in Parts.place_of(part) * PartShape.of(part).corners():
				corner[axis] = 3.0 - corner[axis]
				var nearest: float = INF
				for other: Vector3 in there:
					nearest = minf(nearest, corner.distance_to(other))
				worst = maxf(worst, nearest)
			# Round shapes have corners in other places round the same circle.
			assert_lt(worst, 0.002, "%s across %d" % [shape, axis])
			assert_almost_eq(PartShape.of(twin).volume, PartShape.of(part).volume, 0.001, shape)
			if part.has("cuts"):
				# Working the twin's cuts out again has to give the same.
				assert_almost_eq(
					PartShape.of(Parts.clean(twin, self)).volume, PartShape.of(part).volume, 0.001, shape
				)


func test_impossible_parts_are_refused() -> void:
	var good: Dictionary = _part("block", Vector3.ONE)
	assert_false(Parts.clean(good, self).is_empty())
	var changes: Array[Dictionary] = [
		{"shape": "castle"}, {"shape": 5}, {"mat": "gold bars"}, {"mat": "claim_flag"}, {"finish": "invisible"},
		{"size": Vector3(9, 1, 1)}, {"size": Vector3(0, 1, 1)}, {"size": Vector3(-1, 1, 1)},
		{"size": Vector3(NAN, 1, 1)}, {"size": "big"}, {"pos": Vector3(INF, 0, 0)}, {"pos": null},
		{"rot": Quaternion(0, 0, 0, 0)}, {"rot": Quaternion(9, 0, 0, 1)}, {"rot": Vector3.ZERO}, {"color": "red"},
		{"cuts": "many"}, {"cuts": [5]}, {"cuts": [{}]}, {"shape": "pull"},
		{"shape": "pull", "points": PackedVector2Array([Vector2.ZERO, Vector2.ONE])},
		{"shape": "pull", "points": PackedVector2Array(
			[Vector2(0, 0), Vector2(0.5, 0.5), Vector2(0.5, 0), Vector2(0, 0.5)]
		)},
		{"shape": "spin", "points": PackedVector2Array([Vector2(-0.3, 0), Vector2(0.5, 0.5), Vector2(0.5, 0)])},
	]
	for change: Dictionary in changes:
		var bad: Dictionary = good.duplicate()
		bad.merge(change, true)
		assert_true(Parts.clean(bad, self).is_empty(), str(change))
	for raw: Variant in [null, 5, "block", [], {}]:
		assert_true(Parts.clean(raw, self).is_empty(), str(raw))
	var many: Array = []
	for i: int in 17:
		many.append(_cut("block", Vector3.ONE * 0.1, Vector3.ZERO))
	good["cuts"] = many
	assert_true(Parts.clean(good, self).is_empty(), "too many cuts")


func test_nobody_can_send_a_cheap_price_or_a_bigger_mesh() -> void:
	var part: Dictionary = _part("block", Vector3.ONE * 2.0)
	part["cost"] = 1
	part["id"] = 77
	part["mesh"] = PartShape.of(_part("block", Vector3.ONE * 0.1)).tris
	part["extra"] = "hello"
	var clean: Dictionary = Parts.clean(part, self)
	assert_eq(clean["cost"], 160)
	for key: String in ["id", "mesh", "extra"]:
		assert_false(clean.has(key), key)
