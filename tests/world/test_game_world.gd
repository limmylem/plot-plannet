extends GutTest
## Runs the real world: ground you can stand on, digging that lasts, and the
## host's checks on requests to dig.

const LOAD_TIMEOUT_S: float = 60.0
const FAR_AWAY_M: float = 700.0

var world: GameWorld
var player: Player
var spot: Vector3


func before_all() -> void:
	App.world_seed = App.SMOKE_SEED
	world = load(App.GAME_WORLD).instantiate()
	add_child(world)
	await wait_until(func() -> bool: return world.is_loaded, LOAD_TIMEOUT_S)
	player = world.player
	await wait_until(player.is_on_floor, 10.0)
	spot = player.position


func after_all() -> void:
	world.close()
	await wait_process_frames(2)
	world.queue_free()
	await wait_process_frames(2)


# Digs are limited to a few a second, so wait out the last one.
func _dig_at(center: Vector3) -> bool:
	await wait_seconds(player.dig_interval + 0.05)
	return world.request_dig(player, center)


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
	assert_true(await _dig_at(hole))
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


func test_host_refuses_bad_digs() -> void:
	await _go_to(spot + Vector3.UP * 0.2)
	assert_false(await _dig_at(spot + Vector3(20, -0.5, 0)), "too far away")
	assert_false(await _dig_at(Vector3(NAN, 0, 0)), "not a real place")
	assert_false(await _dig_at(Vector3(INF, 0, 0)), "endless")
	var home: Vector3 = player.position
	player.position = Vector3(home.x, world.gen.bedrock + 1.5, home.z)
	assert_false(await _dig_at(player.position), "bedrock")
	player.position = home
	assert_true(await _dig_at(spot + Vector3(-2, -0.4, 0)), "a fair dig")
	assert_false(world.request_dig(player, spot + Vector3(-2, -0.8, 0)), "too soon after the last")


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
	assert_true(world.forest.is_loaded_near(player.position))


func test_water_is_only_under_the_sea() -> void:
	assert_false(world.gen.is_water(spot + Vector3.DOWN * 50.0), "a deep hole inland is dry")
	var edge: float = world.gen.half_size - 10.0
	assert_true(world.gen.is_water(Vector3(edge, -5, 0)))
	assert_false(world.gen.is_water(Vector3(edge, 5, 0)))
