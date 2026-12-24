class_name ShapeSolids
extends RefCounted
## The exact outside of every shape, as triangles in a box of 1 × 1 × 1 around
## the middle. Triangles run clockwise seen from outside, as the engine expects.
## Used for volume, touching and cutting. PartShape makes the nicer look.

const SPHERE_RINGS: int = 10


static func triangles(kind: String, points: PackedVector2Array) -> PackedVector3Array:
	var sides: int = Parts.rules()["round_sides"]
	match kind:
		"block", "wedge", "corner_wedge", "blade":
			return _from_faces(faces(kind))
		"cylinder":
			return _spin([Vector2(0, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(0, 0.5)], sides)
		"cone":
			return _spin([Vector2(0, -0.5), Vector2(0.5, -0.5), Vector2(0, 0.5)], sides)
		"tube":
			var inner: float = 0.5 * float(Parts.rules()["tube_inner"])
			return _spin(
				[Vector2(inner, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(inner, 0.5)], sides
			)
		"sphere":
			var ball: PackedVector2Array = []
			for i: int in SPHERE_RINGS + 1:
				var angle: float = PI * i / SPHERE_RINGS
				ball.append(Vector2(0.5 * sin(angle), -0.5 * cos(angle)) if i % SPHERE_RINGS else Vector2(0, -0.5 * cos(angle)))
			return _spin(ball, sides)
		"half_sphere":
			var dome: PackedVector2Array = [Vector2(0, -0.5)]
			for i: int in 6:
				var angle: float = PI / 2.0 * i / 5.0
				dome.append(Vector2(0.5 * cos(angle) if i < 5 else 0.0, sin(angle) - 0.5))
			return _spin(dome, sides)
		"half_cylinder":
			return _pull(_arc(Vector2(0, -0.5), Vector2(0.5, 1.0), 0.0, PI, sides / 2))
		"arch":
			var gate: PackedVector2Array = [
				Vector2(-0.38, -0.5), Vector2(-0.5, -0.5), Vector2(-0.5, 0.5), Vector2(0.5, 0.5),
				Vector2(0.5, -0.5), Vector2(0.38, -0.5),
			]
			# Straight up to half way, then round.
			gate.append_array(_arc(Vector2(0, 0.05), Vector2(0.38, 0.3), 0.0, PI, sides / 2))
			return _pull(gate)
		"curve":
			var bend: PackedVector2Array = _arc(Vector2(-0.5, -0.5), Vector2.ONE, 0.0, PI / 2.0, sides / 2)
			var inside: PackedVector2Array = _arc(Vector2(-0.5, -0.5), Vector2.ONE * 0.75, 0.0, PI / 2.0, sides / 2)
			inside.reverse()
			bend.append_array(inside)
			return _pull(bend)
		"pull":
			return _pull(points)
		"spin":
			return _spin(points, sides)
	return PackedVector3Array()


## True if a straight line between any two points inside stays inside.
static func is_convex(kind: String) -> bool:
	return not kind in ["tube", "arch", "curve", "pull", "spin"]


## The flat faces of the shapes that have few of them.
static func faces(kind: String) -> Array[PackedVector3Array]:
	var a: Vector3 = Vector3(-0.5, -0.5, -0.5)
	var b: Vector3 = Vector3(0.5, -0.5, -0.5)
	var c: Vector3 = Vector3(0.5, -0.5, 0.5)
	var d: Vector3 = Vector3(-0.5, -0.5, 0.5)
	var up: Vector3 = Vector3.UP
	match kind:
		"wedge":
			return [[a, b, c, d], [a, d, d + up, a + up], [b, a, a + up], [d, c, d + up], [c, b, a + up, d + up]]
		"corner_wedge":
			return [[a, b, c, d], [a, d, a + up], [b, a, a + up], [c, b, a + up], [d, c, a + up]]
		"blade":
			# Sharp on both sides, with a point at the top.
			var around: Array[Vector3] = [Vector3(0.5, 0, 0), Vector3(0, 0, 0.5), Vector3(-0.5, 0, 0), Vector3(0, 0, -0.5)]
			var low: Vector3 = Vector3.DOWN * 0.5
			var high: Vector3 = Vector3.UP * 0.3
			var result: Array[PackedVector3Array] = [[
				around[0] + low, around[1] + low, around[2] + low, around[3] + low,
			]]
			for i: int in 4:
				var from: Vector3 = around[i]
				var to: Vector3 = around[(i + 1) % 4]
				result.append([from + low, to + low, to + high, from + high])
				result.append([from + high, to + high, Vector3.UP * 0.5])
			return result
	return [
		[a, b, c, d], [a, d, d + up, a + up], [c, b, b + up, c + up], [b, a, a + up, b + up],
		[d, c, c + up, d + up], [d + up, c + up, b + up, a + up],
	]


## Why a drawn outline can't be used, or "" if it can.
static func problem_with(kind: String, points: PackedVector2Array) -> String:
	if points.size() < 3 or points.size() > int(Parts.rules()["most_points"]):
		return "Draw between 3 and %d points" % Parts.rules()["most_points"]
	for i: int in points.size():
		var at: Vector2 = points[i]
		if not at.is_finite() or absf(at.x) > 0.5 or absf(at.y) > 0.5:
			return "The outline goes off the page"
		if kind == "spin" and at.x < 0.0:
			return "Draw on the right side of the line"
		if at.distance_to(points[(i + 1) % points.size()]) < 0.01:
			return "Two points are in the same place"
	for i: int in points.size():
		var next: int = (i + 1) % points.size()
		for j: int in range(i + 1, points.size()):
			var after: int = (j + 1) % points.size()
			if j == next or after == i:
				continue
			if Geometry2D.segment_intersects_segment(points[i], points[next], points[j], points[after]) != null:
				return "The outline crosses itself"
	if absf(area(points)) < 0.005 or Geometry2D.triangulate_polygon(points).is_empty():
		return "The outline is too thin"
	return ""


## Above zero if the points run anticlockwise with y upwards.
static func area(points: PackedVector2Array) -> float:
	var total: float = 0.0
	for i: int in points.size():
		total += points[i].cross(points[(i + 1) % points.size()])
	return total / 2.0


static func volume(tris: PackedVector3Array) -> float:
	var total: float = 0.0
	if tris.is_empty():
		return total
	# Measuring from a corner of the shape keeps the numbers small and exact.
	var from: Vector3 = tris[0]
	for i: int in range(0, tris.size(), 3):
		total -= (tris[i] - from).dot((tris[i + 1] - from).cross(tris[i + 2] - from))
	return total / 6.0


static func _arc(
	middle: Vector2, radius: Vector2, from: float, to: float, steps: int
) -> PackedVector2Array:
	var result: PackedVector2Array = []
	for i: int in steps + 1:
		var angle: float = lerpf(from, to, float(i) / steps)
		result.append(middle + Vector2(cos(angle), sin(angle)) * radius)
	return result


static func _from_faces(list: Array[PackedVector3Array]) -> PackedVector3Array:
	var result: PackedVector3Array = []
	for face: PackedVector3Array in list:
		var out: Vector3 = Vector3.ZERO
		for corner: Vector3 in face:
			out += corner
		out = out / face.size() - Vector3(-0.2, -0.3, -0.2)
		for i: int in range(1, face.size() - 1):
			_add(result, face[0], face[i], face[i + 1], out)
	return result


# Pulls a flat outline into a solid, from back to front.
static func _pull(outline: PackedVector2Array) -> PackedVector3Array:
	var points: PackedVector2Array = outline.duplicate()
	if area(points) < 0.0:
		points.reverse()
	var result: PackedVector3Array = []
	var front: Vector3 = Vector3(0, 0, 0.5)
	for i: int in points.size():
		var a: Vector3 = Vector3(points[i].x, points[i].y, 0.0)
		var b: Vector3 = Vector3(points[(i + 1) % points.size()].x, points[(i + 1) % points.size()].y, 0.0)
		var out: Vector3 = Vector3(b.y - a.y, a.x - b.x, 0.0)
		_add(result, a - front, b - front, b + front, out)
		_add(result, a - front, b + front, a + front, out)
	var cap: PackedInt32Array = Geometry2D.triangulate_polygon(points)
	for i: int in range(0, cap.size(), 3):
		var corners: Array[Vector3] = []
		for k: int in 3:
			corners.append(Vector3(points[cap[i + k]].x, points[cap[i + k]].y, 0.0))
		_add(result, corners[0] + front, corners[1] + front, corners[2] + front, Vector3.BACK)
		_add(result, corners[0] - front, corners[1] - front, corners[2] - front, Vector3.FORWARD)
	return result


# Spins a half outline (distance from the middle, height) all the way round.
static func _spin(outline: PackedVector2Array, sides: int) -> PackedVector3Array:
	var points: PackedVector2Array = outline.duplicate()
	if area(points) < 0.0:
		points.reverse()
	var result: PackedVector3Array = []
	for i: int in points.size():
		var a: Vector2 = points[i]
		var b: Vector2 = points[(i + 1) % points.size()]
		if a.x == 0.0 and b.x == 0.0:
			continue
		for side: int in sides:
			var one: Vector3 = Vector3(cos(TAU * side / sides), 0.0, sin(TAU * side / sides))
			var last: int = (side + 1) % sides
			var two: Vector3 = Vector3(cos(TAU * last / sides), 0.0, sin(TAU * last / sides))
			var out: Vector3 = (one + two).normalized() * (b.y - a.y) + Vector3.UP * (a.x - b.x)
			var a1: Vector3 = one * a.x + Vector3.UP * a.y
			var a2: Vector3 = two * a.x + Vector3.UP * a.y
			var b1: Vector3 = one * b.x + Vector3.UP * b.y
			var b2: Vector3 = two * b.x + Vector3.UP * b.y
			if a.x > 0.0:
				_add(result, a1, a2, b1, out)
			if b.x > 0.0:
				_add(result, a2 if a.x > 0.0 else a1, b2, b1, out)
	return result


static func _add(
	result: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, out: Vector3
) -> void:
	result.append(a)
	if (b - a).cross(c - a).dot(out) > 0.0:
		result.append(c)
		result.append(b)
	else:
		result.append(b)
		result.append(c)
