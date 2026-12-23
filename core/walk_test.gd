class_name WalkTest
extends Node
## Walks the player across the world and reports the frame rate, slow frames and
## any fall through the ground. It goes straight until a cliff, a cave mouth or
## the sea ends the way, then turns towards new ground. Run it with:
## "Plot Planet" -- --walk-test (10 minutes), or --walk-test=2 (2 minutes).

const DIRECTIONS: int = 128
const DIRECTIONS_PER_FRAME: int = 2
## Never turn back within this angle of the way just walked.
const BACK_ANGLE: float = PI / 3.0
const PATH_STEP_M: float = 4.0
const STEEPEST_STEP_M: float = 3.0
const CAVE_MARGIN_M: float = 1.5
## Dodging trees costs some time, but less progress than this means it got stuck.
const LEAST_PROGRESS: float = 0.7
const STUCK_SPEED: float = 1.0
const SLOW_FRAME_MS: float = 50.0
const TARGET_FPS: float = 60.0

var minutes: float = 10.0

var _world: GameWorld
var _way: Vector3
var _start: Vector3
var _leg_length: float = 0.0
var _walked: float = 0.0
var _legs: int = 0
var _is_choosing: bool = false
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
	await _start_leg()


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
	if _is_choosing:
		player.auto_move = Vector2.ZERO
		return
	_steer(player, delta)
	if _leg_distance() > _leg_length - PATH_STEP_M:
		_walked += _leg_distance()
		_start_leg()


func _leg_distance() -> float:
	return (_world.player.position - _start).dot(_way)


# Straight ahead, stepping sideways round trees and jumping up ledges.
func _steer(player: Player, delta: float) -> void:
	var speed: float = Vector2(player.velocity.x, player.velocity.z).length()
	_stuck_seconds = _stuck_seconds + delta if speed < STUCK_SPEED else 0.0
	if _stuck_seconds > 0.4 and _dodge_seconds <= 0.0:
		_dodge_seconds = 0.8
		_dodge_side = -_dodge_side
	_dodge_seconds -= delta
	player.auto_jump = _stuck_seconds > 0.2 or player.is_swimming()
	if _dodge_seconds > 0.0:
		player.auto_move = Vector2(_dodge_side, -0.3)
	else:
		# Drift back to the line after a dodge.
		var side: float = (player.position - _start).dot(player.basis.x)
		player.auto_move = Vector2(clampf(-side * 0.2, -0.5, 0.5), -1)


# Turns towards the longest stretch of dry, walkable ground with no cave mouths.
# Spread over many frames, so that choosing doesn't show up as a slow frame.
func _start_leg() -> void:
	_is_choosing = true
	var from: Vector3 = _world.player.position
	var best: Vector3 = -_way
	var best_length: float = 0.0
	for i: int in DIRECTIONS:
		if i % DIRECTIONS_PER_FRAME == 0:
			await get_tree().process_frame
		var way: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, TAU * i / DIRECTIONS)
		if _way != Vector3.ZERO and way.angle_to(-_way) < BACK_ANGLE:
			continue
		var length: float = _clear_length(from, way)
		if length > best_length:
			best_length = length
			best = way
	_start = from
	_way = best
	_leg_length = best_length
	_legs += 1
	_world.player.look_toward(_world.player.eye_position() + _way)
	_is_choosing = false


func _clear_length(from: Vector3, way: Vector3) -> float:
	var gen: WorldGen = _world.gen
	var length: float = 0.0
	var last: float = gen.height_at(from.x, from.z)
	while length < gen.size:
		var at: Vector3 = from + way * (length + PATH_STEP_M)
		at.y = gen.height_at(at.x, at.z)
		if at.y < gen.sea_level + 0.5 or absf(at.y - last) > STEEPEST_STEP_M:
			break
		if gen.cave_distance(at, at.y) < CAVE_MARGIN_M:
			break
		last = at.y
		length += PATH_STEP_M
	return length


func _walk_speed() -> float:
	return DataFile.load_dict(Player.DATA_PATH)["walk_speed"]


func _finish() -> void:
	set_process(false)
	set_physics_process(false)
	var fps: float = _frames / (_seconds - 5.0)
	var walked: float = _walked + _leg_distance()
	var is_visible_run: bool = DisplayServer.get_name() != "headless"
	var passed: bool = _falls == 0 and walked > _seconds * _walk_speed() * LEAST_PROGRESS
	if is_visible_run:
		passed = passed and fps >= TARGET_FPS * 0.98 and _slow_frames == 0
	var report: String = "\n".join([
		"WALK TEST: %.1f minutes, %d m walked in %d straight legs" % [_seconds / 60.0, walked, _legs],
		"WALK TEST: %.1f FPS on average, slowest frame %.0f ms, %d frames over %d ms" % [
			fps, _worst_ms, _slow_frames, SLOW_FRAME_MS,
		],
		"WALK TEST: waited for ground %.1f%% of the time, %d falls through the ground" % [
			100.0 * _waiting / _ticks, _falls,
		],
		"WALK TEST %s" % ("PASSED" if passed else "FAILED"),
	])
	print(report)
	# An exported game has no text window, so show the result too.
	if is_visible_run:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		OS.alert(report, "Walk test")
	App.quit(0 if passed else 1)
