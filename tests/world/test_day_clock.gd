extends GutTest

var clock: DayClock


func before_each() -> void:
	clock = DayClock.new(DataFile.load_dict(WorldState.TIME_PATH))


func test_a_full_day_is_24_minutes_with_16_of_daylight() -> void:
	var day_seconds: int = 0
	for i: int in 24 * 60:
		clock.set_total((i + 0.5) / 60.0)
		day_seconds += int(clock.is_day())
	assert_eq(day_seconds, 16 * 60)
	clock.set_total(24.0 * 5.0 + 3.0)
	assert_almost_eq(clock.minutes, 3.0, 0.001, "day six starts at sunrise again")


func test_sun_is_up_by_day_and_down_by_night() -> void:
	for minute: Array in [[0.0, 0.0], [8.0, 1.0], [16.0, 0.0], [20.0, -1.0]]:
		clock.minutes = minute[0]
		assert_almost_eq(clock.sun_height(), float(minute[1]), 0.001)
