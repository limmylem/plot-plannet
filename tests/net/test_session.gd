extends GutTest
## Hosts a real world and connects to it with bare connections, which can send
## anything, in any order.

const PORT: int = 24570
const LOAD_TIMEOUT_S: float = 60.0
const FAR_M: float = 600.0

var world: GameWorld
var spot: Vector3
var _count: int = 0
var _holders: Array[Node] = []


## A copy of Session that belongs to a pretend computer inside this test.
class Guest:
	extends Session
	var goodbye: String = ""
	var got_world: WorldState
	var events: Array[Array] = []
	var refusals: PackedStringArray = []

	func _ready() -> void:
		super()
		port = PORT
		closed.connect(func(reason: String) -> void: goodbye = reason)
		world_received.connect(func(state: WorldState) -> void:
			got_world = state
			start_listening())
		event_received.connect(func(event: String, args: Array) -> void: events.append([event, args]))
		refused.connect(func(reason: String) -> void: refusals.append(reason))


## Connects, but never introduces itself.
class Stranger:
	extends Guest

	@rpc("authority", "call_remote", "reliable")
	func _welcome(_version: String, _world_id: String) -> void:
		pass


func before_all() -> void:
	App.world_state = WorldState.new(App.SMOKE_SEED)
	App.world_folder = ""
	Net.port = PORT
	world = load(App.GAME_WORLD).instantiate()
	add_child(world)
	await wait_until(func() -> bool: return world.is_loaded, LOAD_TIMEOUT_S)
	await wait_until(world.player.is_on_floor, 10.0)
	spot = world.player.position
	assert_eq(Net.start_hosting(world), "")


func after_each() -> void:
	for holder: Node in _holders:
		(holder.get_child(0) as Session).stop()
	await wait_until(func() -> bool: return Net.peers.is_empty(), 10.0)
	for holder: Node in _holders:
		var path: NodePath = holder.get_path()
		holder.free()
		get_tree().set_multiplayer(null, path)
	_holders.clear()


func after_all() -> void:
	Net.stop()
	Net.port = Net.data["port"]
	world.close()
	await wait_process_frames(2)
	world.queue_free()
	await wait_process_frames(2)


func _connect(guest: Guest, person: String) -> Guest:
	_count += 1
	var holder: Node = Node.new()
	holder.name = "Computer%d" % _count
	get_tree().root.add_child(holder)
	var api: SceneMultiplayer = SceneMultiplayer.new()
	get_tree().set_multiplayer(api, holder.get_path())
	guest.name = "Net"
	holder.add_child(guest)
	guest.profile = Profile.new("user://test_guest_%s.json" % person)
	guest.profile.name = person
	_holders.append(holder)
	guest.join("127.0.0.1")
	return guest


func _join(person: String) -> Guest:
	var guest: Guest = _connect(Guest.new(), person)
	await wait_until(func() -> bool: return guest.got_world != null or guest.goodbye != "", 20.0)
	return guest


func _peer(person: String) -> Session.Peer:
	for peer: Session.Peer in Net.peers.values():
		if peer.name == person:
			return peer
	return null


func _state(person: String) -> PlayerState:
	return world.state.player(_peer(person).player_id)


func test_strangers_get_nothing_until_they_introduce_themselves() -> void:
	var players: int = world.state.players.size()
	var stranger: Guest = _connect(Stranger.new(), "stranger")
	await wait_until(func() -> bool: return Net.peers.size() == 1, 10.0)
	stranger.ask("chat", ["hello"])
	stranger.ask("dig", [spot])
	stranger.send_move(spot, 0.0, 0.0, false)
	stranger._got_chunk.rpc_id(1)
	watch_signals(world)
	await wait_seconds(0.5)
	assert_signal_not_emitted(world, "chat_said")
	assert_signal_not_emitted(world, "dug")
	assert_eq(stranger.events, [] as Array[Array], "hears nothing")
	assert_null(stranger.got_world)
	assert_eq(world.state.players.size(), players)
	stranger._hello.rpc_id(1, "0.0.1", "x".repeat(64), "Old")
	await wait_until(func() -> bool: return stranger.goodbye != "", 10.0)
	assert_string_contains(stranger.goodbye, "same version")


func test_guests_cant_speak_for_the_host_or_each_other() -> void:
	var anna: Guest = await _join("anna")
	var bob: Guest = await _join("bob")
	assert_not_null(anna.got_world)
	assert_eq(_state("anna").inventory.units_used(), 0)
	# Straight to the inside of the host's copy. The engine refuses these.
	anna._event.rpc_id(1, "bag", [{"materials": {"gold": 400}, "slots": []}, 0])
	anna._correct.rpc_id(1, Vector3(0, 500, 0), 1)
	var bob_number: int = bob.multiplayer.get_unique_id()
	anna._event.rpc_id(bob_number, "bag", [{"materials": {}, "slots": []}, 0])
	await wait_seconds(0.5)
	assert_almost_eq(world.player.position, spot, Vector3.ONE * 0.1)
	assert_eq(_state("anna").inventory.units_used(), 0)
	for event: Array in bob.events:
		assert_ne(event[0], "bag", "only the host sends events")
	assert_engine_error("_event' is not allowed")
	assert_engine_error("_correct' is not allowed")
	assert_engine_error("Attempt to call RPC with unknown peer")


func test_every_guest_hears_what_others_do_but_not_their_bags() -> void:
	var anna: Guest = await _join("anna")
	var bob: Guest = await _join("bob")
	bob.events.clear()
	_state("anna").inventory.add("stone_shovel", 1)
	var hole: Vector3 = spot + Vector3(2, -0.4, 2)
	anna.ask("dig", [hole])
	anna.ask("chat", ["hi all"])
	await wait_seconds(0.6)
	assert_has(bob.events, ["dug", [hole, float(world.state.gathering["dig_radius_m"])]])
	assert_has(bob.events, ["chat", ["anna", "hi all"]])
	for event: Array in bob.events:
		assert_ne(event[0], "bag", "bob doesn't see anna's things")
	assert_gt(_state("anna").inventory.units_used(), 0)
	var last_bag: Array = anna.events.filter(func(e: Array) -> bool: return e[0] == "bag")[-1]
	assert_eq(last_bag[1][0], _state("anna").inventory.to_data(), "anna's copy is right")


func test_digging_works_far_away_from_the_host() -> void:
	# Come back to a world where this player was last seen far away.
	var anna: Guest = await _join("anna")
	var id: String = _peer("anna").player_id
	anna.stop()
	await wait_until(func() -> bool: return Net.peers.is_empty(), 10.0)
	var far: Vector3 = spot + Vector3(FAR_M, 0, 0)
	far.y = world.gen.height_at(far.x, far.z)
	world.state.player(id).position = far
	world.state.player(id).inventory.load_data(
		{"materials": {}, "slots": [{"id": "stone_pick", "count": 1}]}
	)
	assert_false(world.is_ground_editable(far, 5.0), "not loaded for the host alone")
	anna = await _join("anna")
	assert_true(await wait_until(
		func() -> bool: return world.is_ground_editable(far, 5.0), LOAD_TIMEOUT_S
	), "the host loads ground around every player")
	var hole: Vector3 = far + Vector3(1, -0.4, 0)
	if not world.is_solid(hole):
		hole.y -= 1.0
	anna.ask("dig", [hole])
	await wait_seconds(0.5)
	assert_eq(anna.refusals, PackedStringArray())
	assert_false(world.is_solid(hole))
	# Dropped things have solid ground to land on there.
	anna.ask("drop_slot", [0])
	await wait_seconds(2.0)
	var drop: Dictionary = world.state.drops.values()[-1]
	assert_almost_eq(drop["position"].y, far.y, 3.0, "didn't fall through")
	# The terrain add-on may complain that its rough far-away copy wasn't loaded.
	for error: GutTrackedError in get_errors():
		error.handled = error.handled or error.contains_text("cascading edits")


func test_joining_again_replaces_the_old_connection() -> void:
	var first: Guest = await _join("anna")
	_state("anna").inventory.add("fibre", 7)
	var second: Guest = await _join("anna")
	await wait_until(func() -> bool: return first.goodbye != "", 10.0)
	assert_string_contains(first.goodbye, "again")
	assert_not_null(second.got_world)
	assert_eq(second.got_world.player("owner").inventory.count_of("fibre"), 7)
	assert_eq(Net.peers.size(), 1)


func test_ninth_player_is_told_the_world_is_full() -> void:
	for i: int in 7:
		assert_not_null((await _join("guest%d" % i)).got_world)
	var late: Guest = await _join("late")
	assert_string_contains(late.goodbye, "full")
	assert_eq(Net.peers.size(), 7)


func test_floods_of_requests_are_cut_off() -> void:
	var anna: Guest = await _join("anna")
	for i: int in 500:
		anna.ask("swap_slots", [0, 1])
	await wait_seconds(0.5)
	assert_gt(anna.refusals.count(Host.TOO_FAST), 400)
	await wait_seconds(1.0)
	anna.refusals.clear()
	anna.ask("swap_slots", [0, 1])
	await wait_seconds(0.3)
	assert_eq(anna.refusals.size(), 0, "works again after a pause")


func test_impossible_moves_are_put_right() -> void:
	var anna: Guest = await _join("anna")
	var home: Vector3 = _state("anna").position
	watch_signals(anna)
	anna.send_move(home + Vector3(500, 0, 0), 0.0, 0.0, false)
	await wait_seconds(0.4)
	assert_signal_emitted_with_parameters(anna, "corrected", [home])
	assert_eq(_state("anna").position, home)
	anna.send_move(home + Vector3(1, 0, 0), 0.0, 0.0, false)
	await wait_seconds(0.4)
	assert_eq(_state("anna").position, home + Vector3(1, 0, 0), "fair moves work again")
	anna.send_move(home + Vector3(1, -4, 0), 0.0, 0.0, false)
	await wait_seconds(0.4)
	assert_eq(_state("anna").position, home + Vector3(1, 0, 0), "not inside solid ground")
