class_name WalkTest
extends Node
## Walks the player across the world in a straight line and reports the frame
## rate, slow frames and any fall through the ground. Run it with:
## "Plot Planet" -- --walk-test (10 minutes), or --walk-test=2 (2 minutes).

const DIRECTIONS: int = 32
const PATH_STEP_M: float = 8.0
const STEEPEST_STEP_M: float = 7.0
const STUCK_SPEED: float = 1.0
const SLOW_FRAME_MS: float = 50.0
const TARGET_FPS: float = 60.0

var minutes: float = 10.0

var _world: GameWorld
var _way: Vector3
var _start: Vector3
var _seconds: float = 0.0
var _frames: int = 0
var _slow_frames: int = 0
var _worst_ms: float = 0.0
var _waiting: int = 0
var _ticks: int = 0
var _falls: int = 0
var _stuck_seconds: float = 0.0
var _dodge_seconds: float = 0.0
var _dodge_side: float = 1.0


func _ready() -> void:
	App.open_world(App.SMOKE_SEED)
	await get_tree().create_timer(0.5).timeout
	_world = get_tree().current_scene
	if not _world.is_loaded:
		await _world.loaded
	_start = _world.player.position
	_way = _longest_walk()
	_world.player.look_toward(_world.player.eye_position() + _way)


func _process(delta: float) -> void:
	if _way == Vector3.ZERO:
		return
	_seconds += delta
	# The first few seconds are still loading the view, so they don't count.
	if _seconds > 5.0:
		_frames += 1
		_worst_ms = maxf(_worst_ms, delta * 1000.0)
		_slow_frames += int(delta * 1000.0 > SLOW_FRAME_MS)
	if _seconds >= minutes * 60.0:
		_finish()


func _physics_process(delta: float) -> void:
	if _way == Vector3.ZERO:
		return
	var player: Player = _world.player
	_ticks += 1
	if not _world.is_ground_ready(player.position):
		_waiting += 1
	elif _world.is_solid(player.position + Vector3.UP):
		_falls += 1
	_steer(player, delta)


# Straight ahead, stepping sideways round trees and jumping up ledges.
func _steer(player: Player, delta: float) -> void:
	var speed: float = Vector2(player.velocity.x, player.velocity.z).length()
	_stuck_seconds = _stuck_seconds + delta if speed < STUCK_SPEED else 0.0
	if _stuck_seconds > 0.4 and _dodge_seconds <= 0.0:
		_dodge_seconds = 0.8
		_dodge_side = -_dodge_side
	_dodge_seconds -= delta
	player.auto_jump = _stuck_seconds > 0.2 or player.is_swimming()
	player.auto_move = Vector2(_dodge_side, -0.3) if _dodge_seconds > 0.0 else Vector2(0, -1)


# The direction with the longest stretch of dry, walkable ground.
func _longest_walk() -> Vector3:
	var best: Vector3 = Vector3.FORWARD
	var best_length: float = 0.0
	for i: int in DIRECTIONS:
		var angle: float = TAU * i / DIRECTIONS
		var way: Vector3 = Vector3(cos(angle), 0, sin(angle))
		var length: float = 0.0
		var last: float = _start.y
		while length < _world.gen.half_size:
			var at: Vector3 = _start + way * (length + PATH_STEP_M)
			var height: float = _world.gen.height_at(at.x, at.z)
			if height < _world.gen.sea_level + 0.5 or absf(height - last) > STEEPEST_STEP_M:
				break
			last = height
			length += PATH_STEP_M
		if length > best_length:
			best_length = length
			best = way
	print("WALK TEST: heading out with %d m of dry ground ahead" % best_length)
	return best


func _finish() -> void:
	set_process(false)
	set_physics_process(false)
	var fps: float = _frames / (_seconds - 5.0)
	var walked: float = _start.distance_to(_world.player.position)
	var is_visible_run: bool = DisplayServer.get_name() != "headless"
	print("WALK TEST: %.1f minutes, %d m from the start" % [_seconds / 60.0, walked])
	print("WALK TEST: %.1f FPS on average, slowest frame %.0f ms, %d frames over %d ms" % [
		fps, _worst_ms, _slow_frames, SLOW_FRAME_MS,
	])
	print("WALK TEST: waited for ground %.1f%% of the time, %d falls through the ground" % [
		100.0 * _waiting / _ticks, _falls,
	])
	var passed: bool = _falls == 0 and walked > minutes * 60.0
	if is_visible_run:
		passed = passed and fps >= TARGET_FPS * 0.98 and _slow_frames == 0
	print("WALK TEST %s" % ("PASSED" if passed else "FAILED"))
	App.quit(0 if passed else 1)
