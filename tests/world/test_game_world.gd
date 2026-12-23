extends GutTest
## Runs the real world: ground you can stand on, moving about, and digging that
## lasts.

const LOAD_TIMEOUT_S: float = 60.0
const FAR_AWAY_M: float = 700.0

var world: GameWorld
var player: Player
var spot: Vector3


func before_all() -> void:
	App.world_state = WorldState.new(App.SMOKE_SEED)
	App.world_folder = ""
	world = load(App.GAME_WORLD).instantiate()
	add_child(world)
	await wait_until(func() -> bool: return world.is_loaded, LOAD_TIMEOUT_S)
	player = world.player
	await wait_until(player.is_on_floor, 10.0)
	spot = player.position
	world.state.player(GameWorld.LOCAL_PLAYER).inventory.add("stone_pick", 1)


func after_all() -> void:
	world.close()
	await wait_process_frames(2)
	world.queue_free()
	await wait_process_frames(2)


func _go_to(at: Vector3) -> void:
	player.velocity = Vector3.ZERO
	player.position = at
	await wait_physics_frames(5)
	await wait_until(func() -> bool: return world.is_ground_ready(player.position), LOAD_TIMEOUT_S)


func test_player_starts_standing_on_the_ground() -> void:
	assert_true(world.is_loaded)
	assert_true(player.is_on_floor())
	assert_almost_eq(player.position.y, world.gen.height_at(spot.x, spot.z), 0.5)


func test_dug_ground_stays_dug_after_going_far_away_and_back() -> void:
	var hole: Vector3 = spot + Vector3(2.5, -0.3, 0)
	assert_true(world.is_solid(hole))
	assert_eq(world.host.request_dig(GameWorld.LOCAL_PLAYER, hole), "")
	assert_false(world.is_solid(hole))

	var away: Vector3 = spot + Vector3(FAR_AWAY_M, 0, 0)
	away.y = maxf(world.gen.height_at(away.x, away.z), 0.0) + 1.0
	await _go_to(away)
	assert_true(await wait_until(
		func() -> bool: return not world.terrain.get_voxel_tool().is_area_editable(
			AABB(hole - Vector3.ONE, Vector3.ONE * 2.0)
		),
		LOAD_TIMEOUT_S
	), "the hole's ground unloads while far away")
	await _go_to(spot + Vector3.UP * 0.5)
	assert_false(world.is_solid(hole), "still dug")


func test_walking_and_jumping() -> void:
	await _go_to(spot + Vector3(0, 0.2, 3))
	await wait_until(player.is_on_floor, 5.0)
	var from: Vector3 = player.position
	player.auto_move = Vector2(0, -1)
	await wait_physics_frames(60)
	player.auto_move = Vector2.ZERO
	var walked: float = Vector2(player.position.x - from.x, player.position.z - from.z).length()
	assert_between(walked, 3.8, 4.7, "about 4.5 m in a second")

	await wait_physics_frames(20)
	var ground: float = player.position.y
	var top: float = ground
	player.auto_jump = true
	await wait_physics_frames(2)
	player.auto_jump = false
	for i: int in 40:
		await wait_physics_frames(1)
		top = maxf(top, player.position.y)
	assert_almost_eq(top - ground, 1.2, 0.15)


func test_trees_near_the_player_are_solid() -> void:
	assert_true(world.plants.is_loaded_near(player.position))


func test_water_is_only_under_the_sea() -> void:
	assert_false(world.gen.is_water(spot + Vector3.DOWN * 50.0), "a deep hole inland is dry")
	var edge: float = world.gen.half_size - 10.0
	assert_true(world.gen.is_water(Vector3(edge, -5, 0)))
	assert_false(world.gen.is_water(Vector3(edge, 5, 0)))


func test_digging_stored_ground_matches_digging_loaded_ground() -> void:
	# A friend who isn't near a hole digs it in their stored copy instead.
	var stored: TerrainStore = TerrainStore.new()
	stored.load_blocks(world.state.terrain._blocks)
	# Right where four blocks meet.
	var around: Vector3 = (spot / 16.0).floor() * 16.0 + Vector3(-1, 0, -1)
	for i: int in 5:
		var center: Vector3 = around + Vector3(i * 0.6, -0.3 - i * 0.7, i * 0.4)
		center.y += world.gen.height_at(around.x, around.z) - around.y
		world.remove_scoop(center, 0.75)
		stored.dig(world.terrain.generator, center, 0.75)
		if i % 2 == 0:
			stored.dig(world.terrain.generator, center, 0.75)  # Twice changes nothing.
	var compared: int = 0
	for key: Vector4i in stored._blocks:
		if key.w > 0:
			continue
		compared += 1
		var block: Vector3i = Vector3i(key.x, key.y, key.z)
		var ground: VoxelBuffer = world.copy_ground(block * 16, 16)
		var copy: VoxelBuffer = VoxelBuffer.new()
		copy.create(16, 16, 16)
		stored._load_voxel_block(copy, block, 0)
		var worst: float = 0.0
		for i: int in 4096:
			var cell: Vector3i = Vector3i(i % 16, (i / 16) % 16, i / 256)
			var channel: int = VoxelBuffer.CHANNEL_SDF
			worst = maxf(worst, absf(
				ground.get_voxel_f(cell.x, cell.y, cell.z, channel)
				- copy.get_voxel_f(cell.x, cell.y, cell.z, channel)
			))
		# Ground is stored in steps of 1.5 cm, and each dig may round the other way.
		assert_lt(worst, 0.04, "metres apart in block %s" % block)
	assert_gt(compared, 3)
