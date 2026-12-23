extends GutTest

var check: MoveCheck


func before_each() -> void:
	check = MoveCheck.new(Vector3.ZERO, 0.0, 4096.0)


func test_sprinting_and_jumping_are_fine() -> void:
	var at: Vector3 = Vector3.ZERO
	for i: int in 400:
		var now: float = (i + 1) * 0.05
		at.x = 7.0 * now
		# Jumps of 1.2 m, up at 6.6 m/s and back down.
		var t: float = fmod(now, 0.73)
		at.y = maxf(6.57 * t - 9.0 * t * t, 0.0)
		if not check.accept(at, now):
			fail_test("refused after %.2f s" % now)
			return
	pass_test("20 seconds of sprinting and jumping")


func test_a_short_lag_is_forgiven() -> void:
	assert_true(check.accept(Vector3(0.3, 0, 0), 0.05))
	assert_true(check.accept(Vector3(7.0 * 1.5, 0, 0), 1.55), "nothing arrived for 1.5 s")


func test_falling_into_a_deep_cave_is_fine() -> void:
	var speed: float = 0.0
	var at: Vector3 = Vector3.ZERO
	for i: int in 100:
		speed += 18.0 * 0.05
		at.y -= speed * 0.05
		assert_true(check.accept(at, (i + 1) * 0.05))


func test_impossible_moves_are_refused() -> void:
	assert_false(check.accept(Vector3(100, 0, 0), 0.05), "teleport")
	assert_false(check.accept(Vector3(0, 60, 0), 0.10), "flying up")
	assert_false(check.accept(Vector3(NAN, 0, 0), 0.15))
	assert_false(check.accept(Vector3(0, INF, 0), 0.20))
	assert_false(check.accept(Vector3(5000, 0, 0), 5000.0), "off the map")
	assert_eq(check.position, Vector3.ZERO, "nothing moved")


func test_going_fast_for_long_is_refused() -> void:
	var refused: int = 0
	for i: int in 400:
		var step: Vector3 = check.position + Vector3(14.0 * 0.05, 0, 0)
		refused += int(not check.accept(step, (i + 1) * 0.05))
	assert_gt(refused, 100, "twice the sprint speed")
	assert_lt(check.position.x, 9.1 * 22.0)
