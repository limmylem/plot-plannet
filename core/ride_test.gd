class_name RideTest
extends Node
## Two copies of the game in one kart: each drives once, while the other rides
## along and checks that it sees smooth movement. Run it with:
## "Plot Planet" -- --ride-test

const PORT_STEP: int = 7
const RIDE_SECONDS: float = 5.0
const WAIT_SECONDS: float = 60.0
## Frames that may show a clearly wrong speed, out of all of them.
const MOST_ROUGH: float = 0.03

var is_bot: bool = false

var _world: GameWorld
var _heard: Dictionary[String, String] = {}
var _failures: PackedStringArray = []
var _bot: int = -1


func _ready() -> void:
	Net.port = int(Net.data["test_port"]) + PORT_STEP
	if is_bot:
		Net.profile.name = "Rider"
		Net.closed.connect(func(_reason: String) -> void: App.quit(2))
		Net.join("127.0.0.1")
		await _until(func() -> bool: return get_tree().current_scene is GameWorld)
	else:
		App.is_open_to_friends = true
		App.open_world(App.SMOKE_SEED)
		await get_tree().create_timer(0.5).timeout
	_world = get_tree().current_scene
	if not _world.is_loaded:
		await _world.loaded
	_world.chat_said.connect(func(speaker: String, text: String) -> void:
		if speaker == ("Rider" if not is_bot else Net.profile.name) or is_bot:
			_heard[text.get_slice(" ", 0)] = text.substr(text.find(" ") + 1))
	if is_bot:
		await _ride_along()
		App.quit(0)
	else:
		await _host()


func _host() -> void:
	_world.state.set_creative(true, true)
	var away: Vector3 = (_world.gen.find_start() - _world.gen.posts[0].origin) * Vector3(1, 0, 1)
	_world.player.look_toward(_world.player.eye_position() + away)
	_check(_world.ask("creative", ["example", "kart"]).is_empty(), "builds a kart")
	var args: PackedStringArray = ["--headless"]
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append_array(["--", App.RIDE_BOT_ARG, Profile.PROFILE_ARG + "ride_bot"])
	_bot = OS.create_process(OS.get_executable_path(), args)
	_check(await _until(func() -> bool: return _heard.has("READY")), "a friend joins")
	var seats: Array[int] = _seats()
	_go_to(seats[0])
	_check(_world.ask("switch", [seats[0]]).is_empty(), "the host sits down")
	await _say("SIT %d" % seats[1])
	_check(await _until(func() -> bool: return _heard.has("SEATED")), "the friend sits beside them")
	_check(_world.sync.others()[0].seat == seats[1], "the host sees them sit")
	_check(_world.host.request_switch(GameWorld.LOCAL_PLAYER, seats[1]) == RigHost.TAKEN, "that seat is taken")
	await _say("WATCH now")
	var from: Vector3 = _world.player.position
	_world.player.auto_move = Vector2(0.25, -1)
	await get_tree().create_timer(RIDE_SECONDS + 1.0).timeout
	_world.player.auto_move = Vector2.ZERO
	_check(_world.player.position.distance_to(from) > 15.0, "the kart drove %.0f m" % _world.player.position.distance_to(from))
	_check(await _until(func() -> bool: return _heard.has("RODE")), "the friend rode along")
	print("RIDE TEST as a passenger: %s" % _heard.get("RODE", ""))
	_check(_heard.get("RODE", "").begins_with("ok"), "the friend saw smooth movement: %s" % _heard.get("RODE", ""))

	# Now the friend drives.
	await get_tree().create_timer(2.5).timeout
	_check(_world.ask("get_up", []).is_empty(), "the host gets out")
	await _say("DRIVE %d" % seats[0])
	_check(await _until(func() -> bool: return _heard.has("DRIVING")), "the friend takes the wheel")
	_check(_world.ask("switch", [seats[1]]).is_empty(), "the host sits beside them")
	from = _world.player.position
	var mine: Array = await _watch()
	_check(_world.player.position.distance_to(from) > 8.0, "their driving moved it %.0f m" % _world.player.position.distance_to(from))
	_check(await _until(func() -> bool: return _heard.has("DROVE")), "the friend drove")
	print("RIDE TEST as the driver: %s" % _heard.get("DROVE", ""))
	_check(_heard.get("DROVE", "").begins_with("ok"), "the driver saw smooth movement: %s" % _heard.get("DROVE", ""))
	_check(mine[0], "the host saw smooth movement: %s" % mine[1])
	_check(await _until(func() -> bool: return _heard.has("OUT")), "the friend gets out and leaves")
	_check(_heard.get("OUT", "") == "ok", "getting out: %s" % _heard.get("OUT", ""))
	_check(await _until(func() -> bool: return Net.peers.is_empty()), "the host notices")
	_check(_world.host.rigs.seat_of(GameWorld.LOCAL_PLAYER) == seats[1], "the host still sits")
	if OS.is_process_running(_bot):
		OS.kill(_bot)
	print("RIDE TEST PASSED" if _failures.is_empty() else "RIDE TEST FAILED: " + "; ".join(_failures))
	App.quit(0 if _failures.is_empty() else 1)


func _ride_along() -> void:
	await get_tree().create_timer(1.0).timeout
	await _say("READY yes")
	await _until(func() -> bool: return _heard.has("SIT"))
	var seat: int = _heard["SIT"].to_int()
	await _sit(seat)
	await _say("SEATED %d" % _world.player.seat)
	await _until(func() -> bool: return _heard.has("WATCH"))
	var report: Array = await _watch()
	await _say("RODE %s %s" % ["ok" if report[0] else "rough", report[1]])
	await _until(func() -> bool: return _heard.has("DRIVE"))
	_world.ask("get_up", [])
	await _until(func() -> bool: return _world.player.seat == 0)
	await _sit(_heard["DRIVE"].to_int())
	await _say("DRIVING %d" % _world.player.seat)
	_world.player.auto_move = Vector2(-0.25, -1)
	report = await _watch()
	_world.player.auto_move = Vector2.ZERO
	await _say("DROVE %s %s" % ["ok" if report[0] else "rough", report[1]])
	await get_tree().create_timer(2.0).timeout
	var kart: Vector3 = _world.player.position
	_world.ask("get_up", [])
	await get_tree().create_timer(1.5).timeout
	var is_out: bool = _world.player.seat == 0 and _world.player.position.distance_to(kart) < 6.0
	await _say("OUT %s" % ("ok" if is_out else "still in, or %s away" % _world.player.position.distance_to(kart)))
	await get_tree().create_timer(0.5).timeout


# Looks at every frame for a few seconds, the way eyes would: does the speed that
# shows jump around? Returns [is it smooth, a report].
func _watch() -> Array:
	var at: Vector3 = _world.player.position
	var time: int = Time.get_ticks_usec()
	var start: int = time
	var speeds: PackedFloat64Array = []
	var apart: float = 0.0
	while time - start < RIDE_SECONDS * 1000000.0:
		await get_tree().create_timer(1.0 / 60.0).timeout
		var now: int = Time.get_ticks_usec()
		speeds.append(_world.player.position.distance_to(at) / (now - time) * 1000000.0)
		apart = maxf(apart, absf(_world.player.position.distance_to(_world.sync.others()[0].position) - 0.6))
		at = _world.player.position
		time = now
	var rough: int = 0
	var moving: int = 0
	for i: int in range(6, speeds.size() - 6):
		var around: float = 0.0
		for k: int in range(-6, 7):
			around += speeds[i + k] / 13.0
		if around > 2.0:
			moving += 1
			if absf(speeds[i] - around) > maxf(around * 0.4, 1.0):
				rough += 1
	var share: float = float(rough) / maxi(moving, 1)
	return [
		moving > 100 and share <= MOST_ROUGH and apart < 0.3,
		"%d of %d frames rough, seats %.2f m off" % [rough, moving, apart],
	]


func _sit(seat: int) -> void:
	_go_to(seat)
	await get_tree().create_timer(0.7).timeout
	_world.ask("switch", [seat])
	await _until(func() -> bool: return _world.player.seat == seat)


func _go_to(seat: int) -> void:
	var place: Transform3D = _world.builds.loose.place_of(seat)
	_world.player.position = place.origin + Vector3.UP * 0.9 + place.basis.z * 1.8
	_world.player.velocity = Vector3.ZERO


# The one behind the steering wheel first.
func _seats() -> Array[int]:
	var result: Array[int] = []
	for id: int in _world.state.builds.devices:
		if _world.state.builds.devices[id].kind() == "seat":
			result.append(id)
	return result


func _say(text: String) -> void:
	_world.ask("chat", [text])
	await get_tree().create_timer(float(Net.data["chat_interval_s"]) + 0.1).timeout


func _check(is_right: bool, what: String) -> void:
	print("RIDE TEST %s: %s" % ["ok" if is_right else "WRONG", what])
	if not is_right:
		_failures.append(what)


func _until(is_done: Callable) -> bool:
	var deadline: int = Time.get_ticks_msec() + int(WAIT_SECONDS * 1000.0)
	while not is_done.call():
		if Time.get_ticks_msec() > deadline or (_bot > 0 and not is_bot and not OS.is_process_running(_bot) and not Net.peers.is_empty()):
			return false
		await get_tree().process_frame
	return true
