extends GutTest
## Pictures: packing, drawing, and the sides they go on.


func _empty() -> PackedByteArray:
	var pixels: PackedByteArray = []
	pixels.resize(Pictures.PIXELS)
	return pixels


func _painted_block() -> Dictionary:
	var pixels: PackedByteArray = _empty()
	Pictures.draw_dot(pixels, Vector2i(20, 20), 10, 5)
	return {
		"shape": "block", "mat": "wood", "size": Vector3(2, 1, 0.2), "pos": Vector3.ZERO,
		"rot": Quaternion.IDENTITY, "color": 0xFFFFFF, "finish": "matte",
		"paints": [{
			"face": Vector3.BACK, "up": Vector3.UP, "depth": 0.1, "pic": Pictures.add(Pictures.pack(pixels)),
		}],
	}


func test_a_picture_is_the_same_after_packing() -> void:
	var pixels: PackedByteArray = _empty()
	Pictures.draw_line(pixels, Vector2i(3, 200), Vector2i(250, 7), 5, 64)
	var id: String = Pictures.add(Pictures.pack(pixels))
	assert_eq(Pictures.pixels_of(id), pixels)
	assert_eq(Pictures.add(Pictures.pack(pixels)), id)


func test_what_isnt_a_picture() -> void:
	assert_eq(Pictures.add(PackedByteArray()), "")
	assert_eq(Pictures.add(PackedByteArray([1, 2, 3])), "")
	var small: PackedByteArray = [1, 2, 3]
	assert_eq(Pictures.add(small.compress(Pictures.MODE)), "")
	var pixels: PackedByteArray = _empty()
	pixels[9] = 65
	assert_eq(Pictures.add(Pictures.pack(pixels)), "", "there is no colour 65")
	var large: PackedByteArray = []
	large.resize(50000000)
	assert_eq(Pictures.add(large.compress(Pictures.MODE)), "", "too much when unpacked")
	assert_engine_error_count(2)


func test_brushes() -> void:
	var pixels: PackedByteArray = _empty()
	Pictures.draw_dot(pixels, Vector2i(0, 0), 9, 3)
	assert_eq(pixels[0], 3)
	assert_gt(pixels.count(3), 15)
	pixels = _empty()
	for x: int in Pictures.SIZE:
		pixels[100 * Pictures.SIZE + x] = 2
	Pictures.fill(pixels, Vector2i(5, 5), 7)
	assert_eq(pixels.count(7), 100 * Pictures.SIZE, "stops at the line")
	Pictures.fill(pixels, Vector2i(-1, 5), 9)
	assert_eq(pixels.count(9), 0)


func test_text() -> void:
	var pixels: PackedByteArray = _empty()
	Pictures.write(pixels, Vector2i(10, 10), "Shop", 40, 4)
	var count: int = pixels.count(4)
	assert_between(count, 200, 4000)
	Pictures.write(pixels, Vector2i(240, 240), "Shop", 40, 4)
	assert_gte(pixels.count(4), count, "text can go over the edge")


func test_only_flat_sides_that_are_there() -> void:
	var block: Dictionary = _painted_block()
	var clean: Dictionary = Parts.clean(block, self)
	assert_eq(clean["paints"].size(), 1)
	for change: Dictionary in [
		{"pic": "p_nothing"}, {"face": Vector3(0, 0, 2)}, {"up": Vector3.BACK}, {"depth": NAN}, {"face": "front"},
	]:
		var bad: Dictionary = _painted_block()
		bad["paints"][0].merge(change, true)
		assert_true(Parts.clean(bad, self).is_empty(), str(change))
	var gone: Dictionary = _painted_block()
	gone["paints"][0]["depth"] = 0.5
	assert_false(Parts.clean(gone, self).has("paints"), "nothing is painted in the air")


func test_the_mesh_covers_the_side() -> void:
	var mesh: ArrayMesh = ArrayMesh.new()
	Pictures.add_to(mesh, [Parts.clean(_painted_block(), self)], Transform3D.IDENTITY)
	assert_eq(mesh.get_surface_count(), 1)
	var arrays: Array = mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var spots: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	for i: int in points.size():
		assert_almost_eq(points[i].z, 0.1 + Pictures.ABOVE_M, 0.0001)
		# Seen from the front, left is left and up is up.
		assert_almost_eq(spots[i].x, points[i].x / 2.0 + 0.5, 0.0001)
		assert_almost_eq(spots[i].y, 0.5 - points[i].y, 0.0001)


func test_a_mirrored_picture_can_still_be_read() -> void:
	var clean: Dictionary = Parts.clean(_painted_block(), self)
	var twin: Dictionary = Parts.mirrored(clean, 0, 5.0)
	assert_eq(twin["paints"].size(), 1)
	assert_false(Parts.clean(twin, self).get("paints", []).is_empty(), "the side is really there")
	assert_almost_eq(
		Basis(twin["rot"]) * Vector3(twin["paints"][0]["face"]), Vector3.BACK, Vector3.ONE * 0.001
	)
