class_name DayClock
extends RefCounted
## Keeps the time of day. A day starts at sunrise.

var minutes: float
var daylight_minutes: float
var night_minutes: float


func _init(data: Dictionary) -> void:
	daylight_minutes = data["daylight_minutes"]
	night_minutes = data["night_minutes"]
	minutes = data["start_minutes_after_sunrise"]


## Sets the time from the minutes played since the world's first sunrise.
func set_total(total_minutes: float) -> void:
	minutes = fposmod(total_minutes, daylight_minutes + night_minutes)


func is_day() -> bool:
	return minutes < daylight_minutes


## The sun's angle above the eastern horizon: 0 at sunrise, PI at sunset, and
## on to TAU as it passes under the world at night.
func sun_angle() -> float:
	if is_day():
		return PI * minutes / daylight_minutes
	return PI + PI * (minutes - daylight_minutes) / night_minutes


## 1 when the sun is overhead, 0 on the horizon, -1 at midnight.
func sun_height() -> float:
	return sin(sun_angle())
