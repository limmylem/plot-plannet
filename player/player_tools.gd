class_name PlayerTools
extends Node3D
## What the player does with their hands: dig, chop and pick things up. It works
## out what they are looking at and asks the Host. Sits inside the camera, where
## it also shows the held item.

## Asked for something the host said no to. The reason is worth showing.
signal refused(reason: String)

## How close to the middle of the view something loose must be to pick it up.
const PICK_UP_WIDTH_M: float = 0.45
const REST_POSITION: Vector3 = Vector3(0.38, -0.42, -0.7)
const REST_ROTATION: Vector3 = Vector3(-0.35, 0.25, -0.15)
const SWING_SECONDS: float = 0.28

var player: Player

var _reach: float
var _use_wait: float = 0.0
var _held_id: String = ""
var _swing: float = 1.0
var _model: MeshInstance3D = MeshInstance3D.new()
var _light: OmniLight3D = OmniLight3D.new()


func _ready() -> void:
	_reach = player.world.state.gathering["reach_m"]
	_model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_model)
	_light.position = Vector3(0.4, 0.0, -0.6)
	_light.hide()
	add_child(_light)


func _process(delta: float) -> void:
	_show_held_item()
	_swing = minf(_swing + delta / SWING_SECONDS, 1.0)
	var push: float = sin(_swing * PI)
	_model.position = REST_POSITION + Vector3(-0.1, 0.05, -0.15) * push
	_model.rotation = REST_ROTATION + Vector3(-1.0, 0.0, 0.2) * push


func _physics_process(delta: float) -> void:
	_use_wait -= delta
	if not player.is_active or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	for i: int in int(player.world.state.gathering["quick_slots"]):
		if Input.is_action_just_pressed("slot_%d" % (i + 1)):
			player.world.host.request_select(GameWorld.LOCAL_PLAYER, i)
	if Input.is_action_pressed("use"):
		_report(use(), Input.is_action_just_pressed("use"))
	if Input.is_action_pressed("interact"):
		_report(pick_up(), Input.is_action_just_pressed("interact"))


## Digs or chops what the player is looking at. Returns "" if it worked.
func use() -> String:
	if _use_wait > 0.0:
		return Host.TOO_FAST
	var hit: Dictionary = look_hit()
	if hit.is_empty():
		return Host.TOO_FAR
	var host: Host = player.world.host
	var tree: Dictionary = Plants.tree_from_hit(hit)
	var reason: String = Host.NOT_POSSIBLE
	var wait: float = 0.0
	if not tree.is_empty():
		reason = host.request_chop(GameWorld.LOCAL_PLAYER, tree["chunk"], tree["id"])
		wait = player.world.state.gathering["chop_interval_s"]
	elif hit["collider"] == player.world.terrain:
		var kind: String = Items.tool_kind(_held_item())
		reason = host.request_dig(GameWorld.LOCAL_PLAYER, hit["position"])
		if reason.is_empty():
			wait = host.dig_interval(kind, hit["position"])
	if reason.is_empty():
		_use_wait = wait
		_swing = 0.0
	return reason


## Picks up the loose thing the player is looking at.
func pick_up() -> String:
	var target: Dictionary = pick_up_target()
	if target.is_empty():
		return Host.NOT_POSSIBLE
	var host: Host = player.world.host
	if target.has("drop"):
		return host.request_pick_drop(GameWorld.LOCAL_PLAYER, target["drop"])
	return host.request_pick_plant(GameWorld.LOCAL_PLAYER, target["chunk"], target["id"])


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


## What solid thing the player is looking at, if it's in reach.
func look_hit() -> Dictionary:
	return _ray(_reach)


## A free point this far in front of the player, or nearer if something is there.
func point_ahead(distance: float) -> Vector3:
	var hit: Dictionary = _ray(distance + Drops.SIZE_M)
	if not hit.is_empty():
		distance = player.eye_position().distance_to(hit["position"]) - Drops.SIZE_M
	return player.eye_position() - global_basis.z * maxf(distance, 0.0)


func _ray(distance: float) -> Dictionary:
	var from: Vector3 = player.eye_position()
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from, from - global_basis.z * distance, 1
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
	var light: Dictionary = {} if id.is_empty() else Items.items()[id].get("light", {})
	_light.visible = not light.is_empty()
	if _light.visible:
		_light.light_energy = light["energy"]
		_light.omni_range = light["range_m"]
		_light.light_color = Color.html(light["color"])


# While the button is held down, only the reasons worth reading are shown.
func _report(reason: String, is_new_press: bool) -> void:
	if reason.is_empty() or reason in [Host.TOO_FAST, Host.TOO_FAR, Host.NOT_POSSIBLE]:
		return
	if is_new_press or reason == Host.BACKPACK_FULL:
		refused.emit(reason)
