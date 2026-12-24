class_name Session
extends Node
## The connection between copies of the game. Autoloaded as "Net".
##
## The host tells everyone what happened ("events"). Everyone else only sends
## requests, their own movement, and nothing more. Playing alone is hosting with
## the door closed.

## Something the host says happened. Only sent to players who joined.
signal event_received(event: String, args: Array)
## The host said no to a request from this player.
signal refused(reason: String)
signal positions_received(players: Array)
## Where running builds are: the host's time, places, and how wheels are turned.
signal rigs_received(time: float, places: Dictionary, wheels: Dictionary)
signal corrected(position: Vector3)
signal player_joined(peer: int)
signal player_left(peer: int)
## The host's whole world has arrived.
signal world_received(state: WorldState)
## The connection ended, or never started. The reason is in plain words.
signal closed(reason: String)

const DATA_PATH: String = "res://data/net.json"
const HOST_PEER: int = 1
const CHUNK_BYTES: int = 32768
## Pieces of world on their way at once. More would fill up a slow connection.
const CHUNKS_IN_FLIGHT: int = 16
const LARGEST_WORLD: int = 1 << 30
const WORLD_CHANNEL: int = 2
const RIGS_CHANNEL: int = 3


## What the host knows about one connected player.
class Peer:
	extends RefCounted
	var player_id: String = ""
	var name: String = ""
	var connected_at: int = 0
	## True once events are being sent. Everything before is in their copy.
	var is_joined: bool = false
	var move_check: MoveCheck
	## Counts corrections, so moves sent before one arrived can be ignored.
	var correction: int = 0
	var yaw: float = 0.0
	var pitch: float = 0.0
	var is_crouched: bool = false
	var world_bytes: PackedByteArray
	var next_chunk: int = 0


var data: Dictionary
var profile: Profile
var port: int
## Everyone else connected. Only the host fills this in.
var peers: Dictionary[int, Peer] = {}
## The host's world, once it has loaded.
var world: GameWorld
## How much of the host's world has arrived, from 0 to 1.
var download: float = 0.0

var _is_joining: bool = false
var _received: PackedByteArray
var _is_listening: bool = false
## Events that arrived before the world was ready for them.
var _early_events: Array[Array] = []
var _correction: int = 0


func _ready() -> void:
	data = DataFile.load_dict(DATA_PATH)
	port = data["port"]
	profile = Profile.new(Profile.default_path())
	# Players can only talk to the host, never straight to each other.
	(multiplayer as SceneMultiplayer).server_relay = false
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(func() -> void: _is_joining = true)
	multiplayer.connection_failed.connect(_on_closed.bind("No world answered at that address."))
	multiplayer.server_disconnected.connect(
		_on_closed.bind("The world closed, or the connection was lost.")
	)


func _process(_delta: float) -> void:
	if not is_hosting():
		return
	var deadline: int = Time.get_ticks_msec() - int(float(data["hello_seconds"]) * 1000.0)
	for peer: int in peers.keys():
		if peers[peer].player_id.is_empty() and peers[peer].connected_at < deadline:
			_send_away(peer, "Your game took too long to answer.")


func is_client() -> bool:
	return _has_connection() and not multiplayer.is_server()


func is_hosting() -> bool:
	return _has_connection() and multiplayer.is_server()


## Lets friends join this world. Returns what went wrong, or "" if it worked.
func start_hosting(hosted: GameWorld) -> String:
	stop()
	var connection: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	# Two more than fit, so they can be told that the world is full.
	if connection.create_server(port, int(data["max_players"]) + 1, 4) != OK:
		return "Friends can't join, because another copy of the game is already using port %d." % port
	world = hosted
	multiplayer.multiplayer_peer = connection
	return ""


## Joins a friend's world. Ends in world_received or closed.
func join(address: String) -> void:
	stop()
	address = address.strip_edges()
	var connection: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var join_port: int = port
	if address.count(":") == 1:
		join_port = address.get_slice(":", 1).to_int()
		address = address.get_slice(":", 0)
	if address.is_empty() or connection.create_client(address, join_port, 4) != OK:
		_on_closed.call_deferred("That address doesn't look right. It should be like 192.168.1.20")
		return
	multiplayer.multiplayer_peer = connection


## Ends the connection, whichever side this is.
func stop() -> void:
	if _has_connection():
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	peers.clear()
	world = null
	download = 0.0
	_is_joining = false
	_is_listening = false
	_received = PackedByteArray()
	_early_events.clear()
	_correction = 0


## Addresses a friend on the same network can use.
func local_addresses() -> PackedStringArray:
	var result: PackedStringArray = []
	for address: String in IP.get_local_addresses():
		var is_private: bool = address.begins_with("192.168.") or address.begins_with("10.")
		for i: int in range(16, 32):
			is_private = is_private or address.begins_with("172.%d." % i)
		if is_private and address.count(".") == 3:
			result.append(address)
	return result


# --- What the host sends ---


func tell_all(event: String, args: Array) -> void:
	if not is_hosting():
		return
	for peer: int in peers:
		if _can_reach(peer):
			_event.rpc_id(peer, event, args)


func tell(peer: int, event: String, args: Array) -> void:
	if peers.has(peer) and _can_reach(peer):
		_event.rpc_id(peer, event, args)


func send_positions(players: Array) -> void:
	for peer: int in peers:
		if _can_reach(peer):
			_positions.rpc_id(peer, players)


func send_rigs(places: Dictionary, wheels: Dictionary) -> void:
	for peer: int in peers:
		if _can_reach(peer):
			_rigs.rpc_id(peer, _now(), places, wheels)


## Keeps the host's idea of where a seated player is up to date.
func seat_at(player_id: String, at: Vector3) -> void:
	for peer: Peer in peers.values():
		if peer.is_joined and peer.player_id == player_id:
			peer.move_check.position = at
			peer.is_crouched = true


# --- What a joined player sends ---


## How a seated player steers. Values from -1 to 1.
func send_drive(throttle: float, steer: float, is_braking: bool) -> void:
	_drive.rpc_id(HOST_PEER, throttle, steer, is_braking)


func ask(action: String, args: Array) -> void:
	_ask.rpc_id(HOST_PEER, action, args)


func send_move(at: Vector3, yaw: float, pitch: float, is_crouched: bool) -> void:
	_move.rpc_id(HOST_PEER, at, yaw, pitch, is_crouched, _correction)


## Call once the world is ready for events. Hands over the ones that waited.
func start_listening() -> void:
	_is_listening = true
	for early: Array in _early_events:
		event_received.emit(early[0], early[1])
	_early_events.clear()


# --- Joining, in order ---


func _on_peer_connected(peer: int) -> void:
	if not is_hosting():
		return
	var added: Peer = Peer.new()
	added.connected_at = Time.get_ticks_msec()
	peers[peer] = added
	_welcome.rpc_id(peer, _version(), world.state.world_id)


@rpc("authority", "call_remote", "reliable")
func _welcome(version: String, world_id: String) -> void:
	if version != _version():
		_on_closed("The host has version %s and you have %s. You both need the same one." % [
			version, _version(),
		])
		return
	_hello.rpc_id(HOST_PEER, version, profile.pass_for(world_id), profile.name)


@rpc("any_peer", "call_remote", "reliable")
func _hello(version: String, player_pass: String, player_name: String) -> void:
	var number: int = multiplayer.get_remote_sender_id()
	if not is_hosting() or not peers.has(number) or not peers[number].player_id.is_empty():
		return
	if version != _version() or player_pass.length() != 64:
		_send_away(number, "You need the same version of the game as the host.")
		return
	# Only this scrambled form is kept, so a copied save can't be used to join as
	# somebody else.
	var id: String = "p_" + player_pass.sha256_text().left(32)
	for other: int in peers.keys():
		if peers[other].player_id == id:
			_send_away(other, "You joined this world again from another copy of the game.")
	if _count_players() >= int(data["max_players"]):
		_send_away(number, "This world is full.")
		return
	var peer: Peer = peers[number]
	peer.player_id = id
	peer.name = _free_name(Profile.clean_text(player_name, data["name_length"]))

	var player: PlayerState = world.state.player(id)
	player.name = peer.name
	if not player.has_position:
		player.position = world.gen.find_start() + Vector3.UP * 0.5
		player.has_position = true
	peer.yaw = player.yaw
	peer.pitch = player.pitch
	peer.move_check = MoveCheck.new(player.position, _now(), world.gen.half_size)
	# The copy is taken and events start in the same moment, so nothing that
	# happens while it's on its way can be missed.
	var parts: Dictionary[String, Dictionary] = world.state.snapshot_for(id, world.gen.chunk_size)
	peer.world_bytes = var_to_bytes(WorldState.encode(parts))
	var size: int = peer.world_bytes.size()
	peer.world_bytes = peer.world_bytes.compress(FileAccess.COMPRESSION_ZSTD)
	peer.is_joined = true
	_world_size.rpc_id(number, size, peer.world_bytes.size())
	for i: int in CHUNKS_IN_FLIGHT:
		_send_chunk(number)
	player_joined.emit(number)


@rpc("authority", "call_remote", "reliable", WORLD_CHANNEL)
func _world_size(full_size: int, packed_size: int) -> void:
	_received = PackedByteArray()
	set_meta("full_size", clampi(full_size, 0, LARGEST_WORLD))
	set_meta("packed_size", clampi(packed_size, 0, LARGEST_WORLD))


@rpc("authority", "call_remote", "reliable", WORLD_CHANNEL)
func _world_chunk(bytes: PackedByteArray) -> void:
	_received.append_array(bytes)
	var wanted: int = get_meta("packed_size")
	download = float(_received.size()) / wanted
	if _received.size() < wanted:
		_got_chunk.rpc_id(HOST_PEER)
		return
	var unpacked: Variant = bytes_to_var(
		_received.decompress(get_meta("full_size"), FileAccess.COMPRESSION_ZSTD)
	)
	_received = PackedByteArray()
	var files: Dictionary[String, PackedByteArray] = {}
	if unpacked is Dictionary:
		files.assign(unpacked)
	var state: WorldState = WorldState.decode(files)
	if state == null:
		_on_closed("The host's world didn't arrive in one piece. Try joining again.")
		return
	world_received.emit(state)


@rpc("any_peer", "call_remote", "reliable", WORLD_CHANNEL)
func _got_chunk() -> void:
	var peer: int = multiplayer.get_remote_sender_id()
	if peers.has(peer) and peers[peer].is_joined:
		_send_chunk(peer)


func _send_chunk(number: int) -> void:
	var peer: Peer = peers[number]
	var start: int = peer.next_chunk * CHUNK_BYTES
	if start >= peer.world_bytes.size():
		peer.world_bytes = PackedByteArray()
		return
	peer.next_chunk += 1
	_world_chunk.rpc_id(number, peer.world_bytes.slice(start, start + CHUNK_BYTES))


# --- While playing ---


@rpc("authority", "call_remote", "reliable")
func _event(event: String, args: Array) -> void:
	if _is_listening:
		event_received.emit(event, args)
	else:
		_early_events.append([event, args])


@rpc("authority", "call_remote", "unreliable_ordered")
func _positions(players: Array) -> void:
	if _is_listening:
		positions_received.emit(players)


@rpc("authority", "call_remote", "unreliable_ordered", RIGS_CHANNEL)
func _rigs(time: float, places: Dictionary, wheels: Dictionary) -> void:
	if _is_listening:
		rigs_received.emit(time, places, wheels)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _drive(throttle: float, steer: float, is_braking: bool) -> void:
	var number: int = multiplayer.get_remote_sender_id()
	if is_hosting() and peers.has(number) and peers[number].is_joined:
		world.host.rigs.drive(peers[number].player_id, throttle, steer, is_braking)


@rpc("any_peer", "call_remote", "reliable")
func _ask(action: String, args: Array) -> void:
	var number: int = multiplayer.get_remote_sender_id()
	if not is_hosting() or not peers.has(number) or not peers[number].is_joined:
		return
	var reason: String = world.host.handle(peers[number].player_id, action, args)
	if not reason.is_empty():
		_refuse.rpc_id(number, reason)


@rpc("authority", "call_remote", "reliable")
func _refuse(reason: String) -> void:
	refused.emit(reason)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _move(at: Vector3, yaw: float, pitch: float, is_crouched: bool, correction: int) -> void:
	var number: int = multiplayer.get_remote_sender_id()
	if not is_hosting() or not peers.has(number) or not peers[number].is_joined:
		return
	var peer: Peer = peers[number]
	if correction != peer.correction or not is_finite(yaw) or not is_finite(pitch):
		return
	if world.host.rigs.seat_of(peer.player_id) > 0:
		# The seat decides where they are.
		peer.yaw = fposmod(yaw, TAU)
		peer.pitch = clampf(pitch, -PI / 2.0, PI / 2.0)
		return
	if (
		world.is_inside_ground(at)
		or not world.may_step(peer.player_id, peer.move_check.position, at)
		or not (_may_jump(at) or peer.move_check.accept(at, _now()))
	):
		peer.correction += 1
		_correct.rpc_id(number, peer.move_check.position, peer.correction)
		return
	peer.move_check.position = at
	peer.yaw = fposmod(yaw, TAU)
	peer.pitch = clampf(pitch, -PI / 2.0, PI / 2.0)
	peer.is_crouched = is_crouched
	var player: PlayerState = world.state.player(peer.player_id)
	player.position = at
	player.yaw = peer.yaw
	player.pitch = peer.pitch


# In creative mode everyone can fly fast, so only the map's edge counts.
func _may_jump(at: Vector3) -> bool:
	return world.state.is_creative and at.is_finite() and world.gen.is_inside(at.x, at.z)


## Puts a joined player somewhere else, whatever they were doing.
func put(number: int, at: Vector3) -> void:
	var peer: Peer = peers[number]
	peer.move_check.position = at
	world.state.player(peer.player_id).position = at
	peer.correction += 1
	if _can_reach(number):
		_correct.rpc_id(number, at, peer.correction)


@rpc("authority", "call_remote", "reliable")
func _correct(at: Vector3, correction: int) -> void:
	_correction = correction
	corrected.emit(at)


# --- Leaving ---


func _on_peer_disconnected(peer: int) -> void:
	if peers.has(peer):
		var was_joined: bool = peers[peer].is_joined
		if was_joined:
			player_left.emit(peer)
		peers.erase(peer)


# Tells a player why, then closes their connection once they've heard it.
func _send_away(peer: int, reason: String) -> void:
	_goodbye.rpc_id(peer, reason)
	if peers[peer].is_joined:
		player_left.emit(peer)
	peers.erase(peer)
	(multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(peer).peer_disconnect_later()


@rpc("authority", "call_remote", "reliable")
func _goodbye(reason: String) -> void:
	_on_closed(reason)


func _on_closed(reason: String) -> void:
	stop.call_deferred()
	closed.emit(reason)


func _has_connection() -> bool:
	return multiplayer.multiplayer_peer is ENetMultiplayerPeer


# False for someone who hasn't joined, or whose connection has just ended. When
# several people leave at once, the news about them comes one at a time.
func _can_reach(peer: int) -> bool:
	var connection: ENetPacketPeer = (multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(peer)
	return peers[peer].is_joined and connection.get_state() == ENetPacketPeer.STATE_CONNECTED


func _count_players() -> int:
	var count: int = 1
	for peer: Peer in peers.values():
		count += int(not peer.player_id.is_empty())
	return count


# Adds a number if someone already has this name.
func _free_name(wanted: String) -> String:
	if wanted.is_empty():
		wanted = "Player"
	var taken: Array[String] = [profile.name]
	for peer: Peer in peers.values():
		taken.append(peer.name)
	var result: String = wanted
	var number: int = 2
	while result in taken:
		result = "%s %d" % [wanted, number]
		number += 1
	return result


func _version() -> String:
	return ProjectSettings.get_setting("application/config/version")


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
