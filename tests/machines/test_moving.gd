extends "res://tests/in_world.gd"
## Karts, lifts, doors and everything else that moves.


func test_a_kart_drives() -> void:
	spot.y = world.gen.height_at(spot.x, spot.z) - 0.1
	var ids: Array[int] = _example("kart")
	_set_free(ids[0])
	assert_eq(built.rigs[ids[0]].size(), 1, "all of it is one body")
	await wait_physics_frames(90)
	var start: Vector3 = _place(ids[1])
	gut.p("at rest: %s, tilt %s" % [start - spot, Basis(built.part_now(ids[1])["rot"]).y])
	assert_between(world.ground_distance(start), 0.05, 0.9, "it stands on its wheels")
	assert_gt(Basis(built.part_now(ids[1])["rot"]).y.y, 0.9, "upright")
	await wait_physics_frames(60)
	assert_lt(_place(ids[1]).distance_to(start), 0.1, "and stays there")

	_stand(start - spot + Vector3(1.5, 0.5, 0.5))
	assert_eq(_ask(ME, "switch", [ids[6]]), "")
	assert_eq(world.player.seat, ids[6])
	world.player.auto_move = Vector2(0, -1)
	var fastest: float = 0.0
	for i: int in 24:
		await wait_physics_frames(10)
		fastest = maxf(fastest, world.builds.loose.body_of(built.loose_with(ids[1])).linear_velocity.length())
	gut.p("after 4 s: %s, fastest %.1f m/s, up %s" % [
		_place(ids[1]) - start, fastest, Basis(built.part_now(ids[1])["rot"]).y])
	assert_gt((start - _place(ids[1])).z, 10.0, "forward is where the seat faces")
	assert_gt(fastest, 6.0)
	assert_lt(world.player.position.distance_to(_place(ids[6])), 1.5, "the driver comes along")
	assert_lt(built.devices[ids[9]].charge, 200000.0, "it uses the battery")

	var ahead: Vector3 = Basis(built.part_now(ids[1])["rot"]) * Vector3.FORWARD
	world.player.auto_move = Vector2(1, -0.5)
	await wait_physics_frames(60)
	var turned: float = ahead.signed_angle_to(Basis(built.part_now(ids[1])["rot"]) * Vector3.FORWARD, Vector3.UP)
	gut.p("turned %.2f" % turned)
	assert_lt(turned, -0.3, "right is clockwise")
	assert_gt(Basis(built.part_now(ids[1])["rot"]).y.y, 0.7, "still upright")

	world.player.auto_move = Vector2.ZERO
	assert_eq(_ask(ME, "get_up"), "")
	assert_eq(world.player.seat, 0)
	await wait_physics_frames(200)
	var body: LooseBuild = world.builds.loose.body_of(built.loose_with(ids[1]))
	assert_lt(body.linear_velocity.length(), 0.3, "nobody drives, so it stops")
	_set_free(ids[0])
	assert_true(built.rigs.is_empty())
	assert_almost_eq(_place(ids[1]), spot + Vector3(0, 0.7, 0), Vector3.ONE * 0.001, "back on its stand")


func test_a_lift_goes_up_and_down() -> void:
	var ids: Array[int] = _example("lift")
	_set_free(ids[1])
	_stand(Vector3(0, 1.3, 0))
	await wait_physics_frames(60)
	assert_almost_eq(_place(ids[2]).y, spot.y + 1.1, 0.05, "it stays down until it's told")
	assert_eq(_ask(ME, "switch", [ids[4]]), "")
	await wait_physics_frames(260)
	gut.p("up: %s, player %s" % [_place(ids[2]) - spot, world.player.position - spot])
	assert_almost_eq(_place(ids[2]).y, spot.y + 4.1, 0.05)
	assert_almost_eq(world.player.position.y, spot.y + 4.2, 0.1, "with the player on it")
	built.devices[ids[4]].is_on = false
	await wait_physics_frames(260)
	assert_almost_eq(_place(ids[2]).y, spot.y + 1.1, 0.05)


func test_a_secret_door_opens_for_the_code() -> void:
	var ids: Array[int] = _example("secret_door")
	_set_free(ids[1])
	_stand(Vector3(0.6, 0.55, -1.5))
	await wait_physics_frames(60)
	var shut: Vector3 = _place(ids[3])
	assert_almost_eq(shut, spot + Vector3(0, 1.5, 0), Vector3.ONE * 0.03)
	assert_eq(_ask(ME, "enter_code", [ids[10], "9999"]), MachineHost.WRONG_CODE)
	assert_eq(_ask(ME, "enter_code", [ids[10], ExampleBuilds.CODE]), "")
	await wait_physics_frames(120)
	gut.p("open: %s" % (_place(ids[3]) - shut))
	assert_almost_eq(_place(ids[3]).x, shut.x - 1.0, 0.05, "it slides away")
	_stand(Vector3(0, 0.55, -1.2))
	world.player.auto_move = Vector2(0, 1)
	world.player.rotation.y = 0.0
	await wait_physics_frames(40)
	world.player.auto_move = Vector2.ZERO
	assert_gt(world.player.position.z, spot.z + 0.4, "and lets the player through")
	built.devices[ids[10]].wound = 0.0
	await wait_physics_frames(120)
	assert_almost_eq(_place(ids[3]).x, shut.x, 0.05)


func test_each_joint_moves_only_its_own_way() -> void:
	# On top of a high post, so that nothing touches the ground.
	var parts: Array = [_block(Vector3(8, 1, 1), Vector3(0, 0, 0)), _block(Vector3(8, 0.5, 1), Vector3(0, 3.25, 0))]
	parts.append(_block(Vector3(0.5, 2.6, 1), Vector3(-3.75, 1.75, 0)))
	var hanging: Dictionary[String, float] = {
		"ball_joint": -2.5, "rope": -1.0, "spring": 0.5, "wheel_axle": 2.0, "small_motor": 3.3,
	}
	var joints: Dictionary[String, int] = {}
	for item: String in hanging:
		var height: float = Device.info_of(item)["size"][1]
		parts.append(_machine(item, Vector3(hanging[item], 3.0 - height / 2.0, 0), Vector3.DOWN))
		joints[item] = parts.size() - 1
		parts.append(_block(Vector3(0.5, 0.4, 0.5), Vector3(hanging[item], 2.8 - height, 0), -parts.size()))
	var ids: Array[int] = _build(parts)
	var starts: Dictionary[String, Vector3] = {}
	for item: String in joints:
		if item == "small_motor":
			_device(ids[joints[item]]).power = 1.0
		_set_free(ids[joints[item]])
		starts[item] = _place(ids[joints[item] + 1])
	world.state.set_creative(true, true)
	await wait_physics_frames(30)
	for item: String in joints:
		var body: LooseBuild = world.builds.loose.body_of(built.loose_with(ids[joints[item] + 1]))
		if item != "small_motor":
			body.apply_impulse(Vector3(0, 0, 60))
			body.apply_torque_impulse(Vector3(0, 5, 0))
	await wait_physics_frames(20)
	var moved: Dictionary[String, Vector3] = {}
	for item: String in joints:
		moved[item] = _place(ids[joints[item] + 1]) - starts[item]
		gut.p("%s moved %s, turned %s" % [item, moved[item], Basis(built.part_now(ids[joints[item] + 1])["rot"]).get_euler()])
	assert_gt(moved["rope"].z, 0.15, "a rope swings")
	assert_gt(moved["ball_joint"].z, 0.03)
	assert_lt(absf(moved["spring"].z), 0.02, "a spring only goes up and down")
	assert_lt(moved["wheel_axle"].length(), 0.02, "an axle only turns")
	assert_lt(moved["small_motor"].length(), 0.02)
	assert_lt(absf(moved["spring"].y), 0.1, "a spring holds what's on it")
	var turned: Vector3 = Basis(built.part_now(ids[joints["wheel_axle"] + 1])["rot"]).x
	assert_gt(absf(turned.z), 0.05, "the axle did turn")
	var motor: Rigs.Link = world.builds.rigs.link_of(ids[joints["small_motor"]])
	_choose(ids[joints["small_motor"]], "speed", "60")
	await wait_physics_frames(2)
	motor = world.builds.rigs.link_of(ids[joints["small_motor"]])
	assert_almost_eq(motor.angle(), 0.0, 0.05, "without a signal a motor stands still")
	var lever: int = _build([_machine("lever", Vector3(3, 0.7, 0))])[0]
	_wire(lever, ids[joints["small_motor"]], "run")
	_ask_near(lever, "switch", [lever])
	await wait_physics_frames(60)
	assert_almost_eq(motor.to.angular_velocity.length(), TAU, 0.3, "60 turns a minute")
	_choose(ids[joints["small_motor"]], "mode", "angle")
	await wait_physics_frames(120)
	assert_almost_eq(rad_to_deg(world.builds.rigs.link_of(ids[joints["small_motor"]]).angle()), 90.0, 3.0)
	for item: String in joints:
		_set_free(ids[joints[item]])
		assert_almost_eq(_place(ids[joints[item] + 1]), starts[item], Vector3.ONE * 0.001, "%s goes back" % item)


func test_a_hinged_door_opens_when_pushed() -> void:
	var hinge: Dictionary = _machine("hinge", Vector3(-0.6, 1.5, 0), Vector3.RIGHT)
	hinge["rot"] = Parts.mounted(Vector3.RIGHT, Quaternion(Vector3.UP, PI / 2.0))
	var ids: Array[int] = _build([
		_block(Vector3(6, 1, 6), Vector3.ZERO), _block(Vector3(1, 2, 0.2), Vector3(-1.2, 1.5, 0)),
		hinge, _block(Vector3(1, 1.9, 0.1), Vector3(0.0, 1.5, 0), -3),
	])
	assert_almost_eq(absf(Basis(built.parts[ids[2]]["rot"]).x.y), 1.0, 0.001, "the hinge is upright")
	_set_free(ids[2])
	_stand(Vector3(0.2, 0.55, 1.5))
	await wait_physics_frames(60)
	world.player.rotation.y = 0.0
	world.player.auto_move = Vector2(0, -1)
	await wait_physics_frames(120)
	world.player.auto_move = Vector2.ZERO
	gut.p("player %s, door %s" % [world.player.position - spot, _place(ids[3]) - spot])
	assert_lt(world.player.position.z, spot.z - 0.5, "the player walked through")


func test_what_runs_cant_be_changed_or_lost() -> void:
	var ids: Array[int] = _example("lift")
	assert_eq(_ask(ME, "undo"), "", "the power cable goes")
	assert_eq(_ask(ME, "redo"), "")
	_set_free(ids[1])
	assert_eq(_ask(ME, "build", [[ids[2]], []]), BuildHost.RUNNING)
	assert_eq(_ask(ME, "build", [[ids[1]], []]), BuildHost.RUNNING)
	assert_eq(_ask(ME, "build", [[], [_block(Vector3.ONE, Vector3(0, 1.7, 0), ids[1])]]), BuildHost.NOT_HELD)
	assert_eq(_ask(ANA, "switch", [ids[1]]), Host.TOO_FAR)
	# The floor goes, so everything falls. Nothing may be left without a holder.
	assert_eq(_ask(ME, "build", [[ids[0]], []]), "")
	assert_true(built.rigs.is_empty(), "what it hung from fell")
	assert_eq(built.loose.size(), 4)
	await wait_physics_frames(30)
	assert_eq(_ask(ME, "undo"), "", "undo brings back what fell")
	assert_true(built.parts.has(ids[1]))


func test_undo_with_a_joint() -> void:
	var ids: Array[int] = _build([
		_block(Vector3(3, 1, 3), Vector3.ZERO), _machine("piston", Vector3(0, 0.75, 0)),
		_block(Vector3(1, 0.2, 1), Vector3(0, 1.1, 0), -2),
	])
	assert_eq(_ask(ME, "build", [[ids[1]], []]), "")
	assert_false(built.parts.has(ids[2]), "nothing holds it now")
	assert_eq(_ask(ME, "undo"), "")
	assert_eq(int(built.parts[ids[2]]["on"]), ids[1])
	_set_free(ids[1])
	assert_eq(built.rigs[ids[1]].size(), 1)
	# A joint that isn't there can't hold anything.
	assert_eq(_ask(ME, "build", [[], [_block(Vector3.ONE, Vector3(0, 1, 2), 99999)]]), Host.NOT_POSSIBLE)
	assert_eq(_ask(ME, "build", [[], [_block(Vector3.ONE, Vector3(0, 1, 2), -1)]]), Host.NOT_POSSIBLE)
	assert_eq(_ask(ME, "build", [[], [_block(Vector3.ONE, Vector3(0, 1, 2), -7)]]), Host.NOT_POSSIBLE)


func test_running_things_are_saved() -> void:
	spot.y = world.gen.height_at(spot.x, spot.z) - 0.1
	var ids: Array[int] = _example("kart")
	_set_free(ids[0])
	await wait_physics_frames(60)
	var now: Vector3 = _place(ids[1])
	var loaded: WorldState = WorldState.decode(WorldState.encode(world.state.snapshot(world.gen.chunk_size)))
	assert_eq(loaded.builds.rigs[ids[0]].size(), 1)
	assert_almost_eq(Vector3(loaded.builds.part_now(ids[1])["pos"]), now, Vector3.ONE * 0.001)
	assert_eq(loaded.builds.root_of(ids[2]), ids[0])


func test_who_may_use_a_vehicle() -> void:
	spot.y = world.gen.height_at(spot.x, spot.z) - 0.1
	var ids: Array[int] = _example("kart")
	var ana: PlayerState = world.state.player(ANA)
	ana.position = spot + Vector3(1.5, 0.5, 0)
	world.state.land.take(home, ME, 0, 0, true)
	assert_eq(_ask(ANA, "switch", [ids[0]]), MachineHost.NOT_SHARED)
	_set_free(ids[0])
	assert_eq(_ask(ANA, "switch", [ids[7]]), MachineHost.NOT_SHARED)
	_stand(Vector3(1.5, 0.5, 0))
	assert_eq(_ask(ME, "share", [ids[7], true]), "")
	assert_eq(_ask(ANA, "switch", [ids[7]]), "", "a shared seat is for everyone")
	assert_eq(_ask(ME, "switch", [ids[7]]), RigHost.TAKEN)
	assert_eq(_ask(ME, "switch", [ids[0]]), RigHost.SOMEONE_SITS)
	assert_eq(_ask(ANA, "get_up"), "")
	assert_eq(_ask(ANA, "get_up"), Host.NOT_POSSIBLE)
	assert_eq(_ask(ANA, "set_up", [ids[2], "drives", "no"]), MachineHost.NOT_SHARED)
	# A cable to the house would be torn off.
	assert_eq(_ask(ME, "switch", [ids[0]]), "")
	var house: int = _build([_block(Vector3(1, 1, 1), Vector3(3, 0, 0)), _machine("battery", Vector3(3, 0.9, 0))])[1]
	bag.add("copper_wire", 20)
	assert_eq(_ask(ME, "cable", [house, ids[9]]), "")
	assert_eq(_ask(ME, "switch", [ids[0]]), RigHost.STILL_WIRED)
	assert_eq(_ask(ME, "undo"), "")
	assert_eq(_ask(ME, "cable", [house, ids[0]]), "")
	_device(house).charge = 100000.0
	_device(ids[9]).charge = 0.0
	assert_true([house, ids[9]].all(func(id: int) -> bool: return _shares_power(id, ids[0])), "the stand charges it")
	assert_eq(_ask(ME, "switch", [ids[0]]), "")
	assert_false(_shares_power(house, ids[9]), "but not from afar")


func _shares_power(a: int, b: int) -> bool:
	world.host.machines.tick(0.25)
	return world.host.machines._groups.any(func(group: Array) -> bool: return a in group and b in group)
