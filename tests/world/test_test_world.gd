extends GutTest

var world: TestWorld
var data: Dictionary


func before_each() -> void:
	data = DataFile.load_dict(TestWorld.DATA_PATH)
	world = load(App.TEST_WORLD).instantiate()
	add_child_autofree(world)


func test_ground_size_comes_from_data() -> void:
	var plane: PlaneMesh = world.ground.mesh
	assert_eq(plane.size, Vector2.ONE * float(data["ground_size_m"]))


func test_marker_sits_on_the_ground() -> void:
	assert_almost_eq(world.marker.position.y * 2.0, float(data["marker_size_m"]), 0.001)


func test_camera_looks_at_its_target() -> void:
	var target: Vector3 = DataFile.to_vector3(data["camera_target"])
	var wanted: Vector3 = world.camera.position.direction_to(target)
	assert_almost_eq(-world.camera.basis.z, wanted, Vector3.ONE * 0.001)
