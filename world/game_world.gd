class_name GameWorld
extends Node3D
## One planet: its ground, water, plants and sky, plus the player. Shows what is
## in the WorldState, and saves it. The Host makes every change.

signal loaded
signal dug(center: Vector3, radius: float)
## Someone said something. Without a speaker, it's news from the game.
signal chat_said(speaker: String, text: String)

const VIEW_PATH: String = "res://data/world_view.json"
const SAVING_PATH: String = "res://data/saving.json"
## The person playing on this computer.
const LOCAL_PLAYER: String = "owner"
## Pressing Esc again within this time leaves even if saving failed.
const LEAVE_ANYWAY_SECONDS: float = 15.0
const GROUND_SHADER: Shader = preload("res://assets/shaders/ground.gdshader")
const WATER_SHADER: Shader = preload("res://assets/shaders/water.gdshader")
## How far below the feet to look for ground, in metres.
const GROUND_CHECK_DEPTHS: Array[float] = [0.4, 1.2, 2.2]
const PLAYER_SCENE: PackedScene = preload("res://player/player.tscn")

var gen: WorldGen
var state: WorldState
var rules: Rules
## Makes every change. On a friend's computer this is null, and requests go to
## the player who hosts the world.
var host: Host
var sync: WorldSync = WorldSync.new()
var player: Player
var build_tools: BuildTools = BuildTools.new()
var sky: WorldSky
var plants: Plants
var ores: OreMap
var drops: Drops
var builds: Builds = Builds.new()
var machines: MachineView = MachineView.new()
var site_view: SiteView = SiteView.new()
var oil_spots: OilSpots = OilSpots.new()
var borders: Borders = Borders.new()
var terrain: VoxelLodTerrain
var is_loaded: bool = false
var full_detail_m: float

var _view: Dictionary
var _push_speed: float
var _since_land_check: float = 0.0
var _blocked_slack: float
var _maps: WorldMaps
var _tool: VoxelTool
var _water: MeshInstance3D
var _ground_material: ShaderMaterial
var _autosave_seconds: float
var _since_save: float = 0.0
var _save_task: int = -1
var _save_worked: bool = true
var _failed_leave_ms: int = -1000000

@onready var _loading_screen: Control = %LoadingScreen
@onready var _loading_bar: ProgressBar = %LoadingBar
@onready var _underwater: ColorRect = %Underwater
@onready var _seed_label: Label = %SeedLabel
@onready var hud: Hud = %Hud
@onready var chat: Chat = %Chat
@onready var inventory_screen: InventoryScreen = %InventoryScreen
@onready var trade_screen: TradeScreen = %TradeScreen
@onready var plot_screen: PlotScreen = %PlotScreen
@onready var build_screen: BuildScreen = %BuildScreen
@onready var machine_screen: MachineScreen = %MachineScreen
@onready var creative_screen: CreativeScreen = %CreativeScreen
@onready var bench_screen: BenchScreen = %BenchScreen
@onready var print_screen: PrintScreen = %PrintScreen
@onready var paint_screen: PaintScreen = %PaintScreen


func _ready() -> void:
	state = App.world_state
	gen = WorldGen.new(state.world_seed)
	_autosave_seconds = float(DataFile.load_dict(SAVING_PATH)["autosave_minutes"]) * 60.0
	_view = DataFile.load_dict(VIEW_PATH)
	full_detail_m = _view["full_detail_m"]
	_seed_label.text = "World %d" % gen.world_seed
	hud.hide()
	_maps = WorldMaps.new(gen, _view["map_pixels"])
	_maps.start()
	while not _maps.is_done():
		_loading_bar.value = _maps.progress() * 0.7
		await get_tree().process_frame
	_maps.finish()

	_add_sky()
	_add_terrain()
	_add_water()
	plants = Plants.new()
	add_child(plants)
	plants.setup(gen, state, _view["plants"])
	rules = Rules.new(gen, state.gathering)
	if not Net.is_client():
		host = Host.new(self)
		state.player(LOCAL_PLAYER).name = Net.profile.name
		state.names = state.known_names()
	add_child(sync)
	sync.setup(self)
	_add_player()
	drops = Drops.new()
	add_child(drops)
	drops.setup(self)
	add_child(builds)
	builds.setup(self)
	builds.make_solid_near(player.position)
	add_child(machines)
	machines.setup(self)
	add_child(site_view)
	site_view.setup(self)
	add_child(oil_spots)
	oil_spots.setup(gen)
	for at: Transform3D in gen.posts:
		var post: TradingPost = TradingPost.new(gen.landmarks["trading_post"])
		post.transform = at
		add_child(post)
	add_child(borders)
	borders.setup(self)
	_push_speed = DataFile.load_dict(Market.DATA_PATH)["blocked_push_speed"]
	_blocked_slack = DataFile.load_dict(Market.DATA_PATH)["blocked_slack_m"]
	while process_mode != Node.PROCESS_MODE_DISABLED and not (
		is_ground_ready(player.position) and plants.is_loaded_near(player.position)
		and builds.is_shown()
	):
		_loading_bar.value = minf(_loading_bar.value + 0.002, 0.98)
		await get_tree().process_frame
	if process_mode == Node.PROCESS_MODE_DISABLED:
		return
	_loading_screen.hide()
	hud.setup(self)
	inventory_screen.setup(self)
	chat.setup(self)
	trade_screen.setup(self)
	plot_screen.setup(self)
	add_child(build_tools)
	build_tools.setup(self)
	build_screen.setup(self)
	machine_screen.setup(self)
	creative_screen.setup(self)
	bench_screen.setup(self)
	print_screen.setup(self)
	paint_screen.setup(self)
	is_loaded = true
	player.is_active = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if not App.world_notice.is_empty():
		hud.show_message(App.world_notice, 12.0)
	elif not state.player(LOCAL_PLAYER).has_used_free_plot:
		hud.show_message("Your first plot is free. Walk to a meadow you like and press P", 10.0)
	if host == null:
		Net.start_listening()
	elif App.is_open_to_friends:
		_let_friends_in()
	loaded.emit()


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_wait_for_save()
	if _maps != null and _maps.height_texture == null:
		_maps.finish()


## Stops the world so it can be removed. The terrain goes first, because it
## complains if it leaves the scene while its threads are still busy.
func close() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED
	if terrain != null:
		terrain.queue_free()


func _process(delta: float) -> void:
	if player == null:
		return
	if is_loaded:
		state.minutes += delta / 60.0
		_since_save += delta
		if _since_save > _autosave_seconds and not is_saving():
			save()
		_finish_save()
	state.market.pass_time(state.minutes)
	_since_land_check += delta
	if host != null and _since_land_check >= 1.0:
		_since_land_check = 0.0
		host.collect_rents()
		_free_stuck_players()
	borders.update_around(player.position, player.tools.is_holding_flag() or plot_screen.visible or build_tools.is_on)
	sky.clock.set_total(state.minutes)
	if host != null and is_loaded:
		host.machines.pass_time(delta)
		host.logic.pass_time(delta)
		host.belts.pass_time(delta)
		host.sites.pass_time(delta)
	oil_spots.update_around(player.position)
	if ores.show_around(player.position):
		_ground_material.set_shader_parameter("ore_count", ores.count)
	plants.update_around(player.position)
	var step: float = 8.0
	_water.position.x = snappedf(player.position.x, step)
	_water.position.z = snappedf(player.position.z, step)
	_underwater.visible = gen.is_water(player.eye_position())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		App.open_main_menu()


## Asks for something to be done. The host's answer comes straight back: "" if it
## worked, or why not. On a friend's computer it's always "", and a refusal
## arrives a moment later through answer().
func ask(action: String, args: Array) -> String:
	if host != null:
		return host.handle(LOCAL_PLAYER, action, args)
	Net.ask(action, args)
	return ""


## Shows the player why something didn't work, if it's worth reading.
func answer(reason: String) -> void:
	if not reason in ["", Host.TOO_FAST, Host.TOO_FAR, Host.NOT_POSSIBLE]:
		hud.show_message(reason)


func _let_friends_in() -> void:
	var problem: String = Net.start_hosting(self)
	if not problem.is_empty():
		hud.show_message(problem, 12.0)
		return
	var addresses: PackedStringArray = Net.local_addresses()
	chat.add_line("", "Friends can join this world.")
	if not addresses.is_empty():
		chat.add_line("", "On your network, the address is %s" % " or ".join(addresses))


## Starts saving. The copy is taken now, all at once, and the slow part of
## writing it to disk happens on another thread.
func save() -> void:
	if App.world_folder.is_empty() or not is_loaded:
		return
	_wait_for_save()
	_since_save = 0.0
	_remember_player()
	# The rough far-away ground isn't needed for a correct save, only for looks,
	# so it can arrive in time for the next one.
	terrain.save_modified_blocks()
	var parts: Dictionary[String, Dictionary] = state.snapshot(gen.chunk_size)
	var info: Dictionary = {"seed": str(state.world_seed)}
	var store: SaveStore = Worlds.store_for(App.world_folder)
	_save_task = WorkerThreadPool.add_task(
		func() -> void: _save_worked = store.write(WorldState.encode(parts), info)
	)


## The plan asks for a save before any large purchase. It runs in the background,
## and is skipped if one is already on its way.
func save_before_purchase() -> void:
	if not is_saving():
		save()


func is_saving() -> bool:
	return _save_task >= 0


## Saves before leaving. Returns false if it didn't work and the player should
## get another chance.
func save_before_leaving() -> bool:
	if App.world_folder.is_empty() or not is_loaded:
		return true
	if host != null:
		# Or they'd start inside of what they sat in.
		for rider: String in host.rigs.riders.keys():
			host.rigs.leave(rider)
	save()
	_wait_for_save()
	if _save_worked or Time.get_ticks_msec() - _failed_leave_ms < LEAVE_ANYWAY_SECONDS * 1000.0:
		return true
	_failed_leave_ms = Time.get_ticks_msec()
	hud.show_message(
		"Your world couldn't be saved. Check that your disk has space.\n"
		+ "Leave again now to go without saving.", LEAVE_ANYWAY_SECONDS
	)
	return false


## How fast a player is being pushed off a plot they're blocked from.
func push_out(at: Vector3) -> Vector3:
	return state.land.way_out(state.my_id, at, gen.chunk_size).limit_length() * _push_speed


func _free_stuck_players() -> void:
	var now: float = Time.get_ticks_msec() / 1000.0
	var goal: Vector3 = host.way_out_when_stuck(LOCAL_PLAYER, now)
	if goal != Vector3.INF:
		host.rigs.leave(LOCAL_PLAYER)
		player.position = goal
	for number: int in Net.peers:
		if Net.peers[number].is_joined:
			goal = host.way_out_when_stuck(Net.peers[number].player_id, now)
			if goal != Vector3.INF:
				host.rigs.leave(Net.peers[number].player_id)
				Net.put(number, goal)


## Puts a player somewhere else. The ground there loads before they fall.
func put_player(player_id: String, at: Vector3) -> void:
	if player_id == LOCAL_PLAYER:
		player.position = at
		player.velocity = Vector3.ZERO
	for number: int in Net.peers:
		if Net.peers[number].is_joined and Net.peers[number].player_id == player_id:
			Net.put(number, at)


## False if this step takes a blocked player deeper into a plot. Being a little
## inside is fine, because the push takes a moment.
func may_step(player_id: String, from: Vector3, to: Vector3) -> bool:
	var depth: float = state.land.way_out(player_id, to, gen.chunk_size).length()
	if depth <= _blocked_slack:
		return true
	return depth <= state.land.way_out(player_id, from, gen.chunk_size).length() + 0.01


## Whose land this is, in a few words.
func describe_plot(chunk: Vector2i) -> String:
	if gen.is_landmark(chunk):
		return "Trading post"
	var owner_id: String = state.land.owner_of(chunk)
	if owner_id.is_empty():
		return "Wild land"
	if owner_id == state.my_id:
		return "Your plot"
	return "%s's plot" % state.names.get(owner_id, "Someone")


## Where a player's eyes are, as far as the host knows.
func eye_of(player_id: String) -> Vector3:
	if player_id == LOCAL_PLAYER:
		return player.eye_position()
	var other: RemotePlayer = sync.other(player_id)
	var height: float = player.eye_height(other != null and other.is_crouched)
	return state.player(player_id).position + Vector3.UP * height


## Where something lands when a player drops it: just in front of them.
func drop_point(player_id: String) -> Vector3:
	# Never twice the same place, or things would land inside each other.
	var nudge: Vector3 = Vector3(randf_range(-0.12, 0.12), 0.0, randf_range(-0.12, 0.12))
	var saved: PlayerState = state.player(player_id)
	if player_id == LOCAL_PLAYER:
		_remember_player()
	var way: Vector3 = Basis.from_euler(Vector3(saved.pitch, saved.yaw, 0.0)) * Vector3.FORWARD
	return player.tools.point_ahead(eye_of(player_id), way, 1.2) + nudge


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
			query.collision_mask = 1
			if player != null:
				query.exclude = [player.get_rid()]
			return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()
	return true


## Metres to the ground, below zero inside it. Only good close to the surface.
func ground_distance(at: Vector3) -> float:
	return _tool.get_voxel_f_interpolated(at)


## Why this player may not build everywhere in this box, or "".
func why_not_build_at(box: AABB) -> String:
	for x: float in [box.position.x, box.end.x]:
		for z: float in [box.position.z, box.end.z]:
			if gen.is_near_post(x, z):
				return Host.TRADERS_LAND
			if state.land.level_of(state.my_id, gen.chunk_at(Vector3(x, 0, z))) < Land.Level.BUILDER:
				return Host.NOT_ALLOWED
	return ""


## True if any player would be inside one of these parts.
func is_someone_in(parts: Array) -> bool:
	var height: float = player.eye_height(false)
	var radius: float = player.radius()
	if builds.is_in_the_way(parts, player.position, height, radius):
		return true
	for other: RemotePlayer in sync.others():
		if builds.is_in_the_way(parts, other.position, height, radius):
			return true
	return false


## True if there is solid ground at this exact point.
func is_solid(at: Vector3) -> bool:
	return _tool.get_voxel_f_interpolated(at) < 0.0


## True if a player standing here would be inside solid ground. Only certain
## where the ground is loaded.
func is_inside_ground(at: Vector3) -> bool:
	if not at.is_finite() or not is_ground_editable(at, 3.0):
		return false
	return _tool.get_voxel_f_interpolated(at + Vector3.UP * 0.8) < -0.4


## True if the real ground here is loaded, so it can be dug.
func is_ground_editable(center: Vector3, margin: float) -> bool:
	return _tool.is_area_editable(
		AABB(center - Vector3.ONE * margin, Vector3.ONE * margin * 2.0)
	)


## A copy of a cube of ground, starting at this corner.
func copy_ground(corner: Vector3i, size: int) -> VoxelBuffer:
	var buffer: VoxelBuffer = VoxelBuffer.new()
	buffer.create(size, size, size)
	_tool.copy(corner, buffer, 1 << VoxelBuffer.CHANNEL_SDF)
	return buffer


## Takes a ball out of the ground. Only for the Host, and for WorldSync when the
## host says it happened.
func remove_scoop(center: Vector3, radius: float) -> void:
	_tool.mode = VoxelTool.MODE_REMOVE
	_tool.do_sphere(center, radius)
	var margin: float = radius + 3.0
	state.terrain.record(
		_tool, AABB(center - Vector3.ONE * margin, Vector3.ONE * margin * 2.0)
	)
	drops.wake_near(center, radius + 2.0)
	builds.loose.wake_near(center, radius)
	dug.emit(center, radius)


func _remember_player() -> void:
	var saved: PlayerState = state.player(LOCAL_PLAYER)
	saved.position = player.position
	saved.yaw = player.rotation.y
	saved.pitch = player.pitch
	saved.has_position = true


func _wait_for_save() -> void:
	if is_saving():
		WorkerThreadPool.wait_for_task_completion(_save_task)
		_save_task = -1


func _finish_save() -> void:
	if is_saving() and WorkerThreadPool.is_task_completed(_save_task):
		_wait_for_save()
		if not _save_worked:
			hud.show_message("Your world couldn't be saved. Check that your disk has space.", 15.0)


func _add_sky() -> void:
	sky = WorldSky.new()
	add_child(sky)
	sky.setup(DataFile.load_dict(WorldState.TIME_PATH))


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
	ores = OreMap.new(gen)
	material.set_shader_parameter("ore_map", ores.texture)
	material.set_shader_parameter("ore_wobble", gen.ores["shape_wobble"])
	material.set_shader_parameter("ore_view", _view["ore_view_m"])
	_ground_material = material
	for color: String in ["soil_color", "rock_color", "snow_color"]:
		material.set_shader_parameter(color, Color.html(_view[color]))

	terrain = VoxelLodTerrain.new()
	terrain.generator = TerrainGraph.build(gen)
	terrain.mesher = VoxelMesherTransvoxel.new()
	terrain.stream = state.terrain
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
	var saved: PlayerState = state.player(LOCAL_PLAYER)
	player.position = saved.position if saved.has_position else gen.find_start() + Vector3.UP * 0.5
	player.rotation.y = saved.yaw
	add_child(player)
	player.pitch = saved.pitch
	var viewer: VoxelViewer = VoxelViewer.new()
	viewer.view_distance = _view["view_distance_m"]
	player.add_child(viewer)
