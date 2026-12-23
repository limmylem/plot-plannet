class_name MoveCheck
extends RefCounted
## The host's check on one player's movement. Players move themselves on their
## own screen, and this says whether where they claim to be is possible.

var position: Vector3

var _side_speed: float
var _up_speed: float
var _down_speed: float
var _burst: float
var _limit: float
## Movement saved up while standing still or lagging, in seconds.
var _saved_side: float
var _saved_up: float
var _saved_down: float
var _last_time: float


func _init(start: Vector3, now: float, map_limit: float) -> void:
	var net: Dictionary = DataFile.load_dict(Session.DATA_PATH)
	var player: Dictionary = DataFile.load_dict(Player.DATA_PATH)
	var slack: float = net["move_slack"]
	position = start
	_side_speed = float(player["sprint_speed"]) * slack
	_up_speed = sqrt(2.0 * float(player["gravity"]) * float(player["jump_height_m"])) * slack
	_down_speed = net["fall_speed"]
	_burst = net["move_burst_s"]
	_limit = map_limit
	_last_time = now
	_saved_side = _burst
	_saved_up = _burst
	_saved_down = _burst


## Moves the player there if it's possible. "now" is in seconds.
func accept(to: Vector3, now: float) -> bool:
	if not to.is_finite() or maxf(absf(to.x), absf(to.z)) > _limit:
		return false
	var passed: float = maxf(now - _last_time, 0.0)
	_last_time = now
	_saved_side = minf(_saved_side + passed, _burst)
	_saved_up = minf(_saved_up + passed, _burst)
	_saved_down = minf(_saved_down + passed, _burst)
	var step: Vector3 = to - position
	var side: float = Vector2(step.x, step.z).length() / _side_speed
	var up: float = maxf(step.y, 0.0) / _up_speed
	var down: float = maxf(-step.y, 0.0) / _down_speed
	if side > _saved_side or up > _saved_up or down > _saved_down:
		return false
	_saved_side -= side
	_saved_up -= up
	_saved_down -= down
	position = to
	return true
