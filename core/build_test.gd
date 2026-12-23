class_name BuildTest
extends Node
## Fills a chunk with 4,000 parts of every shape, looks at them from all around
## and reports the frame rate. Run it with: "Plot Planet" -- --build-test

const SECONDS: float = 30.0
const TARGET_FPS: float = 60.0

var _world: GameWorld
var _middle: Vector3
var _seconds: float = -3.0
var _frames: int = 0
var _worst_ms: float = 0.0


## A town of small houses: walls, floors, roofs, pillars and decoration.
static func town(world: GameWorld, middle: Vector3, count: int) -> Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1
	var shapes: Array = Parts.shapes().keys().filter(
		func(id: String) -> bool: return not Parts.is_drawn(id)
	)
	var palette: Array = Parts.rules()["palette"]
	var finishes: Array = Parts.rules()["finishes"].keys()
	var parts: Array = []
	for i: int in count:
		var shape: String = shapes[i % shapes.size()]
		var part: Dictionary = {
			"id": world.state.builds.new_id(), "shape": shape, "mat": ["wood", "stone", "copper"][i % 3],
			"size": Vector3(rng.randi_range(1, 8), rng.randi_range(1, 8), rng.randi_range(1, 8)) * 0.25,
			"rot": Quaternion(Vector3.UP, TAU * rng.randi_range(0, 23) / 24.0),
			"color": Color.html(palette[rng.randi() % palette.size()]).to_rgba32() >> 8,
			"finish": finishes[rng.randi() % finishes.size()],
		}
		var at: Vector3 = middle + Vector3(rng.randf_range(-29, 29), 0, rng.randf_range(-29, 29))
		at.y = world.gen.height_at(at.x, at.z) + rng.randf_range(0.0, 8.0)
		part["pos"] = at
		part["cost"] = Parts.cost_of(part)
		parts.append(part)
	return parts


func _ready() -> void:
	App.open_world(App.SMOKE_SEED)
	await get_tree().create_timer(0.5).timeout
	_world = get_tree().current_scene
	if not _world.is_loaded:
		await _world.loaded
	_world.hud.hide()
	_middle = _world.gen.find_start()
	_world.state.builds.change([], town(_world, _middle, Parts.rules()["parts_per_chunk"]))
	while not _world.builds.is_shown():
		await get_tree().process_frame
	_world.player.is_active = false
	_seconds = -2.0
	_world.player.tree_exiting.connect(func() -> void: set_process(false))


func _process(delta: float) -> void:
	if _world == null or _world.player == null or _world.player.is_active or not _world.is_loaded:
		return
	_seconds += delta
	var angle: float = TAU * _seconds / SECONDS
	_world.player.position = _middle + Vector3(cos(angle) * 34.0, 9.0, sin(angle) * 34.0)
	_world.player.look_toward(_middle + Vector3.UP * 3.0)
	if _seconds < 0.0:
		return
	_frames += 1
	_worst_ms = maxf(_worst_ms, delta * 1000.0)
	if _seconds >= SECONDS:
		set_process(false)
		_finish()


func _finish() -> void:
	var fps: float = _frames / _seconds
	var is_visible_run: bool = DisplayServer.get_name() != "headless"
	var passed: bool = fps >= TARGET_FPS * 0.98 or not is_visible_run
	var report: String = "\n".join([
		"BUILD TEST: %d parts in one chunk" % _world.state.builds.parts.size(),
		"BUILD TEST: %.1f FPS on average, slowest frame %.0f ms" % [fps, _worst_ms],
		"BUILD TEST: %d triangles drawn" % RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME
		),
		"BUILD TEST %s" % ("PASSED" if passed else "FAILED"),
	])
	print(report)
	if is_visible_run:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		OS.alert(report, "Build test")
	App.quit(0 if passed else 1)
