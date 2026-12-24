class_name PlayerTools
extends Node3D
## What the player does with their hands: dig, chop and pick things up. It works
## out what they are looking at and asks the Host. Sits inside the camera, where
## it also shows the held item.

## How close to the middle of the view something loose must be to pick it up.
const PICK_UP_WIDTH_M: float = 0.45
const REST_POSITION: Vector3 = Vector3(0.38, -0.42, -0.7)
const REST_ROTATION: Vector3 = Vector3(-0.35, 0.25, -0.15)
const SWING_SECONDS: float = 0.28

var player: Player

var _reach: float
var _trade_reach: float
var _use_wait: float = 0.0
var _pick_wait: float = 0.0
var _crank_wait: float = 0.0
var _held_id: String = ""
var _swing: float = 1.0
var _model: MeshInstance3D = MeshInstance3D.new()
var _light: OmniLight3D = OmniLight3D.new()


func _ready() -> void:
	_reach = player.world.state.gathering["reach_m"]
	# Longer than an arm, so that looking at the trader over the counter works.
	_trade_reach = player.world.gen.landmarks["trading_post"]["look_within_m"]
	_model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_model)
	_light.position = Vector3(0.4, 0.0, -0.6)
	_light.hide()
	add_child(_light)


func _process(delta: float) -> void:
	_show_held_item()
	visible = not player.world.build_tools.is_on
	_swing = minf(_swing + delta / SWING_SECONDS, 1.0)
	var push: float = sin(_swing * PI)
	_model.position = REST_POSITION + Vector3(-0.1, 0.05, -0.15) * push
	_model.rotation = REST_ROTATION + Vector3(-1.0, 0.0, 0.2) * push


func _physics_process(delta: float) -> void:
	_use_wait -= delta
	_pick_wait -= delta
	_crank_wait -= delta
	if not player.is_active or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if player.seat > 0:
		if Input.is_action_just_pressed("interact"):
			_use_seated()
		return
	if Input.is_action_just_pressed("interact") and pick_up_target().is_empty():
		var machine: int = looked_at_machine()
		if machine > 0:
			var device: Device = player.world.state.builds.devices.get(machine)
			if device != null and device.kind() == "bench":
				player.world.bench_screen.use(machine)
			else:
				player.world.machine_screen.use(machine, Input.is_action_pressed("sprint"))
			return
		if site_in_view() > 0:
			var action: String = "take_down" if Input.is_action_pressed("sprint") else "supply"
			player.world.answer(player.world.ask(action, [site_in_view()]))
			return
	if Input.is_action_pressed("interact") and _crank_wait <= 0.0:
		_wind_up()
	if player.world.build_tools.is_on:
		return
	for i: int in int(player.world.state.gathering["quick_slots"]):
		if Input.is_action_just_pressed("slot_%d" % (i + 1)):
			player.world.ask("select", [i])
	if Input.is_action_pressed("use"):
		if Device.is_device(_held_item()):
			if Input.is_action_just_pressed("use"):
				player.world.build_tools.place_machine(_held_item())
			return
		if is_holding_flag():
			player.world.plot_screen.set_open(true)
			return
		_report(use(), Input.is_action_just_pressed("use"))
	if Input.is_action_just_pressed("interact") and is_looking_at_post():
		player.world.trade_screen.set_open(true)
		return
	if Input.is_action_pressed("interact"):
		_report(pick_up(), Input.is_action_just_pressed("interact"))


# From a seat, E uses what can be reached. Anything else means getting up.
func _use_seated() -> void:
	var device: Device = player.world.state.builds.devices.get(looked_at_machine())
	if device != null and device.kind() in ["lever", "button", "door", "lamp"]:
		player.world.machine_screen.use(device.id, false)
	else:
		player.world.ask("get_up", [])


## The blueprint being built that the player is looking at, or 0.
func site_in_view() -> int:
	var reach: float = ItemDesign.rules()["sites"]["reach_m"]
	return player.world.site_view.site_in_view(player.eye_position(), -global_basis.z, reach)


## The id of the machine the player is looking at, or 0.
func looked_at_machine() -> int:
	var part: Dictionary = player.world.builds.part_from_hit(look_hit())
	return part["id"] if Parts.is_device(part) else 0


# A crank keeps being wound while E is held.
func _wind_up() -> void:
	var id: int = looked_at_machine()
	var device: Device = player.world.state.builds.devices.get(id)
	if device != null and device.kind() == "crank":
		_crank_wait = Device.rules()["crank_turn_s"]
		player.world.ask("switch", [id])


func is_holding_flag() -> bool:
	return _held_item() == "claim_flag"


## Digs or chops what the player is looking at. Returns "" if it worked.
func use() -> String:
	if _use_wait > 0.0:
		return Host.TOO_FAST
	var hit: Dictionary = look_hit()
	var world: GameWorld = player.world
	var info: Dictionary = Items.items().get(_held_item(), {})
	if info.has("damage") and Plants.tree_from_hit(hit).is_empty():
		# Nothing to hit, but it still swings.
		_use_wait = info["swing_s"]
		_swing = 0.0
		return Host.NOT_POSSIBLE
	if hit.is_empty():
		return Host.TOO_FAR
	var tree: Dictionary = Plants.tree_from_hit(hit)
	var reason: String = Host.NOT_POSSIBLE
	var wait: float = 0.0
	if not tree.is_empty():
		reason = world.ask("chop", [tree["chunk"], tree["id"]])
		wait = Items.swing_of(_held_item(), world.state.gathering["chop_interval_s"])
	elif hit["collider"] == world.terrain:
		var kind: String = Items.tool_kind(_held_item())
		if not world.rules.can_dig_with(kind) and not world.state.is_creative:
			return Host.NEEDS_DIGGER
		wait = world.rules.dig_interval(_held_item(), hit["position"])
		reason = world.ask("dig", [hit["position"]])
	if reason.is_empty():
		_use_wait = wait
		_swing = 0.0
	return reason


## Picks up the loose thing the player is looking at.
func pick_up() -> String:
	if _pick_wait > 0.0:
		return Host.TOO_FAST
	var target: Dictionary = pick_up_target()
	if target.is_empty():
		return Host.NOT_POSSIBLE
	_pick_wait = player.world.state.gathering["pick_up_interval_s"]
	if target.has("drop"):
		return player.world.ask("pick_drop", [target["drop"]])
	return player.world.ask("pick_plant", [target["chunk"], target["id"]])


## The loose thing nearest to the middle of the view: {"name"} with either
## {"drop"} or {"chunk", "id"}. Returns {} if there isn't one in reach.
func pick_up_target() -> Dictionary:
	var world: GameWorld = player.world
	var eye: Vector3 = player.eye_position()
	var way: Vector3 = -global_basis.z
	var hit: Dictionary = look_hit()
	var reach: float = _reach
	if not hit.is_empty():
		reach = eye.distance_to(hit["position"]) + PICK_UP_WIDTH_M
	var best: Dictionary = {}
	var best_width: float = PICK_UP_WIDTH_M
	var chunks: Dictionary[Vector2i, bool] = {}
	for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
		chunks[world.gen.chunk_at(eye + Vector3(corner.x, 0.0, corner.y) * _reach)] = true
	for chunk: Vector2i in chunks:
		for plant: WorldGen.Plant in world.plants.standing_in(chunk):
			if plant.is_tree:
				continue
			var middle: Vector3 = plant.transform.origin + Vector3.UP * 0.15
			var width: float = _distance_from_view(eye, way, middle, reach)
			if width < best_width:
				best_width = width
				var name_text: String = world.gen.loose["types"][plant.type]["name"]
				best = {"chunk": chunk, "id": plant.id, "name": name_text}
	for number: int in world.state.drops:
		var drop: Dictionary = world.state.drops[number]
		var width: float = _distance_from_view(eye, way, drop["position"], reach)
		if width < best_width:
			best_width = width
			best = {"drop": number, "name": "%s × %d" % [Items.name_of(drop["id"]), drop["count"]]}
	return best


## True if the trader's building is in front of the player and close enough.
func is_looking_at_post() -> bool:
	var hit: Dictionary = ray(player.eye_position(), -global_basis.z, _trade_reach)
	return not hit.is_empty() and hit["collider"] is TradingPost


## What solid thing the player is looking at, if it's in reach.
func look_hit() -> Dictionary:
	return ray(player.eye_position(), -global_basis.z, _reach)


## A free point this far from someone's eyes, or nearer if something is there.
func point_ahead(eye: Vector3, way: Vector3, distance: float) -> Vector3:
	var hit: Dictionary = ray(eye, way, distance + Drops.SIZE_M)
	if not hit.is_empty():
		distance = eye.distance_to(hit["position"]) - Drops.SIZE_M
	return eye + way * maxf(distance, 0.0)


## What solid thing is this way, within this many metres.
func ray(from: Vector3, way: Vector3, distance: float) -> Dictionary:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from, from + way * distance, 1
	)
	query.exclude = [player.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_ray(query)


# How far a point is from the middle of the view, or INF if it's out of reach.
func _distance_from_view(eye: Vector3, way: Vector3, point: Vector3, reach: float) -> float:
	var ahead: float = (point - eye).dot(way)
	if ahead < 0.0 or eye.distance_to(point) > minf(reach, _reach):
		return INF
	return (eye + way * ahead).distance_to(point)


func _held_item() -> String:
	return player.world.state.player(GameWorld.LOCAL_PLAYER).held_item()


func _show_held_item() -> void:
	var id: String = _held_item()
	if id == _held_id:
		return
	_held_id = id
	_model.mesh = null if id.is_empty() else Drops.mesh_for(id)
	set_light(_light, id)


## Turns a light on if this item gives light, and off if it doesn't.
static func set_light(lamp: OmniLight3D, id: String) -> void:
	var light: Dictionary = {} if id.is_empty() else Items.items()[id].get("light", {})
	lamp.visible = not light.is_empty()
	if lamp.visible:
		lamp.light_energy = light["energy"]
		lamp.omni_range = light["range_m"]
		lamp.light_color = Color.html(light["color"])


# While the button is held down, only the reasons worth reading are shown.
func _report(reason: String, is_new_press: bool) -> void:
	if is_new_press or reason == Host.BACKPACK_FULL:
		player.world.answer(reason)
