class_name GameWorld
extends Node3D
## One planet: its ground, water, trees and sky, plus the player.
## Runs as the host, so it decides whether a request to dig is allowed.

signal loaded

const VIEW_PATH: String = "res://data/world_view.json"
const TIME_PATH: String = "res://data/time.json"
const GROUND_SHADER: Shader = preload("res://assets/shaders/ground.gdshader")
const WATER_SHADER: Shader = preload("res://assets/shaders/water.gdshader")
## How far below the feet to look for ground, in metres.
const GROUND_CHECK_DEPTHS: Array[float] = [0.4, 1.2, 2.2]
const PLAYER_SCENE: PackedScene = preload("res://player/player.tscn")

var gen: WorldGen
var player: Player
var sky: WorldSky
var forest: Forest
var terrain: VoxelLodTerrain
var is_loaded: bool = false

var _view: Dictionary
var _maps: WorldMaps
var _tool: VoxelTool
var _water: MeshInstance3D
var _last_dig_ms: int = -1000000

@onready var _loading_screen: Control = %LoadingScreen
@onready var _loading_bar: ProgressBar = %LoadingBar
@onready var _underwater: ColorRect = %Underwater
@onready var _seed_label: Label = %SeedLabel
@onready var _crosshair: Control = %Crosshair


func _ready() -> void:
	gen = WorldGen.new(App.world_seed)
	_view = DataFile.load_dict(VIEW_PATH)
	_seed_label.text = "World %d" % gen.world_seed
	_crosshair.hide()
	_maps = WorldMaps.new(gen, _view["map_pixels"])
	_maps.start()
	while not _maps.is_done():
		_loading_bar.value = _maps.progress() * 0.7
		await get_tree().process_frame
	_maps.finish()

	_add_sky()
	_add_terrain()
	_add_water()
	forest = Forest.new()
	add_child(forest)
	forest.setup(gen, _view["trees"])
	_add_player()
	while process_mode != Node.PROCESS_MODE_DISABLED and not (
		is_ground_ready(player.position) and forest.is_loaded_near(player.position)
	):
		_loading_bar.value = minf(_loading_bar.value + 0.002, 0.98)
		await get_tree().process_frame
	if process_mode == Node.PROCESS_MODE_DISABLED:
		return
	_loading_screen.hide()
	_crosshair.show()
	is_loaded = true
	player.is_active = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	loaded.emit()


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _maps != null and _maps.height_texture == null:
		_maps.finish()


## Stops the world so it can be removed. The terrain goes first, because it
## complains if it leaves the scene while its threads are still busy.
func close() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED
	if terrain != null:
		terrain.queue_free()


func _process(_delta: float) -> void:
	if player == null:
		return
	forest.update_around(player.position)
	var step: float = 8.0
	_water.position.x = snappedf(player.position.x, step)
	_water.position.z = snappedf(player.position.z, step)
	_underwater.visible = gen.is_water(player.eye_position())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		App.open_main_menu()


## False while there should be ground just below here but it can't be stood on
## yet. The add-on's own is_area_meshed says yes far too early, so this looks for
## the real collision.
func is_ground_ready(at: Vector3) -> bool:
	if not _tool.is_area_editable(AABB(at - Vector3(1, 4, 1), Vector3(2, 6, 2))):
		return false
	for depth: float in GROUND_CHECK_DEPTHS:
		var below: Vector3 = at + Vector3.DOWN * depth
		if is_solid(below):
			var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				at + Vector3.UP * 0.3, below + Vector3.DOWN
			)
			if player != null:
				query.exclude = [player.get_rid()]
			return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()
	return true


## True if there is solid ground at this exact point.
func is_solid(at: Vector3) -> bool:
	return _tool.get_voxel_f_interpolated(at) < 0.0


## A player asks to dig a hole. The host checks the request and says yes or no.
func request_dig(digger: Player, center: Vector3) -> bool:
	if not center.is_finite() or not gen.is_inside(center.x, center.z):
		return false
	# A little extra reach allows for movement since the player clicked.
	if digger.eye_position().distance_to(center) > digger.dig_reach + 0.5:
		return false
	if center.y - digger.dig_radius <= gen.bedrock + 1.0:
		return false
	var now: int = Time.get_ticks_msec()
	if now - _last_dig_ms < digger.dig_interval * 1000.0 * 0.9:
		return false
	var margin: float = digger.dig_radius + 2.0
	if not _tool.is_area_editable(AABB(center - Vector3.ONE * margin, Vector3.ONE * margin * 2.0)):
		return false
	_last_dig_ms = now
	_tool.mode = VoxelTool.MODE_REMOVE
	_tool.do_sphere(center, digger.dig_radius)
	return true


func _add_sky() -> void:
	sky = WorldSky.new()
	add_child(sky)
	sky.setup(DataFile.load_dict(TIME_PATH))


func _add_terrain() -> void:
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = GROUND_SHADER
	material.set_shader_parameter("height_map", _maps.height_texture)
	material.set_shader_parameter("color_map", _maps.color_texture)
	material.set_shader_parameter("map_size", float(gen.size))
	material.set_shader_parameter("blend_m", gen.planet["border_blend_m"])
	material.set_shader_parameter("soil_depth", _view["soil_depth_m"])
	material.set_shader_parameter("rock_depth", _view["rock_depth_m"])
	material.set_shader_parameter("snow_line", _view["snow_line_m"])
	material.set_shader_parameter("cliff_slope", _view["cliff_slope"])
	for color: String in ["soil_color", "rock_color", "snow_color"]:
		material.set_shader_parameter(color, Color.html(_view[color]))

	terrain = VoxelLodTerrain.new()
	terrain.generator = TerrainGraph.build(gen)
	terrain.mesher = VoxelMesherTransvoxel.new()
	# Keeps dug ground while the player is far away. Milestone 2 saves it to disk.
	terrain.stream = VoxelStreamMemory.new()
	terrain.material = material
	terrain.streaming_system = VoxelLodTerrain.STREAMING_SYSTEM_CLIPBOX
	terrain.threaded_update_enabled = true
	terrain.mesh_block_size = _view["mesh_block_m"]
	terrain.lod_count = _view["lod_count"]
	terrain.lod_distance = _view["full_detail_m"]
	terrain.view_distance = _view["view_distance_m"]
	# Only full-detail ground is solid, so nobody stands on a rough far-away shape.
	terrain.collision_lod_count = 1
	terrain.voxel_bounds = AABB(
		Vector3(-gen.half_size, gen.bedrock, -gen.half_size),
		Vector3(gen.size, gen.planet["sky_limit_m"] - gen.bedrock, gen.size)
	)
	add_child(terrain)
	_tool = terrain.get_voxel_tool()
	_tool.channel = VoxelBuffer.CHANNEL_SDF


func _add_water() -> void:
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = WATER_SHADER
	material.set_shader_parameter("height_map", _maps.height_texture)
	material.set_shader_parameter("map_size", float(gen.size))
	material.set_shader_parameter("sea_level", gen.sea_level)
	material.set_shader_parameter("water_color", Color.html(_view["water_color"]))
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2.ONE * float(_view["view_distance_m"]) * 3.0
	plane.subdivide_width = 96
	plane.subdivide_depth = 96
	plane.material = material
	_water = MeshInstance3D.new()
	_water.mesh = plane
	_water.position.y = gen.sea_level
	_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_water)


func _add_player() -> void:
	player = PLAYER_SCENE.instantiate()
	player.world = self
	player.position = gen.find_start() + Vector3.UP * 0.5
	add_child(player)
	var viewer: VoxelViewer = VoxelViewer.new()
	viewer.view_distance = _view["view_distance_m"]
	player.add_child(viewer)
