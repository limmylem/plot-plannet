extends GutTest
## Proves the terrain add-on makes ground you can stand on and dig into.

const TIMEOUT_S: float = 20.0


func test_flat_ground_can_be_hit_and_dug() -> void:
	var generator: VoxelGeneratorFlat = VoxelGeneratorFlat.new()
	generator.channel = VoxelBuffer.CHANNEL_SDF
	var terrain: VoxelLodTerrain = VoxelLodTerrain.new()
	terrain.generator = generator
	terrain.mesher = VoxelMesherTransvoxel.new()
	terrain.voxel_bounds = AABB(Vector3(-64, -64, -64), Vector3(128, 128, 128))
	add_child_autofree(terrain)
	add_child_autofree(VoxelViewer.new())

	assert_true(await wait_until(_ground_is_near.bind(0.0), TIMEOUT_S), "ground has collision")

	var tool: VoxelTool = terrain.get_voxel_tool()
	tool.channel = VoxelBuffer.CHANNEL_SDF
	tool.mode = VoxelTool.MODE_REMOVE
	var hole: AABB = AABB(Vector3.ONE * -5.0, Vector3.ONE * 10.0)
	assert_true(await wait_until(tool.is_area_editable.bind(hole), TIMEOUT_S), "can be edited")
	tool.do_sphere(Vector3.ZERO, 3.0)
	assert_true(await wait_until(_ground_is_near.bind(-3.0), TIMEOUT_S), "hole has collision")


func _ground_is_near(height: float) -> bool:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		Vector3(0.3, 10, 0.3), Vector3(0.3, -20, 0.3)
	)
	var hit: Dictionary = get_viewport().find_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and absf(hit["position"].y - height) < 0.6
