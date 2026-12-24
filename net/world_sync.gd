class_name WorldSync
extends Node
## Keeps every player's copy of the world the same. On the host it passes on each
## change. On everyone else's computer it makes the changes the host reports.

var _world: GameWorld
var _others: Dictionary[int, RemotePlayer] = {}
var _since_move: float = 0.0
var _since_drops: float = 0.0
var _since_clock: float = 0.0
var _since_loose: float = 0.0
var _since_rigs: float = 0.0
## Machines that changed since they were last sent.
var _changed_devices: Dictionary[int, bool] = {}
var _since_devices: float = 0.0
## The bag on each player's back, as everyone knows it.
var _worn: Dictionary[int, String] = {}
## Bags that changed since they were last sent.
var _changed_bags: Dictionary[int, bool] = {}
## Digs in ground that was still loading here, with the time they came in.
var _late_digs: Array[Array] = []


func setup(world: GameWorld) -> void:
	_world = world
	var state: WorldState = world.state
	if world.host != null:
		state.plant_gathered.connect(_on_plant_gathered)
		state.tree_chopped.connect(_on_tree_chopped)
		state.drop_changed.connect(_on_drop_changed)
		state.land.changed.connect(_on_land_changed)
		state.market.changed.connect(_on_market_changed)
		state.builds.changed.connect(_on_built)
		state.builds.loose_changed.connect(_on_loose_changed)
		state.builds.device_changed.connect(func(id: int) -> void: _changed_devices[id] = true)
		state.builds.value_changed.connect(func(id: int) -> void: _changed_devices[id] = true)
		state.builds.cable_changed.connect(_on_cable_changed)
		state.library.changed.connect(_on_library_changed)
		state.creative_changed.connect(func() -> void:
			Net.tell_all("creative", [state.is_creative, state.has_free_power]))
		world.dug.connect(_on_dug)
		world.chat_said.connect(_on_chat_said)
		Net.player_joined.connect(_on_player_joined)
		Net.player_left.connect(_on_player_left)
	else:
		Net.event_received.connect(_apply)
		Net.positions_received.connect(_on_positions)
		Net.rigs_received.connect(_on_rigs)
		Net.corrected.connect(_on_corrected)
		Net.refused.connect(world.answer)


## The other player with this id. Only the host can look them up.
func other(player_id: String) -> RemotePlayer:
	for peer: int in _others:
		if Net.peers.has(peer) and Net.peers[peer].player_id == player_id:
			return _others[peer]
	return null


func others() -> Array[RemotePlayer]:
	return _others.values()


func _process(delta: float) -> void:
	if _world == null or not _world.is_loaded:
		return
	_since_move += delta
	var is_move_due: bool = _since_move >= 1.0 / float(Net.data["moves_per_second"])
	if is_move_due:
		_since_move = 0.0
	if _world.host == null:
		if is_move_due and Net.is_client():
			var player: Player = _world.player
			Net.send_move(player.position, player.rotation.y, player.pitch, player.is_crouched())
			if player.seat > 0:
				Net.send_drive(-player.steering.y, player.steering.x, player.is_braking)
		_retry_late_digs()
	elif Net.is_hosting():
		if is_move_due:
			_send_positions()
		_send_bags()
		_send_drops(delta)
		_send_loose(delta)
		_send_rigs(delta)
		_send_devices(delta)
		_since_clock += delta
		if _since_clock >= float(Net.data["clock_seconds"]):
			_since_clock = 0.0
			Net.tell_all("clock", [_world.state.minutes])


# --- On the host ---


func _on_player_joined(peer: int) -> void:
	var joined: Session.Peer = Net.peers[peer]
	_add_other(peer, joined.name)
	# The ground around everyone has to be loaded here for the host to check digs.
	var viewer: VoxelViewer = VoxelViewer.new()
	viewer.view_distance = _world.full_detail_m
	viewer.requires_visuals = false
	_others[peer].add_child(viewer)
	_world.state.player(joined.player_id).inventory.changed.connect(_on_bag_changed.bind(peer))
	Net.tell(peer, "player", [Session.HOST_PEER, Net.profile.name])
	for other_peer: int in Net.peers:
		if other_peer != peer and Net.peers[other_peer].is_joined:
			Net.tell(peer, "player", [other_peer, Net.peers[other_peer].name])
			Net.tell(other_peer, "player", [peer, joined.name])
	# So that the new one hears about every bag.
	_worn.clear()
	Net.tell(peer, "chopped_all", [_world.state.chops])
	for rider: String in _world.host.rigs.riders:
		Net.tell(peer, "seat", [_peer_of(rider), _world.host.rigs.riders[rider].seat, Vector3.ZERO])
	_world.state.names = _world.state.known_names()
	Net.tell_all("names", [_world.state.names])
	_send_positions()
	_world.chat_said.emit("", "%s joined" % joined.name)


func _on_player_left(peer: int) -> void:
	var left: Session.Peer = Net.peers[peer]
	var changed: Signal = _world.state.player(left.player_id).inventory.changed
	for connection: Dictionary in changed.get_connections():
		changed.disconnect(connection["callable"])
	_changed_bags.erase(peer)
	_world.host.rigs.leave(left.player_id)
	_remove_other(peer)
	left.is_joined = false
	Net.tell_all("left", [peer])
	_world.chat_said.emit("", "%s left" % left.name)


func _send_positions() -> void:
	var me: Player = _world.player
	var players: Array = [[
		Session.HOST_PEER, me.position, me.rotation.y, me.pitch, me.is_crouched(),
		_world.state.player(GameWorld.LOCAL_PLAYER).held_item(),
	]]
	for peer: int in _others:
		var from: Session.Peer = Net.peers[peer]
		var held: String = _world.state.player(from.player_id).held_item()
		var line: Array = [
			peer, from.move_check.position, from.yaw, from.pitch, from.is_crouched, held,
		]
		players.append(line)
		_others[peer].show_at(line[1], line[2], line[3], line[4], line[5])
	Net.send_positions(players)
	_send_worn()


# Bags change so rarely that everyone is only told when they do.
func _send_worn() -> void:
	for peer: int in [Session.HOST_PEER] + _others.keys():
		var id: String = GameWorld.LOCAL_PLAYER if peer == Session.HOST_PEER else Net.peers[peer].player_id
		var worn: String = _world.state.player(id).worn.get("id", "")
		if _worn.get(peer, "") == worn:
			continue
		_worn[peer] = worn
		if _others.has(peer):
			_others[peer].set_worn(worn)
		Net.tell_all("worn", [peer, worn])


func _on_bag_changed(peer: int) -> void:
	_changed_bags[peer] = true


func _send_bags() -> void:
	for peer: int in _changed_bags:
		var player: PlayerState = _world.state.player(Net.peers[peer].player_id)
		Net.tell(peer, "bag", [
			player.inventory.to_data(), player.selected_slot, player.money, player.has_used_free_plot,
			player.worn,
		])
	_changed_bags.clear()


func _send_drops(delta: float) -> void:
	_since_drops += delta
	if _since_drops < 1.0 / float(Net.data["drop_updates_per_second"]):
		return
	_since_drops = 0.0
	var moved: Dictionary[int, Vector3] = _world.drops.take_moved()
	if not moved.is_empty():
		Net.tell_all("drops_moved", [moved])


func _on_plant_gathered(chunk: Vector2i, plant: int, minute: float) -> void:
	Net.tell_all("gathered", [chunk, plant, minute])


func _on_tree_chopped(tree: Vector3i, hits: float) -> void:
	Net.tell_all("chopped", [tree, hits])


func _on_drop_changed(number: int) -> void:
	Net.tell_all("drop", [number, _world.state.drops.get(number, {})])


func _on_built(removed: Array, added: Array) -> void:
	var ids: Array = removed.map(func(part: Dictionary) -> int: return part["id"])
	Net.tell_all("built", [ids, added])


func _on_library_changed(kind: String, key: Variant, value: Variant) -> void:
	if kind != "owned":
		Net.tell_all("library", [kind, key, value])
		return
	# What someone has is only their business.
	for peer: int in Net.peers:
		if Net.peers[peer].is_joined and Net.peers[peer].player_id == key:
			Net.tell(peer, "library", [kind, key, value])


func _on_loose_changed(number: int) -> void:
	Net.tell_all("loose", [number, _world.state.builds.loose.get(number, {})])


func _on_cable_changed(number: int) -> void:
	Net.tell_all("cable", [number, _world.state.builds.cables.get(number, {})])


func _send_devices(delta: float) -> void:
	_since_devices += delta
	if _changed_devices.is_empty() or _since_devices < 1.0 / float(Device.rules()["updates_per_second"]):
		return
	_since_devices = 0.0
	var devices: Dictionary[int, Device] = _world.state.builds.devices
	var changes: Dictionary[int, Dictionary] = {}
	for id: int in _changed_devices:
		changes[id] = devices[id].to_friends() if devices.has(id) else {}
	_changed_devices.clear()
	Net.tell_all("devices", [changes])


func _send_loose(delta: float) -> void:
	_since_loose += delta
	if _since_loose < 1.0 / float(Parts.rules()["loose_updates_per_second"]):
		return
	_since_loose = 0.0
	var moved: Dictionary[int, Transform3D] = _world.builds.loose.take_moved()
	if not moved.is_empty():
		Net.tell_all("loose_moved", [moved])


func _send_rigs(delta: float) -> void:
	_since_rigs += delta
	if _since_rigs < 1.0 / float(Parts.moving()["moves_per_second"]) - 0.001:
		return
	_since_rigs = 0.0
	var stopped: Dictionary = {}
	var moved: Dictionary = _world.builds.loose.take_running(stopped)
	if not moved.is_empty():
		Net.send_rigs(moved, _world.builds.rigs.steering)
	if not stopped.is_empty():
		# This has to arrive, because nothing comes after it.
		Net.tell_all("rigs_stopped", [Time.get_ticks_msec() / 1000.0, stopped])


## Tells everyone that somebody sat down, or with 0, got up and stands here now.
func tell_seat(player_id: String, seat: int, at: Vector3) -> void:
	var peer: int = _peer_of(player_id)
	if player_id == GameWorld.LOCAL_PLAYER:
		_world.player.set_seat(seat, at)
	elif _others.has(peer):
		_others[peer].seat = seat
		if seat == 0:
			Net.put(peer, at)
	Net.tell_all("seat", [peer, seat, at])


func tell_time() -> void:
	_since_clock = 0.0
	Net.tell_all("clock", [_world.state.minutes])


func _peer_of(player_id: String) -> int:
	for peer: int in Net.peers:
		if Net.peers[peer].player_id == player_id:
			return peer
	return Session.HOST_PEER


func _on_land_changed(chunk: Vector2i) -> void:
	Net.tell_all("land", [chunk, _world.state.land.chunks.get(chunk, {})])


func _on_market_changed() -> void:
	Net.tell_all("market", [_world.state.market.to_data()])


func _on_dug(center: Vector3, radius: float) -> void:
	Net.tell_all("dug", [center, radius])


func _on_chat_said(speaker: String, text: String) -> void:
	Net.tell_all("chat", [speaker, text])


# --- On a joined player's computer ---


func _apply(event: String, args: Array) -> void:
	var state: WorldState = _world.state
	match event:
		"dug":
			_dig(args[0], args[1])
		"gathered":
			state.mark_gathered(args[0], args[1], args[2])
			_world.plants.refresh(args[0])
		"chopped":
			state.set_chops(args[0], args[1])
		"chopped_all":
			state.chops.assign(args[0])
		"drop":
			if args[1].is_empty():
				state.drops.erase(args[0])
			else:
				state.drops[args[0]] = args[1]
		"drops_moved":
			for number: int in args[0]:
				if state.drops.has(number):
					state.drops[number]["position"] = args[0][number]
		"bag":
			var me: PlayerState = state.player(GameWorld.LOCAL_PLAYER)
			me.selected_slot = args[1]
			me.money = args[2]
			me.has_used_free_plot = args[3]
			me.put_on(args[4])
			me.inventory.load_data(args[0])
		"library":
			state.library.apply(args[0], args[1], args[2])
		"worn":
			if _others.has(args[0]):
				_others[args[0]].set_worn(args[1])
		"land":
			state.land.apply(args[0], args[1])
		"built":
			state.builds.change(args[0], args[1])
		"loose":
			state.builds.set_loose(args[0], args[1])
		"cable":
			state.builds.set_cable(args[0], args[1])
		"devices":
			for id: int in args[0]:
				var data: Dictionary = args[0][id]
				if data.is_empty():
					state.builds.set_device(id, null)
				else:
					var device: Device = state.builds.devices.get(id, Device.new(id, data["item"]))
					device.load_data(data)
					state.builds.set_device(id, device)
		"loose_moved":
			for number: int in args[0]:
				if state.builds.loose.has(number):
					state.builds.loose[number]["move"] = args[0][number]
		"rigs_stopped":
			_world.builds.loose.show_running(args[0], args[1])
		"seat":
			if args[0] == multiplayer.get_unique_id():
				_world.player.set_seat(args[1], args[2])
			elif _others.has(args[0]):
				_others[args[0]].seat = args[1]
		"market":
			state.market.load_data(args[0])
		"names":
			state.names.assign(args[0])
		"creative":
			state.set_creative(args[0], args[1])
		"clock":
			state.minutes = args[0]
		"player":
			_add_other(args[0], args[1])
		"left":
			_remove_other(args[0])
		"chat":
			_world.chat_said.emit(args[0], args[1])


func _on_positions(players: Array) -> void:
	for line: Array in players:
		if _others.has(line[0]):
			_others[line[0]].show_at(line[1], line[2], line[3], line[4], line[5])


func _on_rigs(time: float, places: Dictionary, wheels: Dictionary) -> void:
	_world.builds.loose.show_running(time, places)
	_world.builds.rigs.steering.assign(wheels)


func _on_corrected(at: Vector3) -> void:
	_world.player.position = at
	_world.player.velocity = Vector3.ZERO


# Ground that isn't loaded here is changed in the stored copy, which is what will
# be loaded later. Digging the same scoop twice changes nothing, so doing it again
# once the ground is there catches any piece that was just being loaded.
func _dig(center: Vector3, radius: float) -> void:
	if _world.is_ground_editable(center, radius + 4.0):
		_world.remove_scoop(center, radius)
		return
	_world.state.terrain.dig(_world.terrain.generator, center, radius)
	_late_digs.append([center, radius, Time.get_ticks_msec()])


func _retry_late_digs() -> void:
	for i: int in range(_late_digs.size() - 1, -1, -1):
		var late: Array = _late_digs[i]
		if _world.is_ground_editable(late[0], late[1] + 4.0):
			_world.remove_scoop(late[0], late[1])
			_late_digs.remove_at(i)
		elif Time.get_ticks_msec() - int(late[2]) > 60000:
			_late_digs.remove_at(i)


# --- Both ---


func _add_other(peer: int, player_name: String) -> void:
	_remove_other(peer)
	var added: RemotePlayer = RemotePlayer.new()
	added.player_name = player_name
	added.world = _world
	added.color_index = _others.size()
	_others[peer] = added
	_world.add_child(added)


func _remove_other(peer: int) -> void:
	if _others.has(peer):
		_others[peer].queue_free()
		_others.erase(peer)
