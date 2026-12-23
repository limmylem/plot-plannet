extends GutTest


func test_every_tree_is_low_poly() -> void:
	var trees: Dictionary = DataFile.load_dict(WorldGen.TREES_PATH)["types"]
	for type: String in trees:
		var near: int = TreeMeshes.triangle_count(TreeMeshes.build(trees[type], true))
		var far: int = TreeMeshes.triangle_count(TreeMeshes.build(trees[type], false))
		gut.p("%s: %d triangles near, %d far" % [type, near, far])
		assert_between(near, 50, 1500, type)
		assert_lt(far, 100, type)


func test_faces_point_outwards() -> void:
	var ball: Dictionary = {
		"trunk": {"height": 0.01, "radius": 0.001, "color": "#000000"},
		"leaves": [{"shape": "ball", "size": [2, 2, 2], "at": [0, 0, 0], "color": "#ffffff"}],
	}
	var arrays: Array = TreeMeshes.build(ball, true).surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i: int in range(points.size() - 3, 100, -3):
		if points[i].dot(normals[i]) <= 0.0:
			fail_test("Triangle %d faces inwards" % (i / 3))
			return
	pass_test("All face outwards")
