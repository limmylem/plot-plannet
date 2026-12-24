class_name PartShape
extends RefCounted
## Everything worked out from a part's shape and size: its solid, its look, and
## its physics shapes. Parts with the same shape share one of these.

const MOST_KEPT: int = 3000

static var _kept: Dictionary[Array, PartShape] = {}
static var _lock: Mutex = Mutex.new()

## The solid, in metres around the part's middle.
var tris: PackedVector3Array
var volume: float
var box: AABB
var is_convex: bool
## What gets drawn, which can have bevels that the solid hasn't.
var look: PackedVector3Array
var look_normals: PackedVector3Array
## Metres along the grain and across it.
var look_grain: PackedVector2Array
## Only for machines, whose pieces differ: colour, and grain with finish.
var look_colors: PackedColorArray
var look_kinds: PackedVector2Array
## Where each piece of a machine ends in "look", and which part of a joint it is:
## "" stays, "head" moves, and "stretch" reaches from one to the other.
var pieces: Array[Array] = []

var _kind: String
## For a designed item, its id.
var _pieces_of: String = ""
var _size: Vector3
var _corners: PackedVector3Array
var _solid: Shape3D
var _hull: Shape3D
var _probes: Array[Shape3D] = []
var _samples: PackedVector3Array


static func of(part: Dictionary) -> PartShape:
	var key: Array = [
		Parts.kind_of(part["shape"]) + (":" + str(part["mat"]) if Parts.is_device(part) else ""), part["size"], part.get("points", PackedVector2Array()),
		part.get("mesh", PackedVector3Array()),
	]
	_lock.lock()
	var found: PartShape = _kept.get(key)
	_lock.unlock()
	if found == null:
		found = PartShape.new(key[0], key[1], key[2], key[3])
		_lock.lock()
		if _kept.size() > MOST_KEPT:
			_kept.clear()
		_kept[key] = found
		_lock.unlock()
	return found


func _init(
	kind: String, size: Vector3, points: PackedVector2Array, mesh: PackedVector3Array
) -> void:
	var item: String = kind.get_slice(":", 1) if ":" in kind else ""
	if not item.is_empty():
		kind = "block"
	_kind = kind
	_size = size
	is_convex = mesh.is_empty() and ShapeSolids.is_convex(kind)
	tris = mesh
	if mesh.is_empty():
		tris = Transform3D(Basis.from_scale(size), Vector3.ZERO) * ShapeSolids.triangles(kind, points)
	if Items.is_design(item):
		# As solid as its pieces, so that there's room under a table.
		is_convex = false
		tris = []
		for piece: Dictionary in Items.items()[item]["parts"]:
			tris.append_array(Parts.place_of(piece) * PartShape.of(piece).tris)
	volume = ShapeSolids.volume(tris)
	var seen: Dictionary[Vector3, bool] = {}
	for corner: Vector3 in tris:
		seen[corner] = true
	_corners = PackedVector3Array(seen.keys())
	box = AABB(_corners[0] if not _corners.is_empty() else Vector3.ZERO, Vector3.ZERO)
	for corner: Vector3 in _corners:
		box = box.expand(corner)
	look = tris
	if Items.is_design(item):
		_build_design(item)
	elif not item.is_empty():
		_build_machine(item)
	elif mesh.is_empty() and kind in ["block", "wedge", "corner_wedge"]:
		look = _bevelled(ShapeSolids.faces(kind))
	_dress()


## Every corner once.
func corners() -> PackedVector3Array:
	return _corners


## The shape for a part that stays put. Exact.
func solid() -> Shape3D:
	if _solid == null:
		if is_convex:
			_solid = hull()
		else:
			var exact: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
			exact.backface_collision = true
			exact.set_faces(tris)
			_solid = exact
	return _solid


## A simple shape around the outside, which moving builds use.
func hull() -> Shape3D:
	if _hull == null:
		if _kind == "block":
			var simple: BoxShape3D = BoxShape3D.new()
			simple.size = _size
			_hull = simple
		else:
			var wrapped: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
			wrapped.points = _corners
			_hull = wrapped
	return _hull


## Shapes that together cover the outside, for finding what touches it. Physics
## can only search with shapes that have no dents, so others go piece by piece.
func probes() -> Array[Shape3D]:
	if _probes.is_empty():
		if is_convex:
			_probes.append(hull())
		elif not _pieces_of.is_empty():
			for piece: Dictionary in Items.items()[_pieces_of]["parts"]:
				var solid_piece: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
				solid_piece.points = Parts.place_of(piece) * PartShape.of(piece).corners()
				_probes.append(solid_piece)
		else:
			for i: int in range(0, tris.size(), 3):
				var out: Vector3 = (tris[i + 2] - tris[i]).cross(tris[i + 1] - tris[i]).normalized()
				if out == Vector3.ZERO:
					continue
				var piece: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
				piece.points = [
					tris[i], tris[i + 1], tris[i + 2], tris[i] - out * 0.005,
					tris[i + 1] - out * 0.005, tris[i + 2] - out * 0.005,
				]
				_probes.append(piece)
	return _probes


## Points all over the outside, for finding out if it touches the ground.
func samples() -> PackedVector3Array:
	if _samples.is_empty():
		var step: float = Parts.rules()["ground_sample_m"]
		var seen: Dictionary[Vector3, bool] = {}
		for i: int in range(0, tris.size(), 3):
			var a: Vector3 = tris[i]
			var u: Vector3 = tris[i + 1] - a
			var v: Vector3 = tris[i + 2] - a
			var count: int = maxi(1, ceili(maxf(maxf(u.length(), v.length()), u.distance_to(v)) / step))
			for x: int in count + 1:
				for y: int in count + 1 - x:
					seen[(a + (u * x + v * y) / count).snappedf(0.01)] = true
		_samples = PackedVector3Array(seen.keys())
	return _samples


# A designed item looks like the parts it was made from.
func _build_design(item: String) -> void:
	_pieces_of = item
	look = []
	for piece: Dictionary in Items.items()[item]["parts"]:
		var own: PartShape = PartShape.of(piece)
		look.append_array(Parts.place_of(piece) * own.look)
		if not own.look_colors.is_empty():
			look_colors.append_array(own.look_colors)
			look_kinds.append_array(own.look_kinds)
			continue
		var color: Color = Color.hex((int(piece["color"]) << 8) | 0xFF).srgb_to_linear()
		var finish: String = "gloss" if piece["finish"] == "glass" else piece["finish"]
		var kind: Vector2 = Vector2(
			PartMeshes.GRAINS.find(Items.materials()[piece["mat"]]["grain"]), PartMeshes.FINISHES.find(finish)
		)
		for i: int in own.look.size():
			look_colors.append(color)
			look_kinds.append(kind)


# Puts a machine's model together from its pieces, stretched to its size.
func _build_machine(item: String) -> void:
	const SOLIDS: Dictionary[String, String] = {
		"box": "block", "cylinder": "cylinder", "cone": "cone", "ball": "sphere",
	}
	look = []
	var stretch: Vector3 = _size / DataFile.to_vector3(Device.info_of(item)["size"])
	for piece: Dictionary in Items.items()[item]["model"]:
		var tilt: Vector3 = DataFile.to_vector3(piece.get("tilt", [0, 0, 0])) * (PI / 180.0)
		var basis: Basis = Basis.from_euler(tilt) * Basis.from_scale(DataFile.to_vector3(piece["size"]))
		var place: Transform3D = Transform3D(basis, DataFile.to_vector3(piece["at"]))
		place = Transform3D(Basis.from_scale(stretch), Vector3.ZERO) * place
		var solid_tris: PackedVector3Array = place * ShapeSolids.triangles(
			SOLIDS[piece["shape"]], PackedVector2Array()
		)
		look.append_array(solid_tris)
		var color: Color = Color.html(piece["color"]).srgb_to_linear()
		var finish: int = PartMeshes.FINISHES.find(piece.get("finish", "matte"))
		for i: int in solid_tris.size():
			look_colors.append(color)
			look_kinds.append(Vector2(0, finish))
		pieces.append([look.size(), piece.get("part", "")])


# Cuts a narrow strip off every edge and corner, so that light catches them.
func _bevelled(faces: Array[PackedVector3Array]) -> PackedVector3Array:
	var smallest: float = minf(_size.x, minf(_size.y, _size.z))
	var width: float = minf(Parts.rules()["bevel_m"], smallest * 0.15)
	var normals: Array[Vector3] = []
	var strips: Dictionary[Array, Array] = {}
	var around: Dictionary[Vector3, Array] = {}
	var result: PackedVector3Array = []
	for face: PackedVector3Array in faces:
		var sized: PackedVector3Array = Transform3D(Basis.from_scale(_size), Vector3.ZERO) * face
		var middle: Vector3 = Vector3.ZERO
		for corner: Vector3 in sized:
			middle += corner / sized.size()
		var normal: Vector3 = (sized[1] - sized[0]).cross(sized[2] - sized[0]).normalized()
		# The faces are listed anticlockwise or clockwise; what's outside decides.
		if normal.dot(middle - Vector3(-0.2, -0.3, -0.2) * _size) < 0.0:
			normal = -normal
		normals.append(normal)
		var inner: PackedVector3Array = []
		for i: int in sized.size():
			var back: Vector3 = sized[i].direction_to(sized[i - 1])
			var on: Vector3 = sized[i].direction_to(sized[(i + 1) % sized.size()])
			var move: Vector3 = (back + on) * width / maxf(back.cross(on).length(), 0.01)
			if move.length() > sized[i].distance_to(middle) * 0.5:
				return tris
			inner.append(sized[i] + move)
			if not around.has(sized[i]):
				around[sized[i]] = []
			around[sized[i]].append([inner[i], normal])
		for i: int in inner.size():
			var next: int = (i + 1) % inner.size()
			var is_forward: bool = sized[i] < sized[next]
			var edge: Array = [sized[i], sized[next]] if is_forward else [sized[next], sized[i]]
			if not strips.has(edge):
				strips[edge] = []
			strips[edge].append(
				[inner[i], inner[next], normal] if is_forward else [inner[next], inner[i], normal]
			)
		for i: int in range(1, inner.size() - 1):
			ShapeSolids._add(result, inner[0], inner[i], inner[i + 1], normal)
	for sides: Array in strips.values():
		var out: Vector3 = sides[0][2] + sides[1][2]
		ShapeSolids._add(result, sides[0][0], sides[0][1], sides[1][1], out)
		ShapeSolids._add(result, sides[0][0], sides[1][1], sides[1][0], out)
	for corner: Vector3 in around:
		_add_corner(result, around[corner])
	return result


func _add_corner(result: PackedVector3Array, points: Array) -> void:
	var out: Vector3 = Vector3.ZERO
	var middle: Vector3 = Vector3.ZERO
	for point: Array in points:
		out += point[1]
		middle += point[0] / points.size()
	out = out.normalized()
	var side: Vector3 = (points[0][0] - middle).slide(out).normalized()
	var other: Vector3 = out.cross(side)
	points.sort_custom(
		func(a: Array, b: Array) -> bool:
			var from_a: Vector3 = a[0] - middle
			var from_b: Vector3 = b[0] - middle
			return (
				atan2(from_a.dot(other), from_a.dot(side)) < atan2(from_b.dot(other), from_b.dot(side))
			)
	)
	for i: int in range(1, points.size() - 1):
		ShapeSolids._add(result, points[0][0], points[i][0], points[i + 1][0], out)


# Flat light on every face, and the wood grain along the longest side.
func _dress() -> void:
	look_normals.resize(look.size())
	look_grain.resize(look.size())
	var long: int = box.size.max_axis_index()
	for i: int in range(0, look.size(), 3):
		var normal: Vector3 = (look[i + 2] - look[i]).cross(look[i + 1] - look[i]).normalized()
		var facing: int = normal.abs().max_axis_index()
		var along: int = long if long != facing else (facing + 1) % 3
		var across: int = 3 - facing - along
		for k: int in 3:
			look_normals[i + k] = normal
			look_grain[i + k] = Vector2(look[i + k][along], look[i + k][across])
