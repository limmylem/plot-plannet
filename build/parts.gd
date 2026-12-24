class_name Parts
extends RefCounted
## What a part is, and what can be worked out from one. A part is a Dictionary
## that is never changed after it's made; a changed part replaces the old one:
## {"id", "shape", "mat", "size": Vector3, "pos": Vector3, "rot": Quaternion,
## "color": 0xRRGGBB, "finish", "cost": units}, and for some also "points" (a
## drawn outline), "cuts" (holes, as {"shape", "size", "pos", "rot"} seen from the
## part), "mesh" (what is left of the part after its cuts) and "paints" (pictures
## on its flat sides, see Pictures).
##
## A machine is a part too, with the shape "device". Its "mat" is the item it's
## made from, and it costs one of those. What it does is kept in a Device.
##
## A part with "on" belongs to the moving side of a joint: that is the joint's id.

const SHAPES_PATH: String = "res://data/shapes.json"
const RULES_PATH: String = "res://data/building.json"
const MOVING_PATH: String = "res://data/moving.json"
const DEVICE: String = "device"
const FARTHEST_M: float = 100000.0

static var _shapes: Dictionary = {}
static var _rules: Dictionary = {}
static var _moving: Dictionary = {}


static func shapes() -> Dictionary:
	if _shapes.is_empty():
		_shapes = DataFile.load_dict(SHAPES_PATH)["shapes"]
	return _shapes


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = DataFile.load_dict(RULES_PATH)
	return _rules


## The numbers for everything that moves.
static func moving() -> Dictionary:
	if _moving.is_empty():
		_moving = DataFile.load_dict(MOVING_PATH)
	return _moving


static func kind_of(shape: String) -> String:
	if shape == DEVICE:
		return DEVICE
	return shapes()[shape]["kind"]


static func is_device(part: Dictionary) -> bool:
	# Requests from friends can hold anything, so look at the type first.
	var shape: Variant = part.get("shape")
	return shape is String and shape == DEVICE


## True for machines that move or change their look, so they're drawn separately.
static func is_live(part: Dictionary) -> bool:
	return is_device(part) and Device.info_of(part["mat"])["kind"] in ["door", "lamp", "wheel", "joint"]


## How something stands on a surface that faces this way. On a wall, its front
## points up, so that a keypad can be read.
static func mounted(normal: Vector3, turned: Quaternion) -> Quaternion:
	if normal.y > 0.999:
		return turned
	if normal.y < -0.999:
		return (Quaternion(Vector3.RIGHT, PI) * turned).normalized()
	if absf(normal.y) < 0.01:
		var wall: Basis = Basis(Vector3.UP.cross(normal), normal, Vector3.DOWN).orthonormalized()
		return (wall.get_rotation_quaternion() * turned).normalized()
	return (Quaternion(Vector3.UP, normal) * turned).normalized()


static func is_joint(part: Dictionary) -> bool:
	return is_device(part) and Device.info_of(part["mat"])["kind"] == "joint"


## True if two parts that touch are held together: they're on the same side of
## every joint, or one is the joint that the other is on.
static func can_weld(a: Dictionary, b: Dictionary) -> bool:
	var on_a: int = a.get("on", 0)
	var on_b: int = b.get("on", 0)
	return on_a == on_b or on_a == int(b["id"]) or on_b == int(a["id"])


static func name_of(part: Dictionary) -> String:
	return Items.name_of(part["mat"]) if is_device(part) else shapes()[part["shape"]]["name"]


## The smallest and largest a machine can be made.
static func device_limits(item: String) -> Array[Vector3]:
	var info: Dictionary = Device.info_of(item)
	var size: Vector3 = DataFile.to_vector3(info["size"])
	return [
		(size * float(info["smallest"])).max(Vector3.ONE * float(rules()["smallest_m"])),
		(size * float(info["largest"])).min(Vector3.ONE * float(rules()["largest_m"])),
	]


static func is_drawn(shape: String) -> bool:
	return shape in ["pull", "spin"]


static func place_of(part: Dictionary) -> Transform3D:
	return Transform3D(Basis(part["rot"]), part["pos"])


## The upright box around a part, in the world.
static func bounds(part: Dictionary) -> AABB:
	return place_of(part) * PartShape.of(part).box


## Units of material for a part: 20 for each solid m³, rounded up, at least 1.
static func cost_of(part: Dictionary) -> int:
	if is_device(part):
		return 1
	return maxi(1, ceili(PartShape.of(part).volume * float(rules()["units_per_m3"]) - 0.002))


## In kilograms.
static func mass_of(part: Dictionary) -> float:
	if is_device(part):
		return Device.info_of(part["mat"])["mass"]
	return PartShape.of(part).volume * float(Items.materials()[part["mat"]]["density"])


## Units of each material that these parts cost together.
static func costs(parts: Array) -> Dictionary[String, int]:
	var result: Dictionary[String, int] = {}
	for part: Dictionary in parts:
		result[part["mat"]] = result.get(part["mat"], 0) + int(part["cost"])
	return result


## Rebuilds a part from something another computer sent, taking only what makes
## sense. Returns {} if it isn't a possible part. Cuts are worked out again here,
## so nobody can send a part that is bigger than what it costs.
static func clean(raw: Variant, scene: Node) -> Dictionary:
	var part: Dictionary = _clean_part(raw, scene)
	if part.is_empty() or not raw.has("on"):
		return part
	if not raw["on"] is int:
		return {}
	if raw["on"] != 0:
		part["on"] = raw["on"]
	return part


static func _clean_part(raw: Variant, scene: Node) -> Dictionary:
	if raw is Dictionary and is_device(raw):
		return _clean_device(raw)
	var part: Dictionary = _clean_shape(raw)
	if part.is_empty():
		return {}
	var mat: Variant = raw.get("mat")
	var finish: Variant = raw.get("finish")
	var color: Variant = raw.get("color")
	if not mat is String or not finish is String or not color is int:
		return {}
	if not Items.is_material(mat) or Items.materials()[mat].get("is_liquid", false):
		return {}
	if not rules()["finishes"].has(finish):
		return {}
	part["mat"] = mat
	part["finish"] = finish
	part["color"] = int(color) & 0xFFFFFF
	var cuts: Variant = raw.get("cuts", [])
	if not cuts is Array or cuts.size() > int(rules()["most_cuts"]):
		return {}
	if not cuts.is_empty():
		var clean_cuts: Array[Dictionary] = []
		for cut: Variant in cuts:
			clean_cuts.append(_clean_shape(cut))
			if clean_cuts[-1].is_empty():
				return {}
		part["cuts"] = clean_cuts
		var mesh: PackedVector3Array = carve(part, scene)
		if mesh.is_empty():
			return {}
		part["mesh"] = mesh
	part["cost"] = cost_of(part)
	if raw.has("paints"):
		var paints: Variant = Pictures.clean(raw["paints"], part)
		if paints == null:
			return {}
		if not paints.is_empty():
			part["paints"] = paints
	return part


## What is left of a part after its cuts, as triangles. Empty if nothing is.
static func carve(part: Dictionary, scene: Node) -> PackedVector3Array:
	var whole: Dictionary = part.duplicate()
	whole.erase("mesh")
	# The cutting tool only works on nodes that are in the scene.
	var base: CSGMesh3D = _csg(whole)
	for cut: Dictionary in part["cuts"]:
		var hole: CSGMesh3D = _csg(cut)
		hole.operation = CSGShape3D.OPERATION_SUBTRACTION
		hole.transform = place_of(cut)
		base.add_child(hole)
	base.visible = false
	scene.add_child(base)
	# Without this it would only be worked out in the next frame.
	base.call(&"_update_shape")
	var mesh: ArrayMesh = base.bake_static_mesh()
	base.free()
	if mesh == null or mesh.get_surface_count() == 0:
		return PackedVector3Array()
	var tris: PackedVector3Array = mesh.get_faces()
	var smallest: float = 0.5 / float(rules()["units_per_m3"]) * 0.01
	return tris if ShapeSolids.volume(tris) > smallest else PackedVector3Array()


## The same part on the other side of an upright mirror. "axis" is 0 for a mirror
## that faces along x and 2 for one that faces along z.
static func mirrored(part: Dictionary, axis: int, at: float) -> Dictionary:
	var flip: Vector3 = Vector3.ONE
	flip[axis] = -1.0
	var result: Dictionary = _reflected(part, Basis.from_scale(flip))
	result["pos"][axis] += 2.0 * at
	if part.has("cuts"):
		# Seen from the part itself, only its own mirror side changed.
		var own: Basis = _own_mirror(part["shape"])
		var cuts: Array[Dictionary] = []
		for cut: Dictionary in part["cuts"]:
			cuts.append(_reflected(cut, own))
		result["cuts"] = cuts
		if part.has("mesh"):
			var mesh: PackedVector3Array = Transform3D(own, Vector3.ZERO) * part["mesh"]
			mesh.reverse()
			result["mesh"] = mesh
	if part.has("paints"):
		# A picture stays readable, only its place is mirrored.
		var side: Basis = _own_mirror(part["shape"])
		var paints: Array[Dictionary] = []
		for paint: Dictionary in part["paints"]:
			var moved_paint: Dictionary = paint.duplicate()
			moved_paint["face"] = side * Vector3(paint["face"])
			moved_paint["up"] = side * Vector3(paint["up"])
			paints.append(moved_paint)
		result["paints"] = paints
	return result


## Moves a part as if it were stuck to something that moved this way.
static func moved(part: Dictionary, by: Transform3D) -> Dictionary:
	var result: Dictionary = part.duplicate()
	result["pos"] = by * Vector3(part["pos"])
	result["rot"] = (by.basis.get_rotation_quaternion() * Quaternion(part["rot"])).normalized()
	return result


static func is_same_place(a: Dictionary, b: Dictionary) -> bool:
	return (
		Vector3(a["pos"]).distance_to(b["pos"]) < 0.005 and a["shape"] == b["shape"]
		and Vector3(a["size"]).is_equal_approx(b["size"])
		and absf(Quaternion(a["rot"]).dot(b["rot"])) > 0.9999
		and a.get("points") == b.get("points") and a.get("cuts", []).size() == b.get("cuts", []).size()
	)


static func _clean_device(raw: Dictionary) -> Dictionary:
	var like_block: Dictionary = raw.duplicate()
	like_block["shape"] = "block"
	for key: String in ["points", "cuts", "mesh"]:
		like_block.erase(key)
	like_block["mat"] = "stone"
	like_block["finish"] = "matte"
	like_block["color"] = 0xFFFFFF
	var part: Dictionary = _clean_shape(like_block)
	var item: Variant = raw.get("mat")
	if part.is_empty() or not item is String or not Device.is_device(item):
		return {}
	var limits: Array[Vector3] = device_limits(item)
	for axis: int in 3:
		if part["size"][axis] < limits[0][axis] - 0.002 or part["size"][axis] > limits[1][axis] + 0.002:
			return {}
	part.merge({"shape": DEVICE, "mat": item, "finish": "matte", "color": 0xFFFFFF, "cost": 1}, true)
	return part


static func _clean_shape(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var shape: Variant = raw.get("shape")
	var size: Variant = raw.get("size")
	var pos: Variant = raw.get("pos")
	var rot: Variant = raw.get("rot")
	if not shape is String or not size is Vector3 or not pos is Vector3 or not rot is Quaternion:
		return {}
	if not shapes().has(shape) or not size.is_finite() or not pos.is_finite() or not rot.is_finite():
		return {}
	if pos.length() > FARTHEST_M or absf(rot.length() - 1.0) > 0.01:
		return {}
	for axis: int in 3:
		if size[axis] < rules()["smallest_m"] - 0.0001 or size[axis] > rules()["largest_m"] + 0.0001:
			return {}
	var part: Dictionary = {"shape": shape, "size": size, "pos": pos, "rot": rot.normalized()}
	if is_drawn(shape):
		var points: Variant = raw.get("points")
		if not points is PackedVector2Array or not ShapeSolids.problem_with(shape, points).is_empty():
			return {}
		part["points"] = points
	return part


static func _csg(part: Dictionary) -> CSGMesh3D:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PartShape.of(part).tris
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node: CSGMesh3D = CSGMesh3D.new()
	node.mesh = mesh
	return node


static func _reflected(part: Dictionary, flip: Basis) -> Dictionary:
	var result: Dictionary = part.duplicate()
	var own: Basis = _own_mirror(part["shape"])
	result["pos"] = flip * Vector3(part["pos"])
	result["rot"] = (flip * Basis(part["rot"]) * own).get_rotation_quaternion()
	if kind_of(part["shape"]) == "corner_wedge":
		var size: Vector3 = part["size"]
		result["size"] = Vector3(size.z, size.y, size.x)
	return result


# Every shape looks the same in a mirror held the right way. This is that way.
static func _own_mirror(shape: String) -> Basis:
	match kind_of(shape):
		DEVICE:
			return Basis.from_scale(Vector3(-1, 1, 1))
		"corner_wedge":
			return Basis(Vector3.BACK, Vector3.UP, Vector3.RIGHT)
		"cylinder", "cone", "tube", "sphere", "half_sphere", "spin":
			return Basis.from_scale(Vector3(-1, 1, 1))
	return Basis.from_scale(Vector3(1, 1, -1))
