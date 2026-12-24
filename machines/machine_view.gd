class_name MachineView
extends Node3D
## Shows what the machines are doing: doors that swing, lamps that shine, fires
## and cables. Also says in plain words what a machine is and what's wrong.

const CABLE_COLOR: Color = Color("#2B2A2E")
const CABLE_WIDTH_M: float = 0.035
const CABLE_STEPS: int = 10

var _world: GameWorld
var _builds: BuildState
var _rules: Dictionary
## Doors and lamps, which aren't part of the joined meshes.
var _live: Dictionary[int, MeshInstance3D] = {}
var _swung: Dictionary[int, float] = {}
var _moving_doors: Dictionary[int, bool] = {}
var _cables: Dictionary[int, MeshInstance3D] = {}
## Cables with an end on something that fell are drawn again as it moves.
var _loose_cables: Dictionary[int, bool] = {}
var _lights: Array[OmniLight3D] = []
var _since_lights: float = 1.0
var _cable_material: StandardMaterial3D = StandardMaterial3D.new()

static var _lamp_meshes: Dictionary[Array, ArrayMesh] = {}


func setup(world: GameWorld) -> void:
	_world = world
	_builds = world.state.builds
	_rules = Device.rules()
	_cable_material.albedo_color = CABLE_COLOR
	_cable_material.roughness = 0.6
	_builds.changed.connect(_on_built)
	_builds.device_changed.connect(_on_device_changed)
	_builds.cable_changed.connect(_draw_cable)
	_builds.loose_changed.connect(_on_loose_changed)
	for id: int in _builds.parts:
		_show_live(id)
	for number: int in _builds.cables:
		_draw_cable(number)
	for i: int in int(_rules["lights_shown"]):
		var light: OmniLight3D = OmniLight3D.new()
		light.hide()
		add_child(light)
		_lights.append(light)


func _process(delta: float) -> void:
	if _world == null:
		return
	for id: int in _moving_doors.keys():
		_swing_door(id, delta)
	for number: int in _loose_cables.keys():
		_draw_cable(number)
	_since_lights += delta
	if _since_lights > 0.25:
		_since_lights = 0.0
		_place_lights()


## Where a cable joins a machine: the middle of its top.
static func plug_of(part: Dictionary) -> Vector3:
	return Parts.place_of(part) * Vector3(0.0, Vector3(part["size"]).y * 0.5, 0.0)


## How a door has moved from being closed, seen from the door. 1 is wide open.
static func swing(part: Dictionary, how_far: float) -> Transform3D:
	var hinge: Vector3 = Vector3(-Vector3(part["size"]).x * 0.5, 0.0, 0.0)
	var angle: float = deg_to_rad(float(Device.rules()["door_open_deg"])) * how_far
	return Transform3D(Basis(Vector3.UP, angle), hinge - Basis(Vector3.UP, angle) * hinge)


## What pressing E does to a machine, or "" if nothing.
func action_for(id: int) -> String:
	var device: Device = _builds.devices.get(id)
	if device == null:
		return ""
	match device.kind():
		"door":
			return "Close door" if device.is_open else "Open door"
		"lamp":
			return "Turn off" if device.is_on else "Turn on"
		"crank":
			return "Hold to wind up"
		"station", "chest", "coal", "pump", "battery", "sun", "wind", "water":
			return "Open %s" % Items.name_of(device.item).to_lower()
	return ""


## What a machine is doing, in a few words.
func status_of(id: int) -> String:
	var device: Device = _builds.devices.get(id)
	if device == null:
		return ""
	if not _builds.parts.has(id):
		return "It fell down, so it doesn't work"
	var problem: String = problem_with(id)
	if not problem.is_empty():
		return problem
	match device.kind():
		"battery":
			return "%d%% full%s" % [
				roundi(100.0 * device.charge / float(device.info()["joules"])),
				"" if absf(device.power) < 1.0 else (
					", charging" if device.power > 0.0 else ", giving %d W" % -device.power
				),
			]
		"crank", "sun", "wind", "water", "coal":
			return "Makes %d W, and %d W is used here" % [device.network[0], device.network[1]]
		"station":
			return "Working" if not device.jobs.is_empty() else "Nothing to do"
	return ""


## What stops a machine from doing its work, or "".
func problem_with(id: int) -> String:
	var device: Device = _builds.devices.get(id)
	if device == null or not _builds.parts.has(id):
		return ""
	var at: Vector3 = _builds.parts[id]["pos"]
	match device.kind():
		"water":
			return "" if _world.gen.is_water(at) else "It has to stand in the sea"
		"sun":
			if device.power < 1.0:
				return "No sun" if _world.sky.clock.sun_height() <= 0.02 else "Something covers it"
		"wind":
			if device.power < 1.0:
				return "Something covers it"
		"crank":
			if device.wound <= 0.0:
				return "Wind it up to make power"
		"coal":
			if not device.is_on:
				return "Turned off"
			if device.store.count_of("coal") == 0 and device.fuel <= 0.0:
				return "No coal"
		"pump":
			if not device.is_on:
				return "Turned off"
			if not _world.gen.is_oil_near(at):
				return "It has to stand on an oil spot"
			if device.store.room_for("oil") <= 0:
				return "Full"
		"station":
			if device.jobs.is_empty():
				return ""
			var recipe: Dictionary = _world.rules.recipes[device.jobs[0]["recipe"]]
			if device.store.room_for(recipe["id"]) < int(recipe["makes"]):
				return "Full. Take something out"
	var watts: int = device.info().get("watts", 0)
	var is_wanting: bool = device.is_on if device.kind() in ["lamp", "pump"] else not device.jobs.is_empty()
	if watts > 0 and is_wanting:
		if device.power < 0.01:
			return "No power. It needs %d W" % watts
		if device.power < 0.98:
			return "Only %d%% of the %d W it needs" % [device.power * 100.0, watts]
	return ""


## The cable nearest to the middle of the view within this many metres, or 0.
func cable_in_view(eye: Vector3, way: Vector3, reach: float) -> int:
	var best: int = 0
	var best_width: float = 0.25
	for number: int in _builds.cables:
		var points: PackedVector3Array = path_of(number)
		for i: int in points.size() - 1:
			var near: PackedVector3Array = Geometry3D.get_closest_points_between_segments(
				eye, eye + way * reach, points[i], points[i + 1]
			)
			if near[0].distance_to(near[1]) < best_width:
				best_width = near[0].distance_to(near[1])
				best = number
	return best


func _on_built(removed: Array, added: Array) -> void:
	for part: Dictionary in removed:
		_drop_live(part["id"])
	for part: Dictionary in added:
		_show_live(part["id"])
		if Parts.is_device(part):
			for number: int in _builds.cables_at(part["id"]):
				_draw_cable(number)


func _show_live(id: int) -> void:
	var part: Dictionary = _builds.parts[id]
	if not Parts.is_live(part):
		return
	_drop_live(id)
	var node: MeshInstance3D = MeshInstance3D.new()
	node.visibility_range_end = Parts.rules()["shown_m"]
	node.transform = Parts.place_of(part)
	add_child(node)
	_live[id] = node
	_refresh_live(id, true)


func _drop_live(id: int) -> void:
	if _live.has(id):
		_live[id].queue_free()
		_live.erase(id)
		_moving_doors.erase(id)
		_swung.erase(id)


func _on_device_changed(id: int) -> void:
	_refresh_live(id, false)


func _refresh_live(id: int, is_new: bool) -> void:
	if not _live.has(id):
		return
	var device: Device = _builds.devices.get(id)
	var part: Dictionary = _builds.parts[id]
	var is_lit: bool = device != null and _is_shining(device)
	_live[id].mesh = _mesh_for(part, is_lit)
	if device != null and device.kind() == "door":
		if is_new:
			_swung[id] = float(device.is_open)
			_live[id].transform = Parts.place_of(part) * swing(part, _swung[id])
		elif _swung.get(id, 0.0) != float(device.is_open):
			_moving_doors[id] = true


func _swing_door(id: int, delta: float) -> void:
	var goal: float = float(_builds.devices.has(id) and _builds.devices[id].is_open)
	var step: float = delta * float(_rules["door_degrees_per_s"]) / float(_rules["door_open_deg"])
	_swung[id] = move_toward(_swung.get(id, 0.0), goal, step)
	_live[id].transform = Parts.place_of(_builds.parts[id]) * swing(_builds.parts[id], _swung[id])
	if _swung[id] == goal:
		_moving_doors.erase(id)


func _is_shining(device: Device) -> bool:
	return device.kind() == "fire" or (
		device.kind() == "lamp" and device.is_on and device.power > 0.02
	)


# The nearest lamps and fires give real light.
func _place_lights() -> void:
	var near: Array[Array] = []
	var most: float = _rules["lights_within_m"]
	for id: int in _builds.devices:
		var device: Device = _builds.devices[id]
		if device.info().has("light") and _builds.parts.has(id) and _is_shining(device):
			var distance: float = _world.player.position.distance_to(_builds.parts[id]["pos"])
			if distance < most:
				near.append([distance, id])
	near.sort()
	for i: int in _lights.size():
		var light: OmniLight3D = _lights[i]
		light.visible = i < near.size()
		if not light.visible:
			continue
		var device: Device = _builds.devices[near[i][1]]
		var look: Dictionary = device.info()["light"]
		var strength: float = 1.0 if device.kind() == "fire" else device.power
		light.position = Vector3(_builds.parts[near[i][1]]["pos"]) + Vector3.UP * 0.1
		light.light_energy = float(look["energy"]) * strength
		light.omni_range = look["range_m"]
		light.light_color = Color.html(look["color"])


func _mesh_for(part: Dictionary, is_lit: bool) -> ArrayMesh:
	var key: Array = [part["mat"], part["size"], is_lit]
	if not _lamp_meshes.has(key):
		var alone: Dictionary = part.duplicate()
		alone["pos"] = Vector3.ZERO
		alone["rot"] = Quaternion.IDENTITY
		var joined: Array[Array] = PartMeshes.join([alone], Vector3.ZERO)
		if not is_lit:
			# A lamp that's off is only pale.
			var kinds: PackedVector2Array = joined[0][Mesh.ARRAY_TEX_UV2]
			for i: int in kinds.size():
				if int(kinds[i].y) == PartMeshes.FINISHES.find("glow"):
					kinds[i].y = 0.0
			joined[0][Mesh.ARRAY_TEX_UV2] = kinds
		_lamp_meshes[key] = PartMeshes.to_mesh(joined)
	return _lamp_meshes[key]


func _on_loose_changed(_number: int) -> void:
	for number: int in _builds.cables:
		_draw_cable(number)


func _draw_cable(number: int) -> void:
	if not _builds.cables.has(number):
		if _cables.has(number):
			_cables[number].queue_free()
			_cables.erase(number)
		_loose_cables.erase(number)
		return
	if not _cables.has(number):
		_cables[number] = MeshInstance3D.new()
		_cables[number].visibility_range_end = _rules["cable_shown_m"]
		_cables[number].material_override = _cable_material
		add_child(_cables[number])
	var cable: Dictionary = _builds.cables[number]
	if _builds.loose_with(cable["a"]) > 0 or _builds.loose_with(cable["b"]) > 0:
		_loose_cables[number] = true
	else:
		_loose_cables.erase(number)
	var points: PackedVector3Array = path_of(number)
	_cables[number].visible = not points.is_empty()
	if not points.is_empty():
		_cables[number].position = points[0]
		_cables[number].mesh = cable_mesh(points)


## Where a cable runs now, from one end to the other.
func path_of(number: int) -> PackedVector3Array:
	var a: Dictionary = _builds.part_now(_builds.cables[number]["a"])
	var b: Dictionary = _builds.part_now(_builds.cables[number]["b"])
	if a.is_empty() or b.is_empty():
		return PackedVector3Array()
	return cable_path(plug_of(a), plug_of(b))


## Points along a cable that hangs a little between two places.
static func cable_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var result: PackedVector3Array = []
	var sag: float = minf(from.distance_to(to) * 0.08, 0.8)
	for i: int in CABLE_STEPS + 1:
		var along: float = float(i) / CABLE_STEPS
		result.append(from.lerp(to, along) + Vector3.DOWN * sag * 4.0 * along * (1.0 - along))
	return result


## A thin square tube along these points, measured from the first.
static func cable_mesh(points: PackedVector3Array) -> ArrayMesh:
	var surface: SurfaceTool = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var way: Vector3 = points[0].direction_to(points[-1])
	var side: Vector3 = way.cross(Vector3.UP if absf(way.y) < 0.9 else Vector3.RIGHT).normalized()
	var up: Vector3 = side.cross(way).normalized()
	for i: int in points.size() - 1:
		for k: int in 4:
			var out: Vector3 = side.rotated(way, TAU * k / 4.0) if way != Vector3.ZERO else up
			var next: Vector3 = side.rotated(way, TAU * (k + 1) / 4.0) if way != Vector3.ZERO else side
			var a: Vector3 = points[i] - points[0]
			var b: Vector3 = points[i + 1] - points[0]
			var width: float = CABLE_WIDTH_M * 0.7
			surface.set_normal((out + next).normalized())
			for corner: Vector3 in [
				a + out * width, b + next * width, a + next * width,
				a + out * width, b + out * width, b + next * width,
			]:
				surface.add_vertex(corner)
	return surface.commit()
