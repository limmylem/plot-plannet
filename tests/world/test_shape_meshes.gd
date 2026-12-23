extends GutTest


func test_every_tree_is_low_poly() -> void:
	var trees: Dictionary = DataFile.load_dict(WorldGen.TREES_PATH)["types"]
	for type: String in trees:
		var near: int = ShapeMeshes.triangle_count(ShapeMeshes.build_tree(trees[type], true))
		var far: int = ShapeMeshes.triangle_count(ShapeMeshes.build_tree(trees[type], false))
		gut.p("%s: %d triangles near, %d far" % [type, near, far])
		assert_between(near, 50, 1500, type)
		assert_lt(far, 100, type)


func test_faces_point_outwards() -> void:
	for shape: String in ["ball", "cone", "cylinder", "box"]:
		var part: Dictionary = {"shape": shape, "size": [2, 2, 2], "at": [0, 0, 0], "color": "#ffffff"}
		var arrays: Array = ShapeMeshes.build([part]).surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var wrong: int = 0
		for i: int in range(0, points.size(), 3):
			var middle: Vector3 = (points[i] + points[i + 1] + points[i + 2]) / 3.0
			wrong += int(middle.dot(normals[i]) <= 0.0)
		assert_eq(wrong, 0, shape)
